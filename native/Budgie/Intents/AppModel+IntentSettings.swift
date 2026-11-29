import BudgieCore
import Foundation

// The model side of the Hide balances intents (APP_INTENTS_PLAN 5.5). Both
// change the setting only through `setHideBalances` (the store section, its
// `flutter.hide_balances` mirror and the widget's privacy flag, D12); what
// is new is one Swift-only preference remembering that a Focus, not the
// user, turned the setting on, so the Focus filter can put the user's own
// value back when the Focus ends.

/// Preference keys the intents own. `native.` keeps them out of Flutter's
/// `flutter.`-filtered plugin (MIGRATION_SPEC section 3), so a downgrade to
/// 3.4.0 ignores them and the store format is untouched.
enum IntentPreferenceKey {
    /// A CFBoolean `true` while Hide balances is on only because a Focus
    /// with Budgie's filter turned it on; removed otherwise (never stored
    /// false, so "absent" is the one off state).
    static let hideBalancesSetByFocus = "native.intents.hideBalancesSetByFocus"
}

extension AppModel {
    /// Whether the current Hide balances "on" came from a Focus filter.
    var hideBalancesSetByFocus: Bool { preferences.bool(IntentPreferenceKey.hideBalancesSetByFocus) ?? false }

    private func setHideBalancesSetByFocus(_ value: Bool) {
        preferences.set(value ? PreferenceValue.bool(true) : nil, forKey: IntentPreferenceKey.hideBalancesSetByFocus)
    }

    /// The user chose a value (`SetHideBalancesIntent`): it is theirs now,
    /// so a Focus ending later leaves it alone.
    @discardableResult
    func setHideBalancesByUser(_ hidden: Bool) async -> Bool {
        setHideBalancesSetByFocus(false)
        return await setHideBalances(hidden)
    }

    /// `HideBalancesFocusFilter`: a Focus starting with the filter on
    /// (`focusHides` true) hides balances, and the Focus ending (or the
    /// filter switched off) puts back what the user had.
    ///
    /// - Turning on when Hide balances is already on changes nothing and
    ///   leaves the flag as it is: an "on" the user chose stays theirs, so
    ///   the Focus ending does not turn it off.
    /// - Turning on from off sets the flag first, then the setting: if the
    ///   app stops in between, the flag without the setting is harmless
    ///   (the Focus ending finds the setting already off).
    /// - Ending clears the flag and turns the setting off only when the
    ///   flag was set and the setting is still on.
    ///
    /// True when the stored state is what was asked (or nothing was to do);
    /// false when the write was not verified (the change is in memory, as
    /// for any failed save).
    func applyFocusHideBalances(_ focusHides: Bool) async -> Bool {
        let hidden = data?.appSettings.hideBalances ?? false
        if focusHides {
            guard !hidden else { return true }
            setHideBalancesSetByFocus(true)
            return await setHideBalances(true)
        }
        guard hideBalancesSetByFocus else { return true }
        setHideBalancesSetByFocus(false)
        guard hidden else { return true }
        return await setHideBalances(false)
    }
}
