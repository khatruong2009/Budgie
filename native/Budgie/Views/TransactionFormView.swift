import BudgieCore
import SwiftUI

/// Add / edit sheet (`transaction_form.dart`, spec 02 section 1.8), as a
/// card-styled sheet with an Expense/Income toggle (D5).
///
/// Date semantics follow the Flutter form: a new transaction is stamped with
/// `model.now` unless the user picks a day, which is stored as that day at
/// midnight (`calendar.date(y, m, d)`); an edit keeps the stored value unless
/// a day is picked. The `DatePicker` only ever carries a calendar day; stored
/// values stay `DartDateTime`.
///
/// `.prefill` is the voice entry's confirmation (Flutter's `prefill`): an
/// add opened with what was said. Its date is kept exactly, time of day
/// included, unless a day is picked. The first rule match uses the original
/// amount. There is no "Make this recurring", and the sheet cannot be swiped
/// away (Flutter's dialog has `barrierDismissible: false`).
///
/// "Make this recurring" swaps this sheet's content for the recurring form
/// in place (Flutter pops the dialog and opens the recurring one), so every
/// presenter gets it without a second, stacked sheet.
struct TransactionFormView: View {
    enum Mode: Hashable {
        case add(TransactionType)
        case edit(TransactionRecord)
        case prefill(VoiceDraft)
    }

    let mode: Mode
    /// Preselected category for a new entry (the quick-expense sheet); used
    /// only if it is in the picker list.
    var initialCategory: String? = nil

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize

    @State private var type: TransactionType
    @State private var amountText = ""
    @State private var descriptionText = ""
    @State private var choices = EntryRuleSelection()
    @State private var unavailableCategory: String?
    private var resetNotice: String? {
        guard let unavailableCategory else { return nil }
        return "\(unavailableCategory) isn’t available for \(type == .income ? "income" : "expenses"). Using \(category)."
    }
    private var category: String { choices.category }
    private var selectedTagIds: [String] { choices.tags }
    /// The picked day at midnight, or a voice draft's exact date; nil keeps
    /// now (add) or the stored date.
    @State private var pickedDate: DartDateTime?
    @State private var amountError: String?
    @State private var focusRequest: FieldFocus?
    /// The category menu's lists. Rows are identified by index and names
    /// compared as UTF-16 (Dart), so canonically-equivalent spellings (NFC
    /// and NFD "Café") stay two rows with their own icons.
    @State private var options: [TransactionType: [CategoryInfo]] = [:]
    /// The edited record's (or voice draft's) own category info when the list
    /// lacks its name.
    @State private var recordInfo: CategoryInfo?
    @State private var loaded = false
    @State private var saving = false
    @State private var confirmingDelete = false
    @State private var confirmingDiscard = false
    @State private var initialChoices: EntryRuleSelection?
    @State private var deleteConfirms = 0
    @State private var showingDatePicker = false
    @State private var recurringDraft: RecurringDraft?
    // Both editors share this choice. A privacy cover must hide the
    // schedule's contents without destroying its in-progress form state.
    @State private var amountVisibility = EditorAmountVisibility()

    init(mode: Mode, initialCategory: String? = nil) {
        self.mode = mode
        self.initialCategory = initialCategory
        switch mode {
        case .add(let type):
            _type = State(initialValue: type)
        case .edit(let record):
            _type = State(initialValue: record.type)
            _amountText = State(initialValue: DartFixed.toStringAsFixed(record.amount, 2))
            _descriptionText = State(initialValue: record.description)
            _choices = State(initialValue: EntryRuleSelection(type: record.type, category: record.category, tags: record.tagIds, protect: true))
        case .prefill(let draft):
            _type = State(initialValue: draft.type)
            _amountText = State(initialValue: Self.prefillAmountText(draft.amount))
            _descriptionText = State(initialValue: draft.description)
            _choices = State(initialValue: EntryRuleSelection(type: draft.type, category: draft.category))
            _pickedDate = State(initialValue: draft.date)
        }
    }

    private var editing: TransactionRecord? {
        if case .edit(let record) = mode { return record }
        return nil
    }

    private var prefill: VoiceDraft? {
        if case .prefill(let draft) = mode { return draft }
        return nil
    }

    /// The edited record's or voice draft's own type and category; nil for a new entry.
    private var ownCategory: (type: TransactionType, name: String)? {
        switch mode {
        case .add: nil
        case .edit(let record): (record.type, record.category)
        case .prefill(let draft): (draft.type, draft.category)
        }
    }

