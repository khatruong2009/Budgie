import AppIntents
import Foundation

/// Why an App Intent did not do what it was asked (APP_INTENTS_PLAN 3.1).
/// Siri speaks, and Shortcuts shows, `localizedStringResource`, so every
/// case carries copy a person can act on, in the app's English.
///
/// Thrown by `IntentRuntime` (the start-up and App Lock checks, the save
/// outcome) and by the entity resolvers (`.notFound`). An intent never
/// invents its own wording for these situations: one place keeps Siri,
/// Shortcuts and the in-app banners saying the same thing.
enum BudgieIntentError: Error, Equatable, CustomLocalizedStringResourceConvertible {
    /// Protected data is unavailable (before the first unlock after a
    /// reboot, or locked mid-start): bootstrap would wait indefinitely, so
    /// the intent stops instead.
    case deviceLocked
    /// The model's phase is `.blocked`: the store could not be read or the
    /// pre-migration copy could not be made. Only the app can show why.
    case storeUnavailable
    /// App Lock is on and the intent reads financial data (section 4). Read
    /// intents throw `needsToContinueInForegroundError` instead when they
    /// can (`IntentRuntime.start(_:for:intent:)`); this is the fallback.
    case appLocked
    /// A backup restore is running: a write would be refused by `persist`,
    /// and a read would show data about to be replaced.
    case restoring
    /// The change is in memory but the write was not verified (`persist`
    /// returned false): the unsaved banner and the background retry take
    /// over, as for any failed save in the app.
    case notSaved
    /// Validation refused the input, with the copy the matching form would
    /// show (for example "Amount must be greater than 0").
    case rejected(String)
    /// A category, goal, account, tag or transaction chosen when the
    /// shortcut was built is gone (deleted, archived, or no longer readable).
    case notFound

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .deviceLocked:
            "Unlock your iPhone first, then try again."
        case .storeUnavailable:
            "Budgie can't open your data right now. Open Budgie to see what happened."
        case .appLocked:
            "Budgie is locked. Open Budgie to see this."
        case .restoring:
            "Budgie is restoring a backup. Try again when it has finished."
        case .notSaved:
            "Saved in this iPhone's memory only. Open Budgie and tap Retry."
        case .rejected(let message):
            "\(message)"
        case .notFound:
            "That item is no longer in Budgie. Edit the shortcut to choose another."
        }
    }
}
