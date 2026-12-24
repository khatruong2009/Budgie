import BudgieCore
import SwiftUI

/// Snapshot only. Back restores the parent form, including tagged or
/// unfinished entries. A saved record remains independent of its schedule.
struct RecurringDraft {
    let amount: String
    let description: String
    let category: String
    let date: DartDateTime
    let original: TransactionRecord?
    let hasTags: Bool
    let reveal: EditorAmountVisibility
    let back: () -> Void
}

/// Add (`template == nil`) or edit a recurring template
/// (`recurring_transaction_form.dart`), as a card-styled sheet like the
/// transaction form (D5); it also replaces the transaction form's content
/// in place for "Make this recurring", so it brings its own chrome.
///
/// Flutter's field order and copy: Amount (focused), Description, the
/// Category (a menu row, as on the transaction form), the Recurrence
/// Pattern wheel, the Day of Month wheel
/// (monthly), the Start Date tile, the "Next 3 Occurrences" preview, then
/// Cancel and Save / Update in the accent colour. Save validates all three
/// fields at once (`RecurringForm.validate`) and closes only after the
/// awaited write.
struct RecurringFormView: View {
    let template: RecurringTemplate?
    private let draft: RecurringDraft?
    private let openingType: TransactionType

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    @State private var type: TransactionType
    @State private var amountText: String
    @State private var descriptionText: String
    @State private var category: String
    @State private var pattern: RecurrencePattern
    /// Set in `load()` (`RecurringForm.initialDayOfMonth`).
    @State private var dayOfMonth = 1
    /// The wheel was moved: the day no longer follows the picked start day.
    @State private var dayOfMonthEdited = false
    /// The picked day at midnight; nil keeps the stored start (edit) or the
    /// moment the form opened (add).
    @State private var pickedStart: DartDateTime?
    @State private var openedAt: DartDateTime?
    /// The latest row generated from the edited template, read once.
    @State private var lastGenerated: DartDateTime?
    @State private var amountError: String?
    @State private var descriptionError: String?
    @State private var startDateError: String?
    @State private var options: [TransactionType: [CategoryInfo]] = [:]
    @State private var templateInfo: CategoryInfo?
    @State private var loaded = false
    @State private var saving = false
    @State private var showingDatePicker = false
    @State private var wheelTicks = 0
    @State private var confirmingSchedule = false
    @State private var confirmingDiscard = false
    @State private var originalDay = 1
    @State private var originalCategory = ""
    @State private var focusRequest: FieldFocus?
    @Environment(\.verticalSizeClass) private var verticalSize
    @Environment(\.dynamicTypeSize) private var textSize

    /// `initialType` is the new template's type (the transaction form's
    /// "Make this recurring" opens it for the form's type).
    init(template: RecurringTemplate?, initialType: TransactionType = .expense, draft: RecurringDraft? = nil) {
        self.draft = draft
        self.template = template
        openingType = template?.type ?? initialType
        _type = State(initialValue: openingType)
        _amountText = State(initialValue: template.map { DartFixed.toStringAsFixed($0.amount, 2) } ?? draft?.amount ?? "")
        _descriptionText = State(initialValue: template?.description ?? draft?.description ?? "")
        _category = State(initialValue: template?.category ?? draft?.category ?? "")
        _pattern = State(initialValue: template?.pattern ?? .monthly)
    }

    // MARK: - Derived values

    private var isEditing: Bool { template != nil }

    private var title: String {
        (isEditing ? "Edit Recurring " : "Add Recurring ") + (type == .income ? "Income" : "Expense")
    }

    private var proposedStart: DartDateTime {
        guard let draft else { return openedAt ?? model.now }
        guard let recorded = draft.original, model.calendar.isSameDay(recorded.date, draft.date) else { return draft.date }
        return RecurringGenerator.nextOccurrence(
            pattern: pattern, dayOfMonth: dayOfMonth, after: recorded.date, calendar: model.calendar)
    }

    private var resolvedStart: DartDateTime {
        RecurringForm.resolvedStart(
            picked: pickedStart, stored: template?.startDate, openedAt: proposedStart, calendar: model.calendar)
    }

