import BudgieCore
import SwiftUI

/// One child of the Spend list card: a ranked category, the collapsed tail
/// ("N more categories") or the "Show less" row. None of them press-scale
/// (Flutter `GestureDetector`s); the list owner plays the light impact,
/// since "Show less" is gone by the time a haptic here would fire.
struct SpendListRow: View {
    enum Kind {
        case record(CategoryBreakdown.Record, symbol: String, highlighted: Bool)
        case tail(CategoryBreakdown.Tail, total: Double)
        case collapse
    }

    let kind: Kind
    let formatter: MoneyFormatter
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            switch kind {
            case .record(let record, let symbol, let highlighted):
                CategoryRow(record: record, symbol: symbol, highlighted: highlighted, formatter: formatter)
            case .tail(let tail, let total):
                TailRow(tail: tail, total: total, formatter: formatter)
            case .collapse:
                CollapseRow()
            }
        }
        .buttonStyle(PressScaleStyle(scale: 1))
        .accessibilityIdentifier(identifier)
    }

    private var identifier: String {
        switch kind {
        case .record(let record, _, _): "spend.row.\(record.rank)"
        case .tail: "spend.tail"
        case .collapse: "spend.showLess"
        }
    }
}

/// The ranked palette remains unchanged in the data. The visible track and
/// label both describe a share of the month's expenses.
enum SpendRowCopy {
    static func share(_ percentage: Double) -> String {
        "\(DartFixed.toStringAsFixed(percentage, 1))% of spending"
    }

    static func limitStatus(spent: Double, limit: Double?, formatter: MoneyFormatter, includeLimit: Bool = true) -> String {
        guard let limit, limit > 0 else { return "No limit" }
        let suffix = includeLimit ? " of \(formatter.format(limit))" : ""
        if spent == limit { return "At limit" + (includeLimit ? " · \(formatter.format(limit))" : "") }
        if spent > limit {
            return "\(formatter.format(spent - limit)) over" + (includeLimit ? " \(formatter.format(limit)) limit" : "")
        }
        return "\(formatter.format(limit - spent)) left" + suffix
    }
}

private struct CategoryRow: View {
    let record: CategoryBreakdown.Record
    let symbol: String
    let highlighted: Bool
    let formatter: MoneyFormatter

    var body: some View {
        let color = record.palette.color
        let amount = formatter.format(record.amount)
        let subtitle = "\(record.count) transaction\(record.count == 1 ? "" : "s") · \(SpendRowCopy.share(record.percentage))"
        let status = SpendRowCopy.limitStatus(spent: record.amount, limit: record.budgetLimit, formatter: formatter)
        SpendRowLine(
            tile: IconTile(symbol: symbol, color: color), title: record.name, subtitle: subtitle, amount: amount,
            barFraction: record.percentage / 100, barColor: color, note: status, over: record.isOverLimit)
        .padding(.vertical, 12)
        .padding(.horizontal, 10)
        .background(
            highlighted ? color.opacity(0.1) : .clear,
            in: RoundedRectangle(cornerRadius: 18, style: .continuous)
        )
        .motion(Motion.easeOut(0.2), value: highlighted)
        .padding(Metrics.spacingXXS)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(record.name), \(amount), \(subtitle), \(status)")
        .accessibilityHint("Shows this category's transactions")
        .accessibilityAddTraits(highlighted ? .isSelected : [])
    }
}

/// `_buildTailRow` (:389-463): a neutral "more" tile, "N more categories"
/// over the names, their total, and a bar in the remainder colour under the
/// text.
private struct TailRow: View {
    let tail: CategoryBreakdown.Tail
    let total: Double
    let formatter: MoneyFormatter

    var body: some View {
        let amount = formatter.format(tail.total)
        let proportion = total > 0 ? tail.total / total : 0
        let share = SpendRowCopy.share(proportion * 100)
        SpendRowLine(
            tile: IconTile(symbol: "ellipsis", color: BudgieColor.textSecondary, background: BudgieColor.hairline),
            title: tail.title, subtitle: share, amount: amount, barFraction: proportion,
            barColor: BudgieColor.textSecondary, note: tail.subtitle, expands: true)
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(tail.title), \(amount), \(share), \(tail.subtitle)")
        .accessibilityHint("Shows every category")
    }
}

/// `_buildCollapseRow` (:465-497): centred accent "Show less" and a chevron.
private struct CollapseRow: View {
    var body: some View {
        HStack(spacing: Metrics.spacingXS) {
            Text("Show less").textStyle(.monoLink)
            Image(systemName: "chevron.up")
                .font(.system(size: 12, weight: .semibold))
                .accessibilityHidden(true)
        }
        .foregroundStyle(BudgieColor.accent)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .contentShape(Rectangle())
    }
}

/// The amount stays on the right and a long name wraps beside it; it moves
/// below the name only at accessibility text sizes.
private struct SpendRowLine: View {
    let tile: IconTile
    let title: String
    let subtitle: String
    let amount: String
    let barFraction: Double
    let barColor: Color

    var note: String
    var over = false
    var expands = false
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 3))
            : AnyLayout(HStackLayout(spacing: 6))
        HStack(alignment: .top, spacing: 12) {
            if !typeSize.isAccessibilitySize { tile }
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    layout {
                        name.frame(maxWidth: .infinity, alignment: .leading)
                        value.layoutPriority(1)
                    }
                    Image(systemName: expands ? "chevron.down" : "chevron.right")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(BudgieColor.textSecondary)
                        .accessibilityHidden(true)
                }
                Text(subtitle).textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                GlowProgressBar(value: barFraction, height: 6, color: barColor).accessibilityHidden(true)
                Text(note).textStyle(over ? .noteStrong : .note)
                    .foregroundStyle(over ? BudgieColor.danger : BudgieColor.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .multilineTextAlignment(.leading)
    }

    private var name: some View {
        CategoryTitle(name: title)
    }

    private var value: some View {
        Text(amount).textStyle(.sheetRowValue).foregroundStyle(BudgieColor.textPrimary).moneyLine()
    }
}
