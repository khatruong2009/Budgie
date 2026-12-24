import SwiftUI
import WidgetKit

/// Reads the cash flow value the app writes to the shared app group.
enum CashFlowStore {
  static func read(for date: Date) -> WidgetShared.Balance? {
    guard let defaults = UserDefaults(suiteName: WidgetShared.appGroup) else { return nil }
    return WidgetShared.balance(in: defaults, month: monthKey(for: date))
  }

  /// Always Gregorian: the key must match what the Dart side writes from
  /// DateTime.now(), regardless of the device calendar setting.
  private static var gregorian: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone.current
    return calendar
  }

  static func monthKey(for date: Date) -> String {
    let components = gregorian.dateComponents([.year, .month], from: date)
    return String(format: WidgetShared.monthKeyFormat, components.year ?? 0, components.month ?? 0)
  }

  static func startOfNextMonth(after date: Date) -> Date {
    gregorian.dateInterval(of: .month, for: date)?.end
      ?? date.addingTimeInterval(24 * 60 * 60)
  }
}

/// The widget target cannot use `BudgieColor` (it lives in the app target), so
/// this builds the tokens it needs from the shared `PaletteHex` values,
/// resolved by the widget's colour scheme: "Paper" in light mode, "Midnight"
/// in dark mode.
struct WidgetPalette {
  let colorScheme: ColorScheme

  private func pick(light: UInt32, dark: UInt32) -> Color {
    Color(hex: colorScheme == .dark ? dark : light)
  }

  /// `BudgieColor.card`.
  var background: Color { pick(light: PaletteHex.card.light, dark: PaletteHex.card.dark) }
  var textPrimary: Color { pick(light: PaletteHex.textPrimary.light, dark: PaletteHex.textPrimary.dark) }
  var textSecondary: Color { pick(light: PaletteHex.textSecondary.light, dark: PaletteHex.textSecondary.dark) }
  var accent: Color { pick(light: PaletteHex.accent.light, dark: PaletteHex.accent.dark) }
  var onAccent: Color { pick(light: PaletteHex.onAccent.light, dark: PaletteHex.onAccent.dark) }
  var income: Color { pick(light: PaletteHex.income.light, dark: PaletteHex.income.dark) }
  var danger: Color { pick(light: PaletteHex.danger.light, dark: PaletteHex.danger.dark) }
  /// Fills behind a white label (4.5:1 or better on both).
  var incomeFixed: Color { pick(light: PaletteHex.incomeFixed.light, dark: PaletteHex.incomeFixed.dark) }
  var expenseFixed: Color { pick(light: PaletteHex.expenseFixed.light, dark: PaletteHex.expenseFixed.dark) }
}

/// Logo + cash flow strip shown at the top of the Quick Add widget.
struct BudgieWidgetHeader: View {
  let cashFlow: WidgetShared.Balance?

  @Environment(\.colorScheme) private var colorScheme

  private var palette: WidgetPalette { WidgetPalette(colorScheme: colorScheme) }

  var body: some View {
    HStack(spacing: 6) {
      Image("BudgieLogo")
        .resizable()
        .scaledToFit()
        .frame(width: 18, height: 18)
        .accessibilityHidden(true)
      Spacer(minLength: 4)
      if let amount = cashFlow {
        WidgetCashFlowText(balance: amount)
      } else {
        Text("Budgie")
          .font(.system(size: 13, weight: .semibold, design: .monospaced))
          .foregroundColor(palette.textSecondary)
      }
    }
  }

}

/// The month's cash flow in whole units, or bullets when balances are hidden.
struct WidgetCashFlowText: View {
  let balance: WidgetShared.Balance

  @Environment(\.colorScheme) private var colorScheme

  private var palette: WidgetPalette { WidgetPalette(colorScheme: colorScheme) }

  var body: some View {
    if balance.hidden {
      // Neutral colour: income/danger would still tell the sign.
      Text(balance.text)
        .font(.system(size: 13, weight: .semibold, design: .monospaced))
        .foregroundColor(palette.textSecondary)
        .lineLimit(1)
        .accessibilityLabel("Balance hidden")
    } else {
      Text(balance.text)
        .privacySensitive()
        .font(.system(size: 13, weight: .semibold, design: .monospaced))
        .foregroundColor(balance.isNegative ? palette.danger : palette.income)
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
  }
}

/// Shared by both widgets: the month's cash flow and the Hide balances flag.
struct BudgetWidgetEntry: TimelineEntry {
  let date: Date
  let cashFlow: WidgetShared.Balance?
}

struct BudgetWidgetProvider: TimelineProvider {
  private func entry(_ date: Date = Date()) -> BudgetWidgetEntry {
    BudgetWidgetEntry(date: date, cashFlow: CashFlowStore.read(for: date))
  }

