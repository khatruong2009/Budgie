import BudgieCore
import SwiftUI
import UIKit

/// Home's Budgets section (spending_page.dart:597-627): the section header
/// with its Edit link, then a tile per budget in two columns (one at
/// accessibility text sizes) and, while a category has no budget, the
/// dashed Add button. Owns the budget sheets: the Edit and Add pickers and
/// the limit sheet.
struct BudgetsSection: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    var firstEntry = false
    var showAll = false
    @State private var expanded = false
    @State private var sheet: BudgetSheet?
    /// Opens once `sheet` has finished dismissing: Flutter awaits the
    /// picker's pop, then pushes the next sheet (never stacked).
    @State private var nextSheet: BudgetSheet?

    var body: some View {
        // One pass per render for the card and both pickers.
        let overview = model.budgetOverview(forMonth: model.selectedMonth)
        // Dart `budgets.length < expenseCategories.length`: the rows are the
        // budgeted expense categories, so this holds iff one is unbudgeted.
        let showsAddRow = !overview.unbudgeted.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            if showAll {
                limitList(overview)
            } else {
                if !firstEntry || !overview.progress.isEmpty {
                    SectionHeader(title: "Budgets", link: overview.progress.isEmpty ? nil : "Edit") { sheet = .edit }
                }
                let items = Self.visibleBudgets(overview.progress, expanded: expanded)
                // Keep each pair alive as the text grows. Rebuilding a
                // lazy grid with a different column count can recycle a
                // focused tile, even when only two budgets are visible.
                let pair = dynamicTypeSize >= .xxLarge
                    ? AnyLayout(VStackLayout(spacing: 12))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
                ForEach(Array(stride(from: 0, to: items.count, by: 2)), id: \.self) { start in
                    pair {
                        ForEach(start..<min(start + 2, items.count), id: \.self) { index in
                            let item = items[index]
                            BudgetTile(
                                item: item, info: model.categoryInfo(named: item.category, type: .expense),
                                formatter: model.moneyFormatter
                            ) {
                                sheet = .limit(category: item.category, current: model.budgetLimit(for: item.category))
                            }
                        }
                    }
                }
            }
            if !showAll && overview.progress.count > 2 {
                Button {
                    expanded.toggle()
                } label: {
                    Label(expanded ? "Show fewer budgets" : "View all \(overview.progress.count) budgets",
                          systemImage: expanded ? "chevron.up" : "chevron.down")
                        .textStyle(.noteStrong).foregroundStyle(BudgieColor.accent)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("home.budgets.expand")
            }
            if showsAddRow {
                AddBudgetButton(title: firstEntry ? "Set a category limit" : "Add a budget", hint: HomeSummary.addBudgetSubtitle(hasBudgets: !overview.progress.isEmpty)) { sheet = .add }
                    .accessibilityIdentifier("home.budgets.add")
            }
        }
        .padding(.horizontal, Metrics.pageHorizontal)
        .sheet(item: $sheet, onDismiss: presentNextSheet) { item in
            switch item {
            case .edit:
                BudgetPickerSheet(kind: .edit, overview: overview, onPick: openLimit(after:), onAdd: { chain(.add) })
            case .add:
                BudgetPickerSheet(kind: .add, overview: overview, onPick: openLimit(after:), onAdd: {})
            case .limit(let category, let current):
                BudgetLimitSheet(category: category, currentLimit: current, formatter: model.moneyFormatter)
            }
        }
    }

    /// A compact, directly editable list. A zero-spend limit has an empty
    /// usage track. A category without a limit has no denominator or track.
    @ViewBuilder private func limitList(_ overview: FinancialData.BudgetOverview) -> some View {
        let formatter = model.moneyFormatter
        let summary = model.ledger.summary(forMonth: model.selectedMonth)
        let eligible = Set(overview.unbudgeted.map { Array($0.name.utf16) })
        let unlimited = summary.categoryExpenses.filter { eligible.contains(Array($0.name.utf16)) }
        SectionHeader(title: "Monthly limits")
        if overview.progress.isEmpty {
            Text("Set a limit to see how much you have left each month.")
                .textStyle(.bodyMedium).foregroundStyle(BudgieColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            GlowListCard(rows: overview.progress.map { item in
                LimitRow(category: item.category, spent: item.spent, budget: item, formatter: formatter) {
                    sheet = .limit(category: item.category, current: model.budgetLimit(for: item.category))
                }
            })
        }
        if !unlimited.isEmpty {
            SectionHeader(title: "Spending without a limit")
                .padding(.top, Metrics.spacingS)
            GlowListCard(rows: unlimited.map { entry in
                LimitRow(category: entry.name, spent: entry.amount, budget: nil, formatter: formatter) {
                    sheet = .limit(category: entry.name, current: nil)
                }
            })
        }
    }

    /// The highest used shares first, stable in the overview order for ties.
    /// Expand returns to the familiar order for managing the whole list.
    nonisolated static func visibleBudgets(_ items: [BudgetProgress], expanded: Bool) -> [BudgetProgress] {
        guard !expanded, items.count > 2 else { return items }
        return Array(items.sorted { $0.progress > $1.progress }.prefix(2))
    }

    /// A picker's category pick: close the picker, then the limit sheet.
    private func openLimit(after category: String) {
        chain(.limit(category: category, current: model.budgetLimit(for: category)))
    }

    private func chain(_ next: BudgetSheet) {
        nextSheet = next
        sheet = nil
    }

    private func presentNextSheet() {
        guard let next = nextSheet else { return }
        nextSheet = nil
        sheet = next
    }
}

