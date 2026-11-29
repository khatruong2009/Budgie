import AppIntents
import BudgieCore
import Foundation
import SwiftUI

// The read intents of APP_INTENTS_PLAN 5.4: safe to spend, a month's
// summary, a budget's status, net worth and a goal's progress, in the
// background. Each one:
//
// - starts with `IntentRuntime.start(_:for: .read, intent:)`: the start-up
//   and restore checks, and with App Lock on a "Budgie is locked. Open
//   Budgie to see this." continuation that opens Home behind the lock
//   screen (section 4);
// - reads the number through the function the screen calls (Home's
//   `SafeToSpend.calculate`, the ledger's month summary, `budgetOverview`,
//   Worth's totals and `netWorthChange`, the goal record), so no new
//   calculation;
// - returns one number to Shortcuts (`ReturnsValue<Double?>`), chosen by its
//   "Value" parameter, plus a dialog and a `ReadSnippet` that carry all of
//   them.
//
// Hide balances (Q2): every amount goes through `IntentSession`, so the
// dialog and the snippet are masked ("••••") and the returned value is nil
// unless the shortcut's "Show Real Amount" is on. With Hide balances off
// that parameter changes nothing. A nil value can also mean "nothing to
// return" (no budget for the category, no change vs last month); the
// dialog then says which.
//
// The result is `Double?`, not `Double`: an `IntentResult` cannot return
// "no value" otherwise, and a masked zero would be a wrong number passed
// on silently. Shortcuts shows a nil result as an empty output.

// MARK: - Value choices

/// Which number `GetSafeToSpendIntent` returns.
enum SafeToSpendFigureAppEnum: String, AppEnum {
    case safeToSpend, dailyAllowance

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Safe to Spend Value")
    }

    static var caseDisplayRepresentations: [SafeToSpendFigureAppEnum: DisplayRepresentation] {
        [
            .safeToSpend: DisplayRepresentation(title: "Safe to Spend"),
            .dailyAllowance: DisplayRepresentation(title: "Daily Allowance"),
        ]
    }
}

/// Which number `GetMonthSummaryIntent` returns.
enum MonthSummaryFigureAppEnum: String, AppEnum {
    case net, income, expenses

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Month Summary Value")
    }

    static var caseDisplayRepresentations: [MonthSummaryFigureAppEnum: DisplayRepresentation] {
        [
            .net: DisplayRepresentation(title: "Net"),
            .income: DisplayRepresentation(title: "Income"),
            .expenses: DisplayRepresentation(title: "Expenses"),
        ]
    }
}

/// Which number `GetBudgetStatusIntent` returns.
enum BudgetStatusFigureAppEnum: String, AppEnum {
    case remaining, spent, limit

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Budget Value")
    }

    static var caseDisplayRepresentations: [BudgetStatusFigureAppEnum: DisplayRepresentation] {
        [
            .remaining: DisplayRepresentation(title: "Remaining"),
            .spent: DisplayRepresentation(title: "Spent"),
            .limit: DisplayRepresentation(title: "Limit"),
        ]
    }
}

/// Which number `GetNetWorthIntent` returns.
enum NetWorthFigureAppEnum: String, AppEnum {
    case netWorth, change

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Net Worth Value")
    }

    static var caseDisplayRepresentations: [NetWorthFigureAppEnum: DisplayRepresentation] {
        [
            .netWorth: DisplayRepresentation(title: "Net Worth"),
            .change: DisplayRepresentation(title: "Change vs Last Month"),
        ]
    }
}

/// Which number `GetGoalProgressIntent` returns.
enum GoalProgressFigureAppEnum: String, AppEnum {
    case percent, saved, target, remaining

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Goal Value")
    }

    static var caseDisplayRepresentations: [GoalProgressFigureAppEnum: DisplayRepresentation] {
        [
            .percent: DisplayRepresentation(title: "Percent Saved"),
            .saved: DisplayRepresentation(title: "Saved"),
            .target: DisplayRepresentation(title: "Target"),
            .remaining: DisplayRepresentation(title: "Remaining"),
        ]
    }
}

// MARK: - Shared

@MainActor
private enum ReadIntentSupport {
    /// The loaded data. `IntentRuntime.start` only returns once the store
    /// is loaded, so this fails only if a restore replaced it meanwhile.
    static func data(_ session: IntentSession) throws -> FinancialData {
        guard let data = session.model.data else { throw BudgieIntentError.storeUnavailable }
        return data
    }

