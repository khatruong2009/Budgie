import Foundation
import Testing

@testable import BudgieCore

/// The available-months case of
/// budget_app/test/transaction_model_net_worth_test.dart (T3), plus the
/// Swift-only persistence rules. The clock is pinned to 2026-09-28 09:15 New
/// York (Dart's test uses the real clock).
@Suite("Net worth mutations (transaction_model_net_worth_test.dart and more)")
struct NetWorthMutationTests {
    let calendar = DartCalendar(timeZone: newYorkZone)
    var now: DartDateTime { calendar.date(2026, 9, 28, 9, 15) }

    private var counter = 0
    private mutating func id() -> String {
        counter += 1
        return "id-\(counter)"
    }

    func empty(_ sections: JSONObject = JSONObject()) -> FinancialData {
        loadFinancialData(sections, calendar: calendar, now: now).data
    }

    func section(_ data: FinancialData) -> String { DartJSON.encodeString(data.netWorthSection()) }

    @Test("T3 available months stay newest-first when an older month is selected")
    mutating func availableMonths() {
        var data = empty()
        let n = now.fields
        let current = calendar.date(n.year, n.month), previous = calendar.date(n.year, n.month - 1)
        let older = calendar.date(n.year, n.month - 2)
        data.selectNetWorthMonth(previous)
        data.addNetWorthEntry(name: "Savings", type: .asset, amount: 5000, month: older, id: id(), now: now)
        #expect(data.netWorthAvailableMonths(now: now) == [current, previous, older])
    }

    // MARK: - Defaults and edge cases

    @Test("NaN and infinity are rejected before anything changes")
    mutating func nonFinite() {
        var data = empty()
        let entry = data.addNetWorthEntry(name: "A", type: .asset, amount: 1, id: id(), now: now)!
        let before = section(data)
        for bad in [Double.nan, .infinity, -.infinity] {
            #expect(data.addNetWorthEntry(name: "B", type: .asset, amount: bad, id: id(), now: now) == nil)
            let ok296 = !data.updateNetWorthEntry(id: entry.id, name: "A", type: .asset, amount: bad, now: now)
            #expect(ok296)
        }
        #expect(section(data) == before)
    }

    @Test("unreadable rows, unknown keys and legacy snapshots survive every mutation")
    mutating func preservation() throws {
        let stored = #"""
        [{"id":"a","name":"Keep","type":"asset","createdAt":"2026-01-01T00:00:00.000","color":"teal","snapshots":[{"recordedAt":"2026-02-01T00:00:00.000","amount":10,"note":"x"},{"monthKey":"2026-03","amount":20}]},
         {"id":7,"name":"Unreadable"},
         {"id":"b","name":"Other","type":"liability","createdAt":"2026-01-01T00:00:00.000","snapshots":[{"recordedAt":"2026-02-01T00:00:00.000","amount":1.50}]}]
        """#
        var sections = JSONObject()
        sections[Section.netWorthEntries] = try JSONParser.parse(stored)
        var data = empty(sections)
        #expect(data.netWorthRows.count == 3 && data.netWorthEntries.count == 2)
        let untouched = DartJSON.encodeString(data.netWorthRows[2].record.map { .object($0.raw) }!)

        data.updateNetWorthEntry(id: "a", name: "Keep", type: .asset, amount: 30, month: calendar.date(2026, 4), now: now)
        data.addNetWorthEntry(name: "New", type: .asset, amount: 1, id: id(), now: now)
        data.carryNetWorthMonthForward(calendar.date(2026, 5), now: now)
        data.deleteNetWorthSnapshot(entryID: "b", recordedAt: calendar.date(2026, 5, 31, 23, 59, 59, 999))
        data.deleteNetWorthEntry(id: "new-missing")

        let rows = data.netWorthSection().arrayValue!
        #expect(rows.count == 4)
        #expect(DartJSON.encodeString(rows[1]) == #"{"id":7,"name":"Unreadable"}"#)
        let a = rows[0].objectValue!
        #expect(a.keys == ["id", "name", "type", "createdAt", "color", "snapshots"])
        #expect(DartJSON.encodeString(a["snapshots"]!) == #"[{"recordedAt":"2026-02-01T00:00:00.000","amount":10,"note":"x"},{"recordedAt":"2026-03-01T00:00:00.000","amount":20.0},{"recordedAt":"2026-04-30T23:59:59.999","amount":30.0},{"recordedAt":"2026-05-31T23:59:59.999","amount":30.0}]"#)
        // "b" gained a carried snapshot and lost it again: its original
        // stored object is back, byte for byte.
        #expect(DartJSON.encodeString(rows[2]) == untouched)
    }

    @Test("every entry sharing an id is updated or deleted, as Dart's map/where do")
    mutating func duplicateIDs() throws {
        let row = #"{"id":"d","name":"Dup","type":"asset","createdAt":"2026-01-01T00:00:00.000","snapshots":[]}"#
        var sections = JSONObject()
        sections[Section.netWorthEntries] = try JSONParser.parse("[\(row),\(row)]")
        var data = empty(sections)
        let ok337 = data.updateNetWorthEntry(id: "d", name: "Dup", type: .asset, amount: 5, month: calendar.date(2026, 2), now: now)
        #expect(ok337)
        #expect(data.netWorthEntries.map { $0.snapshots.count } == [1, 1])
        let ok339 = data.deleteNetWorthEntry(id: "d")
        #expect(ok339)
        #expect(data.netWorthRows.isEmpty)
    }

    @Test("entries for a month sort by amount, then Dart-lowercased name in UTF-16 order, stably")
    mutating func ordering() {
        var data = empty()
        let march = calendar.date(2026, 3)
        for name in ["b", "B", "\u{1F600}x", "\u{FF41}", "a", "\u{130}"] {
            data.addNetWorthEntry(name: name, type: .asset, amount: 5, month: march, id: name, now: now)
        }
        data.addNetWorthEntry(name: "big", type: .asset, amount: 50, month: march, id: "big", now: now)
        // "big" first, then by Dart `toLowerCase` code units: "a", "b", "B"
        // (a tie, kept in insertion order), "i" (U+0130 lowercases to it),
        // the surrogate pair (0xD83D), U+FF41 (Swift's scalar order would put
        // U+FF41 before U+1F600).
        #expect(data.netWorthEntries(forMonth: march).map(\.id) == ["big", "a", "b", "B", "\u{130}", "\u{1F600}x", "\u{FF41}"])
    }

}
