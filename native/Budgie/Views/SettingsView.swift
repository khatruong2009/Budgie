import BudgieCore
import SwiftUI

/// Settings (Flutter's "More" tab, `settings_page.dart:579-911`), pushed
/// from the Home gear (D2): the title sits in the navigation bar beside the
/// back button, then the brand card and the APPEARANCE, PERSONALIZATION,
/// PRIVACY, DATA and ABOUT cards.
///
/// Differences from Flutter (PARITY_GAPS): turning App lock on asks for
/// Face ID / the passcode first (Flutter locks at once); ABOUT also lists
/// Data diagnostics and Licences.
struct SettingsView: View {
    @Environment(AppModel.self) var model
    var importsOnly = false

    @State private var destination: Destination?
    @State private var choice: Choice?
    @State private var notice: String?
    /// The DATA row whose work is running (Flutter's `_isExporting`,
    /// `_isImporting`, `_isBackingUp`, `_isRestoring`): from the tap until
    /// its toast, through the share sheet, picker and confirmation.
    @State var dataTask: DataTask?
    /// Whether the page is on screen: an export that finishes after it was
    /// left is not shared (its file is deleted).
    @State var isVisible = false
    /// What the document picker is choosing a file for. One `.fileImporter`
    /// serves both imports (a second one on the same view is ignored).
    @State var importKind: ImportKind?
    @State var showsImporter = false
    @State var confirmation: Confirmation?

