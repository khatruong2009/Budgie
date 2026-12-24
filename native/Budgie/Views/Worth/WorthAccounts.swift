import BudgieCore
import SwiftUI

// MARK: - Toggle (NW:938-1025)

/// "Assets" / "Liabilities" as two equal segments on the track, the
/// selected one in the selection fill. Tapping the selected segment does
/// nothing; a switch ticks.
struct AccountsToggle: View {
    @Binding var isAssetsTab: Bool

    var body: some View {
        HStack(spacing: Metrics.spacingXS) {
            chip("Assets", assets: true)
            chip("Liabilities", assets: false)
        }
        .padding(Metrics.spacingXS)
        .background(BudgieColor.track, in: Capsule())
        .sensoryFeedback(.selection, trigger: isAssetsTab)
    }

    private func chip(_ title: String, assets: Bool) -> some View {
        let selected = isAssetsTab == assets
        return Button {
            if !selected { isAssetsTab = assets }
        } label: {
            Text(title)
                .textStyle(selected ? WorthStyle.chipBold : .chipLabel)
                .foregroundStyle(selected ? BudgieColor.selectionText : BudgieColor.textSecondary)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(selected ? BudgieColor.selectionFill : .clear, in: Capsule())
                .contentShape(Capsule())
                // The segment draws 40pt tall; the tap area is 44.
                .tapArea(vertical: 2)
        }
        .buttonStyle(.plain)
        .motion(Motion.segment, value: selected)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(assets ? "worth.toggle.assets" : "worth.toggle.liabilities")
    }
}

// MARK: - Accounts list (NW:1029-1091)

/// The active side's accounts that have a value in the month (amount desc,
/// then name), in one list card; a centred note when there are none.
struct WorthAccountsList: View {
    let entries: [NetWorthEntryRecord]
    let month: DartDateTime
    let calendar: DartCalendar
    let isAssetsTab: Bool
    let formatter: MoneyFormatter
    let rowStats: (NetWorthEntryRecord) -> NetWorthAccountRowStats
    let onViewHistory: (NetWorthEntryRecord) -> Void
    let onEdit: (NetWorthEntryRecord) -> Void
    let onDelete: (NetWorthEntryRecord) -> Void

    var body: some View {
        if entries.isEmpty {
            GlowCard {
                Text(NetWorthText.emptyList(isAssetsTab: isAssetsTab, month: month))
                    .textStyle(.note)
                    .foregroundStyle(BudgieColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, Metrics.spacingM)
            }
            .accessibilityIdentifier("worth.accounts.empty")
        } else {
            // Unkeyed rows, as Flutter's Column: a row's bar tweens from the
            // value its slot showed before (tab or month switch).
            GlowListCard(rows: entries.map { entry in
                AccountRow(
                    entry: entry, stats: rowStats(entry),
                    updated: entry.latestSnapshot(through: calendar.endOfNetWorthMonth(month))?.recordedAt, isAssetsTab: isAssetsTab, formatter: formatter,
                    onViewHistory: { onViewHistory(entry) }, onEdit: { onEdit(entry) }, onDelete: { onDelete(entry) })
            })
        }
    }
}

/// One account (`_AccountRow`, NW:1095-1226). A tap opens the account editor,
/// as in Flutter; the context menu mirrors Flutter's long-press sheet (Edit
/// Balance, View History, Delete Account).
struct AccountRow: View {
    let entry: NetWorthEntryRecord
    let stats: NetWorthAccountRowStats
    let updated: DartDateTime?
    let isAssetsTab: Bool
    let formatter: MoneyFormatter
    let onViewHistory: () -> Void
    let onEdit: () -> Void
    let onDelete: () -> Void

    @Environment(\.dynamicTypeSize) private var textSize

    private var amount: String { formatter.formatSigned(stats.amount) }
    private var share: String { NetWorthText.rowShare(stats.share, isAssetsTab: isAssetsTab) }
    private var change: String { NetWorthText.rowChange(stats.percentChange) }
    private var shape: RoundedRectangle { RoundedRectangle(cornerRadius: Metrics.radiusL, style: .continuous) }

    private var balance: some View {
        let color = stats.changeIsFavorable.map { $0 ? BudgieColor.income : BudgieColor.danger } ?? BudgieColor.textTertiary
        return VStack(alignment: .trailing, spacing: Metrics.spacingXXS) {
            Text(amount).textStyle(.amount).foregroundStyle(BudgieColor.textPrimary)
                .moneyLine()
            Text(change).textStyle(.badge).foregroundStyle(color)
        }
    }

    private var name: some View {
        HStack(spacing: 12) {
            IconTile(symbol: NetWorthAccountIcon(name: entry.name, type: entry.type).symbol, color: entry.type.tint, size: 44)
            VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
                Text(entry.name).textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                    .fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                Text(share).textStyle(.rowSubtitle).foregroundStyle(BudgieColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var rowContent: some View {
        let layout = textSize >= .xxLarge || amount.count > 11
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: 8))
            : AnyLayout(HStackLayout(spacing: 8))
        return VStack(spacing: 10) {
            layout {
                name
                balance
            }
            GlowProgressBar(value: stats.share, height: 6, color: entry.type.tint)
        }
        .padding(.top, 14)
        .padding(.bottom, 4)
        .padding(.horizontal, 12)
        .background(BudgieColor.card, in: shape)
        .contentShape(shape)
    }

    @ViewBuilder private var menuActions: some View {
        Button("Edit Balance", systemImage: "pencil", action: onEdit)
        Button("View History", systemImage: "chart.bar", action: onViewHistory)
        Button("Delete Account", systemImage: "trash", role: .destructive, action: onDelete)
    }

    private var editButton: some View {
        HapticButton(action: onEdit) { rowContent }
            .buttonStyle(.plain)
            .contentShape(.contextMenuPreview, shape)
            .contextMenu { menuActions }
    }

    var body: some View {
        let spokenChange = stats.percentChange == nil ? "no earlier balance" : "change \(change)"
        VStack(spacing: 0) {
            editButton
                .accessibilityLabel("\(entry.name), \(amount)")
                .accessibilityValue("\(share), \(spokenChange)")
                .accessibilityHint("Edits the balance")
                .accessibilityAction(named: "View History", onViewHistory)
                .accessibilityAction(named: "Delete Account", onDelete)
                .accessibilityIdentifier("worth.account.\(entry.name)")
            RowOrColumn(spreads: true) {
                if let updated {
                    Text("Updated \(DartDateFormat.yMMMd(updated))")
                        .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                }
                Button(action: onViewHistory) {
                    Label("History", systemImage: "clock.arrow.circlepath")
                        .textStyle(.textLink).foregroundStyle(BudgieColor.accent)
                        .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("History for \(entry.name)")
                .accessibilityIdentifier("worth.history.open.\(entry.name)")
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 4)
        }
    }
}

extension NetWorthAccountIcon {
    /// The SF Symbol for Flutter's Material icon (spec 05 section 1.6.1, D3).
    var symbol: String {
        switch self {
        case .accountBalance: "building.columns"
        case .savings: "banknote"
        case .trendingUp: "chart.line.uptrend.xyaxis"
        case .home: "house"
        case .accountBalanceWallet: "wallet.pass"
        case .northEast: "arrow.up.right"
        case .attachMoney: "dollarsign"
        case .southWest: "arrow.down.left"
        }
    }
}