private struct LimitRow: View {
    let category: String
    let spent: Double
    let budget: BudgetProgress?
    let formatter: MoneyFormatter
    let action: () -> Void

    var body: some View {
        let amount = formatter.format(spent)
        let status = SpendRowCopy.limitStatus(spent: spent, limit: budget?.limit, formatter: formatter, includeLimit: false)
        let usage = budget.map { DartFixed.toStringAsFixed($0.progress * 100, 1) + "% used" }
        let totals = budget.map { "\(amount) of \(formatter.format($0.limit))" } ?? "\(amount) spent"
        let color = budget?.isOver == true ? BudgieColor.danger : BudgieColor.accent
        HapticButton(action: action) {
            VStack(alignment: .leading, spacing: Metrics.spacingS) {
                RowOrColumn(spreads: true) {
                    CategoryTitle(name: category)
                    HStack(spacing: 5) {
                        Text(budget == nil ? "Set limit" : status).textStyle(.noteStrong)
                        Image(systemName: budget == nil ? "plus" : "chevron.right")
                            .font(.system(size: 13, weight: .semibold))
                    }
                    .foregroundStyle(color)
                }
                if let budget {
                    GlowProgressBar(value: budget.progress, height: 7, color: color, track: BudgieColor.track)
                }
                RowOrColumn(spreads: true) {
                    Text(totals).textStyle(.rowSubtitle)
                    if let usage { Text(usage).textStyle(.rowSubtitle) }
                }
                .foregroundStyle(BudgieColor.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .padding(Metrics.spacingM)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel([category, totals, usage, status].compactMap { $0 }.joined(separator: ", "))
        .accessibilityHint(budget == nil ? "Sets a monthly limit" : "Edits the monthly limit")
        .accessibilityIdentifier("spend.limit.\(category)")
    }
}

private enum BudgetSheet: Identifiable {
    case edit, add
    /// The limit is captured when the sheet opens (`currentLimit`).
    case limit(category: String, current: Double?)

    var id: String {
        switch self {
        case .edit: "edit"
        case .add: "add"
        case .limit(let category, _): "limit-\(category)"
        }
    }
}

// MARK: - Tiles

/// One budget (`_BudgetRow`, spending_page.dart:1587-1701): a status-coloured
/// ring around the category symbol with the share used, then the name, the
/// left/over amount and "spent of limit". Tap opens the limit sheet with a
/// light haptic; no press scale.
private struct BudgetTile: View {
    let item: BudgetProgress
    let info: CategoryInfo?
    let formatter: MoneyFormatter
    let action: () -> Void

    private static let percentText = TextSpec(face: .monoMedium, size: 13, tabular: true, relativeTo: .caption)
    private static let chipText = TextSpec(face: .monoSemiBold, size: 13, tabular: true, relativeTo: .footnote)
    private static let subtitleText = TextSpec(face: .monoRegular, size: 13, tabular: true, relativeTo: .caption)

    var body: some View {
        let color = statusColor
        let subtitle = "\(formatter.format(item.spent)) of \(formatter.format(item.limit))"
        let chip = SpendRowCopy.limitStatus(spent: item.spent, limit: item.limit, formatter: formatter, includeLimit: false)
        let percentage = DartFixed.toStringAsFixed(item.progress * 100, 1) + "%"
        let shape = RoundedRectangle(cornerRadius: Metrics.cardRadius, style: .continuous)
        HapticButton(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    ProgressRing(value: item.progress, size: 46, thickness: 5, color: color) {
                        Image(systemName: CategoryCatalog.symbol(for: info?.iconIdentifier ?? ""))
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(color)
                    }
                    .accessibilityHidden(true)
                    Spacer(minLength: 8)
                    Text(percentage)
                        .textStyle(Self.percentText)
                        .foregroundStyle(BudgieColor.textSecondary)
                        .moneyLine()
                }
                VStack(alignment: .leading, spacing: 3) {
                    CategoryTitle(name: item.category)
                    Text(chip)
                        .textStyle(Self.chipText)
                        .foregroundStyle(item.status == .over ? BudgieColor.danger : BudgieColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(subtitle)
                        .textStyle(Self.subtitleText)
                        .foregroundStyle(BudgieColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(Metrics.spacingM)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BudgieColor.card, in: shape)
            .overlay(shape.strokeBorder(BudgieColor.cardBorder, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(PressScaleStyle(scale: 1))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(item.category), \(percentage) used, \(subtitle), \(chip)")
        .accessibilityAddTraits(.isButton)
        .accessibilityHint("Opens the monthly limit")
        .accessibilityIdentifier("home.budgets.row.\(item.category)")
    }

    /// `_statusColor`: over is danger, from 85% warning, else income green.
    private var statusColor: Color {
        switch item.status {
        case .over: BudgieColor.danger
        case .warning: BudgieColor.warning
        case .ok: BudgieColor.income
        }
    }
}

/// The dashed "Add a budget" button under the tiles; `hint` is the
/// subtitle Flutter shows under the row.
private struct AddBudgetButton: View {
    let title: String
    let hint: String
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        HapticButton(action: action) {
            HStack(spacing: Metrics.spacingS) {
                Image(systemName: "plus").font(.system(size: 15, weight: .semibold)).foregroundStyle(BudgieColor.accent)
                Text(title).textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                    .multilineTextAlignment(.center)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52)
            .dashedBorder(shape, dash: [5, 4])
            .contentShape(shape)
        }
        .buttonStyle(PressScaleStyle())
        .accessibilityHint(hint)
    }
}
