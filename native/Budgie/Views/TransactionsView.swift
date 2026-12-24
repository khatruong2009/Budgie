import BudgieCore
import os
import SwiftUI

/// One ledger from both previews. The initial month is copied once and
/// every subsequent date choice stays here, even after an edit or deletion.
struct TransactionsView: View {
    @Environment(AppModel.self) private var model
    @State private var filter: TransactionFilter
    @State private var pagination = FilterPagination()
    @State private var results: FilterResults?
    @State private var sheet: LedgerSheet?
    @State private var editing: TransactionRecord?
    @State private var showingAdd = false
    @State private var pendingDelete: TransactionRecord?
    @State private var rowTaps = 0
    @State private var selections = 0
    @State private var minText = ""
    @State private var maxText = ""

    init(initialMonth: DartDateTime?, calendar: DartCalendar) {
        var scope = TransactionFilter()
        if let initialMonth { scope.limit(toMonth: initialMonth, calendar: calendar) }
        _filter = State(initialValue: scope)
    }

    /// Keep an explicitly chosen local month selected even after its
    /// last entry is deleted. This must not change the dashboard period.
    private var monthOptions: [DartDateTime] {
        let months = model.reportingMonths
        guard let month = filter.from, filter.isLimited(toMonth: month, calendar: model.calendar),
              !months.contains(month) else { return months }
        return (months + [month]).sorted(by: >)
    }

    private var dateLabel: String {
        if let month = filter.from, filter.isLimited(toMonth: month, calendar: model.calendar) {
            return DartDateFormat.yMMMM(month)
        }
        return filter.hasDates ? "Custom dates" : "All dates"
    }

