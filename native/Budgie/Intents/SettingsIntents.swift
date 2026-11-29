import AppIntents
import BudgieCore
import Foundation

// The settings intents of APP_INTENTS_PLAN 5.5: Hide balances from
// Shortcuts, and a Focus filter that hides balances while a Focus is on.
// Both go through `setHideBalances` (via `AppModel+IntentSettings.swift`),
// so the store section, its `flutter.` mirror and the widget's privacy flag
// change together, as from Settings. No intent turns App Lock off or
// changes currency or locale.
//
// Both are writes (section 4): they run with App Lock on, and their
// dialogs carry no amounts.

// MARK: - Set Hide balances

/// Turn on, turn off or toggle, for `SetHideBalancesIntent`.
enum HideBalancesChangeAppEnum: String, AppEnum {
    case turnOn, turnOff, toggle

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Hide Balances Change")
    }

    static var caseDisplayRepresentations: [HideBalancesChangeAppEnum: DisplayRepresentation] {
        [
            .turnOn: DisplayRepresentation(title: "Turn On"),
            .turnOff: DisplayRepresentation(title: "Turn Off"),
            .toggle: DisplayRepresentation(title: "Toggle"),
        ]
    }
}

/// Turns Hide balances on or off, or toggles it (plan 5.5, P2). The value
/// set here is the user's own: a Focus filter that had turned it on no
/// longer turns it off when its Focus ends.
///
/// Requires the device to be unlocked: turning the setting off from the
/// Lock Screen would show balances to whoever opens Budgie next.
struct SetHideBalancesIntent: AppIntent {
    static let title: LocalizedStringResource = "Set Hide Balances"
    static var description: IntentDescription {
        IntentDescription(
            "Turns Budgie's Hide balances on or off. The Home Screen widget follows.",
            categoryName: "Settings")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Change", default: .toggle)
    var change: HideBalancesChangeAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$change) Hide Balances")
    }

    init() {}

    /// Returns whether Hide balances is on afterwards.
    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Bool> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        let hidden: Bool
        switch change {
        case .turnOn: hidden = true
        case .turnOff: hidden = false
        case .toggle: hidden = !session.hidesBalances
        }
        try IntentRuntime.requireSaved(await session.model.setHideBalancesByUser(hidden))
        let dialog: LocalizedStringResource = hidden ? "Hide balances is on." : "Hide balances is off."
        return .result(value: hidden, dialog: IntentDialog(dialog))
    }
}

// MARK: - Focus filter

/// Hides balances while a Focus is on (plan 5.5, P3), set up in Settings >
/// Focus > (a Focus) > Focus Filters > Budgie.
///
/// iOS runs `perform()` when the Focus starts, with the values chosen in
/// the filter, and when it ends, with the parameter back at its default.
/// So the default is off: "off" is both "this Focus does not hide
/// balances" and "the Focus ended", and either puts back the user's own
/// setting (`AppModel.applyFocusHideBalances`, which remembers through a
/// Swift-only preference whether the Focus or the user turned it on).
///
/// It runs automatically, often with the phone locked, so it does not ask
/// for the passcode. It still needs the store: when the model is not
/// already `.ready` and protected data is unavailable, which is whenever a
/// passcode-protected phone is locked (not only before the first unlock
/// after a reboot), `IntentRuntime` fails it with `.deviceLocked` and the
/// setting stays as it was. So with Budgie not running, a Focus that starts
/// on a locked phone does not hide balances, and one that ends there leaves
/// them hidden, the safe side. A known limit (APP_INTENTS_PLAN 5.5): lifting
/// it means changing bootstrap's readiness check, an owner decision.
struct HideBalancesFocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Hide Balances"
    static var description: IntentDescription {
        IntentDescription("Hides balances in Budgie while this Focus is on, and puts your own setting back after.")
    }

    @Dependency private var model: AppModel

    @Parameter(title: "Hide Balances", default: false)
    var hideBalances: Bool

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: hideBalances ? "Hide balances" : "Show balances as set")
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        let session = try await IntentRuntime.start(model, for: .write)
        try IntentRuntime.requireSaved(await session.model.applyFocusHideBalances(hideBalances))
        return .result()
    }
}
