import BudgieCore
import Foundation

/// Values the app and the widget extension must agree on byte for byte: the
/// App Group the app writes and the widget reads, the keys in it, and the
/// month key format. Existing users' home screens and the Flutter-written
/// App Group data depend on every one of these.
enum WidgetShared {
    static let appGroup = "group.com.khatruong.budgetbuddy"

    static let cashFlowKey = "cashFlow"
    static let cashFlowMonthKey = "cashFlowMonth"
    /// Hide balances (D12). Swift-only: Flutter's widget reads just `cashFlow` / `cashFlowMonth`.
    static let hideBalancesKey = "budgieHideBalances"

    /// Optional Swift-only display metadata. Bind it to the two legacy
    /// fields so a partial write or an older writer cannot relabel a value.
    static let formatKey = "budgieCashFlowFormat"

    struct Balance: Equatable, Sendable {
        let text: String
        let isNegative: Bool
        let hidden: Bool
    }

    static func write(amount: Double, month: String, formatter: MoneyFormatter, to defaults: UserDefaults) {
        if formatter.hideBalances { defaults.set(true, forKey: hideBalancesKey) }
        var format: [String: Any] = ["month": month, "amount": amount, "currency": formatter.currencyCode]
        format["locale"] = formatter.locale
        defaults.set(amount, forKey: cashFlowKey)
        defaults.set(month, forKey: cashFlowMonthKey)
        defaults.set(format, forKey: formatKey)
        defaults.set(formatter.hideBalances, forKey: hideBalancesKey)
    }

    /// Timeline entries contain only the ready-to-show string. Never keep
    /// the amount or its sign in a masked entry. An old Flutter cache has
    /// no currency metadata, so show a plain number until the app opens.
    static func balance(in defaults: UserDefaults, month: String) -> Balance? {
        guard let stored = defaults.object(forKey: cashFlowKey) as? Double, stored.isFinite,
              let key = defaults.string(forKey: cashFlowMonthKey) else { return nil }
        if defaults.bool(forKey: hideBalancesKey) {
            return Balance(text: MoneyFormatter(hideBalances: true).format(0), isNegative: false, hidden: true)
        }
        let value = key == month ? stored : 0
        // Preserve a real sub-unit surplus or shortfall. Show whole units
        // otherwise and collapse rounding noise the same way as Home.
        let number = abs(value) < 0.005 ? 0 : value
        let digits = number != 0 && abs(number) < 1 ? 2 : 0
        let text: String
        if let format = defaults.dictionary(forKey: formatKey), format["month"] as? String == key,
           format["amount"] as? Double == stored, let code = format["currency"] as? String, !code.isEmpty {
            let formatter = MoneyFormatter(currencyCode: code, locale: format["locale"] as? String)
            text = formatter.formatSigned(number, decimalDigits: digits)
        } else {
            text = MoneyFormatter().formatNumber(number, decimalDigits: digits)
        }
        return Balance(text: text, isNegative: number < 0, hidden: false)
    }

    /// `yyyy-MM`, matching what the Dart side writes from `DateTime.now()`.
    static let monthKeyFormat = "%04d-%02d"
}
