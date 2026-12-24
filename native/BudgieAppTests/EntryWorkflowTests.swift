import BudgieCore
import XCTest

@testable import Runner

@MainActor
final class EntryWorkflowTests: XCTestCase {
    private var scratch: Scratch!

    override func setUp() async throws {
        scratch = try Scratch()
    }

    override func tearDown() async throws {
        scratch.remove()
        scratch = nil
    }

    func testReceiptIsAvailableOnlyForVerifiedRowAndNavigationKeepsErrors() async throws {
        let model = await scratch.start()
        XCTAssertTrue(model.needsFirstEntry)
        var received: [String] = []
        let saved = await model.addTransaction(type: .expense, description: "Cafe", amount: 7.95, category: "General",
                                               date: model.now) { received.append($0) }
        XCTAssertTrue(saved)
        XCTAssertFalse(model.needsFirstEntry)
        let record = try XCTUnwrap(model.data?.transactions.first)
        XCTAssertEqual(received, [record.id])
        let receipt = Toast.added(id: record.id, description: record.description, hidden: false)
        XCTAssertEqual(receipt.message, "Added · Cafe")
        XCTAssertEqual(receipt.action, .review(record.id))
        XCTAssertFalse(Toast.added(id: record.id, description: "Private", hidden: true).message.contains("Private"))
        model.showToast(receipt)
        model.dismissReceipt()
        XCTAssertNil(model.toast)
        model.showToast(.saveFailed)
        model.dismissReceipt()
        XCTAssertEqual(model.toast?.action, .retrySaves)
    }

    func testFailedEntryRetriesOnceWithoutAReceiptOrSecondAdd() async throws {
        let model = await scratch.start()
        let unlock = try scratch.lockStoreDirectory()
        let saved = await model.addTransaction(type: .expense, description: "Cafe", amount: 7.95, category: "General",
                                               date: model.now) { _ in XCTFail("A failed save cannot get a receipt") }
        XCTAssertFalse(saved)
        XCTAssertFalse(model.needsFirstEntry)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertEqual(model.data?.transactions.count, 1)
        unlock()
        await model.retrySaves()
        await model.retrySaves()
        XCTAssertFalse(model.hasUnsavedChanges)
        let reopened = await scratch.start()
        XCTAssertEqual(reopened.data?.transactions.map(\.amount), [7.95])
    }

    func testRetryingAScheduleWritesOneTemplateAndOneDueEntry() async throws {
        let model = await scratch.start()
        let now = model.now
        let edit = RecurringForm.edit(
            type: .expense, description: "Gym", amount: 39.95, category: "Health",
            pattern: .monthly, start: now, dayOfMonth: now.day)
        let unlock = try scratch.lockStoreDirectory()
        let saved = await model.addTemplate(edit)
        unlock()
        XCTAssertFalse(saved)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertEqual(model.data?.templates.count, 1)
        XCTAssertEqual(model.data?.transactions.map(\.date), [now])
        let id = try XCTUnwrap(model.data?.templates.first?.id)
        await model.retrySaves()
        await model.retrySaves()
        XCTAssertFalse(model.hasUnsavedChanges)
        let reopened = await scratch.start()
        XCTAssertEqual(reopened.data?.templates.map(\.id), [id])
        XCTAssertEqual(reopened.data?.transactions.map(\.amount), [39.95])
        XCTAssertEqual(reopened.lastGeneratedDate(forTemplate: id), now)
    }

    func testSchedulingFromAnExistingEntryDoesNotAddItAgain() async throws {
        let model = await scratch.start()
        let now = model.now
        let added = await model.addTransaction(
            type: .expense, description: "Gym", amount: 39.95, category: "Health", date: now)
        XCTAssertTrue(added)
        let original = model.data?.transactions
        let next = RecurringGenerator.nextOccurrence(
            pattern: .monthly, dayOfMonth: now.day, after: now, calendar: model.calendar)
        let saved = await model.addTemplate(RecurringForm.edit(
            type: .expense, description: "Gym", amount: 39.95, category: "Health",
            pattern: .monthly, start: next, dayOfMonth: now.day))
        XCTAssertTrue(saved)
        let reopened = await scratch.start()
        XCTAssertEqual(reopened.data?.transactions, original)
        XCTAssertEqual(reopened.data?.templates.first?.startDate, next)
        XCTAssertEqual(reopened.data?.templates.first?.nextOccurrence, next)
    }

    func testCurrencyAndFormatChangePresentationOnlyEvenAcrossRetry() async throws {
        let model = await scratch.start()
        let now = model.now
        let added = await model.addTransaction(
            type: .expense, description: "Desk", amount: 1234.56, category: "General", date: now)
        XCTAssertTrue(added)
        let original = model.data?.transactions
        let cashFlow = model.data?.widgetCashFlow(now: now).amount
        let unlock = try scratch.lockStoreDirectory()
        let verified = await model.setBaseCurrency("EUR")
        unlock()
        XCTAssertFalse(verified)
        XCTAssertTrue(model.hasUnsavedChanges)
        XCTAssertEqual(model.moneyFormatter.currencyCode, "EUR")
        await model.retrySaves()
        let saved = await model.setLocaleOverride("de_DE")
        XCTAssertTrue(saved)
        let reopened = await scratch.start()
        XCTAssertEqual(reopened.moneyFormatter.currencyCode, "EUR")
        XCTAssertEqual(reopened.moneyFormatter.locale, "de_DE")
        XCTAssertEqual(reopened.data?.transactions, original)
        XCTAssertEqual(reopened.data?.widgetCashFlow(now: now).amount, cashFlow)
        XCTAssertEqual(reopened.moneyFormatter.formatSigned(-1234.56),
                       MoneyFormatter(currencyCode: "EUR", locale: "de_DE").formatSigned(-1234.56))
    }

