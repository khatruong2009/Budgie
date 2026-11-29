import AppIntents
import BudgieCore

/// A savings goal for an intent's parameter (APP_INTENTS_PLAN 5.6): id and
/// name only. Saved and target amounts are never part of the display, so
/// goal names may show in Shortcuts' editor while App Lock is on and
/// nothing about the money leaves the app (section 4).
struct GoalEntity: AppEntity, Identifiable, Hashable, Sendable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Goal")
    }

    static var defaultQuery: GoalQuery { GoalQuery() }

    let id: String
    let name: String
    let isCompleted: Bool

    init(_ goal: SavingsGoalRecord) {
        self.init(goal, hidesCompletion: false)
    }

    /// With `hidesCompletion` the display leaves out "Completed": a write
    /// that confirms without amounts (App Lock on, Q1) returns the goal
    /// this way, since Siri and Shortcuts show the returned value and the
    /// completion would tell a locked phone's listener the goal's progress.
    init(_ goal: SavingsGoalRecord, hidesCompletion: Bool) {
        id = goal.id
        name = goal.name
        isCompleted = hidesCompletion ? false : goal.isCompleted
    }

    var displayRepresentation: DisplayRepresentation {
        let subtitle: LocalizedStringResource? = isCompleted ? "Completed" : nil
        return DisplayRepresentation(title: "\(name)", subtitle: subtitle, image: DisplayRepresentation.Image(systemName: "flag"))
    }

    /// The goal as stored now, or `.notFound` when it was deleted since the
    /// shortcut was built. A rename keeps the id, so it still resolves.
    @MainActor
    func resolve(in session: IntentSession) throws -> SavingsGoalRecord {
        guard let goal = session.model.savingsGoals.first(where: { $0.id == id }) else { throw BudgieIntentError.notFound }
        return goal
    }
}

/// The Goals tab's list (`model.savingsGoals`: incomplete first, then
/// target date), which is also the suggestion order.
struct GoalQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    init() {}

    @MainActor
    func entities(for identifiers: [GoalEntity.ID]) async throws -> [GoalEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        let goals = session.model.savingsGoals
        return identifiers.compactMap { id in goals.first { $0.id == id }.map(GoalEntity.init) }
    }

    @MainActor
    func entities(matching string: String) async throws -> [GoalEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return NameMatch.rank(string, session.model.savingsGoals, name: \.name).map(GoalEntity.init)
    }

    @MainActor
    func suggestedEntities() async throws -> [GoalEntity] {
        guard let session = try await IntentRuntime.queryStart(model, for: .names) else { return [] }
        return session.model.savingsGoals.map(GoalEntity.init)
    }
}
