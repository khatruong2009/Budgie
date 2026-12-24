import BudgieCore
import SwiftUI

/// The breakdown behind Home's safe-to-spend card (`_showSafeToSpendBreakdown`,
/// spending_page.dart:362-446, 1330-1385), restyled per REDESIGN_PLAN 4.3:
/// title, blurb, the feature card holding the total, the six signed rows in
/// one card, and the footer. On the card colour with the grab handle, sized
/// to its content; the system adds the bottom safe area (Flutter's
/// `SafeArea`).
struct SafeToSpendSheet: View {
    let breakdown: SafeToSpendBreakdown
    let formatter: MoneyFormatter
    let onRecurring: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var showingExcluded = false
    @State private var editing: TransactionRecord?

    private static let blurb = TextSpec(face: .gabaritoRegular, size: 14, height: 1.4, relativeTo: .subheadline)
    private static let featureSubtitle = TextSpec(face: .gabaritoRegular, size: 13, height: 1.3, relativeTo: .footnote)

    var body: some View {
        let isOver = breakdown.isOverCommitted
        let sheet = HomeSummary.breakdownSheet(breakdown, formatter: formatter)
        let summary = SafeToSpendCard.summary(breakdown, formatter: formatter)
        // The six rows' amounts in `sheet.rows` order; a zero reads quietly.
        let amounts = [
            breakdown.actualIncome, breakdown.expectedIncome, breakdown.actualExpenses,
            breakdown.upcomingRecurringExpenses, breakdown.flexibleBudgetReserve, breakdown.plannedGoalContributions,
        ]
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .top, spacing: Metrics.spacingM) {
                Text(sheet.title)
                    .sheetTitleStyle()
                    .frame(maxWidth: .infinity, alignment: .leading)
                CloseButton { dismiss() }
                    .accessibilityIdentifier("safe.close")
            }
            Text(sheet.blurb)
                .textStyle(Self.blurb)
                .foregroundStyle(BudgieColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            cutoff
            total(sheet: sheet, subtitle: summary.detail, isOver: isOver)
                .padding(.top, 18)
            GlowCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(sheet.rows.indices, id: \.self) { index in
                        if index > 0 { Hairline() }
                        row(
                            sheet.rows[index].label, sheet.rows[index].value,
                            color: amounts[index] == 0
                                ? BudgieColor.textSecondary : index < 2 ? BudgieColor.income : BudgieColor.textPrimary)
                        if index == 3 {
                            Button(action: onRecurring) {
                                Label("View recurring transactions", systemImage: "repeat")
                                    .textStyle(.noteStrong)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(BudgieColor.accent)
                            .accessibilityIdentifier("safe.recurring")
                        }
                    }
                }
                .padding(.horizontal, Metrics.spacingM)
                .padding(.vertical, Metrics.spacingXXS)
            }
            .padding(.top, Metrics.spacingM)
            Text("The flexible reserve is what’s left of each category limit after recorded expenses and upcoming bills. Suggested goal contributions don’t move money.")
                .textStyle(.rowSubtitle)
                .foregroundStyle(BudgieColor.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(EdgeInsets(top: 14, leading: 4, bottom: 0, trailing: 4))
        }
        .padding(EdgeInsets(top: 12, leading: Metrics.pageHorizontal, bottom: 24, trailing: Metrics.pageHorizontal))
        .frame(maxWidth: .infinity, alignment: .leading)
        .budgieSheetFit(estimate: estimatedHeight + (breakdown.excludedCount > 0 ? 121 : 74))
        .sheet(isPresented: $showingExcluded) { excludedEntries }
    }

    private var cutoff: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(breakdown.cutoffLabel)
                .textStyle(.noteStrong)
                .foregroundStyle(BudgieColor.textPrimary)
                .accessibilityIdentifier("safe.cutoff")
            if let notice = breakdown.exclusionLabel {
                Button {
                    showingExcluded = true
                } label: {
                    Label(notice, systemImage: "clock")
                        .textStyle(.noteStrong)
                        .frame(minHeight: 44)
                }
                .foregroundStyle(BudgieColor.accent)
                .accessibilityIdentifier("safe.excluded")
            }
        }
        .padding(.top, 10)
    }

    private var excludedEntries: some View {
        let rows = model.ledger.newestFirst(inMonth: breakdown.month).filter { $0.record.date.isAfter(breakdown.asOf) }
        return NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text("The estimate includes entries through \(DartDateFormat.yMMMd(breakdown.asOf)) at \(DartDateFormat.jm(breakdown.asOf)). Monthly totals also include these later entries.")
                        .textStyle(.bodyMedium)
                        .foregroundStyle(BudgieColor.textSecondary)
                    if rows.isEmpty {
                        Text("No later entries in this month.")
                            .textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                    } else {
                        GlowCard(padding: Metrics.listCardPadding) {
                            LazyVStack(spacing: 0) {
                                ForEach(rows) { row in
                                    if row.id != rows.first?.id { Hairline() }
                                    excludedRow(row.record)
                                }
                            }
                        }
                    }
                }
                .padding(Metrics.pageHorizontal)
            }
            .foregroundStyle(BudgieColor.textPrimary)
            .background(BudgieColor.background)
            .navigationTitle("Excluded entries")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done") { showingExcluded = false } }
            .sheet(item: $editing) { TransactionFormView(mode: .edit($0)) }
        }
    }

    private func excludedRow(_ entry: TransactionRecord) -> some View {
        let expense = entry.type == .expense
        let type = expense ? "Expense" : "Income"
        let date = "\(DartDateFormat.yMMMd(entry.date)) · \(DartDateFormat.jm(entry.date))"
        let amount = formatter.formatSigned(expense ? -entry.amount : entry.amount, plusForPositive: true)
        return HapticButton(action: { editing = entry }) {
            TransactionRowLayout(
                titleLines: nil, title: entry.description, isRecurring: entry.isRecurring,
                subtitle: "\(type) · \(entry.category)\n\(date)", amount: amount,
                amountColor: expense ? BudgieColor.textPrimary : BudgieColor.income
            ) {
                IconTile(category: model.categoryInfo(named: entry.category, type: entry.type))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(entry.description.isEmpty ? type : entry.description)
        .accessibilityValue("\(type), \(entry.category), \(date), \(amount)")
        .accessibilityHint("Opens this entry for editing")
        .accessibilityIdentifier("safe.excluded.row")
    }

    /// The content's height at the default text size, so the sheet opens at
    /// its final height instead of resizing once measured: 12, the title,
    /// 6, the blurb (two lines when over), 18, the feature card (18, 17,
    /// 44, 17, 18), 16, the rows card (2, six 46pt rows with five hairlines,
    /// 2, plus the border), 14, the explanatory footer (about three lines
    /// at regular width), 24. Every line is `round(size * height)` (`textStyle`).
    private var estimatedHeight: CGFloat {
        let blurbLines: CGFloat = breakdown.isOverCommitted ? 2 : 1
        let footerLines: CGFloat = 3
        return 12 + 29 + 6 + blurbLines * 20 + 18 + (18 + 17 + 44 + 17 + 18 + 2) + 16 + (2 + 6 * 46 + 5 + 2 + 2) + 14
            + footerLines * TextSpec.rowSubtitle.lineHeight(scaledSize: TextSpec.rowSubtitle.size) + 24
    }

    /// The total, on the feature card: "Safe to spend" or "Projected
    /// shortfall", the figure (`featureDanger` for a shortfall) and the
    /// card's subtitle. One element for VoiceOver.
    private func total(sheet: HomeSummary.BreakdownSheet, subtitle: String, isOver: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(sheet.totalLabel)
                .textStyle(.featureLabel)
                .foregroundStyle(BudgieColor.featureSecondary)
            Text(sheet.totalValue)
                .textStyle(.featureTotal)
                .foregroundStyle(isOver ? BudgieColor.featureDanger : BudgieColor.featureAmount)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
            Text(subtitle)
                .textStyle(Self.featureSubtitle)
                .foregroundStyle(BudgieColor.featureSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .featureCard()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(sheet.totalLabel), \(sheet.totalValue). \(subtitle)")
        .accessibilityAddTraits(.isStaticText)
    }

    /// `_BreakdownRow`; the signed value text comes from `HomeSummary.breakdownSheet`.
    private func row(_ label: String, _ text: String, color: Color) -> some View {
        RowOrColumn(rowSpacing: 12, columnSpacing: Metrics.spacingXS, spreads: true) {
            Text(label)
                .textStyle(.sheetRowLabel)
                .foregroundStyle(BudgieColor.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(text)
                .textStyle(.sheetRowValue)
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(label), \(text)")
        // Plain text: without a trait the audit takes the row for a
        // control with a hit area that is too small.
        .accessibilityAddTraits(.isStaticText)
    }
}
