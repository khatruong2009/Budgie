import AppIntents
import BudgieCore
import Foundation

// The open-app intents (APP_INTENTS_PLAN 5.1). Each one only queues a route
// on the app's single model (`AddRoute`, `pendingTab`) with
// `openAppWhenRun`, the way a quick action does: `MainView` opens it once
// `canOpenRoutes` is true, so App Lock's lock screen, the first-launch tour
// and a running restore hold it in the one place they already do (plan 3.4,
// section 4: "Opens; the lock screen shows first").
//
// Quick actions and `budgetapp://` links are untouched; they keep queueing
// `.expense(nil)`, `.income(nil)` and `.voice`.
//
// No `supportedModes` (the iOS 26 replacement for `openAppWhenRun`): it is
// left out until the project builds with the iOS 26 SDK, where it can be
// added behind `@available(iOS 26, *)`. `openAppWhenRun` still works there.
//
// Not built: `OpenGoalIntent` and `OpenAccountIntent` (P3). The routing API
// has no pending goal or account page to push (`pendingTab` only switches
// tabs), and a goal parameter that only opens the Goals tab would promise
// more than it does. `OpenTabIntent` covers the tab switch.

// MARK: - Add expense / income

/// What `AddExpenseIntent` and `AddIncomeIntent` share: turning their
/// optional parameters into the form's prefill and queueing it.
@MainActor
enum OpenAddForm {
    /// Validates the parameters as the form would, then queues the add
    /// form for `type`. With nothing given it is the plain add form, the
    /// same route as the quick action.
    ///
    /// - The amount, when given, must be finite and greater than 0 (the
    ///   form's copy); a prefilled form never shows a value Save refuses.
    /// - The description is Dart-trimmed; blank is none.
    /// - The category resolves to its current name (it follows a rename;
    ///   archived or deleted is `.notFound`). It must be of `type`: the
    ///   category picker lists only that type's categories, and the form
    ///   would otherwise silently swap in the first one.
    /// - The date becomes the local day at midnight, what the form stores
    ///   for a picked day, and must fall in the form's range
    ///   (`TransactionIntentSupport.validDay`).
    ///
    /// The model is started only to resolve a category, and then with
    /// `.names` access (allowed with App Lock on and during a restore, the
    /// route still waits for both). Without a category nothing is read, so
    /// the route queues even while the store is still opening.
    static func open(
        _ type: TransactionType, amount: Double?, description: String?, category: CategoryEntity?,
        date: Date?, model: AppModel
    ) async throws {
        var validAmount: Double?
        if let amount { validAmount = try IntentRuntime.validAmount(amount) }
        var categoryName: String?
        if let category {
            let session = try await IntentRuntime.start(model, for: .names)
            let info = try category.resolve(in: session)
            try TransactionIntentSupport.requireType(type, of: info)
            categoryName = info.name
        }
        // The form's range (January 1, 2000 through today): a prefill
        // outside it would widen the form's picker to a day it never offers.
        let day = try TransactionIntentSupport.validDay(date.map(model.calendar.day(containing:)), model: model)
        let prefill = AddPrefill(
            amount: validAmount, description: IntentRuntime.trimmed(description), category: categoryName,
            date: day)
        model.openAddForm(type, prefill: prefill)
    }
}

/// Opens Budgie's add expense form, optionally filled in. The user still
/// reviews and taps Save; `LogTransactionIntent` is the one that saves
/// without opening the app.
struct AddExpenseIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Expense"
    static var description: IntentDescription {
        IntentDescription("Opens Budgie's add expense form, filled in with anything you give here.")
    }
    static let openAppWhenRun = true

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "Description")
    var descriptionText: String?

    @Parameter(title: "Category")
    var category: CategoryEntity?

    @Parameter(title: "Date")
    var date: Date?

    @Dependency private var model: AppModel

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Add an expense in Budgie") {
            \.$amount
            \.$descriptionText
            \.$category
            \.$date
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await OpenAddForm.open(
            .expense, amount: amount, description: descriptionText, category: category, date: date, model: model)
        return .result()
    }
}

