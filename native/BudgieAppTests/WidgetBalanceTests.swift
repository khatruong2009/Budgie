import BudgieCore
import XCTest

@testable import Runner

final class WidgetBalanceTests: XCTestCase {
    func testLegacyAndMismatchedMetadataUseNeutralNumbers() throws {
        let suite = "BudgieWidgetTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let month = "2026-12"
        XCTAssertNil(WidgetShared.balance(in: defaults, month: month))
        defaults.set(month, forKey: WidgetShared.cashFlowMonthKey)
        defaults.set(-1234.2, forKey: WidgetShared.cashFlowKey)
        XCTAssertEqual(WidgetShared.balance(in: defaults, month: month)?.text, "-1,234")
        WidgetShared.write(amount: 1234, month: month, formatter: MoneyFormatter(currencyCode: "EUR"), to: defaults)
        defaults.set(2345.0, forKey: WidgetShared.cashFlowKey)
        XCTAssertEqual(WidgetShared.balance(in: defaults, month: month)?.text, "2,345")
    }

    func testSmallBalancesKeepTheirSignWithoutNegativeZero() throws {
        let suite = "BudgieWidgetTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let month = "2026-12"
        for (value, text) in [(-0.12, "-$0.12"), (0.99, "$0.99"), (-0.001, "$0"), (0, "$0")] {
            WidgetShared.write(amount: value, month: month, formatter: MoneyFormatter(), to: defaults)
            let balance = try XCTUnwrap(WidgetShared.balance(in: defaults, month: month))
            XCTAssertEqual(balance.text, text)
            XCTAssertEqual(balance.isNegative, text.hasPrefix("-"))
        }
    }

    func testReformatRolloverAndMaskingOnBothWidgetSurfaces() throws {
        let suite = "BudgieWidgetTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let month = "2026-12"
        for (code, locale) in [("USD", "en_US"), ("EUR", "de_DE"), ("JPY", "ja_JP")] {
            let formatter = MoneyFormatter(currencyCode: code, locale: locale)
            let value = -1234.56
            WidgetShared.write(amount: value, month: month, formatter: formatter, to: defaults)
            XCTAssertEqual(defaults.double(forKey: "cashFlow"), value)
            XCTAssertEqual(defaults.string(forKey: "cashFlowMonth"), month)
            let entry = try XCTUnwrap(WidgetShared.balance(in: defaults, month: month))
            XCTAssertTrue(entry.isNegative)
            XCTAssertEqual(entry.text, formatter.formatSigned(value, decimalDigits: 0))
            let rollover = try XCTUnwrap(WidgetShared.balance(in: defaults, month: "2027-01"))
            XCTAssertEqual(rollover.text, formatter.format(0, decimalDigits: 0))
            XCTAssertFalse(rollover.isNegative)
            defaults.set(true, forKey: "budgieHideBalances")
            let hidden = try XCTUnwrap(WidgetShared.balance(in: defaults, month: month))
            XCTAssertEqual(hidden.text, "••••")
            XCTAssertTrue(hidden.hidden)
            XCTAssertFalse(hidden.isNegative)
        }
    }
}
