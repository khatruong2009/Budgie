import AppIntents
import BudgieCore
import Foundation

/// A transaction for Shortcuts and Siri (APP_INTENTS_PLAN 5.2 and 5.6).
///
/// Display: the description (the category when it is blank, as the app's
/// VoiceOver labels say "Transaction") and, as the subtitle, the amount
/// through `model.moneyFormatter` and the date. The subtitle's amount is
/// masked under Hide balances like every amount the app shows.
///
/// The `@Property` values are what Shortcuts' "Get details of" and its
/// "Find Transactions where..." filters read. `amount` follows Q2 like a
/// read intent's output value: nil while Hide balances masks the
/// formatter the entity is built with (so a shortcut cannot pass on a
/// number the app would not show), the stored number otherwise or when
/// the intent's "Show real amount" is on. Filtering by amount does not
/// read the property: `TransactionQuery`'s matcher compares the stored
/// record's amount, so "Amount is greater than" still works while it is
/// masked. App Lock still hides every transaction (`TransactionQuery`
/// returns nothing while it is on).
///
/// Queries build it from the ledger (`LedgerIndex`, through
/// `AppModel.intentLedger()`, which does not lag a just-saved row); log and
/// edit build it from the record they wrote.
struct TransactionEntity: AppEntity, Identifiable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Transaction")
    }

    static var defaultQuery: TransactionQuery { TransactionQuery() }

    let id: String

    @Property(title: "Description")
    var descriptionText: String

    @Property(title: "Type")
    var type: TransactionTypeAppEnum

    /// Nil while Hide balances masks it (see above).
    @Property(title: "Amount")
    var amount: Double?

    @Property(title: "Category")
    var category: String

    /// The stored instant (`DartDateTime.date`): the local day at midnight
    /// for a picked day, the moment of saving otherwise.
    @Property(title: "Date")
    var date: Date

    /// Tag names in the transaction's stored order; ids of deleted tags
    /// are left out (the app shows them nowhere either, D9).
    @Property(title: "Tags")
    var tags: [String]

    @Property(title: "Recurring")
    var isRecurring: Bool

    /// The display's title and subtitle, formatted when the entity is
    /// built (the formatter and the date format are the app's).
    let title: String
    let amountText: String
    let dateText: String

    /// One ledger row as an entity. `tagNames` maps tag ids to names
    /// (`TransactionQuery.tagNames(_:)`), built once per query. A masked
    /// `formatter` (`hideBalances`) masks both the subtitle and `amount`:
    /// pass `session.formatter(showRealAmount:)` to lift both at once.
    init(_ record: TransactionRecord, formatter: MoneyFormatter, tagNames: [String: String]) {
        id = record.id
        title = record.description.isEmpty ? record.category : record.description
        amountText = MonthListCopy.rowAmount(record, formatter: formatter)
        dateText = DartDateFormat.yMMMd(record.date)
        descriptionText = record.description
        type = TransactionTypeAppEnum(record.type)
        amount = formatter.hideBalances ? nil : record.amount
        category = record.category
        date = record.date.date
        tags = record.tagIds.compactMap { tagNames[$0] }
        isRecurring = record.isRecurring
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(title)", subtitle: "\(amountText) · \(dateText)",
            image: DisplayRepresentation.Image(systemName: type == .income ? "arrow.down.left" : "arrow.up.right"))
    }

    /// The transaction as stored now, or `.notFound` when it was deleted
    /// since. Read from the data (`transactionRecord(id:)`, the match the
    /// mutations use), not the ledger, which can lag a just-saved row.
    @MainActor
    func resolve(in session: IntentSession) throws -> TransactionRecord {
        guard let record = session.model.transactionRecord(id: id) else { throw BudgieIntentError.notFound }
        return record
    }
}

/// One filter of Shortcuts' "Find Transactions where..." (the
/// `EntityPropertyQuery` mapping type), and the building block of
/// `TransactionSearch`. Dates compare as local calendar days (the
/// transaction's day against the day the `Date` falls in), as the Flow
/// SEE ALL filters do; amounts compare the stored number whatever the type.
enum TransactionCriterion: Sendable, Equatable {
    case type(TransactionType)
    /// Description contains the text (D8: description only, Dart
    /// `toLowerCase`, UTF-16, the text trimmed; blank matches all).
    case descriptionContains(String)
    /// Description equals the text, case-insensitively.
    case descriptionEquals(String)
    /// Category name equals the text, case-insensitively (the app's name rule).
    case category(String)
    case categoryContains(String)
    /// Carries this tag id.
    case tag(String)
    case onDay(Date)
    case onOrAfterDay(Date)
    case afterDay(Date)
    case onOrBeforeDay(Date)
    case beforeDay(Date)
    /// Inclusive, in either order.
    case betweenDays(Date, Date)
    /// The local month the date falls in.
    case inMonth(Date)
    case amountEquals(Double)
    case amountAtLeast(Double)
    case amountAbove(Double)
    case amountAtMost(Double)
    case amountBelow(Double)
    /// Inclusive, in either order.
    case amountBetween(Double, Double)
    case recurring(Bool)
}