/// Opens Budgie's add income form, optionally filled in.
struct AddIncomeIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Income"
    static var description: IntentDescription {
        IntentDescription("Opens Budgie's add income form, filled in with anything you give here.")
    }
    static let openAppWhenRun = true

    @Parameter(title: "Amount")
    var amount: Double?

    @Parameter(title: "Description")
    var descriptionText: String?

    @Parameter(title: "Category")
    var category: CategoryEntity?

    @Parameter(title: "Date")
    var date: Date?

    @Dependency private var model: AppModel

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Add income in Budgie") {
            \.$amount
            \.$descriptionText
            \.$category
            \.$date
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await OpenAddForm.open(
            .income, amount: amount, description: descriptionText, category: category, date: date, model: model)
        return .result()
    }
}

// MARK: - Voice

/// Opens the recording sheet, as the "Add by Voice" quick action does.
/// Voice entry stays in the foreground (FULL_APP_PLAN section 6): this
/// never records in the background. A second request while a voice flow is
/// up is dropped by the presenter, as before.
struct AddByVoiceIntent: AppIntent {
    static let title: LocalizedStringResource = "Add by Voice"
    static var description: IntentDescription {
        IntentDescription("Opens Budgie and starts recording a transaction for you to review.")
    }
    static let openAppWhenRun = true

    @Dependency private var model: AppModel

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        model.pendingAdd = .voice
        return .result()
    }
}

// MARK: - Tabs

/// Switches Budgie to one of its five tabs. Like a tap on the tab bar, it
/// leaves each tab's pushed pages, and anything presented, as they are.
struct OpenTabIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Tab"
    static var description: IntentDescription {
        IntentDescription("Opens Budgie on Home, Worth, Goals, Spend or Flow.")
    }
    static let openAppWhenRun = true

    @Parameter(title: "Tab")
    var tab: BudgieTabAppEnum

    @Dependency private var model: AppModel

    init() {}

    init(tab: BudgieTabAppEnum) {
        self.tab = tab
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$tab) in Budgie")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        model.openTab(tab.appTab)
        return .result()
    }
}

// MARK: - Transaction

/// Opens a transaction's edit form (P3). The transaction parameter can
/// only be chosen while App Lock is off (`TransactionQuery` lists nothing
/// otherwise); once chosen, the form still waits behind the lock screen
/// like any route.
struct OpenTransactionIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Transaction"
    static var description: IntentDescription {
        IntentDescription("Opens a transaction in Budgie so you can edit it.")
    }
    static let openAppWhenRun = true

    @Parameter(title: "Transaction")
    var transaction: TransactionEntity

    @Dependency private var model: AppModel

    init() {}

    static var parameterSummary: some ParameterSummary {
        Summary("Open \(\.$transaction) in Budgie")
    }

    /// A row already known to be gone fails with `.notFound` rather than
    /// opening the app on nothing. Before the store is ready it cannot be
    /// checked; the route queues and `takePendingAdd` drops it then if the
    /// row is gone.
    @MainActor
    func perform() async throws -> some IntentResult {
        if model.phase == .ready, model.transactionRecord(id: transaction.id) == nil {
            throw BudgieIntentError.notFound
        }
        model.openEditForm(transactionID: transaction.id)
        return .result()
    }
}

// MARK: - Control Center

/// The app side of the shared control intents (`Shared/Intents/ControlIntents.swift`):
/// only the app target adds this conformance, so a control queues its
/// route when iOS runs it here and only opens the app anywhere else. Each
/// route is the one the matching quick action queues.
extension ControlIntentRouting: ControlRouteHandling {
    @MainActor
    static func openInApp(_ route: ControlRoute) {
        let model = AppDelegate.model
        switch route {
        case .addExpense: model.pendingAdd = .expense(nil)
        case .addIncome: model.pendingAdd = .income(nil)
        case .addByVoice: model.pendingAdd = .voice
        }
    }
}
