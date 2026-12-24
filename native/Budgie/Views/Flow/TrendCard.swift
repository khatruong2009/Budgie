import BudgieCore
import SwiftUI

/// '12-month trend' (`_buildTrendCard`, hp:357-396): padding (16, 20, 16,
/// 14), the title row inset 4 with 'NET / MO', 12, then the 120pt
/// sparkline of the 12 calendar months ending at the selected month.
struct TrendCard: View {
    let series: [MonthCashFlow]
    let formatter: MoneyFormatter

    @Environment(AppModel.self) private var model
    @State private var showingMonths = false

    var body: some View {
        GlowCard {
            VStack(alignment: .leading, spacing: 10) {
                Text("12-month trend").textStyle(.cardTitle)
                    .foregroundStyle(BudgieColor.textPrimary).accessibilityAddTraits(.isHeader)
                Text("Net · \(FlowPeriod.range(series))")
                    .textStyle(.noteStrong).foregroundStyle(BudgieColor.textSecondary)
                TrendLine(nets: series.map(\.net))
                    .frame(height: 120)
                    .accessibilityElement()
                    .accessibilityLabel("12-month net trend")
                    .accessibilityValue(spokenRange)
                Text("The line shows months without entries at zero.")
                    .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                Button {
                    showingMonths = true
                } label: {
                    HStack {
                        Text("View monthly amounts").textStyle(.textLink)
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    }
                    .foregroundStyle(BudgieColor.accent)
                    .frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier("flow.trend.months")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("flow.trend")
        .sheet(isPresented: $showingMonths) {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: Metrics.spacingM) {
                        Text("Income minus expenses").textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                        ForEach(series.reversed(), id: \.month) { entry in
                            RowOrColumn(spreads: true) {
                                Text(DartDateFormat.yMMMM(entry.month)).textStyle(.rowTitle)
                                Text(value(entry)).textStyle(.sheetRowValue).moneyLine()
                            }
                            .foregroundStyle(BudgieColor.textPrimary)
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("flow.trend.\(DartDateFormat.yyyyMM(entry.month))")
                            Hairline()
                        }
                    }
                    .padding(Metrics.pageHorizontal)
                }
                .budgiePageBackground()
                .navigationTitle("Monthly net")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { showingMonths = false }
                    }
                }
            }
        }
    }

    private func value(_ entry: MonthCashFlow) -> String {
        FlowPeriod.amount(entry, recorded: model.ledger.summary(forMonth: entry.month).transactionCount > 0, formatter: formatter)
    }

    private var spokenRange: String {
        guard let first = series.first, let last = series.last else { return "" }
        let from = value(first)
        let to = value(last)
        return "From \(DartDateFormat.yMMMM(first.month)), \(from), to \(DartDateFormat.yMMMM(last.month)), \(to)"
    }
}

/// The sparkline alone (`_TrendSparkline`, hp:982-1055). As in fl_chart,
/// the plot fills the frame (no axes, grid, border or touch), y runs from
/// -bound to +bound and the cubic uses smoothness 0.35, a flat first
/// tangent and butt caps. The shared Path helper also prevents overshoot
/// between neighbouring amounts. Only the last point gets a
/// 5pt dot, centred on the right edge so it overhangs the plot. Paint order
/// is fl_chart's with `extraLinesOnTop`: dashed zero line, line (accent,
/// 3pt), end dot, dashed zero line again.
/// A data change animates for 150ms linear (fl_chart's implicit animation);
/// none under Reduce Motion. Self-contained so it can be swapped for Swift
/// Charts.
struct TrendLine: View {
    let nets: [Double]

    var body: some View {
        let values = TrendValues(values: nets)
        // `HorizontalLine(y: 0, width 1, dash [3, 4])`.
        let zeroLine = TrendZeroLine()
            .stroke(BudgieColor.chartZeroLine, style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        ZStack {
            zeroLine
            TrendCurve(values: values)
                .stroke(BudgieColor.accent, style: StrokeStyle(lineWidth: 3, lineCap: .butt, lineJoin: .miter))
            // `FlDotCirclePainter(radius: 5, color: 0xFFF2F2FA, strokeWidth: 0)`.
            TrendEndDot(values: values).fill(BudgieColor.textPrimary)
            zeroLine
        }
        .motion(.linear(duration: 0.15), value: nets)
    }
}

/// The trend values as one animatable vector, so a data change interpolates
/// every spot (and the bound derived from them) like fl_chart's lerp. Also
/// the Worth growth chart's values.
struct TrendValues: VectorArithmetic {
    var values: [Double]

    static var zero: TrendValues { TrendValues(values: []) }

    static func + (lhs: TrendValues, rhs: TrendValues) -> TrendValues { combine(lhs, rhs, +) }
    static func - (lhs: TrendValues, rhs: TrendValues) -> TrendValues { combine(lhs, rhs, -) }

    mutating func scale(by rhs: Double) {
        values = values.map { $0 * rhs }
    }

    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } }

    /// Element-wise; a missing element (the empty `zero`) counts as 0.
    private static func combine(_ lhs: TrendValues, _ rhs: TrendValues, _ op: (Double, Double) -> Double) -> TrendValues {
        let count = max(lhs.values.count, rhs.values.count)
        return TrendValues(values: (0..<count).map { index in
            op(index < lhs.values.count ? lhs.values[index] : 0, index < rhs.values.count ? rhs.values[index] : 0)
        })
    }
}

/// fl_chart's curved bar line (`generateNormalBarPath`) through
/// `CashFlowMath.trendPoints` with `trendControlPoints`.
private struct TrendCurve: Shape {
    var values: TrendValues

    var animatableData: TrendValues {
        get { values }
        set { values = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let points = CashFlowMath.trendPoints(values.values, size: rect.size)
        var path = Path(smoothCurveThrough: points)
        if points.count == 1 { path.addLine(to: points[0]) }
        return path.offsetBy(dx: rect.minX, dy: rect.minY)
    }
}

/// The 5pt dot on the last spot.
private struct TrendEndDot: Shape {
    var values: TrendValues

    var animatableData: TrendValues {
        get { values }
        set { values = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard let last = CashFlowMath.trendPoints(values.values, size: rect.size).last else { return Path() }
        return Path(circleAt: CGPoint(x: rect.minX + last.x, y: rect.minY + last.y), radius: 5)
    }
}

/// The zero line: always the vertical centre, since the y range is symmetric.
private struct TrendZeroLine: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.minX, y: rect.midY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.midY))
        return path
    }
}
