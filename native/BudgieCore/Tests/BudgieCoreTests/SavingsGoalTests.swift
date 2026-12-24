import Foundation
import Testing

@testable import BudgieCore

/// The Swift-only persistence rules (raw patching, unreadable rows,
/// non-finite input) and "Finish goal". The clock is pinned to 2026-03-10
/// 09:15 New York.
@Suite("Savings goals: finishing and the Swift-only persistence rules")
struct SavingsGoalTests {
    let calendar = DartCalendar(timeZone: newYorkZone)
    var now: DartDateTime { calendar.date(2026, 3, 10, 9, 15) }

    func load(_ goals: String? = nil) -> FinancialData {
        var sections = JSONObject()
        if let goals { sections[Section.savingsGoals] = try! JSONParser.parse(goals) }
        return loadFinancialData(sections, calendar: calendar, now: now, newID: { "new-id" }).data
    }

    func section(_ data: FinancialData) -> String { DartJSON.encodeString(data.savingsGoalsSection()) }

    // MARK: - Finish goal

    /// `target - current` can fall one ulp short once added back:
    /// 14133.23 + (60422.9 - 14133.23) is 60422.899999999994. "Finish goal"
    /// submits `finishAmount`, which completes the goal in the model too.
    @Test("Finish goal's amount completes the goal even where target - current rounds short")
    func finishAmount() {
        var data = load(#"[{"id":"g","name":"Car","targetAmount":60422.9,"currentAmount":14133.23,"targetDate":"2027-01-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null}]"#)
        let goal = data.savingsGoals[0]
        #expect(goal.currentAmount + goal.remainingAmount < goal.targetAmount, "the rounding case itself")
        let finish = goal.finishAmount
        #expect(finish >= goal.remainingAmount)
        #expect(finish == goal.remainingAmount.nextUp)
        #expect(goal.willComplete(allocating: finish))
        let allocated = data.allocateToSavingsGoal(id: "g", amount: finish, now: now)
        #expect(allocated)
        #expect(data.savingsGoals[0].isCompleted)
        #expect(data.savingsGoals[0].completedAt == now)

        // Where the remainder adds back exactly it is the remainder itself.
        let exact = load(#"[{"id":"e","name":"Trip","targetAmount":1000.0,"currentAmount":250.0,"targetDate":"2027-01-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null}]"#)
        #expect(exact.savingsGoals[0].finishAmount == 750)
        // Nothing remains: 0 (the chip is hidden).
        let done = load(#"[{"id":"d","name":"Done","targetAmount":100.0,"currentAmount":120.0,"targetDate":"2027-01-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null}]"#)
        #expect(done.savingsGoals[0].finishAmount == 0)
    }

    // MARK: - New rows

    @Test("add guards: blank name (Dart trim, U+FEFF included), target <= 0, non-finite target")
    func addGuards() {
        var data = load()
        for (name, target) in [("  ", 10.0), ("\u{FEFF}", 10), ("A", 0), ("A", -1), ("A", .nan), ("A", .infinity)] {
            let r3 = data.addSavingsGoal(name: name, targetAmount: target, targetDate: now, id: "x", now: now)
            #expect(r3 == nil)
        }
        #expect(data.goalRows.isEmpty)
    }

    // MARK: - Patching

    @Test("edits patch only what changed; unknown keys, id, createdAt and key order survive")
    func unknownKeysSurvive() {
        var data = load(#"[{"extra":[1,2.50],"id":"g","name":"Trip","targetAmount":1200.00,"currentAmount":0.0,"targetDate":"2026-12-01","createdAt":"2026-01-05T10:00:00Z","completedAt":null,"z":true}]"#)
        let r4 = data.allocateToSavingsGoal(id: "g", amount: 100, now: now)
        #expect(r4)
        // The date-only target and the UTC createdAt parse to the stored
        // values, so their lexemes stay; 1200.00 is already that double.
        #expect(section(data) == #"[{"extra":[1,2.50],"id":"g","name":"Trip","targetAmount":1200.00,"currentAmount":100.0,"targetDate":"2026-12-01","createdAt":"2026-01-05T10:00:00Z","completedAt":null,"z":true}]"#)

        let target = calendar.date(2027, 1, 2, 9, 30)
        let r5 = data.updateSavingsGoal(id: "g", .init(name: " Trip 2 ", targetAmount: 1200, currentAmount: 1200, targetDate: target), now: now)
        #expect(r5)
        // The edited date is kept with its time (Dart does not normalise on update).
        #expect(section(data) == #"[{"extra":[1,2.50],"id":"g","name":"Trip 2","targetAmount":1200.00,"currentAmount":1200.0,"targetDate":"2027-01-02T09:30:00.000","createdAt":"2026-01-05T10:00:00Z","completedAt":"2026-03-10T09:15:00.000","z":true}]"#)
    }

    @Test("an edited row is written with Dart's types: int and string amounts, fallback dates, missing completedAt")
    func dartTypesOnEdit() {
        var data = load(#"[{"id":"g","name":"  ","targetAmount":1200,"currentAmount":"25.5","targetDate":"garbage"}]"#)
        let goal = data.savingsGoals[0]
        #expect(goal.name == "Savings Goal" && goal.currentAmount == 25.5)
        #expect(goal.targetDate == now && goal.createdAt == now)
        let r6 = data.allocateToSavingsGoal(id: "g", amount: 1, now: now)
        #expect(r6)
        #expect(section(data) == #"[{"id":"g","name":"Savings Goal","targetAmount":1200.0,"currentAmount":26.5,"targetDate":"2026-03-10T09:15:00.000","createdAt":"2026-03-10T09:15:00.000","completedAt":null}]"#)
    }

    @Test("unreadable rows are kept verbatim through every mutation, and hidden")
    func unreadableRows() {
        var data = load(#"[7,{"id":1,"name":"Bad id"},{"id":"g","name":"Ok","targetAmount":10.0,"currentAmount":0.0,"targetDate":"2026-12-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null},{"id":"h","name":["x"]}]"#)
        #expect(data.savingsGoals.map(\.id) == ["g"])
        data.allocateToSavingsGoal(id: "g", amount: 5, now: now)
        data.addSavingsGoal(name: "New", targetAmount: 3, targetDate: calendar.date(2026, 5, 1), id: "n", now: now)
        data.deleteSavingsGoal(id: "g")
        #expect(section(data) == #"[7,{"id":1,"name":"Bad id"},{"id":"h","name":["x"]},{"id":"n","name":"New","targetAmount":3.0,"currentAmount":0.0,"targetDate":"2026-05-01T00:00:00.000","createdAt":"2026-03-10T09:15:00.000","completedAt":null}]"#)
        let r7 = data.deleteSavingsGoal(id: "1")
        #expect(!r7)
    }

    @Test("duplicate ids: allocate and delete touch every copy; update patches each with its own createdAt and stamp")
    func duplicateIDs() {
        let rows = #"[{"id":"d","name":"A","targetAmount":100.0,"currentAmount":10.0,"targetDate":"2026-08-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null},{"id":"d","name":"B","targetAmount":200.0,"currentAmount":200.0,"targetDate":"2026-09-01T00:00:00.000","createdAt":"2026-01-02T00:00:00.000","completedAt":"2026-02-02T00:00:00.000"}]"#
        var data = load(rows)
        let r8 = data.allocateToSavingsGoal(id: "d", amount: 5, now: now)
        #expect(r8)
        #expect(data.savingsGoals.map(\.currentAmount) == [15, 205])
        let r9 = data.updateSavingsGoal(id: "d", .init(name: "C", targetAmount: 50, currentAmount: 60, targetDate: calendar.date(2026, 7, 1)), now: now)
        #expect(r9)
        #expect(data.savingsGoals.map(\.name) == ["C", "C"])
        #expect(data.savingsGoals.map { $0.createdAt.toIso8601String() } == ["2026-01-01T00:00:00.000", "2026-01-02T00:00:00.000"])
        #expect(data.savingsGoals.map { $0.completedAt?.toIso8601String() } == ["2026-03-10T09:15:00.000", "2026-02-02T00:00:00.000"])
        let r10 = data.deleteSavingsGoal(id: "d")
        #expect(r10)
        #expect(data.goalRows.isEmpty)
    }

    // MARK: - Non-finite input (D6)

    @Test("non-finite amounts are refused before memory changes")
    func nonFinite() {
        let rows = #"[{"id":"g","name":"G","targetAmount":100.0,"currentAmount":0.0,"targetDate":"2026-12-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null},{"id":"n","name":"N","targetAmount":100.0,"currentAmount":"NaN","targetDate":"2026-12-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null},{"id":"i","name":"I","targetAmount":"Infinity","currentAmount":1.0,"targetDate":"2026-12-01T00:00:00.000","createdAt":"2026-01-01T00:00:00.000","completedAt":null}]"#
        var data = load(rows)
        let before = section(data)
        let date = calendar.date(2026, 12, 1)
        let r11 = data.allocateToSavingsGoal(id: "g", amount: .nan, now: now)
        #expect(!r11)
        let r12 = data.allocateToSavingsGoal(id: "g", amount: .infinity, now: now)
        #expect(!r12)
        let r13 = data.updateSavingsGoal(id: "g", .init(name: "G", targetAmount: .infinity, currentAmount: 1, targetDate: date), now: now)
        #expect(!r13)
        let r14 = data.updateSavingsGoal(id: "g", .init(name: "G", targetAmount: 10, currentAmount: .nan, targetDate: date), now: now)
        #expect(!r14)
        // Stored non-finite values (hand-edited strings) cannot be written.
        let r15 = data.allocateToSavingsGoal(id: "n", amount: 5, now: now)
        #expect(!r15)
        let r16 = data.allocateToSavingsGoal(id: "i", amount: 5, now: now)
        #expect(!r16)
        // Overflow of a finite sum.
        let r17 = data.allocateToSavingsGoal(id: "g", amount: 1.7e308, now: now)
        #expect(r17)
        let r18 = data.allocateToSavingsGoal(id: "g", amount: 1.7e308, now: now)
        #expect(!r18)
        #expect(data.savingsGoals[0].currentAmount == 1.7e308)
        #expect(section(data) != before)
        // A NaN progress does not crash the percent (Dart throws there).
        #expect(data.savingsGoals[1].progress.isNaN && data.savingsGoals[1].progressPercent == 0)
        // An edit replaces both amounts, so a stored NaN row can be repaired.
        let r19 = data.updateSavingsGoal(id: "n", .init(name: "N", targetAmount: 100, currentAmount: 5, targetDate: date), now: now)
        #expect(r19)
    }
}
