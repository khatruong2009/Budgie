import BudgieCore
import SwiftUI

// MARK: - Flow chips

/// One of the two month-over-month tiles (`_FlowChip`,
/// spending_page.dart:1465-1550): the label, the month's exact amount, the change from the month before (good changes in the income
/// colour, bad ones in danger) and a six-month sparkline. Tap for exact figures.
struct FlowChip: View {
    let label: String
    let amount: Double
    /// The six months ending at this one, oldest first.
    let trend: [Double]
    let line: Color
    let delta: Double?
    /// Income: a rise is good. Expenses: a fall is good.
    let goodWhenUp: Bool
    let previousMonthName: String
    let priorHasRows: Bool
    let currentHasRows: Bool
    let formatter: MoneyFormatter

    private var comparison: String {
        guard currentHasRows else { return "No entries" }
        guard priorHasRows else { return "No \(previousMonthName) data" }
        guard let delta else { return "From \(formatter.format(0, decimalDigits: 0)) in \(previousMonthName)" }
        return HomeSummary.deltaLabel(delta: delta, previousMonthName: previousMonthName)
    }

    private var deltaColor: Color {
        guard let delta else { return BudgieColor.textTertiary }
        if delta == 0 { return BudgieColor.textSecondary }
        return (delta > 0) == goodWhenUp ? BudgieColor.income : BudgieColor.danger
    }

    var body: some View {
        GlowCard(padding: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(label).textStyle(.noteStrong).foregroundStyle(BudgieColor.textSecondary)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.caption2.bold())
                        .foregroundStyle(BudgieColor.textSecondary).accessibilityHidden(true)
                }
                Text(formatter.format(amount))
                    .textStyle(.chipAmount)
                    .foregroundStyle(BudgieColor.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .padding(.top, Metrics.spacingXS)
                Text(comparison)
                    .textStyle(.rowSubtitle)
                    .foregroundStyle(deltaColor)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, Metrics.spacingXXS)
                Sparkline(values: trend, color: line)
                    .frame(height: 21)
                    .padding(.top, 8)
                    .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A sparkline remains compact. Its exact values distinguish an empty
/// calendar month from a month whose entries total zero.
struct HomeTrendSheet: View {
    let type: TransactionType
    let month: DartDateTime
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(type == .income ? "Income" : "Expenses").sheetTitleStyle()
            Text("Last six calendar months").textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
            ForEach(0..<6, id: \.self) { offset in
                let date = model.calendar.addingMonths(month, -offset)
                let summary = model.ledger.summary(forMonth: date)
                let amount = type == .income ? summary.income : summary.expenses
                RowOrColumn(spreads: true) {
                    Text(DartDateFormat.yMMMM(date)).textStyle(.rowTitle)
                    Text(summary.transactionCount == 0 ? "No entries" : model.moneyFormatter.format(amount)).textStyle(.amount)
                }
                .foregroundStyle(BudgieColor.textPrimary)
                .accessibilityElement(children: .combine)
                Hairline()
            }
            PillButton(title: "Done", filled: true, minHeight: 44) { dismiss() }
        }
        .padding(Metrics.pageHorizontal)
        .budgieSheetFit(estimate: 472)
    }
}

/// A line through `values`, scaled to their range (flat and centred when
/// they are all equal).
private struct Sparkline: View {
    let values: [Double]
    let color: Color

