import BudgieCore
import SwiftUI

/// Keep the active-month calculation and baseline. The selected amount lives
/// outside the plot so a long amount at either edge remains fully readable.
struct NetCashFlowCard: View {
    let window: [MonthCashFlow]
    let selectedMonth: DartDateTime
    let formatter: MoneyFormatter
    let onSelect: (MonthCashFlow) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Net cash flow")
                    .textStyle(.cardTitle)
                    .foregroundStyle(BudgieColor.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if window.isEmpty {
                    FlowEmptyMessage(text: "No cash flow data yet.")
                } else if typeSize.isAccessibilitySize {
                    ForEach(window.reversed(), id: \.month) { entry in
                        Button {
                            onSelect(entry)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(DartDateFormat.yMMMM(entry.month)).textStyle(.rowTitle)
                                Text(NetAmount(entry.net).text(formatter)).textStyle(.sheetRowValue).moneyLine()
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .foregroundStyle(BudgieColor.accent)
                            .multilineTextAlignment(.leading)
                            .contentShape(Rectangle())
                        }
                        .accessibilityHint("Shows the month's income and expenses")
                        .accessibilityIdentifier("flow.bar.\(DartDateFormat.yyyyMM(entry.month))")
                        Hairline()
                    }
                } else {
                    if let last = window.last {
                        let amount = NetAmount(last.net)
                        RowOrColumn(spreads: true) {
                            Text(DartDateFormat.yMMMM(last.month)).textStyle(.noteStrong)
                                .foregroundStyle(BudgieColor.textSecondary)
                            Text(amount.text(formatter)).textStyle(.sheetRowValue).moneyLine()
                                .foregroundStyle(amount.isDeficit ? BudgieColor.danger : BudgieColor.textPrimary)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    NetCashFlowBars(window: window, selectedMonth: selectedMonth, formatter: formatter, onSelect: onSelect)
                    Text("Tap a month to see income and expenses.")
                        .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("flow.netCashFlow")
    }
}

private struct NetCashFlowBars: View {
    let window: [MonthCashFlow]
    let selectedMonth: DartDateTime
    let formatter: MoneyFormatter
    let onSelect: (MonthCashFlow) -> Void
    @ScaledMetric(relativeTo: .caption) private var minimumWidth: CGFloat = 48
    @ScaledMetric(relativeTo: .caption) private var axisHeight: CGFloat = 38

    var body: some View {
        GeometryReader { proxy in
            let count = CGFloat(window.count)
            let width = max(proxy.size.width, count * max(44, minimumWidth))
            let layout = CashFlowMath.barLayout(window, selectedMonth: selectedMonth, availableWidth: width)
            let column = width / count
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: 0) {
                    ForEach(layout.bars, id: \.entry.month) { bar in
                        barButton(bar, column: column, width: layout.barWidth)
                    }
                }
                .background(alignment: .top) {
                    BudgieColor.chartBaseline.frame(height: 1).offset(y: CashFlowMath.barBaselineY)
                }
            }
            .defaultScrollAnchor(.trailing)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        }
        .frame(height: 160 + axisHeight + 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Net cash flow by month")
    }

    private func barButton(_ bar: CashFlowMath.Bar, column: CGFloat, width: CGFloat) -> some View {
        let amount = NetAmount(bar.entry.net)
        let color = amount.isDeficit ? BudgieColor.danger : BudgieColor.income
        let signed = amount.text(formatter)
        return HapticButton(action: { onSelect(bar.entry) }) {
            VStack(spacing: 0) {
                RoundedRectangle(cornerRadius: CashFlowMath.barCornerRadius)
                    .fill(bar.isCurrent ? color : color.opacity(0.7))
                    .frame(width: width, height: CGFloat(bar.height))
                    .offset(y: bar.top)
                    .frame(width: column, height: 160, alignment: .top)
                VStack(spacing: 1) {
                    Text(bar.monthLabel).textStyle(.monoMonth)
                    Text(DartDateFormat.y(bar.entry.month)).textStyle(.note)
                }
                .foregroundStyle(bar.isCurrent ? BudgieColor.textPrimary : BudgieColor.textSecondary)
                .frame(height: axisHeight)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(DartDateFormat.yMMMM(bar.entry.month)), net \(signed)")
        .accessibilityAddTraits(bar.isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityHint("Shows the month's income and expenses")
        .accessibilityIdentifier("flow.bar.\(DartDateFormat.yyyyMM(bar.entry.month))")
    }
}
