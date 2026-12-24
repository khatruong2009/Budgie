import BudgieCore
import XCTest

@testable import Runner

/// The budget limit sheet's rules (above 0, parsed in its own locale, D6) and
/// the amount fields' currency symbol. The parse itself is covered by
/// BudgieCoreTests/AmountParserTests.swift.
final class AmountInputTests: XCTestCase {
    private let english = MoneyFormatter(currencyCode: "USD")
    private let german = MoneyFormatter(currencyCode: "EUR", locale: "de_DE")

    /// The budget limit: an edited field (no stored limit), above 0.
    private func parse(_ text: String, _ formatter: MoneyFormatter) -> Double? {
        BudgetLimitSheet.limit(text: text, prefill: "", currentLimit: nil, formatter: formatter)
    }

    func testLimitRejectsZeroAndParsesInItsOwnFormat() {
        XCTAssertNil(parse("0", english))
        XCTAssertNil(parse("0.00", english))
        XCTAssertEqual(parse("1.500,00", german), 1500, "the sheet parses with its own formatter")
    }

    func testCurrencySymbolFollowsTheFormat() {
        XCTAssertEqual(AmountInput.currencySymbol(english), "$")
        XCTAssertEqual(AmountInput.currencySymbol(german), "\u{20AC}")
        XCTAssertEqual(AmountInput.currencySymbol(MoneyFormatter(currencyCode: "BRL")), "R$")
        XCTAssertEqual(
            AmountInput.currencySymbol(MoneyFormatter(currencyCode: "GBP", hideBalances: true)), "\u{00A3}")
    }

    /// An untouched prefill saves the stored limit exactly; any edit parses.
    func testUnchangedPrefillKeepsTheStoredLimit() {
        func limit(_ text: String, stored: Double?) -> Double? {
            let prefill = stored.map { english.formatNumber($0, decimalDigits: 2) } ?? ""
            return BudgetLimitSheet.limit(text: text, prefill: prefill, currentLimit: stored, formatter: english)
        }
        XCTAssertEqual(english.formatNumber(99.999, decimalDigits: 2), "100.00")
        XCTAssertEqual(limit("100.00", stored: 99.999), 99.999)
        XCTAssertEqual(limit("0.00", stored: 0.001), 0.001, "a tiny stored limit stays saveable")
        XCTAssertEqual(limit("100.0", stored: 99.999), 100, "an edit parses")
        XCTAssertNil(limit("", stored: 99.999))
        XCTAssertNil(limit("", stored: nil))
        XCTAssertEqual(limit("12.5", stored: nil), 12.5)
    }
}
