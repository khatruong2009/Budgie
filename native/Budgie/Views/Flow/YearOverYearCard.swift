import BudgieCore
import SwiftUI

/// Years and values label the tracks directly. A missing month has no
/// percentage change and no track, unlike a recorded zero.
struct YearOverYearCard: View {
    let yoy: CashFlowMath.YearOverYear
    @Environment(AppModel.self) private var model

    var body: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: Metrics.spacingM) {
                Text("Year over year").textStyle(.cardTitle)
                    .foregroundStyle(BudgieColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                comparison("Income", row: yoy.income, favorable: yoy.incomeDeltaIsGood)
                Hairline()
                comparison("Expenses", row: yoy.expenses, favorable: !yoy.expenseDeltaIsBad)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("flow.yoy")
    }

    private func comparison(_ label: String, row: CashFlowMath.YearOverYearRow, favorable: Bool) -> some View {
        let current = model.ledger.summary(forMonth: yoy.currentMonth).transactionCount > 0
        let previous = model.ledger.summary(forMonth: yoy.previousMonth).transactionCount > 0
        return VStack(alignment: .leading, spacing: Metrics.spacingS) {
            RowOrColumn(spreads: true) {
                Text(label).textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                if current && previous {
                    Text(row.previous == 0 && row.current == 0 ? "No change" : row.deltaLabel)
                        .textStyle(.footnoteBold)
                        .foregroundStyle(favorable ? BudgieColor.income : BudgieColor.danger)
                }
            }
            track(yoy.currentMonth, recorded: current, amount: row.current, fraction: row.thisYearFraction,
                  color: BudgieColor.accent)
            track(yoy.previousMonth, recorded: previous, amount: row.previous, fraction: row.lastYearFraction,
                  color: BudgieColor.comparison)
        }
        .accessibilityElement(children: .combine)
    }

    private func track(_ month: DartDateTime, recorded: Bool, amount: Double, fraction: Double, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            RowOrColumn(spreads: true) {
                Text(FlowPeriod.label(month)).textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                Text(recorded ? model.moneyFormatter.format(amount) : "No entries")
                    .textStyle(recorded ? .sheetRowValue : .note)
                    .moneyLine()
                    .foregroundStyle(recorded ? BudgieColor.textPrimary : BudgieColor.textSecondary)
            }
            if recorded {
                GlowProgressBar(value: fraction, height: 10, color: color, track: BudgieColor.track)
                    .accessibilityHidden(true)
            }
        }
    }
}
