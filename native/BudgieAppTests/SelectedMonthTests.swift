import BudgieCore
import XCTest

@testable import Runner

@MainActor
final class SelectedMonthTests: XCTestCase {
    func testRolloverFollowsTodayAndKeepsExplicitHistoricalMonths() {
        let model = AppModel()
        let calendar = model.calendar
        let start = model.selectedMonth
        let next = calendar.date(start.year, start.month + 1)
        model.refreshReportingMonth(at: next)
        XCTAssertEqual(model.selectedMonth, next)
        model.selectMonth(start)
        model.refreshReportingMonth(at: calendar.date(next.year, next.month + 1))
        XCTAssertEqual(model.selectedMonth, start)
    }

    func testMidnightWithinAMonthAdvancesTheCutoffWithoutChangingSelection() {
        let model = AppModel()
        let calendar = model.calendar
        let month = model.selectedMonth
        let historical = calendar.date(month.year, month.month - 1)
        model.selectMonth(historical)
        model.refreshReportingMonth(at: calendar.date(month.year, month.month, 16, 23, 59))
        XCTAssertEqual(model.reportingDay, calendar.date(month.year, month.month, 16))
        model.refreshReportingMonth(at: calendar.date(month.year, month.month, 17))
        XCTAssertEqual(model.reportingDay, calendar.date(month.year, month.month, 17))
        XCTAssertEqual(model.selectedMonth, historical)
    }

    func testStartsAtTheCurrentMonthAndNormalisesSelections() {
        let model = AppModel()
        let calendar = model.calendar
        XCTAssertEqual(model.selectedMonth, calendar.month(of: model.now))
        model.selectMonth(calendar.date(2026, 2, 17, 13, 45))
        XCTAssertEqual(model.selectedMonth.toIso8601String(), "2026-02-01T00:00:00.000")
        model.selectMonth(calendar.date(2026, 0, 31))
        XCTAssertEqual(model.selectedMonth.toIso8601String(), "2025-12-01T00:00:00.000")
    }
}
