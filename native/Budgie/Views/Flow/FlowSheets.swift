import BudgieCore
import SwiftUI

// MARK: - Range sheet

/// 'CHART RANGE' (`_showRangePicker`, hp:439-496, tiles hp:1188-1220) in the
/// sheet pattern (REDESIGN_PLAN 4.3): the eyebrow, then one row per option
/// (3, 6, 12 months) in a card with hairlines between them; the selected
/// row has an accent check. Picking reports the choice; the caller gives
/// the selection haptic and closes the sheet.
struct RangeSheet: View {
    let selected: Int
    let onPick: (Int) -> Void

    var body: some View {
        let options = CashFlowMath.rangeOptions
        VStack(alignment: .leading, spacing: 0) {
            Text("CHART RANGE")
                .textStyle(.eyebrow)
                .foregroundStyle(BudgieColor.textSecondary)
                .accessibilityAddTraits(.isHeader)
                .padding(.horizontal, Metrics.spacingXS)
            OptionListCard(count: options.count) { index in
                OptionRow(
                    title: "Up to \(options[index]) active months", selected: options[index] == selected,
                    boldWhenSelected: true, identifier: "flow.range.\(options[index])"
                ) {
                    onPick(options[index])
                }
            }
            .padding(.top, 12)
        }
        .padding(EdgeInsets(top: 12, leading: Metrics.pageHorizontal, bottom: Metrics.spacingL, trailing: Metrics.pageHorizontal))
        .frame(maxWidth: .infinity, alignment: .leading)
        // 12, the eyebrow line, 12, the card (2, 48pt rows with 1pt
        // hairlines, 2, the border), 24.
        .budgieSheetFit(estimate: 12 + 14 + 12 + (4 + CGFloat(options.count) * 49 - 1 + 2) + Metrics.spacingL)
    }
}

// MARK: - Month detail sheet

/// A tapped bar's month (`_showMonthDetailsBottomSheet`, hp:498-620) in the
/// sheet pattern (REDESIGN_PLAN 4.3): the bar-chart tile in the net colour
/// beside the `yMMMM` title, the net on the feature card, then the Income
/// and Expenses rows in a card. A snapshot of the tapped entry; no actions.
struct MonthDetailSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let detail: CashFlowMath.MonthDetail
    let formatter: MoneyFormatter

    var body: some View {
        let netColor = NetAmount(detail.net).isDeficit ? BudgieColor.danger : BudgieColor.income
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 14) {
                if !textSize.isAccessibilitySize {
                    IconTile(symbol: "chart.bar.fill", color: netColor, size: 44)
                }
                Text(detail.title)
                    .sheetTitleStyle()
                    .frame(maxWidth: .infinity, alignment: .leading)
                CloseButton { dismiss() }
                    .accessibilityIdentifier("flow.monthDetail.close")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            net.padding(.top, 18)
            GlowCard(padding: 0) {
                VStack(spacing: 0) {
                    MonthDetailRow(label: "Income", amount: detail.incomeText(formatter), color: BudgieColor.income)
                    Hairline()
                    MonthDetailRow(label: "Expenses", amount: detail.expensesText(formatter), color: BudgieColor.textPrimary)
                }
                .padding(.horizontal, Metrics.spacingM)
                .padding(.vertical, Metrics.spacingXXS)
            }
            .padding(.top, Metrics.spacingM)
        }
        .padding(EdgeInsets(top: 12, leading: Metrics.pageHorizontal, bottom: Metrics.spacingL, trailing: Metrics.pageHorizontal))
        // A container: the identifier must not replace the rows' elements.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("flow.monthDetail")
        // 12, the 44pt tile, 18, the feature card (18 + 17 + 44 + 18 + 2),
        // 16, the rows card (2 + two 48pt rows + 1 + 2 + 2), 24.
        .budgieSheetFit(estimate: 12 + 44 + 18 + (18 + 17 + 44 + 18 + 2) + 16 + (2 + 96 + 1 + 2 + 2) + 24)
    }

    /// The net on the feature card: "Net cash flow" and `formatSigned(net)`,
    /// `featureAmount` (or `featureDanger` when negative). One element,
    /// "Net cash flow" with the amount as its value.
    private var net: some View {
        let amount = NetAmount(detail.net)
        let text = amount.text(formatter, plusForPositive: false)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Net cash flow")
                .textStyle(.featureLabel)
                .foregroundStyle(BudgieColor.featureSecondary)
            Text(text)
                .textStyle(.featureTotal)
                .foregroundStyle(amount.isDeficit ? BudgieColor.featureDanger : BudgieColor.featureAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .featureCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Net cash flow")
        .accessibilityValue(text)
    }
}

/// `_MonthDetailTile` (hp:1137-1186) as a row: the label (15) and the
/// amount (mono 14 w600, income in `income`, expenses in the text colour),
/// at least 48 tall. One element, the label with the amount as its value.
private struct MonthDetailRow: View {
    let label: String
    let amount: String
    let color: Color

    var body: some View {
        RowOrColumn(rowSpacing: 12, columnSpacing: Metrics.spacingXS, spreads: true) {
            Text(label)
                .textStyle(.sheetRowLabel)
                .foregroundStyle(BudgieColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(amount)
                .textStyle(.sheetRowValue)
                .foregroundStyle(color)
                .moneyLine()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .frame(minHeight: Metrics.formRowHeight)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
        .accessibilityValue(amount)
        .accessibilityAddTraits(.isStaticText)
    }
}