    /// "this month" for the current month, else "in November 2026".
    static func monthPhrase(_ month: DartDateTime, session: IntentSession) -> String {
        DartCalendar.isSameMonth(month, session.now) ? "this month" : "in \(DartDateFormat.yMMMM(month))"
    }

    /// A sign colour only when the real number shows: under the mask the
    /// colour alone would tell whether the number is negative.
    static func signColor(_ value: Double, showsReal: Bool) -> Color {
        guard showsReal else { return BudgieColor.textPrimary }
        return value < 0 ? BudgieColor.spent : BudgieColor.income
    }
}

// MARK: - Safe to spend

/// What is safe to spend for the rest of this month and the daily
/// allowance, as Home's safe-to-spend card shows them (plan 5.4, P1).
/// Always the current month, whichever month Home has selected.
struct GetSafeToSpendIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Get Safe to Spend"
    static var description: IntentDescription {
        IntentDescription(
            "Tells you what is safe to spend for the rest of this month and your daily allowance, as Budgie's Home shows them.",
            categoryName: "Summaries")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Value", default: .safeToSpend)
    var figure: SafeToSpendFigureAppEnum

    /// Q2: with Hide balances on, the real numbers only when this is on.
    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real number instead of a masked one.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$figure) from Budgie") {
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double?> & ProvidesDialog & ShowsSnippetView {
        let session = try await IntentRuntime.start(model, for: .read, intent: self)
        guard let breakdown = session.model.intentSafeToSpend() else { throw BudgieIntentError.storeUnavailable }
        let formatter = session.formatter(showRealAmount: showRealAmount)
        // Home's card copy: "Safe to spend" / "Projected shortfall", whole
        // units, "$30/day for 14 days left".
        let card = HomeSummary.safeToSpendCard(breakdown, formatter: formatter)

        let value: Double
        switch figure {
        case .safeToSpend: value = breakdown.safeToSpend
        case .dailyAllowance: value = breakdown.dailyAllowance
        }
        let showsReal = session.showsRealAmounts(showRealAmount: showRealAmount)

        let dialog = "\(card.title): \(card.amount). \(card.subtitle)."
        let snippet = ReadSnippet(
            eyebrow: "\(card.title) \u{00B7} \(DartDateFormat.MMMM(breakdown.month))",
            headline: card.amount,
            headlineColor: card.isOver && showsReal ? BudgieColor.danger : BudgieColor.textPrimary,
            caption: card.subtitle,
            accessibilityLabel: dialog)
        return .result(
            value: session.outputValue(value, showRealAmount: showRealAmount), dialog: IntentDialog("\(dialog)"),
            view: snippet)
    }
}

// MARK: - Month summary

/// Income, expenses and net for a month, the current one by default (plan
/// 5.4, P1): the ledger's month summary, which Home's hero and Flow read.
struct GetMonthSummaryIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Get Month Summary"
    static var description: IntentDescription {
        IntentDescription(
            "Tells you a month's income, expenses and net in Budgie. With no month, this month.",
            categoryName: "Summaries")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    /// Any day in the month; nil is the current month.
    @Parameter(title: "Month")
    var month: Date?

    @Parameter(title: "Value", default: .net)
    var figure: MonthSummaryFigureAppEnum

    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real numbers instead of masked ones.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$figure) for \(\.$month) from Budgie") {
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double?> & ProvidesDialog & ShowsSnippetView {
        let session = try await IntentRuntime.start(model, for: .read, intent: self)
        let monthStart = session.month(month)
        let summary = await session.model.intentLedger().summary(forMonth: monthStart)

        let value: Double
        switch figure {
        case .net: value = summary.net
        case .income: value = summary.income
        case .expenses: value = summary.expenses
        }
        let showsReal = session.showsRealAmounts(showRealAmount: showRealAmount)
        let income = session.money(summary.income, showRealAmount: showRealAmount)
        let expenses = session.money(summary.expenses, showRealAmount: showRealAmount)
        let net = session.signedMoney(summary.net, showRealAmount: showRealAmount)
        let monthName = DartDateFormat.yMMMM(monthStart)

        let dialog: String
        if summary.transactionCount == 0 {
            dialog = "No transactions \(ReadIntentSupport.monthPhrase(monthStart, session: session)) yet."
        } else {
            dialog = "\(monthName): \(income) in, \(expenses) out, net \(net)."
        }
        let snippet = ReadSnippet(
            eyebrow: "Net \u{00B7} \(monthName)",
            headline: net,
            headlineColor: ReadIntentSupport.signColor(summary.net, showsReal: showsReal),
            caption: summary.transactionCount == 0 ? "No transactions yet" : nil,
            rows: [.init(label: "Income", value: income), .init(label: "Expenses", value: expenses)],
            accessibilityLabel: dialog)
        return .result(
            value: session.outputValue(value, showRealAmount: showRealAmount), dialog: IntentDialog("\(dialog)"),
            view: snippet)
    }
}

