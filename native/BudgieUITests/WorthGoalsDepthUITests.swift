import XCTest

/// The Worth tab past its lifecycle test: the Assets / Liabilities toggle
/// and the add button opening the active side's editor, a balance saved in
/// a past month through the editor's month grid, the month chip strip, the
/// Max growth range, and the account history (stat cards, the timeline
/// count, deleting one balance update behind its confirmation).
///
/// Regression group: sim B (Backup + CSVImport first, then Categories,
/// Goals, Home, RouteOverPresentation, TagsRules, Worth, this class). Like
/// WorthUITests it needs no accounts at the start, and leaves none: every
/// account carries a per-run suffix and `tearDown` relaunches and deletes
/// whatever the test left. Ledger rows on the simulator do not matter.
@MainActor
final class WorthGoalsDepthUITests: XCTestCase {
    let app = XCUIApplication()
    private let suffix = String(Int.random(in: 1000...9999))
    private var cleanUp: (() -> Void)?

    override func setUp() async throws {
        continueAfterFailure = false
        app.budgie()
    }

    override func tearDown() async throws {
        if let cleanUp {
            self.cleanUp = nil
            // From a known state: a failure may have left a dialog open.
            app.terminate()
            app.budgie()
            cleanUp()
        }
        try await super.tearDown()
    }

    // MARK: - Worth helpers

    private func openWorth() {
        app.goToTabRoot("Worth", marker: "worth.add")
    }

    private func account(_ name: String) -> XCUIElement { app.element("worth.account.\(name)") }

    /// Opens a row's context menu and picks `item` ("View History",
    /// "Delete Account").
    private func choose(_ item: String, on row: XCUIElement) {
        app.revealAboveTabBar(row)
        row.press(forDuration: 1.0)
        let action = app.buttons[item]
        XCTAssertTrue(action.waitForExistence(timeout: 5), "\(item) in the context menu")
        action.tap()
    }

