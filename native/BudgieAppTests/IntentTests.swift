import BudgieCore
import XCTest

@testable import Runner

// App Intents (APP_INTENTS_PLAN section 10) against a real `AppModel` on a
// scratch Application Support directory and preferences suite.
//
// The intents read the model through `@Dependency`, which resolves to the
// host app's `AppDelegate.model` (registered at launch): calling their
// `perform()` here would run against the simulator's own Budgie data. So
// these tests drive the layer every `perform()` is made of, with the
// scratch model passed in: `IntentRuntime` (start-up checks, App Lock,
// restore, save outcomes, validation), `IntentSession` (Hide balances and
// "Show real amount"), the entity resolvers and queries, the shared
// validation of each intent family and the model helpers the intents add.
// `OpenAddForm.open` takes the model as a parameter and is called whole.
//
// Covered elsewhere: the prefilled `AddRoute` and `pendingTab` routing
// (`RoutingTests`), and the date helper across DST in New York, Santiago
// and Beirut (BudgieCore `DateBoundaryTests`).

@MainActor
final class IntentTests: XCTestCase {
    private var scratch: Scratch!

    override func setUp() async throws {
        scratch = try Scratch()
    }

    override func tearDown() async throws {
        scratch.remove()
    }

    // MARK: - Helpers

    // XCTest's assertion macros take autoclosures, which cannot `await`;
    // these take the awaited value instead.

    private func expect(_ value: Bool, _ message: String = "", file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(value, message, file: file, line: line)
    }

    private func expectEqual<T: Equatable>(
        _ value: T, _ expected: T, _ message: String = "", file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertEqual(value, expected, message, file: file, line: line)
    }

    private func unwrap<T>(_ value: T?, file: StaticString = #filePath, line: UInt = #line) throws -> T {
        try XCTUnwrap(value, file: file, line: line)
    }

    /// Runs `body` and checks it throws `expected`.
    private func assertThrows<T>(
        _ expected: BudgieIntentError, file: StaticString = #filePath, line: UInt = #line,
        _ body: () async throws -> T
    ) async {
        do {
            _ = try await body()
            XCTFail("expected \(expected)", file: file, line: line)
        } catch let error as BudgieIntentError {
            XCTAssertEqual(error, expected, file: file, line: line)
        } catch {
            XCTFail("unexpected \(error)", file: file, line: line)
        }
    }

    /// Waits until the off-main ledger rebuild has caught up with the data
    /// (the queries read `model.ledger`, never `data`).
    private func settleLedger(_ model: AppModel, after revision: Int? = nil) async throws {
        let deadline = Date().addingTimeInterval(5)
        while model.ledger.newestFirst.count != (model.data?.transactions.count ?? 0)
            || (revision.map { model.ledgerRevision == $0 } ?? false)
        {
            guard Date() < deadline else { return XCTFail("the ledger never caught up") }
            try await Task.sleep(for: .milliseconds(10))
        }
    }

    private func day(_ model: AppModel, _ y: Int, _ m: Int, _ d: Int) -> DartDateTime { model.calendar.date(y, m, d) }

    @discardableResult
    private func add(
        _ model: AppModel, _ type: TransactionType, _ description: String, _ amount: Double, _ category: String,
        _ date: DartDateTime, tags: [String] = []
    ) async -> Bool {
        await model.addTransaction(
            type: type, description: description, amount: amount, category: category, date: date, tagIds: tags)
    }

    private func category(_ model: AppModel, _ id: String) throws -> CategoryInfo {
        try XCTUnwrap(model.categoryDefinitions(type: id.hasPrefix("income") ? .income : .expense, includeArchived: true)
            .first { $0.id == id })
    }

    /// The real-number text for an amount, whatever Hide balances says.
    private func real(_ model: AppModel, _ value: Double) -> String {
        var formatter = model.moneyFormatter
        formatter.hideBalances = false
        return formatter.format(value)
    }

    private var masked: String { MoneyFormatter(hideBalances: true).format(1) }

    // MARK: - Start-up checks (plan 3.2)

    func testHappyStartGivesASessionForEveryAccess() async throws {
        let model = await scratch.start()
        for access in [IntentAccess.write, .read, .transactionData, .names] {
            let session = try await IntentRuntime.start(model, for: access)
            XCTAssertEqual(session.access, access)
            XCTAssertFalse(session.appLockEnabled)
            XCTAssertFalse(session.confirmsWithoutAmounts)
        }
    }

    /// An intent that arrives before the scene starts the model starts it
    /// itself and waits for `.ready`.
    func testStartBootstrapsAnUnstartedModel() async throws {
        let model = scratch.makeModel()
        XCTAssertNotEqual(model.phase, .ready)
        _ = try await IntentRuntime.start(model, for: .write)
        XCTAssertEqual(model.phase, .ready)
    }