    var body: some View {
        VStack(spacing: 0) {
            // Keep the query in view when reaching older rows or typing.
            SearchField(text: $filter.searchText, showsClear: !filter.searchText.isEmpty)
                .padding(.horizontal, Metrics.pageHorizontal)
                .padding(.vertical, Metrics.spacingS)
                .budgieContentColumn()
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                        controls
                            .padding(.horizontal, Metrics.pageHorizontal)
                            .id("ledgerTop")
                        if let results {
                            resultsHeader(results)
                                .padding(.horizontal, Metrics.pageHorizontal)
                                .padding(.vertical, Metrics.spacingS)
                            resultRows(results)
                        }
                    }
                    .padding(.bottom, Metrics.spacingL)
                    .budgieContentColumn()
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: filter.searchSignature) { _, _ in reader.scrollTo("ledgerTop", anchor: .top) }
            }
        }
        .background(BudgieColor.background)
        .budgiePushedTitle("Transactions", style: .sectionHeader)
        .onAppear { model.dismissReceipt() }
        .onChange(of: FilterKey(filter: filter, revision: model.ledgerRevision), initial: true) { _, _ in refilter() }
        .sheet(item: $sheet) { sheetContent($0) }
        .sheet(item: $editing) { TransactionFormView(mode: .edit($0)) }
        .sheet(isPresented: $showingAdd) { TransactionFormView(mode: .add(.expense)) }
        .deleteTransactionAlert(pending: $pendingDelete)
        .sensoryFeedback(.impact(weight: .light), trigger: rowTaps)
        .sensoryFeedback(.selection, trigger: selections)
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: Metrics.spacingXS) {
            RowOrColumn(rowSpacing: 8, columnSpacing: 4, spreads: true) {
                MonthPill(label: dateLabel) { open(.month) }
                    .accessibilityLabel("Dates")
                    .accessibilityValue(dateLabel)
                    .accessibilityIdentifier("flow.all.month")
                HStack(spacing: Metrics.spacingM) {
                    Button { open(.filters) } label: {
                        Label(filter.count == 0 ? "Filters" : "Filters (\(filter.count))", systemImage: "slider.horizontal.3")
                            .textStyle(.chipLabel)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("flow.all.filters")
                    if filter.isActive {
                        Button { clear() } label: {
                            Image(systemName: "arrow.counterclockwise")
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .accessibilityLabel("Reset filters")
                        .accessibilityIdentifier("flow.all.reset")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(BudgieColor.accent)
            }
            if let month = filter.from, filter.isLimited(toMonth: month, calendar: model.calendar) {
                let months = monthOptions
                if months.count > 1 {
                    MonthStrip(months: months, selected: month) { next in
                        selections += 1
                        filter.limit(toMonth: next, calendar: model.calendar)
                    }
                    .clipped()
                }
            } else if filter.hasDates {
                removable(filter.dateRangeLabel) { filter.clearDates() }
            }
            if filter.count > (filter.hasDates ? 1 : 0) {
                FlowLayout(spacing: Metrics.spacingS) {
                    if filter.kind != .all { removable(filter.kind.label) { filter.kind = .all } }
                    if let category = filter.category { removable(category) { filter.category = nil } }
                    if let id = filter.tagId {
                        let tag = model.tags.first { DartString.equal($0.id, id) }
                        removable(tag?.name ?? "Deleted tag") { filter.tagId = nil }
                    }
                    if let value = filter.minAmount {
                        removable("Min \(model.moneyFormatter.format(value))") { filter.minAmount = nil; minText = "" }
                    }
                    if let value = filter.maxAmount {
                        removable("Max \(model.moneyFormatter.format(value))") { filter.maxAmount = nil; maxText = "" }
                    }
                }
            }
        }
    }

    private func removable(_ text: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(text).textStyle(.captionStrong)
                Image(systemName: "xmark").font(.caption.bold())
            }
            .foregroundStyle(BudgieColor.selectionText)
            .padding(.horizontal, 12).padding(.vertical, 7)
            .background(BudgieColor.selectionFill, in: Capsule())
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(.plain).accessibilityLabel("Remove \(text) filter")
    }

    private func open(_ destination: LedgerSheet) {
        UIApplication.dismissKeyboard()
        sheet = destination
    }

    private func clear() {
        UIApplication.dismissKeyboard()
        minText = ""
        maxText = ""
        filter.reset()
    }

    private func refilter() {
        pagination.sync(filter)
        let state = Signpost.ui.beginInterval("flow.refilter")
        let rows = filter.apply(model.ledger)
        results = FilterResults(rows: rows, summary: TransactionFilter.summary(rows))
        Signpost.ui.endInterval("flow.refilter", state, "matches=\(rows.count, privacy: .public)")
    }

    @ViewBuilder
    private func sheetContent(_ sheet: LedgerSheet) -> some View {
        switch sheet {
        case .filters:
            LedgerFilterEditor(filter: filter, minText: minText, maxText: maxText) { updated, lower, upper in
                filter = updated
                minText = lower
                maxText = upper
                selections += 1
            }
        case .month:
            let months = monthOptions
            PickerSheet(
                title: "SELECT MONTH",
                options: [PickerOption(title: "All dates", selected: !filter.hasDates)] + months.map {
                    PickerOption(title: DartDateFormat.yMMMM($0), selected: filter.isLimited(toMonth: $0, calendar: model.calendar))
                },
                maxListHeight: 360
            ) { index in
                selections += 1
                if index == 0 { filter.clearDates() }
                else { filter.limit(toMonth: months[index - 1], calendar: model.calendar) }
            }
        }
    }

    private func resultsHeader(_ results: FilterResults) -> some View {
        let summary = results.summary
        let amount = NetAmount(summary.net)
        let formatter = model.moneyFormatter
        return VStack(alignment: .leading, spacing: Metrics.spacingS) {
            RowOrColumn(spreads: true) {
                Text(TransactionFilter.countText(matches: summary.count, total: model.ledger.newestFirst.count))
                    .textStyle(.monoLabel)
                    .foregroundStyle(BudgieColor.textSecondary)
                    .accessibilityIdentifier("flow.all.count")
                Text("Net " + amount.text(formatter))
                    .textStyle(.rowTitle)
                    .moneyLine()
                    .foregroundStyle(formatter.hideBalances ? BudgieColor.textPrimary :
                        (amount.isDeficit ? BudgieColor.danger : BudgieColor.income))
                    .accessibilityIdentifier("ledger.net")
            }
            RowOrColumn(spreads: true) {
                Text(summary.incomeText(formatter)).textStyle(.captionStrong).moneyLine()
                Text(summary.expensesText(formatter)).textStyle(.captionStrong).moneyLine()
            }
            .foregroundStyle(BudgieColor.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func resultRows(_ results: FilterResults) -> some View {
        let count = results.rows.count
        if count == 0 {
            empty
                .padding(.top, Metrics.spacingM)
                .accessibilityIdentifier("flow.all.empty")
        } else {
            let visible = results.rows.prefix(pagination.visible(of: count))
            ForEach(MonthListCopy.dayGroups(from: visible)) { group in
                Section {
                    DeletableRowsCard(rows: group.rows, pendingDelete: $pendingDelete) { row in
                        TransactionRow(row: row, formatter: model.moneyFormatter) {
                            UIApplication.dismissKeyboard()
                            rowTaps += 1
                            editing = row.record
                        }
                        .accessibilityIdentifier("flow.all.row")
                    }
                    .padding(.horizontal, Metrics.pageHorizontal)
                    .padding(.bottom, Metrics.spacingS)
                } header: {
                    DateHeader(title: group.title)
                }
            }
            if pagination.hasMore(count) {
                VStack(spacing: Metrics.spacingXS) {
                    Text(TransactionFilter.showingText(visible: visible.count, matches: count))
                        .textStyle(.note).foregroundStyle(BudgieColor.textSecondary)
                        .accessibilityIdentifier("flow.all.showing")
                    Button("Load more transactions") { pagination.loadMore() }
                        .textStyle(.rowTitle).foregroundStyle(BudgieColor.accent)
                        .buttonStyle(InlineActionStyle())
                        .accessibilityIdentifier("flow.all.loadMore")
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 12)
            }
        }
    }

    @ViewBuilder private var empty: some View {
        if filter.isActive {
            EmptyStateView(kind: .noResults, message: filter.emptyMessage, actionTitle: "Clear filters",
                           actionIdentifier: "ledger.clear", action: clear)
        } else {
            EmptyStateView(kind: .noData, symbol: "tray", title: MonthListCopy.noTransactionsTitle,
                           message: filter.emptyMessage, actionTitle: "Add transaction") { showingAdd = true }
        }
    }
}

private struct FilterResults {
    let rows: [LedgerRow]
    let summary: TransactionFilter.Summary
}

private struct FilterKey: Equatable {
    let filter: TransactionFilter
    let revision: Int

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.revision == rhs.revision && lhs.filter == rhs.filter && lhs.filter.searchSignature == rhs.filter.searchSignature
    }
}

private enum LedgerSheet: String, Identifiable {
    case month, filters
    var id: String { rawValue }
}

private extension TransactionFilter {
    // Swift's synthesized String equality folds composed spellings. Keep
    // the same UTF-16 distinction that the actual filter uses.
    var searchSignature: [UInt16] { Array(signature.utf16) }
    var hasDates: Bool { from != nil || to != nil }
    var count: Int {
        [hasDates, kind != .all, tagId != nil, category != nil, minAmount != nil, maxAmount != nil].filter { $0 }.count
    }

    var dateRangeLabel: String {
        switch (from, to) {
        case (let start?, let end?): return "\(DartDateFormat.yMMMd(start)) – \(DartDateFormat.yMMMd(end))"
        case (let start?, nil): return "From \(DartDateFormat.yMMMd(start))"
        case (nil, let end?): return "To \(DartDateFormat.yMMMd(end))"
        case (nil, nil): return "All dates"
        }
    }
}


/// The sheet owns a draft. Cancel or swipe leaves the ledger untouched.
private struct LedgerFilterEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    @Environment(\.verticalSizeClass) private var verticalSize
    @State var filter: TransactionFilter
    @State var minText: String
    @State var maxText: String
    let apply: (TransactionFilter, String, String) -> Void
    @State private var sheet: Detail?
    @State private var lowerError: String?
    @State private var upperError: String?
    @State private var focusRequest: FieldFocus?

    private var scrollActions: Bool { textSize >= .xxLarge || verticalSize == .compact }

    private enum Detail: String, Identifiable {
        case category, from, to
        var id: String { rawValue }
    }

    var body: some View {
        VStack(spacing: 0) {
            FormScrollArea {
                VStack(alignment: .leading, spacing: Metrics.spacingM) {
                    RowOrColumn(spreads: true) {
                        Text("Filters").sheetTitleStyle().accessibilityAddTraits(.isHeader)
                        Button("Reset") {
                            let search = filter.searchText
                            filter.reset()
                            filter.searchText = search
                            minText = ""
                            maxText = ""
                            lowerError = nil
                            upperError = nil
                        }
                        .textStyle(.captionStrong).foregroundStyle(BudgieColor.accent)
                        .buttonStyle(InlineActionStyle())
                        .accessibilityIdentifier("ledger.filters.reset")
                    }
                    SegmentedPills(items: TransactionFilter.Kind.allCases.map(\.label), selection: kindIndex, fillWidth: true)
                        .accessibilityElement(children: .contain)
                        .accessibilityLabel("Type")
                        .accessibilityIdentifier("flow.all.type")
                    FilterButton(label: "Category", value: filter.categoryButtonValue, symbol: "square.grid.2x2") { show(.category) }
                        .accessibilityIdentifier("flow.all.category")
                    if !model.tags.isEmpty { tagChips }
                    dates
                    amounts
                    if scrollActions { actions }
                }
            }
            if !scrollActions { FormFooter { actions } }
        }
        .budgieSheetChrome()
        .validationFocus(focusRequest)
        .sheet(item: $sheet) { detail($0) }
    }

    private var actions: some View {
        DialogButtons(cancelId: "ledger.filters.cancel", submitTitle: "Apply filters", submitId: "ledger.filters.apply",
                      top: 0, cancel: { dismiss() }, submit: submit)
    }

    private var dates: some View {
        VStack(alignment: .leading, spacing: Metrics.spacingS) {
            RowOrColumn(spreads: true) {
                FieldCaption("Date range")
                if filter.hasDates {
                    Button("All dates") { filter.clearDates() }
                        .textStyle(.captionStrong).foregroundStyle(BudgieColor.accent)
                        .buttonStyle(InlineActionStyle())
                }
            }
            DateTile(label: "From", value: filter.from.map(DartDateFormat.yMMMd) ?? "Any date") { show(.from) }
                .accessibilityIdentifier("flow.all.from")
            DateTile(label: "To", value: filter.to.map(DartDateFormat.yMMMd) ?? "Any date") { show(.to) }
                .accessibilityIdentifier("flow.all.to")
        }
    }

    private var amounts: some View {
        let layout = textSize >= .xxLarge
            ? AnyLayout(VStackLayout(spacing: 12))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 12))
        return VStack(alignment: .leading, spacing: Metrics.spacingS) {
            FieldCaption("Amount · \(model.moneyFormatter.currencyCode)")
            layout {
                BudgieField(title: "Min amount", text: $minText, prompt: "Any", keyboard: .decimalPad,
                            error: lowerError, identifier: "flow.all.min")
                    .onChange(of: minText) { lowerError = nil }
                BudgieField(title: "Max amount", text: $maxText, prompt: "Any", keyboard: .decimalPad,
                            error: upperError, identifier: "flow.all.max")
                    .onChange(of: maxText) { upperError = nil }
            }
        }
    }

    private func show(_ detail: Detail) {
        UIApplication.dismissKeyboard()
        sheet = detail
    }

    @ViewBuilder private func detail(_ detail: Detail) -> some View {
        switch detail {
        case .category:
            let names = model.ledger.categoryNames
            let current = filter.category
            PickerSheet(
                title: "SELECT CATEGORY",
                options: [PickerOption(title: "All categories", selected: current == nil)] + names.map { name in
                    PickerOption(title: name, selected: current.map { DartString.equal($0, name) } ?? false)
                }, maxListHeight: nil
            ) { index in
                filter.category = index == 0 ? nil : names[index - 1]
            }
        case .from, .to:
            let isStart = detail == .from
            let now = model.now
            let range = TransactionFilter.pickerRange(now: now, calendar: model.calendar)
            DayPickerSheet(initial: filter.pickerInitialDate(isStart: isStart, now: now),
                           earliest: range.lowerBound, latest: range.upperBound, calendar: model.calendar) { day in
                if isStart { filter.setFrom(day) } else { filter.setTo(day) }
            }
        }
    }

    private func submit() {
        let min = AmountParser.parse(minText, formatter: model.moneyFormatter)
        let max = AmountParser.parse(maxText, formatter: model.moneyFormatter)
        lowerError = !DartString.trim(minText).isEmpty && min == nil ? "Enter 0 or more" : nil
        upperError = !DartString.trim(maxText).isEmpty && max == nil ? "Enter 0 or more" : nil
        if let min, let max, min > max { upperError = "Maximum must be at least the minimum" }
        if let error = lowerError ?? upperError {
            focusRequest = FieldFocus(lowerError == nil ? "Max amount" : "Min amount")
            AccessibilityNotification.Announcement(error).post()
            return
        }
        filter.minAmount = min
        filter.maxAmount = max
        apply(filter, minText, maxText)
        dismiss()
    }

    private var kindIndex: Binding<Int> {
        Binding(
            get: { TransactionFilter.Kind.allCases.firstIndex(of: filter.kind) ?? 0 },
            set: { filter.kind = TransactionFilter.Kind.allCases[$0] })
    }

    /// 'All tags' then one chip per tag in provider order; a selected tag's
    /// chip clears the filter when tapped again. No haptic (Flutter).
    private var tagChips: some View {
        FlowLayout(spacing: Metrics.spacingS) {
            tagChip("All tags", selected: filter.tagId == nil) { filter.tagId = nil }
            ForEach(Array(model.tags.enumerated()), id: \.offset) { _, tag in
                let selected = filter.tagId.map { $0.utf16.elementsEqual(tag.id.utf16) } ?? false
                tagChip(tag.name, selected: selected) { filter.tagId = selected ? nil : tag.id }
            }
        }
    }

    /// A filter chip (REDESIGN_PLAN 4.7): selected in the selection fill
    /// with a check, otherwise outlined in the card border.
    private func tagChip(_ name: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if selected {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .medium)).accessibilityHidden(true)
                }
                Text(name).textStyle(.labelSmall)
            }
            .foregroundStyle(selected ? BudgieColor.selectionText : BudgieColor.textSecondary)
            .padding(.horizontal, 12)
            .padding(.vertical, Metrics.spacingS)
            .background(selected ? BudgieColor.selectionFill : Color.clear, in: Capsule())
            .overlay(Capsule().strokeBorder(selected ? BudgieColor.selectionBorder : BudgieColor.cardBorder, lineWidth: 1))
            .frame(minWidth: Metrics.touchTarget, minHeight: Metrics.touchTarget)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// The search field (`hp:1654-1695`) in the field style (REDESIGN_PLAN
