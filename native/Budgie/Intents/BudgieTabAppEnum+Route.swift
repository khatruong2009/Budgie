import AppIntents

/// `BudgieTabAppEnum` onto the shell's `AppTab` (`AppModelTypes.swift`),
/// both ways. Kept apart from `Enums.swift` so a change to the shell's tab
/// type touches only this file. Exhaustive switches: a tab added to one
/// side and not the other fails to compile.
extension BudgieTabAppEnum {
    init(_ tab: AppTab) {
        switch tab {
        case .home: self = .home
        case .worth: self = .worth
        case .goals: self = .goals
        case .spend: self = .spend
        case .flow: self = .flow
        }
    }

    /// The tab to queue in `AppModel.pendingTab`.
    var appTab: AppTab {
        switch self {
        case .home: .home
        case .worth: .worth
        case .goals: .goals
        case .spend: .spend
        case .flow: .flow
        }
    }
}
