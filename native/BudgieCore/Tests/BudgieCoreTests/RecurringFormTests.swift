import Foundation
import Testing

@testable import BudgieCore

/// The recurring form's pure rules (recurring_transaction_form.dart copy)
/// and the Swift-only edit rules (cursor-preserving edit, preview from the
/// cursor). The clock is 2026-09-28 09:15:30.250125 New York.
@Suite("Recurring form rules")
struct RecurringFormTests {
    let calendar = DartCalendar(timeZone: newYorkZone)
    var now: DartDateTime { calendar.date(2026, 9, 28, 9, 15, 30, 250, 125) }
    let en = Locale(identifier: "en_US")

    func validate(_ amount: String, storedAmount: Double? = nil, locale: Locale? = nil) -> RecurringForm.Validation {
        RecurringForm.validate(
            amountText: amount, description: "Rent", start: now, storedStart: nil, storedAmount: storedAmount,
            now: now, locale: locale ?? en)
    }

    @Test("What posts on save includes today, skips old dates and retains the 31st anchor")
    func impact() {
        let start = calendar.date(2026, 1, 31)
        let monthEnd = RecurringGenerator.dueSchedule(
            start: start, pattern: .monthly, dayOfMonth: 31, now: calendar.date(2026, 2, 28), calendar: calendar)
        #expect(monthEnd.dates == [start, calendar.date(2026, 2, 28)])
        #expect(monthEnd.next == calendar.date(2026, 3, 31))
        let today = RecurringGenerator.dueSchedule(
            start: now.adding(days: 0), pattern: .weekly, dayOfMonth: nil, now: now, calendar: calendar)
        #expect(today.dates == [now])
        #expect(today.next == now.adding(days: 7))
        let later = RecurringGenerator.dueSchedule(
            start: today.next, pattern: .weekly, dayOfMonth: nil, now: now, calendar: calendar)
        #expect(later.dates.isEmpty)
        #expect(later.next == today.next)
        let past = RecurringGenerator.dueSchedule(
            start: now.adding(days: -98), pattern: .weekly, dayOfMonth: nil, now: now, calendar: calendar)
        #expect(past.dates.count == 13)
        #expect(past.dates.first == now.adding(days: -84))
        #expect(past.next == today.next)
    }

    @Test("A malformed monthly day cannot stall preview, catch-up or resume")
    func malformedMonthlyDay() {
        let start = calendar.date(2026, 8, 28)
        for day in [0, -1] {
            let record = RecurringTemplate.make(
                id: "bad", type: .expense, description: "Rent", amount: 20, category: "Housing",
                pattern: .monthly, startDate: start, dayOfMonth: day, dayOfWeek: nil)
            #expect(RecurringGenerator.dueSchedule(for: record, now: now, calendar: calendar) == nil)
            let preview = RecurringGenerator.dueSchedule(
                start: start, pattern: .monthly, dayOfMonth: day, now: now, calendar: calendar)
            #expect(preview.dates.isEmpty)
            #expect(preview.next == start)
            #expect(RecurringGenerator.resumedCursor(of: record, now: now, calendar: calendar) == start)
            #expect(RecurringForm.initialDayOfMonth(template: record, openedAt: now).day == start.day)
        }
    }

    @Test("amount: the locale separator parses; an edited prefill is parsed")
    func amount() {
        #expect(validate("12,5", locale: Locale(identifier: "de_DE")).amount == 12.5)
        #expect(validate("12.36", storedAmount: 12.345).amount == 12.36)
    }

    @Test("start: the form-open moment with time of day, a picked day at midnight, the stored value on its own day")
    func resolvedStart() {
        let opened = now
        #expect(RecurringForm.resolvedStart(picked: nil, stored: nil, openedAt: opened, calendar: calendar) == opened)
        let picked = calendar.date(2026, 10, 1)
        #expect(RecurringForm.resolvedStart(picked: picked, stored: nil, openedAt: opened, calendar: calendar) == picked)
        let stored = calendar.date(2026, 3, 5, 14, 32, 11, 123, 456)
        #expect(RecurringForm.resolvedStart(picked: nil, stored: stored, openedAt: opened, calendar: calendar) == stored)
        #expect(RecurringForm.resolvedStart(picked: calendar.date(2026, 3, 5), stored: stored, openedAt: opened, calendar: calendar) == stored)
        #expect(RecurringForm.resolvedStart(picked: picked, stored: stored, openedAt: opened, calendar: calendar) == picked)
    }