    func testABlockedStoreIsUnavailableAndNotRetried() async throws {
        try FileManager.default.createDirectory(at: scratch.storeDirectory, withIntermediateDirectories: true)
        let malformed = JSONObject(ordered: [(Section.transactions, .object(JSONObject(ordered: [("keep", .string("x"))])))])
        let bytes = StoreFile.encode(FinancialSnapshot(revision: 3, sections: malformed), writtenAt: DartDateTime.now(timeZone: .current))
        try Data(bytes).write(to: scratch.storeDirectory.appendingPathComponent(StoreFile.primaryName))
        let model = await scratch.start()
        guard case .blocked = model.phase else { return XCTFail("\(model.phase)") }
        for access in [IntentAccess.write, .read, .names] {
            await assertThrows(.storeUnavailable) { try await IntentRuntime.start(model, for: access) }
        }
        guard case .blocked = model.phase else { return XCTFail("an intent must not retry a blocked start") }
        await assertThrows(.storeUnavailable) { try await IntentRuntime.queryStart(model, for: .names) }
    }

    /// A running restore refuses writes and reads; parameter pickers may
    /// still list names.
    func testARunningRestoreRefusesAllButNames() async throws {
        let model = await scratch.start()
        model.isRestoring = true
        defer { model.isRestoring = false }
        for access in [IntentAccess.write, .read, .transactionData] {
            await assertThrows(.restoring) { try await IntentRuntime.start(model, for: access) }
        }
        _ = try await IntentRuntime.start(model, for: .names)
    }

    // MARK: - App Lock (section 4, Q1)

    func testAppLockRefusesReadsAndConfirmsWritesWithoutAmounts() async throws {
        let model = await scratch.start()
        expect(await model.setAppLockEnabled(true))
        await assertThrows(.appLocked) { try await IntentRuntime.start(model, for: .read) }
        await assertThrows(.appLocked) { try await IntentRuntime.start(model, for: .transactionData) }

        let write = try await IntentRuntime.start(model, for: .write)
        XCTAssertTrue(write.appLockEnabled)
        XCTAssertTrue(write.confirmsWithoutAmounts, "Siri says only \"Added to Budgie\"")
        let names = try await IntentRuntime.start(model, for: .names)
        XCTAssertFalse(names.confirmsWithoutAmounts)

        // Queries list nothing (transactions) or names only (the rest).
        let transactions = try await IntentRuntime.queryStart(model, for: .transactionData)
        XCTAssertNil(transactions, "no transaction rows in Shortcuts' editor")
        let pickers = try await IntentRuntime.queryStart(model, for: .names)
        XCTAssertNotNil(pickers)
    }

    // MARK: - Hide balances and "Show real amount" (Q2)

    func testHideBalancesMasksUnlessShowRealAmountIsOn() async throws {
        let model = await scratch.start()
        var session = try await IntentRuntime.start(model, for: .read)
        XCTAssertEqual(session.money(12.5), real(model, 12.5))
        XCTAssertEqual(session.outputValue(12.5, showRealAmount: false), 12.5, "no mask, nothing to hide")
        XCTAssertEqual(session.money(12.5, showRealAmount: true), real(model, 12.5))

        expect(await model.setHideBalances(true))
        session = try await IntentRuntime.start(model, for: .read)
        XCTAssertTrue(session.hidesBalances)
        XCTAssertEqual(session.money(12.5), masked)
        XCTAssertEqual(session.signedMoney(-3), masked)
        XCTAssertNil(session.outputValue(12.5, showRealAmount: false), "a shortcut gets no number the app hides")
        XCTAssertFalse(session.showsRealAmounts(showRealAmount: false))

        XCTAssertEqual(session.money(12.5, showRealAmount: true), real(model, 12.5))
        XCTAssertEqual(session.outputValue(12.5, showRealAmount: true), 12.5)
        XCTAssertTrue(session.showsRealAmounts(showRealAmount: true))
        XCTAssertTrue(model.moneyFormatter.hideBalances, "the app's own formatter stays masked")
    }

    func testTransactionEntitiesMaskTheirAmountUnderHideBalances() async throws {
        let model = await scratch.start()
        await add(model, .expense, "Coffee", 4.5, "Eating Out", day(model, 2026, 10, 3))
        try await settleLedger(model)
        expect(await model.setHideBalances(true))
        let session = try await IntentRuntime.start(model, for: .transactionData)
        let entity = try unwrap(await TransactionQuery.find(TransactionSearch(), in: session).first)
        XCTAssertEqual(entity.title, "Coffee")
        XCTAssertTrue(entity.amountText.contains("\u{2022}"), entity.amountText)
        XCTAssertFalse(entity.amountText.contains("4.5"), entity.amountText)
        XCTAssertNil(entity.amount, "Q2: a shortcut gets no number the app hides")

        // "Show real amount" lifts both the subtitle and the property.
        let real = try unwrap(await TransactionQuery.find(TransactionSearch(), in: session, showRealAmount: true).first)
        XCTAssertEqual(real.amount, 4.5)
        XCTAssertFalse(real.amountText.contains("\u{2022}"), real.amountText)

        // Filters still compare the stored amount while the property is masked.
        let above = await TransactionQuery.find(
            in: session, criteria: [.amountAbove(4)], matchAll: true, newestFirst: true, limit: nil)
        XCTAssertEqual(above.map(\.title), ["Coffee"])
    }

