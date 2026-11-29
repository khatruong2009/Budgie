import AppIntents
import Foundation
import Observation

// Budgie's App Shortcuts (APP_INTENTS_PLAN section 6): the Siri phrases,
// the Spotlight and Shortcuts app tiles, and the actions the Action button
// offers, with no setup by the user.
//
// The system allows at most 10 App Shortcuts per app, and every phrase
// must name the app through `\(.applicationName)` (the display name
// "Budgie"). English only, as the app. Titles and symbols follow the app's
// own copy: the quick actions' for the three add actions, the tab bar's
// for the reads.
//
// Phrases are read at build time by the App Intents metadata processor, so
// each intent is built with a literal initialiser (`LogTransactionIntent(type:)`),
// never through a closure or a computed value.

struct BudgieShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        // 1. Log an expense in the background; Siri asks for the amount.
        AppShortcut(
            intent: LogTransactionIntent(type: .expense),
            phrases: [
                "Log an expense in \(.applicationName)",
                "Add an expense to \(.applicationName)",
                "Log spending in \(.applicationName)",
            ],
            shortTitle: "Log Expense",
            systemImageName: "minus.circle.fill")

        // 2. Log income in the background.
        AppShortcut(
            intent: LogTransactionIntent(type: .income),
            phrases: [
                "Log income in \(.applicationName)",
                "Add income to \(.applicationName)",
            ],
            shortTitle: "Log Income",
            systemImageName: "plus.circle.fill")

        // 3. Voice entry stays in the foreground (FULL_APP_PLAN section 6).
        AppShortcut(
            intent: AddByVoiceIntent(),
            phrases: [
                "Add a transaction by voice in \(.applicationName)",
                "Speak a transaction in \(.applicationName)",
            ],
            shortTitle: "Add by Voice",
            systemImageName: "mic.circle.fill")

        // 4. Home's safe-to-spend card.
        AppShortcut(
            intent: GetSafeToSpendIntent(),
            phrases: [
                "What's safe to spend in \(.applicationName)",
                "How much can I spend in \(.applicationName)",
            ],
            shortTitle: "Safe to Spend",
            systemImageName: "dollarsign.circle")

        // 5. This month's income, expenses and net.
        AppShortcut(
            intent: GetMonthSummaryIntent(),
            phrases: [
                "How am I doing this month in \(.applicationName)",
                "Show this month in \(.applicationName)",
            ],
            shortTitle: "This Month",
            systemImageName: "chart.bar")

        // 6. Add money to a goal. The parameterised phrase lists one entry
        // per goal (`GoalQuery.suggestedEntities`), refreshed by
        // `ShortcutParameterRefresh` whenever the goals change; the plain
        // phrase lets Siri ask which goal.
        AppShortcut(
            intent: AddToGoalIntent(),
            phrases: [
                "Add money to \(\.$goal) in \(.applicationName)",
                "Save toward \(\.$goal) in \(.applicationName)",
                "Add money to a goal in \(.applicationName)",
            ],
            shortTitle: "Add to Goal",
            systemImageName: "flag")

        // 7. Record an account's balance for this month.
        AppShortcut(
            intent: UpdateAccountBalanceIntent(),
            phrases: [
                "Update \(\.$account) in \(.applicationName)",
                "Update an account balance in \(.applicationName)",
            ],
            shortTitle: "Update Balance",
            systemImageName: "building.columns")

        // 8. The Worth hero: net worth and the change since last month.
        AppShortcut(
            intent: GetNetWorthIntent(),
            phrases: [
                "What's my net worth in \(.applicationName)",
                "Show my net worth in \(.applicationName)",
            ],
            shortTitle: "Net Worth",
            systemImageName: "chart.line.uptrend.xyaxis")

        // 9. The latest 20 transactions, newest first (the search's
        // defaults). Refused with App Lock on, with an offer to open Budgie.
        AppShortcut(
            intent: FindTransactionsIntent(),
            phrases: [
                "Show my recent transactions in \(.applicationName)",
                "Find transactions in \(.applicationName)",
            ],
            shortTitle: "Recent Transactions",
            systemImageName: "list.bullet")
    }

    /// The tile colour in the Shortcuts app and Spotlight. Navy is the
    /// nearest system tile to the app's dark indigo (the launch screen and
    /// the dark primary colour).
    static var shortcutTileColor: ShortcutTileColor { .navy }
}

// MARK: - Parameter refresh

/// Keeps the parameterised phrases ("Add money to Holiday in Budgie",
/// "Update Savings in Budgie") in step with the stored goals and accounts
/// (plan section 6).
///
/// iOS reads the phrase parameters from `GoalQuery` and `AccountQuery`
/// only when told to (`updateAppShortcutParameters()`). One watcher on the
/// model does it instead of a call in every mutation path: it covers the
/// Goals and Worth screens, the intents, a backup restore and a CSV import
/// alike, without touching any of them.
///
/// It calls once when bootstrap first reaches `.ready` (the store's names
/// are readable then), and after that only when the list the phrases show
/// changes: a goal or account added, renamed, deleted, or a goal completed
/// (which moves it down `GoalQuery`'s order). A balance, an allocation that
/// does not complete the goal, or any transaction change leaves it alone,
/// so this runs once per saved change that matters, never per render.
@MainActor
enum ShortcutParameterRefresh {
    /// What the phrases are built from: goal and account names in the
    /// queries' order, with what their display shows.
    struct Signature: Equatable {
        var goals: [GoalEntity]
        var accounts: [AccountEntity]

        /// Main actor: the enclosing enum's isolation does not reach a
        /// nested type, and the model and `AccountQuery.accounts` are
        /// main actor-isolated. Only the initializer is isolated, so the
        /// synthesized `==` stays nonisolated for `Equatable`.
        @MainActor
        init(_ model: AppModel) {
            goals = model.savingsGoals.map(GoalEntity.init)
            accounts = AccountQuery.accounts(model).map(AccountEntity.init)
        }
    }

    /// Whether `watch` has started (it runs once per process).
    private static var isWatching = false

    /// Starts watching `model` for the life of the process. Called from
    /// `IntentRuntime.registerDependencies()` at launch, with the app's one
    /// model; later calls do nothing.
    static func watch(_ model: AppModel) {
        guard !isWatching else { return }
        isWatching = true
        Task { @MainActor in
            var last: Signature?
            while true {
                if model.phase == .ready {
                    let current = Signature(model)
                    if current != last {
                        last = current
                        BudgieShortcuts.updateAppShortcutParameters()
                    }
                }
                // One-shot tracking: resumes after the next change of the
                // phase or of the data (the main actor finishes the change
                // before this task runs again), then the loop re-arms it.
                // A bootstrap that stays blocked simply never resumes it.
                await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
                    withObservationTracking {
                        _ = model.phase
                        _ = model.data
                    } onChange: {
                        continuation.resume()
                    }
                }
            }
        }
    }
}