/// 4.1): field fill, radius 16, 1pt card border (2pt accent while focused),
/// a clear button, and keyboard dismissal within reach while editing.
private struct SearchField: View {
    @Binding var text: String
    let showsClear: Bool

    @FocusState private var focused: Bool
    @Environment(\.dynamicTypeSize) private var textSize

    /// `rowTitle` at w400 for the hint.
    private static let hint = TextSpec(face: .gabaritoRegular, size: 15, height: 1.25, relativeTo: .body)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusL, style: .continuous)
        HStack(spacing: 0) {
            if textSize.isAccessibilitySize {
                Color.clear.frame(width: 12, height: 1)
            } else {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(BudgieColor.textSecondary)
                    .frame(width: 48)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            TextField(
                "Search descriptions", text: $text,
                prompt: Text(textSize.isAccessibilitySize ? "Search" : "Search descriptions")
                    .font(Self.hint.font()).foregroundStyle(BudgieColor.textSecondary)
            )
            .textStyle(.rowTitle)
            .foregroundStyle(BudgieColor.textPrimary)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .textInputAutocapitalization(.never)
            .onSubmit { focused = false }
            .focused($focused)
            // A pinned field must not take half of the list's proposed height.
            .frame(minHeight: 44)
            .accessibilityLabel("Search descriptions")
            .accessibilityIdentifier("flow.all.search")
            if focused {
                Button { focused = false } label: {
                    if textSize.isAccessibilitySize {
                        Image(systemName: "keyboard.chevron.compact.down").font(.title3)
                    } else {
                        Text("Done").textStyle(.captionStrong)
                    }
                }
                .foregroundStyle(BudgieColor.accent)
                .buttonStyle(InlineActionStyle())
                .accessibilityLabel("Done")
                .accessibilityHint("Dismiss keyboard")
                .accessibilityIdentifier("ledger.done")
            }
            if showsClear {
                Button {
                    text = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(BudgieColor.textSecondary)
                        .frame(width: 48, height: 48)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
            } else {
                Color.clear.frame(width: 12, height: 1)
            }
        }
        .frame(minHeight: 56)
        .fixedSize(horizontal: false, vertical: true)
        // The rest of the field focuses it; the text field keeps its own
        // touches (caret, selection menu).
        .background(FocusArea(shape: shape) { focused = true })
        .overlay(
            shape.strokeBorder(
                focused ? BudgieColor.accent : BudgieColor.cardBorder,
                lineWidth: focused ? Metrics.borderThick : Metrics.borderThin))
    }
}

