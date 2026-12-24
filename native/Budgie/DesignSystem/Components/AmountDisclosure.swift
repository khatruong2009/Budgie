import SwiftUI

/// Scoped to the presenting form. The transaction and its schedule draft
/// observe the same choice even when one replaces the other on screen.
@MainActor
@Observable
final class EditorAmountVisibility {
    var revealed = false
}

extension View {
    /// Keep prefilled numbers out of the view and accessibility trees until
    /// the user chooses to see them. The editor still owns its draft, so it
    /// survives covering the screen while the app is in the background.
    func protectAmounts(
        _ hidden: Bool, sheet: Bool = false, reveal: EditorAmountVisibility? = nil, cancel: @escaping () -> Void
    ) -> some View {
        modifier(AmountDisclosure(hidden: hidden, sheet: sheet, sharedReveal: reveal, cancel: cancel))
    }
}

private struct AmountDisclosure: ViewModifier {
    let hidden: Bool
    let sheet: Bool
    let sharedReveal: EditorAmountVisibility?
    let cancel: () -> Void
    @State private var localReveal = EditorAmountVisibility()
    private var visibility: EditorAmountVisibility { sharedReveal ?? localReveal }

    func body(content: Content) -> some View {
        Group {
            if hidden && !visibility.revealed {
                if sheet {
                    ScrollView { prompt.padding(Metrics.spacingL) }
                        .scrollBounceBehavior(.basedOnSize)
                        .budgieSheetChrome()
                        .presentationDetents([.medium, .large])
                } else {
                    DialogScroll { prompt.padding(Metrics.spacingS) }
                }
            } else {
                content
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            visibility.revealed = false
        }
    }

    private var prompt: some View {
        VStack(spacing: Metrics.spacingM) {
            Image(systemName: "eye.slash").font(.title).foregroundStyle(BudgieColor.accent)
                .accessibilityHidden(true)
            Text("Balances are hidden")
                .textStyle(.sheetTitle).foregroundStyle(BudgieColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text("Show amounts in this editor? Your summaries and lists will stay hidden.")
                .textStyle(.bodyMedium).foregroundStyle(BudgieColor.textSecondary)
            PillButton(title: "Show amounts", symbol: "eye", filled: true, minHeight: 48) { visibility.revealed = true }
                .accessibilityIdentifier("privacy.reveal")
            PillButton(title: "Cancel", color: BudgieColor.textPrimary, minHeight: 44, action: cancel)
                .accessibilityIdentifier("privacy.cancel")
        }
        .multilineTextAlignment(.center)
    }
}
