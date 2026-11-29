import AppIntents
import BudgieCore

// App Intents enums (APP_INTENTS_PLAN 3.1). Display representations are
// literals so the build-time metadata extraction can read them; the app is
// English only.
//
// There is no month enum: a month is a `Date` parameter converted once with
// `IntentSession.month(_:)` (plan 3.3).

/// Expense or income, as the add form's segment. Maps one to one onto
/// BudgieCore's `TransactionType`, whose raw values are the stored ones.
enum TransactionTypeAppEnum: String, AppEnum {
    case expense, income

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Transaction Type")
    }

    static var caseDisplayRepresentations: [TransactionTypeAppEnum: DisplayRepresentation] {
        [
            .expense: DisplayRepresentation(title: "Expense", image: .init(systemName: "arrow.up.right")),
            .income: DisplayRepresentation(title: "Income", image: .init(systemName: "arrow.down.left")),
        ]
    }

    init(_ type: TransactionType) {
        switch type {
        case .expense: self = .expense
        case .income: self = .income
        }
    }

    var transactionType: TransactionType {
        switch self {
        case .expense: .expense
        case .income: .income
        }
    }
}

/// The shell's five tabs, in tab bar order, with the tab bar's symbols.
/// The mapping onto the app's own tab type lives in
/// `BudgieTabAppEnum+Route.swift`.
enum BudgieTabAppEnum: String, AppEnum {
    case home, worth, goals, spend, flow

    static var typeDisplayRepresentation: TypeDisplayRepresentation {
        TypeDisplayRepresentation(name: "Tab")
    }

    static var caseDisplayRepresentations: [BudgieTabAppEnum: DisplayRepresentation] {
        [
            .home: DisplayRepresentation(title: "Home", image: .init(systemName: "dollarsign.circle")),
            .worth: DisplayRepresentation(title: "Worth", image: .init(systemName: "chart.line.uptrend.xyaxis")),
            .goals: DisplayRepresentation(title: "Goals", image: .init(systemName: "flag")),
            .spend: DisplayRepresentation(title: "Spend", image: .init(systemName: "chart.pie")),
            .flow: DisplayRepresentation(title: "Flow", image: .init(systemName: "chart.bar")),
        ]
    }
}