/// A field's fill, which focuses the field when tapped outside its text
/// field (the padding, the icon or the label); placed behind the text field
/// so the text field's own touches never reach it.
private struct FocusArea<S: Shape>: View {
    let shape: S
    let focus: () -> Void

    var body: some View {
        shape.fill(BudgieColor.fieldFill)
            .contentShape(shape)
            .onTapGesture(perform: focus)
            .accessibilityHidden(true)
    }
}

/// `_buildFilterButton` (`hp:1749-1812`): min height 56, field fill,
/// radius 16, leading glyph, small label over the value, trailing chevron.
/// Light haptic.
private struct FilterButton: View {
    let label: String
    let value: String
    let symbol: String
    let action: () -> Void

    /// `rowSubtitle` at 11.
    private static let labelText = TextSpec(face: .gabaritoRegular, size: 11, height: 1.25, relativeTo: .caption2)

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Metrics.radiusL, style: .continuous)
        HapticButton(action: action) {
            HStack(spacing: 0) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(BudgieColor.textSecondary)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: Metrics.spacingXXS) {
                    Text(label).textStyle(Self.labelText).foregroundStyle(BudgieColor.textSecondary)
                    Text(value)
                        .textStyle(.rowTitle)
                        .foregroundStyle(BudgieColor.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, Metrics.spacingS)
                Image(systemName: "chevron.down")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(BudgieColor.textSecondary)
                    .padding(.leading, Metrics.spacingXS)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 56)
            .background(BudgieColor.fieldFill, in: shape)
            .overlay(shape.strokeBorder(BudgieColor.cardBorder, lineWidth: 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        // On the Button itself, so VoiceOver keeps its activation.
        .accessibilityLabel(label)
        .accessibilityValue(value)
    }
}