    var body: some View {
        ScrollView {
            if let data = model.data {
                if importsOnly {
                    importOptions(data)
                } else {
                    content(data)
                }
            }
        }
        .background(BudgieColor.background)
        // The system title names the screen (VoiceOver, the back button of
        // pushed pages) but is not drawn: the 26pt title sits at the
        // leading edge instead.
        .navigationTitle(importsOnly ? "Import" : "Settings")
        .budgieInlineBar()
        .toolbar {
            ToolbarItem(placement: .principal) {
                Color.clear.frame(width: 1, height: 1).accessibilityHidden(true)
            }
            SettingsBarTitle {
                // Capped so the largest text sizes cannot push it past the
                // bar or into the back button.
                Text(importsOnly ? "Import" : "Settings")
                    .textStyle(.pageTitle)
                    .foregroundStyle(BudgieColor.textPrimary)
                    .fixedSize()
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .navigationDestination(item: $destination) { $0.view }
        .sheet(item: $choice) { choiceSheet($0) }
        .fileImporter(
            isPresented: $showsImporter, allowedContentTypes: (importKind ?? .backup).contentTypes, allowsMultipleSelection: false,
            onCompletion: picked, onCancellation: finishDataTask
        )
        // A scrim tap closes it like Cancel.
        .budgieDialog(item: Binding(get: { confirmation }, set: { if $0 == nil { closeConfirmation() } })) {
            confirmationDialog($0)
        }
        .onAppear { isVisible = true }
        .onDisappear { isVisible = false }
        .alert("App lock", isPresented: Binding(isPresent: $notice)) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(notice ?? "")
        }
    }

    // MARK: - Page

    private func importOptions(_ data: FinancialData) -> some View {
        VStack(alignment: .leading, spacing: Metrics.spacingM) {
            Text("Import transactions from a CSV, or restore a complete Budgie backup. You’ll review the file before making changes.")
                .textStyle(.bodyMedium).foregroundStyle(BudgieColor.textSecondary)
                .padding(.horizontal, Metrics.pageHorizontal)
            section("Choose a file", rows: [csvSampleRow, importCSVRow, importBackupRow])
        }
        .padding(.vertical, Metrics.spacingL)
        .budgieContentColumn()
    }

    private func content(_ data: FinancialData) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsBrandCard()
                .padding(EdgeInsets(top: 20, leading: Metrics.pageHorizontal, bottom: 0, trailing: Metrics.pageHorizontal))
            section("Appearance", rows: [AnyView(SettingsThemeRow(selection: themeSelection))])
            section("Personalization", rows: personalizationRows(data))
            section("Privacy", rows: privacyRows(data.appSettings))
            section("Data", rows: dataRows(data))
            section("About", rows: aboutRows)
        }
        .padding(.bottom, Metrics.spacingL)
        .budgieContentColumn()
    }

    private func personalizationRows(_ data: FinancialData) -> [AnyView] {
        let settings = data.appSettings
        let activeCategories = data.categories.filter { !$0.isArchived }.count
        return [
            AnyView(SettingsRow(
                symbol: "square.on.circle", color: BudgieColor.accent, title: "Categories",
                subtitle: "\(activeCategories) active · custom names, icons, and order",
                identifier: "settings.categories",
                action: { destination = .categories }
            )),
            AnyView(SettingsRow(
                symbol: "sparkles", color: BudgieColor.info, title: "Tags & rules",
                subtitle: Self.tagRuleCounts(tags: data.tags.count, rules: data.rules.count),
                identifier: "settings.tagsRules",
                action: { destination = .tagsAndRules }
            )),
            AnyView(SettingsRow(
                symbol: "repeat", color: BudgieColor.accent, title: "Recurring transactions",
                subtitle: recurringSubtitle(data.templates.filter(\.isActive)),
                identifier: "settings.recurring",
                action: { destination = .recurring }
            )),
            AnyView(SettingsRow(
                symbol: "banknote", color: BudgieColor.income, title: "Currency",
                subtitle: SettingsOptions.currencyLabel(settings.baseCurrencyCode),
                identifier: "settings.currency",
                action: { choice = .currency }
            )),
            AnyView(SettingsRow(
                symbol: "globe", color: BudgieColor.info, iconSize: SettingsGlyph.full, title: "Number format",
                subtitle: SettingsOptions.localeLabel(settings.localeOverride),
                identifier: "settings.numberFormat",
                action: { choice = .locale }
            )),
        ]
    }

    private func privacyRows(_ settings: AppSettings) -> [AnyView] {
        let delay = SettingsOptions.lockTimeoutLabel(settings.autoLockTimeoutSeconds)
        var rows: [AnyView] = [
            AnyView(SettingsToggleRow(
                symbol: "lock", color: BudgieColor.accent, iconSize: SettingsGlyph.full, title: "App lock",
                subtitle: settings.appLockEnabled ? "Lock after \(delay)" : "Require device authentication",
                isOn: lockBinding, identifier: "settings.appLock"))
        ]
        // Inserted and removed without animation, as in Flutter.
        if settings.appLockEnabled {
            rows.append(AnyView(SettingsRow(
                symbol: "timer", color: BudgieColor.info, iconSize: SettingsGlyph.full, title: "Lock delay", subtitle: delay,
                identifier: "settings.lockDelay",
                action: { choice = .lockDelay }
            )))
        }
        rows.append(AnyView(SettingsToggleRow(
            symbol: "eye.slash", color: BudgieColor.warning, title: "Hide balances",
            subtitle: "Hide amounts in summaries, lists and widgets. Editors ask before showing saved amounts. Exports include values.", isOn: hideBinding, identifier: "settings.hideBalances")))
        rows.append(AnyView(SettingsRow(
            symbol: "mic", color: BudgieColor.info, title: "Voice entry",
            subtitle: "Sends your recording, its transcript, today’s date and your category names to OpenAI.",
            identifier: "settings.voiceDisclosure", action: nil, trailing: { EmptyView() })))
        return rows
    }

    static func tagRuleCounts(tags: Int, rules: Int) -> String {
        "\(tags) tag\(tags == 1 ? "" : "s") · \(rules) rule\(rules == 1 ? "" : "s")"
    }

    private var csvSampleRow: AnyView {
        AnyView(SettingsRow(
            symbol: "tablecells", color: BudgieColor.info, title: "CSV format and sample",
            subtitle: "See the five columns in order and save an example",
            identifier: "settings.csvSample",
            action: dataTask == nil ? { choice = .csvSample } : nil
        ))
    }

    private var importCSVRow: AnyView {
        AnyView(SettingsRow(
            symbol: "arrow.up.to.line", color: BudgieColor.info, iconSize: SettingsGlyph.small,
            title: "Import from CSV", subtitle: "Add transactions from a five-column .csv file",
            busy: dataTask == .importCSV, busyLabel: DataTask.importCSV.busyLabel,
            identifier: "settings.importCSV",
            action: dataTask == nil ? { pickFile(.csv) } : nil
        ))
    }

    private var importBackupRow: AnyView {
        AnyView(SettingsRow(
            symbol: "arrow.counterclockwise.circle", color: BudgieColor.danger,
            title: "Restore backup", subtitle: "Replaces current data with a Budgie .json backup",
            busy: dataTask == .importBackup, busyLabel: DataTask.importBackup.busyLabel,
            identifier: "settings.importBackup",
            action: dataTask == nil ? { pickFile(.backup) } : nil
        ))
    }

    /// Only one file operation may run at a time.
    private func dataRows(_ data: FinancialData) -> [AnyView] {
        // What the export writes (Flutter `transactions.length`), current
        // as soon as a row is added (the ledger index rebuilds later).
        let transactionCount = data.readableTransactionCount
        func unlessBusy(_ action: @escaping () -> Void) -> (() -> Void)? { dataTask == nil ? action : nil }
        return [
            AnyView(SettingsRow(
                symbol: "arrow.down.to.line", color: BudgieColor.income, iconSize: SettingsGlyph.small,
                title: "Export as CSV", subtitle: "\(transactionCount) transaction\(transactionCount == 1 ? "" : "s") · Includes amounts even when hidden",
                busy: dataTask == .exportCSV, busyLabel: DataTask.exportCSV.busyLabel,
                identifier: "settings.exportCSV",
                action: unlessBusy(exportCSV)
            )),
            csvSampleRow,
            importCSVRow,
            AnyView(SettingsRow(
                symbol: "doc.badge.arrow.up", color: BudgieColor.income,
                title: "Save backup file", subtitle: "One JSON file with data, settings and hidden amounts. No automatic sync.",
                busy: dataTask == .exportBackup, busyLabel: DataTask.exportBackup.busyLabel,
                identifier: "settings.exportBackup",
                action: unlessBusy(exportBackup)
            )),
            importBackupRow,
        ]
    }

    /// Version (no action), then the Swift-only pages: what was loaded,
    /// the fonts' licences, and the debug design gallery.
    private var aboutRows: [AnyView] {
        var rows: [AnyView] = [
            AnyView(SettingsRow(
                symbol: "info.circle", color: BudgieColor.textSecondary, tile: BudgieColor.versionTile,
                iconSize: SettingsGlyph.full, title: "Version",
                subtitle: "Budgie \(AppModel.appVersion)", action: nil, trailing: { EmptyView() })),
            AnyView(SettingsRow(
                symbol: "list.bullet.rectangle", color: BudgieColor.textSecondary, tile: BudgieColor.versionTile,
                title: "Data diagnostics", subtitle: "What this device loaded",
                identifier: "settings.diagnostics",
                action: { destination = .diagnostics }
            )),
            AnyView(SettingsRow(
                symbol: "doc.text", color: BudgieColor.textSecondary, tile: BudgieColor.versionTile,
                title: "Licences", subtitle: "Fonts (SIL Open Font License)",
                identifier: "settings.licences",
                action: { destination = .licences }
            )),
        ]
        #if DEBUG
        rows.append(AnyView(SettingsRow(
            symbol: "paintpalette", color: BudgieColor.textSecondary, tile: BudgieColor.versionTile,
            title: "Design gallery", subtitle: "Debug builds only",
            action: { destination = .designGallery })))
        #endif
        return rows
    }

    /// An eyebrow and its card (inset 20, 8 below the eyebrow): the rows
    /// 16 from the card's sides, a hairline between rows.
    private func section(_ title: String, rows: [AnyView]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            SettingsEyebrow(title: title)
            GlowCard(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(rows.indices, id: \.self) { index in
                        if index > 0 { Hairline() }
                        rows[index]
                    }
                }
                .padding(.horizontal, Metrics.spacingM)
                .padding(.vertical, Metrics.spacingXXS)
            }
            .padding(EdgeInsets(top: Metrics.spacingS, leading: Metrics.pageHorizontal, bottom: 0, trailing: Metrics.pageHorizontal))
        }
    }

    /// `_recurringSubtitle` (sp:913-917): the count and the first three
    /// active descriptions, in list order.
    private func recurringSubtitle(_ active: [RecurringTemplate]) -> String {
        if active.isEmpty { return "No active recurring transactions" }
        return "\(active.count) active · \(active.prefix(3).map(\.description).joined(separator: ", "))"
    }

    // MARK: - Controls

    private var themeSelection: Binding<Int> {
        Binding(
            get: { ThemeMode.allCases.firstIndex(of: model.themeMode) ?? 2 },
            set: { model.setThemeMode(ThemeMode.allCases[$0]) })
    }

    /// Turning the lock on authenticates first and keeps this session
    /// unlocked; turning it off needs nothing. The switch stays on while the
    /// prompt is up and goes back off only if it fails.
    private var lockBinding: Binding<Bool> {
        Binding(
            get: { model.appLockEnabled || model.isEnablingAppLock },
            set: { enable in
                guard enable else {
                    Task { await model.setAppLockEnabled(false) }
                    return
                }
                guard !model.isEnablingAppLock else { return }
                model.isEnablingAppLock = true
                Task {
                    switch await DeviceAuth.authenticate(reason: "Turn on App Lock") {
                    case .success:
                        model.sessionUnlocked = true
                        await model.setAppLockEnabled(true)
                    case .failed: break
                    case .unavailable: notice = "Set a passcode in the Settings app to use App Lock."
                    }
                    model.isEnablingAppLock = false
                }
            })
    }

    private var hideBinding: Binding<Bool> {
        Binding(
            get: { model.data?.appSettings.hideBalances == true },
            set: { hidden in Task { await model.setHideBalances(hidden) } })
    }

    // MARK: - Sheets

    private enum Choice: String, Identifiable {
        case currency, locale, lockDelay, csvSample
        var id: String { rawValue }
    }

    @ViewBuilder
    private func choiceSheet(_ choice: Choice) -> some View {
        let settings = model.data?.appSettings
        switch choice {
        case .csvSample:
            CSVSampleSheet()
        case .currency:
            SettingsChoiceSheet(
                title: "Base currency", choices: SettingsOptions.currencies, current: settings?.baseCurrencyCode ?? "USD",
                explanation: "This changes the currency shown in Budgie and its widgets. Existing amounts keep their numeric value.",
                sample: { code in
                    let example = MoneyFormatter(currencyCode: code, locale: settings?.localeOverride).format(1234.56)
                    return "\(code) · \(example)"
                }
            ) { await model.setBaseCurrency($0) }
        case .locale:
            SettingsChoiceSheet(
                title: "Number format", choices: SettingsOptions.locales, current: settings?.localeOverride,
                explanation: "Choose how currency, decimals and thousands appear. Match device currently uses English (United States).",
                sample: { locale in
                    MoneyFormatter(currencyCode: settings?.baseCurrencyCode ?? "USD", locale: locale).format(1234.56)
                }
            ) {
                await model.setLocaleOverride($0)
            }
        case .lockDelay:
            SettingsChoiceSheet(
                title: "Lock delay", choices: SettingsOptions.lockDelays, current: settings?.autoLockTimeoutSeconds ?? 60
            ) { await model.setAutoLockTimeoutSeconds($0) }
        }
    }

    // MARK: - Destinations

    private enum Destination: Hashable {
        case categories, tagsAndRules, recurring, diagnostics, licences
        #if DEBUG
        case designGallery
        #endif

        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .categories: CategoriesView()
            case .tagsAndRules: TagsRulesView()
            case .recurring: RecurringView()
            case .diagnostics: DiagnosticsView()
            case .licences: LicencesView()
            #if DEBUG
            case .designGallery: DesignGalleryView()
            #endif
            }
        }
    }
}

/// The page title as a leading navigation bar item, without the bar's own
/// glass capsule around it (iOS 26).
private struct SettingsBarTitle<Content: View>: ToolbarContent {
    @ViewBuilder var content: () -> Content

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            ToolbarItem(placement: .topBarLeading, content: content)
                .sharedBackgroundVisibility(.hidden)
        } else {
            ToolbarItem(placement: .topBarLeading, content: content)
        }
    }
}
