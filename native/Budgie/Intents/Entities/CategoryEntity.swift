import AppIntents
import BudgieCore

/// A category for an intent's parameter (APP_INTENTS_PLAN 5.6): the
/// category's id (built-in ids carry the type, `expense-dining`), its type
/// and its name, with the category's own SF Symbol.
///
/// Transactions store the category *name*. An intent turns the entity back
/// into the current definition with `resolve(in:)` at perform time, so a
/// category renamed since the shortcut was built logs under its new name
/// (the id is the same category); one archived or deleted since fails with
/// `.notFound`, as the form would not offer it.
struct CategoryEntity: AppEntity, Identifiable, Hashable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Category")
    }

    static var defaultQuery: CategoryQuery { CategoryQuery() }

    let id: String
    let type: TransactionType
    let name: String
    let symbol: String

    init(_ info: CategoryInfo) {
        id = info.id
        type = info.type
        name = info.name
        symbol = CategoryCatalog.symbol(for: info.iconIdentifier)
    }

    var displayRepresentation: DisplayRepresentation {
        let subtitle: LocalizedStringResource = type == .income ? "Income" : "Expense"
        return DisplayRepresentation(
            title: "\(name)", subtitle: subtitle, image: DisplayRepresentation.Image(systemName: symbol))
    }

    /// The category's current, active definition, or `.notFound` when it
    /// was archived or deleted since the shortcut was built. Use the
    /// returned `name` for the transaction (it follows a rename).
    @MainActor
    func resolve(in session: IntentSession) throws -> CategoryInfo {
        guard let info = CategoryQuery.active(session.model, type: type).first(where: { $0.id == id }) else {
            throw BudgieIntentError.notFound
        }
        return info
    }
}

/// Active categories (`categoryDefinitions(type:includeArchived: false)`),
/// in each type's `sortOrder` list: expenses first, then income, unless a
/// type is known (`dependentType`).
///
/// The picker follows the type the intent being edited has chosen (plan
/// 5.6), through `@IntentParameterDependency`: Log Transaction's type, Edit
/// Transaction's and Search Transactions' optional type, and expense only
/// for Get Budget Status (budgets are set on expense categories). Every
/// other intent (Add Expense, Add Income) lists both types, each row
/// subtitled with its type; the intents still refuse a category of the
/// wrong type at run time, so a value typed into a shortcut by hand cannot
/// slip through either. Lookup by id (`entities(for:)`) is never filtered:
/// a category chosen before the type changed must still resolve, so the
/// intent can say why it does not fit.
struct CategoryQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @IntentParameterDependency<LogTransactionIntent>(\.$type)
    var logTransaction

    @IntentParameterDependency<EditTransactionIntent>(\.$type)
    var editTransaction

    @IntentParameterDependency<FindTransactionsIntent>(\.$type)
    var findTransactions

    @IntentParameterDependency<GetBudgetStatusIntent>(\.$figure)
    var budgetStatus

    init() {}

    /// The transaction type the intent being edited has chosen, or nil to
    /// list both types.
    private var dependentType: TransactionType? {
        if let type = logTransaction?.type { return type.transactionType }
        if let type = editTransaction?.type { return type.transactionType }
        if let type = findTransactions?.type { return type.transactionType }
        if budgetStatus != nil { return .expense }
        return nil
    }

    @MainActor
    func entities(for identifiers: [CategoryEntity.ID]) async throws -> [CategoryEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        let all = Self.listed(session.model, type: nil)
        // Identifiers' order, dropping ids that are gone.
        return identifiers.compactMap { id in all.first { $0.id == id }.map(CategoryEntity.init) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [CategoryEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return Self.matching(string, in: Self.listed(session.model, type: dependentType)).map(CategoryEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [CategoryEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return Self.listed(session.model, type: dependentType).map(CategoryEntity.init)
    }

    // MARK: - Shared with intents and tests

    /// One type's active categories in the app's order.
    @MainActor
    static func active(_ model: AppModel, type: TransactionType) -> [CategoryInfo] {
        model.categoryDefinitions(type: type, includeArchived: false)
    }

    /// `active` for one type, or expenses then income.
    @MainActor
    static func listed(_ model: AppModel, type: TransactionType?) -> [CategoryInfo] {
        if let type { return active(model, type: type) }
        return active(model, type: .expense) + active(model, type: .income)
    }

    /// The name search Siri and Shortcuts use: the trimmed text, compared
    /// case-insensitively as the app's pickers do (Dart `toLowerCase`,
    /// UTF-16). Exact matches come first, then names containing the text,
    /// each in list order. Blank text matches everything.
    static func matching(_ text: String, in categories: [CategoryInfo]) -> [CategoryInfo] {
        NameMatch.rank(text, categories, name: \.name)
    }

    /// The active category of `type` named `name` (case-insensitive, the
    /// form's `categoryInfo(named:type:)` rule), for intents that take a
    /// category as text.
    @MainActor
    static func named(_ name: String, type: TransactionType, in model: AppModel) -> CategoryInfo? {
        let wanted = DartString.lowercase(DartString.trim(name))
        return active(model, type: type).first { DartString.equal(DartString.lowercase($0.name), wanted) }
    }
}

/// The case-insensitive name matching every entity query shares (plan
/// 3.3): Dart `toLowerCase` compared as UTF-16 code units.
enum NameMatch {
    /// Items whose name equals the trimmed text first, then those that
    /// contain it, each keeping the input order. Blank text keeps all.
    static func rank<T>(_ text: String, _ items: [T], name: (T) -> String) -> [T] {
        let needle = DartString.lowercase(DartString.trim(text))
        guard !needle.isEmpty else { return items }
        var exact: [T] = [], partial: [T] = []
        for item in items {
            let lower = DartString.lowercase(name(item))
            if DartString.equal(lower, needle) {
                exact.append(item)
            } else if DartString.contains(lower, needle) {
                partial.append(item)
            }
        }
        return exact + partial
    }
}
