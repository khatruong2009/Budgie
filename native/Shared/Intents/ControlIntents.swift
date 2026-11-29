import AppIntents
import Foundation

// The open-app intents behind the Control Center controls (APP_INTENTS_PLAN
// section 7). This file is compiled into both the app and the widget
// extension: a `ControlWidgetButton` in the extension must name its intent,
// and `openAppWhenRun` makes iOS run `perform()` in the app process, the
// only process that holds the model.
//
// The extension has no `AppModel` (the store lives in the app's
// Application Support, not the App Group), so nothing here names it. The
// app adds the `ControlRouteHandling` conformance to `ControlIntentRouting`
// in its own target (`Budgie/Intents/OpenIntents.swift`); `perform()` looks
// it up at run time. In the extension the lookup finds nothing and the
// intent only opens the app, which is still the control's promise.
//
// Device spike before shipping (plan section 7, REAL_DEVICE_CHECKLISTS):
// on iOS 18 and 26, with the app killed, in the background and with a sheet
// presented, run each control from Control Center, the Lock Screen and the
// Action button, and confirm that `perform()` runs in the app (the form
// opens, not just the app) and that the route opens over a presented sheet
// as `RouteOverPresentationUITests` checks for links. If iOS ever runs it in
// the extension instead, the fallback is to return
// `.result(opensIntent: OpenURLIntent(<the budgetapp:// link>))` (iOS 18),
// which reuses the existing link routing.

/// Which add route a control opens. The same three routes, in the same
/// order, as the quick actions and the `budgetapp://` links.
enum ControlRoute: String, Sendable, CaseIterable {
    case addExpense, addIncome, addByVoice
}

/// Implemented by the app target only (it alone can reach the model).
protocol ControlRouteHandling {
    /// Queues `route` on the app's single model, exactly as a quick action
    /// queues it, so App Lock, the tour and a running restore hold it until
    /// it may open.
    @MainActor static func openInApp(_ route: ControlRoute)
}

/// The run-time hop from a shared intent into the app's routing.
enum ControlIntentRouting {
    /// Queues `route` when this process is the app; does nothing in the
    /// widget extension. The metatype goes through `Any.Type` so the app's
    /// build, which can see the conformance, does not warn that the cast
    /// always succeeds.
    @MainActor static func open(_ route: ControlRoute) {
        let routing: Any.Type = ControlIntentRouting.self
        guard let handler = routing as? any ControlRouteHandling.Type else { return }
        handler.openInApp(route)
    }
}

/// Control Center's "Add Expense": opens the empty add expense form.
/// Hidden from Shortcuts and Siri, which use the app's `AddExpenseIntent`
/// (with its optional prefill) instead.
struct AddExpenseControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Expense"
    static var description: IntentDescription { IntentDescription("Opens Budgie's add expense form.") }
    static let openAppWhenRun = true
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlIntentRouting.open(.addExpense)
        return .result()
    }
}

/// Control Center's "Add Income": opens the empty add income form.
struct AddIncomeControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Income"
    static var description: IntentDescription { IntentDescription("Opens Budgie's add income form.") }
    static let openAppWhenRun = true
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlIntentRouting.open(.addIncome)
        return .result()
    }
}

/// Control Center's "Add by Voice": opens the recording sheet. Voice stays
/// in the foreground (FULL_APP_PLAN section 6); the control never records
/// by itself.
struct AddByVoiceControlIntent: AppIntent {
    static let title: LocalizedStringResource = "Add by Voice"
    static var description: IntentDescription {
        IntentDescription("Opens Budgie and starts recording a transaction.")
    }
    static let openAppWhenRun = true
    static let isDiscoverable = false

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        ControlIntentRouting.open(.addByVoice)
        return .result()
    }
}
