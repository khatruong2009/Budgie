import Foundation

/// The one way a Foundation `Date` from outside the app (an App Intent's
/// date parameter, APP_INTENTS_PLAN 3.3) becomes a stored value: the
/// instant is read in this calendar's zone exactly as Dart's
/// `DateTime.fromMicrosecondsSinceEpoch` would, then only its local fields
/// are used. No `Date` arithmetic, so a DST change (a skipped or repeated
/// hour, at midnight in Santiago and Beirut) cannot move the day.
extension DartCalendar {
    /// `DateTime(d.year, d.month, d.day)` of the local day `date` falls in:
    /// what the transaction form stores for a picked day.
    public func day(containing date: Date) -> DartDateTime {
        startOfDay(now(date))
    }

    /// `DateTime(d.year, d.month)` of the local month `date` falls in: the
    /// value month-based reads (`LedgerIndex.summary(forMonth:)`) take.
    public func month(containing date: Date) -> DartDateTime {
        month(of: now(date))
    }

    /// `LedgerRow.dayKey` (`year * 10000 + month * 100 + day`) of the local
    /// day `date` falls in, for comparing against ledger rows.
    public func dayKey(containing date: Date) -> Int {
        let f = now(date).fields
        return f.year * 10000 + f.month * 100 + f.day
    }
}
