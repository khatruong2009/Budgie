import XCTest

/// Settings > Categories end to end: the editor's empty-name error, add a
/// category and pick it in the transaction form's wheel, move up / down,
/// archive and restore behind "Show archived", the Income list, then a
/// rename that reaches an existing transaction's row on Home. Names carry
/// a per-run suffix so a rerun without an erase starts clean.
///
/// The test leaves the store as it found it, failed or not: `tearDown`
/// relaunches the app and runs its `cleanUp` (delete the added expense and
/// archive the added category, which Flutter cannot delete).
@MainActor
final class CategoriesUITests: XCTestCase {
    let app = XCUIApplication()
    private var cleanUp: (() -> Void)?

    override func setUp() async throws {
        continueAfterFailure = false
        app.budgie()
    }

    override func tearDown() async throws {
        if let cleanUp {
            self.cleanUp = nil
            // From a known state: the failure may have left a dialog, a
            // menu or the form open.
            app.terminate()
            app.budgie()
            cleanUp()
        }
        try await super.tearDown()
    }

    // MARK: - Helpers

    private func openCategories() {
        app.openSettingsPage("settings.categories", marker: app.element("categories.list"))
    }

    /// Scrolls the list until the row is on screen; `required` fails the
    /// test when it never shows up.
    @discardableResult
    private func reveal(_ row: XCUIElement, required: Bool = true) -> Bool {
        let list = app.element("categories.list")
        for _ in 0..<10 {
            if row.exists && row.isHittable { return true }
            list.swipeUp()
        }
        if required { XCTAssertTrue(row.isHittable, "\(row) on screen") }
        return row.isHittable
    }

    private func value(of element: XCUIElement) -> String { element.value as? String ?? "" }

    private func menu(_ id: String) -> XCUIElement { app.buttons["categories.row.menu.\(id)"] }
    private func row(_ id: String) -> XCUIElement { app.element("categories.row.\(id)") }

    /// Opens the row's menu and picks `item`.
    private func choose(_ item: String, forRow id: String) {
        reveal(menu(id))
        menu(id).tapSettled()
        app.buttons[item].firstMatch.tapSettled()
    }

    // MARK: - Tests

    func testAddMoveArchiveRenameAndCascade() throws {
        let suffix = String(Int.random(in: 1000...9999))
        let name = "UI Coffee \(suffix)"
        let renamed = "UI Brew \(suffix)"
        let id = "expense-ui-coffee-\(suffix)"
        let description = "UI latte \(suffix)"
        cleanUp = {
            // The expense, if it was added (SEE ALL's swipe to delete).
            self.app.goToHomeRoot()
            self.app.buttons["See all transactions"].firstMatch.tapSettled()
            let expense = self.app.buttons.containing(NSPredicate(format: "label CONTAINS %@", description)).firstMatch
            if expense.waitForExistence(timeout: 5) {
                expense.swipeLeft()
                self.app.alerts["Delete Transaction"].buttons["Delete"].tapSettled()
                XCTAssertTrue(expense.waitForNonExistence(timeout: 10), "expense deleted")
            }
            // The category, if it was added and is active.
            self.openCategories()
            if self.reveal(self.row(id), required: false), self.value(of: self.row(id)) == "" {
                self.choose("Archive", forRow: id)
                XCTAssertTrue(self.row(id).waitForNonExistence(timeout: 5), "category archived")
            }
        }

        openCategories()

        // Add: an empty name keeps the editor open with Flutter's copy; then
        // the name, an icon and a colour. It lands last, no subtitle.
        app.buttons["categories.add"].tapSettled()
        let field = app.textFields["Name"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        app.buttons["categories.editor.submit"].tapSettled()
        XCTAssertTrue(app.labelled(exactly: "Enter a category name").waitForExistence(timeout: 5))
        XCTAssertTrue(field.exists, "editor still open")
        field.enterText(name)
        // Done closes the keyboard, so the whole grid is on screen: XCTest
        // takes the dialog for an interrupting alert, and cancels it, when
        // asked to tap a colour scrolled out of the dialog's visible part.
        field.typeText("\n")
        XCTAssertTrue(app.keyboards.firstMatch.waitForNonExistence(timeout: 5), "Done dismissed the keyboard")
        app.buttons["categories.editor.icon.cart"].tapSettled()
        XCTAssertTrue(app.buttons["categories.editor.icon.cart"].isSelected)
        app.buttons["categories.editor.color.green"].tapSettled()
        XCTAssertTrue(app.buttons["categories.editor.color.green"].isSelected)
        app.buttons["categories.editor.submit"].tapSettled()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10), "editor closed")
        reveal(row(id))
        XCTAssertEqual(row(id).label, name)
        XCTAssertEqual(value(of: row(id)), "")

        // Move up past Loan Payment, then back down.
        let loan = row("expense-loan-payment")
        reveal(row(id))
        XCTAssertGreaterThan(row(id).frame.minY, loan.frame.minY)
        choose("Move up", forRow: id)
        XCTAssertTrue(waitUntil { self.row(id).frame.minY < loan.frame.minY }, "moved up")
        choose("Move down", forRow: id)
        XCTAssertTrue(waitUntil { self.row(id).frame.minY > loan.frame.minY }, "moved down")

        // Archive hides it; Show archived shows it with only Edit / Restore.
        choose("Archive", forRow: id)
        XCTAssertTrue(row(id).waitForNonExistence(timeout: 5), "archived row hidden")
        let showArchived = app.switches["categories.showArchived"]
        showArchived.tapSettled()
        reveal(row(id))
        XCTAssertEqual(value(of: row(id)), "Archived")
        menu(id).tapSettled()
        XCTAssertTrue(app.buttons["Restore"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Edit"].exists)
        XCTAssertFalse(app.buttons["Move up"].exists)
        XCTAssertFalse(app.buttons["Move down"].exists)
        app.buttons["Restore"].tapSettled()
        XCTAssertTrue(waitUntil { self.value(of: self.row(id)) == "" }, "restored")
        showArchived.tapSettled()

        // The Income list starts at the top.
        app.element("categories.type").buttons["Income"].tapSettled()
        XCTAssertTrue(row("income-salary").waitForExistence(timeout: 5))
        XCTAssertTrue(row("income-salary").isHittable, "the Income list starts at the top")

        // The transaction form's category menu offers it; add an expense with it.
        app.goToHomeRoot()
        app.buttons["Add transaction"].tapSettled()
        let amount = app.textFields["Amount"]
        XCTAssertTrue(amount.waitForExistence(timeout: 5))
        amount.typeSettled("4.5")
        app.textFields["Description"].enterText(description)
        app.chooseCategory(name)
        app.buttons["form.add"].tapSettled()
        let transaction = app.labelled(exactly: description)
        XCTAssertTrue(transaction.waitForExistence(timeout: 10))
        XCTAssertTrue(value(of: transaction).contains(name), "row shows \(name)")

        // Rename it: the transaction's row follows (one commit, ledger rebuilt).
        openCategories()
        choose("Edit", forRow: id)
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertEqual(field.value as? String, name)
        field.replaceText(with: renamed)
        let save = app.buttons["categories.editor.submit"]
        XCTAssertEqual(save.label, "Save")
        save.tapSettled()
        XCTAssertTrue(field.waitForNonExistence(timeout: 10))
        reveal(row(id))
        XCTAssertEqual(row(id).label, renamed)
        app.goToHomeRoot()
        XCTAssertTrue(transaction.waitForExistence(timeout: 10))
        XCTAssertTrue(transaction.waitUntil("value CONTAINS %@", [renamed], timeout: 10), "the transaction shows the new name")
    }
}