    func testRecordingSavingsChangesOnlyTheGoalAndItsSuggestion() async throws {
        let model = await scratch.start()
        let target = model.calendar.addingMonths(model.now, 6)
        await model.addTransaction(type: .income, description: "Pay", amount: 1000, category: "Salary", date: model.now)
        await model.addNetWorthEntry(name: "Bank", type: .asset, amount: 600)
        await model.addSavingsGoal(name: "Travel", targetAmount: 1800, targetDate: target)
        let goal = try XCTUnwrap(model.savingsGoals.first)
        let originalRows = model.data?.transactions
        let accounts = model.data?.netWorthEntries
        await model.allocateToSavingsGoal(id: goal.id, amount: 600)
        let before = try XCTUnwrap(model.savingsGoals.first).suggestedMonthlyContribution(now: model.now)
        let result = await model.allocateToSavingsGoal(id: goal.id, amount: 100)
        XCTAssertEqual(result, .saved)
        let updated = try XCTUnwrap(model.savingsGoals.first)
        XCTAssertEqual(updated.currentAmount, 700)
        XCTAssertLessThan(updated.suggestedMonthlyContribution(now: model.now), before)
        await model.allocateToSavingsGoal(id: goal.id, amount: 1200)
        let reopened = await scratch.start()
        XCTAssertEqual(reopened.savingsGoals.first?.currentAmount, 1900)
        XCTAssertEqual(reopened.savingsGoals.first?.isCompleted, true)
        XCTAssertEqual(reopened.data?.transactions, originalRows)
        XCTAssertEqual(reopened.data?.netWorthEntries, accounts)
    }

    func testSearchInTheSelectedMonthAcrossAllDatesAndAfterClearingDates() async throws {
        let model = await scratch.start()
        let calendar = model.calendar
        let month = calendar.date(2026, 12)
        model.selectMonth(month)
        for offset in [0, -1, -12] {
            await model.addTransaction(type: .expense, description: "Cafe", amount: 7.95, category: "Eating Out",
                                       date: calendar.date(2026, 12 + offset, 23))
        }
        let index = LedgerIndex.build(try XCTUnwrap(model.data?.transactions), calendar: calendar)
        var filter = TransactionFilter()
        filter.limit(toMonth: month, calendar: calendar)
        filter.searchText = "cafe"
        XCTAssertEqual(TransactionFilter.summary(filter.apply(index)).netText(model.moneyFormatter), "Net -$7.95")
        filter.clearDates()
        XCTAssertNil(filter.from)
        XCTAssertNil(filter.to)
        XCTAssertEqual(filter.query, "cafe")
        let summary = TransactionFilter.summary(filter.apply(index))
        XCTAssertEqual(summary.count, 3)
        XCTAssertEqual(summary.expensesText(model.moneyFormatter), "Expenses $23.85")
        filter.limit(toMonth: calendar.date(2025, 11), calendar: calendar)
        XCTAssertTrue(filter.apply(index).isEmpty)
        filter.reset()
        XCTAssertFalse(filter.isActive)
        XCTAssertEqual(model.selectedMonth, month)
    }

    func testHistoryUsesLastVisibleSnapshotAndMaxIsLimited() async throws {
        let model = await scratch.start()
        let calendar = model.calendar
        let first = calendar.date(2023, 1, 3)
        let next = calendar.date(2023, 1, 20)
        await model.addNetWorthEntry(name: "Loan", type: .liability, amount: 1500, recordedAt: first)
        let id = try XCTUnwrap(model.data?.netWorthEntries.first?.id)
        await model.updateNetWorthEntry(id: id, name: "Loan", type: .liability, amount: 1495, recordedAt: next)
        var data = try XCTUnwrap(model.data)
        for month in 3...27 {
            _ = data.updateNetWorthEntry(id: id, name: "Loan", type: .liability, amount: 1495 - Double(month),
                                         recordedAt: calendar.date(2023, month, 5), now: model.now)
        }
        let through = calendar.endOfNetWorthMonth(calendar.date(2023, 2))
        let snapshot = try XCTUnwrap(data.netWorthEntry(id: id)?.latestSnapshot(through: through))
        XCTAssertEqual(snapshot.recordedAt, next)
        XCTAssertEqual(snapshot.amount, 1495)
        let history = Array(data.netWorthHistory().reversed())
        XCTAssertEqual(history.count, 24)
        XCTAssertTrue(WorthGrowthCard.scope(history, maximum: true).contains("up to 24"))
        XCTAssertTrue(WorthGrowthCard.period(history).contains("2025"))
        XCTAssertEqual(data.netWorthEntryHistory(id: id).count, 27)
    }
}
