import AppIntents
import BudgieCore

/// A transaction tag for an intent's parameter (APP_INTENTS_PLAN 5.6).
/// Transactions store tag ids, so the id is what an intent passes on.
struct TagEntity: AppEntity, Identifiable, Hashable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Tag")
    }

    static var defaultQuery: TagQuery { TagQuery() }

    let id: String
    let name: String

    init(_ tag: TransactionTagRecord) {
        id = tag.id
        name = tag.name
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", image: DisplayRepresentation.Image(systemName: "tag"))
    }

    /// The tag's id if it still exists, else `.notFound` (a deleted tag
    /// would leave a dangling id on the transaction).
    @MainActor
    func resolve(in session: IntentSession) throws -> String {
        guard session.model.tags.contains(where: { $0.id == id }) else { throw BudgieIntentError.notFound }
        return id
    }
}

/// `model.tags` in stored order (the form's chips).
struct TagQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    init() {}

    @MainActor
    func entities(for identifiers: [TagEntity.ID]) async throws -> [TagEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        let tags = session.model.tags
        return identifiers.compactMap { id in tags.first { $0.id == id }.map(TagEntity.init) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [TagEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return NameMatch.rank(string, session.model.tags, name: \.name).map(TagEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [TagEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return session.model.tags.map(TagEntity.init)
    }
}
