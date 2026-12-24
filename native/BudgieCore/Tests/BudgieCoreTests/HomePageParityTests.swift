import Foundation
import Testing

@testable import BudgieCore

/// Zones of Fixtures/home/tz: a DST change at 02:00 (New York) and at
/// midnight (Santiago).
private let homePageZones = ["America/New_York", "America/Santiago"]

@Suite("Home page: safe to spend, budgets and recent activity copy match the Flutter page (Fixtures/home/tz)")
struct HomePageParityTests {
    @Test("The cutoff explanation counts later income and expenses, including month-end timestamps")
    func exclusions() {
        let calendar = DartCalendar(timeZone: newYorkZone)
        let noon = calendar.date(2026, 9, 23, 12)
        let midnight = calendar.startOfDay(noon)
        let last = calendar.date(2026, 9, 30, 20)
        let entries: [TransactionRecord] = [midnight, noon, last, calendar.date(2026, 10, 1)].enumerated().map { i, date in
            .make(id: String(i), type: i == 1 ? .income : .expense, description: "Test", amount: 10, category: "General",
                  date: date, now: noon)
        }
        func forecast(_ asOf: DartDateTime) -> SafeToSpendBreakdown {
            SafeToSpend.calculate(transactions: entries, templates: [], budgetLimits: [], savingsGoals: [],
                                  month: noon, asOf: asOf, wallClock: asOf, calendar: calendar)
        }
        let today = forecast(noon)
        #expect(today.asOf == midnight)
        #expect(today.actualExpenses == 10)
        #expect(today.actualIncome == 0)
        #expect(today.excludedCount == 2)
        #expect(today.exclusionLabel == "2 later entries excluded")
        #expect(today.cutoffLabel.hasSuffix("12:00\u{202F}AM"))
        let past = forecast(calendar.date(2026, 10, 2))
        #expect(past.actualIncome == 10)
        #expect(past.exclusionLabel == "1 later entry excluded")
    }

    /// The texts of the real `SpendingPage` for each dataset, against the
    /// shared helpers (`HomeSummary`) that the Swift views render.
    @Test("page copy", arguments: homePageZones)
    func page(zone: String) throws {
        let f = try Fixtures.json("home", zone: zone, "page.json")
        #expect(f["tz"].string == zone)
        let tz = TimeZone(identifier: zone)!
        let calendar = DartCalendar(timeZone: tz)
        let cases = f["cases"].array
        #expect(cases.count >= 22)
        var over = 0, closed = 0, noData = 0, addRows = 0, noAddRows = 0, emptyRecent = 0
        var dots = 0, fallbackTitle = 0, daysLeftOne = 0, shortfalls = 0, pill = Set<String>()

        for c in cases {
            let name = c["name"].string!
            let label = "\(zone) \(name)"
            let now = DartDateTime(microsecondsSinceEpoch: Int64(c["clockUs"].int!), timeZone: tz)
            #expect(now.toIso8601String() == c["clock"].string, "\(label) clock")
            let sections = try JSONParser.parse(c["sections"].string!).objectValue!
            let data = loadFinancialData(sections, calendar: calendar, now: now).data
            let formatter = MoneyFormatter(
                currencyCode: c["currency"].string!, locale: c["locale"].string, hideBalances: c["hide"].bool!)
            let month = try calendar.parse(c["month"].string!)
            let ledger = LedgerIndex.build(data.transactions, calendar: calendar)
            let totals = ledger.summary(forMonth: month)
            // As HomeView computes it.
            let breakdown = SafeToSpend.calculate(
                transactions: data.transactions, templates: data.templates, budgetLimits: data.budgetLimits,
                savingsGoals: data.savingsGoals, month: month, asOf: now, wallClock: now, calendar: calendar)
            let page = c["page"]
            if c["hide"].bool! { dots += 1 }

            // Month pill.
            same(DartDateFormat.yMMMM(month), page["pill"].string!, "\(label) pill")
            pill.insert(page["pill"].string!)

            // Safe-to-spend card and sheet.
            let cardTexts = strings(page["card"]["texts"])
            let card = HomeSummary.safeToSpendCard(breakdown)
            same(card.title, cardTexts[0], "\(label) card title")
            let sheetTexts = strings(c["sheet"])
            let sheet = HomeSummary.breakdownSheet(breakdown, formatter: formatter)
            same([sheet.title, sheet.blurb] + sheet.rows.flatMap { [$0.label, $0.value] } + [sheet.totalLabel, sheet.totalValue],
                 Array(sheetTexts.dropLast()), "\(label) sheet")
            if card.isOver { shortfalls += 1 }
            if breakdown.daysRemaining <= 0 { closed += 1 }
            if breakdown.daysRemaining == 1 { daysLeftOne += 1 }

            // Budget rows, the add row, the expense category order.
            let overview = data.budgetOverview(totals)
            same(data.categoryPicker(for: .expense).map(\.name), strings(c["expenseCategories"]), "\(label) expense categories")
            let rows = page["budgets"]["rows"].array
            #expect(overview.progress.count == rows.count, "\(label) budget rows \(overview.progress.map(\.category)) vs \(rows.map { strings($0["texts"]) })")
            for (item, row) in zip(overview.progress, rows) {
                same(item.category, strings(row["texts"])[0], "\(label) \(item.category) row")
                #expect(hex(item.progress) == row["bar"].string, "\(label) \(item.category) bar")
                if item.isOver { over += 1 }
            }
            if overview.progress.isEmpty { noData += 1 }
            if page["budgets"]["add"].isNull {
                #expect(overview.unbudgeted.isEmpty, "\(label) no add row only when every category has a limit")
                noAddRows += 1
            } else {
                #expect(!overview.unbudgeted.isEmpty, "\(label) add row")
                let add = strings(page["budgets"]["add"])
                same(add, ["Add a budget", HomeSummary.addBudgetSubtitle(hasBudgets: !overview.progress.isEmpty)], "\(label) add row")
                addRows += 1
            }

            // Recent activity: the newest three of any month.
            let recent = page["recent"]
            let recentRows = recent["rows"].array
            let swiftRecent = ledger.recent(3)
            #expect(recent["empty"].bool == swiftRecent.isEmpty, "\(label) empty")
            if swiftRecent.isEmpty { emptyRecent += 1 }
            #expect(swiftRecent.count == recentRows.count, "\(label) recent count")
            for (row, expected) in zip(swiftRecent, recentRows) {
                let copy = HomeSummary.recentRow(row.record, formatter: formatter)
                let texts = strings(expected)
                same([texts[0], texts[2]], [copy.title, copy.amount], "\(label) recent \(row.record.id)")
                if row.record.description.isEmpty { fallbackTitle += 1 }
            }
        }
        #expect(over >= 2 && closed >= 1 && noData >= 3 && addRows >= 10 && noAddRows >= 1 && emptyRecent >= 1, "coverage")
        #expect(dots >= 1 && fallbackTitle >= 1 && daysLeftOne >= 1 && shortfalls >= 1 && pill.count >= 4, "coverage 2")
    }
}