/// What `FindTransactionsIntent` asks for (plan 5.2), as one value the
/// intent fills from its optional parameters. Every field left nil (or
/// empty) does not filter; the rest are ANDed.
struct TransactionSearch: Sendable, Equatable {
    var type: TransactionType?
    /// Any instant in the month to keep.
    var month: Date?
    /// Inclusive local days.
    var from: Date?
    var to: Date?
    /// Category name (case-insensitive). Resolve a `CategoryEntity` first
    /// and pass its current name.
    var category: String?
    /// Tag ids; a transaction must carry every one.
    var tagIds: [String] = []
    var descriptionContains: String?
    /// Inclusive bounds on the stored amount.
    var minAmount: Double?
    var maxAmount: Double?
    var newestFirst = true
    /// Clamped to `TransactionQuery.limitRange`; nil is the default (20).
    var limit: Int?

    init() {}

    var criteria: [TransactionCriterion] {
        var result: [TransactionCriterion] = []
        if let type { result.append(.type(type)) }
        if let month { result.append(.inMonth(month)) }
        if let from { result.append(.onOrAfterDay(from)) }
        if let to { result.append(.onOrBeforeDay(to)) }
        if let category { result.append(.category(category)) }
        result += tagIds.map(TransactionCriterion.tag)
        if let descriptionContains { result.append(.descriptionContains(descriptionContains)) }
        if let minAmount { result.append(.amountAtLeast(minAmount)) }
        if let maxAmount { result.append(.amountAtMost(maxAmount)) }
        return result
    }
}

/// Transactions from the ledger (APP_INTENTS_PLAN 5.2): lookup by id,
/// the latest 20 as suggestions, a description search for Siri, and the
/// property query behind Shortcuts' "Find Transactions". Every path runs
/// `IntentRuntime.queryStart(_, for: .transactionData)`: with App Lock on
/// it returns no rows at all (section 4).
///
/// Every path reads `AppModel.intentLedger()`, not `model.ledger`: the
/// ledger is rebuilt off the main thread after each change, so in a
/// shortcut like "Log Transaction, then Edit Transaction" (or "Delete,
/// then Search") re-resolving the entity by id could otherwise miss the
/// row just logged, or still return the one just deleted.
struct TransactionQuery: EntityPropertyQuery, EntityStringQuery {
    typealias ComparatorMappingType = TransactionCriterion

    /// Results when no limit is given, and the most any query returns.
    static let defaultLimit = 20
    static let maxLimit = 200

    @Dependency private var model: AppModel

    init() {}

    static var properties: QueryProperties {
        QueryProperties {
            Property(\TransactionEntity.$type) {
                EqualToComparator { .type($0.transactionType) }
            }
            Property(\TransactionEntity.$descriptionText) {
                ContainsComparator { .descriptionContains($0) }
                EqualToComparator { .descriptionEquals($0) }
            }
            Property(\TransactionEntity.$category) {
                EqualToComparator { .category($0) }
                ContainsComparator { .categoryContains($0) }
            }
            Property(\TransactionEntity.$date) {
                EqualToComparator { .onDay($0) }
                GreaterThanComparator { .afterDay($0) }
                GreaterThanOrEqualToComparator { .onOrAfterDay($0) }
                LessThanComparator { .beforeDay($0) }
                LessThanOrEqualToComparator { .onOrBeforeDay($0) }
                IsBetweenComparator { .betweenDays($0, $1) }
            }
            Property(\TransactionEntity.$amount) {
                EqualToComparator { .amountEquals(TransactionQuery.amountBound($0)) }
                GreaterThanComparator { .amountAbove(TransactionQuery.amountBound($0)) }
                GreaterThanOrEqualToComparator { .amountAtLeast(TransactionQuery.amountBound($0)) }
                LessThanComparator { .amountBelow(TransactionQuery.amountBound($0)) }
                LessThanOrEqualToComparator { .amountAtMost(TransactionQuery.amountBound($0)) }
                IsBetweenComparator { .amountBetween(TransactionQuery.amountBound($0), TransactionQuery.amountBound($1)) }
            }
            Property(\TransactionEntity.$isRecurring) {
                EqualToComparator { .recurring($0) }
            }
        }
    }

