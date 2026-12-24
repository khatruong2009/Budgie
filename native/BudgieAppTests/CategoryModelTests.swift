import BudgieCore
import UIKit
import XCTest

@testable import Runner

@MainActor
final class CategoryModelTests: XCTestCase {
    /// The editor's icons all have an SF Symbol on the iOS 17 floor.
    func testEveryRegisteredIconHasASymbol() {
        for identifier in CategoryCatalog.iconIdentifiers {
            let symbol = CategoryCatalog.symbol(for: identifier)
            XCTAssertNotNil(UIImage(systemName: symbol), "\(identifier) -> \(symbol)")
        }
    }
}