    /// The editor, opened by the empty state's add button or the FAB.
    private func fillAccount(name: String, balanceLabel: String, balance: String) {
        let editor = app.element("worth.editor")
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "the account editor")
        app.textFields["Account name"].enterText(name)
        app.textFields[balanceLabel].enterText(balance)
    }

    /// Picks `monthsAgo` months back in the editor's month grid.
    private func pickEditorMonth(monthsAgo: Int) {
        let editor = app.element("worth.editor")
        app.buttons["worth.editor.month"].tapSettled()
        let month = Calendar.current.date(byAdding: .month, value: -monthsAgo, to: Date()) ?? Date()
        if Calendar.current.component(.year, from: month) != Calendar.current.component(.year, from: Date()) {
            editor.buttons["Previous year"].tapSettled()
        }
        let name = monthName("LLLL yyyy", monthsAgo: monthsAgo)
        let cell = editor.buttons[name]
        XCTAssertTrue(cell.waitForExistence(timeout: 5), "the month grid offers \(name)")
        cell.tapSettled()
        XCTAssertTrue(cell.waitForNonExistence(timeout: 5), "the grid closed after a pick")
    }

    /// Deletes this run's accounts from both tabs, through the context menu.
    private func deleteAccounts() {
        openWorth()
        for toggle in ["worth.toggle.assets", "worth.toggle.liabilities"] {
            guard app.buttons[toggle].waitForExistence(timeout: 2) else { return }
            app.revealAboveTabBar(app.buttons[toggle])
            app.buttons[toggle].tapSettled()
            let row = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier BEGINSWITH 'worth.account.' AND identifier CONTAINS %@", suffix)).firstMatch
            while row.waitForExistence(timeout: 2) {
                choose("Delete Account", on: row)
                let confirm = app.alerts["Delete account?"].buttons["Delete"]
                XCTAssertTrue(confirm.waitForExistence(timeout: 5))
                confirm.tap()
                XCTAssertTrue(confirm.waitForNonExistence(timeout: 5))
            }
        }
    }

    // MARK: - Worth tests

    /// The Assets / Liabilities toggle, the add button opening the editor on
    /// the active side, and the totals.
    func testLiabilitiesToggleAndTheEditorFollowsIt() throws {
        let asset = "WGD Asset \(suffix)"
        let loan = "WGD Loan \(suffix)"
        app.showDollarAmounts()
        openWorth()
        cleanUp = { self.deleteAccounts() }
        XCTAssertTrue(app.staticTexts["No net worth accounts yet"].waitForExistence(timeout: 10), "no accounts to start from")

        // An asset from the empty state.
        app.buttons["worth.add"].tapSettled()
        fillAccount(name: asset, balanceLabel: "Asset balance", balance: "1000")
        app.buttons["worth.editor.save"].tapSettled()
        XCTAssertTrue(account(asset).waitForExistence(timeout: 10))
        XCTAssertTrue(app.buttons["worth.toggle.assets"].isSelected, "Assets is the first tab")
        XCTAssertFalse(app.buttons["worth.toggle.liabilities"].isSelected)

        // Liabilities: none yet; the add button opens the editor on Liability.
        app.revealAboveTabBar(app.buttons["worth.toggle.liabilities"])
        app.buttons["worth.toggle.liabilities"].tapSettled()
        XCTAssertTrue(app.buttons["worth.toggle.liabilities"].waitUntil("isSelected == true"))
        XCTAssertTrue(app.element("worth.accounts.empty").waitForExistence(timeout: 5), "no liabilities yet")
        XCTAssertFalse(account(asset).exists, "the asset is not on the Liabilities tab")
        app.buttons["worth.add"].tapSettled()
        XCTAssertTrue(app.element("worth.editor").waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["worth.editor.liability"].isSelected, "the editor opens on Liability")
        XCTAssertFalse(app.buttons["worth.editor.asset"].isSelected)
        XCTAssertTrue(app.textFields["Liability balance"].exists)
        fillAccount(name: loan, balanceLabel: "Liability balance", balance: "250")
        app.buttons["worth.editor.save"].tapSettled()
        XCTAssertTrue(account(loan).waitForExistence(timeout: 10), "the liability row")
        XCTAssertEqual(account(loan).label, "\(loan), $250.00")
        XCTAssertFalse(app.element("worth.accounts.empty").exists)

        // Totals: assets minus liabilities.
        XCTAssertEqual(app.element("worth.split").label, "Assets $1,000, liabilities $250")
        XCTAssertEqual(app.element("worth.hero").label, "Net worth $750.00")
    }

    /// A balance saved in a past month through the month grid, the month
    /// chip strip, a second balance in another month, the growth range, the
    /// history page's stat cards and timeline, deleting one update, and
    /// deleting the account from its history page.
    func testPastMonthBalanceMonthStripAndHistory() throws {
        let name = "WGD Fund \(suffix)"
        app.showDollarAmounts()
        openWorth()
        cleanUp = { self.deleteAccounts() }
        XCTAssertTrue(app.staticTexts["No net worth accounts yet"].waitForExistence(timeout: 10), "no accounts to start from")

        // 500 in a month three months back, chosen in the editor's grid.
        app.buttons["worth.add"].tapSettled()
        fillAccount(name: name, balanceLabel: "Asset balance", balance: "500")
        pickEditorMonth(monthsAgo: 3)
        XCTAssertTrue(app.staticTexts[monthName("LLLL yyyy", monthsAgo: 3)].exists, "the editor banner names the month")
        app.buttons["worth.editor.save"].tapSettled()
        XCTAssertTrue(account(name).waitForExistence(timeout: 10))
        XCTAssertEqual(account(name).label, "\(name), $500.00", "the balance carries forward to this month")

        // The month strip has this month and that month; this month is selected.
        let now = app.buttons[monthName("LLLL yyyy", monthsAgo: 0)]
        let past = app.buttons[monthName("LLLL yyyy", monthsAgo: 3)]
        XCTAssertTrue(now.waitForExistence(timeout: 5), "a chip for this month")
        XCTAssertTrue(past.exists, "a chip for the past month")
        XCTAssertTrue(now.isSelected)
        past.tapSettled()
        XCTAssertTrue(past.waitUntil("isSelected == true"), "the past month is selected")
        XCTAssertFalse(now.isSelected)
        XCTAssertTrue(
            app.staticTexts["TOTAL \u{00B7} \(monthName("LLLL yyyy", monthsAgo: 3).uppercased())"].waitForExistence(timeout: 5),
            "the hero names the month")
        XCTAssertEqual(app.element("worth.hero").label, "Net worth $500.00")

        // A second balance, in this month: edit the row from this month's chip.
        now.tapSettled()
        XCTAssertTrue(now.waitUntil("isSelected == true"))
        app.revealAboveTabBar(account(name))
        account(name).tapSettled()
        XCTAssertTrue(app.element("worth.editor").waitForExistence(timeout: 5))
        let balance = app.textFields["Asset balance"]
        XCTAssertEqual(balance.value as? String, "500")
        balance.tapSettled()
        balance.clearText()
        balance.typeSettled("800")
        app.buttons["worth.editor.save"].tapSettled()
        XCTAssertTrue(app.element("worth.editor").waitForNonExistence(timeout: 10))
        XCTAssertTrue(account(name).waitForLabel("\(name), $800.00"), "this month's balance: \(account(name).label)")

        // The growth card follows its range pills.
        let all = app.buttons["Max"]
        for _ in 0..<4 where !(all.exists && all.isHittable) { app.swipeUp() }
        all.tapSettled()
        XCTAssertTrue(all.waitUntil("isSelected == true"))
        XCTAssertTrue(app.labelled(containing: "Max shows up to 24 points").waitForExistence(timeout: 5), "the card follows the range")

        // History: two entries, current / peak / low.
        for _ in 0..<4 where !account(name).isHittable { app.swipeDown() }
        let history = app.buttons["worth.history.open.\(name)"]
        app.revealAboveTabBar(history)
        history.tapSettled()
        let summary = app.element("worth.history.hero")
        XCTAssertTrue(summary.waitForExistence(timeout: 10))
        XCTAssertTrue(summary.label.contains(name), summary.label)
        let count = app.element("worth.history.timeline.count")
        XCTAssertTrue(count.waitForExistence(timeout: 5))
        XCTAssertEqual(count.label, "2 entries")
        XCTAssertTrue(app.element("worth.history.stat.current").label.contains("800"), app.element("worth.history.stat.current").label)
        XCTAssertTrue(app.element("worth.history.stat.peak").label.contains("800"), app.element("worth.history.stat.peak").label)
        XCTAssertTrue(app.element("worth.history.stat.low").label.contains("500"), app.element("worth.history.stat.low").label)

        // Delete one update, confirmed: the newest goes.
        let deletes = app.buttons.matching(identifier: "worth.history.timeline.delete")
        for _ in 0..<4 where !deletes.firstMatch.isHittable { app.swipeUp() }
        XCTAssertEqual(deletes.count, 2)
        deletes.element(boundBy: 0).tapSettled()
        let alert = app.alerts["Delete balance update?"]
        XCTAssertTrue(alert.waitForExistence(timeout: 5))
        alert.buttons["Delete"].tap()
        XCTAssertTrue(count.waitForLabel("1 entry"), "one update left: \(count.label)")
        XCTAssertTrue(app.element("worth.history.stat.current").label.contains("500"), app.element("worth.history.stat.current").label)
        XCTAssertEqual(deletes.count, 1)
        XCTAssertEqual(deletes.firstMatch.label, "Keep at least one balance update", "the last update cannot be deleted")
        XCTAssertFalse(deletes.firstMatch.isEnabled)

        // Delete the account from its history page: it pops to the empty state.
        app.buttons["worth.history.deleteAccount"].tapSettled()
        let confirm = app.alerts["Delete account?"].buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(app.staticTexts["No net worth accounts yet"].waitForExistence(timeout: 10), "back on the empty Worth tab")
    }
}
