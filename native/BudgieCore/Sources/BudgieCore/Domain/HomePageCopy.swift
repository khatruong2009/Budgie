import Foundation

/// The text Home shows, computed from numbers and a `MoneyFormatter`, so the
/// views and the parity tests share one definition (Flutter computes all of
/// this inline in `SpendingPage`'s private widgets, spending_page.dart).
/// Each function cites the Flutter lines it mirrors.
extension HomeSummary {
    /// `_SafeToSpendCard.build` (:1234-1255).
    public struct SafeToSpendCard: Equatable, Sendable {
        public let isOver: Bool
        public let title: String
    }

    public static func safeToSpendCard(_ breakdown: SafeToSpendBreakdown) -> SafeToSpendCard {
        let isOver = breakdown.isOverCommitted
        return SafeToSpendCard(isOver: isOver, title: isOver ? "Projected shortfall" : "Safe to spend")
    }

    /// `_showSafeToSpendBreakdown` (:362-446) with `_BreakdownRow` (:1330-1385):
    /// the title, blurb, rows and total, in order.
    public struct BreakdownSheet: Sendable {
        public let title: String
        public let blurb: String
        /// The six rows, label then signed value.
        public let rows: [(label: String, value: String)]
        public let totalLabel: String
        public let totalValue: String
    }

    public static func breakdownSheet(_ breakdown: SafeToSpendBreakdown, formatter: MoneyFormatter) -> BreakdownSheet {
        let isOver = breakdown.isOverCommitted
        let title = isOver ? "Projected shortfall" : "Safe to spend"
        /// `_BreakdownRow`: negated unless `positive`, "+" only on positive non-total rows.
        func value(_ v: Double, positive: Bool = false, emphasized: Bool = false) -> String {
            formatter.formatSigned(positive ? v : -v, plusForPositive: positive && !emphasized)
        }
        return BreakdownSheet(
            title: title,
            blurb: isOver
                ? "What you have spent and reserved for the rest of this month is more than the income you expect."
                : "A forward-looking estimate for the rest of this month.",
            rows: [
                ("Income recorded", value(breakdown.actualIncome, positive: true)),
                ("Income still expected", value(breakdown.expectedIncome, positive: true)),
                ("Expenses recorded", value(breakdown.actualExpenses)),
                ("Upcoming recurring bills", value(breakdown.upcomingRecurringExpenses)),
                ("Flexible budget reserve", value(breakdown.flexibleBudgetReserve)),
                ("Suggested goal contributions", value(breakdown.plannedGoalContributions)),
            ],
            totalLabel: title,
            totalValue: value(isOver ? breakdown.overCommitment : breakdown.safeToSpend, positive: true, emphasized: true))
    }

    /// `_BudgetsCard` add row subtitle (:1577-1579).
    public static func addBudgetSubtitle(hasBudgets: Bool) -> String {
        hasBudgets ? "Set a limit for another category" : "No monthly limits yet"
    }

    /// `_RecentActivityRow` (:1759-1767, 1795, 1806): title and the
    /// signed amount ("+" on income, "-" on expense).
    public static func recentRow(_ record: TransactionRecord, formatter: MoneyFormatter) -> (title: String, amount: String) {
        let isIncome = record.type == .income
        return (
            record.description.isEmpty ? "Transaction" : record.description,
            formatter.formatSigned(isIncome ? record.amount : -record.amount, plusForPositive: true)
        )
    }
}
