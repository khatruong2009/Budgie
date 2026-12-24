import BudgieCore
import SwiftUI

/// Record savings (`_AllocationDialog`, savings_goals_page.dart:1219-1400). The
/// amount must be above 0; there is no upper limit (over-funding is allowed).
///
/// "Finish goal" fills the remainder rounded to cents, as Flutter, but while
/// the field still reads that text `finishAmount` is saved (the remainder,
/// nudged up where `current + remainder` rounds below the target), so the
/// goal always completes (Flutter can fall a fraction of a cent short).
struct AllocationDialog: View {
    let goal: SavingsGoalRecord
    let formatter: MoneyFormatter
    let busy: Bool
    let onCancel: () -> Void
    let onSubmit: (Double) -> Void

    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State private var focusRequest: FieldFocus?
    @State private var text = ""
    @State private var error: String?
    @State private var chipTaps = 0

    var body: some View {
        let scrollingActions = textSize >= .xxLarge || verticalSize == .compact
        VStack(spacing: 0) {
            DialogScroll {
                VStack(alignment: .leading, spacing: 12) {
                    DialogTitle(text: "Record savings", centersLines: false)
                    Text(goal.name).textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                    Text("Updates this goal only. No transfer or expense.")
                        .textStyle(.sheetBlurb).foregroundStyle(BudgieColor.textSecondary)
                    BudgieField(
                        title: "Savings amount", text: $text, prompt: "0.00",
                        symbol: AmountInput.currencySymbolName(formatter), keyboard: .decimalPad,
                        error: error, autofocus: !scrollingActions)
                    progressPreview
                    if formatter.hideBalances {
                        Text("Quick amounts and Finish goal are hidden while balances are hidden.")
                            .textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
                    } else {
                        FlowLayout(spacing: Metrics.spacingS) {
                            quickChip(25, identifier: "goals.allocate.chip.25")
                            quickChip(100, identifier: "goals.allocate.chip.100")
                            if goal.remainingAmount > 0 {
                                chip("Finish goal", spoken: "Finish goal", fill: goal.finishAmount, identifier: "goals.allocate.chip.finish")
                            }
                        }
                    }
                    if scrollingActions { actions }
                }
            }
            if !scrollingActions { actions }
        }
        .validationFocus(focusRequest)
        .disabled(busy)
        .onChange(of: text) { _, _ in error = nil }
        .sensoryFeedback(.selection, trigger: chipTaps)
    }

    private var actions: some View {
        DialogButtons(
            cancelId: "goals.allocate.cancel", submitTitle: "Record savings", submitId: "goals.allocate.submit",
            busy: busy, top: 14, cancel: onCancel, submit: submit)
    }

    private var progressPreview: some View {
        let figures = Self.preview(
            saved: goal.currentAmount, adding: amount, target: goal.targetAmount, formatter: formatter)
        let spoken = formatter.hideBalances ? "Balances hidden" : figures.map(\.spoken).joined(separator: ", ")
        return RowOrColumn(rowSpacing: 12, columnSpacing: Metrics.spacingS, spreads: true) {
            ForEach(figures, id: \.label) { figure in
                VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
                    Text(figure.label).textStyle(.captionStrong).foregroundStyle(BudgieColor.textSecondary)
                    Text(figure.value).textStyle(.sheetRowValue).moneyLine()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .foregroundStyle(BudgieColor.textPrimary)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Savings progress")
        .accessibilityValue(spoken)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityIdentifier("goals.allocate.preview")
    }

    struct Figure {
        let label: String
        let value: String
        var spoken: String { "\(label) \(value)" }
    }

    static func preview(saved: Double, adding: Double?, target: Double, formatter: MoneyFormatter) -> [Figure] {
        var figures = [Figure(label: "Now", value: formatter.format(saved))]
        if let adding, adding > 0, (saved + adding).isFinite {
            figures.append(Figure(label: "After saving", value: formatter.format(saved + adding)))
        }
        figures.append(Figure(label: "Goal", value: formatter.format(target)))
        return figures
    }

    private func quickChip(_ amount: Double, identifier: String) -> some View {
        let label = formatter.format(amount)
        return chip(label, spoken: "Fill amount \(label)", fill: amount, identifier: identifier)
    }

    /// A quick amount: fills `fill` to cents, replacing the text.
    private func chip(_ label: String, spoken: String, fill: Double, identifier: String) -> some View {
        Button {
            chipTaps += 1
            text = formatter.formatNumber(fill, decimalDigits: 2)
        } label: {
            Text(label)
                .textStyle(.noteStrong)
                .foregroundStyle(BudgieColor.textPrimary)
                .padding(.horizontal, 14 + Metrics.borderThin)
                .padding(.vertical, 9 + Metrics.borderThin)
                .background(BudgieColor.chipSurface, in: Capsule())
                .overlay(Capsule().strokeBorder(BudgieColor.cardBorder, lineWidth: 1))
                // The chip draws 36pt tall; the tap area is 44.
                .tapArea(vertical: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spoken)
        .accessibilityHint("Fills the savings amount")
        .accessibilityIdentifier(identifier)
    }

    /// `finishAmount` while the field reads the Finish goal text, else the
    /// parsed amount; nil unless above 0.
    private var amount: Double? {
        let finish = goal.finishAmount
        if !formatter.hideBalances, finish > 0, text == formatter.formatNumber(finish, decimalDigits: 2) { return finish }
        return AmountParser.parse(text, formatter: formatter).flatMap { $0 > 0 ? $0 : nil }
    }

    private func submit() {
        guard !busy else { return }
        guard let amount, (goal.currentAmount + amount).isFinite else {
            let message = "Enter an amount greater than 0"
            focusRequest = FieldFocus("Savings amount")
            error = message
            AccessibilityNotification.Announcement(message).post()
            return
        }
        error = nil
        onSubmit(amount)
    }
}