// MARK: - Picker sheet

private struct PickerOption {
    let title: String
    let selected: Bool
}

/// The 'SELECT CATEGORY' / 'SELECT MONTH' sheets (`hp:1847-2017`) in the
/// sheet pattern (REDESIGN_PLAN 4.3): the eyebrow, then the options as rows
/// in a card with hairlines between them (selected: bold, accent check). A
/// pick calls `onPick` and closes the sheet. Sized to its content, at most
/// 9/16 of the screen (Material's default); `maxListHeight` caps the list
/// (months: 320).
private struct PickerSheet: View {
    let title: String
    let options: [PickerOption]
    let maxListHeight: CGFloat?
    let onPick: (Int) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.sheetHostHeight) private var hostHeight
    @State private var headerHeight: CGFloat = 0
    @State private var listHeight: CGFloat = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title)
                .textStyle(.eyebrow)
                .foregroundStyle(BudgieColor.textSecondary)
                .accessibilityAddTraits(.isHeader)
                .padding(EdgeInsets(top: 12, leading: Metrics.pageHorizontal + 4, bottom: 12, trailing: Metrics.pageHorizontal))
                .frame(maxWidth: .infinity, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .onGeometryChangeCompat { headerHeight = $0.height }
            GlowCard(padding: 0) {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(options.indices, id: \.self) { index in
                            if index > 0 { Hairline() }
                            OptionRow(
                                title: options[index].title, selected: options[index].selected, boldWhenSelected: true,
                                hidesCheckFromVoiceOver: false, fillsWidth: true, explicitLabel: true,
                                identifier: "flow.all.option"
                            ) {
                                onPick(index)
                                dismiss()
                            }
                        }
                    }
                    .padding(.horizontal, Metrics.spacingM)
                    .padding(.vertical, Metrics.spacingXXS)
                    .onGeometryChangeCompat { listHeight = $0.height }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: maxListHeight)
            }
            .padding(EdgeInsets(top: 0, leading: Metrics.pageHorizontal, bottom: Metrics.spacingM, trailing: Metrics.pageHorizontal))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .budgieSheetChrome()
        .presentationDetents([detent])
    }

    /// Handle, header, the card (list plus its border) and 16, at most 9/16
    /// of the screen; the system adds the bottom safe area. Until measured,
    /// the default-size header (12 + eyebrow + 12) and the rows (48pt, 1pt
    /// hairlines, 2 + 2) stand in, so the sheet opens at its final height.
    private var detent: PresentationDetent {
        let header = headerHeight > 0 ? headerHeight : 12 + 14 + 12
        let rows = listHeight > 0 ? listHeight : CGFloat(options.count) * 49 - 1 + 4
        let natural = BudgetSheetLayout.handleHeight + header + min(rows, maxListHeight ?? .infinity) + 2 + Metrics.spacingM
        return .height(min(natural, hostHeight * 9 / 16))
    }
}