    /// A query right after a log, before the ledger rebuild lands, still
    /// sees the new row (`intentLedger`), as "Log, then Edit" needs.
    func testQueriesSeeARowJustLogged() async throws {
        let model = await scratch.start()
        let record = try unwrap(
            await model.addTransactionReturningRecord(
                type: .expense, description: "Taxi", amount: 25, category: "Transportation", date: model.now, tagIds: []
            ).record)
        let session = try await IntentRuntime.start(model, for: .transactionData)
        expectEqual(await TransactionQuery.entities(ids: [record.id], in: session).map(\.id), [record.id])
        expectEqual(await TransactionQuery.find(TransactionSearch(), in: session).map(\.id), [record.id])
    }

    // MARK: - Validation

    func testAmountsMustBeFiniteAndAboveZero() throws {
        XCTAssertEqual(try IntentRuntime.validAmount(12.5), 12.5)
        for bad in [Double.nan, .infinity, -.infinity] {
            XCTAssertThrowsError(try IntentRuntime.validAmount(bad)) {
                XCTAssertEqual($0 as? BudgieIntentError, .rejected("Please enter a valid number"))
            }
        }
        for bad in [0.0, -1] {
            XCTAssertThrowsError(try IntentRuntime.validAmount(bad)) {
                XCTAssertEqual($0 as? BudgieIntentError, .rejected("Amount must be greater than 0"))
            }
        }
        XCTAssertNil(try TransactionIntentSupport.finite(nil))
        XCTAssertThrowsError(try TransactionIntentSupport.finite(.nan))
    }

    func testTextIsDartTrimmedAndBlankIsNone() {
        XCTAssertEqual(IntentRuntime.trimmed("  Coffee \n"), "Coffee")
        XCTAssertNil(IntentRuntime.trimmed("   "))
        XCTAssertNil(IntentRuntime.trimmed(nil))
    }

    // MARK: - Save outcomes (plan 3.2 step 5)

    func testSaveOutcomesMapToIntentErrors() throws {
        XCTAssertNoThrow(try IntentRuntime.requireSaved(true))
        XCTAssertThrowsError(try IntentRuntime.requireSaved(false)) { XCTAssertEqual($0 as? BudgieIntentError, .notSaved) }
        XCTAssertNoThrow(try IntentRuntime.requireSaved(AppModel.SaveOutcome.saved, rejection: nil))
        XCTAssertThrowsError(try IntentRuntime.requireSaved(AppModel.SaveOutcome.failed, rejection: "x")) {
            XCTAssertEqual($0 as? BudgieIntentError, .notSaved)
        }
        XCTAssertThrowsError(try IntentRuntime.requireSaved(AppModel.SaveOutcome.rejected, rejection: nil)) {
            XCTAssertEqual($0 as? BudgieIntentError, .notFound)
        }
        XCTAssertThrowsError(try IntentRuntime.requireSaved(AppModel.SaveOutcome.rejected, rejection: "Name is required")) {
            XCTAssertEqual($0 as? BudgieIntentError, .rejected("Name is required"))
        }
        let unchanged = AppModel.EditOutcome<CategoryEditError>.unchanged
        XCTAssertNoThrow(try IntentRuntime.requireSaved(unchanged, message: \.message))
        let rejected = AppModel.EditOutcome<CategoryEditError>.rejected(.lastActive)
        XCTAssertThrowsError(try IntentRuntime.requireSaved(rejected, message: \.message)) {
            XCTAssertEqual($0 as? BudgieIntentError, .rejected("At least one category must remain active"))
        }
    }

    /// A write that is not verified is `.notSaved`; the row stays in memory
    /// behind the unsaved banner, as for any failed save.
    func testAFailedSaveIsNotSaved() async throws {
        let model = await scratch.start()
        let unlock = try scratch.lockStoreDirectory()
        defer { unlock() }
        let result = await model.addTransactionReturningRecord(
            type: .expense, description: "Lunch", amount: 9, category: "Eating Out", date: model.now, tagIds: [])
        XCTAssertFalse(result.saved)
        XCTAssertNotNil(result.record)
        XCTAssertThrowsError(try IntentRuntime.requireSaved(result.saved)) { XCTAssertEqual($0 as? BudgieIntentError, .notSaved) }
        XCTAssertTrue(model.hasUnsavedChanges)
    }

    // MARK: - Log transaction

