import XCTest

/// Settings > Import from CSV end to end through the system document
/// picker. Each test first restores the staged backup (three transactions)
/// so the counts are known, then imports: a file with two duplicates of
/// those rows, two new rows and a bad row (Cancel, then Import), a file of
/// only duplicates (the neutral message) and a file without the header
/// (Flutter's error, bare).
///
/// Erased simulators only: like BackupUITests, it replaces the app's data
/// and launches with the data guard (it skips over data UI tests did not
/// make). Needs the picker files: after an erase and boot, run
/// `native/scripts/stage_import_fixtures.sh <UDID>`.
@MainActor
final class CSVImportUITests: XCTestCase {
    let app = XCUIApplication()
    private var screen: SettingsDataScreen!

    override func setUp() async throws {
        continueAfterFailure = false
        screen = SettingsDataScreen(app: app)
        try screen.launchOverTestData()
        screen.openSettings()
        screen.restoreFixtureBackup()
        XCTAssertEqual(screen.transactionCount(), 3)
    }

    /// The confirmation shows counts and a redacted row issue. Cancel imports nothing.
    /// Import adds the two new rows with Flutter's success message.
    func testImportSkipsDuplicates() {
        screen.tapRow("settings.importCSV")
        screen.pick("Budgie UITest Import")
        let title = app.element("csvimport.confirm.title")
        XCTAssertTrue(title.waitForExistence(timeout: 15))
        XCTAssertEqual(title.label, "Import 2 transactions?")
        XCTAssertEqual(app.element("csvimport.confirm.message").label, "2 duplicates will be skipped\n1 row could not be read")
        let issues = app.element("csvimport.confirm.issues")
        XCTAssertTrue(issues.label.contains("Row 6"))
        XCTAssertFalse(issues.label.contains("not a date"))
        app.element("csvimport.confirm.cancel").tapSettled()
        XCTAssertTrue(waitUntil(5) { !title.exists })
        XCTAssertEqual(screen.transactionCount(), 3, "Cancel imports nothing")

        screen.tapRow("settings.importCSV")
        screen.pick("Budgie UITest Import")
        app.element("csvimport.confirm.confirm").tapSettled()
        XCTAssertTrue(app.labelled(exactly: "Imported 2 transactions, 2 duplicates skipped").waitForExistence(timeout: 15))
        XCTAssertEqual(screen.transactionCount(), 5)
        app.goToHomeRoot()
        for name in ["UITest Refund", "UITest Coffee"] {
            XCTAssertTrue(app.labelled(containing: name).waitForExistence(timeout: 10), name)
        }
    }

    /// Nothing new: the neutral message and no dialog. No header: the bare
    /// error message.
    func testDuplicatesOnlyAndBadHeader() {
        screen.tapRow("settings.importCSV")
        screen.pick("Budgie UITest Duplicates")
        XCTAssertTrue(app.labelled(exactly: "All transactions in this file already exist").waitForExistence(timeout: 15))
        XCTAssertFalse(app.element("csvimport.confirm.title").exists)

        screen.tapRow("settings.importCSV")
        screen.pick("Budgie UITest Bad Header")
        XCTAssertTrue(app.labelled(exactly: "Could not import: Not a valid transactions CSV export").waitForExistence(timeout: 15))
        XCTAssertEqual(screen.transactionCount(), 3)
    }
}
