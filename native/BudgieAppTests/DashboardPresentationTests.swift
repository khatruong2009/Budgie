import BudgieCore
import SwiftUI
import XCTest

@testable import Runner

/// Native presentation choices. Core fixture tests still exercise the original
/// numeric results, including the relative-to-largest spending fractions.
@MainActor
final class DashboardPresentationTests: XCTestCase {
    private let money = MoneyFormatter()
    private let masked = MoneyFormatter(hideBalances: true)
    private let calendar = DartCalendar(timeZone: TimeZone(secondsFromGMT: 0)!)

    func testTrendBetweenSnapshotsNeverReversesOrInventsAnExtreme() {
        // Small rises before a large one, a peak, a plateau, then a dip.
        let values: [CGFloat] = [0, 1, 2, 200, 150, 150, -40, -39, 0]
        let points = values.enumerated().map { CGPoint(x: CGFloat($0.offset) * 40, y: $0.element) }
        for smoothness in [CashFlowMath.trendCurveSmoothness, NetWorthPresentation.curveSmoothness, 0] {
            var index = 0
            Path(smoothCurveThrough: points, smoothness: smoothness).forEach { element in
                guard case let .curve(end, first, second) = element else { return }
                let start = points[index]
                index += 1
                XCTAssertEqual(end, points[index])
                let heights = [start.y, first.y, second.y, end.y]
                XCTAssertEqual(heights, start.y <= end.y ? heights.sorted() : heights.sorted(by: >))
            }
            XCTAssertEqual(index, points.count - 1)
        }
    }

    func testNetAmountsKeepSignedCentsWithoutPositiveOrNegativeZero() {
        XCTAssertEqual(NetAmount(-0.01).text(money), "-$0.01")
        XCTAssertEqual(NetAmount(5520 - 2926.24).text(money), "+$2,593.76")
        XCTAssertEqual(NetAmount(-0.12).text(masked), "••••")
        for residue in [0.3 - (0.1 + 0.2), 0.1 + 0.2 - 0.3, -0.004, 0.004] {
            let net = NetAmount(residue)
            XCTAssertFalse(net.isDeficit)
            XCTAssertEqual(net.text(money), "$0.00")
            XCTAssertEqual(net.text(money, plusForPositive: false), "$0.00")
        }
        let month = MonthCashFlow(month: calendar.date(2026, 12), income: 0.3, expenses: 0.1 + 0.2)
        XCTAssertEqual(FlowPeriod.amount(month, recorded: true, formatter: money), "$0.00")
    }

    func testScheduleCatchUpShowsBothSidesAndSkipsPausedAndFutureEntries() {
        let today = calendar.date(2026, 12, 23, 10)
        func weekly(_ id: String, _ type: TransactionType, _ amount: Double, _ start: Int, active: Bool = true) -> RecurringTemplate {
            RecurringTemplate.make(
                id: id, type: type, description: id, amount: amount, category: "General", pattern: .weekly,
                startDate: calendar.date(2026, 12, start), dayOfMonth: nil, dayOfWeek: nil, isActive: active)
        }
        let later = weekly("Later", .expense, 12, 24)
        let paused = weekly("Paused", .income, 80, 16, active: false)
        let active = [weekly("Gym", .expense, 8.25, 16), weekly("Gift", .income, 16.50, 23), later, paused]
        func preview(_ values: [RecurringTemplate], _ formatter: MoneyFormatter) -> String? {
            RecurringFormView.otherScheduleImpact(values, now: today, calendar: calendar, formatter: formatter)
        }
        XCTAssertNil(preview([later, paused], money))
        XCTAssertEqual(preview(active, money), "Other schedules will also add 3 entries now.\nExpenses $16.50\nIncome $16.50")
        XCTAssertEqual(preview(active, masked), "Other schedules will also add 3 entries now.")
    }

    func testEstimateNamesDaysCutoffAndSmallShortfallWithoutLeakingMoney() {
        let day = calendar.date(2026, 12, 23)
        let now = calendar.date(2026, 12, 23, 9, 10)
        let later = TransactionRecord.make(
            id: "new", type: .expense, description: "Tea", amount: 2.75, category: "General", date: now, now: now)
        let result = SafeToSpend.calculate(
            transactions: [later], templates: [], budgetLimits: [("General", 0.41)], savingsGoals: [],
            month: day, asOf: day, wallClock: now, calendar: calendar)
        let label = SafeToSpendCard.summary(result, formatter: money)
        XCTAssertEqual(label.amount, "$0.41")
        XCTAssertEqual(label.detail, "9 days left in December")
        XCTAssertEqual(label.notice, "1 entry excluded after Dec 23 at \(DartDateFormat.jm(day))")
        let hidden = SafeToSpendCard.summary(result, formatter: masked)
        XCTAssertEqual(hidden.amount, "••••")
        XCTAssertEqual(hidden.detail, label.detail)
        XCTAssertEqual(hidden.notice, label.notice)
        let closed = SafeToSpend.calculate(
            transactions: [later], templates: [], budgetLimits: [], savingsGoals: [],
            month: day, asOf: calendar.date(2027, 1), wallClock: now, calendar: calendar)
        let past = SafeToSpendCard.summary(closed, formatter: money)
        XCTAssertEqual(past.amount, "$2.75")
        XCTAssertEqual(past.detail, "Month closed")
        XCTAssertNil(past.notice)
    }