    /// The category rows for the current type; an edit keeps the template's
    /// own category even if the catalog no longer lists it.
    private var categoryRows: [(name: String, info: CategoryInfo?)] {
        var rows: [(name: String, info: CategoryInfo?)] = (options[type] ?? []).map { ($0.name, $0) }
        if type == openingType, let own = template?.category ?? draft?.category,
           !rows.contains(where: { DartString.equal($0.name, own) }) {
            rows.append((own, templateInfo))
        }
        return rows
    }

    private func edit(amount: Double, description: String) -> RecurringTemplate.Edit {
        RecurringForm.edit(
            type: type, description: description, amount: amount, category: category, pattern: pattern, start: resolvedStart,
            dayOfMonth: dayOfMonth)
    }

    /// Flutter's `_calculatePreviewDates` from the start when adding; from
    /// the cursor the edit will leave when editing (approved divergence).
    private var previewDates: [DartDateTime] {
        let calendar = model.calendar
        guard let template else {
            return RecurringGenerator.previewOccurrences(
                pattern: pattern, start: resolvedStart, dayOfMonth: pattern == .monthly ? dayOfMonth : nil, calendar: calendar)
        }
        let current = model.data?.templates.first { DartString.equal($0.id, template.id) } ?? template
        return RecurringGenerator.previewOccurrences(
            editing: current, edit(amount: current.amount, description: current.description), lastGenerated: lastGenerated,
            calendar: calendar)
    }

    private var validation: RecurringForm.Validation {
        RecurringForm.validate(
            amountText: amountText, description: descriptionText, start: resolvedStart, storedStart: template?.startDate,
            storedAmount: template?.amount ?? draft?.original?.amount, now: model.now)
    }

    private var dueDates: [DartDateTime] {
        guard !isEditing, validation.startDateError == nil else { return [] }
        return RecurringGenerator.dueSchedule(
            start: resolvedStart, pattern: pattern, dayOfMonth: dayOfMonth, now: model.now, calendar: model.calendar
        ).dates
    }

    private var otherDue: String? {
        guard !isEditing, let data = model.data else { return nil }
        return Self.otherScheduleImpact(data.templates, now: model.now, calendar: model.calendar, formatter: model.moneyFormatter)
    }

    /// Saving a new template also catches up existing schedules. Show both
    /// sides separately so a deposit cannot obscure an expense of equal size.
    static func otherScheduleImpact(
        _ templates: [RecurringTemplate], now: DartDateTime, calendar: DartCalendar, formatter: MoneyFormatter
    ) -> String? {
        var count = 0
        var expenses = 0.0, income = 0.0
        for template in templates {
            guard let schedule = RecurringGenerator.dueSchedule(for: template, now: now, calendar: calendar) else { continue }
            count += schedule.dates.count
            let total = template.amount * Double(schedule.dates.count)
            if template.type == .expense { expenses += total } else { income += total }
        }
        guard count > 0 else { return nil }
        let notice = "Other schedules will also add \(count) \(count == 1 ? "entry" : "entries") now."
        guard !formatter.hideBalances else { return notice }
        var details = [notice]
        if expenses != 0, expenses.isFinite { details.append("Expenses \(formatter.format(expenses))") }
        if income != 0, income.isFinite { details.append("Income \(formatter.format(income))") }
        return details.joined(separator: "\n")
    }

    private var impact: String {
        if let error = validation.startDateError { return error }
        let count = dueDates.count
        let first = DartDateFormat.yMMMd(resolvedStart)
        guard count > 0 else { return "First entry \(first) · None due now" }
        let noun = type == .expense ? (count == 1 ? "expense" : "expenses") : (count == 1 ? "income entry" : "income entries")
        let action = "Saving adds \(count) \(noun) now"
        guard let amount = validation.amount else { return action }
        let total = amount * Double(count)
        return total.isFinite ? "\(action) · \(model.moneyFormatter.format(total))" : action
    }

    private var mayDuplicate: Bool {
        guard let date = draft?.original?.date else { return false }
        // A schedule beginning on or before the recorded day may repeat it,
        // even if that day is in the future and no rows are due yet.
        return !resolvedStart.isAfter(date) || model.calendar.isSameDay(resolvedStart, date)
    }