    var body: some View {
        Group {
            if let recurringDraft {
                RecurringFormView(template: nil, initialType: type, draft: recurringDraft)
                    .transition(.opacity)
            } else {
                form
                    .budgieSheetChrome()
                    .protectAmounts(
                        model.moneyFormatter.hideBalances && (editing != nil || prefill != nil),
                        sheet: true, reveal: amountVisibility, cancel: cancel
                    )
                    .transition(.opacity)
            }
        }
        .motion(Motion.easeOut(Motion.fast), value: recurringDraft != nil)
        .interactiveDismissDisabled(saving || prefill != nil || isDirty || recurringDraft != nil)
        .alert("Discard changes?", isPresented: $confirmingDiscard) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        } message: {
            Text("Your changes to this entry haven’t been saved.")
        }
    }

    private func cancel() {
        if isDirty { confirmingDiscard = true } else { dismiss() }
    }

    // MARK: - Derived values

    /// The category rows for the current type; in edit mode the record's own
    /// category, and for a voice draft the draft's, is kept even if the
    /// catalog no longer lists it (Flutter keeps and saves a prefill's).
    private var categoryRows: [(name: String, info: CategoryInfo?)] {
        var rows: [(name: String, info: CategoryInfo?)] = (options[type] ?? []).map { ($0.name, $0) }
        if let own = ownCategory, own.type == type, !rows.contains(where: { DartString.equal($0.name, own.name) }) {
            rows.append((own.name, recordInfo))
        }
        return rows
    }

    private func hasCategory(_ name: String) -> Bool {
        categoryRows.contains { DartString.equal($0.name, name) }
    }

    /// The stored date for this save (see the type comment).
    private func resolvedDate() -> DartDateTime {
        pickedDate ?? editing?.date ?? model.now
    }

    private var title: String {
        (editing == nil ? "Add " : "Edit ") + (type == .income ? "Income" : "Expense")
    }

    // MARK: - Form

    private var selectionChanged: Bool {
        guard let initialChoices else { return false }
        return !DartString.equal(category, initialChoices.category)
            || !selectedTagIds.elementsEqual(initialChoices.tags, by: DartString.equal)
    }

    private var isDirty: Bool {
        switch mode {
        case .add(let initialType):
            guard amountText.isEmpty, DartString.trim(descriptionText).isEmpty,
                  pickedDate == nil, selectedTagIds.isEmpty else { return true }
            // Switching to an otherwise blank income or expense form can
            // change its default category without creating a draft.
            guard let initialChoices else { return false }
            let original = type == initialType ? initialChoices.category : options[type]?.first?.name ?? ""
            return !DartString.equal(category, original)
        case .edit(let record):
            return selectionChanged || type != record.type || amountText != DartFixed.toStringAsFixed(record.amount, 2)
                || !DartString.equal(descriptionText, record.description) || resolvedDate() != record.date
        case .prefill(let draft):
            return selectionChanged || type != draft.type || amountText != Self.prefillAmountText(draft.amount)
                || !DartString.equal(descriptionText, draft.description) || resolvedDate() != draft.date
        }
    }

    private var scrollActions: Bool { textSize >= .xxLarge || verticalSize == .compact }

    private var form: some View {
        // Keep the review and actions above the keyboard. On short screens
        // and at large text sizes, let them scroll with the editable fields.
        VStack(spacing: 0) {
            FormScrollArea {
                VStack(alignment: .leading, spacing: Metrics.spacingS) {
                    FormTitleRow(title: title, type: $type)
                    BudgieField(
                        title: "Amount", text: $amountText, prompt: "0.00", keyboard: .decimalPad, error: amountError,
                        autofocus: true, style: .amount, prefix: AmountInput.currencySymbol(model.moneyFormatter)
                    )
                    .padding(.top, Metrics.spacingXS)
                    BudgieField(
                        title: "Description", text: $descriptionText, prompt: "What was this for?", symbol: "text.alignleft",
                        style: .inline)
                    CategoryMenuRow(rows: categoryRows, category: manualCategory, identifier: "form.category")
                    if editing == nil && prefill == nil { quickCategories }
                    if let resetNotice {
                        Text(resetNotice).textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
                    }
                    if let rule = choices.rule { suggestionRow(rule) }
                    DateTile(label: "Date", value: DartDateFormat.MMMddyyyy(resolvedDate())) { showingDatePicker = true }
                    if !model.tags.isEmpty {
                        tagsRow
                    }
                    if editing != nil {
                        PillButton(
                            title: textSize.isAccessibilitySize ? "Delete" : "Delete Transaction",
                            symbol: "trash", color: BudgieColor.danger
                        ) { confirmingDelete = true }
                        .accessibilityLabel("Delete Transaction")
                        .disabled(saving)
                        .opacity(saving ? Metrics.opacityDisabled : 1)
                        .padding(.top, Metrics.spacingS)
                    }
                    if scrollActions { footer }
                }
            }
            if !scrollActions { footer }
        }
        .validationFocus(focusRequest)
        .onAppear(perform: loadCategories)
        .onChange(of: type) { _, _ in typeChanged() }
        .onChange(of: amountText) { _, _ in
            amountError = nil
            applySuggestion()
        }
        .onChange(of: descriptionText) { _, _ in applySuggestion() }
        .sheet(isPresented: $showingDatePicker) {
            DayPickerSheet(
                initial: resolvedDate(), earliest: earliestDay, latest: latestDay, calendar: model.calendar
            ) { pickedDate = $0 }
        }
        .alert("Delete Transaction", isPresented: $confirmingDelete) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive) {
                deleteConfirms += 1
                Task { await delete() }
            }
        } message: {
            Text("Are you sure you want to delete this transaction?")
        }
        .sensoryFeedback(.impact(weight: .heavy), trigger: deleteConfirms)
    }

    /// The first three in the user's Settings order are reachable in one
    /// tap. The full picker still handles archived categories and old data.
    @ViewBuilder private var quickCategories: some View {
        let favorites = Array((options[type] ?? []).prefix(3))
        if !favorites.isEmpty {
            FlowLayout(spacing: Metrics.spacingS) {
                ForEach(favorites.indices, id: \.self) { index in
                    let name = favorites[index].name
                    let selected = DartString.equal(name, category)
                    Button { manualCategory.wrappedValue = name } label: {
                        TagChip(name: name, selected: selected, showsCheck: true)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Choose \(name)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityIdentifier("form.quick.\(index)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Quick categories")
            .accessibilityHint("Reorder categories in Settings to change these shortcuts")
        }
    }

    // MARK: Tags

    /// The Tags row: "Tags" over "Optional" in the label column, then the
    /// tag chips wrapping inside the row (it grows with them).
    private var tagsRow: some View {
        FormRow(label: "Tags", note: "Optional") {
            FlowLayout(spacing: Metrics.spacingS) {
                // By position: foreign data can repeat a tag id.
                ForEach(Array(model.tags.enumerated()), id: \.offset) { _, tag in
                    let selected = selectedTagIds.contains { DartString.equal($0, tag.id) }
                    Button {
                        choices.toggle(tag.id)
                    } label: {
                        TagChip(name: tag.name, selected: selected)
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            .padding(.vertical, 1)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tags")
    }

    // MARK: Footer

    private var footer: some View {
        FormFooter {
            Button { showingDatePicker = true } label: {
                let date = DartDateFormat.yMMMd(resolvedDate())
                Label {
                    if scrollActions {
                        Text("\(category) · \(date)").fixedSize(horizontal: false, vertical: true)
                    } else {
                        // An imported category can be arbitrarily long. The
                        // complete name wraps in the editable row above.
                        HStack(spacing: 4) {
                            Text(category).lineLimit(2).truncationMode(.middle)
                            Text("· \(date)").fixedSize()
                        }
                    }
                } icon: {
                    Image(systemName: "calendar")
                }
                .textStyle(.captionStrong)
                .foregroundStyle(BudgieColor.textSecondary)
                .multilineTextAlignment(.center)
                .frame(minHeight: 44)
                .accessibilityLabel("\(category) · \(date)")
            }
            .accessibilityHint("Change date")
            .accessibilityIdentifier("form.review")
            .disabled(saving)
            let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                FormButton(title: "Cancel", fill: nil, action: cancel)
                FormButton(
                    title: editing == nil ? (type == .income ? "Add income" : "Add expense") : "Update",
                    fill: BudgieColor.accent, loading: saving
                ) {
                    Task { await save() }
                }
                .accessibilityIdentifier(editing == nil ? "form.add" : "form.update")
            }
            .disabled(saving)
            if prefill == nil {
                Button {
                    recurringDraft = RecurringDraft(
                        amount: amountText, description: descriptionText, category: category, date: resolvedDate(),
                        original: editing, hasTags: !selectedTagIds.isEmpty,
                        reveal: amountVisibility, back: { recurringDraft = nil })
                } label: {
                    HStack(spacing: Metrics.spacingS) {
                        Image(systemName: "repeat")
                            .font(.system(size: 14, weight: .semibold))
                            .accessibilityHidden(true)
                        Text("Make this recurring")
                            .textStyle(Self.recurringLink)
                            .multilineTextAlignment(.center)
                    }
                    .foregroundStyle(BudgieColor.accent)
                    .padding(.horizontal, Metrics.spacingM)
                    .frame(minHeight: 40)
                    // The link is 40pt tall; the tap area is 44.
                    .tapArea(vertical: 2)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
                .disabled(saving)
                .opacity(saving ? Metrics.opacityDisabled : 1)
            }
        }
    }

    private static let recurringLink = TextSpec(face: .gabaritoSemiBold, size: 14, relativeTo: .subheadline)

    // MARK: - Actions

    private func loadCategories() {
        guard !loaded else { return }
        options = Dictionary(uniqueKeysWithValues: TransactionType.allCases.map { ($0, model.categories(for: $0)) })
        if let own = ownCategory { recordInfo = model.categoryInfo(named: own.name, type: own.type) }
        if ownCategory == nil {
            let quick = initialCategory.flatMap { hasCategory($0) ? $0 : nil }
            choices = EntryRuleSelection(type: type, category: quick ?? categoryRows.first?.name ?? "", protectCategory: quick != nil)
        }
        if let draft = prefill {
            // Match the raw voice amount once, before any rounding in its field.
            choices.suggest(model.gatedSuggestion(type: type, description: draft.description, amount: draft.amount))
        } else { applySuggestion() }
        initialChoices = choices
        model.dismissReceipt()
        loaded = true
    }

    private var manualCategory: Binding<String> {
        Binding(get: { category }, set: { choices.pick($0); unavailableCategory = nil })
    }

    private func suggestionRow(_ rule: CategorizationRuleRecord) -> some View {
        let tagNames = Self.distinctTagIds(rule.tagIds).map { id in
            model.tags.first { DartString.equal($0.id, id) }?.name ?? "Unavailable tag"
        }
        return RowOrColumn(spreads: true) {
            VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
                Text("Suggested by \(rule.merchantPattern) · \(rule.category)")
                if !tagNames.isEmpty || !selectedTagIds.isEmpty {
                    Text(tagNames.isEmpty ? "No tags" : "Tags · \(tagNames.joined(separator: ", "))")
                }
            }
            .textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Metrics.spacingM) {
                if choices.canApply {
                    Button("Apply rule") { choices.apply(); unavailableCategory = nil }
                        .buttonStyle(InlineActionStyle())
                        .accessibilityIdentifier("form.rule.apply")
                }
                if choices.canUndo {
                    Button("Undo") { choices.undo() }
                        .accessibilityLabel("Undo suggestion")
                        .buttonStyle(InlineActionStyle())
                        .accessibilityIdentifier("form.rule.undo")
                }
            }
            .textStyle(.captionStrong).foregroundStyle(BudgieColor.accent)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func typeChanged() {
        let old = category
        let fallback = Self.fallbackCategory(own: ownCategory, type: type, names: categoryRows.map(\.name))
        let available = hasCategory(old)
        choices.changeType(to: type, fallback: fallback, keepCategory: available)
        applySuggestion()
        unavailableCategory = available ? nil : old
        if let resetNotice { AccessibilityNotification.Announcement(resetNotice).post() }
    }

    /// The category a type switch falls back to: the record's or draft's own
    /// while the new type has it, else the type's first.
    nonisolated static func fallbackCategory(own: (type: TransactionType, name: String)?, type: TransactionType, names: [String]) -> String {
        if let own, own.type == type || names.contains(where: { DartString.equal($0, own.name) }) { return own.name }
        return names.first ?? ""
    }

    private func applySuggestion() {
        let rule = model.suggestion(
            type: type, description: descriptionText, amountText: RecurringForm.normalizedAmount(amountText, locale: .current))
        choices.suggest(rule.flatMap { match in
            (options[type] ?? []).contains { DartString.equal($0.name, match.category) } ? match : nil
        })
    }

    /// The rule's tag ids in order, each once (Flutter puts them in a Set).
    nonisolated static func distinctTagIds(_ ids: [String]) -> [String] {
        var seen = Set<[UInt16]>()
        return ids.filter { seen.insert(Array($0.utf16)).inserted }
    }

    /// The prefilled Amount text (transaction_form.dart:68-70): two
    /// decimals when the draft has an amount, empty otherwise (a zero,
    /// negative or `-0.0` amount leaves the field empty for "Amount is
    /// required").
    nonisolated static func prefillAmountText(_ amount: Double) -> String {
        amount > 0 ? DartFixed.toStringAsFixed(amount, 2) : ""
    }

    private func save() async {
        guard !saving else { return }
        let parsed: Double
        switch Self.validateAmount(amountText) {
        case .failure(let error):
            amountError = error.message
            focusRequest = FieldFocus("Amount")
            AccessibilityNotification.Announcement(error.message).post()
            return
        case .success(let value):
            parsed = value
        }
        let trimmed = DartString.trim(descriptionText)
        let description = trimmed.isEmpty ? "Transaction" : trimmed
        let date = resolvedDate()
        saving = true
        let saved: Bool
        var addedID: String?
        if let record = editing {
            // An untouched amount field keeps the stored value exactly (the
            // prefill is rounded to cents).
            let amount = amountText == DartFixed.toStringAsFixed(record.amount, 2) ? record.amount : parsed
            let outcome = await model.updateTransaction(
                id: record.id,
                TransactionRecord.Edit(
                    type: type, description: description, amount: amount, category: category, date: date,
                    tagIds: selectedTagIds))
            // The row went while the form was open (deleted elsewhere):
            // nothing to save and nothing failed.
            if outcome == .rejected {
                dismiss()
                return
            }
            saved = outcome == .saved
        } else {
            saved = await model.addTransaction(
                type: type, description: description, amount: parsed, category: category, date: date,
                tagIds: selectedTagIds) { addedID = $0 }
        }
        dismiss()
        if !saved {
            model.showToast(.saveFailed)
        } else if editing == nil,
            date.year != model.selectedMonth.year || date.month != model.selectedMonth.month
        {
            model.showToast(.addedTo(month: date, now: model.now))
        } else if let addedID {
            model.showToast(.added(id: addedID, description: description, hidden: model.moneyFormatter.hideBalances))
        }
    }

    private func delete() async {
        guard let record = editing, !saving else { return }
        saving = true
        let outcome = await model.deleteTransaction(id: record.id)
        dismiss()
        // Rejected: the row is already gone, nothing failed.
        if outcome != .rejected { model.showToast(outcome == .saved ? .transactionDeleted : .saveFailed) }
    }

    // MARK: - Date range

    /// 2000-01-01, or the stored day when it is earlier (Flutter asserts).
    private var earliestDay: DartDateTime {
        let floor = model.calendar.date(2000, 1, 1)
        guard let stored = editing?.date, stored.isBefore(floor) else { return floor }
        return stored
    }

    /// Today, or the stored day when it is later (Flutter asserts).
    private var latestDay: DartDateTime {
        let now = model.now
        guard let stored = editing?.date, stored.isAfter(now) else { return now }
        return stored
    }

    // MARK: - Amount validation

    enum AmountError: Error, Equatable {
        case required, invalid, notPositive

        var message: String {
            switch self {
            case .required: "Amount is required"
            case .invalid: "Please enter a valid number"
            case .notPositive: "Amount must be greater than 0"
            }
        }
    }

    /// `validateForm` (transaction_form.dart:152-165): empty is required;
    /// Dart `double.tryParse` (after mapping the locale's decimal separator
    /// to '.') nil or non-finite is invalid; `<= 0` is not positive.
    nonisolated static func validateAmount(_ text: String, locale: Locale = .current) -> Result<Double, AmountError> {
        if text.isEmpty { return .failure(.required) }
        guard let value = DartDouble.tryParse(RecurringForm.normalizedAmount(text, locale: locale)), value.isFinite else {
            return .failure(.invalid)
        }
        guard value > 0 else { return .failure(.notPositive) }
        return .success(value)
    }
}

// MARK: - Pieces

/// Use the system indicator to cue scrolling. Tinting the bottom of the
/// viewport obscures text and controls directly above the sticky footer.
struct FormScrollArea<Content: View>: View {
    @ViewBuilder var content: () -> Content
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            content()
                .padding(.horizontal, Metrics.pageHorizontal)
                .padding(.top, Metrics.spacingS)
                .padding(.bottom, Metrics.spacingM)
        }
        .clipped()
        .scrollBounceBehavior(.basedOnSize)
        // Make room for the next fields as soon as the user scrolls.
        // Otherwise the focused amount can sit under the sheet handle.
        .scrollDismissesKeyboard(.immediately)
        .scrollIndicatorsFlash(onAppear: !reduceMotion)
    }
}

/// The add forms' title row: the title at 22 ExtraBold on the left and, with
/// a `type`, the Expense / Income pills on the right. When both do not fit
/// on one line (a long title, large text) the pills go under the title.
struct FormTitleRow: View {
    let title: String
    /// nil hides the pills (the recurring form when editing).
    var type: Binding<TransactionType>?
    var titleIdentifier: String? = nil
    @Environment(\.dynamicTypeSize) private var textSize

    private static let titleText = TextSpec(face: .gabaritoExtraBold, size: 22, tracking: -0.44, relativeTo: .title2)

    var body: some View {
        RowOrColumn(rowSpacing: 12, columnSpacing: 12, spreads: true) {
            titleLabel
            pills
        }
    }

    private var titleLabel: some View {
        Text(title)
            .textStyle(Self.titleText)
            .foregroundStyle(BudgieColor.textPrimary)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier(titleIdentifier ?? "")
    }

    @ViewBuilder
    private var pills: some View {
        if let type {
            SegmentedPills(
                items: ["Expense", "Income"],
                selection: Binding(get: { type.wrappedValue == .income ? 1 : 0 }, set: { type.wrappedValue = $0 == 1 ? .income : .expense }),
                fillWidth: true
            )
            .frame(width: textSize < .xxLarge ? 176 : nil)
            .frame(minHeight: 32)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Transaction type")
        }
    }
}

/// The Category row (REDESIGN_PLAN 4.1): a `FormRow` with the selected
/// category's tile and name, opening a menu whose inline picker lists
/// `rows` in order and checks the selection. One accessibility element: a
/// button named "Category" with the category as its value.
struct CategoryMenuRow: View {
    let rows: [(name: String, info: CategoryInfo?)]
    @Binding var category: String
    let identifier: String

    @State private var picks = 0

    var body: some View {
        let selected = rows.first { DartString.equal($0.name, category) }
        Menu {
            Picker("Category", selection: selection) {
                ForEach(rows.indices, id: \.self) { index in
                    Label(rows[index].name, systemImage: CategoryCatalog.symbol(for: rows[index].info?.iconIdentifier ?? ""))
                        .tag(index)
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            FormRow(label: "Category", trailingSymbol: "chevron.down") {
                HStack(spacing: 10) {
                    IconTile(category: selected?.info, size: 28, radius: 9, iconSize: 15)
                    Text(category)
                        .textStyle(.rowTitle)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .menuOrder(.fixed)
        .accessibilityLabel("Category")
        .accessibilityValue(category)
        .accessibilityIdentifier(identifier)
        .sensoryFeedback(.selection, trigger: picks)
    }

    /// The menu's own picks (a rule's change moves it without a tick); -1
    /// (no checkmark) while the category is not in the list.
    private var selection: Binding<Int> {
        Binding(
            get: { rows.firstIndex { DartString.equal($0.name, category) } ?? -1 },
            set: {
                guard rows.indices.contains($0), !DartString.equal(rows[$0].name, category) else { return }
                category = rows[$0].name
                picks += 1
            })
    }
}

/// Keep source values separate from the current match. A disappearing
/// match restores the original choices. A manual edit protects just its
/// field, including an explicitly emptied set of tags. An applied rule is
/// a manual edit of both fields, so it outlives its match.
struct EntryRuleSelection {
    private var type: TransactionType
    private var baseline: String
    private var manual: [TransactionType: String] = [:]
    private var chosenTags: [String]?
    /// What Undo restores while the applied rule is the one shown.
    private var beforeApply: (ruleID: String, category: String, tags: [String])?
    private(set) var rule: CategorizationRuleRecord?

    init(type: TransactionType = .expense, category: String = "", tags: [String] = [], protect: Bool = false, protectCategory: Bool = false) {
        self.type = type
        baseline = category
        if protect || protectCategory { manual[type] = category }
        if protect { chosenTags = tags }
    }

    var category: String { manual[type] ?? rule?.category ?? baseline }

    var tags: [String] { chosenTags ?? suggestedTags ?? [] }

    private var suggestedTags: [String]? { rule.map { TransactionFormView.distinctTagIds($0.tagIds) } }

    /// The choices without the rule's.
    private var undone: (category: String, tags: [String]) {
        if let beforeApply { return (beforeApply.category, beforeApply.tags) }
        return (manual[type] ?? baseline, chosenTags ?? [])
    }

    var canApply: Bool {
        guard let rule, let suggestedTags else { return false }
        return !DartString.equal(category, rule.category) || !tags.elementsEqual(suggestedTags, by: DartString.equal)
    }

    var canUndo: Bool {
        !DartString.equal(category, undone.category) || !tags.elementsEqual(undone.tags, by: DartString.equal)
    }

    mutating func suggest(_ match: CategorizationRuleRecord?) {
        rule = match
        if let match, let beforeApply, !DartString.equal(beforeApply.ruleID, match.id) { self.beforeApply = nil }
    }

    mutating func pick(_ name: String) {
        manual[type] = name
        beforeApply?.category = name
    }

    mutating func toggle(_ id: String) {
        var selection = tags
        if selection.contains(where: { DartString.equal($0, id) }) {
            selection.removeAll { DartString.equal($0, id) }
        } else {
            selection.append(id)
        }
        chosenTags = selection
        beforeApply?.tags = selection
    }

    mutating func apply() {
        guard let rule else { return }
        let previous = undone
        beforeApply = (rule.id, previous.category, previous.tags)
        manual[type] = rule.category
        chosenTags = suggestedTags
    }

    mutating func undo() {
        let previous = undone
        manual[type] = previous.category
        chosenTags = previous.tags
        beforeApply = nil
    }

    mutating func changeType(to newType: TransactionType, fallback: String, keepCategory: Bool) {
        // Only the displayed category was checked against the new type.
        // An unapplied suggestion ends with its type.
        let chosen = manual[type]
        rule = nil
        beforeApply = nil
        type = newType
        baseline = fallback
        if keepCategory, let chosen, manual[type] == nil { manual[type] = chosen }
    }
}

/// A tag chip in the form's Tags row: 34pt capsule; selected is accent at
/// 13% with the name in accent 13 Bold, unselected a 1pt card border with
/// the name in secondary 13 SemiBold. Long names wrap on their own row.
struct TagChip: View {
    let name: String
    let selected: Bool
    /// A selected chip leads with a check (the merchant rule editor's).
    var showsCheck = false

    var body: some View {
        label
            .padding(.horizontal, 14)
            .padding(.vertical, 4)
            .frame(minHeight: 34)
            .background(selected ? BudgieColor.accent.opacity(0.13) : Color.clear, in: RoundedRectangle(cornerRadius: 17))
            .overlay { if !selected { RoundedRectangle(cornerRadius: 17).strokeBorder(BudgieColor.cardBorder, lineWidth: Metrics.borderThin) } }
            // The chip draws 34pt tall; the tap area is 44.
            .tapArea(vertical: 5)
    }

    private var label: some View {
        HStack(spacing: 6) {
            if showsCheck && selected {
                Image(systemName: "checkmark")
                    .font(.system(size: 12, weight: .bold))
                    .accessibilityHidden(true)
            }
            Text(name)
                .textStyle(selected ? .footnoteBold : .footnoteSemiBold)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(selected ? BudgieColor.accent : BudgieColor.textSecondary)
    }
}

/// The add forms' footer, pinned under the scroll area (so above the
/// keyboard): a 1pt hairline on top, padding 10 / 20 / 6, rows 2 apart.
struct FormFooter<Content: View>: View {
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(spacing: Metrics.spacingXXS) {
            content()
        }
        .padding(EdgeInsets(top: 10, leading: Metrics.pageHorizontal, bottom: 6, trailing: Metrics.pageHorizontal))
        .overlay(alignment: .top) {
            Hairline()
        }
    }
}

/// The footer buttons: 50pt capsules; primary is filled (the type's fixed
/// red or green) with a white 16 Bold label and a spinner while saving,
/// secondary is outlined (1.5pt card border). Presses to 0.95 with a light
/// haptic; 0.38 opacity when disabled.
struct FormButton: View {
    let title: String
    /// nil is the outlined secondary button.
    let fill: Color?
    var loading = false
    let action: () -> Void

    @Environment(\.isEnabled) private var isEnabled
    private static let label = TextSpec(face: .gabaritoBold, size: 16, relativeTo: .body)

    var body: some View {
        HapticButton(action: action) {
            HStack(spacing: Metrics.spacingS) {
                if loading {
                    ProgressView().tint(BudgieColor.onAccent).accessibilityHidden(true)
                }
                Text(title).textStyle(Self.label).multilineTextAlignment(.center)
            }
            .foregroundStyle(fill == nil ? BudgieColor.textPrimary : BudgieColor.onAccent)
            .padding(.horizontal, 12)
            .padding(.vertical, Metrics.spacingS)
            .frame(maxWidth: .infinity)
            .frame(minHeight: 50)
            .background { if let fill { Capsule().fill(fill) } }
            .overlay { if fill == nil { Capsule().strokeBorder(BudgieColor.cardBorder, lineWidth: Metrics.borderMedium) } }
            .contentShape(Capsule())
        }
        .buttonStyle(PressScaleStyle(scale: 0.95))
        .opacity(isEnabled ? 1 : Metrics.opacityDisabled)
    }
}

/// Wrapping rows of chips (Flutter `Wrap`), leading-aligned (also the Add
/// money dialog's quick amounts). A chip wider than the row gets the row's
/// width so a long tag name can wrap inside the card.
struct FlowLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        // Whole points up: the parent places the layout at this width
        // snapped to the pixel grid, and a width rounded below the
        // fractional sum made `placeSubviews` wrap a row that was measured
        // as one (its last chip then overlapped the view below).
        return CGSize(width: rows.width.rounded(.up), height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let rows = arrange(width: bounds.width, subviews: subviews)
        for (index, item) in rows.items.enumerated() {
            subviews[index].place(
                at: CGPoint(x: bounds.minX + item.origin.x, y: bounds.minY + item.origin.y), proposal: item.proposal)
        }
    }

    /// Each subview at its ideal size, except one wider than the row: that
    /// one is measured (and later placed) at the row's width, on a row of
    /// its own.
    private func arrange(
        width: CGFloat, subviews: Subviews
    ) -> (items: [(origin: CGPoint, proposal: ProposedViewSize)], width: CGFloat, height: CGFloat) {
        var items: [(origin: CGPoint, proposal: ProposedViewSize)] = []
        var x: CGFloat = 0, y: CGFloat = 0, rowHeight: CGFloat = 0, widest: CGFloat = 0
        for subview in subviews {
            var proposal = ProposedViewSize.unspecified
            var size = subview.sizeThatFits(proposal)
            if size.width > width {
                proposal = ProposedViewSize(width: width, height: nil)
                size = subview.sizeThatFits(proposal)
            }
            if x > 0 && x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            items.append((CGPoint(x: x, y: y), proposal))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
            widest = max(widest, x - spacing)
        }
        return (items, widest, y + rowHeight)
    }
}

/// The date picker (Flutter `showDatePicker`): a graphical calendar in a
/// fitted sheet, Cancel / OK. The picker only carries a calendar day, read
/// back as Gregorian year / month / day in the app's time zone.
struct DayPickerSheet: View {
    let calendar: DartCalendar
    let range: ClosedRange<Date>
    let onPick: (DartDateTime) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var height: CGFloat = 480

    init(initial: DartDateTime, earliest: DartDateTime, latest: DartDateTime, calendar: DartCalendar, onPick: @escaping (DartDateTime) -> Void) {
        self.calendar = calendar
        self.onPick = onPick
        let gregorian = Self.gregorian(calendar)
        // The whole of the earliest and latest days stay pickable.
        let lower = gregorian.startOfDay(for: Self.pickerDate(for: earliest, in: gregorian))
        let upper =
            gregorian.date(from: DateComponents(year: latest.year, month: latest.month, day: latest.day, hour: 23, minute: 59))
            ?? latest.date
        let range = lower...max(lower, upper)
        self.range = range
        _day = State(initialValue: min(max(Self.pickerDate(for: initial, in: gregorian), range.lowerBound), range.upperBound))
    }

    /// Gregorian in the app's zone, weeks starting on the user's first
    /// weekday (Flutter's picker follows the locale's).
    nonisolated static func gregorian(
        _ calendar: DartCalendar, firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday
    ) -> Calendar {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        gregorian.firstWeekday = firstWeekday
        return gregorian
    }

    /// The picker's value for a day: 12:00 local on it, so a DST gap at
    /// midnight can never move it to a neighbouring day.
    nonisolated static func pickerDate(for day: DartDateTime, in gregorian: Calendar) -> Date {
        gregorian.date(from: DateComponents(year: day.year, month: day.month, day: day.day, hour: 12)) ?? day.date
    }

    /// The stored value for the picker's day: `DateTime(y, m, d)`.
    nonisolated static func storedDay(from date: Date, in gregorian: Calendar, calendar: DartCalendar) -> DartDateTime? {
        let parts = gregorian.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return calendar.date(year, month, day)
    }

    var body: some View {
        ScrollView {
            content
                .onGeometryChangeCompat { height = $0.height + 20 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .budgieSheetChrome()
        .presentationDetents([.height(height)])
    }

    private var content: some View {
        VStack(spacing: Metrics.spacingM) {
            Text("Select date")
                .textStyle(.headingSmall)
                .foregroundStyle(BudgieColor.textPrimary)
                .accessibilityAddTraits(.isHeader)
            DatePicker("Date", selection: $day, in: range, displayedComponents: .date)
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(BudgieColor.accent)
                .environment(\.calendar, Self.gregorian(calendar))
                .environment(\.timeZone, calendar.timeZone)
            // The app's dialog buttons (Goals, Worth): an outlined Cancel and
            // an accent-filled OK, as Material's date picker actions are both
            // in the accent colour.
            HStack(spacing: 12) {
                PillButton(title: "Cancel", color: BudgieColor.textSecondary, height: 44) { dismiss() }
                    .accessibilityIdentifier("datePicker.cancel")
                PillButton(title: "OK", filled: true, height: 44) {
                    if let picked = Self.storedDay(from: day, in: Self.gregorian(calendar), calendar: calendar) { onPick(picked) }
                    dismiss()
                }
                .accessibilityIdentifier("datePicker.ok")
            }
        }
        .padding(.horizontal, Metrics.spacingM)
        .padding(.bottom, Metrics.spacingM)
    }
}