// MARK: - Budget status

/// Spent, limit and what is left of an expense category's monthly budget
/// (plan 5.4, P2), as Home's budgets section shows it: `budgetOverview` of
/// the month's ledger summary. The current month unless one is given.
struct GetBudgetStatusIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Get Budget Status"
    static var description: IntentDescription {
        IntentDescription(
            "Tells you how much of a category's monthly budget is spent and how much is left.",
            categoryName: "Summaries")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    /// An expense category; budgets are set on expense categories only.
    @Parameter(title: "Category")
    var category: CategoryEntity

    /// Any day in the month; nil is the current month.
    @Parameter(title: "Month")
    var month: Date?

    @Parameter(title: "Value", default: .remaining)
    var figure: BudgetStatusFigureAppEnum

    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real numbers instead of masked ones.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$figure) of the \(\.$category) budget") {
            \.$month
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double?> & ProvidesDialog & ShowsSnippetView {
        let session = try await IntentRuntime.start(model, for: .read, intent: self)
        let info = try category.resolve(in: session)
        guard info.type == .expense else {
            throw BudgieIntentError.rejected(
                "\(info.name) is an income category. Budgets are set on expense categories.")
        }
        let monthStart = session.month(month)
        let data = try ReadIntentSupport.data(session)
        let ledger = await session.model.intentLedger()
        let overview = data.budgetOverview(ledger.summary(forMonth: monthStart))
        let phrase = ReadIntentSupport.monthPhrase(monthStart, session: session)
        let eyebrow = "\(info.name) budget \u{00B7} \(DartDateFormat.yMMMM(monthStart))"

        // Home lists a row for every expense category with a limit > 0.
        // Without one there is no number: nil, and the dialog says why.
        let value: Double?
        let dialog: String
        let snippet: ReadSnippet
        if let item = overview.progress.first(where: { DartString.equal($0.category, info.name) }) {
            let figureValue: Double
            switch figure {
            case .remaining: figureValue = item.remaining
            case .spent: figureValue = item.spent
            case .limit: figureValue = item.limit
            }
            value = session.outputValue(figureValue, showRealAmount: showRealAmount)
            // Home's row copy: "$120 of $300", "$180 left" / "$20 over".
            let row = HomeSummary.budgetRow(item, formatter: session.formatter(showRealAmount: showRealAmount))
            dialog = "\(info.name): \(row.subtitle) spent \(phrase), \(row.chip)."
            let color: Color =
                switch item.status {
                case .ok: BudgieColor.income
                case .warning: BudgieColor.warning
                case .over: BudgieColor.danger
                }
            snippet = ReadSnippet(
                eyebrow: eyebrow, headline: row.chip, caption: "\(row.subtitle) spent", progress: item.progress,
                progressColor: color, accessibilityLabel: dialog)
        } else {
            value = nil
            dialog = "\(info.name) has no budget. You can set one on Budgie's Home."
            snippet = ReadSnippet(eyebrow: eyebrow, headline: "No budget", caption: "Set one on Home", accessibilityLabel: dialog)
        }
        return .result(value: value, dialog: IntentDialog("\(dialog)"), view: snippet)
    }
}

// MARK: - Net worth

