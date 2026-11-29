import BudgieCore
import Foundation

// The model helpers the read intents need (APP_INTENTS_PLAN 5.4). Each one
// calls the function the matching screen calls, with the same inputs, so a
// read gives the number the app would show: no new calculation, and so no
// new fixture.

extension AppModel {
    /// The ledger as of the data in memory now. `ledger` is rebuilt off the
    /// main thread after every change (`transactionsChanged`), so a read
    /// that runs right after another action of the same shortcut logged or
    /// deleted a transaction could see the index from before it. A row
    /// count that differs from the data's means a rebuild is still in
    /// flight; the index is then built here the way bootstrap builds the
    /// first one (detached, awaited), and `ledger` itself is left to the
    /// rebuild already running.
    ///
    /// An edit that keeps the count (an amount changed a moment ago) is not
    /// detected: the rebuild lands within milliseconds, and checking every
    /// row would cost what a rebuild costs.
    func intentLedger() async -> LedgerIndex {
        guard let transactions = data?.transactions else { return ledger }
        if ledger.newestFirst.count == transactions.count { return ledger }
        let calendar = self.calendar
        return await Task.detached(priority: .userInitiated) {
            LedgerIndex.build(transactions, calendar: calendar)
        }.value
    }

    /// Home's safe-to-spend card (`HomeView.content`), for the current
    /// month instead of the selected one: the same `SafeToSpend.calculate`
    /// call with the same inputs, `now` as both the as-of day and the wall
    /// clock. Nil without loaded data.
    func intentSafeToSpend() -> SafeToSpendBreakdown? {
        guard let data else { return nil }
        let now = self.now
        return SafeToSpend.calculate(
            transactions: data.transactions, templates: data.templates, budgetLimits: data.budgetLimits,
            savingsGoals: data.savingsGoals, month: calendar.month(of: now), asOf: now, wallClock: now, calendar: calendar)
    }
}
