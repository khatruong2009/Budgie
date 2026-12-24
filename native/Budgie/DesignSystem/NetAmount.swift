import BudgieCore

/// Presentation of a net total at the app's two decimal places. Adding
/// 0.10 and 0.20 then subtracting 0.30 can leave a tiny signed remainder.
/// Use the same zero for the label, colour and status without changing
/// any of the ledger's stored or calculated values.
struct NetAmount {
    let value: Double
    var isDeficit: Bool { value < 0 }

    init(_ net: Double) {
        value = abs(net) < 0.005 ? 0 : net
    }

    func text(_ formatter: MoneyFormatter, plusForPositive: Bool = true) -> String {
        formatter.formatSigned(value, plusForPositive: plusForPositive)
    }
}
