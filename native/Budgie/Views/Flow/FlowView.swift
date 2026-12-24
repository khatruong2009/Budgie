import BudgieCore
import SwiftUI

/// Active months drive the bars and averages. The trend uses calendar months.
enum FlowPeriod {
    static func label(_ month: DartDateTime) -> String {
        "\(DartDateFormat.MMM(month)) \(DartDateFormat.y(month))"
    }

    static func range(_ entries: [MonthCashFlow]) -> String {
        guard let first = entries.first, let last = entries.last else { return "No entries" }
        return entries.count == 1 ? label(first.month) : "\(label(first.month)) to \(label(last.month))"
    }

    static func summary(_ entries: [MonthCashFlow]) -> String {
        "\(entries.count) active month\(entries.count == 1 ? "" : "s") · \(range(entries))"
    }

    static func amount(_ entry: MonthCashFlow, recorded: Bool, formatter: MoneyFormatter) -> String {
        recorded ? NetAmount(entry.net).text(formatter) : "No entries"
    }
}

/// The Flow tab (Flutter `HistoryPage`, history_page.dart:32-437): header
/// with the chart-range pill, the metric strip, the Insights slot, the net
/// cash flow bars, year over year, the 12-month trend, and the three newest
/// transactions with SEE ALL. Every figure comes from `model.ledger` through
/// `CashFlowMath`. The range (3/6/12, default 6) is page state and drives
/// only the bars and the metric strip; the month is `model.selectedMonth`.
struct FlowView: View {
    @Environment(AppModel.self) private var model
    @State private var rangeMonths = CashFlowMath.defaultRange
    @State private var sheet: FlowSheet?
    private enum Page: Hashable { case transactions }
    @State private var page: Page?
    @State private var editing: TransactionRecord?
    /// Range tile taps: Flutter's `selectionClick` fires on every tile tap,
    /// the already-selected one included.
    @State private var rangePicks = 0

    var body: some View {
        let formatter = model.moneyFormatter
        let month = model.selectedMonth
        let window = CashFlowMath.chartWindow(model.ledger.netCashFlowHistory, selectedMonth: month, months: rangeMonths)
        ScrollView {
            VStack(spacing: 0) {
                BudgieHeader(title: "Cash flow") { if !model.needsFirstEntry { rangePill } }
                if model.needsFirstEntry {
                    EmptyStateView(kind: .noData, symbol: "chart.bar", title: "See how your cash flow changes",
                                   message: "Add an entry to see your first month. Add another month to compare income and expenses over time.",
                                   actionTitle: "Add transaction", actionIdentifier: "flow.add") {
                        model.pendingAdd = .expense
                    }
                    .padding(.top, Metrics.spacingL)
                } else {
                    dashboard(window: window, month: month, formatter: formatter)
                }
            }
            .padding(.bottom, Metrics.spacingL)
        }
        .background(BudgieColor.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $page) { _ in TransactionsView(initialMonth: nil, calendar: model.calendar) }
        .sheet(item: $editing) { TransactionFormView(mode: .edit($0)) }
        .sensoryFeedback(.selection, trigger: rangePicks)
        .sheet(item: $sheet) { item in
            switch item {
            case .range:
                RangeSheet(selected: rangeMonths) { months in
                    rangePicks += 1
                    rangeMonths = months
                    sheet = nil
                }
            case .month(let detail):
                MonthDetailSheet(detail: detail, formatter: model.moneyFormatter)
            }
        }
    }

    @ViewBuilder
    private func dashboard(window: [MonthCashFlow], month: DartDateTime, formatter: MoneyFormatter) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacingS) {
            if window.isEmpty {
                Text("No entries through \(DartDateFormat.yMMMM(month))")
                    .textStyle(.cardTitle).foregroundStyle(BudgieColor.textPrimary)
            } else {
                Text(FlowPeriod.summary(window))
                    .textStyle(.rowTitle).foregroundStyle(BudgieColor.textPrimary)
                    .accessibilityIdentifier("flow.period")
                Text("The average counts only months with entries through \(DartDateFormat.yMMMM(month)).")
                    .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                MetricStrip(metrics: CashFlowMath.metrics(window), formatter: formatter)
            }
            if !DartCalendar.isSameMonth(month, model.now) { ReturnToCurrentMonth() }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.spacingS)
        .padding(.bottom, Metrics.spacingM)

        FlowInsightsSlot()

        VStack(spacing: Metrics.spacingM) {
            NetCashFlowCard(window: window, selectedMonth: month, formatter: formatter) { entry in
                sheet = .month(CashFlowMath.MonthDetail(entry: entry))
            }
            YearOverYearCard(yoy: CashFlowMath.yearOverYear(model.ledger, selectedMonth: month))
            TrendCard(series: CashFlowMath.trendSeries(model.ledger, selectedMonth: month), formatter: formatter)
        }
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.spacingM)

        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Transactions", link: "See all", linkAccessibilityLabel: "See all transactions") {
                page = .transactions
            }
            Text("Latest across all dates").textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
            TransactionsPreviewCard(rows: model.ledger.recent(3), formatter: formatter) { editing = $0 }
        }
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.spacingM)
    }

    /// The header's `MonthPill` showing the chart range; opens the range
    /// sheet with a light haptic.
    private var rangePill: some View {
        HapticButton(action: { sheet = .range }) {
            MonthPill(label: "Up to \(rangeMonths) months")
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Chart range")
        .accessibilityValue("Up to \(rangeMonths) active months")
        .accessibilityHint("Chooses how many months with entries the chart and averages cover")
        .accessibilityIdentifier("flow.rangePill")
    }
}