  func placeholder(in context: Context) -> BudgetWidgetEntry { entry() }

  func getSnapshot(in context: Context, completion: @escaping (BudgetWidgetEntry) -> Void) { completion(entry()) }

  func getTimeline(in context: Context, completion: @escaping (Timeline<BudgetWidgetEntry>) -> Void) {
    let now = Date()
    completion(Timeline(entries: [entry(now)], policy: .after(CashFlowStore.startOfNextMonth(after: now))))
  }
}

struct BudgetQuickActionsEntryView: View {
  var entry: BudgetWidgetProvider.Entry

  @Environment(\.colorScheme) private var colorScheme

  private let incomeURL = URL(string: "budgetapp://add-income")!
  private let expenseURL = URL(string: "budgetapp://add-expense")!

  private var palette: WidgetPalette { WidgetPalette(colorScheme: colorScheme) }

  var body: some View {
    VStack(spacing: 8) {
      BudgieWidgetHeader(cashFlow: entry.cashFlow)
      actionButton(
        title: "Income", symbol: "plus", color: palette.incomeFixed, destination: incomeURL)
      actionButton(
        title: "Expense", symbol: "chevron.down", color: palette.expenseFixed,
        destination: expenseURL)
    }
    .widgetBackground(palette.background)
  }

  private func actionButton(title: String, symbol: String, color: Color, destination: URL)
    -> some View
  {
    Link(destination: destination) {
      HStack(spacing: 6) {
        Image(systemName: symbol)
          .font(.system(size: 13, weight: .heavy))
        Text(title)
          .font(.system(size: 14, weight: .bold))
          .lineLimit(1)
          .minimumScaleFactor(0.8)
      }
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .background(
        RoundedRectangle(cornerRadius: 14, style: .continuous)
          .fill(color)
      )
      .foregroundColor(.white)
    }
    .buttonStyle(.plain)
  }
}

struct BudgetQuickActionsWidget: Widget {
  let kind: String = "BudgetQuickActions"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BudgetWidgetProvider()) { entry in
      BudgetQuickActionsEntryView(entry: entry)
    }
    .configurationDisplayName("Budget Quick Add")
    .description("Add income or expense from your home screen.")
    .supportedFamilies([.systemSmall])
  }
}

struct BudgetVoiceAddEntryView: View {
  var entry: BudgetWidgetProvider.Entry

  @Environment(\.colorScheme) private var colorScheme

  private var palette: WidgetPalette { WidgetPalette(colorScheme: colorScheme) }

  var body: some View {
    VStack(alignment: .leading, spacing: 0) {
      header
      Spacer(minLength: 0)
      Text("Speak a transaction")
        .font(.system(size: 15, weight: .bold))
        .foregroundColor(palette.textPrimary)
        .lineLimit(2)
        .minimumScaleFactor(0.8)
      Text("Budgie")
        .font(.system(size: 12))
        .foregroundColor(palette.textSecondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .widgetBackground(palette.background)
  }

  @ViewBuilder private var header: some View {
    if let amount = entry.cashFlow {
      ViewThatFits(in: .horizontal) {
        HStack(alignment: .top, spacing: 0) {
          microphone(size: 52)
          Spacer(minLength: 4)
          WidgetCashFlowText(balance: amount).fixedSize()
        }
        // Reserve the full width for long currency strings without
        // displacing the two-line action below the header.
        VStack(alignment: .leading, spacing: 4) {
          WidgetCashFlowText(balance: amount)
          microphone(size: 34)
        }
      }
    } else {
      microphone(size: 52)
    }
  }

  private func microphone(size: CGFloat) -> some View {
    Image(systemName: "mic.fill")
      .font(.system(size: size * 24 / 52))
      .foregroundColor(palette.onAccent)
      .frame(width: size, height: size)
      .background(Circle().fill(palette.accent))
      .accessibilityHidden(true)
  }
}

struct BudgetVoiceAddWidget: Widget {
  let kind: String = "BudgetVoiceAdd"

  var body: some WidgetConfiguration {
    StaticConfiguration(kind: kind, provider: BudgetWidgetProvider()) { entry in
      BudgetVoiceAddEntryView(entry: entry)
        .widgetURL(URL(string: "budgetapp://voice-add")!)
    }
    .configurationDisplayName("Voice Add")
    .description("Speak a transaction and review it before saving.")
    .supportedFamilies([.systemSmall])
  }
}

extension View {
  /// The widget's flat Paper / Midnight background.
  func widgetBackground(_ color: Color) -> some View {
    containerBackground(for: .widget) { color }
  }
}
