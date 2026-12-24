import UIKit
import XCTest

@testable import Runner

/// The introduction pages' SF Symbols: a misspelled name draws nothing.
@MainActor
final class OnboardingCopyTests: XCTestCase {
    func testEveryPageSymbolExists() {
        for page in OnboardingView.pages {
            XCTAssertNotNil(UIImage(systemName: page.symbol), "\(page.symbol) is not a system symbol")
        }
    }
}
