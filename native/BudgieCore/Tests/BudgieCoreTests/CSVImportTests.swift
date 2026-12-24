import Foundation
import Testing

@testable import BudgieCore

private let calendar = DartCalendar(timeZone: newYorkZone)
private let now = calendar.date(2026, 9, 28, 9, 15, 30, 250, 125)

private func emptyData() -> FinancialData {
    loadFinancialData(JSONObject(), calendar: calendar, now: now).data
}

private struct Sample {
    var type: TransactionType
    var description: String
    var amount: Double
    var category: String
    var date: DartDateTime
}

private func data(with rows: [Sample]) -> FinancialData {
    var data = emptyData()
    for row in rows {
        _ = data.addTransaction(
            type: row.type, description: row.description, amount: row.amount, category: row.category, date: row.date,
            id: UUID().uuidString.lowercased(), now: now)
    }
    return data
}

private func parse(_ text: String, existing: [TransactionRecord] = []) throws(CSVImport.Failure) -> CSVImport.Summary {
    try CSVImport.parse(text: text, existing: existing, calendar: calendar)
}

private let header = "Date,Type,Category,Description,Amount"

@Suite("CSV import: Swift rows, the D6 fixes and edge cases")
struct CSVImportTests {
    @Test("an id already in the ledger is replaced once (Dart seenIds)")
    func idCollision() throws {
        var base = emptyData()
        _ = base.addTransaction(type: .expense, description: "x", amount: 1, category: "Food", date: now, id: "taken", now: now)
        let summary = try parse("\(header)\n2026-09-01,Expense,Food,a,1\n2026-09-01,Expense,Food,b,2\n")
        var ids = ["taken", "fresh-1", "fresh-1", "fresh-2"].makeIterator()
        let result = base.importTransactions(summary, now: now, newID: { ids.next()! })
        #expect(result.imported.map(\.id) == ["fresh-1", "fresh-2"])
    }

    @Test("category names without a definition are materialised in the same commit, as the next launch would")
    func categories() throws {
        let base = emptyData()
        #expect(base.categories.contains { $0.name == "Groceries" })
        let summary = try parse(
            "\(header)\n2026-09-01,Expense,groceries,case variant,1\n2026-09-01,Expense,Coffee Shops,new,2\n"
                + "2026-09-02,Income,Coffee Shops,new income,3\n2026-09-03,Expense,Coffee Shops,again,4\n")
        let result = base.importTransactions(summary, now: now, newID: { UUID().uuidString.lowercased() })
        #expect(result.sections.map(\.0) == [Section.transactions, Section.categories])
        #expect(result.addedCategories.map { "\($0.id)|\($0.type)|\($0.name)|\($0.sortOrder)" } == [
            "expense-coffee-shops|expense|Coffee Shops|13", "income-coffee-shops|income|Coffee Shops|4",
        ])
        #expect(result.addedCategories.allSatisfy { $0.iconIdentifier == "square_grid_2x2" && $0.colorToken == "accent" && !$0.isBuiltIn })
        // Equal to what a relaunch of the committed sections produces.
        var sections = JSONObject()
        sections[Section.categories] = base.categoriesSection()
        for (name, value) in result.sections { sections[name] = value }
        let relaunched = loadFinancialData(sections, calendar: calendar, now: now)
        #expect(relaunched.pendingWrites.isEmpty)
        #expect(relaunched.data.categories == result.data.categories)

        // Only known names: the commit is the transactions section alone.
        let known = try parse("\(header)\n2026-09-01,Expense,GROCERIES,x,1\n")
        #expect(base.importTransactions(known, now: now, newID: { UUID().uuidString }).sections.map(\.0) == [Section.transactions])
    }

    @Test("copy: the two Swift-only failures")
    func copy() {
        #expect(CSVImport.failureMessage(.unreadableFile) == .init(text: "Could not import: The file could not be read", tone: .error))
        #expect(CSVImport.failureMessage(.fileTooLarge) == .init(text: "Could not import: The file is larger than 50 MB", tone: .error))
    }

    @Test("far dates sort and index without trapping")
    func farDates() throws {
        let summary = try parse("\(header)\n0000-01-01,Expense,Food,a,1\n12345-01-01,Expense,Food,b,1\n275759-01-01,Expense,Food,c,1\n")
        #expect(summary.drafts.count == 3)
        let data = emptyData().importTransactions(summary, now: now, newID: { UUID().uuidString.lowercased() }).data
        #expect(LedgerIndex.build(data.transactions, calendar: data.calendar).newestFirst.map(\.record.description) == ["c", "b", "a"])
        #expect(LedgerIndex.build(data.transactions, calendar: data.calendar).availableMonths.count == 3)
    }

    @Test("20,000 rows parse and dedupe quickly")
    func volume() throws {
        var text = header
        for i in 0..<20_000 { text += "\r\n2026-\(String(format: "%02d", i % 12 + 1))-15,Expense,Cat \(i % 40),\"Row, \(i)\",\(i).25" }
        let existing = data(with: (0..<2000).map {
            Sample(type: .expense, description: "Row, \($0)", amount: Double($0) + 0.25, category: "Cat \($0 % 40)",
                   date: calendar.date(2026, $0 % 12 + 1, 15))
        }).transactions
        let clock = ContinuousClock()
        let elapsed = try clock.measure {
            let summary = try parse(text, existing: existing)
            #expect(summary.drafts.count == 18_000 && summary.duplicateCount == 2000)
        }
        #expect(elapsed < .seconds(10))  // about 1 s in a debug build; slack for a loaded machine
    }
}

