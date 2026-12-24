import BudgieCore
import XCTest

@testable import Runner

/// The form's amount validation (`validateForm`, transaction_form.dart:152-165):
/// Dart `double.tryParse`, then `<= 0`; non-finite values are rejected (D6).
@MainActor
final class TransactionFormValidationTests: XCTestCase {
    private let enUS = Locale(identifier: "en_US")

    private func validate(_ text: String, _ locale: Locale? = nil) -> Result<Double, TransactionFormView.AmountError> {
        TransactionFormView.validateAmount(text, locale: locale ?? enUS)
    }

    func testEditsProtectOnlyTheirOwnFieldsAcrossMatchesAndTypeChanges() {
        let rule = CategorizationRuleRecord.make(id: "cafe", RuleDraft(
            merchantPattern: "Cafe", transactionType: .expense, category: "Eating Out", tagIds: ["Work", "Work"]))
        var choices = EntryRuleSelection(type: .expense, category: "General")
        choices.suggest(rule)
        XCTAssertEqual(choices.category, "Eating Out")
        XCTAssertEqual(choices.tags, ["Work"])
        choices.pick("Groceries")
        choices.suggest(rule)
        XCTAssertEqual(choices.category, "Groceries")
        XCTAssertEqual(choices.tags, ["Work"])
        choices.toggle("Work")
        choices.suggest(nil)
        choices.suggest(rule)
        XCTAssertTrue(choices.tags.isEmpty)
        XCTAssertEqual(choices.category, "Groceries")
        XCTAssertTrue(choices.canApply)
        choices.apply()
        XCTAssertTrue(choices.canUndo)
        XCTAssertEqual(choices.tags, ["Work"])
        choices.undo()
        XCTAssertTrue(choices.tags.isEmpty)
        XCTAssertEqual(choices.category, "Groceries")
        choices.changeType(to: .income, fallback: "Salary", keepCategory: false)
        XCTAssertEqual(choices.category, "Salary")
        choices.changeType(to: .expense, fallback: "General", keepCategory: false)
        choices.suggest(rule)
        XCTAssertEqual(choices.category, "Groceries")
        XCTAssertTrue(choices.tags.isEmpty)
    }

    func testSwitchingTypesNeverTransfersTheCategoryUnderAnAppliedRule() {
        let rule = CategorizationRuleRecord.make(id: "gift", RuleDraft(
            merchantPattern: "Bookstore", transactionType: .expense, category: "Gift", tagIds: []))
        var draft = EntryRuleSelection(category: "General")
        draft.pick("Groceries")
        draft.suggest(rule)
        draft.apply()
        XCTAssertEqual(draft.category, "Gift")
        // Gift belongs to both types. Groceries belongs only to expenses.
        draft.changeType(to: .income, fallback: "Salary", keepCategory: true)
        XCTAssertEqual(draft.category, "Gift")
        draft.pick("Investment")
        draft.changeType(to: .expense, fallback: "General", keepCategory: false)
        draft.suggest(rule)
        XCTAssertEqual(draft.category, "Gift", "the applied choice is remembered for expenses")
        draft.changeType(to: .income, fallback: "Salary", keepCategory: true)
        XCTAssertEqual(draft.category, "Investment")
    }

    func testRuleExpiresAndExistingRecordIsProtected() {
        let rule = CategorizationRuleRecord.make(id: "cafe", RuleDraft(
            merchantPattern: "Cafe", transactionType: .expense, maximumAmount: 20, category: "Eating Out", tagIds: ["Work"]))
        var draft = EntryRuleSelection(type: .expense, category: "Other")
        draft.suggest(rule)
        XCTAssertTrue(draft.canUndo)
        draft.suggest(nil)
        XCTAssertEqual(draft.category, "Other")
        XCTAssertTrue(draft.tags.isEmpty)
        var existing = EntryRuleSelection(type: .expense, category: "Travel", tags: ["Holiday"], protect: true)
        existing.suggest(rule)
        XCTAssertEqual(existing.category, "Travel")
        XCTAssertEqual(existing.tags, ["Holiday"])
        existing.apply()
        XCTAssertEqual(existing.category, "Eating Out")
        existing.undo()
        XCTAssertEqual(existing.tags, ["Holiday"])
    }

    func testAnAppliedRuleOutlivesItsMatchAndCanStillBeUndone() {
        let rule = CategorizationRuleRecord.make(id: "cafe", RuleDraft(
            merchantPattern: "Cafe", transactionType: .expense, minimumAmount: 10, category: "Eating Out", tagIds: ["Work"]))
        var draft = EntryRuleSelection(type: .expense, category: "Groceries", tags: ["Holiday"], protect: true)
        draft.suggest(rule)
        draft.apply()
        // Retyping 17 as 25 passes through amounts the rule does not match.
        draft.suggest(nil)
        XCTAssertEqual(draft.category, "Eating Out")
        XCTAssertEqual(draft.tags, ["Work"])
        draft.suggest(rule)
        XCTAssertEqual(draft.category, "Eating Out")
        XCTAssertFalse(draft.canApply)
        XCTAssertTrue(draft.canUndo)
        // A later correction is kept by Undo, which restores the rest.
        draft.pick("Travel")
        draft.undo()
        XCTAssertEqual(draft.category, "Travel")
        XCTAssertEqual(draft.tags, ["Holiday"])
        XCTAssertFalse(draft.canUndo)
        // Another rule's row must not offer to undo this one.
        draft.apply()
        draft.suggest(CategorizationRuleRecord.make(id: "other", RuleDraft(
            merchantPattern: "Cafe", transactionType: .expense, category: "Gift", tagIds: [])))
        XCTAssertEqual(draft.category, "Eating Out")
        XCTAssertFalse(draft.canUndo)
        XCTAssertTrue(draft.canApply)
    }