/// This month's net worth and the change since last month (plan 5.4, P2),
/// as the Worth hero and its delta pill show them for the current month.
struct GetNetWorthIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Get Net Worth"
    static var description: IntentDescription {
        IntentDescription(
            "Tells you your net worth this month and how it changed since last month.",
            categoryName: "Summaries")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Value", default: .netWorth)
    var figure: NetWorthFigureAppEnum

    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real numbers instead of masked ones.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$figure) from Budgie") {
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double?> & ProvidesDialog & ShowsSnippetView {
        let session = try await IntentRuntime.start(model, for: .read, intent: self)
        let data = try ReadIntentSupport.data(session)
        let month = session.model.calendar.month(of: session.now)
        // `WorthView.populated`: assets minus liabilities, and the cached
        // `netWorthChange` (nil without a change to show).
        let netWorth = data.totalAssets(forMonth: month) - data.totalLiabilities(forMonth: month)
        let change = session.model.netWorthChange(forMonth: month)
        let formatter = session.formatter(showRealAmount: showRealAmount)
        let showsReal = session.showsRealAmounts(showRealAmount: showRealAmount)
        // The hero's whole-unit, signed amount.
        let amount = formatter.formatSigned(netWorth, decimalDigits: 0)
        let pill = change.map { NetWorthText.deltaPill(change: $0, previousNetWorth: netWorth - $0, formatter: formatter) }

        let value: Double?
        switch figure {
        case .netWorth: value = session.outputValue(netWorth, showRealAmount: showRealAmount)
        case .change: value = change.flatMap { session.outputValue($0, showRealAmount: showRealAmount) }
        }

        let dialog: String
        if !session.model.hasNetWorthEntries {
            dialog = "You haven't added any accounts to Budgie yet."
        } else if let pill {
            dialog = "Your net worth is \(amount): \(pill)."
        } else {
            dialog = "Your net worth is \(amount). There is no change from last month to show yet."
        }
        let snippet = ReadSnippet(
            eyebrow: NetWorthText.heroEyebrow(month: month),
            headline: amount,
            headlineColor: ReadIntentSupport.signColor(netWorth, showsReal: showsReal),
            caption: pill ?? "No change from last month yet",
            accessibilityLabel: dialog)
        return .result(value: value, dialog: IntentDialog("\(dialog)"), view: snippet)
    }
}

// MARK: - Goal progress

/// A savings goal's saved amount, target and percent (plan 5.4, P2), from
/// the goal record, with the Goals card's texts (whole units, the card's
/// rounded percent).
///
/// The percent is not an amount, so it is returned and shown under Hide
/// balances as the Goals card shows it; only saved, target and remaining
/// follow Q2.
struct GetGoalProgressIntent: AppIntent, ForegroundContinuableIntent {
    static let title: LocalizedStringResource = "Get Goal Progress"
    static var description: IntentDescription {
        IntentDescription(
            "Tells you how much you have saved toward a goal, its target and the percent saved.",
            categoryName: "Goals")
    }

    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication

    @Dependency private var model: AppModel

    @Parameter(title: "Goal")
    var goal: GoalEntity

    @Parameter(title: "Value", default: .percent)
    var figure: GoalProgressFigureAppEnum

    @Parameter(
        title: "Show Real Amount",
        description: "With Hide balances on, show and return the real amounts instead of masked ones.",
        default: false)
    var showRealAmount: Bool

    static var parameterSummary: some ParameterSummary {
        Summary("Get \(\.$figure) of \(\.$goal)") {
            \.$showRealAmount
        }
    }

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<Double?> & ProvidesDialog & ShowsSnippetView {
        let session = try await IntentRuntime.start(model, for: .read, intent: self)
        let record = try goal.resolve(in: session)
        let formatter = session.formatter(showRealAmount: showRealAmount)
        let saved = formatter.format(record.currentAmount, decimalDigits: 0)
        let target = formatter.format(record.targetAmount, decimalDigits: 0)
        let percent = SavingsGoalText.percent(record)
        let status = record.status(now: session.now, calendar: session.model.calendar)

        let value: Double?
        switch figure {
        // `progress` is clamped to 0...1; NaN (a hand-edited amount) is 0,
        // as the card's `progressPercent` gives.
        case .percent: value = record.progress.isFinite ? record.progress * 100 : 0
        case .saved: value = session.outputValue(record.currentAmount, showRealAmount: showRealAmount)
        case .target: value = session.outputValue(record.targetAmount, showRealAmount: showRealAmount)
        case .remaining: value = session.outputValue(record.remainingAmount, showRealAmount: showRealAmount)
        }

        let dialog =
            record.isCompleted
            ? "\(record.name) is fully funded: \(saved) saved."
            : "\(record.name): \(saved) of \(target) saved, \(percent). \(status.label)."
        let snippet = ReadSnippet(
            eyebrow: "\(record.name) \u{00B7} \(status.label)",
            headline: saved,
            caption: record.isCompleted ? "Fully funded" : "of \(target) \u{00B7} \(percent)",
            progress: record.isCompleted ? 1 : record.progress,
            progressColor: GoalCard.color(status),
            accessibilityLabel: dialog)
        return .result(value: value, dialog: IntentDialog("\(dialog)"), view: snippet)
    }
}