    func monthly(start: DartDateTime, day: Int?, pattern: RecurrencePattern = .monthly) -> RecurringTemplate {
        RecurringTemplate.make(
            id: "m", type: .expense, description: "Rent", amount: 900, category: "Housing", pattern: pattern, startDate: start,
            dayOfMonth: day, dayOfWeek: day == nil ? start.weekday : nil)
    }

    @Test("Day of Month: today's day when adding, else the stored day; it follows a picked start only while it is the start's day")
    func initialDayOfMonth() {
        #expect(RecurringForm.initialDayOfMonth(template: nil, openedAt: now) == (28, true))
        #expect(RecurringForm.initialDayOfMonth(template: monthly(start: calendar.date(2026, 1, 15), day: 15), openedAt: now) == (15, true))
        #expect(RecurringForm.initialDayOfMonth(template: monthly(start: calendar.date(2026, 1, 15), day: 20), openedAt: now) == (20, false))
        // A weekly template has no stored day: the start's, following.
        let weekly = monthly(start: calendar.date(2026, 9, 1, 7, 45), day: nil, pattern: .weekly)
        #expect(RecurringForm.initialDayOfMonth(template: weekly, openedAt: now) == (1, true))
    }

    @Test("editing a template that started over a year ago: the picker opens on its day, and OK keeps the start, the day and the cursor")
    func oldTemplateEdit() {
        let stored = calendar.date(2024, 3, 15, 8, 30)
        let template = monthly(start: stored, day: 15).with(nextOccurrence: calendar.date(2026, 10, 15))
        let range = RecurringForm.startDateRange(now: now, calendar: calendar, storedStart: stored)
        #expect(range.lowerBound == calendar.date(2024, 3, 15))
        #expect(range.upperBound == calendar.date(2027, 9, 28))
        // OK on the untouched wheel picks the stored day's midnight.
        let start = RecurringForm.resolvedStart(picked: range.lowerBound, stored: stored, openedAt: now, calendar: calendar)
        #expect(start == stored)
        #expect(RecurringForm.startDateError(start: start, storedStart: stored, now: now) == nil)
        let day = RecurringForm.initialDayOfMonth(template: template, openedAt: now)
        #expect(day == (15, true) && start.day == 15)
        let edit = RecurringForm.edit(
            type: .expense, description: "Rent", amount: 900, category: "Housing", pattern: .monthly, start: start, dayOfMonth: start.day)
        #expect(RecurringTemplate.editedCursor(previous: template, edit: edit, lastGenerated: nil, calendar: calendar) == template.nextOccurrence)
        // The older days in between are offered but fail the rule; a valid
        // day clears the error again.
        let older = calendar.date(2024, 6, 1)
        #expect(range.contains(older))
        let olderStart = RecurringForm.resolvedStart(picked: older, stored: stored, openedAt: now, calendar: calendar)
        #expect(RecurringForm.startDateError(start: olderStart, storedStart: stored, now: now) == RecurringForm.startDateTooOld)
        let valid = RecurringForm.resolvedStart(picked: calendar.date(2026, 1, 10), stored: stored, openedAt: now, calendar: calendar)
        #expect(RecurringForm.startDateError(start: valid, storedStart: stored, now: now) == nil)
        // A stored start past the range stays offered too; one inside it
        // changes nothing.
        let far = RecurringForm.startDateRange(now: now, calendar: calendar, storedStart: calendar.date(2028, 1, 1, 9))
        #expect(far.upperBound == calendar.date(2028, 1, 1) && far.lowerBound == calendar.date(2025, 9, 29))
        #expect(
            RecurringForm.startDateRange(now: now, calendar: calendar, storedStart: calendar.date(2026, 3, 5, 14))
                == RecurringForm.startDateRange(now: now, calendar: calendar))
    }
}

@Suite("Recurring edit cursor (approved divergence Q2)")
struct RecurringEditCursorTests {
    let calendar = DartCalendar(timeZone: newYorkZone)
    var now: DartDateTime { calendar.date(2026, 9, 28, 9, 15, 30, 250, 125) }

