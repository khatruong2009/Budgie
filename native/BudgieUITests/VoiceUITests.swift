import XCTest

/// Voice entry, end to end in the UI: Home mic (or a `budgetapp://voice-add`
/// link), the recording sheet, THINKING, the prefilled add form, and the
/// sheet's errors. Never the real microphone or the network:
/// every launch points the Debug hooks (Budgie/Debug/VoiceTestHooks.swift)
/// at a few bytes this test writes to its own temporary directory
/// (`BUDGIE_VOICE_AUDIO_FILE`) and, where the OpenAI calls matter, at a
/// canned answer per call (`BUDGIE_VOICE_STUB`; any other URL answers 599).
/// Fresh install, no seeded data; a test that saves a row deletes it again.
@MainActor
final class VoiceUITests: XCTestCase {
    let app = XCUIApplication()
    private var audioURL: URL!
    private var restoreVisibleBalances = false

    static let transcript = "lunch at Chipotle twelve fifty"
    static let generic = "Something went wrong. Try again."

    override func setUp() async throws {
        continueAfterFailure = false
        audioURL = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("voice-uitest-\(UUID().uuidString).m4a")
        try Data([0x00, 0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07]).write(to: audioURL)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: audioURL)
        if restoreVisibleBalances {
            app.budgie()
            app.openSettings()
            let toggle = app.switches["settings.hideBalances"]
            if toggle.value as? String == "1" { toggle.tapSettled() }
            XCTAssertTrue(toggle.waitForValue("0"))
        }
    }

    // MARK: Launch

    /// The model's reply as the assistant message content (a JSON string).
    private func reply(
        type: String = "expense", description: String = "Chipotle lunch", amount: Double = 12.5,
        category: String = "Eating Out", date: String? = nil
    ) -> String {
        var fields: [String: Any] = ["type": type, "description": description, "amount": amount, "category": category]
        if let date { fields["date"] = date }
        let data = try! JSONSerialization.data(withJSONObject: fields, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// A stub plan: each list is consumed in order and its last entry repeats.
    private func plan(
        transcribe: [[String: Any]] = [["text": VoiceUITests.transcript]], chat: [[String: Any]]? = nil
    ) -> String {
        let chat = chat ?? [["content": reply()]]
        let data = try! JSONSerialization.data(withJSONObject: ["transcribe": transcribe, "chat": chat])
        return String(decoding: data, as: UTF8.self)
    }

    /// Launches past the onboarding tour with the audio hook on and the given
    /// stub and extra hooks.
    private func launch(stub: String? = nil, hooks: [String: String] = [:]) {
        app.launchEnvironment["BUDGIE_VOICE_AUDIO_FILE"] = audioURL.path
        app.launchEnvironment["BUDGIE_VOICE_DISCLOSURE_ACCEPTED"] = "1"
        if let stub { app.launchEnvironment["BUDGIE_VOICE_STUB"] = stub }
        for (key, value) in hooks { app.launchEnvironment[key] = value }
        app.budgie()
    }

    // MARK: Helpers

    private var listening: XCUIElement { app.staticTexts["LISTENING"] }
    private var thinking: XCUIElement { app.staticTexts["THINKING"] }
    private var message: XCUIElement { app.staticTexts["voice.message"] }
    private var quoted: XCUIElement { app.staticTexts["voice.transcript"] }

    private func openVoiceFromHome(file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["home.voice"].tapSettled()
        XCTAssertTrue(listening.waitForExistence(timeout: 15), "LISTENING not shown", file: file, line: line)
    }

    private func stop(file: StaticString = #filePath, line: UInt = #line) {
        app.buttons["voice.stop"].tapSettled()
    }

    /// Records, stops and lands on the error the stub produces.
    private func recordExpectingError(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        openVoiceFromHome(file: file, line: line)
        stop(file: file, line: line)
        expectError(text, file: file, line: line)
    }

    private func expectError(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(message.waitForExistence(timeout: 15), "no error shown, wanted \"\(text)\"", file: file, line: line)
        XCTAssertEqual(message.label, text, file: file, line: line)
    }

    private func expectForm(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertTrue(app.staticTexts[title].waitForExistence(timeout: 15), "\(title) form not shown", file: file, line: line)
        XCTAssertTrue(app.textFields["Amount"].waitForExistence(timeout: 5), file: file, line: line)
    }

    /// The form's selected category (the Category row's value).
    private var categoryWheel: String { app.formCategory.value as? String ?? "" }

    // MARK: Disclosure

    /// Nothing records until Continue. Cancel does not count as agreeing;
    /// Continue does, for later sheets and later launches.
    func testDisclosureShowsUntilContinueThenNeverAgain() throws {
        launch(stub: plan(), hooks: ["BUDGIE_VOICE_DISCLOSURE_ACCEPTED": "0"])
        let disclosure = app.staticTexts["voice.disclosure"]
        app.buttons["home.voice"].tapSettled()
        XCTAssertTrue(disclosure.waitForExistence(timeout: 10))
        XCTAssertTrue(disclosure.label.contains("OpenAI"))
        XCTAssertFalse(listening.exists, "recording before the disclosure was accepted")
        app.buttons["voice.cancel"].tapSettled()
        XCTAssertTrue(disclosure.waitForNonExistence(timeout: 5))

        app.buttons["home.voice"].tapSettled()
        XCTAssertTrue(disclosure.waitForExistence(timeout: 10), "Cancel was taken as agreement")
        app.buttons["voice.start"].tapSettled()
        XCTAssertTrue(listening.waitForExistence(timeout: 15))
        app.buttons["voice.discard"].tapSettled()
        XCTAssertTrue(listening.waitForNonExistence(timeout: 5))

        openVoiceFromHome()
        XCTAssertFalse(disclosure.exists)
        app.launchEnvironment.removeValue(forKey: "BUDGIE_VOICE_DISCLOSURE_ACCEPTED")
        app.terminate()
        app.budgie()
        openVoiceFromHome()
        XCTAssertFalse(disclosure.exists, "shown again after a relaunch")
        app.buttons["voice.discard"].tapSettled()
    }

    // MARK: Happy path

    /// Home mic > LISTENING > Stop > THINKING > the prefilled Add Expense
    /// form (no "Make this recurring", cannot be swiped away) > Add > the
    /// row in Recent activity, which the test then deletes.
    func testExpenseFromTheHomeMic() throws {
        launch(stub: plan(transcribe: [["text": Self.transcript, "delayMs": 6000]]))
        openVoiceFromHome()
        XCTAssertTrue(app.staticTexts["voice.countdown"].waitForExistence(timeout: 5), "countdown shown")
        XCTAssertTrue(app.buttons["voice.discard"].exists)
        stop()
        XCTAssertTrue(thinking.waitForExistence(timeout: 5), "THINKING not shown")
        XCTAssertFalse(listening.exists)

        expectForm("Add Expense")
        XCTAssertEqual(app.textFields["Amount"].value as? String, "12.50")
        XCTAssertEqual(app.textFields["Description"].value as? String, "Chipotle lunch")
        XCTAssertEqual(categoryWheel, "Eating Out")
        XCTAssertFalse(app.buttons["Make this recurring"].exists, "a prefilled form offers no recurring")
        XCTAssertFalse(app.staticTexts["Make this recurring"].exists)

        // A swipe down does not dismiss the confirmation.
        app.dragSheetDown(from: app.staticTexts["Add Expense"])
        XCTAssertTrue(app.staticTexts["Add Expense"].exists, "the form was dismissed by a swipe")
        XCTAssertTrue(app.textFields["Amount"].exists)

        app.buttons["form.add"].tapSettled()
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForNonExistence(timeout: 10), "form did not close")
        let row = app.buttons.matching(NSPredicate(format: "label == %@", "Chipotle lunch")).firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "the saved row is in Recent activity")
        XCTAssertTrue((row.value as? String ?? "").contains("Eating Out"), "row value: \(String(describing: row.value))")

        // Leave no data: delete the row from SEE ALL.
        app.buttons["See all transactions"].firstMatch.tapSettled()
        let listed = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Chipotle lunch'")).firstMatch
        XCTAssertTrue(listed.waitForExistence(timeout: 10))
        listed.swipeLeft()
        let confirm = app.alerts["Delete Transaction"].buttons["Delete"]
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(listed.waitForNonExistence(timeout: 5), "the row was deleted")
    }

    // MARK: Draft contents

    /// An income with a spoken date three days back reaches the Add Income
    /// form, whose Cancel closes the whole voice flow back to Home.
    func testIncomeDraftWithASpokenDateThenCancel() throws {
        let past = Calendar.current.date(byAdding: .day, value: -3, to: Date())!
        let iso = DateFormatter()
        iso.locale = Locale(identifier: "en_US_POSIX")
        iso.dateFormat = "yyyy-MM-dd"
        let shown = DateFormatter()
        shown.locale = Locale(identifier: "en_US_POSIX")
        shown.dateFormat = "MMM dd, yyyy"

        let draft = reply(
            type: "income", description: "Voice paycheck", amount: 1500, category: "Salary", date: iso.string(from: past))
        launch(stub: plan(chat: [["content": draft]]))
        openVoiceFromHome()
        stop()
        expectForm("Add Income")
        XCTAssertEqual(app.textFields["Amount"].value as? String, "1500.00")
        XCTAssertEqual(app.textFields["Description"].value as? String, "Voice paycheck")
        XCTAssertEqual(categoryWheel, "Salary")
        let date = app.buttons["Date"]
        XCTAssertTrue(date.waitForExistence(timeout: 5))
        XCTAssertEqual(date.value as? String, shown.string(from: past))
        XCTAssertFalse(app.buttons["Make this recurring"].exists)
        app.buttons["Cancel"].firstMatch.tapSettled()
        XCTAssertTrue(app.staticTexts["Add Income"].waitForNonExistence(timeout: 5), "form did not close")
        XCTAssertTrue(app.buttons["home.voice"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["home.voice"].isHittable, "Home is back in front")
        XCTAssertFalse(app.labelled(containing: "Voice paycheck").exists, "Cancel saved nothing")
    }

    // MARK: Errors

    func testHiddenTranscriptAndDraftNeedSeparateReveals() throws {
        launch(stub: plan(chat: [["status": 500], ["content": reply()]]))
        app.openSettings()
        let hide = app.switches["settings.hideBalances"]
        if hide.value as? String == "0" {
            restoreVisibleBalances = true
            hide.tapSettled()
        }
        XCTAssertTrue(hide.waitForValue("1"))
        app.goToHomeRoot()
        recordExpectingError(Self.generic)
        let toggle = app.buttons["voice.toggleTranscript"]
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        XCTAssertFalse(quoted.exists)
        XCTAssertFalse(app.labelled(containing: Self.transcript).exists)
        toggle.tapSettled()
        XCTAssertTrue(quoted.waitForExistence(timeout: 5))
        XCTAssertEqual(quoted.label, "\"\(Self.transcript)\"")
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(toggle.waitForExistence(timeout: 10))
        XCTAssertFalse(quoted.exists)
        app.buttons["voice.tryAgain"].tapSettled()
        let reveal = app.buttons["privacy.reveal"]
        XCTAssertTrue(reveal.waitForExistence(timeout: 10))
        XCTAssertFalse(app.textFields["Amount"].exists)
        reveal.tapSettled()
        expectForm("Add Expense")
        XCTAssertEqual(app.textFields["Amount"].value as? String, "12.50")
        app.buttons["Cancel"].firstMatch.tapSettled()
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForNonExistence(timeout: 5))
    }

    /// Swiping the sheet away leaves Home usable.
    func testNotATransactionQuotesTheTranscript() throws {
        launch(stub: plan(chat: [["content": "{\"error\":\"not a transaction\"}"]]))
        recordExpectingError("That didn't sound like a transaction — try again")
        XCTAssertEqual(quoted.label, "\"\(Self.transcript)\"")
        app.dragSheetDown(from: message)
        XCTAssertTrue(message.waitForNonExistence(timeout: 10), "the sheet did not close")
        XCTAssertTrue(app.buttons["home.voice"].isHittable, "Home is in front")
    }

    // MARK: Background, cap

    func testBackgroundKeepsRecordingLocalUntilDiscard() throws {
        launch(stub: plan())
        openVoiceFromHome()
        XCUIDevice.shared.press(.home)
        app.activate()
        XCTAssertTrue(app.buttons["voice.send"].waitForExistence(timeout: 10))
        XCTAssertFalse(thinking.exists)
        XCTAssertFalse(listening.exists)
        app.buttons["voice.discard"].tapSettled()
        XCTAssertTrue(app.buttons["voice.send"].waitForNonExistence(timeout: 10))
        XCTAssertFalse(app.textFields["Amount"].exists)
        XCTAssertTrue(app.buttons["home.voice"].isHittable)
    }

    func testRecordingCapWaitsForSend() throws {
        launch(stub: plan(), hooks: ["BUDGIE_VOICE_MAX_SECONDS": "2"])
        app.buttons["home.voice"].tapSettled()
        XCTAssertTrue(app.buttons["voice.send"].waitForExistence(timeout: 20))
        XCTAssertFalse(thinking.exists)
        app.buttons["voice.send"].tapSettled()
        expectForm("Add Expense")
        app.buttons["Cancel"].firstMatch.tapSettled()
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForNonExistence(timeout: 5))
    }

    // MARK: Routes

    /// A voice link opens over a sheet the user already has open, as the
    /// other routes do, and closing it leaves that sheet as it was.
    func testVoiceRouteOpensOverAHomeSheet() throws {
        launch(hooks: ["BUDGIE_VOICE_MIC_DENIED": "1"])
        app.buttons["Add transaction"].tapSettled()
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForExistence(timeout: 10))
        app.route("budgetapp://voice-add")
        expectError("Microphone access is off. Enable it in Settings > Budgie.")
        app.buttons["voice.cancel"].tapSettled()
        XCTAssertTrue(message.waitForNonExistence(timeout: 5), "the voice sheet did not close")
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForExistence(timeout: 5), "the add form is still open")
        XCTAssertTrue(app.buttons["Cancel"].firstMatch.isHittable, "the add form is in front again")
        app.buttons["Cancel"].firstMatch.tapSettled()
        XCTAssertTrue(app.staticTexts["Add Expense"].waitForNonExistence(timeout: 5))
    }
}