    func testLoggingReturnsTheNewRecordAsStored() async throws {
        let model = await scratch.start()
        let date = day(model, 2026, 11, 3)
        let result = await model.addTransactionReturningRecord(
            type: .expense, description: "Coffee", amount: 4.5, category: "Eating Out", date: date, tagIds: ["t1"])
        XCTAssertTrue(result.saved)
        let record = try XCTUnwrap(result.record)
        XCTAssertEqual(model.transactionRecord(id: record.id), record, "the same row the data holds")
        XCTAssertEqual(record.description, "Coffee")
        XCTAssertEqual(record.amount, 4.5)
        XCTAssertEqual(record.category, "Eating Out")
        XCTAssertEqual(record.date, date)
        XCTAssertEqual(record.tagIds, ["t1"])
        let stored = try await scratch.stored()
        XCTAssertEqual(stored.sections[Section.transactions]?.arrayValue?.count, model.data?.transactions.count)

        let refused = await model.addTransactionReturningRecord(
            type: .expense, description: "x", amount: .nan, category: "General", date: date, tagIds: [])
        XCTAssertFalse(refused.saved)
        XCTAssertNil(refused.record)
    }

    /// Q3: no category runs the rules (category and tags), else the
    /// picker's first category, as the form preselects.
    func testNoCategoryAppliesTheRulesElseTheFormsDefault() async throws {
        let model = await scratch.start()
        guard case .saved = await model.addTag(name: "Food") else { return XCTFail("tag") }
        let tag = try XCTUnwrap(model.tags.first { $0.name == "Food" }).id
        guard case .saved = await model.addRule(
            RuleDraft(merchantPattern: "Whole Foods", transactionType: .expense, category: "Groceries", tagIds: [tag, tag]))
        else { return XCTFail("rule") }

        let ruled = model.intentDefaultCategory(type: .expense, description: "Whole Foods Market", amount: 30)
        XCTAssertEqual(ruled.category, "Groceries")
        XCTAssertEqual(ruled.ruleTagIds, [tag], "each rule tag once")

        let plain = model.intentDefaultCategory(type: .expense, description: "Bus", amount: 3)
        XCTAssertEqual(plain.category, model.categories(for: .expense).first?.name)
        XCTAssertNil(plain.ruleTagIds)
        let income = model.intentDefaultCategory(type: .income, description: "Whole Foods Market", amount: 30)
        XCTAssertEqual(income.category, model.categories(for: .income).first?.name, "an expense rule does not apply")
    }

    // MARK: - Categories (unknown, archived, renamed, wrong type)

    func testCategoryEntitiesFollowARenameAndFailWhenArchivedOrUnknown() async throws {
        let model = await scratch.start()
        let groceries = CategoryEntity(try category(model, "expense-groceries"))
        let travel = CategoryEntity(try category(model, "expense-travel"))
        let unknown = CategoryEntity(
            CategoryInfo.make(
                id: "expense-gone", type: .expense, name: "Gone", iconIdentifier: "cart", colorToken: "green",
                sortOrder: 99, isBuiltIn: false))

        guard case .saved = await model.updateCategory(
            id: "expense-groceries", name: "Food Shop", iconIdentifier: "cart", colorToken: "green")
        else { return XCTFail("rename") }
        guard case .saved = await model.setCategoryArchived(id: "expense-travel", true) else { return XCTFail("archive") }

        let session = try await IntentRuntime.start(model, for: .write)
        XCTAssertEqual(try groceries.resolve(in: session).name, "Food Shop", "the id follows the rename")
        XCTAssertThrowsError(try travel.resolve(in: session)) { XCTAssertEqual($0 as? BudgieIntentError, .notFound) }
        XCTAssertThrowsError(try unknown.resolve(in: session)) { XCTAssertEqual($0 as? BudgieIntentError, .notFound) }

        // Searching still finds an archived category's past rows; an
        // unknown one is gone.
        XCTAssertEqual(try TransactionIntentSupport.searchName(travel, in: session), "Travel")
        XCTAssertThrowsError(try TransactionIntentSupport.searchName(unknown, in: session))

        // Pickers list active categories only, expenses first.
        let listed = CategoryQuery.listed(model, type: nil)
        XCTAssertFalse(listed.contains { $0.id == "expense-travel" })
        XCTAssertEqual(listed.first?.type, .expense)
        XCTAssertEqual(listed.last?.type, .income)
        XCTAssertEqual(CategoryQuery.named("  food SHOP ", type: .expense, in: model)?.id, "expense-groceries")
        XCTAssertNil(CategoryQuery.named("Food Shop", type: .income, in: model))
    }

    func testACategoryOfTheOtherTypeIsRefused() async throws {
        let model = await scratch.start()
        let salary = try category(model, "income-salary")
        XCTAssertThrowsError(try TransactionIntentSupport.requireType(.expense, of: salary)) {
            XCTAssertEqual($0 as? BudgieIntentError, .rejected("Salary is an income category. Choose an expense category, or leave Category empty."))
        }
        XCTAssertNoThrow(try TransactionIntentSupport.requireType(.income, of: salary))
    }

    func testNameSearchPutsExactMatchesFirst() {
        let names = ["Gifts for kids", "Gift", "Groceries", "gift"]
        XCTAssertEqual(NameMatch.rank(" GIFT ", names, name: { $0 }), ["Gift", "gift", "Gifts for kids"])
        XCTAssertEqual(NameMatch.rank("  ", names, name: { $0 }), names, "blank keeps all")
        XCTAssertEqual(NameMatch.rank("zzz", names, name: { $0 }), [])
    }

