import BudgieCore
import SwiftUI

/// One account's balance history (`_AccountHistoryPage`), pushed from a
/// Worth row (system back, D2). Every value is all-time, independent of the
/// selected month; the bar's Edit opens the account editor for the selected
/// Worth month, as Flutter's does.
///
/// Live: it reads the entry from the model on every change. When the account
/// disappears (deleted elsewhere, or a restore without it) the page shows a
/// closed state instead of Flutter's stale name over empty cards; deleting it
/// from this page pops back to Worth, as Flutter does.
struct AccountHistoryView: View {
    let entryID: String

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var pendingSnapshot: PendingSnapshot?
    @State private var pendingAccountDelete: NetWorthEntryRecord?
    @State private var editor: AccountEditorRequest?
    /// Set once this page's own account delete removed the entry, so the
    /// pop does not flash the closed state.
    @State private var closing = false

    /// The snapshot awaiting confirmation, with the name the dialog shows.
    private struct PendingSnapshot {
        let snapshot: NetWorthSnapshotRecord
        let name: String
    }

    var body: some View {
        let entry = model.netWorthEntry(id: entryID)
        Group {
            if let entry {
                content(entry)
            } else if closing {
                Color.clear
            } else {
                EmptyStateView(
                    kind: .noData, symbol: "tray", title: "Account deleted",
                    message: "This account is no longer tracked in your net worth.")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityIdentifier("worth.history.missing")
            }
        }
        .budgiePageBackground()
        .budgiePushedTitle("History", singleLine: true)
        .toolbar {
            if let entry {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        editor = AccountEditorRequest(model: model, entry: entry, initialType: entry.type)
                    } label: {
                        Image(systemName: "pencil").foregroundStyle(BudgieColor.textPrimary)
                    }
                    .accessibilityLabel("Edit balance")
                    .accessibilityIdentifier("worth.history.edit")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        pendingAccountDelete = entry
                    } label: {
                        Image(systemName: "trash").foregroundStyle(BudgieColor.danger)
                    }
                    .accessibilityLabel("Delete account")
                    .accessibilityIdentifier("worth.history.deleteAccount")
                }
            }
        }
        .budgieDialog(item: $editor, padding: 0) { request in
            AccountEditorDialog(request: request) { editor = nil }
        }
        // Removing one snapshot leaves the rest of this account intact.
        .alert("Delete balance update?", isPresented: Binding(isPresent: $pendingSnapshot), presenting: pendingSnapshot) { pending in
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                Task { await deleteSnapshot(pending.snapshot) }
            }
        } message: { pending in
            Text(NetWorthText.deleteSnapshotMessage(recordedAt: pending.snapshot.recordedAt, name: pending.name))
        }
        // Pops once the entry is gone.
        .deleteAccountAlert(pending: $pendingAccountDelete) { _ in
            Task { await deleteAccount() }
        }
    }

    private func content(_ entry: NetWorthEntryRecord) -> some View {
        let history = NetWorthAccountHistory(history: model.netWorthEntryHistory(id: entryID), type: entry.type)
        let color = entry.type.tint
        let formatter = model.moneyFormatter
        let stats = textSize >= .xLarge
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: Metrics.spacingS))
            : AnyLayout(HStackLayout(alignment: .top, spacing: Metrics.spacingS))

        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                AccountHistoryHeroCard(name: entry.name, type: entry.type, color: color, history: history, formatter: formatter)
                stats {
                    AccountHistoryStatCard(label: "CURRENT", value: formatter.formatCompact(history.latestAmount), color: color)
                        .accessibilityIdentifier("worth.history.stat.current")
                    AccountHistoryStatCard(
                        label: "PEAK", value: history.peak.map(formatter.formatCompact) ?? "\u{2014}", color: color)
                        .accessibilityIdentifier("worth.history.stat.peak")
                    AccountHistoryStatCard(
                        label: "LOW", value: history.low.map(formatter.formatCompact) ?? "\u{2014}",
                        color: BudgieColor.textPrimary)
                        .accessibilityIdentifier("worth.history.stat.low")
                }
                .padding(.top, Metrics.spacingM)
                AccountTrendChart(name: entry.name, history: history.chart, color: color, formatter: formatter)
                    .padding(.top, Metrics.spacingM)
                RowOrColumn(spreads: true) {
                    Text("Timeline")
                        .textStyle(.sectionHeader)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    Text(NetWorthText.entryCount(history.chart.count))
                        .textStyle(.rowSubtitle)
                        .foregroundStyle(BudgieColor.textSecondary)
                        .accessibilityIdentifier("worth.history.timeline.count")
                }
                .padding(.horizontal, Metrics.spacingXS)
                .padding(.top, Metrics.spacingL)
                timeline(history, name: entry.name, color: color, formatter: formatter)
                    .padding(.top, 12)
            }
            // Flutter's (20, 8, 20, 32); the scroll view's safe area keeps
            // the last row clear of the tab bar (Flutter's sits under the dock).
            .padding(EdgeInsets(top: 8, leading: Metrics.pageHorizontal, bottom: 32, trailing: Metrics.pageHorizontal))
            .budgieContentColumn()
        }
        .accessibilityIdentifier("worth.history")
    }

    @ViewBuilder
    private func timeline(_ history: NetWorthAccountHistory, name: String, color: Color, formatter: MoneyFormatter) -> some View {
        if history.timeline.isEmpty {
            GlowCard {
                Text("Add updates to this account to build a balance timeline.")
                    .textStyle(.note)
                    .foregroundStyle(BudgieColor.textSecondary)
            }
            .accessibilityIdentifier("worth.history.timeline.empty")
        } else {
            // The model allows deleting the last snapshot; the page does not.
            let canDelete = history.chart.count > 1
            GlowListCard(lazy: true, rows: history.timeline.map { item in
                AccountTimelineRow(
                    snapshot: item.snapshot, delta: item.delta, deltaIsFavorable: item.deltaIsFavorable, color: color,
                    canDelete: canDelete, formatter: formatter
                ) {
                    pendingSnapshot = PendingSnapshot(snapshot: item.snapshot, name: name)
                }
            })
        }
    }

    private func deleteSnapshot(_ snapshot: NetWorthSnapshotRecord) async {
        // Already gone (deleted elsewhere): nothing failed.
        guard model.netWorthEntryHistory(id: entryID).contains(where: { $0.recordedAt == snapshot.recordedAt }) else {
            return
        }
        let saved = await model.deleteNetWorthSnapshot(entryID: entryID, recordedAt: snapshot.recordedAt)
        if !saved { model.showToast(.saveFailed) }
    }

    /// Flutter pops whenever the entry is gone after the delete, even when the
    /// write failed. `closing` is set first: the entry leaves memory at once,
    /// and the page must not flash "Account deleted" while the write is awaited.
    private func deleteAccount() async {
        guard model.netWorthEntry(id: entryID) != nil else { return }
        closing = true
        let saved = await model.deleteNetWorthEntry(id: entryID)
        if !saved { model.showToast(.saveFailed) }
        if model.netWorthEntry(id: entryID) == nil {
            dismiss()
        } else {
            closing = false
        }
    }
}
