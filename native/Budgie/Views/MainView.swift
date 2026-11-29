import BudgieCore
import os
import SwiftUI

/// The shell (D2): the native tab bar with Home, Worth, Goals, Spend and
/// Flow, each tab in its own navigation stack (Liquid Glass on iOS 26+).
/// Settings is pushed from Home's gear. Shows the onboarding tour in place
/// of the tabs on first launch. Also hosts the unsaved-changes banner, the
/// toasts and the app lock, and opens the add form for quick actions /
/// widget / deep links / App Intents (`AddFormPresenter`) and switches to a
/// tab an App Intent asked for (`model.pendingTab`).
struct MainView: View {
    @Environment(AppModel.self) private var model
    @State private var tab: Tab = .home
    /// The interval of the tab switch in flight (docs/PERFORMANCE.md).
    @State private var tabSwitch: OSSignpostIntervalState?
    /// One `firstFrame` event per process.
    @MainActor private static var firstFrameEmitted = false

    /// The tabs live in `AppModelTypes.swift` so the model can queue one.
    typealias Tab = AppTab

    var body: some View {
        // The first-launch tour replaces the tabs until it is completed or
        // skipped. It is content, not a cover, so the lock screen and the
        // privacy cover (`AppLockWindow`, a window above this one and every
        // sheet) stay above it (Flutter's gate order).
        Group {
            if model.showsOnboarding {
                OnboardingView()
                    .toastClearance()
            } else {
                tabs
            }
        }
        .onAppear {
            guard !Self.firstFrameEmitted else { return }
            Self.firstFrameEmitted = true
            Signpost.launch.emitEvent("firstFrame")
        }
        // Opens over the current tab and anything presented on it
        // (Flutter), once unlocked and past the tour (D14, 1A.8).
        .onChange(of: model.pendingAdd, initial: true) { _, _ in AddFormPresenter.openPendingAdd(model) }
        .onChange(of: model.pendingTab, initial: true) { _, _ in openPendingTab() }
        .onChange(of: model.canOpenRoutes) { _, _ in
            AddFormPresenter.openPendingAdd(model)
            openPendingTab()
        }
    }

    /// Switches to the queued tab once routes may open (unlocked, past the
    /// tour, no restore running), through `tabSelection` so the switch is
    /// measured like a tap. Like a tap on another tab it leaves each
    /// stack's pushed pages, and anything presented over the tabs, as they
    /// are; an add route queued with it opens over the new tab.
    private func openPendingTab() {
        guard let pending = model.takePendingTab() else { return }
        tabSelection.wrappedValue = pending
    }

    /// `$tab`, beginning the `tabSwitch` interval at the tap.
    private var tabSelection: Binding<Tab> {
        Binding(
            get: { tab },
            set: { newValue in
                if newValue != tab {
                    if let state = tabSwitch { Signpost.ui.endInterval("tabSwitch", state, "superseded") }
                    tabSwitch = Signpost.ui.beginInterval("tabSwitch", "to=\(String(describing: newValue), privacy: .public)")
                }
                tab = newValue
            })
    }

    private func tabPage<Content: View>(
        _ page: Tab, _ title: String, _ symbol: String, @ViewBuilder _ content: () -> Content
    ) -> some View {
        NavigationStack { content() }
            // Inside the tab, so the toast clears the bar on any edge.
            .toastClearance(isActive: tab == page)
            .tabItem { Label(title, systemImage: symbol) }
            .tag(page)
    }

    private var tabs: some View {
        TabView(selection: tabSelection) {
            tabPage(.home, "Home", "dollarsign.circle") { HomeView() }
            tabPage(.worth, "Worth", "chart.line.uptrend.xyaxis") { WorthView() }
            tabPage(.goals, "Goals", "flag") { GoalsView() }
            tabPage(.spend, "Spend", "chart.pie") { SpendView() }
            tabPage(.flow, "Flow", "chart.bar") { FlowView() }
        }
        .tint(BudgieColor.accent)
        .sensoryFeedback(.selection, trigger: tab)
        .onChange(of: tab) { _, _ in
            // The main thread's work for the switch: the interval ends once
            // the update transaction that changed the tab has finished.
            DispatchQueue.main.async {
                guard let state = tabSwitch else { return }
                Signpost.ui.endInterval("tabSwitch", state)
                tabSwitch = nil
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if model.hasUnsavedChanges { UnsavedChangesBanner() }
        }
    }
}

/// Shown while a change is only in memory (Flutter `UnsavedChangesBanner`):
/// a danger strip with white content, pushing the pages down. The fill is
/// `expenseFixed` (the strong red behind white labels): `danger` is a pale
/// salmon in dark mode, 2.3:1 against white.
struct UnsavedChangesBanner: View {
    @Environment(AppModel.self) private var model
    @State private var retrying = false

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "icloud.slash").font(.system(size: 17, weight: .semibold)).accessibilityHidden(true)
            Text("Some changes are not saved to this device yet.")
                .textStyle(.caption)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                retrying = true
                Task {
                    await model.retrySaves()
                    retrying = false
                }
            } label: {
                Text(retrying ? "Retrying…" : "Retry")
                    .textStyle(.labelSmall)
                    .tapArea(horizontal: 8, vertical: 12)
            }
            .disabled(retrying)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, Metrics.spacingM)
        .padding(.vertical, 10)
        .background(BudgieColor.expenseFixed.ignoresSafeArea(edges: .top))
        .accessibilityElement(children: .combine)
    }
}
