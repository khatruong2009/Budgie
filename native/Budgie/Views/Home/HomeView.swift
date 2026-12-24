import BudgieCore
import SwiftUI

/// The Home tab (`SpendingPage`, spending_page.dart:448-686): header with
/// the month pill and its wheel panel, the cash-flow ring, the income and
/// expense tiles, safe to spend, budgets and recent activity, with the add
/// and voice actions in a reserved inset.
/// Everything is read from `model.ledger` except safe to spend, whose Core
/// calculation takes the transactions.
struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var textSize
    @State private var sheet: HomeSheet?
    @State private var monthPanelOpen = false
    @State private var page: HomePage?
    @State private var openSchedulesAfterDismissal = false
    /// A category picked in the quick-expense sheet; its form opens once
    /// that sheet has been dismissed.
    @State private var pendingQuickCategory: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                HomeMonthPanel(expanded: monthPanelOpen)
                if showWelcome {
                    welcome
                } else if let data = model.data {
                    content(data)
                } else {
                    ProgressView().padding(.top, 48)
                }
            }
        }
        .background(BudgieColor.background)
        .toolbar(.hidden, for: .navigationBar)
        .navigationDestination(item: $page) { destination in
            switch destination {
            case .transactions(let month): TransactionsView(initialMonth: month, calendar: model.calendar)
            case .recurring: RecurringView()
            case .imports: SettingsView(importsOnly: true)
            }
        }
        .floatingActionInset(visible: !showWelcome) {
            FloatingActionStack {
                GlowFab(label: "Add transaction") {
                    sheet = .add(.expense)
                } longPress: {
                    sheet = .quickExpense
                }
                GlowFab(symbol: "mic.fill", size: 48, label: "Add by voice") {
                    model.pendingAdd = .voice
                }
                .accessibilityIdentifier("home.voice")
            }
        }
        .sheet(item: $sheet, onDismiss: openPendingQuickCategory) { item in
            switch item {
            case .add(let type):
                TransactionFormView(mode: .add(type))
            case .addExpense(let category):
                TransactionFormView(mode: .add(.expense), initialCategory: category)
            case .trend(let type, let month):
                HomeTrendSheet(type: type, month: month)
            case .breakdown:
                if let data = model.data {
                    SafeToSpendSheet(breakdown: estimate(data), formatter: model.moneyFormatter) {
                        openSchedulesAfterDismissal = true
                        sheet = nil
                    }
                }
            case .quickExpense:
                QuickExpenseSheet { pendingQuickCategory = $0 }
            case .edit(let record):
                TransactionFormView(mode: .edit(record))
            }
        }
    }

    private func openPendingQuickCategory() {
        if openSchedulesAfterDismissal {
            openSchedulesAfterDismissal = false
            page = .recurring
        }
        guard let category = pendingQuickCategory else { return }
        pendingQuickCategory = nil
        sheet = .addExpense(category: category)
    }

    private var showWelcome: Bool {
        model.needsFirstEntry && DartCalendar.isSameMonth(model.selectedMonth, model.now)
    }

    private var welcome: some View {
        VStack(spacing: Metrics.spacingM) {
            GlowCard {
                VStack(alignment: .leading, spacing: Metrics.spacingM) {
                    Text("Start your budget")
                        .textStyle(.pageTitle).foregroundStyle(BudgieColor.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("home.welcome")
                    Text("Add your first entry to see this month’s cash flow and spending estimate.")
                        .textStyle(.bodyMedium).foregroundStyle(BudgieColor.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GlowFab(label: "Add expense") { sheet = .add(.expense) } longPress: { sheet = .quickExpense }
                        .environment(\.floatingActionAxis, .horizontal)
                        .accessibilityIdentifier("Add transaction")
                    PillButton(title: "Add income", symbol: "plus", color: BudgieColor.income, minHeight: 48) {
                        sheet = .add(.income)
                    }
                    .accessibilityIdentifier("home.first.income")
                    Button { model.pendingAdd = .voice } label: {
                        Label("Add by voice", systemImage: "mic.fill")
                            .textStyle(.rowTitle).foregroundStyle(BudgieColor.accent)
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .accessibilityIdentifier("home.voice")
                }
            }
            .padding(.horizontal, Metrics.pageHorizontal)
            BudgetsSection(firstEntry: true)
            Button { page = .imports } label: {
                Label("Import a backup or CSV", systemImage: "doc.badge.plus")
                    .textStyle(.rowTitle).foregroundStyle(BudgieColor.accent)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("home.import")
            .padding(.horizontal, Metrics.pageHorizontal)
        }
        .padding(.vertical, Metrics.spacingM)
    }

    private var quietMonth: some View {
        VStack(spacing: Metrics.spacingS) {
            Text("No entries in \(DartDateFormat.yMMMM(model.selectedMonth))")
                .textStyle(.cardTitle).foregroundStyle(BudgieColor.textPrimary)
            if !DartCalendar.isSameMonth(model.selectedMonth, model.now) {
                ReturnToCurrentMonth()
            }
        }
        .multilineTextAlignment(.center)
        .padding(Metrics.spacingM)
    }

    // MARK: - Header

    private var header: some View {
        BudgieHeader(showLogo: true, centerTrailing: true) {
            MonthPill(label: DartDateFormat.yMMMM(model.selectedMonth)) {
                // Explicit, so the sections below move with the panel.
                Motion.animate(Motion.easeInOut(0.25), reduceMotion: reduceMotion) { monthPanelOpen.toggle() }
            }
            .accessibilityIdentifier("home.monthPill")
        } accessory: {
            NavigationLink {
                SettingsView()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: Metrics.iconS, weight: .medium))
                    .foregroundStyle(BudgieColor.textSecondary)
                    // The glyph's 36pt slot is unchanged; the tap area is
                    // the 44pt minimum, centred on it.
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .accessibilityLabel("Settings")
            .accessibilityIdentifier("home.settings")
        }
    }

    // MARK: - Sections

    private func estimate(_ data: FinancialData) -> SafeToSpendBreakdown {
        Signpost.ui.withIntervalSignpost("home.safeToSpend") {
            SafeToSpend.calculate(
                transactions: data.transactions, templates: data.templates, budgetLimits: data.budgetLimits,
                savingsGoals: data.savingsGoals, month: model.selectedMonth, asOf: model.reportingDay,
                wallClock: model.now, calendar: model.calendar)
        }
    }

    @ViewBuilder
    private func content(_ data: FinancialData) -> some View {
        let calendar = model.calendar
        let month = model.selectedMonth
        let formatter = model.moneyFormatter
        let totals = model.ledger.summary(forMonth: month)
        let previous = HomeSummary.previousMonth(of: month, calendar: calendar)
        let previousTotals = model.ledger.summary(forMonth: previous)
        let previousName = DartDateFormat.MMMM(previous)
        let breakdown = estimate(data)

        // The six months ending at the selected one, oldest first.
        let trend = (0..<6).map { model.ledger.summary(forMonth: calendar.date(month.fields.year, month.fields.month - 5 + $0)) }

        if totals.transactionCount == 0 {
            quietMonth
        } else {
            HomeHero(income: totals.income, expenses: totals.expenses, formatter: formatter)
        }

        let layout = textSize >= .xxLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            HapticButton(action: { sheet = .trend(.income, month) }) {
                FlowChip(
                    label: "Income", amount: totals.income, trend: trend.map(\.income), line: BudgieColor.income,
                    delta: previousTotals.income == 0 ? nil : HomeSummary.percentDelta(current: totals.income, previous: previousTotals.income),
                    goodWhenUp: true, previousMonthName: previousName, priorHasRows: previousTotals.transactionCount > 0,
                    currentHasRows: totals.transactionCount > 0, formatter: formatter)
            }
            .accessibilityHint("Shows six months of income")
            .accessibilityIdentifier("home.income")
            HapticButton(action: { sheet = .trend(.expense, month) }) {
                FlowChip(
                    label: "Expenses", amount: totals.expenses, trend: trend.map(\.expenses), line: BudgieColor.spent,
                    delta: previousTotals.expenses == 0 ? nil : HomeSummary.percentDelta(current: totals.expenses, previous: previousTotals.expenses),
                    goodWhenUp: false, previousMonthName: previousName, priorHasRows: previousTotals.transactionCount > 0,
                    currentHasRows: totals.transactionCount > 0, formatter: formatter)
            }
            .accessibilityHint("Shows six months of expenses")
            .accessibilityIdentifier("home.expenses")
        }
        .buttonStyle(PressScaleStyle())
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.spacingM)

        SafeToSpendCard(breakdown: breakdown, formatter: formatter) { sheet = .breakdown }
            .padding(.horizontal, Metrics.pageHorizontal)
            .padding(.top, 12)

        // Applies its own page padding.
        BudgetsSection()
            .padding(.top, Metrics.sectionGap)

        VStack(alignment: .leading, spacing: 12) {
            SectionHeader(title: "Recent activity", link: "See all", linkAccessibilityLabel: "See all transactions") {
                page = .transactions(month)
            }
            Text("Latest across all dates").textStyle(.caption).foregroundStyle(BudgieColor.textSecondary)
                .frame(maxWidth: .infinity, alignment: .leading)
            RecentActivityCard(rows: model.ledger.recent(3), formatter: formatter) { sheet = .edit($0) }
        }
        .padding(.horizontal, Metrics.pageHorizontal)
        .padding(.top, Metrics.sectionGap)
    }
}