    private var impactLabel: some View {
        Text(impact)
            .textStyle(.captionStrong)
            .foregroundStyle(BudgieColor.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("recurring.form.impact")
    }

    @ViewBuilder private var draftNote: some View {
        if let draft {
            VStack(alignment: .leading, spacing: Metrics.spacingXS) {
                if let original = draft.original {
                    Text("The entry on \(DartDateFormat.yMMMd(original.date)) stays unchanged. The new schedule starts \(DartDateFormat.yMMMd(resolvedStart)).")
                    if mayDuplicate {
                        Text("This start could count the recorded entry twice.").foregroundStyle(BudgieColor.danger)
                    }
                }
                if draft.hasTags { Text("Schedules don’t include tags. Back keeps your original tags.") }
            }
            .textStyle(.caption)
            .foregroundStyle(BudgieColor.textSecondary)
            .padding(.top, Metrics.spacingS)
        }
    }

    // MARK: - Body

    var body: some View {
        VStack(spacing: 0) {
            FormScrollArea {
                VStack(alignment: .leading, spacing: 0) {
                    FormTitleRow(title: title, type: isEditing ? nil : $type, titleIdentifier: "recurring.form.title")
                    draftNote
                    BudgieField(
                        title: "Amount", text: $amountText, prompt: "0.00", keyboard: .decimalPad, error: amountError,
                        autofocus: draft == nil || amountText.isEmpty, style: .amount, prefix: AmountInput.currencySymbol(model.moneyFormatter)
                    )
                    .padding(.top, 12)
                    BudgieField(
                        title: "Description", text: $descriptionText, prompt: "What is this for?", symbol: "text.alignleft",
                        error: descriptionError, style: .inline
                    )
                    .padding(.top, Metrics.spacingS)
                    CategoryMenuRow(rows: categoryRows, category: $category, identifier: "recurring.form.category")
                        .padding(.top, Metrics.spacingS)
                    fieldLabel("Recurrence Pattern").padding(.top, Metrics.spacingM)
                    patternWheel
                    if pattern == .monthly {
                        fieldLabel("Day of Month").padding(.top, Metrics.spacingS)
                        dayWheel
                    }
                    startDate.padding(.top, Metrics.spacingM)
                    if !isEditing {
                        if textSize.isAccessibilitySize { impactLabel.padding(.top, Metrics.spacingS) }
                        if let otherDue {
                            Text(otherDue).textStyle(.captionStrong).foregroundStyle(BudgieColor.textPrimary)
                                .padding(.top, Metrics.spacingS)
                        }
                        if resolvedStart.isBefore(model.now.adding(days: -90)) {
                            Text("Only entries from the last 90 days and today will be added.")
                                .textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
                                .padding(.top, Metrics.spacingS)
                        }
                    }
                    preview.padding(.top, Metrics.spacingM)
                    if scrollActions { footer }
                }
                .motion(Motion.easeOut(Motion.fast), value: pattern == .monthly)
            }
            if !scrollActions { footer }
        }
        .validationFocus(focusRequest)
        .budgieSheetChrome()
        .onAppear(perform: load)
        .onChange(of: type) { _, _ in
            if !categoryRows.contains(where: { DartString.equal($0.name, category) }) { category = categoryRows.first?.name ?? "" }
        }
        .onChange(of: amountText) { _, _ in amountError = nil }
        .onChange(of: descriptionText) { _, _ in descriptionError = nil }
        .sheet(isPresented: $showingDatePicker) {
            let range = RecurringForm.startDateRange(now: model.now, calendar: model.calendar, storedStart: template?.startDate)
            DayPickerSheet(initial: resolvedStart, earliest: range.lowerBound, latest: range.upperBound, calendar: model.calendar) {
                picked($0)
            }
        }
        .sensoryFeedback(.selection, trigger: wheelTicks)
        .alert(mayDuplicate ? "Add a possible duplicate?" : dueDates.count > 1 ? "Add past entries?" : "Save schedule?",
               isPresented: $confirmingSchedule) {
            Button("Review dates", role: .cancel) {}
            Button("Save schedule") { Task { await save(confirmed: true) } }
        } message: {
            Text([impact, mayDuplicate ? "This may repeat an existing transaction." : nil, otherDue]
                .compactMap { $0 }.joined(separator: "\n"))
        }
        .protectAmounts(
            model.moneyFormatter.hideBalances && (template != nil || draft?.original != nil),
            sheet: true, reveal: draft?.reveal, cancel: cancel
        )
        // Returning from the background can cover a dirty editor. Keep
        // its discard protection active while only the prompt is visible.
        .interactiveDismissDisabled(saving || draft != nil || isDirty)
        .alert("Discard changes?", isPresented: $confirmingDiscard) {
            Button("Keep editing", role: .cancel) {}
            Button("Discard", role: .destructive) { dismiss() }
        }
    }

    private func cancel() {
        guard !saving else { return }
        if let draft { draft.back() }
        else if isDirty { confirmingDiscard = true }
        else { dismiss() }
    }

    private var scrollActions: Bool { textSize >= .xxLarge || verticalSize == .compact }

    private var isDirty: Bool {
        guard loaded else { return false }
        let startingCategory = type == openingType ? originalCategory : categoryRows.first?.name ?? ""
        return amountText != (template.map { DartFixed.toStringAsFixed($0.amount, 2) } ?? draft?.amount ?? "")
            || !DartString.equal(descriptionText, template?.description ?? draft?.description ?? "")
            || pickedStart != nil || dayOfMonth != originalDay || pattern != (template?.pattern ?? .monthly)
            || !DartString.equal(startingCategory, category)
    }

    /// The field labels (`caption` w600 in Flutter), hidden from VoiceOver
    /// where the control below carries the same label.
    private func fieldLabel(_ text: String) -> some View {
        FieldCaption(text, hidden: true)
            .padding(.bottom, 6)
    }

    // MARK: Wheels

    /// Flutter's 90pt `CupertinoPicker` box: fill, radius 12, 1.5pt border.
    private func wheelBox<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusM, style: .continuous)
        return Group {
            if loaded { content() } else { Color.clear }
        }
        .frame(maxWidth: .infinity)
        .frame(height: 90)
        .clipShape(shape)
        .background(BudgieColor.chipSurface, in: shape)
        .overlay(shape.strokeBorder(BudgieColor.cardBorder, lineWidth: Metrics.borderMedium))
    }

    private var patternWheel: some View {
        wheelBox {
            Picker("Recurrence Pattern", selection: patternSelection) {
                ForEach(RecurrencePattern.allCases, id: \.self) { value in
                    Text(value.displayName)
                        .textStyle(.bodyMedium)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .tag(value)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .accessibilityLabel("Recurrence Pattern")
            .accessibilityValue(pattern.displayName)
            .accessibilityIdentifier("recurring.form.pattern")
        }
    }

    private var patternSelection: Binding<RecurrencePattern> {
        Binding(
            get: { pattern },
            set: {
                guard $0 != pattern else { return }
                pattern = $0
                wheelTicks += 1
            })
    }

    private var dayWheel: some View {
        wheelBox {
            Picker("Day of Month", selection: daySelection) {
                ForEach(RecurringForm.daysOfMonth, id: \.self) { day in
                    Text("\(day)")
                        .textStyle(.bodyMedium)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .tag(day)
                }
            }
            .pickerStyle(.wheel)
            .labelsHidden()
            .accessibilityLabel("Day of Month")
            .accessibilityValue("\(dayOfMonth)")
            .accessibilityIdentifier("recurring.form.day")
        }
    }

    private var daySelection: Binding<Int> {
        Binding(
            get: { dayOfMonth },
            set: {
                guard $0 != dayOfMonth else { return }
                dayOfMonth = $0
                dayOfMonthEdited = true
                wheelTicks += 1
            })
    }

    // MARK: Start date and preview

    private var startDate: some View {
        VStack(alignment: .leading, spacing: Metrics.spacingXS) {
            DateTile(label: "Start Date", value: DartDateFormat.MMMddyyyy(resolvedStart), error: startDateError != nil) {
                showingDatePicker = true
            }
            .disabled(saving)
            .accessibilityIdentifier("recurring.form.start")
            .id("Start Date")
            if let startDateError {
                FieldErrorLabel(startDateError)
            }
        }
    }

    /// The "Next 3 Occurrences" card (:578-626): header, then one
    /// `EEEE, MMM dd, yyyy` line per date.
    private var preview: some View {
        let lines = previewDates.map(DartDateFormat.EEEEMMMddyyyy)
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return VStack(alignment: .leading, spacing: Metrics.spacingS) {
            HStack(spacing: Metrics.spacingS) {
                Image(systemName: "eye")
                    .font(.system(size: 14, weight: .medium))
                    .accessibilityHidden(true)
                Text("Next 3 Occurrences").textStyle(.captionStrong)
            }
            .foregroundStyle(BudgieColor.textSecondary)
            VStack(alignment: .leading, spacing: Metrics.spacingXS) {
                ForEach(lines.indices, id: \.self) { index in
                    Text(lines[index])
                        .textStyle(.caption)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .accessibilityIdentifier("recurring.form.preview.date")
                }
            }
        }
        .padding(Metrics.spacingM)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(BudgieColor.chipSurface.opacity(0.5), in: shape)
        .overlay(shape.strokeBorder(BudgieColor.cardBorder, lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("recurring.form.preview")
    }

    // MARK: Footer

    private var footer: some View {
        FormFooter {
            if !isEditing && !textSize.isAccessibilitySize { impactLabel }
            let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
            layout {
                FormButton(title: draft == nil ? "Cancel" : "Back", fill: nil, action: cancel)
                FormButton(
                    title: isEditing ? "Update" : "Save",
                    fill: BudgieColor.accent, loading: saving
                ) {
                    Task { await save() }
                }
                .accessibilityIdentifier("recurring.form.save")
            }
            .disabled(saving)
        }
    }

    // MARK: - Actions

    private func load() {
        guard !loaded else { return }
        let now = model.now
        openedAt = now
        options = Dictionary(uniqueKeysWithValues: TransactionType.allCases.map { ($0, model.categories(for: $0)) })
        if let template {
            templateInfo = model.categoryInfo(named: template.category, type: template.type)
            lastGenerated = model.lastGeneratedDate(forTemplate: template.id)
        } else if let draft {
            templateInfo = model.categoryInfo(named: draft.category, type: openingType)
        }
        let initialDay = RecurringForm.initialDayOfMonth(template: template, openedAt: draft?.date ?? now)
        dayOfMonth = initialDay.day
        dayOfMonthEdited = !initialDay.followsStart
        if !categoryRows.contains(where: { DartString.equal($0.name, category) }) { category = categoryRows.first?.name ?? "" }
        originalDay = dayOfMonth
        originalCategory = category
        loaded = true
    }

    /// A picked day (midnight) replaces the start (the stored start's own
    /// day keeps it); the Day of Month wheel follows the resulting start
    /// until the wheel is touched. The rule is re-checked so a valid day
    /// clears the error.
    private func picked(_ day: DartDateTime) {
        pickedStart = day
        if !dayOfMonthEdited { dayOfMonth = resolvedStart.day }
        startDateError = RecurringForm.startDateError(start: resolvedStart, storedStart: template?.startDate, now: model.now)
    }

    private func save(confirmed: Bool = false) async {
        guard !saving else { return }
        let result = validation
        amountError = result.amountError
        descriptionError = result.descriptionError
        startDateError = result.startDateError
        guard result.isValid, let amount = result.amount else {
            if let first = result.amountError ?? result.descriptionError ?? result.startDateError {
                if result.amountError != nil { focusRequest = FieldFocus("Amount") }
                else if result.descriptionError != nil { focusRequest = FieldFocus("Description") }
                else { focusRequest = FieldFocus("Start Date") }
                AccessibilityNotification.Announcement(first).post()
            }
            return
        }
        if !confirmed && !isEditing && (mayDuplicate || dueDates.count > 1 || otherDue != nil || textSize.isAccessibilitySize) {
            confirmingSchedule = true
            return
        }
        // The template went while the form was open (deleted elsewhere):
        // nothing to save and nothing failed.
        if let template, !model.hasTemplate(template.id) {
            dismiss()
            return
        }
        saving = true
        let edit = edit(amount: amount, description: result.description)
        let saved = if let template { await model.updateTemplate(id: template.id, edit) } else { await model.addTemplate(edit) }
        dismiss()
        if !saved { model.showToast(.saveFailed) }
    }
}
