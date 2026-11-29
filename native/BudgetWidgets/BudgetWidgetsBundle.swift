import SwiftUI
import WidgetKit

@main
struct BudgetWidgetsBundle: WidgetBundle {
  var body: some Widget {
    BudgetQuickActionsWidget()
    BudgetVoiceAddWidget()
    // Control Center controls exist from iOS 18; the extension deploys to
    // iOS 17, where this branch is skipped and only the widgets register.
    if #available(iOS 18.0, *) {
      BudgetControls().body
    }
  }
}