/// The page Home and Flow push from SEE ALL. Pushed by item, never with
/// `navigationDestination(isPresented:)`: that form rebuilt the pushed page
/// each time an accessibility client read the screen, which kept the main
/// thread busy under XCUITest (see UI_SPEC "Shell").
private enum HomePage: Hashable {
    case transactions(DartDateTime)
    case recurring
    case imports
}

struct ReturnToCurrentMonth: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        Button("Return to this month") { model.selectMonth(model.now) }
            .textStyle(.noteStrong).foregroundStyle(BudgieColor.accent)
            .buttonStyle(InlineActionStyle())
            .accessibilityIdentifier("reporting.currentMonth")
    }
}

/// Home's sheets, one at a time.
enum HomeSheet: Identifiable {
    case add(TransactionType)
    /// The expense form with a category from the quick-expense sheet.
    case addExpense(category: String)
    case breakdown
    case trend(TransactionType, DartDateTime)
    case quickExpense
    /// A Recent activity row's edit form, as SEE ALL opens it.
    case edit(TransactionRecord)

    var id: String {
        switch self {
        case .add(let type): "add-\(type.rawValue)"
        case .addExpense(let category): "add-expense-\(category)"
        case .breakdown: "breakdown"
        case .trend(let type, _): "trend-\(type.rawValue)"
        case .quickExpense: "quick-expense"
        case .edit(let record): "edit-\(record.id)"
        }
    }
}
