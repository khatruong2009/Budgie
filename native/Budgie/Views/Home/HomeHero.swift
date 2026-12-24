import BudgieCore
import SwiftUI

/// Exact monthly net and a compact version of Budgie's spent/kept ring.
struct HomeHero: View {
    let income: Double
    let expenses: Double
    let formatter: MoneyFormatter

    @Environment(\.dynamicTypeSize) private var textSize

    static let amountText = TextSpec(face: .gabaritoExtraBold, size: 42, tracking: -1.4, height: 1.08, tabular: true, relativeTo: .largeTitle)

    private var balance: NetAmount { NetAmount(income - expenses) }

    private var share: String? {
        let net = balance.value
        guard income > 0, net > 0 else { return nil }
        let percent = net / income * 100
        if percent < 1 { return "<1%" }
        if expenses > 0 && percent > 99 { return ">99%" }
        return DartFixed.toStringAsFixed(percent, 0) + "%"
    }

    private var status: String {
        if balance.value == 0 { return "Breaking even" }
        return balance.isDeficit ? "Short this month" : "Saved this month"
    }

    var body: some View {
        let amount = balance.text(formatter)
        let deficit = balance.isDeficit
        let stacked = textSize.isAccessibilitySize
        let layout = stacked
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12))
            : AnyLayout(HStackLayout(spacing: 16))
        layout {
            VStack(alignment: .leading, spacing: Metrics.spacingXS) {
                Text("Cash flow")
                    .textStyle(.eyebrow)
                    .foregroundStyle(BudgieColor.textSecondary)
                RollingAmount(
                    text: amount, color: deficit ? BudgieColor.danger : BudgieColor.textPrimary,
                    style: Self.amountText, hidden: formatter.hideBalances, alignment: .leading)
                    .id(formatter.hideBalances)
                    .fixedSize(horizontal: false, vertical: true)
                Text(status)
                    .textStyle(.noteStrong)
                    .foregroundStyle(deficit ? BudgieColor.danger : BudgieColor.textSecondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 12) {
                ZStack {
                    CashFlowRing(income: income, expenses: expenses, thickness: 10)
                    if !stacked, let share {
                        VStack(spacing: 0) {
                            Text(share).textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                            Text("kept").textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
                        }
                    } else if !stacked {
                        Image(systemName: deficit ? "arrow.down.right" : "equal")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(deficit ? BudgieColor.danger : BudgieColor.textSecondary)
                    }
                }
                .frame(width: 100, height: 100)
                if stacked, let share {
                    Text("\(share) kept").textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.spacingM)
        // The clipped digit reels extend outside the visible hero. Keep
        // VoiceOver's focus frame on the actual summary.
        .contentShape(.accessibility, Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isStaticText)
        .accessibilityLabel("Cash flow, \(amount). \(status)." + (share.map { " \($0) kept." } ?? ""))
        .accessibilityIdentifier("home.cashFlow")
    }
}

/// The hero's ring: a track, then the spent arc from 12 o'clock and the kept
/// arc after it, with round caps and a small gap at each join. Only one arc
/// (the whole ring) when nothing was spent, or when spending reached income
/// (in danger when it passed it); the bare track with no income.
private struct CashFlowRing: View {
    let income: Double
    let expenses: Double
    let thickness: CGFloat

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var appeared = false

    var body: some View {
        GeometryReader { geometry in
            let diameter = Double(min(geometry.size.width, geometry.size.height) - thickness)
            // Each join's visible gap is 6pt once the round caps are added.
            let gap = (6 + thickness) / (2 * .pi * diameter)
            let spentShare = income > 0 ? min(max(expenses / income, 0), 1) : (expenses > 0 ? 1 : 0)
            let t = appeared ? 1.0 : 0
            ZStack {
                Circle().stroke(BudgieColor.track, lineWidth: thickness)
                if income > 0 || expenses > 0 {
                    if spentShare == 0 {
                        arc(0, t, BudgieColor.income)
                    } else if spentShare == 1 {
                        arc(0, t, expenses > income ? BudgieColor.danger : BudgieColor.spent)
                    } else {
                        // The gap and caps must never consume a small share.
                        let smaller = min(spentShare, 1 - spentShare)
                        let rounded = smaller > gap * 2
                        let inset = rounded ? gap : min(smaller / 5, 2 / (.pi * diameter))
                        arc(inset, inset + (spentShare - 2 * inset) * t, BudgieColor.spent, rounded: rounded)
                        let start = spentShare + inset
                        arc(start, start + (1 - spentShare - 2 * inset) * t, BudgieColor.income, rounded: rounded)
                    }
                }
            }
            .padding(thickness / 2)
        }
        .motion(Motion.ring, value: appeared)
        .onAppear {
            guard !appeared else { return }
            Motion.animate(Motion.ring, reduceMotion: reduceMotion) { appeared = true }
        }
        .accessibilityHidden(true)
    }

    private func arc(_ from: Double, _ to: Double, _ color: Color, rounded: Bool = true) -> some View {
        Circle()
            .trim(from: from, to: max(from, to))
            .stroke(color, style: StrokeStyle(lineWidth: thickness, lineCap: rounded ? .round : .butt))
            .rotationEffect(.degrees(-90))
    }
}
