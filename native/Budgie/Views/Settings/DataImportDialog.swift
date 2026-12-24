import BudgieCore
import SwiftUI

/// The confirmation before an import writes anything, in the redesign's
/// centred card: "Import 3 transactions?" with the skipped counts
/// (`_confirmImport`, settings_page.dart:217-286) or "Replace all data?"
/// with the counts the backup brings (`_confirmRestore`, :525-577), then
/// Cancel and the action. The action is awaited with the dialog modal and
/// inert (no Cancel, no scrim dismiss) while the action pill shows a
/// spinner, read and announced as `busyLabel` ("Restoring", "Importing");
/// `onConfirm` closes it.
struct DataImportDialog: View {
    let title: String
    /// The body; nil shows none (Flutter's `content: null`).
    let message: String?
    let confirmTitle: String
    /// "Replace" is drawn in the danger colour (Flutter `AppColors.expense`).
    let destructive: Bool
    /// What VoiceOver hears while the action runs.
    let busyLabel: String
    /// Prefix of the accessibility identifiers (`<prefix>.title`, `.message`,
    /// `.cancel`, `.confirm`).
    let identifier: String
    var issues: String? = nil
    let onCancel: () -> Void
    let onConfirm: @MainActor () async -> Void

    @State private var busy = false
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize

    private var actionColor: Color { destructive ? BudgieColor.danger : BudgieColor.accent }

    var body: some View {
        // Keep the warning and both actions in a single scroll area
        // when pinned buttons would crowd out the text in landscape.
        let scrollActions = verticalSize == .compact && textSize >= .xxLarge
        VStack(spacing: 0) {
            DialogScroll {
                VStack(spacing: 0) {
                    preview
                    if scrollActions { buttons }
                }
            }
            if !scrollActions { buttons }
        }
        .budgieDialogDismissDisabled(busy)
    }

    private var preview: some View {
        VStack(spacing: 12) {
            DialogTitle(text: title)
                .accessibilityIdentifier("\(identifier).title")
            if let message {
                Text(message).textStyle(.bodyMedium).foregroundStyle(BudgieColor.textSecondary)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("\(identifier).message")
            }
            if let issues {
                Text(issues).textStyle(.sheetBlurb).foregroundStyle(BudgieColor.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("\(identifier).issues")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var buttons: some View {
        let actions = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        return actions {
            PillButton(title: CSVImport.cancelButtonTitle, color: BudgieColor.textPrimary, minHeight: 44, action: onCancel)
                .disabled(busy)
                .opacity(busy ? 0.4 : 1)
                .accessibilityIdentifier("\(identifier).cancel")
            if busy {
                busyPill
            } else {
                PillButton(title: confirmTitle, color: actionColor, filled: true, minHeight: 44, action: confirm)
                    .accessibilityIdentifier("\(identifier).confirm")
            }
        }
        .accessibilityElement(children: .contain)
        .padding(.top, Metrics.spacingL)
    }

    /// The action pill while it runs: its fill with the spinner in place of
    /// the title (the app's other busy buttons do the same).
    private var busyPill: some View {
        ProgressView()
            .tint(BudgieColor.onAccent)
            .frame(maxWidth: .infinity)
            .frame(height: 44)
            .background(actionColor, in: Capsule())
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(busyLabel)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("\(identifier).busy")
    }

    private func confirm() {
        guard !busy else { return }
        busy = true
        AccessibilityNotification.Announcement(busyLabel).post()
        Task { await onConfirm() }
    }
}