    func testTightestTwoBudgetsAndFullCatalogOrder() {
        let items = [
            BudgetProgress(category: "A", spent: 0, limit: 500),
            BudgetProgress(category: "B", spent: 400, limit: 400),
            BudgetProgress(category: "C", spent: 430.84, limit: 400),
            BudgetProgress(category: "D", spent: 30, limit: 30),
        ]
        XCTAssertEqual(BudgetsSection.visibleBudgets(items, expanded: false).map(\.category), ["C", "B"])
        XCTAssertEqual(BudgetsSection.visibleBudgets(items, expanded: true), items)
        XCTAssertEqual(BudgetsSection.visibleBudgets([], expanded: false), [])
    }

    func testSpendingShareAndExplicitLimits() {
        XCTAssertEqual(SpendRowCopy.share(1650 / 2926.24 * 100), "56.4% of spending")
        XCTAssertEqual(SpendRowCopy.share(430.84 / 2926.24 * 100), "14.7% of spending")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 0, limit: nil, formatter: money), "No limit")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 0, limit: 400, formatter: money), "$400.00 left of $400.00")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 400, limit: 400, formatter: money), "At limit · $400.00")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 430.84, limit: 400, formatter: money), "$30.84 over $400.00 limit")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 210.2, limit: 240, formatter: money), "$29.80 left of $240.00")
        XCTAssertEqual(SpendRowCopy.limitStatus(spent: 40, limit: 39, formatter: masked), "•••• over •••• limit")
    }

    func testFlowUsesActiveMonthsAcrossTwoDecembersAndDistinguishesGaps() {
        let sample = [0, 1, 3, 6, 10, 12].map {
            MonthCashFlow(month: calendar.date(2025, 12 + $0), income: 100, expenses: 100)
        }
        XCTAssertEqual(FlowPeriod.summary(sample), "6 active months · Dec 2025 to Dec 2026")
        XCTAssertEqual(FlowPeriod.summary([sample[0]]), "1 active month · Dec 2025")
        XCTAssertEqual(FlowPeriod.amount(sample[0], recorded: true, formatter: money), "$0.00")
        XCTAssertEqual(FlowPeriod.amount(sample[0], recorded: false, formatter: money), "No entries")
        let loss = MonthCashFlow(month: calendar.date(2026, 12), income: 0, expenses: 17.85)
        XCTAssertEqual(FlowPeriod.amount(loss, recorded: true, formatter: money), "-$17.85")
        XCTAssertEqual(FlowPeriod.amount(loss, recorded: true, formatter: masked), "••••")
    }

    func testContributionPreviewSupportsCompletionExcessAndMasking() {
        for amount: Double? in [nil, 0, -10, .infinity] {
            XCTAssertEqual(
                AllocationDialog.preview(saved: 600, adding: amount, target: 1800, formatter: money).map(\.spoken),
                ["Now $600.00", "Goal $1,800.00"])
        }
        for (amount, result) in [(100.0, "$700.00"), (1200.0, "$1,800.00"), (1300.0, "$1,900.00")] {
            XCTAssertEqual(
                AllocationDialog.preview(saved: 600, adding: amount, target: 1800, formatter: money).map(\.spoken),
                ["Now $600.00", "After saving \(result)", "Goal $1,800.00"])
            XCTAssertEqual(
                AllocationDialog.preview(saved: 600, adding: amount, target: 1800, formatter: masked).map(\.value),
                ["••••", "••••", "••••"])
        }
    }

    func testSampleParsesAndPreviewNamesOnlyTheFirstThreeInvalidRecords() throws {
        XCTAssertTrue(CSVSample.data.hasPrefix("date,type,category,description,amount\n"))
        let sample = try CSVImport.parse(bytes: Array(CSVSample.data.utf8), existing: [], calendar: calendar)
        XCTAssertEqual(sample.drafts.map(\.amount), [24.5, 1250])
        XCTAssertEqual(sample.drafts.count, 2)
        XCTAssertEqual(sample.drafts.map(\.type), [.expense, .income])
        XCTAssertTrue(sample.rowErrors.isEmpty)
        XCTAssertNil(CSVSample.issues(sample.rowErrors))
        let text = CSVSample.data + """
        2026-02-30,expense,Health,private,42
        2026-02-18,wrong,Health,private,42
        2026-02-18,expense,Health,private,private
        2026-02-18,expense,,private,42
        """
        let mixed = try CSVImport.parse(bytes: Array(text.utf8), existing: [], calendar: calendar)
        XCTAssertEqual(mixed.drafts.count, 2)
        XCTAssertEqual(mixed.rowErrors.count, 4)
        XCTAssertEqual(CSVSample.issues(mixed.rowErrors), "Row 4: invalid date\nRow 5: invalid type\nRow 6: invalid amount\nAnd 1 more")
        XCTAssertEqual(SettingsView.tagRuleCounts(tags: 6, rules: 1), "6 tags · 1 rule")
        XCTAssertEqual(SettingsView.tagRuleCounts(tags: 1, rules: 0), "1 tag · 0 rules")
    }
}