/// A pinned 48pt header in the page background so scrolled rows hide behind
/// it, holding a left-aligned mono pill.
private struct DateHeader: View {
    let title: String

    var body: some View {
        Text(title)
            .textStyle(.monoLabel)
            .foregroundStyle(BudgieColor.textSecondary)
            .padding(.horizontal, Metrics.spacingM)
            .padding(.vertical, Metrics.spacingXS)
            .background(BudgieColor.chipSurface, in: Capsule())
            .overlay(Capsule().strokeBorder(BudgieColor.cardBorder, lineWidth: 1))
            .padding(.horizontal, Metrics.pageHorizontal)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .background(BudgieColor.background)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: - Row

/// A row like Home's Recent activity: the category's 40pt tile, the title
/// with an inline recurrence glyph, "Category • Mon d" and the signed amount
/// (income in `income`, expenses in `textPrimary`).
private struct TransactionRow: View {
    @Environment(AppModel.self) private var model
    let row: LedgerRow
    let formatter: MoneyFormatter
    let onTap: () -> Void

    var body: some View {
        let record = row.record
        let isIncome = record.type == .income
        let info = model.categoryInfo(named: record.category, type: record.type)
        let amount = MonthListCopy.rowAmount(record, formatter: formatter)

        Button(action: onTap) {
            TransactionRowLayout(
                titleLines: nil,
                title: record.description, isRecurring: record.isRecurring,
                subtitle: MonthListCopy.rowSubtitle(record), amount: row.flowAmountText(formatter),
                amountColor: isIncome ? BudgieColor.income : BudgieColor.textPrimary
            ) {
                IconTile(category: info)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        // On the Button itself, so VoiceOver keeps its activation.
        .accessibilityLabel(
            "\(record.description.isEmpty ? "Transaction" : record.description), \(isIncome ? "income" : "expense") \(amount), category \(record.category), on \(DartDateFormat.yMMMMd(record.date))"
                + (record.isRecurring ? ", recurring" : "")
        )
        .accessibilityHint("Double tap to edit, swipe left to delete")
    }
}
