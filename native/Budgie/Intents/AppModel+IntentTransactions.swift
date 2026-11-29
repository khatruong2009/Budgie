import BudgieCore
import Foundation

// The model helpers the transaction intents need (APP_INTENTS_PLAN 5.2).
// They reuse the add form's rules and the existing mutation path
// (`mutate`), so an intent writes exactly what the form would; nothing
// here is a new way to change the store.

extension AppModel {
    /// What `addTransactionReturningRecord` did: the row it added (nil only
    /// for a refused non-finite amount or no loaded data) and whether the
    /// write was verified. A row with `saved` false is in memory behind the
    /// unsaved banner, as for any failed save.
    struct IntentAddResult {
        var record: TransactionRecord?
        var saved: Bool
    }

    /// `addTransaction`, the same mutation step for step (one row through
    /// `FinancialData.addTransaction`, the ledger rebuild, the awaited write
    /// of the transactions section), but it hands back the new record.
    /// `LogTransactionIntent` returns it as a `TransactionEntity` so a
    /// shortcut can chain "log, then edit"; the ledger is rebuilt off the
    /// main thread and would not have the row yet. `addTransaction` itself
    /// is left as it is for the form.
    func addTransactionReturningRecord(
        type: TransactionType, description: String, amount: Double, category: String, date: DartDateTime, tagIds: [String]
    ) async -> IntentAddResult {
        guard amount.isFinite else { return IntentAddResult(record: nil, saved: false) }
        var added: TransactionRecord?
        let saved = await mutate(
            [Section.transactions],
            { data in
                added = data.addTransaction(
                    type: type, description: description, amount: amount, category: category, date: date, tagIds: tagIds,
                    id: newID(), now: now)
                return true
            },
            after: transactionsChanged)
        return IntentAddResult(record: added, saved: saved)
    }

    /// The category and tags a new transaction gets when the intent names
    /// no category (Q3), as the add form decides them when it opens with a
    /// prefill (`TransactionFormView.applyOpeningRule`, then
    /// `loadCategories`' fallback):
    /// - the first matching rule whose category is active for `type`
    ///   (`gatedSuggestion`), spelled as the picker lists it, with the
    ///   rule's tags each once;
    /// - otherwise the picker's first category for `type` (what the form
    ///   preselects), and no rule tags (nil: the caller keeps its own).
    func intentDefaultCategory(
        type: TransactionType, description: String, amount: Double
    ) -> (category: String, ruleTagIds: [String]?) {
        let picker = categories(for: type)
        if let rule = gatedSuggestion(type: type, description: description, amount: amount) {
            let name = picker.first { DartString.equal($0.name, rule.category) }?.name ?? rule.category
            return (name, TransactionFormView.distinctTagIds(rule.tagIds))
        }
        return (picker.first?.name ?? "", nil)
    }

    /// The category an edit keeps when only its type changes, as the edit
    /// form's type toggle does (`TransactionFormView.typeChanged`): the
    /// stored category on its own type; on the other type, the stored name
    /// if that type's picker lists it (UTF-16 equal), else the picker's
    /// first.
    func intentCategoryAfterTypeChange(_ record: TransactionRecord, to type: TransactionType) -> String {
        guard type != record.type else { return record.category }
        let picker = categories(for: type)
        if picker.contains(where: { DartString.equal($0.name, record.category) }) { return record.category }
        return picker.first?.name ?? ""
    }
}
