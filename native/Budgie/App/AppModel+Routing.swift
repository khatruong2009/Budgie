import BudgieCore
import Foundation
import UIKit

extension AppModel {
    // MARK: - Routing

    /// The App Lock setting is on (this session may already be unlocked).
    var appLockEnabled: Bool { data?.appSettings.appLockEnabled == true }

    /// App Lock is on and this session has not authenticated.
    var isLocked: Bool { appLockEnabled && !sessionUnlocked }

    /// Routes open only over unlocked, onboarded data: a quick action or
    /// deep link on a locked launch waits for the unlock. One arriving
    /// during a restore waits for it to end (the form would edit data the
    /// restore is replacing); `MainView` opens it when this turns true.
    var canOpenRoutes: Bool { phase == .ready && !isLocked && !showsOnboarding && !isRestoring }

    /// The pending add route, cleared, when it may open now; otherwise nil
    /// and the route stays queued. An `.edit` route whose transaction is
    /// gone (deleted while it waited behind the lock) is cleared and
    /// dropped: there is no form to open.
    func takePendingAdd() -> AddRoute? {
        guard canOpenRoutes, let route = pendingAdd else { return nil }
        pendingAdd = nil
        if case .edit(let id) = route, transactionRecord(id: id) == nil { return nil }
        return route
    }

    /// The pending tab, cleared, when it may open now (the same gate as an
    /// add route); otherwise nil and the tab stays queued.
    func takePendingTab() -> AppTab? {
        guard canOpenRoutes, let tab = pendingTab else { return nil }
        pendingTab = nil
        return tab
    }

    /// Queues the add form for an App Intent: `.expense(prefill)` or
    /// `.income(prefill)` by `type`. An empty prefill is the plain form, the
    /// same route a quick action queues.
    func openAddForm(_ type: TransactionType, prefill: AddPrefill? = nil) {
        let prefill = prefill?.isEmpty == true ? nil : prefill
        pendingAdd = type == .income ? .income(prefill) : .expense(prefill)
    }

    /// Queues a stored transaction's edit form (an "open transaction"
    /// intent). Opens once routes may open, if the row still exists.
    func openEditForm(transactionID: String) {
        pendingAdd = .edit(transactionID: transactionID)
    }

    /// Queues a tab switch (an "open tab" intent).
    func openTab(_ tab: AppTab) {
        pendingTab = tab
    }

    /// The readable transaction whose id equals `id` as Dart strings (the
    /// match `updateTransaction` / `deleteTransaction` use), read from the
    /// data rather than the ledger, which is rebuilt off the main thread
    /// and can lag a just-saved row.
    func transactionRecord(id: String) -> TransactionRecord? {
        data?.transactionRows.lazy.compactMap(\.record).first { DartString.equal($0.id, id) }
    }

    /// The add route a deep link action names; `-` and `_` are the same.
    private static func route(forName name: String) -> AddRoute? {
        switch name.replacingOccurrences(of: "-", with: "_") {
        case "add_income": .income(nil)
        case "add_expense": .expense(nil)
        case "voice_add": .voice
        default: nil
        }
    }

    func open(_ url: URL) {
        let action = url.host?.isEmpty == false ? url.host! : (url.pathComponents.dropFirst().first ?? "")
        if let route = Self.route(forName: action) { pendingAdd = route }
    }

    /// Quick action types are `action_` plus the underscore form of a route.
    func handleShortcut(_ type: String) {
        guard type.hasPrefix("action_"), !type.contains("-"),
            let route = Self.route(forName: String(type.dropFirst("action_".count)))
        else { return }
        pendingAdd = route
    }

    static func registerShortcuts() {
        UIApplication.shared.shortcutItems = [
            UIApplicationShortcutItem(
                type: "action_add_expense", localizedTitle: "Add Expense", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "minus.circle.fill")),
            UIApplicationShortcutItem(
                type: "action_add_income", localizedTitle: "Add Income", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "plus.circle.fill")),
            UIApplicationShortcutItem(
                type: "action_voice_add", localizedTitle: "Add by Voice", localizedSubtitle: nil,
                icon: UIApplicationShortcutIcon(systemImageName: "mic.circle.fill")),
        ]
    }
}
