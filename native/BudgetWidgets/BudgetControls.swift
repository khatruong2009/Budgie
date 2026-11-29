import AppIntents
import SwiftUI
import WidgetKit

// Control Center controls (iOS 18+, APP_INTENTS_PLAN section 7): "Add
// Expense", "Add Income" and "Add by Voice", the quick actions' three
// routes with the quick actions' titles and symbols. They also give the
// Action button and Lock Screen placements.
//
// Each button runs a shared open-app intent (`Shared/Intents/ControlIntents.swift`);
// iOS opens Budgie and runs it there, where it queues the route. No control
// reads the store or the App Group, so none shows an amount (App Lock and
// Hide balances have nothing to hide here).
//
// The kinds are new identifiers; the existing widgets' kinds
// (`BudgetQuickActions`, `BudgetVoiceAdd`) are unchanged.

@available(iOS 18.0, *)
struct BudgetAddExpenseControl: ControlWidget {
  static let kind = "com.khatruong.budgetbuddy.control.add-expense"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: AddExpenseControlIntent()) {
        Label("Add Expense", systemImage: "minus.circle.fill")
      }
    }
    .displayName("Add Expense")
    .description("Open Budgie's add expense form.")
  }
}

@available(iOS 18.0, *)
struct BudgetAddIncomeControl: ControlWidget {
  static let kind = "com.khatruong.budgetbuddy.control.add-income"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: AddIncomeControlIntent()) {
        Label("Add Income", systemImage: "plus.circle.fill")
      }
    }
    .displayName("Add Income")
    .description("Open Budgie's add income form.")
  }
}

@available(iOS 18.0, *)
struct BudgetAddByVoiceControl: ControlWidget {
  static let kind = "com.khatruong.budgetbuddy.control.voice-add"

  var body: some ControlWidgetConfiguration {
    StaticControlConfiguration(kind: Self.kind) {
      ControlWidgetButton(action: AddByVoiceControlIntent()) {
        Label("Add by Voice", systemImage: "mic.circle.fill")
      }
    }
    .displayName("Add by Voice")
    .description("Open Budgie and speak a transaction.")
  }
}

/// The three controls, in quick action order. A bundle of its own so the
/// main bundle can include them behind one `#available` check while the
/// extension still deploys to iOS 17.
@available(iOS 18.0, *)
struct BudgetControls: WidgetBundle {
  var body: some Widget {
    BudgetAddExpenseControl()
    BudgetAddIncomeControl()
    BudgetAddByVoiceControl()
  }
}
