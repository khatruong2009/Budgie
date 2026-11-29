import BudgieCore
import SwiftUI

/// The result view the read intents show under Siri's answer and in
/// Shortcuts (APP_INTENTS_PLAN 5.4): one design-system card with an
/// eyebrow, the headline number, a caption, an optional progress bar and
/// label / value rows.
///
/// Snippets run in the app process, so the bundled fonts, text styles and
/// colour tokens are the app's own. Every text arrives already formatted
/// by the intent through `IntentSession` (so Hide balances and "Show real
/// amount" are applied once, before the view sees a number).
///
/// The system renders a snippet as a snapshot, so nothing here animates:
/// the progress bar is drawn at its value (no grow-in, which also covers
/// Reduce Motion), unlike `GlowProgressBar`, which grows from 0 on appear
/// and could be captured empty. VoiceOver reads the card as one element
/// with `accessibilityLabel`.
struct ReadSnippet: View {
    struct Row: Hashable {
        let label: String
        let value: String
    }

    /// Small caps above the number ("SAFE TO SPEND · NOVEMBER 2026").
    let eyebrow: String
    let headline: String
    var headlineColor: Color = BudgieColor.textPrimary
    var caption: String?
    var rows: [Row] = []
    /// 0...1 (clamped; NaN is empty), or nil for no bar.
    var progress: Double?
    var progressColor: Color = BudgieColor.accent
    let accessibilityLabel: String

    /// `SafeToSpendCard.amountText` without its feature-card context: the
    /// one big number of the card.
    private static let headlineText = TextSpec(
        face: .gabaritoExtraBold, size: 32, tracking: -1, height: 1.05, tabular: true, relativeTo: .title)

    var body: some View {
        GlowCard(padding: Metrics.spacingM) {
            VStack(alignment: .leading, spacing: 0) {
                Text(eyebrow)
                    .textStyle(.eyebrow)
                    .foregroundStyle(BudgieColor.textSecondary)
                    .wrapsWords()
                Text(headline)
                    .textStyle(Self.headlineText)
                    .foregroundStyle(headlineColor)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .padding(.top, Metrics.spacingS)
                if let caption {
                    Text(caption)
                        .textStyle(.note)
                        .foregroundStyle(BudgieColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, Metrics.spacingXS)
                }
                if let progress {
                    SnippetProgressBar(value: progress, color: progressColor)
                        .padding(.top, 12)
                }
                if !rows.isEmpty {
                    VStack(spacing: Metrics.spacingS) {
                        ForEach(rows, id: \.self) { row in
                            HStack(alignment: .firstTextBaseline, spacing: Metrics.spacingS) {
                                Text(row.label)
                                    .textStyle(.sheetRowLabel)
                                    .foregroundStyle(BudgieColor.textSecondary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                Text(row.value)
                                    .textStyle(.sheetRowValue)
                                    .foregroundStyle(BudgieColor.textPrimary)
                                    .lineLimit(1)
                                    .minimumScaleFactor(0.6)
                            }
                        }
                    }
                    .padding(.top, Metrics.spacingM)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }
}

/// A static capsule bar with `GlowProgressBar`'s look (track, 10pt, the
/// status colour), drawn at its value from the first frame.
private struct SnippetProgressBar: View {
    let value: Double
    let color: Color

    var body: some View {
        let fraction = value.isNaN ? 0 : min(max(value, 0), 1)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(BudgieColor.track)
                if fraction > 0 {
                    Capsule().fill(color).frame(width: geometry.size.width * fraction)
                }
            }
        }
        .frame(height: 10)
        .accessibilityHidden(true)
    }
}