/// The Flow tab's sheets, one at a time.
enum FlowSheet: Identifiable {
    case range
    case month(CashFlowMath.MonthDetail)

    var id: String {
        switch self {
        case .range: "range"
        case .month(let detail): "month-\(DartDateFormat.yyyyMM(detail.entry.month))"
        }
    }
}

/// Flutter's `LocalInsightsSection` (local_insights_section.dart:95-133,
/// placed at hp:78-81) between the metric strip and the net cash flow card:
/// "Insights", 12, one to three `InsightCard`s 10 apart, 8, the caption.
/// With no cards it takes no space, leaving the two 16pt gaps (32pt).
/// Cards are keyed by position: two can share an id.
struct FlowInsightsSlot: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var expanded = false

    var body: some View {
        let insights = model.insights
        // One container for both states, so the refreshes below are attached
        // once: a Group would hand them to each child and run them again
        // whenever the slot switches between empty and cards.
        VStack(spacing: 0) {
            if insights.isEmpty {
                // Zero height; the page's spacing around it stays.
                Color.clear.frame(height: 0)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    SectionHeader(title: "Insights")
                    VStack(spacing: 10) {
                        ForEach(Array(insights.prefix(expanded ? insights.count : 1).enumerated()), id: \.offset) { _, insight in
                            InsightCard(
                                insight: insight, onSnooze: { model.snoozeInsight(id: insight.id) },
                                onDismiss: { model.dismissInsight(id: insight.id) })
                        }
                    }
                    .padding(.top, 12)
                    if insights.count > 1 {
                        Button {
                            expanded.toggle()
                        } label: {
                            Label(expanded ? "Show fewer insights" : "View all \(insights.count) insights",
                                  systemImage: expanded ? "chevron.up" : "chevron.down")
                                .textStyle(.textLink).foregroundStyle(BudgieColor.accent)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("flow.insights.expand")
                    }
                    Text("Calculated privately on this device \u{B7} Not financial advice")
                        .textStyle(.caption)
                        .foregroundStyle(BudgieColor.textTertiary)
                        .padding(.top, Metrics.spacingS)
                }
                .padding(.horizontal, Metrics.pageHorizontal)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("flow.insights")
            }
        }
        // Flutter derives the cards at every build with `DateTime.now()`:
        // a snooze can end, or the day (budget pace) move, while away. A
        // refresh with unchanged inputs (the first visit after launch)
        // computes nothing.
        .onAppear { model.refreshInsights() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshInsights() }
        }
    }
}

// MARK: - Metric strip

/// The two equal-height chips (`_buildMetricStrip`, hp:208-242): average
/// saved per month and savings rate over the chart window.
struct MetricStrip: View {
    let metrics: CashFlowMath.Metrics
    let formatter: MoneyFormatter

    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        let avgSaved = NetAmount(metrics.avgSaved)
        let average = avgSaved.text(formatter, plusForPositive: false)
        let rate = CashFlowMath.savingsRateText(metrics.savingsRate)
        let stacked = textSize >= .xxLarge || max(average.count, rate.count) > 11
        let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            MetricChip(
                label: "AVG SAVED / MO", spokenLabel: "Average saved per month",
                value: average,
                color: avgSaved.isDeficit ? BudgieColor.danger : BudgieColor.income)
                .accessibilityIdentifier("flow.metric.avgSaved")
            MetricChip(
                label: "SAVINGS RATE", spokenLabel: "Savings rate", value: rate,
                color: metrics.savingsRateIsPositive ? BudgieColor.income : BudgieColor.danger)
                .accessibilityIdentifier("flow.metric.savingsRate")
        }
        // Flutter's IntrinsicHeight: both chips take the taller one's height.
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// `_MetricChip` (hp:625-660): GlowCard radius 22, padding 16; mono label,
/// the exact value gets its own line. Long amounts stack the cards.
private struct MetricChip: View {
    let label: String
    let spokenLabel: String
    let value: String
    let color: Color

    var body: some View {
        GlowCard(padding: 16) {
            VStack(alignment: .leading, spacing: Metrics.spacingS) {
                Text(label)
                    .textStyle(.captionStrong)
                    .foregroundStyle(BudgieColor.textSecondary)
                    .wrapsWords()
                Text(value)
                    .textStyle(.metricAmount)
                    .foregroundStyle(color)
                    .moneyLine()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spokenLabel)
        .accessibilityValue(value)
    }
}

// MARK: - Shared

/// `_EmptyChartMessage` (hp:1222-1241): rowSubtitle at 13, secondary,
/// inset 12 on every side.
struct FlowEmptyMessage: View {
    let text: String

    var body: some View {
        Text(text)
            .textStyle(.note)
            .foregroundStyle(BudgieColor.textSecondary)
            .padding(12)
    }
}
