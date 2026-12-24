import Foundation
import Testing

@testable import BudgieCore

@Suite("LedgerIndex: UTF-16 category keys and build time")
struct LedgerIndexTests {
    @Test("canonically equivalent names are two categories (UTF-16 keys) in the index")
    func canonicalEquivalents() {
        let nfc = "Caf\u{E9}", nfd = "Cafe\u{301}"
        var data = homeData(JSONObject(ordered: []))
        let calendar = data.calendar
        let now = calendar.date(2026, 9, 28)
        for (i, (category, amount)) in [(nfc, 30.0), (nfd, 20.0), (nfc, 1.0), (nfd, 0.5), ("Other", 4.0)].enumerated() {
            _ = data.addTransaction(
                type: .expense, description: "x", amount: amount, category: category, date: calendar.date(2026, 9, 1 + i),
                id: "r\(i)", now: now)
        }
        let month = calendar.date(2026, 9)
        let summary = LedgerIndex.build(data.transactions, calendar: calendar).summary(forMonth: month)
        #expect(summary.categoryExpenses.map { Array($0.name.utf16) } == [nfc, nfd, "Other"].map { Array($0.utf16) })
        #expect(summary.categoryExpenses.map(\.amount) == [31, 20.5, 4])
        #expect(summary.categoryExpenseCounts == [2, 2, 1])
    }

    @Test("builds the 10k-row store in well under a second")
    func timing() async throws {
        let scenario = try Scenario(Fixtures.url("store/large_10k"))
        let data = try #require(try await launch(scenario))
        #expect(data.transactions.count >= 10_000)
        let clock = ContinuousClock()
        var index = LedgerIndex.empty(calendar: data.calendar)
        let elapsed = clock.measure { index = LedgerIndex.build(data.transactions, calendar: data.calendar) }
        print("LedgerIndex.build(\(data.transactions.count) rows): \(elapsed)")
        #expect(index.newestFirst.count == data.transactions.count)
        #expect(elapsed < .seconds(1))
    }
}
