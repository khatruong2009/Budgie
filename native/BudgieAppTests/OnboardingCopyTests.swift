import UIKit
import XCTest

@testable import Runner

/// Quick introduction, with the complete disclosure on the voice sheet.
@MainActor
final class OnboardingCopyTests: XCTestCase {
    func testTwoPagesCoverPrivacyFirstEntryAndImport() {
        let pages = OnboardingView.pages
        XCTAssertEqual(pages.map(\.eyebrow), ["WELCOME TO BUDGIE", "START HERE"])
        XCTAssertEqual(pages.map(\.title), ["Your money, made clearer.", "Track what comes and goes."])
        XCTAssertEqual(pages.map(\.body), [
            "Your budget stays on this device. You choose when to export a file or send a voice entry to OpenAI.",
            "Start with an expense or income on Home. Have a CSV or a Budgie backup? You can import it there or in Settings.",
        ])
        for page in pages {
            XCTAssertNotNil(UIImage(systemName: page.symbol), "\(page.symbol) is not a system symbol")
        }
    }
}