    // MARK: - Open the add form

    func testAddFormIntentQueuesTheValidatedPrefill() async throws {
        let model = await scratch.start()
        let groceries = CategoryEntity(try category(model, "expense-groceries"))
        let date = day(model, 2026, 11, 3).date.addingTimeInterval(15 * 3600)
        try await OpenAddForm.open(
            .expense, amount: 12.5, description: "  Coffee  ", category: groceries, date: date, model: model)
        XCTAssertEqual(
            model.pendingAdd,
            .expense(
                AddPrefill(amount: 12.5, description: "Coffee", category: "Groceries", date: day(model, 2026, 11, 3))),
            "trimmed text, the category's name, the local day at midnight")
    }

    func testAddFormIntentRefusesBadInputAndQueuesNothing() async throws {
        let model = await scratch.start()
        let salary = CategoryEntity(try category(model, "income-salary"))
        await assertThrows(.rejected("Amount must be greater than 0")) {
            try await OpenAddForm.open(.expense, amount: 0, description: nil, category: nil, date: nil, model: model)
        }
        await assertThrows(.rejected("Please enter a valid number")) {
            try await OpenAddForm.open(.expense, amount: .nan, description: nil, category: nil, date: nil, model: model)
        }
        await assertThrows(.rejected("Salary is an income category. Choose an expense category, or leave Category empty.")) {
            try await OpenAddForm.open(.expense, amount: nil, description: nil, category: salary, date: nil, model: model)
        }
        XCTAssertNil(model.pendingAdd)
    }

    /// With nothing to resolve, the intent only queues the route, as the
    /// quick action does: the model is not started for it.
    func testAPlainAddFormIntentQueuesWithoutStartingTheModel() async throws {
        let model = scratch.makeModel()
        try await OpenAddForm.open(.income, amount: nil, description: "   ", category: nil, date: nil, model: model)
        XCTAssertEqual(model.pendingAdd, .income(nil))
        XCTAssertNotEqual(model.phase, .ready)
    }

    // MARK: - Find (filters and limit)

    private func seedLedger(_ model: AppModel) async throws -> String {
        guard case .saved = await model.addTag(name: "Work") else { throw XCTSkip("tag not saved") }
        let work = try XCTUnwrap(model.tags.first { $0.name == "Work" }).id
        await add(model, .income, "Salary", 2000, "Salary", day(model, 2026, 10, 1))
        await add(model, .expense, "Coffee", 4.5, "Eating Out", day(model, 2026, 10, 3))
        await add(model, .expense, "Groceries run", 62, "Groceries", day(model, 2026, 10, 10), tags: [work])
        await add(model, .expense, "Coffee beans", 18, "Groceries", day(model, 2026, 11, 2))
        await add(model, .expense, "Taxi", 25, "Transportation", day(model, 2026, 11, 5), tags: [work])
        try await settleLedger(model)
        return work
    }

    func testFindAppliesEveryFilterNewestFirst() async throws {
        let model = await scratch.start()
        let work = try await seedLedger(model)
        let session = try await IntentRuntime.start(model, for: .transactionData)
        func titles(_ configure: (inout TransactionSearch) -> Void) async -> [String] {
            var search = TransactionSearch()
            configure(&search)
            return await TransactionQuery.find(search, in: session).map(\.title)
        }

        expectEqual(await titles { _ in }, ["Taxi", "Coffee beans", "Groceries run", "Coffee", "Salary"])
        expectEqual(await titles { $0.type = .income }, ["Salary"])
        expectEqual(await titles { $0.month = self.day(model, 2026, 10, 20).date }, ["Groceries run", "Coffee", "Salary"])
        expectEqual(await titles { $0.category = "groceries" }, ["Coffee beans", "Groceries run"], "case-insensitive")
        expectEqual(await titles { $0.descriptionContains = "COFFEE" }, ["Coffee beans", "Coffee"])
        expectEqual(await titles { $0.tagIds = [work] }, ["Taxi", "Groceries run"])
        expectEqual(await titles { $0.minAmount = 18; $0.maxAmount = 25 }, ["Taxi", "Coffee beans"], "inclusive bounds")
        expectEqual(
            await titles { $0.from = self.day(model, 2026, 10, 3).date; $0.to = self.day(model, 2026, 11, 2).date },
            ["Coffee beans", "Groceries run", "Coffee"], "inclusive days")
        expectEqual(
            await titles { $0.type = .expense; $0.tagIds = [work]; $0.month = self.day(model, 2026, 11, 1).date }, ["Taxi"])
        expectEqual(await titles { $0.descriptionContains = "nothing like this" }, [])
    }

