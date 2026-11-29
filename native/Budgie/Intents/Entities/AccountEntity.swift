import AppIntents
import BudgieCore

/// A Worth account (a net worth entry) for an intent's parameter
/// (APP_INTENTS_PLAN 5.6): id, name and whether it is an asset or a
/// liability. Balances are never part of the display (section 4).
struct AccountEntity: AppEntity, Identifiable, Hashable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Account")
    }

    static var defaultQuery: AccountQuery { AccountQuery() }

    let id: String
    let name: String
    let type: NetWorthEntryType

    init(_ entry: NetWorthEntryRecord) {
        id = entry.id
        name = entry.name
        type = entry.type
    }

    var displayRepresentation: DisplayRepresentation {
        let subtitle: LocalizedStringResource = type == .asset ? "Asset" : "Liability"
        return DisplayRepresentation(
            title: "\(name)", subtitle: subtitle,
            image: DisplayRepresentation.Image(systemName: type == .asset ? "building.columns" : "creditcard"))
    }

    /// The account as stored now (`model.netWorthEntry(id:)`), or
    /// `.notFound` when it was deleted since the shortcut was built. Pass
    /// its current `name` and `type` to `updateNetWorthEntry`.
    @MainActor
    func resolve(in session: IntentSession) throws -> NetWorthEntryRecord {
        guard let entry = session.model.netWorthEntry(id: id) else { throw BudgieIntentError.notFound }
        return entry
    }
}

/// Every readable account in stored order (`data.netWorthEntries`; a
/// deleted account is removed from the store, so all are live).
struct AccountQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    init() {}

    @MainActor
    func entities(for identifiers: [AccountEntity.ID]) async throws -> [AccountEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        let accounts = Self.accounts(session.model)
        return identifiers.compactMap { id in accounts.first { $0.id == id }.map(AccountEntity.init) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [AccountEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return NameMatch.rank(string, Self.accounts(session.model), name: \.name).map(AccountEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [AccountEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return Self.accounts(session.model).map(AccountEntity.init)
    }

    @MainActor
    static func accounts(_ model: AppModel) -> [NetWorthEntryRecord] { model.data?.netWorthEntries ?? [] }
}