/// Whether the exported amount (`toStringAsFixed(2)`) is rejected on import:
/// negative after rounding ("-12.50"; "-0.00" is accepted as -0.0).
private func rejectedOnImport(_ amount: Double) -> Bool {
    DartDouble.tryParse(DartFixed.toStringAsFixed(amount, 2))! < 0
}

@Suite("CSV import: CSVExport output round-trips through the importer")
struct CSVImportRoundTripTests {
    @Test("a store's export imports into itself as all duplicates, and into an empty store as its rows", arguments: ["typical"])
    func stores(_ name: String) async throws {
        let scenario = try Scenario(Fixtures.url("store/\(name)"))
        guard let data = try await launch(scenario) else { Issue.record("launch"); return }
        let bytes = CSVExport.export(data.transactions.map {
            CSVExport.Row(date: $0.date, isIncome: $0.type == .income, category: $0.category, description: $0.description, amount: $0.amount)
        })
        let into = try CSVImport.parse(bytes: bytes, existing: data.transactions, calendar: data.calendar)
        // Negative amounts export as "-12.50" and are rejected on import
        // (both apps). A stored lone surrogate exports as U+FFFD, so that
        // row comes back as a new one (both apps; typical has one). Every
        // other row is a duplicate of itself.
        let negatives = data.transactions.filter { rejectedOnImport($0.amount) }.count
        let lossy = data.transactions.filter { t in
            !rejectedOnImport(t.amount)
                && (t.raw["description"]?.stringCodeUnits != Array(t.description.utf16)
                    || t.raw["category"]?.stringCodeUnits != Array(t.category.utf16))
        }.count
        #expect(into.drafts.count == lossy)
        #expect(into.duplicateCount == data.transactions.count - negatives - lossy)
        #expect(into.rowErrors.count == negatives)
        #expect(into.rowErrors.allSatisfy { $0.contains("invalid amount \"-") })

        let fresh = try CSVImport.parse(bytes: bytes, existing: [], calendar: data.calendar)
        #expect(fresh.drafts.count == data.transactions.count - negatives)
        let imported = emptyData().importTransactions(fresh, now: now, newID: { UUID().uuidString.lowercased() }).data
        let again = try CSVImport.parse(bytes: bytes, existing: imported.transactions, calendar: data.calendar)
        #expect(again.drafts.isEmpty && again.duplicateCount == fresh.drafts.count)
    }
}
