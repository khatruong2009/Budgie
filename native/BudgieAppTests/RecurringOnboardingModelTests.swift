import BudgieCore
import XCTest

@testable import Runner

@MainActor
final class OnboardingModelTests: XCTestCase {
    private var scratch: Scratch!

    override func setUp() async throws {
        scratch = try Scratch(onboardingCompleted: false)
    }

    override func tearDown() async throws {
        scratch.remove()
    }

    /// A first launch shows the tour and holds routes; completing it writes
    /// Flutter's CFBoolean, opens the queued route, and later launches skip
    /// the tour.
    func testTourShowsUntilCompletedThenNeverAgain() async throws {
        let model = scratch.makeModel()
        XCTAssertFalse(model.showsOnboarding, "nothing is read before the bootstrap")
        await model.start()
        XCTAssertEqual(model.phase, .ready)
        XCTAssertTrue(model.showsOnboarding)
        XCTAssertFalse(model.canOpenRoutes)
        model.open(URL(string: "budgetapp://add-income")!)
        XCTAssertNil(model.takePendingAdd(), "a route waits for the tour")
        XCTAssertEqual(model.pendingAdd, .income)

        model.completeOnboarding()
        XCTAssertFalse(model.showsOnboarding)
        XCTAssertTrue(model.canOpenRoutes)
        XCTAssertEqual(model.takePendingAdd(), .income)
        let raw = try XCTUnwrap(scratch.defaults.persistentDomain(forName: scratch.suite)?[PreferenceKey.onboardingCompleted] as? NSNumber)
        XCTAssertEqual(CFGetTypeID(raw), CFBooleanGetTypeID())
        XCTAssertTrue(raw.boolValue)

        let relaunched = scratch.makeModel()
        await relaunched.start()
        XCTAssertEqual(relaunched.phase, .ready)
        XCTAssertFalse(relaunched.showsOnboarding)
        XCTAssertTrue(relaunched.canOpenRoutes)
    }
}

@MainActor
final class RecurringModelTests: XCTestCase {
    private var scratch: Scratch!

    override func setUp() async throws {
        scratch = try Scratch()
    }

    override func tearDown() async throws {
        scratch.remove()
    }

    private var calendar: DartCalendar { DartCalendar(timeZone: .autoupdatingCurrent) }

    /// A weekly template the launch skipped while paused, two weeks behind
    /// (its cursor is its start, today's time of day 14 days ago).
    private func seedPausedWeekly() async throws -> DartDateTime {
        let start = calendar.now().adding(days: -14)
        let template = RecurringTemplate.make(
            id: "tpl", type: .expense, description: "Gym", amount: 12.5, category: "Health", pattern: .weekly,
            startDate: start, dayOfMonth: nil, dayOfWeek: start.weekday, isActive: false)
        try await scratch.seed(JSONObject(ordered: [(Section.recurringTransactions, .array([.object(template.raw)]))]))
        return start
    }

    /// Resume skips the two occurrences missed while paused (the cursor is
    /// saved at today's); "Generate Due Transactions" then writes today's
    /// row and the advanced cursor in the one call; a second call finds
    /// nothing due and writes nothing.
    func testResumeSkipsPausedOccurrencesThenGenerateDueWritesToday() async throws {
        let start = try await seedPausedWeekly()
        let today = start.adding(days: 14)

        let model = scratch.makeModel()
        await model.start()
        XCTAssertEqual(model.phase, .ready)
        XCTAssertEqual(model.data?.transactions.count, 0, "the launch skips a paused template")
        XCTAssertNil(model.lastGeneratedDate(forTemplate: "tpl"))
        let resumed = await model.setTemplateActive(id: "tpl", true)
        XCTAssertTrue(resumed)
        XCTAssertEqual(model.data?.templates.first?.nextOccurrence, today, "the cursor skips to today's occurrence")
        let afterResume = try await scratch.stored()
        let resumedTemplate = afterResume.sections[Section.recurringTransactions]?.arrayValue?.first?.objectValue
        XCTAssertEqual(resumedTemplate?["nextOccurrence"]?.stringValue, today.toIso8601String())
        XCTAssertEqual(resumedTemplate?["isActive"]?.boolValue, true)

        let result = await model.generateDueNow()
        XCTAssertEqual(result, AppModel.DueGeneration(generated: 1, saved: true))
        XCTAssertEqual(model.data?.transactions.map(\.date), [today])
        XCTAssertEqual(model.data?.templates.first?.nextOccurrence, start.adding(days: 21))
        XCTAssertEqual(model.lastGeneratedDate(forTemplate: "tpl"), today)
        XCTAssertFalse(model.hasUnsavedChanges)

        let disk = try await scratch.stored()
        let rows = disk.sections[Section.transactions]?.arrayValue ?? []
        XCTAssertEqual(rows.count, 1)
        XCTAssertTrue(rows.allSatisfy { $0.objectValue?["recurringTemplateId"]?.stringValue == "tpl" })
        let storedTemplate = disk.sections[Section.recurringTransactions]?.arrayValue?.first?.objectValue
        XCTAssertEqual(storedTemplate?["nextOccurrence"]?.stringValue, start.adding(days: 21).toIso8601String())

        let again = await model.generateDueNow()
        XCTAssertEqual(again, AppModel.DueGeneration(generated: 0, saved: true))
        let unchanged = try await scratch.stored()
        XCTAssertEqual(unchanged.revision, disk.revision, "nothing due, nothing written")
    }

    /// A failed write stays unsaved: a later "Generate Due Transactions"
    /// with nothing due retries it and reports success only once it is on
    /// disk.
    func testGenerateDueWithNothingDueRetriesAnUnsavedWrite() async throws {
        _ = try await seedPausedWeekly()
        let model = scratch.makeModel()
        await model.start()
        let resumed = await model.setTemplateActive(id: "tpl", true)
        XCTAssertTrue(resumed)

        // The store directory refuses new files: every write fails.
        let unlock = try scratch.lockStoreDirectory()

        let failed = await model.generateDueNow()
        XCTAssertEqual(failed, AppModel.DueGeneration(generated: 1, saved: false))
        XCTAssertEqual(failed.toast.message, Toast.saveFailed.message)
        XCTAssertTrue(model.hasUnsavedChanges)

        let stillFailing = await model.generateDueNow()
        XCTAssertEqual(stillFailing, AppModel.DueGeneration(generated: 0, saved: false), "nothing due, the retry failed too")
        XCTAssertEqual(stillFailing.toast.message, Toast.saveFailed.message)
        XCTAssertTrue(model.hasUnsavedChanges)

        unlock()
        let healed = await model.generateDueNow()
        XCTAssertEqual(healed, AppModel.DueGeneration(generated: 0, saved: true))
        XCTAssertEqual(healed.toast.message, Toast.dueGenerated.message)
        XCTAssertFalse(model.hasUnsavedChanges)
        let disk = try await scratch.stored()
        XCTAssertEqual(disk.sections[Section.transactions]?.arrayValue?.count, 1, "the retried row is on disk")
    }
}