    func data() -> FinancialData {
        loadFinancialData(JSONObject(), calendar: calendar, now: now).data
    }

    func edit(_ t: RecurringTemplate, pattern: RecurrencePattern? = nil, start: DartDateTime? = nil, day: Int? = nil,
              description: String? = nil) -> RecurringTemplate.Edit
    {
        let pattern = pattern ?? t.pattern
        return RecurringForm.edit(
            type: t.type, description: description ?? t.description, amount: t.amount, category: t.category, pattern: pattern,
            start: start ?? t.startDate, dayOfMonth: day ?? t.dayOfMonth ?? 1)
    }

    /// A weekly template from Sep 1 (Tuesday, 07:45), generated up to now.
    func generatedWeekly() -> (FinancialData, RecurringTemplate) {
        var data = data()
        let template = RecurringTemplate.make(
            id: "w", type: .expense, description: "Gym", amount: 12.5, category: "Health", pattern: .weekly,
            startDate: calendar.date(2026, 9, 1, 7, 45), dayOfMonth: nil, dayOfWeek: 2)
        data.addTemplate(template)
        let now = self.now
        _ = RecurringGenerator.generateDue(in: &data, now: now, clock: { now }, newID: { UUID().uuidString })
        return (data, data.templates[0])
    }

    @Test("resume skips the occurrences missed while paused; one due today is still generated")
    func resume() {
        var data = data()
        let now = self.now
        // Weekly from Monday Jun 1 07:45, paused with its cursor at Aug 3.
        let weekly = RecurringTemplate.make(
            id: "p", type: .expense, description: "Gym", amount: 12.5, category: "Health", pattern: .weekly,
            startDate: calendar.date(2026, 6, 1, 7, 45), dayOfMonth: nil, dayOfWeek: 1, isActive: false
        ).with(nextOccurrence: calendar.date(2026, 8, 3, 7, 45))
        data.addTemplate(weekly)
        let paused = RecurringGenerator.generateDue(in: &data, now: now, clock: { now }, newID: { "x" })
        #expect(paused.generated.isEmpty)
        let resumed = data.setTemplateActive(id: "p", true, now: now)
        #expect(resumed)
        #expect(data.templates[0].isActive)
        #expect(data.templates[0].nextOccurrence.toIso8601String() == "2026-09-28T07:45:00.000")
        #expect(data.templates[0].raw["nextOccurrence"] == .string("2026-09-28T07:45:00.000"))
        let result = RecurringGenerator.generateDue(in: &data, now: now, clock: { now }, newID: { "x" })
        #expect(result.generated.map { $0.date.toIso8601String() } == ["2026-09-28T07:45:00.000"])
        #expect(data.templates[0].nextOccurrence.toIso8601String() == "2026-10-05T07:45:00.000")
        // A cursor already in the future stays put.
        data.setTemplateActive(id: "p", false, now: now)
        data.setTemplateActive(id: "p", true, now: now)
        #expect(data.templates[0].nextOccurrence.toIso8601String() == "2026-10-05T07:45:00.000")

        // Monthly on the 31st, cursor Jul 31: Aug 31 is past, Sep 30 (clamped) is next.
        let rent = RecurringTemplate.make(
            id: "m", type: .expense, description: "Rent", amount: 900, category: "Housing", pattern: .monthly,
            startDate: calendar.date(2026, 1, 31), dayOfMonth: 31, dayOfWeek: nil, isActive: false
        ).with(nextOccurrence: calendar.date(2026, 7, 31))
        data.addTemplate(rent)
        data.setTemplateActive(id: "m", true, now: now)
        #expect(data.templates[1].nextOccurrence.toIso8601String() == "2026-09-30T00:00:00.000")

        // Resuming a template that is already active never moves its cursor.
        let active = RecurringTemplate.make(
            id: "a", type: .expense, description: "Due", amount: 1, category: "Health", pattern: .weekly,
            startDate: calendar.date(2026, 9, 21), dayOfMonth: nil, dayOfWeek: 1)
        data.addTemplate(active)
        data.setTemplateActive(id: "a", true, now: now)
        #expect(data.templates[2].nextOccurrence == calendar.date(2026, 9, 21))
        let missing = data.setTemplateActive(id: "missing", true, now: now)
        #expect(!missing)
    }

