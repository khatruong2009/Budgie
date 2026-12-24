import SwiftUI

/// Page header row (`BudgieHeader`): the page title (or the 36pt logo mark
/// on Home) on the left, an optional trailing view, padding (20, 12, 20, 0).
/// With `centerTrailing` the trailing view is centred between the leading
/// item and a 36pt right slot, which holds `accessory` (Home's settings gear,
/// D2) or stays empty.
struct BudgieHeader<Trailing: View, Accessory: View>: View {
    var title: String? = nil
    var showLogo = false
    var centerTrailing = false
    @ViewBuilder var trailing: () -> Trailing
    @ViewBuilder var accessory: () -> Accessory

    var body: some View {
        Group {
            if centerTrailing {
                HStack(spacing: 0) {
                    leading
                    trailing().frame(maxWidth: .infinity)
                    accessory().frame(width: 36, height: 36)
                }
            } else {
                // Preserve the actual period before the title or pill starts
                // compressing. The stacked version scrolls with its page.
                RowOrColumn(rowSpacing: 12, columnSpacing: 4, spreads: true) {
                    leading
                    trailing()
                }
            }
        }
        .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
        .padding(EdgeInsets(top: 12, leading: Metrics.pageHorizontal, bottom: 0, trailing: Metrics.pageHorizontal))
    }

    @ViewBuilder private var leading: some View {
        if showLogo {
            Image("logo")
                .resizable().scaledToFill()
                .frame(width: Metrics.logoMark, height: Metrics.logoMark)
                .clipShape(RoundedRectangle(cornerRadius: Metrics.logoMarkRadius, style: .continuous))
                .accessibilityLabel("Budgie")
        } else {
            Text(title ?? "")
                .textStyle(.pageTitle)
                .foregroundStyle(BudgieColor.textPrimary)
                .wrapsWords()
                .accessibilityAddTraits(.isHeader)
        }
    }
}

extension BudgieHeader where Accessory == EmptyView {
    init(title: String? = nil, showLogo: Bool = false, centerTrailing: Bool = false, @ViewBuilder trailing: @escaping () -> Trailing) {
        self.init(title: title, showLogo: showLogo, centerTrailing: centerTrailing, trailing: trailing, accessory: { EmptyView() })
    }
}

extension BudgieHeader where Trailing == EmptyView, Accessory == EmptyView {
    /// A title alone (the row keeps the 36pt height of the empty slot).
    init(title: String) {
        self.init(title: title, trailing: { EmptyView() }, accessory: { EmptyView() })
    }
}

/// The same explicit exit on a scrollable breakdown or a dialog.
/// Leave room around the 32pt symbol for a full-size hit region.
struct CloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(BudgieColor.textPrimary)
                .frame(width: 32, height: 32)
                .background(BudgieColor.dialogCloseFill, in: Circle())
                .tapArea(horizontal: 6, vertical: 6)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}

/// Section header (`SectionHeader`): title plus an optional accent text link
/// ("Edit", "See all"). The link moves below a wide title.
struct SectionHeader: View {
    let title: String
    var link: String? = nil
    /// VoiceOver label for the link; defaults to "<link>, <title>".
    var linkAccessibilityLabel: String? = nil
    var action: (() -> Void)? = nil

    var body: some View {
        RowOrColumn(rowSpacing: 8, columnSpacing: 4, spreads: true) {
            Text(title)
                .textStyle(.sectionHeader)
                .foregroundStyle(BudgieColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if let link {
                HapticButton(action: { action?() }) {
                    // The text is about 18pt tall and 30-50pt wide; the tap
                    // area is 44 x 44.
                    Text(link).textStyle(.textLink).foregroundStyle(BudgieColor.accent)
                        .tapArea(horizontal: 8, vertical: 13)
                }
                .buttonStyle(.plain)
                .disabled(action == nil)
                .accessibilityLabel(linkAccessibilityLabel ?? "\(link), \(title)")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 4)
    }
}
