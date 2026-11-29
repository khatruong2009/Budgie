import AppIntents
import BudgieCore
import Foundation
import UIKit

// The runtime every data intent and entity query goes through
// (APP_INTENTS_PLAN 3.2 and section 4). It owns the start-up checks, the
// App Lock and Hide balances policy, the save outcome mapping and the
// boundary conversions (money, dates), so no intent decides them alone.
//
// The model is the app's single `AppDelegate.model`, registered with
// `AppDependencyManager` at launch (`IntentRuntime.registerDependencies()`).
// Intents and queries read it with `@Dependency private var model: AppModel`;
// a second `AppModel` would race the first on the store file.

/// What an intent or query is about to do, which decides the section 4
/// App Lock policy.
enum IntentAccess: Sendable, Equatable {
    /// A change that is not read back: log a transaction, add to a goal,
    /// update a balance, a setting. Runs with App Lock on, but must then
    /// confirm without amounts or totals (`IntentSession.confirmsWithoutAmounts`).
    case write
    /// Numbers read back (safe to spend, summaries, net worth, progress).
    /// Refused while App Lock is on.
    case read
    /// Transaction descriptions and amounts: the transaction query, find,
    /// edit and delete. Refused while App Lock is on, like a read.
    case transactionData
    /// Category, goal, account and tag names for Shortcuts' parameter
    /// pickers. Allowed with App Lock on and during a restore (names only;
    /// no entity's display carries an amount).
    case names
}

@MainActor
enum IntentRuntime {
    // MARK: - Registration

    /// Called once from `AppDelegate.application(_:didFinishLaunchingWithOptions:)`,
    /// before any intent can run: every `@Dependency var model: AppModel`
    /// then resolves to the app's one model. It also starts the App
    /// Shortcuts' parameter refresh (`ShortcutParameterRefresh`), which
    /// tells iOS the goal and account names once bootstrap is ready and
    /// again whenever they change.
    static func registerDependencies() {
        let model = AppDelegate.model
        AppDependencyManager.shared.add(dependency: { model })
        ShortcutParameterRefresh.watch(model)
    }

    // MARK: - Start

    /// How often the model's phase is checked while another caller's
    /// bootstrap runs. The wait itself has no limit of its own: the system
    /// cancels an intent that runs too long, and `Task.sleep` then throws.
    private static let startPoll: Duration = .milliseconds(50)

    /// The checks of plan 3.2 steps 1 to 3, for an entity query or an
    /// intent that cannot continue in the foreground. App Lock refuses
    /// `.read` and `.transactionData` with `BudgieIntentError.appLocked`.
    static func start(_ model: AppModel, for access: IntentAccess) async throws -> IntentSession {
        try await waitUntilReady(model)
        guard let settings = model.data?.appSettings else { throw BudgieIntentError.storeUnavailable }
        if access != .names && model.isRestoring { throw BudgieIntentError.restoring }
        if settings.appLockEnabled && (access == .read || access == .transactionData) {
            throw BudgieIntentError.appLocked
        }
        return IntentSession(model: model, access: access, settings: settings)
    }

    /// `start(_:for:)` for an intent: with App Lock on, a read or
    /// transaction intent asks to continue in Budgie ("Budgie is locked.
    /// Open Budgie to see this.") instead of failing, and opening it lands
    /// on Home behind the lock screen (the route waits for the unlock like
    /// any other, `canOpenRoutes`).
    ///
    /// `needsToContinueInForegroundError` is declared on
    /// `ForegroundContinuableIntent` (iOS 16), so every intent that passes
    /// itself here conforms to it.
    static func start(
        _ model: AppModel, for access: IntentAccess, intent: some ForegroundContinuableIntent
    ) async throws -> IntentSession {
        do {
            return try await start(model, for: access)
        } catch BudgieIntentError.appLocked {
            throw intent.needsToContinueInForegroundError(
                IntentDialog(BudgieIntentError.appLocked.localizedStringResource),
                continuation: { @MainActor in model.pendingTab = .home })
        }
    }

    /// For entity queries: nil when App Lock refuses the access (the query
    /// then returns no rows, so Shortcuts' editor lists nothing, section 4);
    /// any other refusal is thrown.
    static func queryStart(_ model: AppModel, for access: IntentAccess) async throws -> IntentSession? {
        do {
            return try await start(model, for: access)
        } catch BudgieIntentError.appLocked {
            return nil
        }
    }

    /// Plan 3.2 steps 1 and 2. Bootstrap deliberately waits for protected
    /// data without a timeout, so the availability is checked first and a
    /// locked device fails at once. `model.start()` returns immediately
    /// while another caller's bootstrap is in flight (the scene's), so it
    /// runs in its own task and the phase is watched instead: an intent
    /// never hangs inside a bootstrap that is itself waiting for an unlock.
    /// A blocked start is not retried here: only the app's blocked screen
    /// offers that (`retryStart`), with the reason in front of the user.
    private static func waitUntilReady(_ model: AppModel) async throws {
        if case .blocked = model.phase { throw BudgieIntentError.storeUnavailable }
        if model.phase != .ready {
            guard UIApplication.shared.isProtectedDataAvailable else { throw BudgieIntentError.deviceLocked }
            Task { await model.start() }
            // A bootstrap already waiting for the unlock resumes on the
            // monitor's notification, a moment after the flag reads true.
            while model.phase == .starting
                || (model.phase == .waitingForUnlock && UIApplication.shared.isProtectedDataAvailable)
            {
                try await Task.sleep(for: startPoll)
            }
        }
        switch model.phase {
        case .ready: break
        case .waitingForUnlock: throw BudgieIntentError.deviceLocked
        case .blocked, .starting: throw BudgieIntentError.storeUnavailable
        }
    }