    @Test("last generated date: the latest row of this template only")
    func lastGenerated() {
        var (data, template) = generatedWeekly()
        #expect(data.lastGeneratedDate(forTemplate: template.id)?.toIso8601String() == "2026-09-22T07:45:00.000")
        #expect(data.lastGeneratedDate(forTemplate: "other") == nil)
        _ = data.addTransaction(type: .expense, description: "x", amount: 1, category: "Health", date: calendar.date(2026, 12, 1),
                                recurringTemplateId: "other", id: "o", now: now)
        #expect(data.lastGeneratedDate(forTemplate: template.id)?.toIso8601String() == "2026-09-22T07:45:00.000")
    }

    @Test("an unchanged schedule keeps the cursor and the pause state")
    func unchanged() {
        var (data, template) = generatedWeekly()
        #expect(template.nextOccurrence.toIso8601String() == "2026-09-29T07:45:00.000")
        data.setTemplateActive(id: template.id, false, now: now)
        let e = edit(template, description: "Gym (edited)")
        #expect(RecurringTemplate.editedCursor(previous: template, edit: e, lastGenerated: nil, calendar: calendar) == template.nextOccurrence)
        data.updateTemplate(id: template.id, e)
        #expect(data.templates[0].nextOccurrence == template.nextOccurrence)
        #expect(data.templates[0].description == "Gym (edited)" && !data.templates[0].isActive)
    }

    @Test("a changed schedule restarts at the new start, strictly after the last generated day")
    func changed() {
        var (data, template) = generatedWeekly()
        let last = data.lastGeneratedDate(forTemplate: template.id)
        // Biweekly from Sep 8 steps 8, 22 (same day as the last row, skipped), Oct 6.
        let biweekly = edit(template, pattern: .biweekly, start: calendar.date(2026, 9, 8))
        let cursor = RecurringTemplate.editedCursor(previous: template, edit: biweekly, lastGenerated: last, calendar: calendar)
        #expect(cursor.toIso8601String() == "2026-10-06T00:00:00.000")
        let preview = RecurringGenerator.previewOccurrences(editing: template, biweekly, lastGenerated: last, calendar: calendar)
        #expect(preview.map { $0.toIso8601String() } == ["2026-10-06T00:00:00.000", "2026-10-20T00:00:00.000", "2026-11-02T23:00:00.000"])
        data.updateTemplate(id: template.id, biweekly)
        #expect(data.templates[0].nextOccurrence == cursor)
        #expect(data.templates[0].isActive)

        // Monthly on the 25th from Oct 25 (after every row): the start verbatim.
        let later = edit(data.templates[0], pattern: .monthly, start: calendar.date(2026, 10, 25, 18, 30), day: 25)
        let laterCursor = RecurringTemplate.editedCursor(
            previous: data.templates[0], edit: later, lastGenerated: data.lastGeneratedDate(forTemplate: template.id), calendar: calendar)
        #expect(laterCursor.toIso8601String() == "2026-10-25T18:30:00.000")
        // Only the day of month changing is a schedule change too.
        let monthly = RecurringTemplate.make(
            id: "m", type: .expense, description: "Rent", amount: 900, category: "Housing", pattern: .monthly,
            startDate: calendar.date(2026, 1, 15), dayOfMonth: 15, dayOfWeek: nil).with(nextOccurrence: calendar.date(2026, 10, 15))
        let dayOnly = edit(monthly, day: 20)
        #expect(RecurringTemplate.editedCursor(previous: monthly, edit: dayOnly, lastGenerated: calendar.date(2026, 9, 15), calendar: calendar)
            .toIso8601String() == "2026-09-20T00:00:00.000")
    }

    @Test("without generated rows the new start is the cursor; the step guard ends")
    func noRowsAndGuard() {
        let (_, template) = generatedWeekly()
        let start = calendar.date(2026, 8, 1, 6, 5, 4, 3, 2)
        let e = edit(template, start: start)
        #expect(RecurringTemplate.editedCursor(previous: template, edit: e, lastGenerated: nil, calendar: calendar) == start)
        let ancient = edit(template, start: calendar.date(1800, 1, 1))
        let cursor = RecurringTemplate.editedCursor(previous: template, edit: ancient, lastGenerated: now, calendar: calendar)
        #expect(cursor == calendar.date(1800, 1, 1).adding(days: 7 * 5000))
    }
}
