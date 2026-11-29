import AppIntents
import BudgieCore
import Foundation

// The goal intents of APP_INTENTS_PLAN 5.3: add money to a goal and add a
// goal, in the background. Both are writes (section 4): they run with App
// Lock on and then confirm without amounts or totals (Q1). Each validates
// with the Goals tab's own copy (`AllocationDialog`, `GoalFormDialog`),
// then calls the existing `AppModel` mutation, so the store sees exactly
// what the dialog would have written.
//
// The App Shortcuts' goal phrases ("Add money to Holiday", plan section 6)
// follow a saved change by themselves: `ShortcutParameterRefresh`
// (`BudgieShortcuts.swift`) watches the model and refreshes them once per
// change of the goal list, whichever screen or intent made it.

// MARK: - Add money

/// Adds money to a goal without opening Budgie (plan 5.3, P1). Like the
/// Goals tab's "Add money" it creates no transaction. When the amount
/// completes the goal the dialog says so; the in-app celebration is not
/// shown.
struct AddToGoalIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Money to Goal"
    static var description: IntentDescription {
        IntentDescription(
            "Adds money to a savings goal in Budgie. No transaction is created, as in the app.",
            categoryName: "Goals")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Goal")
    var goal: GoalEntity

    @Parameter(title: "Amount")
    var amount: Double

    static var parameterSummary: some ParameterSummary {
        Summary("Add \(\.$amount) to \(\.$goal)")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<GoalEntity> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        let goal = try self.goal.resolve(in: session)
        let amount = try GoalIntentSupport.allocationAmount(self.amount, to: goal)
        // As the Goals tab: decided on the goal as it was before the
        // allocation (`willComplete(allocating:)`), not on the model's own
        // `current + amount >= target`, which can differ by rounding.
        let completes = goal.willComplete(allocating: amount)

        // `.rejected` here means the goal went between the resolve and the
        // write (nothing was written): `.notFound`.
        try IntentRuntime.requireSaved(await session.model.allocateToSavingsGoal(id: goal.id, amount: amount), rejection: nil)

        let updated = session.model.savingsGoals.first { $0.id == goal.id } ?? goal
        let dialog: String
        if session.confirmsWithoutAmounts {
            // Q1: nothing about the money, completion included (it would
            // tell a locked phone's listener the goal's progress), in the
            // dialog and in the returned entity's display.
            dialog = "Added to Budgie."
        } else if completes {
            dialog = "Added \(session.money(amount)) to \(goal.name). That completes the goal."
        } else {
            dialog = "Added \(session.money(amount)) to \(goal.name)."
        }
        // Q1 also covers the returned value: its display would say
        // "Completed".
        let entity = GoalEntity(updated, hidesCompletion: session.confirmsWithoutAmounts)
        return .result(value: entity, dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Add a goal

/// Adds a savings goal without opening Budgie (plan 5.3, P3), validated as
/// the goal form's "Add" is. With no target date it takes the form's
/// default, six months from today.
struct AddGoalIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Savings Goal"
    static var description: IntentDescription {
        IntentDescription("Adds a savings goal to Budgie.", categoryName: "Goals")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Name")
    var name: String

    @Parameter(title: "Target")
    var target: Double

    /// Stored as its local day at midnight, as the form's date picker
    /// stores a picked day. Nil is the form's default (six months on).
    @Parameter(title: "Target Date")
    var targetDate: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Add goal \(\.$name) of \(\.$target)") {
            \.$targetDate
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<GoalEntity> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        // `GoalFormDialog.submit`'s validators and copy, in its order.
        let trimmed = DartString.trim(name)
        guard !trimmed.isEmpty else { throw BudgieIntentError.rejected("Name is required") }
        guard target > 0, target.isFinite else { throw BudgieIntentError.rejected("Enter a target greater than 0") }
        let date = try GoalIntentSupport.targetDate(session.day(targetDate), in: session)

        let goalCount = session.model.data?.savingsGoals.count ?? 0
        // `.rejected` cannot follow the checks above (blank name, target);
        // the form's copy covers it should the model's rule ever tighten.
        try IntentRuntime.requireSaved(
            await session.model.addSavingsGoal(name: trimmed, targetAmount: target, targetDate: date),
            rejection: "Enter a target greater than 0")

        // `addSavingsGoal` appends the new goal to the stored list; nothing
        // else runs between the write and this read (main actor).
        guard let goals = session.model.data?.savingsGoals, goals.count > goalCount, let added = goals.last else {
            throw BudgieIntentError.notSaved
        }
        let dialog: String
        if session.confirmsWithoutAmounts {
            dialog = "Added to Budgie."
        } else {
            dialog = "Added \(added.name), \(session.money(target)) by \(DartDateFormat.yMMMd(added.targetDate))."
        }
        return .result(value: GoalEntity(added), dialog: IntentDialog("\(dialog)"))
    }
}

// MARK: - Shared validation

@MainActor
enum GoalIntentSupport {
    /// `AllocationDialog.submit`: above 0 ("Enter an amount greater than
    /// 0", also for a non-finite value, which the dialog's parser never
    /// yields). A sum the store cannot hold would be refused by the model
    /// as if the goal were gone, so it is refused here with the add form's
    /// invalid-number copy instead. Over-funding is allowed, as in the app.
    static func allocationAmount(_ value: Double, to goal: SavingsGoalRecord) throws -> Double {
        guard value.isFinite, value > 0 else { throw BudgieIntentError.rejected("Enter an amount greater than 0") }
        guard (goal.currentAmount + value).isFinite else { throw BudgieIntentError.rejected("Please enter a valid number") }
        return value
    }

    /// The goal form's target date: nil is its default
    /// (`DateTime(y, m + 6, d)` of today), and a given day must fall in the
    /// date picker's range, January 1 last year through January 1 twenty
    /// years on (both inclusive), so a shortcut cannot store a date the
    /// form could not have picked.
    static func targetDate(_ day: DartDateTime?, in session: IntentSession) throws -> DartDateTime {
        let calendar = session.model.calendar
        let today = session.now.fields
        guard let day else { return calendar.date(today.year, today.month + 6, today.day) }
        let earliest = calendar.date(today.year - 1, 1, 1)
        let latest = calendar.date(today.year + 20, 1, 1)
        guard day >= earliest, day <= latest else {
            throw BudgieIntentError.rejected(
                "Choose a target date between \(DartDateFormat.yMMMd(earliest)) and \(DartDateFormat.yMMMd(latest)).")
        }
        return day
    }
}