    func testFindHonoursTheLimitAndTheSortOrder() async throws {
        let model = await scratch.start()
        _ = try await seedLedger(model)
        let session = try await IntentRuntime.start(model, for: .transactionData)
        var search = TransactionSearch()
        search.limit = 2
        expectEqual(await TransactionQuery.find(search, in: session).map(\.title), ["Taxi", "Coffee beans"])
        search.newestFirst = false
        expectEqual(await TransactionQuery.find(search, in: session).map(\.title), ["Salary", "Coffee"])

        XCTAssertEqual(TransactionQuery.clampedLimit(nil), 20)
        XCTAssertEqual(TransactionQuery.clampedLimit(0), 1)
        XCTAssertEqual(TransactionQuery.clampedLimit(-5), 1)
        XCTAssertEqual(TransactionQuery.clampedLimit(500), 200)

        // Shortcuts' "Find Transactions where ... any of": OR.
        let any = await TransactionQuery.find(
            in: session, criteria: [.descriptionContains("taxi"), .type(.income)], matchAll: false, newestFirst: true,
            limit: nil)
        XCTAssertEqual(any.map(\.title), ["Taxi", "Salary"])
        let between = await TransactionQuery.find(
            in: session, criteria: [.amountBetween(30, 5)], matchAll: true, newestFirst: true, limit: nil)
        XCTAssertEqual(between.map(\.title), ["Taxi", "Coffee beans"], "either order")
    }

    // MARK: - Edit and delete

    /// Fields left empty pass the stored values, so the record's raw JSON
    /// keeps them byte for byte (rule "Numbers").
    func testAnEditThatLeavesFieldsEmptyKeepsTheStoredValues() async throws {
        let model = await scratch.start()
        let added = await model.addTransactionReturningRecord(
            type: .expense, description: "Coffee", amount: 0.1 + 0.2, category: "Eating Out", date: day(model, 2026, 11, 3),
            tagIds: ["t1"])
        let record = try XCTUnwrap(added.record)

        // What EditTransactionIntent builds with every optional left nil.
        let edit = TransactionRecord.Edit(
            type: record.type, description: IntentRuntime.trimmed(nil) ?? record.description, amount: record.amount,
            category: model.intentCategoryAfterTypeChange(record, to: record.type), date: record.date, tagIds: nil)
        expectEqual(await model.updateTransaction(id: record.id, edit), .saved)

        let updated = try XCTUnwrap(model.transactionRecord(id: record.id))
        for key in ["type", "description", "amount", "category", "date", "tagIds", "id"] {
            XCTAssertEqual(updated.raw[key], record.raw[key], key)
        }
        XCTAssertEqual(updated.amount, 0.1 + 0.2)
    }

    /// Only the type changes: the category follows the edit form's toggle.
    func testATypeChangeMovesTheCategoryAsTheFormDoes() async throws {
        let model = await scratch.start()
        let gift = try unwrap(
            await model.addTransactionReturningRecord(
                type: .expense, description: "Present", amount: 20, category: "Gift", date: model.now, tagIds: []
            ).record)
        XCTAssertEqual(model.intentCategoryAfterTypeChange(gift, to: .expense), "Gift")
        XCTAssertEqual(model.intentCategoryAfterTypeChange(gift, to: .income), "Gift", "income lists Gift too")
        let food = try unwrap(
            await model.addTransactionReturningRecord(
                type: .expense, description: "Bread", amount: 3, category: "Groceries", date: model.now, tagIds: []
            ).record)
        XCTAssertEqual(model.intentCategoryAfterTypeChange(food, to: .income), model.categories(for: .income).first?.name)
    }

    func testADeletedTransactionIsNotFound() async throws {
        let model = await scratch.start()
        let record = try unwrap(
            await model.addTransactionReturningRecord(
                type: .expense, description: "Taxi", amount: 25, category: "Transportation", date: model.now, tagIds: []
            ).record)
        try await settleLedger(model)
        var session = try await IntentRuntime.start(model, for: .transactionData)
        let entity = try unwrap(await TransactionQuery.entities(ids: [record.id, "missing"], in: session).first)
        expectEqual(await TransactionQuery.entities(ids: [record.id, "missing"], in: session).count, 1, "missing ids dropped")
        XCTAssertEqual(try entity.resolve(in: session).id, record.id)

        let revision = model.ledgerRevision
        expectEqual(await model.deleteTransaction(id: record.id), .saved)
        expectEqual(await model.deleteTransaction(id: record.id), .rejected, "a second delete finds nothing")
        try await settleLedger(model, after: revision)
        session = try await IntentRuntime.start(model, for: .transactionData)
        XCTAssertNil(model.transactionRecord(id: record.id))
        XCTAssertThrowsError(try entity.resolve(in: session)) { XCTAssertEqual($0 as? BudgieIntentError, .notFound) }
        expect(await TransactionQuery.entities(ids: [record.id], in: session).isEmpty)
        XCTAssertThrowsError(try IntentRuntime.requireSaved(AppModel.SaveOutcome.rejected, rejection: nil)) {
            XCTAssertEqual($0 as? BudgieIntentError, .notFound)
        }
    }

