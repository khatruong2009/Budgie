import Foundation
import Testing

@testable import BudgieCore

/// `DartCalendar.day(containing:)` and friends: the App Intents boundary
/// (APP_INTENTS_PLAN 3.3). Every instant around each zone's 2026 DST
/// changes must land on the local calendar day Foundation reports for it,
/// stored as that day's `DateTime(y, m, d)`, including the days whose
/// midnight does not exist (Santiago 2026-09-06, Beirut 2026-03-29) or
/// whose last hour happens twice (Santiago 2026-04-04, Beirut 2026-10-24).
@Suite("Dates: Foundation Date to a local Dart day")
struct DateBoundaryTests {
    /// The zones `verify-swift-output-in-dart.sh` runs, with each one's DST
    /// change days in 2026 (UTC dates of the day before, walked for 3 days).
    static let cases: [(zone: String, days: [(Int, Int, Int)])] = [
        ("America/New_York", [(2026, 3, 7), (2026, 10, 31)]),
        ("America/Santiago", [(2026, 4, 3), (2026, 9, 5)]),
        ("Asia/Beirut", [(2026, 3, 28), (2026, 10, 23)]),
    ]

    @Test("every 15 minutes across the DST changes", arguments: [0, 1, 2])
    func walk(caseIndex: Int) throws {
        let (zone, days) = Self.cases[caseIndex]
        let tz = try #require(TimeZone(identifier: zone))
        let cal = DartCalendar(timeZone: tz)
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = tz
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = try #require(TimeZone(identifier: "UTC"))

        for (y, m, d) in days {
            let start = try #require(utc.date(from: DateComponents(year: y, month: m, day: d)))
            for step in 0..<(3 * 24 * 4) {
                let instant = start.addingTimeInterval(Double(step) * 15 * 60)
                let expected = gregorian.dateComponents([.year, .month, .day], from: instant)
                let context = "\(zone) \(instant)"

                let day = cal.day(containing: instant)
                #expect(day.year == expected.year, "\(context) year")
                #expect(day.month == expected.month, "\(context) month")
                #expect(day.day == expected.day, "\(context) day")
                #expect(day == cal.date(day.year, day.month, day.day), "\(context) is DateTime(y, m, d)")
                // The stored day reads back as the same day (a skipped
                // midnight resolves forward, never into the day before).
                #expect(cal.day(containing: day.date) == day, "\(context) round trip")

                let month = cal.month(containing: instant)
                #expect(month == cal.date(day.year, day.month), "\(context) month start")

                let key = cal.dayKey(containing: instant)
                #expect(key == day.year * 10000 + day.month * 100 + day.day, "\(context) day key")
                #expect(key == TransactionFilter.dayKey(day), "\(context) matches LedgerRow.dayKey")
            }
        }
    }

    @Test("a day whose midnight is skipped is stored at Dart's resolution")
    func skippedMidnight() throws {
        for (zone, y, m, d) in [("America/Santiago", 2026, 9, 6), ("Asia/Beirut", 2026, 3, 29)] {
            let tz = try #require(TimeZone(identifier: zone))
            let cal = DartCalendar(timeZone: tz)
            // Noon local time on the gap day.
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = tz
            let noon = try #require(gregorian.date(from: DateComponents(year: y, month: m, day: d, hour: 12)))
            let day = cal.day(containing: noon)
            #expect(day == cal.date(y, m, d), "\(zone)")
            #expect(day.day == d, "\(zone) day")
            #expect(day.hour == 1, "\(zone): 00:00 does not exist, Dart moves it to 01:00")
        }
    }
}