    var body: some View {
        Canvas { context, size in
            guard values.count > 1, let low = values.min(), let high = values.max() else { return }
            let span = high - low
            let inset: CGFloat = 2
            var path = Path()
            for (index, value) in values.enumerated() {
                let x = size.width * CGFloat(index) / CGFloat(values.count - 1)
                let share = span > 0 ? (value - low) / span : 0.5
                let y = inset + (size.height - inset * 2) * (1 - share)
                if index == 0 { path.move(to: CGPoint(x: x, y: y)) } else { path.addLine(to: CGPoint(x: x, y: y)) }
            }
            context.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

// MARK: - Safe to spend

/// The safe-to-spend card (`_SafeToSpendCard`, spending_page.dart:1222-1328),
/// Home's feature card: the title, the amount and the daily allowance on
/// the feature fill, with a chevron; tap opens the breakdown. An
/// over-committed month reads "Projected shortfall" with the positive
/// shortfall in danger.
struct SafeToSpendCard: View {
    let breakdown: SafeToSpendBreakdown
    let formatter: MoneyFormatter
    let onTap: () -> Void

    static let amountText = TextSpec(face: .gabaritoExtraBold, size: 32, tracking: -1, height: 1.05, tabular: true, relativeTo: .title)

    /// Keep the estimate and the detail sheet at the same precision, even
    /// for a shortfall under one unit. The underlying cutoff is unchanged.
    nonisolated static func summary(_ breakdown: SafeToSpendBreakdown, formatter: MoneyFormatter)
        -> (amount: String, detail: String, notice: String?) {
        let amount = formatter.format(abs(breakdown.safeToSpend))
        let days = breakdown.daysRemaining
        let daysLeft = days == 1 ? "1 day left" : "\(days) days left"
        let detail: String
        if days <= 0 {
            detail = "Month closed"
        } else if breakdown.isOverCommitted {
            detail = "\(daysLeft) in \(DartDateFormat.MMMM(breakdown.month))"
        } else {
            detail = "\(formatter.format(breakdown.dailyAllowance)) per day · \(daysLeft)"
        }
        let count = breakdown.excludedCount
        let entries = count == 1 ? "1 entry" : "\(count) entries"
        let notice = count > 0
            ? "\(entries) excluded after \(DartDateFormat.MMMd(breakdown.asOf)) at \(DartDateFormat.jm(breakdown.asOf))"
            : nil
        return (amount, detail, notice)
    }

    var body: some View {
        let card = HomeSummary.safeToSpendCard(breakdown, formatter: formatter)
        let summary = Self.summary(breakdown, formatter: formatter)
        HapticButton(action: onTap) {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: Metrics.spacingXS) {
                    Text("\(card.title) · Estimate")
                        .textStyle(.noteStrong)
                        .foregroundStyle(BudgieColor.featureSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(summary.amount)
                        .textStyle(Self.amountText)
                        .foregroundStyle(card.isOver ? BudgieColor.featureDanger : BudgieColor.featureAmount)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                    Text(summary.detail)
                        .textStyle(.note)
                        .foregroundStyle(BudgieColor.featureSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let notice = summary.notice {
                        Label(notice, systemImage: "clock")
                            .textStyle(.noteStrong)
                            .foregroundStyle(BudgieColor.featureText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.right")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(BudgieColor.featureText)
                    .frame(width: 38, height: 38)
                    .background(BudgieColor.featureControl, in: Circle())
                    .accessibilityHidden(true)
            }
            .featureCard()
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            [card.title + " estimate, " + summary.amount, summary.detail, breakdown.cutoffLabel,
             breakdown.exclusionLabel, "Double tap for breakdown."]
                .compactMap { $0 }.joined(separator: ". "))
        .accessibilityAddTraits(.isButton)
        .accessibilityIdentifier("home.safeToSpend")
    }
}

// MARK: - Recent activity

/// The newest three transactions of any month (`_RecentActivityCard`,
/// spending_page.dart:1706-1816). A row opens its edit form, like SEE ALL.
struct RecentActivityCard: View {
    let rows: ArraySlice<LedgerRow>
    let formatter: MoneyFormatter
    let onSelect: (TransactionRecord) -> Void

    /// `rowSubtitle` at 14.
    private static let empty = TextSpec(face: .gabaritoRegular, size: 14, height: 1.25, relativeTo: .subheadline)

    var body: some View {
        if rows.isEmpty {
            // The empty-state pattern (dashed card, accent tile) in a compact
            // form: a full 72pt tile and padding is too heavy under the hero.
            VStack(spacing: 10) {
                IconTile(
                    symbol: "tray", color: BudgieColor.accent, size: 48, radius: Metrics.radiusL, iconSize: 22,
                    background: BudgieColor.accent.opacity(0.12))
                Text("No transactions yet.")
                    .textStyle(Self.empty)
                    .foregroundStyle(BudgieColor.textSecondary)
                    .multilineTextAlignment(.center)
            }
            .padding(.vertical, Metrics.spacingL)
            .padding(.horizontal, Metrics.spacingL)
            .frame(maxWidth: .infinity)
            .dashedBorder(RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous))
            .accessibilityElement(children: .combine)
        } else {
            GlowListCard(rows: rows.map { row in
                RecentRow(record: row.record, formatter: formatter) { onSelect(row.record) }
            })
        }
    }
}

private struct RecentRow: View {
    let record: TransactionRecord
    let formatter: MoneyFormatter
    let onTap: () -> Void

    @Environment(AppModel.self) private var model
    var body: some View {
        let isIncome = record.type == .income
        let copy = HomeSummary.recentRow(record, formatter: formatter)
        HapticButton(action: onTap) {
            TransactionRowLayout(
                title: copy.title, isRecurring: record.isRecurring, subtitle: record.activitySubtitle,
                amount: copy.amount, amountColor: isIncome ? BudgieColor.income : BudgieColor.textPrimary
            ) {
                if isIncome {
                    IconTile(symbol: "arrow.down.left", color: BudgieColor.income)
                } else {
                    IconTile(category: model.categoryInfo(named: record.category, type: .expense))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // Flutter's label is "description, category, day, type amount";
        // VoiceOver reads the label then the value, so this sounds the
        // same while the description stays findable on its own.
        .accessibilityLabel(copy.title)
        .accessibilityValue(record.activityAccessibilityValue(formatter: formatter))
        .accessibilityHint("Double tap to edit")
    }
}

extension TransactionRecord {
    var activitySubtitle: String {
        "\(category) · \(DartDateFormat.yMMMd(date))"
    }

    /// The VoiceOver value of Home's and Flow's activity rows: "category, day,
    /// income|expense amount", then ", recurring".
    func activityAccessibilityValue(formatter: MoneyFormatter) -> String {
        "\(category), \(DartDateFormat.yMMMd(date)), \(type == .income ? "income" : "expense") \(formatter.format(amount))"
            + (isRecurring ? ", recurring" : "")
    }
}