    /// A voice draft heard as the wrong type keeps a category both types have.
    func testTypeSwitchFallsBackToTheDraftsOwnCategoryWhenTheTypeHasIt() {
        let income = ["Salary", "Investment", "Gift"], expense = ["General", "Groceries", "Gift"]
        func fallback(_ own: (type: TransactionType, name: String)?, _ type: TransactionType) -> String {
            TransactionFormView.fallbackCategory(own: own, type: type, names: type == .income ? income : expense)
        }
        XCTAssertEqual(fallback((.expense, "Gift"), .income), "Gift")
        XCTAssertEqual(fallback((.income, "Gift"), .expense), "Gift")
        XCTAssertEqual(fallback((.expense, "Groceries"), .income), "Salary")
        XCTAssertEqual(fallback((.expense, "Archived"), .expense), "Archived")
        XCTAssertEqual(fallback(nil, .expense), "General")
    }

    func testDistinctTagSpellingsStayIndependentDuringManualCorrection() {
        let first = "caf\u{e9}"
        let second = "cafe\u{301}"
        let record = CategorizationRuleRecord.make(id: "cafe", RuleDraft(
            merchantPattern: "Cafe", transactionType: .expense, category: "General", tagIds: [first, second, first]))
        var draft = EntryRuleSelection(category: "General")
        draft.suggest(record)
        XCTAssertEqual(draft.tags.count, 2)
        draft.toggle(first)
        XCTAssertEqual(draft.tags.map { Array($0.utf16) }, [Array(second.utf16)])
        XCTAssertTrue(draft.canApply)
        draft.apply()
        XCTAssertEqual(draft.tags.count, 2)
        draft.undo()
        XCTAssertEqual(draft.tags.map { Array($0.utf16) }, [Array(second.utf16)])
    }

    func testRejected() {
        XCTAssertEqual(validate(""), .failure(.required))
        XCTAssertEqual(validate("abc"), .failure(.invalid))
        XCTAssertEqual(validate("0"), .failure(.notPositive))
        XCTAssertEqual(validate("-5"), .failure(.notPositive))
        XCTAssertEqual(validate("NaN"), .failure(.invalid))
        XCTAssertEqual(validate("Infinity"), .failure(.invalid))
        XCTAssertEqual(validate("1e400"), .failure(.invalid))
        XCTAssertEqual(validate("1,5"), .failure(.invalid), "no comma decimal in en_US")
        XCTAssertEqual(validate("   "), .failure(.invalid), "whitespace is not empty (Dart checks isEmpty)")
    }

    func testAcceptedDartForms() {
        XCTAssertEqual(validate("12.34"), .success(12.34))
        XCTAssertEqual(validate(" 5 "), .success(5))
        XCTAssertEqual(validate(".5"), .success(0.5))
        XCTAssertEqual(validate("5."), .success(5))
        XCTAssertEqual(validate("1e3"), .success(1000))
        XCTAssertEqual(validate("+5"), .success(5))
        XCTAssertEqual(validate("12.345"), .success(12.345), "nothing rounds on add")
    }

    func testLocaleDecimalSeparator() {
        let german = Locale(identifier: "de_DE")
        XCTAssertEqual(validate("12,5", german), .success(12.5))
        XCTAssertEqual(validate("12.5", german), .success(12.5))
    }
}

/// The voice prefill's seeded values that do not need a view
/// (transaction_form.dart:64-89). The rest (date kept exactly, the draft's
/// category row, the rules run once, no recurring link, no swipe dismiss)
/// is view state and is covered by the voice UI test.
@MainActor
final class TransactionFormPrefillTests: XCTestCase {
    func testAmountTextIsTwoDecimalsOnlyForAPositiveAmount() {
        XCTAssertEqual(TransactionFormView.prefillAmountText(12.5), "12.50")
        XCTAssertEqual(TransactionFormView.prefillAmountText(3), "3.00")
        XCTAssertEqual(TransactionFormView.prefillAmountText(1234567.891), "1234567.89", "no grouping")
        XCTAssertEqual(TransactionFormView.prefillAmountText(0), "")
        XCTAssertEqual(TransactionFormView.prefillAmountText(-0.0), "", "-0.0 is not > 0: an empty field, like Flutter")
        XCTAssertEqual(TransactionFormView.prefillAmountText(-4), "")
        XCTAssertEqual(TransactionFormView.prefillAmountText(.nan), "")
    }

    func testRuleTagsCollapseDuplicatesInOrder() {
        XCTAssertEqual(TransactionFormView.distinctTagIds(["b", "a", "b", "c", "a"]), ["b", "a", "c"])
        XCTAssertEqual(TransactionFormView.distinctTagIds([]), [])
    }
}