    /// An amount comparator's value. `amount` is optional, and these two
    /// overloads keep the comparators valid whether the framework hands
    /// them the property's `Double?` or a plain `Double`. Nil becomes NaN,
    /// which the matcher treats as no filter.
    private static func amountBound(_ value: Double) -> Double { value }
    private static func amountBound(_ value: Double?) -> Double { value ?? .nan }

    static var sortingOptions: SortingOptions {
        SortingOptions {
            SortableBy(\TransactionEntity.$date)
        }
    }

    @MainActor
    func entities(for identifiers: [TransactionEntity.ID]) async throws -> [TransactionEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .transactionData) else { return [] }
        return await Self.entities(ids: identifiers, in: session)
    }

    @MainActor
    func suggestedEntities() async throws -> [TransactionEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .transactionData) else { return [] }
        let ledger = await session.model.intentLedger()
        return Self.entities(Array(ledger.recent(Self.defaultLimit)), in: session)
    }

    /// Siri's "the Coffee transaction": description contains the text,
    /// newest first, at most the default limit.
    @MainActor
    func entities(matching string: String) async throws -> [TransactionEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .transactionData) else { return [] }
        return await Self.find(
            in: session, criteria: [.descriptionContains(string)], matchAll: true, newestFirst: true, limit: nil)
    }

    @MainActor
    func entities(
        matching comparators: [TransactionCriterion], mode: ComparatorMode, sortedBy: [EntityQuerySort<TransactionEntity>],
        limit: Int?
    ) async throws -> [TransactionEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .transactionData) else { return [] }
        // Date is the only sort offered; newest first unless asked otherwise.
        let newestFirst = sortedBy.first.map { $0.order != .ascending } ?? true
        return await Self.find(
            in: session, criteria: comparators, matchAll: mode == .and, newestFirst: newestFirst, limit: limit)
    }

    // MARK: - Shared with intents and tests

    /// `FindTransactionsIntent`'s search (the caller has run
    /// `IntentRuntime.start(_, for: .transactionData, intent:)`), with the
    /// intent's "Show real amount" (Q2).
    @MainActor
    static func find(
        _ search: TransactionSearch, in session: IntentSession, showRealAmount: Bool = false
    ) async -> [TransactionEntity] {
        await find(
            in: session, criteria: search.criteria, matchAll: true, newestFirst: search.newestFirst, limit: search.limit,
            showRealAmount: showRealAmount)
    }

    /// The rows matching all (or, with `matchAll` false, any) of
    /// `criteria`, in the ledger's newest-first order or its exact reverse,
    /// cut to the clamped limit. No criteria matches every row.
    @MainActor
    static func find(
        in session: IntentSession, criteria: [TransactionCriterion], matchAll: Bool, newestFirst: Bool, limit: Int?,
        showRealAmount: Bool = false
    ) async -> [TransactionEntity] {
        let ledger = await session.model.intentLedger()
        let matchers = criteria.map { Matcher($0, calendar: ledger.calendar) }
        let count = clampedLimit(limit)
        var rows: [LedgerRow] = []
        rows.reserveCapacity(count)
        let ordered: AnySequence<LedgerRow> =
            newestFirst ? AnySequence(ledger.newestFirst) : AnySequence(ledger.newestFirst.reversed())
        for row in ordered {
            let keep =
                matchers.isEmpty
                || (matchAll ? matchers.allSatisfy { $0.matches(row) } : matchers.contains { $0.matches(row) })
            guard keep else { continue }
            rows.append(row)
            if rows.count == count { break }
        }
        return entities(rows, in: session, showRealAmount: showRealAmount)
    }

    /// `limit` within 1...200; nil is 20.
    static func clampedLimit(_ limit: Int?) -> Int {
        min(max(limit ?? defaultLimit, 1), maxLimit)
    }

    /// The ledger rows for `ids`, in the ids' order; missing ids dropped.
    @MainActor
    static func entities(ids: [String], in session: IntentSession) async -> [TransactionEntity] {
        let ledger = await session.model.intentLedger()
        let wanted = Set(ids)
        var byID: [String: LedgerRow] = [:]
        for row in ledger.newestFirst where wanted.contains(row.id) && byID[row.id] == nil { byID[row.id] = row }
        return entities(ids.compactMap { byID[$0] }, in: session)
    }

    /// Masked under Hide balances (subtitle and `amount`) unless
    /// `showRealAmount`.
    @MainActor
    static func entities(
        _ rows: [LedgerRow], in session: IntentSession, showRealAmount: Bool = false
    ) -> [TransactionEntity] {
        let formatter = session.formatter(showRealAmount: showRealAmount)
        let names = tagNames(session.model)
        return rows.map { TransactionEntity($0.record, formatter: formatter, tagNames: names) }
    }

    /// Tag id to name; the first tag wins if a damaged store repeats an id.
    @MainActor
    static func tagNames(_ model: AppModel) -> [String: String] {
        var names: [String: String] = [:]
        for tag in model.tags where names[tag.id] == nil { names[tag.id] = tag.name }
        return names
    }
}

