import AppIntents
import BudgieCore
import Foundation

// The Worth intent of APP_INTENTS_PLAN 5.3: record an account's balance for
// a month in the background, as the account editor's Save does when an
// account is edited (`AccountEditorDialog.save`). A write (section 4): it
// runs with App Lock on and then confirms without the amount (Q1).

/// Records an account's balance for a month without opening Budgie (plan
/// 5.3, P2).
///
/// Same call as the editor: `updateNetWorthEntry` with the account's
/// current name and type (a rename or a type change made in the app since
/// the shortcut was built is kept), the balance, and the month at
/// `DateTime(y, m)` with no `recordedAt`. The model then places the
/// snapshot as the editor's does: at now for the current month (a new
/// point in the month's history), at the month's end-of-month sentinel for
/// an earlier one (replacing the balance that month had).
///
/// One difference: with no date the editor starts on the Worth tab's
/// selected month, which may be any month the user last looked at; a
/// shortcut has no such context, so no date is the current month.
struct UpdateAccountBalanceIntent: AppIntent {
    static let title: LocalizedStringResource = "Update Account Balance"
    static var description: IntentDescription {
        IntentDescription(
            "Records an account's balance for a month in Budgie. With no date, the balance is for this month.",
            categoryName: "Worth")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Account")
    var account: AccountEntity

    /// 0 or more, as the editor's field: a liability's balance is the
    /// amount owed, entered as a positive number.
    @Parameter(title: "Balance")
    var balance: Double

    /// Any day in the month the balance is for. Nil is this month.
    @Parameter(title: "Month")
    var date: Date?

    static var parameterSummary: some ParameterSummary {
        Summary("Set \(\.$account) to \(\.$balance)") {
            \.$date
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AccountEntity> & ProvidesDialog {
        let session = try await IntentRuntime.start(model, for: .write)
        let entry = try account.resolve(in: session)
        // `NetWorthAmountInput.parse`'s rule (finite, 0 or more) and the
        // editor's copy.
        guard balance.isFinite, balance >= 0 else { throw BudgieIntentError.rejected("Enter a valid balance") }
        let month = try Self.balanceMonth(session.month(date), in: session)

        try IntentRuntime.requireSaved(
            await session.model.updateNetWorthEntry(
                id: entry.id, name: entry.name, type: entry.type, amount: balance, month: month))

        let updated = session.model.netWorthEntry(id: entry.id) ?? entry
        let dialog: String
        if session.confirmsWithoutAmounts {
            dialog = "Saved to Budgie."
        } else {
            dialog = "Updated \(entry.name) to \(session.money(balance)) for \(DartDateFormat.yMMMM(month))."
        }
        return .result(value: AccountEntity(updated), dialog: IntentDialog("\(dialog)"))
    }

    /// The editor's month grid: January 1970 through this month (later
    /// months are disabled there, as Flutter's picker ends on the last day
    /// of this month).
    @MainActor
    static func balanceMonth(_ month: DartDateTime, in session: IntentSession) throws -> DartDateTime {
        let calendar = session.model.calendar
        guard month <= calendar.month(of: session.now) else {
            throw BudgieIntentError.rejected("Choose this month or an earlier one.")
        }
        guard month >= calendar.date(1970, 1) else {
            throw BudgieIntentError.rejected("Choose a month from January 1970 on.")
        }
        return month
    }
}