    func testTheDeleteConfirmationNamesTheRows() async throws {
        let model = await scratch.start()
        var records: [TransactionRecord] = []
        for name in ["A", "B", "C", "D", "E"] {
            records.append(
                try unwrap(
                    await model.addTransactionReturningRecord(
                        type: .expense, description: name, amount: 1, category: "General", date: day(model, 2026, 11, 28),
                        tagIds: []
                    ).record))
        }
        let session = try await IntentRuntime.start(model, for: .transactionData)
        XCTAssertEqual(
            TransactionIntentSupport.deleteSummary([records[0]], session: session),
            "Delete A, \(real(model, 1)), \(DartDateFormat.MMMd(day(model, 2026, 11, 28)))?")
        XCTAssertEqual(
            TransactionIntentSupport.deleteSummary(records, session: session), "Delete 5 transactions: A, B, C and 2 more?")
    }

    /// The form's date range: January 1, 2000 through today, widened to an
    /// edited row's stored day when it already lies outside.
    func testTransactionDaysStayInTheFormsRange() async throws {
        let model = await scratch.start()
        let now = model.now.fields
        let today = day(model, now.year, now.month, now.day)
        let floor = day(model, 2000, 1, 1)
        let tomorrow = day(model, now.year, now.month, now.day + 1)
        let earlier = day(model, 1999, 12, 31)
        XCTAssertNil(try TransactionIntentSupport.validDay(nil, model: model))
        XCTAssertEqual(try TransactionIntentSupport.validDay(floor, model: model), floor)
        XCTAssertEqual(try TransactionIntentSupport.validDay(today, model: model), today)
        let copy = "Choose a date between \(DartDateFormat.yMMMd(floor)) and today."
        for bad in [earlier, tomorrow] {
            XCTAssertThrowsError(try TransactionIntentSupport.validDay(bad, model: model)) {
                XCTAssertEqual($0 as? BudgieIntentError, .rejected(copy))
            }
        }
        // An edit may keep (or move within) a stored day outside the range.
        XCTAssertEqual(try TransactionIntentSupport.validDay(earlier, stored: earlier, model: model), earlier)
        XCTAssertEqual(try TransactionIntentSupport.validDay(tomorrow, stored: tomorrow, model: model), tomorrow)
        XCTAssertThrowsError(try TransactionIntentSupport.validDay(tomorrow, stored: earlier, model: model))
    }

    /// The ledger the reads use catches up with a row logged a moment ago.
    func testReadsSeeARowLoggedJustBefore() async throws {
        let model = await scratch.start()
        await add(model, .expense, "Lunch", 9, "Eating Out", model.now)
        let ledger = await model.intentLedger()
        XCTAssertEqual(ledger.newestFirst.count, model.data?.transactions.count)
        XCTAssertNotNil(model.intentSafeToSpend())
        XCTAssertNil(scratch.makeModel().intentSafeToSpend(), "no data, no number")
    }

    // MARK: - Goals and accounts

    func testAGoalFollowsARenameAndIsNotFoundOnceDeleted() async throws {
        let model = await scratch.start()
        let target = model.calendar.date(model.now.fields.year + 1, 1, 1)
        expectEqual(await model.addSavingsGoal(name: "Holiday", targetAmount: 1000, targetDate: target), .saved)
        let goal = try XCTUnwrap(model.data?.savingsGoals.last)
        let entity = GoalEntity(goal)
        expectEqual(
            await model.updateSavingsGoal(
                id: goal.id,
                SavingsGoalRecord.Edit(name: "Trip", targetAmount: 1000, currentAmount: 0, targetDate: goal.targetDate)),
            .saved)

        var session = try await IntentRuntime.start(model, for: .write)
        XCTAssertEqual(try entity.resolve(in: session).name, "Trip", "the id follows the rename")
        XCTAssertEqual(try GoalIntentSupport.allocationAmount(50, to: goal), 50)
        for bad in [0.0, -5, .nan, .infinity] {
            XCTAssertThrowsError(try GoalIntentSupport.allocationAmount(bad, to: goal)) {
                XCTAssertEqual($0 as? BudgieIntentError, .rejected("Enter an amount greater than 0"))
            }
        }

        expectEqual(await model.deleteSavingsGoal(id: goal.id), .saved)
        session = try await IntentRuntime.start(model, for: .write)
        XCTAssertThrowsError(try entity.resolve(in: session)) { XCTAssertEqual($0 as? BudgieIntentError, .notFound) }
        expectEqual(await model.allocateToSavingsGoal(id: goal.id, amount: 5), .rejected)
    }

    /// Q1: a goal returned with App Lock on does not say "Completed".
    func testAMaskedGoalEntityLeavesOutCompletion() async throws {
        let model = await scratch.start()
        let target = model.calendar.date(model.now.fields.year + 1, 1, 1)
        expectEqual(await model.addSavingsGoal(name: "Bike", targetAmount: 10, targetDate: target), .saved)
        let goal = try unwrap(model.data?.savingsGoals.last)
        expectEqual(await model.allocateToSavingsGoal(id: goal.id, amount: 10), .saved)
        let completed = try unwrap(model.savingsGoals.first { $0.id == goal.id })
        XCTAssertTrue(GoalEntity(completed).isCompleted)
        XCTAssertFalse(GoalEntity(completed, hidesCompletion: true).isCompleted)
        XCTAssertEqual(GoalEntity(completed, hidesCompletion: true).id, goal.id)
    }