/// A criterion with its dates resolved once to local day keys
/// (`LedgerRow.dayKey` form) and its text lowercased, so the match per row
/// is integer and code-unit work only.
private struct Matcher {
    private enum Test {
        case type(TransactionType)
        case descriptionContains([UInt16])
        case descriptionEquals(String)
        case category(String)
        case categoryContains(String)
        case tag(String)
        case dayRange(ClosedRange<Int>)
        case dayAbove(Int, inclusive: Bool)
        case dayBelow(Int, inclusive: Bool)
        case monthKey(Int)
        case amountRange(ClosedRange<Double>)
        case amountAbove(Double, inclusive: Bool)
        case amountBelow(Double, inclusive: Bool)
        case amountEquals(Double)
        case recurring(Bool)
        case none
    }

    private let test: Test

    init(_ criterion: TransactionCriterion, calendar: DartCalendar) {
        func day(_ date: Date) -> Int { calendar.dayKey(containing: date) }
        func lower(_ text: String) -> String { DartString.lowercase(DartString.trim(text)) }
        switch criterion {
        case .type(let type): test = .type(type)
        case .descriptionContains(let text):
            let needle = lower(text)
            test = needle.isEmpty ? .none : .descriptionContains(Array(needle.utf16))
        case .descriptionEquals(let text): test = .descriptionEquals(lower(text))
        case .category(let name): test = .category(lower(name))
        case .categoryContains(let text): test = .categoryContains(lower(text))
        case .tag(let id): test = .tag(id)
        case .onDay(let date): test = .dayRange(day(date)...day(date))
        case .onOrAfterDay(let date): test = .dayAbove(day(date), inclusive: true)
        case .afterDay(let date): test = .dayAbove(day(date), inclusive: false)
        case .onOrBeforeDay(let date): test = .dayBelow(day(date), inclusive: true)
        case .beforeDay(let date): test = .dayBelow(day(date), inclusive: false)
        case .betweenDays(let a, let b):
            let x = day(a), y = day(b)
            test = .dayRange(min(x, y)...max(x, y))
        case .inMonth(let date): test = .monthKey(DartCalendar.monthKey(calendar.month(containing: date)))
        case .amountEquals(let value): test = value.isFinite ? .amountEquals(value) : .none
        case .amountAtLeast(let value): test = value.isNaN ? .none : .amountAbove(value, inclusive: true)
        case .amountAbove(let value): test = value.isNaN ? .none : .amountAbove(value, inclusive: false)
        case .amountAtMost(let value): test = value.isNaN ? .none : .amountBelow(value, inclusive: true)
        case .amountBelow(let value): test = value.isNaN ? .none : .amountBelow(value, inclusive: false)
        case .amountBetween(let a, let b):
            test = a.isNaN || b.isNaN ? .none : .amountRange(min(a, b)...max(a, b))
        case .recurring(let value): test = .recurring(value)
        }
    }

    func matches(_ row: LedgerRow) -> Bool {
        let record = row.record
        switch test {
        case .none: return true
        case .type(let type): return record.type == type
        case .descriptionContains(let needle): return Self.contains(row.descriptionLower.utf16, needle)
        case .descriptionEquals(let text): return DartString.equal(row.descriptionLower, text)
        case .category(let name): return DartString.equal(DartString.lowercase(record.category), name)
        case .categoryContains(let text): return DartString.contains(DartString.lowercase(record.category), text)
        case .tag(let id): return record.tagIds.contains { DartString.equal($0, id) }
        case .dayRange(let range): return range.contains(row.dayKey)
        case .dayAbove(let key, let inclusive): return inclusive ? row.dayKey >= key : row.dayKey > key
        case .dayBelow(let key, let inclusive): return inclusive ? row.dayKey <= key : row.dayKey < key
        case .monthKey(let key): return row.monthKey == key
        case .amountRange(let range): return range.contains(record.amount)
        case .amountAbove(let value, let inclusive): return inclusive ? record.amount >= value : record.amount > value
        case .amountBelow(let value, let inclusive): return inclusive ? record.amount <= value : record.amount < value
        case .amountEquals(let value): return record.amount == value
        case .recurring(let value): return record.isRecurring == value
        }
    }

    /// Dart `String.contains` on code units (the SEE ALL search's rule).
    private static func contains(_ haystack: String.UTF16View, _ needle: [UInt16]) -> Bool {
        let units = Array(haystack)
        guard needle.count <= units.count else { return false }
        for start in 0...(units.count - needle.count) where units[start] == needle[0] {
            if units[start..<(start + needle.count)].elementsEqual(needle) { return true }
        }
        return false
    }
}
