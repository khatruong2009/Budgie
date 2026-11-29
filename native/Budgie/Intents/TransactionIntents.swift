import AppIntents
import BudgieCore
import Foundation

// The transaction intents of APP_INTENTS_PLAN 5.2: log, search, edit and
// delete transactions, and generate due recurring ones, all in the
// background. Each goes through `IntentRuntime.start` first (start-up
// checks, App Lock and restore policy, section 4), validates as the add or
// edit form does, then calls the existing `AppModel` mutation and maps its
// outcome with `IntentRuntime.requireSaved`.
//
// Rows that are about to be edited or deleted are read from the data
// (`model.transactionRecord(id:)`), not the ledger: the ledger is rebuilt
// off the main thread and can lag a row a previous action of the same
// shortcut just logged. The mutations match ids the same way.

// MARK: - Log

/// Adds a transaction without opening Budgie (plan 5.2, P1). With App Lock
/// on it still runs, but the confirmation carries no amount (Q1). With no
/// category, the categorisation rules choose one as the add form does (Q3).
struct LogTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Log Transaction"
    static var description: IntentDescription {
        IntentDescription(
            "Adds an expense or income to Budgie. With no category, your categorisation rules choose one.",
            categoryName: "Transactions")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Type", default: .expense)
    var type: TransactionTypeAppEnum

    @Parameter(title: "Amount")
    var amount: Double

    /// Blank is saved as "Transaction", as the form does.
    @Parameter(title: "Description")
    var descriptionText: String?

    @Parameter(title: "Category")
    var category: CategoryEntity?

    /// Nil is now, as the form stores an entry whose day was not picked; a
    /// date is stored as its local day at midnight (a picked day), and must
    /// fall in the form's range, January 1, 2000 through today.
    @Parameter(title: "Date")
    var date: Date?

    @Parameter(title: "Tags")
    var tags: [TagEntity]?

    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$type) of \(\.$amount)") {
            \.$descriptionText
            \.$category
            \.$date
            \.$tags
        }
    }

    init() {}

    /// For the App Shortcuts ("Log an expense in Budgie" / "Log income in
    /// Budgie", `BudgieShortcuts`): the metadata processor reads the type
    /// from this literal call.
    init(type: TransactionTypeAppEnum) {
        self.type = type
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<TransactionEntity> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        let kind = type.transactionType
        let value = try IntentRuntime.validAmount(amount)
        let typedDescription = IntentRuntime.trimmed(descriptionText)
        let description = typedDescription ?? "Transaction"
        var tagIds = try TransactionIntentSupport.tagIds(tags, in: session)

        let categoryName: String
        if let category {
            let info = try category.resolve(in: session)
            try TransactionIntentSupport.requireType(kind, of: info)
            categoryName = info.name
        } else {
            // The rules see the description as given (the form passes the
            // prefill's text, untrimmed), and blank as "".
            let chosen = session.model.intentDefaultCategory(type: kind, description: descriptionText ?? "", amount: value)
            categoryName = chosen.category
            // Tags named in the shortcut win over a rule's, as a tag picked
            // in the form after the rule ran would.
            if tagIds == nil { tagIds = chosen.ruleTagIds }
        }

        let day = try TransactionIntentSupport.validDay(session.day(date), model: session.model)
        let result = await session.model.addTransactionReturningRecord(
            type: kind, description: description, amount: value, category: categoryName,
            date: day ?? session.now, tagIds: tagIds ?? [])
        try IntentRuntime.requireSaved(result.saved)
        guard let record = result.record else { throw BudgieIntentError.notSaved }

        // Q1: with App Lock on, neither the dialog nor the returned entity
        // (display or `amount`) carries the amount; Q2: under Hide balances
        // the entity is masked like the dialog (this intent has no "Show
        // real amount": the number is the one the shortcut just gave).
        var formatter = session.formatter()
        if session.confirmsWithoutAmounts { formatter.hideBalances = true }
        let entity = TransactionEntity(record, formatter: formatter, tagNames: TransactionQuery.tagNames(session.model))

        let dialog: String
        if session.confirmsWithoutAmounts {
            dialog = "Added to Budgie."
        } else if let typedDescription {
            dialog = "Added \(session.money(value)) \(typedDescription) to \(categoryName)."
        } else {
            dialog = "Added \(session.money(value)) to \(categoryName)."
        }
        return .result(value: entity, dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Search

/// Newest or oldest first, for `FindTransactionsIntent`.
enum TransactionSortOrderAppEnum: String, AppEnum {
    case newestFirst, oldestFirst

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Sort Order")
    }

    static var caseDisplayRepresentations: [TransactionSortOrderAppEnum: DisplayRepresentation] {
        [
            .newestFirst: DisplayRepresentation(title: "Newest First"),
            .oldestFirst: DisplayRepresentation(title: "Oldest First"),
        ]
    }
}

/// Returns the transactions matching every filter given (plan 5.2, P2).
/// A read of transaction data: refused while App Lock is on, with an offer
/// to open Budgie (section 4).
///
/// Titled "Search Transactions" because Shortcuts already builds its own
/// "Find Transactions" action from `TransactionQuery` (an
/// `EntityPropertyQuery`); both read the same rows through the same
/// matcher (`TransactionQuery.find`).
struct FindTransactionsIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Search Transactions"
    static var description: IntentDescription {
        IntentDescription(
            "Finds transactions in Budgie by type, month, dates, category, tags, description or amount.",
            categoryName: "Transactions")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Type")
    var type: TransactionTypeAppEnum?

    /// Any day in the month to search.
    @Parameter(title: "Month")
    var month: Date?

    /// Inclusive local days.
    @Parameter(title: "From")
    var from: Date?

    @Parameter(title: "To")
    var to: Date?

    @Parameter(title: "Category")
    var category: CategoryEntity?

    /// A transaction must carry every tag given.
    @Parameter(title: "Tags")
    var tags: [TagEntity]?

    @Parameter(title: "Description Contains")
    var descriptionContains: String?

    /// Inclusive bounds on the stored amount.
    @Parameter(title: "Minimum Amount")
    var minAmount: Double?

    @Parameter(title: "Maximum Amount")
    var maxAmount: Double?

    @Parameter(title: "Sort", default: .newestFirst)
    var sort: TransactionSortOrderAppEnum

    /// Kept within 1 to 200 (`TransactionQuery.clampedLimit`).
    @Parameter(title: "Limit", default: 20)
    var limit: Int

    /// Q2: with Hide balances on, the found transactions carry their real
    /// amounts (display and the Amount property) only when this is on.
    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real amounts instead of masked ones.",
        default: false)
    var showRealAmount: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[TransactionEntity]> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .transactionData, intent: self)
        var search = TransactionSearch()
        search.type = type?.transactionType
        search.month = month
        search.from = from
        search.to = to
        if let category { search.category = try TransactionIntentSupport.searchName(category, in: session) }
        search.tagIds = try TransactionIntentSupport.tagIds(tags, in: session) ?? []
        search.descriptionContains = IntentRuntime.trimmed(descriptionContains)
        search.minAmount = try TransactionIntentSupport.finite(minAmount)
        search.maxAmount = try TransactionIntentSupport.finite(maxAmount)
        search.newestFirst = sort == .newestFirst
        search.limit = TransactionQuery.clampedLimit(limit)

        let found = await TransactionQuery.find(search, in: session, showRealAmount: showRealAmount)
        let dialog: String
        switch found.count {
        case 0: dialog = "No transactions match."
        case 1: dialog = "Found 1 transaction."
        default: dialog = "Found \(found.count) transactions."
        }
        return .result(value: found, dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Edit

/// Changes the fields given and keeps every other one exactly as stored
/// (plan 5.2, P2; rule "Numbers": an amount left empty keeps its stored
/// value). Validates as the edit form does. Refused with App Lock on.
struct EditTransactionIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Edit Transaction"
    static var description: IntentDescription {
        IntentDescription(
            "Changes a transaction in Budgie. Fields left empty keep their current value.",
            categoryName: "Transactions")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Transaction")
    var transaction: TransactionEntity

    @Parameter(title: "Type")
    var type: TransactionTypeAppEnum?

    @Parameter(title: "Amount")
    var amount: Double?

    /// Blank keeps the stored description.
    @Parameter(title: "Description")
    var descriptionText: String?

    @Parameter(title: "Category")
    var category: CategoryEntity?

    /// Stored as its local day at midnight, as a day picked in the form,
    /// within the form's range (`TransactionIntentSupport.validDay`).
    @Parameter(title: "Date")
    var date: Date?

    /// Replaces the transaction's tags; empty keeps them.
    @Parameter(title: "Tags")
    var tags: [TagEntity]?

    /// Q2: with Hide balances on, the dialog and the returned transaction
    /// carry the real amount only when this is on (an edit of another
    /// field would otherwise hand on the stored amount).
    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real amount instead of a masked one.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Edit \(\.$transaction)") {
            \.$type
            \.$amount
            \.$descriptionText
            \.$category
            \.$date
            \.$tags
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<TransactionEntity> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .transactionData, intent: self)
        let model = session.model
        guard let record = model.transactionRecord(id: transaction.id) else { throw BudgieIntentError.notFound }

        let newType = type?.transactionType ?? record.type
        // Unchanged fields pass the stored values themselves, so
        // `TransactionRecord.applying` leaves their raw JSON alone.
        let newAmount = try amount.map(IntentRuntime.validAmount) ?? record.amount
        let newDescription = IntentRuntime.trimmed(descriptionText) ?? record.description
        let newCategory: String
        if let category {
            let info = try category.resolve(in: session)
            try TransactionIntentSupport.requireType(newType, of: info)
            newCategory = info.name
        } else {
            newCategory = model.intentCategoryAfterTypeChange(record, to: newType)
        }
        let newDate =
            try TransactionIntentSupport.validDay(session.day(date), stored: record.date, model: model) ?? record.date
        // nil keeps the stored tag ids (including ids of deleted tags, as
        // the form keeps them).
        let newTags = try TransactionIntentSupport.tagIds(tags, in: session)

        let edit = TransactionRecord.Edit(
            type: newType, description: newDescription, amount: newAmount, category: newCategory, date: newDate,
            tagIds: newTags)
        // `.rejected` here means the row went since it was read.
        try IntentRuntime.requireSaved(await model.updateTransaction(id: record.id, edit), rejection: nil)

        let updated = model.transactionRecord(id: record.id) ?? record.applying(edit, now: session.now)
        let entity = TransactionEntity(
            updated, formatter: session.formatter(showRealAmount: showRealAmount), tagNames: TransactionQuery.tagNames(model))
        let dialog = "Updated \(entity.title), \(entity.amountText), \(DartDateFormat.MMMd(updated.date))."
        return .result(value: entity, dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Delete

/// Deletes one or more transactions after a confirmation that names them
/// (plan 5.2, P2). A transaction a recurring template made is deleted as
/// the app's swipe-to-delete does: the row only; the template stays.
/// Refused with App Lock on.
struct DeleteTransactionIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Delete Transactions"
    static var description: IntentDescription {
        IntentDescription("Deletes transactions from Budgie after you confirm.", categoryName: "Transactions")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Transactions")
    var transactions: [TransactionEntity]

    static var parameterSummary: some ParameterSummary {
        Summary("Delete \(\.$transactions)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .transactionData, intent: self)
        let model = session.model
        // Each row once, as stored now; rows already gone are skipped.
        var seen = Set<String>()
        let records = transactions.compactMap { entity -> TransactionRecord? in
            guard seen.insert(entity.id).inserted else { return nil }
            return model.transactionRecord(id: entity.id)
        }
        guard !records.isEmpty else { throw BudgieIntentError.notFound }

        let summary = TransactionIntentSupport.deleteSummary(records, session: session)
        // Throws when the person cancels: nothing is deleted.
        try await requestConfirmation(
            result: .result(dialog: IntentDialog("\(summary)")),
            confirmationActionName: .custom(
                acceptLabel: "Delete", acceptAlternatives: [], denyLabel: "Cancel", denyAlternatives: [], destructive: true),
            showPrompt: true)

        var deleted = 0
        var failed = false
        for record in records {
            switch await model.deleteTransaction(id: record.id) {
            case .saved: deleted += 1
            case .failed:
                deleted += 1
                failed = true
            // Gone while the confirmation was up: nothing to delete.
            case .rejected: break
            }
        }
        // A failed write left the deletion in memory behind the banner.
        try IntentRuntime.requireSaved(!failed)
        let dialog: String
        switch deleted {
        case 0: throw BudgieIntentError.notFound
        case 1: dialog = records.count == 1 ? "Deleted \(TransactionIntentSupport.name(records[0]))." : "Deleted 1 transaction."
        default: dialog = "Deleted \(deleted) transactions."
        }
        return .result(dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Recurring

/// Generates every due occurrence of the active recurring templates now
/// (plan 5.2, P3): the same generator launch runs, so it is mostly for
/// automations. A write: it runs with App Lock on, and its dialog carries
/// only a count.
struct GenerateDueRecurringIntent: AppIntent {
    static let title: LocalizedStringResource = "Generate Due Recurring Transactions"
    static var description: IntentDescription {
        IntentDescription(
            "Adds every recurring transaction that is due, as Budgie does when it opens.", categoryName: "Transactions")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        let result = await session.model.generateDueNow()
        try IntentRuntime.requireSaved(result.saved)
        let dialog: String
        switch result.generated {
        case 0: dialog = "No recurring transactions were due."
        case 1: dialog = "Added 1 recurring transaction."
        default: dialog = "Added \(result.generated) recurring transactions."
        }
        return .result(value: result.generated, dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Shared

/// Parameter resolution the transaction intents share.
@MainActor
enum TransactionIntentSupport {
    /// Tag ids for a tag parameter, each once in the order given; nil for
    /// nil or an empty list. A tag deleted since the shortcut was built is
    /// `.notFound` (it would leave a dangling id).
    static func tagIds(_ tags: [TagEntity]?, in session: IntentSession) throws -> [String]? {
        guard let tags, !tags.isEmpty else { return nil }
        return TransactionFormView.distinctTagIds(try tags.map { try $0.resolve(in: session) })
    }

    /// A category can only be used for its own type (the form's picker
    /// lists one type's categories). One copy for every intent that takes a
    /// category with a type (log, edit, the open-app add forms); leaving
    /// Category empty is always valid there (the rules or the form's
    /// default choose, or an edit keeps the stored one).
    static func requireType(_ type: TransactionType, of info: CategoryInfo) throws {
        guard info.type != type else { return }
        throw BudgieIntentError.rejected(
            type == .income
                ? "\(info.name) is an expense category. Choose an income category, or leave Category empty."
                : "\(info.name) is an income category. Choose an expense category, or leave Category empty.")
    }

    /// The category name to search by: the current name of an active
    /// category, or of an archived one (its past transactions still carry
    /// it). Deleted is `.notFound`.
    static func searchName(_ category: CategoryEntity, in session: IntentSession) throws -> String {
        if let info = try? category.resolve(in: session) { return info.name }
        let all = session.model.categoryDefinitions(type: category.type, includeArchived: true)
        guard let info = all.first(where: { $0.id == category.id }) else { throw BudgieIntentError.notFound }
        return info.name
    }

    /// The form's date range (`TransactionFormView.earliestDay` /
    /// `latestDay`): January 1, 2000 through today, widened to `stored`
    /// when an edited row's day already lies outside it (the edit form's
    /// picker offers the stored day too). Flutter asserts the same range,
    /// so a shortcut cannot store a day the form could never pick, such as
    /// one in a future month that would then count in its safe to spend.
    /// Nil (no date given) stays nil.
    static func validDay(_ day: DartDateTime?, stored: DartDateTime? = nil, model: AppModel) throws -> DartDateTime? {
        guard let day else { return nil }
        let floor = model.calendar.date(2000, 1, 1)
        let now = model.now
        let earliest = stored.map { $0.isBefore(floor) ? $0 : floor } ?? floor
        let latest = stored.map { $0.isAfter(now) ? $0 : now } ?? now
        guard !day.isBefore(earliest), !day.isAfter(latest) else {
            let to = latest == now ? "today" : DartDateFormat.yMMMd(latest)
            throw BudgieIntentError.rejected("Choose a date between \(DartDateFormat.yMMMd(earliest)) and \(to).")
        }
        return day
    }

    /// An optional amount bound, refused when not finite (the form's copy).
    static func finite(_ value: Double?) throws -> Double? {
        guard let value else { return nil }
        guard value.isFinite else { throw BudgieIntentError.rejected("Please enter a valid number") }
        return value
    }

    /// The row's name in Budgie's lists: its description, or its category
    /// when the description is blank.
    static func name(_ record: TransactionRecord) -> String {
        record.description.isEmpty ? record.category : record.description
    }

    /// "Delete Coffee, $12.50, Nov 28?" for one row; for several, the count
    /// and the first three names. Amounts go through the session's
    /// formatter, so Hide balances masks them.
    static func deleteSummary(_ records: [TransactionRecord], session: IntentSession) -> String {
        if records.count == 1, let record = records.first {
            return "Delete \(name(record)), \(session.money(record.amount)), \(DartDateFormat.MMMd(record.date))?"
        }
        let names = records.prefix(3).map(name).joined(separator: ", ")
        let more = records.count > 3 ? " and \(records.count - 3) more" : ""
        return "Delete \(records.count) transactions: \(names)\(more)?"
    }
}