    func testGoalTargetDatesFollowTheForm() async throws {
        let model = await scratch.start()
        let session = try await IntentRuntime.start(model, for: .write)
        let today = session.now.fields
        XCTAssertEqual(
            try GoalIntentSupport.targetDate(nil, in: session), model.calendar.date(today.year, today.month + 6, today.day),
            "six months on, the form's default")
        let inRange = model.calendar.date(today.year + 2, 3, 4)
        XCTAssertEqual(try GoalIntentSupport.targetDate(inRange, in: session), inRange)
        XCTAssertThrowsError(try GoalIntentSupport.targetDate(model.calendar.date(today.year - 2, 6, 1), in: session))
        XCTAssertThrowsError(try GoalIntentSupport.targetDate(model.calendar.date(today.year + 21, 1, 1), in: session))
    }

    func testAccountBalancesTakeThisMonthOrAnEarlierOne() async throws {
        let model = await scratch.start()
        expect(await model.addNetWorthEntry(name: "Savings", type: .asset, amount: 100))
        let entry = try XCTUnwrap(model.data?.netWorthEntries.first)
        let session = try await IntentRuntime.start(model, for: .write)
        XCTAssertEqual(try AccountEntity(entry).resolve(in: session).name, "Savings")

        let thisMonth = model.calendar.month(of: session.now)
        XCTAssertEqual(session.month(nil), thisMonth)
        XCTAssertEqual(try UpdateAccountBalanceIntent.balanceMonth(thisMonth, in: session), thisMonth)
        let f = thisMonth.fields
        XCTAssertThrowsError(try UpdateAccountBalanceIntent.balanceMonth(model.calendar.date(f.year, f.month + 1), in: session))
        XCTAssertThrowsError(try UpdateAccountBalanceIntent.balanceMonth(model.calendar.date(1969, 12), in: session))

        expect(await model.deleteNetWorthEntry(id: entry.id))
        XCTAssertThrowsError(try AccountEntity(entry).resolve(in: session)) {
            XCTAssertEqual($0 as? BudgieIntentError, .notFound)
        }
    }

    // MARK: - Hide balances intents and the Focus filter

    func testTheFocusFilterPutsTheUsersOwnSettingBack() async throws {
        let model = await scratch.start()
        var hidden: Bool { model.data?.appSettings.hideBalances ?? false }

        // Off, a Focus hides, the Focus ends: off again.
        expect(await model.applyFocusHideBalances(true))
        XCTAssertTrue(hidden)
        XCTAssertTrue(model.hideBalancesSetByFocus)
        expect(await model.applyFocusHideBalances(false))
        XCTAssertFalse(hidden)
        XCTAssertFalse(model.hideBalancesSetByFocus)

        // The user's own "on" survives a Focus starting and ending.
        expect(await model.setHideBalancesByUser(true))
        expect(await model.applyFocusHideBalances(true))
        XCTAssertFalse(model.hideBalancesSetByFocus)
        expect(await model.applyFocusHideBalances(false))
        XCTAssertTrue(hidden)

        // A value set from Shortcuts during a Focus is the user's.
        expect(await model.setHideBalancesByUser(false))
        expect(await model.applyFocusHideBalances(true))
        expect(await model.setHideBalancesByUser(true))
        expect(await model.applyFocusHideBalances(false))
        XCTAssertTrue(hidden, "the Focus no longer owns it")
    }

    // MARK: - App Shortcuts (section 6)

    func testAppShortcutsStayWithinTheSystemLimit() {
        XCTAssertLessThanOrEqual(BudgieShortcuts.appShortcuts.count, 10)
        XCTAssertEqual(BudgieShortcuts.appShortcuts.count, 9)
    }

    /// The phrase parameters are refreshed when goal or account names
    /// change, not for every change of the data.
    func testShortcutParametersChangeOnlyWithGoalsAndAccounts() async throws {
        let model = await scratch.start()
        let before = ShortcutParameterRefresh.Signature(model)
        await add(model, .expense, "Lunch", 9, "Eating Out", model.now)
        XCTAssertEqual(ShortcutParameterRefresh.Signature(model), before, "a transaction changes no phrase")
        expect(await model.addNetWorthEntry(name: "Savings", type: .asset, amount: 100))
        let withAccount = ShortcutParameterRefresh.Signature(model)
        XCTAssertNotEqual(withAccount, before)
        let entry = try XCTUnwrap(model.data?.netWorthEntries.first)
        expect(await model.updateNetWorthEntry(id: entry.id, name: entry.name, type: entry.type, amount: 250))
        XCTAssertEqual(ShortcutParameterRefresh.Signature(model), withAccount, "a balance changes no phrase")
        let target = model.calendar.date(model.now.fields.year + 1, 1, 1)
        expectEqual(await model.addSavingsGoal(name: "Holiday", targetAmount: 100, targetDate: target), .saved)
        XCTAssertNotEqual(ShortcutParameterRefresh.Signature(model), withAccount)
    }
}