    // MARK: - Outcomes (plan 3.2 step 5)

    /// A `Bool` mutation (`addTransaction`, `updateNetWorthEntry`,
    /// `setHideBalances`, ...). Call it only after validating the input the
    /// way the form does: false then means the write was not verified, and
    /// the change stays in memory behind the unsaved banner.
    static func requireSaved(_ saved: Bool) throws {
        guard saved else { throw BudgieIntentError.notSaved }
    }

    /// A `SaveOutcome` mutation (goals, `updateTransaction`,
    /// `deleteTransaction`). `.rejected` changed nothing; `rejection` is the
    /// copy the matching form would show (for an id that is gone, pass
    /// nil: `.notFound`).
    static func requireSaved(_ outcome: AppModel.SaveOutcome, rejection: String?) throws {
        switch outcome {
        case .saved: return
        case .failed: throw BudgieIntentError.notSaved
        case .rejected: throw rejection.map(BudgieIntentError.rejected) ?? BudgieIntentError.notFound
        }
    }

    /// An `EditOutcome` (categories, tags, rules). `.unchanged` is success:
    /// the stored state is already what was asked.
    static func requireSaved<E: Error>(_ outcome: AppModel.EditOutcome<E>, message: (E) -> String) throws {
        switch outcome {
        case .saved, .unchanged: return
        case .failed: throw BudgieIntentError.notSaved
        case .rejected(let error): throw BudgieIntentError.rejected(message(error))
        }
    }

    // MARK: - Validation (plan 3.2 step 4)

    /// The add form's amount rule (`TransactionFormView`): finite and
    /// greater than zero, with its copy. Every amount parameter goes
    /// through this before any mutation; the mutations also refuse
    /// non-finite values, but would report it as a failed save.
    static func validAmount(_ value: Double) throws -> Double {
        guard value.isFinite else { throw BudgieIntentError.rejected("Please enter a valid number") }
        guard value > 0 else { throw BudgieIntentError.rejected("Amount must be greater than 0") }
        return value
    }

    /// Dart `trim` of a text parameter; nil for nil or blank.
    static func trimmed(_ text: String?) -> String? {
        guard let text else { return nil }
        let value = DartString.trim(text)
        return value.isEmpty ? nil : value
    }
}

/// What an intent may do once `IntentRuntime.start` passed, and the
/// boundary helpers that apply the section 4 policy. Built per run: it
/// reads the settings at that moment.
@MainActor
struct IntentSession {
    let model: AppModel
    let access: IntentAccess
    /// The settings when the checks passed (the store is loaded then).
    let settings: AppSettings

    /// App Lock is on (only a `.write` or `.names` session exists then).
    var appLockEnabled: Bool { settings.appLockEnabled }

    /// Hide balances is on: amounts are masked unless the intent's "Show
    /// real amount" parameter is on (Q2).
    var hidesBalances: Bool { settings.hideBalances }

    /// Q1: a write with App Lock on confirms without amounts or totals
    /// ("Added to Budgie"). Writes check this before building a dialog.
    var confirmsWithoutAmounts: Bool { access == .write && appLockEnabled }

    var now: DartDateTime { model.now }

    // MARK: Money

    /// `model.moneyFormatter` (currency, locale override, Hide balances),
    /// with the mask lifted only when the intent's "Show real amount"
    /// parameter is on. With Hide balances off the parameter changes
    /// nothing.
    func formatter(showRealAmount: Bool = false) -> MoneyFormatter {
        var formatter = model.moneyFormatter
        if showRealAmount { formatter.hideBalances = false }
        return formatter
    }

    /// One amount for a dialog or snippet: masked ("••••") under Hide
    /// balances unless `showRealAmount`.
    func money(_ value: Double, showRealAmount: Bool = false, decimalDigits: Int = 2) -> String {
        formatter(showRealAmount: showRealAmount).format(value, decimalDigits: decimalDigits)
    }

    /// `money` with a leading sign (net, change vs last month).
    func signedMoney(_ value: Double, showRealAmount: Bool = false, plusForPositive: Bool = true) -> String {
        formatter(showRealAmount: showRealAmount).formatSigned(value, plusForPositive: plusForPositive)
    }

    /// Whether real numbers may leave the app in this run: Hide balances
    /// off, or the user turned "Show real amount" on.
    func showsRealAmounts(showRealAmount: Bool) -> Bool { !hidesBalances || showRealAmount }

    /// The value a read intent returns to Shortcuts: nil while Hide
    /// balances masks it and "Show real amount" is off (Q2), so a shortcut
    /// cannot pass on a number the app would not show.
    func outputValue(_ value: Double, showRealAmount: Bool) -> Double? {
        showsRealAmounts(showRealAmount: showRealAmount) ? value : nil
    }

    // MARK: Dates (plan 3.3)

    /// A date parameter as the stored local day (`DateTime(y, m, d)`, what
    /// the form stores for a picked day). Nil stays nil: the caller uses
    /// `now` as the form does when no day is picked.
    func day(_ date: Date?) -> DartDateTime? { date.map(model.calendar.day(containing:)) }

    /// A date parameter as its local month (`DateTime(y, m)`); nil is the
    /// current month.
    func month(_ date: Date?) -> DartDateTime {
        guard let date else { return model.calendar.month(of: now) }
        return model.calendar.month(containing: date)
    }
}
