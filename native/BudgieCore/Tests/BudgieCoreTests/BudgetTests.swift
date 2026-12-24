import Foundation
import Testing

@testable import BudgieCore

@Suite("Budgets: limit mutations patch the stored object")
struct BudgetTests {
    private func data(_ limits: String?) -> FinancialData {
        var json = "{"
        if let limits { json += #""categoryBudgetLimits":\#(limits)"# }
        json += "}"
        return homeData(try! JSONParser.parse(json).objectValue!)
    }

    private func section(_ data: FinancialData) -> String { DartJSON.encodeString(data.budgetLimitsSection()) }

    @Test("new keys append as double lexemes; existing keys keep their position; others keep their lexemes")
    func setKeepsLexemes() {
        var d = data(#"{"Groceries":100,"Travel":150.5}"#)
        do {
            let wrote = d.setBudgetLimit(category: "Health", limit: 100)
            #expect(wrote)
        }
        #expect(section(d) == #"{"Groceries":100,"Travel":150.5,"Health":100.0}"#)
        do {
            let wrote = d.setBudgetLimit(category: "Travel", limit: 75)
            #expect(wrote)
        }
        #expect(section(d) == #"{"Groceries":100,"Travel":75.0,"Health":100.0}"#)
        // An int lexeme that is rewritten becomes a double; same value still writes.
        do {
            let wrote = d.setBudgetLimit(category: "Groceries", limit: 100)
            #expect(wrote)
        }
        #expect(section(d) == #"{"Groceries":100.0,"Travel":75.0,"Health":100.0}"#)
        #expect(d.budgetLimit(for: "Travel") == 75)
    }

    @Test("category is Dart-trimmed; empty or non-finite input changes nothing")
    func trimAndReject() {
        var d = data(#"{"A":1.0}"#)
        do {
            let wrote = d.setBudgetLimit(category: "\u{FEFF} Rent\u{A0}", limit: 900)
            #expect(wrote)
        }
        #expect(section(d) == #"{"A":1.0,"Rent":900.0}"#)
        for bad in ["", "   ", "\u{FEFF}\u{3000}"] {
            do {
                let wrote = d.setBudgetLimit(category: bad, limit: 5)
                #expect(!wrote)
            }
        }
        for bad in [Double.nan, .infinity, -.infinity] {
            do {
                let wrote = d.setBudgetLimit(category: "A", limit: bad)
                #expect(!wrote)
            }
        }
        #expect(section(d) == #"{"A":1.0,"Rent":900.0}"#)
    }

    @Test("a key Dart dropped at load (<= 0) is replaced at the end, like Dart's map; removing it is a no-op")
    func droppedKeys() {
        var d = data(#"{"Zero":0,"G":250,"Neg":-5.0}"#)
        do {
            let wrote = d.removeBudgetLimit(category: "Zero")
            #expect(!wrote)
        }
        do {
            let wrote = d.setBudgetLimit(category: "Zero", limit: 20)
            #expect(wrote)
        }
        #expect(section(d) == #"{"G":250,"Neg":-5.0,"Zero":20.0}"#)
        #expect(d.budgetLimits.map(\.0) == ["G", "Zero"])
    }

    @Test("Dart double.compareTo")
    func compare() {
        #expect(dartCompare(-0.0, 0.0) == -1)
        #expect(dartCompare(0.0, -0.0) == 1)
        #expect(dartCompare(.nan, 1e308) == 1)
        #expect(dartCompare(.nan, .nan) == 0)
        #expect(dartCompare(1, .nan) == -1)
        #expect(dartCompare(2, 2) == 0)
    }
}
