# MVP UI spec (Phase 4)

Views are thin: they read `AppModel` (`@Environment(AppModel.self)`) and call
its async methods. They never touch `FinancialStore`, JSON, preferences or
files. Money is shown with `model.moneyFormatter` (a port of the Flutter
formatter: same symbols, rounding and "Match device" = en_US); the other
money, date and persistence rules are in `FULL_APP_PLAN.md` section 3.

Visual language: native SwiftUI (List/Form, NavigationStack, sheets) with
the owner-approved redesign of 2026-10-03 (PARITY_GAPS "Visual redesign"):
one layout in both modes, flat cards (no glows), "Paper" colours in light
mode and "Midnight" colours in dark mode. Tokens live in
`Budgie/DesignSystem/Tokens/Colors.swift`:

| Token | Light (Paper) | Dark (Midnight) |
|---|---|---|
| background | `#F3EFE6` | `#07090D` |
| card | `#FBF9F4` | `#11151C` |
| textPrimary | `#1A1A17` | `#EEF1F5` |
| textSecondary | `#5C584F` | `#9AA3B2` |
| accent (links, selection, add button) | `#1D6646` | `#B3ADFF` |
| income (and money kept) | `#1D6646` | `#5EE6B0` |
| spent (charts) | `#A63D24` | `#FF8B7B` |
| danger | `#A63D24` | `#FF8B7B` |
| warning | `#7E5300` | `#FFC861` |
| featureFill (Safe to spend, Goals summary) | `#1A1A17` | `#10231F` |
| selectionFill (month chips, segments) | `#1A1A17` | lilac 16% |
| fieldFill (text fields, form rows) | `#F3EFE6` | `#0B0E14` |
| switchOn (Toggle tint) | `#1D6646` | `#5EE6B0` |
| scrim (behind dialogs) | ink 38% | black 55% |

Every text token reaches WCAG AA (4.5:1) on every surface it sits on
(`ColorContrastTests`).

Monospaced digits (`.monospacedDigit()`) for amounts. Respect Dynamic Type
and VoiceOver labels on every control. No third-party packages.

Text styles (`TextSpec` + `.textStyle`, `DesignSystem/Typography`) reproduce
Flutter's line box as the app renders it: every line is
`round(size * height)` points (SkParagraph rounds each line), and the
leading over the faces' natural 1.2 x size is split evenly above and below
(Material's `Typography` sets `leadingDistribution: even`, which the
`AppTypography` styles inherit), so one line of `bodyMedium` (15 / 1.5) is
23pt and a breakdown row 35pt. The modifier also removes SwiftUI's
round-up of a Text's height to the pixel grid.

## Shell

Native `TabView` (Liquid Glass on iOS 26+, accent tint) with five tabs, each
in its own `NavigationStack`: Home (`dollarsign.circle`), Worth
(`chart.line.uptrend.xyaxis`), Goals (`flag`), Spend (`chart.pie`), Flow
(`chart.bar`). Tab roots hide the navigation bar and draw a `BudgieHeader`;
pushed pages keep the system bar and back gesture. Settings is pushed from
the gear in the Home header. Recurring is available under Settings >
Personalization and from the forecast breakdown. Home and Flow push the
same searchable Transactions page with different starting dates.

Home, Worth and Goals reserve an opaque action band above the native tab
bar. In a wide rail layout they reserve a separate column. The main action
has a visible verb in the band, with an independent microphone on Home.
An empty page offers the action inline once. Row titles use 16pt Gabarito
and supporting text starts at 13pt, scaled by Dynamic Type. Transaction
rows keep the amount on the right and wrap long names; only accessibility
text sizes move it below the text. Spend category rows do the same. Numeric
labels keep their sign, currency code and digits together on one line.
Home, Flow and Transactions show a net within half a cent of zero as
an unsigned zero. The underlying ledger retains the original precision.

Pages are pushed with a `NavigationLink` or `navigationDestination(item:)`,
never `navigationDestination(isPresented:)`. With `isPresented` the stack
re-installs the pushed page (a fresh root view in its hosting controller)
whenever the tab root's preferences are re-derived, and an accessibility
client re-derives them on every read of the screen. Each re-install
updates the navigation bar, which the client reads again, so under
XCUITest the first SEE ALL push re-rendered its page about 200 times a
second for up to a minute (budgie-uia.55).

While `model.hasUnsavedChanges`, the tab content moves down to make room
for `UnsavedChangesBanner`. The red strip reads "Some changes are not
saved to this device yet." and has a separate Retry button that calls
`model.retrySaves()`. At accessibility sizes the status reads "Unsaved
changes". VoiceOver retains the full explanation.
`model.pendingAdd` (from quick actions, widget, deep links) opens the add
sheet preset to income or expense, or (`.voice`) the voice flow, over the
current tab, once the data is
ready, App Lock is passed and onboarding is done (`takePendingAdd()`); until
then it stays queued. As Flutter pushes the form on the root navigator, it
opens on top of whatever is presented (a Home sheet, an edit form or its
date picker, a Goals or Worth dialog, an alert) and leaves that untouched
underneath; a route arriving while a form is open stacks another, except a
`.voice` route while a voice flow is up, which is taken and dropped (one
voice flow at a time, as Flutter's `_voiceFlowActive`; the presenter tracks
the latest voice host weakly, so a refused or finished one leaves nothing
behind). One
presenter, `AddFormPresenter`, handles every route: from the key window's
topmost presented controller it presents, unanimated, a transparent
`.overFullScreen` host whose SwiftUI root shows the form as a normal
`.sheet` and dismisses itself when the sheet goes. A voice route shows the
recording sheet in that one sheet, whose content is then replaced in place
by the prefilled form (never a second presentation, so the host is not torn
down between the two). A route is taken only
when there is a controller to present from; while one is mid-transition it
stays queued and is retried every 150ms, so no route is lost or blocks the
next. The screens beneath are hidden from VoiceOver while the host is up.
Toasts float in their own window above the app's (`ToastWindow`), so a
toast posted by a form opened over a sheet shows over that sheet.

Dialogs (`budgieDialog`, centred or bottom) float over a dimmed scrim in a
full-screen cover. A scrim tap closes the dialog unless its content sets
`budgieDialogDismissDisabled` (while a write is awaited) or the keyboard is
showing, hiding or changing height: the keyboard moves the card, so such a
tap was aimed at the card (e.g. its Add button) and is ignored.

## Home (spec archive/full-app/02; Flutter `spending_page.dart`)

- Header: logo, month pill (`DartDateFormat.yMMMM(model.selectedMonth)`),
  Settings gear. The pill opens a panel with a year stepper (D13) and a
  five-row month drum always bound to `model.selectedMonth`.
- After a verified empty load, Home offers a one-tap expense, income, voice,
  a category limit and a direct route to the CSV and backup pickers. An
  empty historical month offers a return to the current month. A load
  failure, unreadable rows, pending writes or a restore do not qualify.
- The hero pairs a signed two-decimal cash flow amount with a compact
  spent/kept ring. It names a surplus, shortfall or actual break-even
  month. Floating-point noise below half a cent reads as zero. Amounts
  settle in 380 ms, immediately with Reduce Motion or an accessibility
  text size. VoiceOver reads one final value. The chips open six calendar months of exact amounts,
  distinguish no entries from zero, and avoid a percentage with no base.
- The estimate keeps Flutter’s full-timestamp cutoff at the beginning of
  the effective day. Its card shows the total and daily allowance to
  cents, names the remaining days or closed month, and gives the cutoff
  time and count when entries are excluded. The sheet explains the reserve
  and opens the excluded rows with time, type, category and amount. Each row opens the normal transaction editor. The
  cutoff advances with `model.reportingDay`, including within a month.
  Upcoming recurring bills links to the existing schedule list.
  A 44pt Close target (`safe.close`) also dismisses the detail at any
  text size.
- When there are more than two limits, Home initially shows the highest
  used shares. Pairs stack at XX Large. Expansion restores the full
  spending order. The picker,
  edit and add paths remain available. The limit sheet scrolls, expands
  for short screens or large type and confirms removal.
- Recent activity uses the newest three rows across all dates. Tapping
  edits. See all starts at the named month. Long-press Add for quick
  expense categories. The microphone follows the same disclosure as
  the quick action, link and widget.
- The settings gear keeps its 36pt glyph slot but its tap area is 44 x 44pt
  (the label's frame and content shape, centred on the glyph).
- UI-test identifiers: `home.monthPill`, `home.monthPanel.prevYear`,
  `home.monthPanel.nextYear`, `home.monthPanel.year` (the year stepper),
  `home.monthWheel` (the adjustable "Month" element, value = month name),
  `home.safeToSpend` (the card), `home.budgets.row.<category>` (a budget row),
  `home.budgets.add` (the card's "Add a budget" row),
  `budgets.picker.<category>` (a tile in the Edit / Add pickers),
  `budgets.limit.field`, `budgets.limit.save`, `budgets.limit.remove` (the
  limit sheet).

## Transaction form (sheet, D5)

Card-styled sheet. Fields: type toggle (Expense/Income), Amount (validated
on Add/Update: "Amount is required" / "Please enter a valid number" /
"Amount must be greater than 0"; Dart `double.tryParse` forms plus the
locale decimal separator; non-finite rejected), Description (trimmed;
empty saves "Transaction"), Category, Date and Tags (when any exist).
As in the Flutter form, a new transaction's date is
`model.now` (with time) unless the user picks a day, stored as
`calendar.date(y, m, d)`; editing keeps the stored date unless a new one is
picked. The first three categories for the chosen type in the user’s
order appear just below Category as shortcuts for new manual entries.
The selected category wraps in its row. The footer repeats it alongside
the full date with a date-picker action. A pinned footer limits the
duplicate name to two lines.
VoiceOver always reads it in full. Fields and actions scroll together
on short screens or at large sizes. Scrolling the form dismisses the
keyboard to uncover more fields. The scrollbar flashes on opening unless
Reduce Motion is on. No fade covers the tags above the footer.
Add expense, Add income and Update use the accent. A substantial unsaved
draft blocks swipe dismissal and asks before discarding. Save waits for verification. A failure closes the form
and leaves the mutation in memory for Retry. A verified add outside the
selected month shows its destination. See Toasts for the in-month receipt.

The matcher still runs on amount and description edits. `EntryRuleSelection`
tracks overrides separately for category and tags. A quick category and
the two fields of an existing record start protected. A rule can fill
untouched fields. The form shows the rule, its category and its proposed
tags, including when applying it would clear tags. Long tag names wrap.
Undo and Apply rule let the user accept or reverse a suggestion. The form
explains a necessary category reset after a type switch. When a category
belongs to both types, only the visible choice can carry over. Each type
remembers its own manual correction. An edited transaction can be deleted
with confirmation or used as a schedule draft.

Prefill mode (`.prefill(VoiceDraft)`, the confirmation after a voice entry;
Flutter's `prefill`): an add seeded from the draft. Type, description and
category come from the draft; Amount is `toStringAsFixed(2)` only when the
draft's amount is above zero (a zero, negative or `-0.0` amount leaves the
field empty, so Add says "Amount is required"); the date is the draft's
exact value, time of day included, saved as is unless the user picks a day
(then midnight of that day). A draft category that is not in the active
picker list is kept as an extra menu row and saved, as Flutter keeps and
saves a prefill category. The first suggestion uses the raw voice amount
before rounding. Edits recheck the match and preserve manual corrections.
A type switch uses a compatible category or the new type's fallback, then
looks for a match of that type. The prefilled form allows changing the
type, hides “Make this recurring” and blocks swipe dismissal. Cancel asks
before discarding edits. Add remains an explicit action.

The title and type selector reflow. Date rows switch to a column when
needed. Numeric inputs provide Done. Invalid fields receive focus and an
announcement. An invalid nonempty amount also offers Clear amount, which
keeps the keyboard focused for the replacement. The action stack scrolls
with the fields at accessibility
sizes or in compact height. On other phones the action area stays above
the keyboard. The recurring form keeps its pattern and day wheels.

## Sheets, dialogs and empty states (redesign)

- Sheets: `.budgieSheetChrome()` (card fill, 1pt top border, radius 30, a
  38 x 5 handle in `hairline`); title in `TextSpec.sheetTitle` (24
  ExtraBold) with an optional 14pt secondary blurb; content in cards
  (list rows with hairlines) or the feature card (`.featureCard()`); a
  full-width filled pill (52pt) for the primary action, an outlined pill
  for the secondary. Safe to spend shows its total on the feature card
  above the six breakdown rows (mono values: income in `income`, zeros in
  `textSecondary`, expenses in `textPrimary`). When a fold moves a sheet
  sideways or changes its width (the Duo in Book puts it in the leading
  half), its content ignores taps for 0.8s, so a tap meant for the scrim
  can't pick a row that moved under it.
- `floatingActionInset` reserves an opaque bottom row above the tabs.
  The primary action uses a labeled pill and Home places the 48pt mic
  to its right with a 12pt gap. In regular width with a vertical rail
  (`toolbarVerticalEdge` on iOS 27.1+) the controls use a trailing
  column. A change in placement replays the entrance unless Reduce
  Motion is on.
- Dialogs: `budgieDialog` cards over the `scrim` token, one plain drop
  shadow for every dialog (the glow API is gone); title in `sheetTitle`;
  fields on `fieldFill`; Cancel outlined in `textPrimary`, the primary
  filled.
- Empty states: `EmptyStateView`, a card with a 1.5pt dashed border
  (`textTertiary` 60%), radius 22, padding 36 / 24: a 72pt tile (accent
  12%, `danger` for `.error`) with a 32pt symbol, the title 21 ExtraBold,
  the message 15 secondary (max 280 wide), an optional 48pt filled pill
  with a plus (`actionIdentifier` names it). Home's Recent activity uses a
  compact version (48pt tile, the message only). Flow's empty chart
  messages stay inline in their cards.

## Home screen widgets (BudgetWidgets)

The extension cannot use `BudgieColor`: a private palette in
`BudgetWidgets.swift` repeats the token values and follows the widget's
colour scheme; the container background is `card` (`#FBF9F4` /
`#11151C`). Quick actions (small): the logo (18pt) and the month's cash
flow in whole units (two decimals for nonzero amounts below one unit,
system monospaced 13 SemiBold, `income`, `danger`
when negative, bullets when balances are hidden) over two equal buttons
(radius 14, `incomeFixed` / `expenseFixed`, white 14 Bold "Income" /
"Expense"), linking to `budgetapp://add-income` / `add-expense`. Voice add
(small): a 52pt accent circle with the mic in `onAccent`, the same cash
flow text top-trailing (omitted when none is stored), "Speak a
transaction" and "Budgie". If the balance cannot fit beside the microphone
at its natural size, it gets the full width with a 34pt microphone below.
Both use the same formatted balance. The
legacy keys, widget kinds, families and links are unchanged. New optional
currency metadata and neutral fallback are described in MIGRATION_SPEC §11.1.
The extension does not bundle Gabarito or Spline Sans Mono,
so it uses the system fonts.

## Reporting month and transaction search

Home, Spend and Flow use the same reporting month. It starts with the
current month on launch. Home and Spend change it explicitly. Flow uses
it as the end of the chart window. At rollover, a dashboard showing the
previously current month follows the clock. A historical selection stays
put, even if the last entry in it is deleted. Worth snapshots and goal
deadlines are independent.

The Home and Flow previews say “Latest across all dates” and open the
selected entry for editing. See all from Home starts with the reporting
month, including an empty month. See all from Flow starts on All dates.
Both open the [same ledger](#transactions-from-home-and-flow).
Search filters belong only to the pushed page and never change a tab.

## Spend (spec archive/full-app/04 section 1.1; Flutter `category_page.dart`)

`SpendView` (`Views/Spend/`) uses the reporting month above. Changing it
clears the slice and expanded tail. `CategoryBreakdown.build` runs once per render from the
ledger's month summaries (no transaction scan).

- Header: `BudgieHeader` with a `MonthPill` (`yMMMM`, hidden with no
  months). The pill opens `SpendMonthSheet`: card fill, 26pt top corners
  with the border along the top only, 40x4 grabber, "Select month", one
  56pt row per month with data (`yMMMM`, newest first, the list capped at
  320pt), the selected row accent with a check. Picking closes the sheet
  and clears the slice and tail. Haptics: light (pill), selection (open),
  selection (pick).
- The Share view offers Add expense when empty and a way back to this
  month for a past or future selection. Limits shows all budgeted categories,
  including those with zero spending. A separate list shows spending in
  active categories without a limit. Each row opens its limit editor.
  The month pill moves below the title when space is tight. The header
  and selector scroll with the page at larger sizes and in landscape.
- Donut (`DonutChart`, 240pt, D16 `Canvas` from `DonutGeometry`): the
  accent glow is a filled blurred circle behind the ring, so it tints the
  band inside it and the gaps; the centre disc is the page background.
  The ring sweeps in over 500 ms (Flutter `easeOut`) on first appearance
  and on a month change only (the ring is keyed by month), instant under
  Reduce Motion. The whole square takes taps; `DonutGeometry.tap` selects,
  deselects or ignores, and the selection haptic plays only on a change.
  Centre: "SPENT", whole-unit total and the delta pill, or the selected
  slice's name, value and percent. VoiceOver: one adjustable element,
  "Spending by category", valued "Spent $X, up 12% vs August" or
  "<name>, <amount>, <percent>"; swipe up/down selects slices.
- The first six ranked rows retain the category icon and rank colour.
  The amount shows cents. Each 6pt track and percentage use the category
  share of the month’s full spending. The grouped tail uses the same
  denominator. A second line distinguishes no limit, exactly at limit,
  remaining money and overage. Tap a row for its transactions, or expand
  the tail to see all categories. Accessibility text moves the donut
  explanation outside the plot.
- Drill-in (`CategoryTransactionsView`): system back bar with the
  category as title, the tinted "TOTAL SPENT" card (two decimals, text
  glow, `MMMM yyyy` and count pills, 56pt tile at standard sizes),
  "TRANSACTIONS", then the month's expense rows of that exact category
  name, newest first. The summary and rows scroll together so enlarged
  amounts never compete with the first row for space. Rows tap
  to edit and swipe to delete (awaited, then "Transaction deleted" or the
  save-failed toast). Colour and icon follow the category's current rank;
  with no rows left it shows "No Transactions" under the card.
- State (month, slice, tail, pushed drill-in) survives tab switches.
- Accessibility identifiers: `spend.monthPill`, `spend.monthSheet`,
  `spend.month.<yyyy-MM>`, `spend.donut`, `spend.row.<rank>`,
  `spend.tail`, `spend.showLess`, `spend.empty`, `spend.drillIn.summary`,
  `spend.drillIn.row`.
## Flow (spec archive/full-app/04; Flutter `history_page.dart` `HistoryPage`)

`Views/Flow/`. Every figure comes from `model.ledger` through
`CashFlowMath` (no transaction scans); money through `model.moneyFormatter`
(Hide balances masks amounts and badges, never percentages or shapes).

- With no transactions a short explanation and Add transaction replace
  the charts. Otherwise the picker chooses up to 3, 6 or 12 months with
  entries, default 6. The summary states the actual count, both endpoint
  years and the reporting cutoff. Only the metric strip and bars use this
  range. The average divides by the count of active months. When no month
  qualifies, the page explains that rather than displaying zero metrics.
- The two metrics stack at larger sizes. The leading insight precedes
  net cash flow. When more exist, one button expands the other cards.
- The custom bar plot uses `CashFlowMath.barLayout` and its original
  baseline. Each column includes the year and is at least 44pt wide.
  Longer series scroll horizontally. Accessibility sizes use a stack of
  labelled amounts instead. Each opens the exact month detail sheet.
  The sheet has a Close button (`flow.monthDetail.close`) beside its title
  and removes the decorative tile at accessibility sizes.
- Income and expense comparisons use year and amount labels directly on
  each series. The prior-year fill has a dedicated contrast token. A
  missing month shows “No entries” and omits the comparison delta.
- The trend still uses twelve consecutive calendar months and the
  `CashFlowMath` curve, with gaps drawn at zero. All Flow and Worth trend
  lines limit the vertical tangent to half of the smaller adjacent change
  and flatten at a reversal, keeping each segment between its two actual
  values. View monthly amounts
  lists each signed net or “No entries”. VoiceOver also reads the dates
  and amounts of the endpoints. Motion follows Reduce Motion.
- Preview rows edit the selected entry. See all opens all dates.
- Accessibility identifiers: `flow.rangePill`, `flow.range.3|6|12`,
  `flow.metric.avgSaved`, `flow.metric.savingsRate`, `flow.netCashFlow`,
  `flow.bar.<yyyy-MM>`, `flow.yoy`, `flow.trend`, `flow.preview.row`,
  `flow.preview.empty`; SEE ALL is the button "See all transactions".

### Flow: Insights (Flutter `LocalInsightsSection`, local_insights_section.dart)

`FlowInsightsSlot` (FlowView.swift) and `InsightCard` (InsightCard.swift);
cards from `model.insights` (BudgieCore `InsightEngine`, limit 3).

- The section starts with one insight, offers expansion and ends with "Calculated privately on this device · Not financial advice"
  (caption, text tertiary, no inset). No cards: the slot takes no space.
- Card: plain `GlowCard` (no tap): 40pt `IconTile` in the severity colour
  (urgent danger, warning warning, positive income, info accent), 12, a
  column of headline (rowTitle, primary), 4, explanation (rowSubtitle,
  secondary), 8, suggested action (caption, severity colour), all wrapping
  without limits; trailing `Menu` with a bold 17pt `ellipsis` (SF Symbols
  draw about 18% larger, so it matches the 24pt `more_horiz`, as the
  Categories rows) in a 48pt box (Flutter's 48pt IconButton, top-aligned),
  items "Snooze for 30 days" and "Dismiss" (fixed order, no icons, no
  destructive role). At accessibility text sizes the tile sits above the
  text, which takes the card's full width, and the menu stays top trailing
  level with the tile (as RecurringCard stacks; beside the fixed tile and
  menu the text column breaks words). Icons (D3):
  pace `speedometer`, monthly change `chart.line.uptrend.xyaxis`, unusual
  `bell.badge.fill` (Material `notification_important`, a bell), savings
  rate `banknote`, recurring `repeat`, under budget `hand.thumbsup.fill`,
  goal `flag.fill`, negative flow `chart.line.downtrend.xyaxis`, duplicate
  `doc.on.doc`.
- A menu pick acts at once: no confirmation, no undo, no haptic, no
  animation (Flutter has none, so Reduce Motion changes nothing). Every
  card with that id goes (ids can repeat; cards are keyed by position) and
  the next candidate fills in when the recomputation lands.
- Data: `AppModel` recomputes `insights` off the main thread (a generation
  counter drops stale results) when an engine input changed: the stored
  transaction, budget-limit or goal rows, the selected month, the ids the
  preferences exclude now, or the calendar day. It checks on every `data`
  change, month change, dismiss and snooze, and when Flow appears or the
  scene becomes active (the clock ends snoozes and moves budget pace); a
  net worth, settings, tag or rule edit, or the first Flow visit after
  launch, computes nothing. Untouched row arrays compare in O(1); the
  engine's lists are derived inside the detached task. The first cards are
  computed in the bootstrap before `.ready`. The slot's refreshes sit on
  one container, so switching between no cards and cards does not rerun
  them. The dismissed/snoozed ids are
  the two `flutter.local_insights_*` preferences, loaded after the
  protected-data wait and written synchronously like the theme mode (never
  the store, the retry banner or the backup). Money formatting, Hide
  balances, currency and locale do not apply (the copy has no amounts).
- VoiceOver: the tile and the three texts are one element with the actions
  "Snooze for 30 days" and "Dismiss"; the menu is a separate button
  "Insight options" (value: the headline); the header has the header trait.
  Dynamic Type through `TextSpec`.
- Accessibility identifiers: `flow.insights` (section), `flow.insight.card`
  and `flow.insight.menu` (each card), `flow.insight.snooze`,
  `flow.insight.dismiss`.
## Transactions from Home and Flow

The common ledger keeps Search descriptions visible when scrolling, with
the year, date scope and Filters nearby. At accessibility sizes, the
shorter Search prompt and keyboard dismissal icon leave space for the query.
All dates clears only dates.
Filters opens type, category, optional tags, inclusive custom dates and
minimum and maximum amount. Active choices can be removed individually.
Clear filters resets the query, dates and all other criteria. A missing
result provides the same recovery action.

`TransactionFilter` combines conditions with AND, including the existing
UTF-16 description match. Summaries include every match, including rows
beyond the current page. Results are grouped under pinned calendar days,
newest first. Load more adds 50 and a changed filter resets the page size.
Tapping a row opens its editor. Swiping left or using the VoiceOver
Delete action requires confirmation. The result set and totals depend
only on the filter and ledger revision. Editing never changes the scope.
`model.moneyFormatter` respects Hide balances in rows, totals and chips.

## Worth (spec archive/full-app/05; Flutter `net_worth_page.dart` `NetWorthPage`)

`Views/Worth/`. Totals, rows and history come from the Core net worth
queries on `model.data`; every mutation is an awaited `AppModel` call
(failure: the save-failed toast). Money through `model.moneyFormatter`
(Hide balances masks the hero, legend, row amounts, hover card and the
delta pill's amount; never percentages, share labels, the chart shape or
the category names). Saved editor amounts require a deliberate reveal.

- Empty (`!model.hasNetWorthEntries`): `BudgieHeader("Net worth")`, then 56
  below a card with a 56pt accent trend tile, "No net worth accounts yet",
  "Create your first asset or liability to start tracking net worth over
  time." and a single “Add account” action.
- Page order: header, month strip, hero (padding 24, 16, 24, 0), 24, growth
  card, 16, split card, 24, toggle, 16, accounts (horizontal padding 20),
  followed by the reserved account action area.
- Month strip (D13): the shared `MonthStrip` over
  `model.netWorthAvailableMonths`, bound to `model.selectedNetWorthMonth`; a
  tap ticks and awaits `model.selectNetWorthMonth` (also for the selected
  chip, as Flutter).
- Hero: `NetWorthText.heroEyebrow`, then `RollingAmount` in heroMedium,
  leading, rolling `formatSigned(netWorth, 0 digits)` (rounded, base
  currency, D6) with a green (>= 0) / rose text glow at .35; VoiceOver
  "Net worth -$1,234.56". Delta pill (`NetWorthText.deltaPill`) when
  `netWorthChange(forMonth:)` is non-nil.
- Growth shows the date range through the latest update, independent of the
  selected balance month. Max explains the 24-point limit. Older updates
  grouped by month are identified. `SegmentedPills` uses 6M / 1Y / Max (`NetWorthGrowthRange`,
  default 1Y, page state) over `netWorthHistory(limit: 24)` oldest first;
  a Canvas plot drawn like fl_chart: `NetWorthChartScale.growth`, index x
  (`points`), grid at `gridLines`, 9pt glow + area gradient from the
  topmost spot + 3pt line through `CashFlowMath.trendControlPoints`
  (smoothness 0.28), end / selected dots; axis labels at
  `growthAxisLabelIndices`. A 150ms long press scrubs (`nearestSpot`, x
  only, 48pt) with a selection tick per spot and the hover card at
  `hoverAlignment`; lifting clears it. Same-length data changes animate
  150ms linear (none under Reduce Motion). VoiceOver: "Net worth growth",
  a summary value, swipe up / down steps through the points.
- Split card: `SplitGlowBar(splitFraction)` (flex via `splitFlex`) over the
  Assets / Liabilities legend (whole units).
- Toggle: Flutter's two chips (accent fill + glow when selected), page
  state, default Assets; the FAB adds on the active side.
- Accounts: `netWorthEntries(forMonth:type:)` rows in a `GlowListCard`
  (`NetWorthAccountIcon` symbol on a 44pt tile tinted by type, name,
  `NetWorthText.rowShare`, exact amount, `rowChange` coloured by
  `changeIsFavorable`, 6pt share bar), or "No assets tracked for March
  2026." Tap: light haptic, opens the editor for the selected month.
  The visible History button sits alongside the date of the snapshot that
  supplied the amount, even when carried forward. A long press still offers
  Edit Balance (the same editor), View History (pushes
  `AccountHistoryView(entryID:)`), Delete Account ("Delete account?",
  `NetWorthText.deleteAccountMessage`, Cancel / destructive Delete).
  VoiceOver activates Edit and offers View History and Delete Account as
  actions. No carry-forward control (Flutter has none;
  `carryNetWorthMonthForward` stays Core-only).
- Editor: `budgieDialog(padding: 0)` with the type glow; banner (type
  tile, "Add account" / "Edit account", `yMMMM` of the balance month,
  close), then balance first so it stays in view above the number pad:
  the "Balance" `.amount` `BudgieField` (VoiceOver "Asset balance" /
  "Liability balance"; `NetWorthAmountInput` sanitize and prefill), the
  `.inline` "Account name" field and a labelled Asset / Liability selector.
  The full-width Balance month button scrolls an inline month grid into
  view (1970 to this month). The grid uses four, three or two columns
  depending on text size. On short screens and at XX Large or above,
  the banner and actions scroll with the fields. Validation returns
  focus to the first invalid field with “Name is required” or “Enter
  a valid balance”. While saving, the scrim and buttons are disabled.
  The editor waits for `addNetWorthEntry` or `updateNetWorthEntry` with
  the selected month before closing.
- Accessibility identifiers: `worth.add` (empty and populated), `worth.history.open.<name>`,
  `worth.hero`, `worth.delta`, `worth.growth`, `worth.growth.range`,
  `worth.growth.chart`, `worth.split`, `worth.toggle.assets`,
  `worth.toggle.liabilities`, `worth.accounts.empty`,
  `worth.account.<name>` (rows), `worth.editor`, `worth.editor.asset`,
  `worth.editor.liability`, `worth.editor.month`, `worth.editor.close`,
  `worth.editor.cancel`, `worth.editor.save`; the fields are the text
  fields "Account name" and "Asset balance" / "Liability balance".

## Worth: account history (Flutter `_AccountHistoryPage`)

`AccountHistoryView(entryID:)`, pushed from a Worth row's View History
(system back, D2). Reads `model.netWorthEntry(id:)` and
`NetWorthAccountHistory` over `model.netWorthEntryHistory(id:)` on every
change, so it is live; every value is all-time, independent of the
selected month.

- The navigation bar has a short History title. The `pencil` edit
  button opens the Worth editor (`AccountEditorDialog`) at
  `model.selectedNetWorthMonth`. The trash button confirms "Delete account?"
  with `NetWorthText.deleteAccountMessage`, Cancel and a destructive Delete.
  The app awaits the write, shows `.saveFailed` if it fails and pops the
  page when the account is gone.
- Scroll content padding (20, 8, 20, 32) inside the safe area (clears the
  tab bar). Blocks: hero, 16, stat cards, 16, trend card, 24, timeline
  header, 12, timeline.
- The hero shows the full account name, the last update, the account type
  and the latest balance in a GlowCard. The account name can wrap and the
  icon yields space at larger sizes. Chips for snapshot count, change
  versus prior and overall change wrap with 8pt gaps.
- Stat cards: CURRENT / PEAK (account colour), LOW (text colour),
  `formatCompact`, '—' when there is no history. They stack at XL and above.
- Trend card: empty 'No chart data yet for {name}.' (200pt). Otherwise
  'Trend' with the dates including years and the latest compact chip, then the
  chart: 176pt plot + 24pt titles, `NetWorthChartScale.account` with index
  x (`points`; one snapshot drawn at 0 and 1), grid at `gridLines`, glow
  line 9pt 35%, area 35% to 0 from the highest spot, main line 3pt, round
  caps, bounded fl_chart cubic (`CashFlowMath.trendControlPoints`,
  `curveSmoothness` 0.28) only when more than two snapshots, last dot
  #F2F2FA with a 3pt 50% ring. Titles: `accountAxisLabelIndices`, `trendAxisLabel`,
  monoAxis secondary, kept within the plot width with crowded middle
  labels omitted. Accessibility sizes show the range above the plot and
  rely on the dated timeline below it for individual points. Touch: while a
  finger is down, the `nearestSpot` (x only, 48pt) gets fl_chart's default
  indicators and one tooltip (yMMMd over `formatSigned`, chip surface,
  radius 4, 16pt above the spot, clamped inside the plot); lifting clears it.
- Timeline: 'Timeline' + `NetWorthText.entryCount`; empty 'Add updates to
  this account to build a balance timeline.'; else one list card, newest
  first with a calendar tile where it fits, yMMMd over jm, `formatSigned` over the compact
  delta from the next older update (green when good for the type), and a
  48pt trash button, disabled (tertiary) when only one update is left.
  Trash (or the row's VoiceOver Delete action) confirms "Delete balance
  update?" / `NetWorthText.deleteSnapshotMessage` / Cancel, destructive
  Delete. The app awaits `deleteNetWorthSnapshot`. A failed write shows
  `.saveFailed`. No haptics (as Flutter).
- Account gone while open: 'Account deleted' empty state, no edit or delete
  button.
- Money through `model.moneyFormatter` (Hide balances masks the hero,
  chips, stat cards, pill, tooltip, rows and the chart's VoiceOver value).
- UI-test identifiers: `worth.history` (scroll view), `worth.history.hero`,
  `worth.history.stat.current`, `worth.history.stat.peak`,
  `worth.history.stat.low`, `worth.history.chart`,
  `worth.history.chartEmpty`, `worth.history.timeline.count`,
  `worth.history.timeline.row`, `worth.history.timeline.delete`,
  `worth.history.timeline.empty`, `worth.history.edit`,
  `worth.history.deleteAccount`, `worth.history.missing`.

## Goals (spec archive/full-app/03; Flutter `savings_goals_page.dart`)

`Views/Goals/`. Reads `model.savingsGoals` (incomplete first, then target
date, stable) and `model.savingsGoalsSummary`; copy from `SavingsGoalText`;
money through `model.moneyFormatter` (Hide balances masks amounts, the pace
line and the $25 / $100 chips, never percentages, statuses, dates or the
form's prefilled amounts).

- Goals offers one Add goal action in its empty state. Once populated,
  the reserved action opens the add form.
- Summary card: 72/8 accent `ProgressRing` with the overall percent, "SAVED
  SO FAR", the saved total (0 decimals) and "of {target} · {n} of {count}
  complete".
- A goal card shows its status, exact amount and progress bar. The pace
  line includes the full target date. Record savings previews the current
  and resulting amounts against the target. Each figure carries its own
  label. The figures stack if they cannot fit on one line. VoiceOver names
  each value. This updates only the goal, including overfunding. There is no account transfer or ledger entry.
  The forecast uses the updated suggested contribution. Completed goals
  retain their actions menu and completion date when available.
- Actions sheet (ellipsis): floating card with the name, "Edit goal" and
  "Delete goal"; the chosen dialog opens after the sheet closes.
- Dialogs (`budgieDialog`): the add / edit form (Goal name, Target amount,
  Saved so far when editing, Target date tile opening `DayPickerSheet` over
  Jan 1 of last year to Jan 1 of year + 20, stretched to the shown date;
  errors "Name is required", "Enter a target greater than 0", "Enter 0 or
  more" on submit), Record savings (amount field and chips that replace the
  text: $25.00, $100.00, "Finish goal" while something remains; "Enter an
  amount greater than 0"), and "Delete savings goal?". Amounts parse with
  `AmountInput`; an edit's untouched prefill, and the untouched "Finish
  goal" text, keep the exact stored / remaining value. Hide balances masks
  the preview and removes the quick amounts and Finish goal.
- Every mutation is awaited with its dialog open (scrim and buttons inert),
  then the dialog closes and toasts "Savings goal added / updated /
  deleted" or "Savings recorded", or the save-failed toast when the write
  failed. A contribution that completes the goal (`willComplete` on the goal
  as shown) then plays the medium haptic, queues a "Goal complete, {name}"
  announcement and, unless Reduce Motion is on, the 1600 ms celebration
  (scrim, 18 dots, scaling card; no touches).
- UI-test identifiers: `goals.fab`, `goals.empty`, `goals.allocate.preview`,
  `goals.summary`, `goals.card` (one per goal; label "{name}, {status}"),
  `goals.card.addMoney`, `goals.card.more`, `goals.actions.edit`,
  `goals.actions.delete`, `goals.form.date`, `goals.form.cancel`,
  `goals.form.submit`, `goals.allocate.chip.25`, `goals.allocate.chip.100`,
  `goals.allocate.chip.finish`, `goals.allocate.cancel`,
  `goals.allocate.submit`, `goals.delete.cancel`, `goals.delete.confirm`,
  `goals.celebration`. Fields by label: "Goal name", "Target amount",
  "Saved so far", "Savings amount".

## Categories (spec archive/full-app/06 section 1.5; Flutter `category_settings_page.dart`)

`Views/Settings/CategoriesView.swift`, pushed from Settings >
PERSONALIZATION > Categories (system back; "Categories" in cardTitle in
the bar, a "+" "Add category" button trailing, no FAB). Reads
`model.categoryDefinitions(type:includeArchived:)` (Dart `categoriesFor`);
every mutation is an awaited `AppModel` call returning `CategoryOutcome`.

- Top: the centred `SegmentedPills` "Expenses" | "Income" (padding 16, 8,
  16, 0), then "Show archived" (M3 bodyLarge 16 / 1.5, systemGreen switch,
  padding 24 leading and 32 trailing so the track ends where
  CupertinoSwitch's does, 56 tall; the title also toggles it). Neither is
  persisted.
- List (padding 16, 0, 16, 32; 8 apart, lazy): one `GlowCard(padding: 8)`
  per definition in sort order, archived rows interleaved only while the
  switch is on. A new list per type (`.id(typeIndex)`), so switching type
  starts at the top. Row: 72 tall, content padding 16 / 24, 16 gaps, the
  40pt `IconTile` with its symbol at `Metrics.categoryGlyph` (17), the name
  (rowTitle, tracking 0.5) over "Built in" / "Archived" joined with " · "
  (rowSubtitle, tracking 0.25; 4 apart; an empty subtitle keeps its line),
  and the 48pt `ellipsis` (17, bold) system `Menu` "Category actions". No row
  tap.
- Menu (`CategoryRowAction.menu`): Edit; Move up unless archived or first
  shown; Move down unless archived or last shown; Restore (archived) or
  Archive. Moves pass `model.categoryMoveOffset` (relative to the rows
  shown). Saved and no-op outcomes are silent; `.failed` shows
  `Toast.saveFailed`; `.rejected` shows `error.message` in the neutral
  toast (`CategoryRowAction.refusedToast`: "At least one category must
  remain active").
- Editor (`CategoryEditorDialog`, `budgieDialog(item:)` centred card):
  "New category" / "Edit category" (goalTitle), the autofocused
  `BudgieField` "Name" (words, Done return key that dismisses the
  keyboard), "Icon" and "Color" captions over `FlowLayout`s (8 / 8,
  capped at five buttons a row: 5 x 44 + 4 x 8) of 44pt choice buttons
  (radius 12; selected accent 18% + accent border, else surface + border):
  the 18 `CategoryCatalog.iconIdentifiers` symbols in textPrimary (17,
  regular), then the 8 `colorTokens` as 20pt circles; Cancel / Add | Save
  pills (44). A new
  category's type is the selected segment. Save validates inline:
  "Enter a category name" (empty after trim), else
  `validateCategoryName`'s message; after the first Save the error follows
  the text. The edit is then awaited with the dialog inert
  (`budgieDialogDismissDisabled`); it closes on `.saved` / `.unchanged`,
  and on `.failed` with the save-failed toast; `.rejected` shows inline.
  A rename's cascade is one commit and rebuilds the ledger, so every screen
  shows the new name.
- VoiceOver: each row's text is one element (name, value = subtitle) with
  the menu items as custom actions, followed by the "Category actions"
  menu, valued with the category's name; choice buttons are named ("Cart", "Green", ...) with the selected
  trait; the "Icon" / "Color" captions are headers.
- UI-test identifiers: `settings.categories`, `categories.add`,
  `categories.type`, `categories.showArchived`, `categories.list`,
  `categories.row.<id>`, `categories.row.menu.<id>`,
  `categories.editor.name`, `categories.editor.icon.<identifier>`,
  `categories.editor.color.<token>`, `categories.editor.submit`,
  `categories.editor.cancel`; the field is the text field "Name".

## Tags & rules (spec archive/full-app/06 section 1.6; Flutter `categorization_settings_page.dart`)

`Views/Settings/TagsRulesView.swift`, pushed from Settings >
PERSONALIZATION > Tags & rules (system back; "Tags & rules" in cardTitle
in the bar). Reads `model.tags` (stored order) and `model.rules` (Flutter's
`rules`, priority descending); every mutation is an awaited `AppModel` call
returning `TagRuleOutcome`. Scope is Flutter's add / delete tag and add /
delete rule, plus the Swift superset (PARITY_GAPS): edit a rule in place
(`updateRule`), an enable switch (`setRuleEnabled`), optional amount
bounds and "Any type". No priority or reorder.

- Page: a scroll view padded 16 (Flutter's ListView). "Tags"
  (headingMedium) with a trailing "ADD" text button (accent, M3 labelLarge
  14 / w500, min 64 x 48; VoiceOver "Add tag"), 8, the tags card; 32;
  "Merchant rules" with "ADD" ("Add merchant rule"), 8, the rules card.
- Empty cards: `GlowCard` with bodyMedium in textSecondary: "Add tags to
  group transactions across categories." / "Rules can automatically choose
  a category and tags from a merchant name."
- Rows (`GlowListCard`, padding 16 / 24, 16 gaps, trailing 48pt `trash`
  button in textSecondary): a tag is the `tag` IconTile in accent and the
  name (rowTitle), 56 tall, no tap; a rule is the `sparkles` IconTile in
  info and the merchant text (rowTitle) over the subtitle (rowSubtitle,
  secondary), both one button that opens the editor, then the enable
  switch (system Toggle, `.green` like the Settings switches, inert while
  its write is in flight), then the trash button; 72 tall. A disabled
  rule's tile and text are at `Metrics.opacityMuted` (the switch and
  trash are not dimmed). Subtitle (`TagsRulesView.ruleSubtitle`):
  The match type and category, plus the singular or plural tag count
  when it has tags ("contains · Groceries · 1 tag"), then, each after
  " · ", "any type" (no type), the bounds via `model.moneyFormatter`
  ("at least $5.00", "up to $20.00", "$5.00 to $20.00", "exactly
  $5.00") and "off" when disabled.
- Enable switch: memory first (switch and dimming follow at once), one
  awaited write; `.failed` shows `Toast.saveFailed`.
- Delete rule: instant (Flutter); memory changes first, so the row goes
  at once and the write follows (failure: `Toast.saveFailed` and the
  unsaved banner). Delete
  tag: the "Delete tag?" centred card ("This removes "{name}" from your
  tags and from any merchant rule that uses it.", Cancel / Delete in
  danger), awaited with the dialog inert, closing afterwards.
  Transactions keep the id (D9); the form and SEE ALL chips no longer
  show it.
- "New tag" (`NewTagDialog`, `budgieDialog(item:)` centred card, goalTitle
  title): the autofocused `BudgieField` "Tag name" (prompt "Travel
  planning", words; Return adds), Cancel / Add pills (44). A blank name
  closes silently (Flutter); `validateTagName`'s "A tag with this name
  already exists" shows inline and then follows the text.
- "New merchant rule" / "Edit merchant rule" (`RuleEditorDialog`, `rule`
  nil for new): "Merchant text" (prompt "Whole
  Foods", autofocus, no capitalisation, Done closes the keyboard), then
  dropdowns in the field style (caption above, chip-surface box radius 14,
  52 tall, value in rowTitle, footnote up-down chevron): a tap opens a
  popover list anchored to the box (rowTitle rows at least 48 tall, accent
  check on the current one, scrolled to it, about nine rows high), and
  with the keyboard up it first dismisses the keyboard and opens once
  it has gone. "Type" (Income, Expense, Any type; default Expense),
  "Match" (Contains, Starts with, Exact match; default Contains),
  "Category" (`model.categories(for:)` names; for Any type the expense
  names then the income names they lack, UTF-16; an edited rule's own
  category is appended under its own type when the list lacks it;
  default the first; a type change keeps the shown name when the new
  list has it, else its first). Under Any type with a one-type category,
  a caption (caption, secondary): "Only expenses have {name}, so income
  won't be categorized by this rule." (or "Only income has {name}, so
  expenses won't ..."). Then, when tags exist, a "Tags" caption over the
  form's tag pills, wrapping long names at the card's width and selected
  in tap order. Then "Minimum amount" and "Maximum
  amount" (`BudgieField`, prompt "Optional", the currency's SF symbol,
  decimal pad; empty is no bound; an edit prefills
  `formatNumber(bound, 2)` and a field left as prefilled keeps the stored
  value). The fields scroll. In landscape and with large text the title
  and actions scroll with them. The indicator flashes when the keyboard
  opens unless Reduce Motion is on. Add / Save is disabled (38%) while
  the trimmed text is empty.
  On submit the bounds are checked first, inline under the field ("Enter
  an amount of 0 or more"; "Minimum can't be more than maximum" under
  Maximum), announced and focused. The edit mode (tap on a rule row) is titled "Edit
  merchant rule", is prefilled, does not autofocus, and saves with
  `updateRule`; priority and enabled state are kept as stored. A refusal
  shows in danger caption above the buttons.
- Outcomes: `.saved` / `.unchanged` close silently; `.failed` closes with
  `Toast.saveFailed`; `.rejected` shows `error.message` inline.
- VoiceOver: a tag row's name is one element with a "Delete" action; a
  rule row's text is one button (label pattern, value subtitle) with
  "Edit" and "Delete" actions, then the switch "Enable rule {pattern}";
  each is followed by the "Delete {name}" / "Delete rule {pattern}"
  button; section titles and dialog titles are headers; dropdowns read
  "Type, Expense"; tag pills and the dropdown list's current row carry the
  selected trait. No animation is added (the switch is the system's).
- UI-test identifiers: `tagsRules.list`, `tags.add`, `rules.add`,
  `tags.empty`, `rules.empty`, `tags.row.<id>`, `tags.row.delete.<id>`,
  `rules.row.<id>`, `rules.row.enabled.<id>`, `rules.row.delete.<id>`,
  `rules.editor.minimum`, `rules.editor.maximum`,
  `rules.editor.anyTypeNote`, `tags.editor.name`,
  `tags.editor.submit`, `tags.editor.cancel`, `tags.delete.confirm`,
  `tags.delete.cancel`, `rules.editor.pattern`, `rules.editor.type`,
  `rules.editor.match`, `rules.editor.category`,
  `rules.editor.tag.<id>`, `rules.editor.submit`, `rules.editor.cancel`;
  the Settings row is the button "Tags & rules"; the fields are the text
  fields "Tag name", "Merchant text", "Minimum amount" and "Maximum
  amount"; each rule's switch is labelled "Enable rule {pattern}".

## Toasts

`Toast.Style`: `.success` (income), `.danger` (danger) and `.neutral`
(Flutter's default SnackBar: `textPrimary` fill with `background` text,
standing in for M3 inverseSurface / onInverseSurface), all floating,
radius 12. `ToastWindow` hosts them in a passthrough window of the scene
above the app window (level `.normal + 1`, below `AppLockWindow`), so they
show over sheets, dialogs and `AddFormHost`. It is visible only while a
toast is up, takes touches only on the toast and never becomes key. The
toast keeps inside the insets the screen on show reports
(`toastClearance`: the tab bar on any edge plus the home indicator) or the
window's own safe area (the keyboard included), whichever is larger, so its
position is the same with or without a sheet over the tabs.

A verified in-month add shows a neutral five-second receipt with separate
View and Dismiss confirmation buttons. It omits the description when
balances are hidden. At accessibility sizes a receipt reads "Added" and
a failed save reads "Not saved" alongside Retry. VoiceOver retains the
full message, announces the action and extends the display time. View
looks up the saved row by id and opens its editor. Opening a new form or ledger, or changing
tabs, clears a receipt while retaining errors and Retry.

## Voice entry

The Home mic, widget, URL and quick action all use `AddRoute.voice`.
System material blurs the underlying screen while the voice sheet or
its draft is open, and fades as soon as that sheet starts to close, so the
screen beneath is already there when it has gone. The first time, the sheet explains what goes to OpenAI
and records nothing until Continue. Later sheets open recording. Settings >
Privacy repeats what is sent.
Stop and send is separate from Discard. Interruption, background or the
30-second limit leave a stopped recording on the device pending Send
recording or Discard. Retry copy names whether another recording, audio
upload or transcript retry is needed. With Hide balances on, a failed
parse offers Show transcript. Revealing it lasts only until retry, leaving
the app or hiding it again. A successful draft has its own amount reveal
and still requires a final Add.
See FULL_APP_PLAN §6 for the disclosure and temporary file lifecycle.

## Recurring

`Views/Recurring/` (`recurring_transactions_page.dart`,
`recurring_transaction_form.dart`, on the redesign tokens: D1, D15).
Pushed from Settings > Personalization or the estimate breakdown. System bar with the
principal title "Recurring Transactions" (`cardTitle`) and a trailing
group: refresh (`arrow.clockwise`, "Generate Due Transactions",
`recurring.generate`) and "+" ("Add recurring transaction",
`recurring.add`).

- Generate: `model.generateDueNow()`, then its toast: "Due transactions
  generated and next occurrences updated" (also when nothing was due) or
  the save-failed toast. With nothing due it first retries any unsaved
  write and reports success only once nothing is unsaved. The button is
  disabled while it runs.
- Empty state (`recurring.empty`): 120pt `primaryGradient` circle with a
  white 52pt semibold `repeat` glyph, "No Recurring Transactions" (`headingLarge`), "Create
  recurring transactions to automatically\ngenerate expenses and income on
  a schedule" (`bodyMedium`, secondary), centred, padding 32; plus a filled
  "Add Recurring" pill (Swift only).
- List: `data.templates`, active first then paused, each in stored order,
  `RecurringCard`s 8pt apart, padding 16. Card (`recurring.card`, a
  GlowCard with padding 16): 44pt `IconTile` (category icon, income green
  or accent; fallback `bag.fill` / `dollarsign`), description (`cardTitle`)
  with a 16pt `RecurrenceGlyph` and, when paused, a warning "Paused" chip,
  the category (`caption`, tertiary), the amount (`numericMediumBold`,
  22 bold tabular, scaling down to 0.6; income green or primary text,
  masked by Hide balances); a hairline with 16pt above and below; two
  columns "Pattern" (`repeat`; Weekly / Bi-weekly / Monthly) and "Next
  Occurrence" (`calendar`; `MMM dd, yyyy`), 18pt symbols in a 20pt frame,
  labels `captionStrong` secondary, values `bodySmall`; then three outlined
  pills at least 44pt tall (`PillButton(minHeight:)`, growing with the
  text): Edit (accent), Pause (warning) / Resume (income), Delete
  (danger), stacked vertically when they do not fit (large text). At
  accessibility text sizes the description wraps freely, the Paused chip
  and the amount move under it, and the two detail columns stack. A paused card's
  content is at 0.65 opacity, its buttons are not. VoiceOver: one summary
  element (`recurring.summary`) "description, income|expense, amount,
  category, pattern, next occurrence date[, paused]", then the three
  buttons (`recurring.edit`, `recurring.pause`, `recurring.delete`).
- Pause / Resume: `setTemplateActive`, save-failed toast on a failed write.
  Resume moves the cursor to the first occurrence on or after today
  (`RecurringGenerator.resumedCursor`): nothing missed while paused is
  generated; one due today still is.
- Delete: alert "Delete Recurring Transaction?", message `This will stop
  generating future transactions for "<description>". Previously generated
  transactions will not be affected.`, Cancel / Delete (destructive, heavy
  haptic); the awaited `deleteTemplate` shows "Recurring transaction
  deleted" or the save-failed toast.

`RecurringFormView` can also open in place from a manual transaction
or an existing record. Type, amount text, description, available category
and date seed an in-memory draft. Tags remain on the original draft and
the sheet explains why. Back restores it. Existing records propose the
next repeat using the original day and selected pattern. Picking a start
on or before the recorded day warns about a possible duplicate.

The recurring editor keeps its category menu, pattern and monthly day
wheels, start-date picker, and three-date preview. On add, the impact
line uses the generator’s due dates and inclusive 90-day lookback for the
count and total due immediately. A future start identifies the first date.
Other schedules show their own entry count and separate income and
expense totals when balances are visible. Catch-up entries, multiple
postings and potential duplicates require confirmation. At
accessibility sizes the confirmation repeats the impact before saving.
Editing a template still previews from its resulting cursor and leaves
already posted entries alone. Invalid input focuses the first issue.
Save and Update wait for the write result before dismissal.

Recurrence glyph: every transaction row shows a 16pt `RecurrenceGlyph`
after the description when `isRecurring` (Home Recent activity, Home SEE
ALL, Flow preview, Flow SEE ALL, Spend category drill-in), and adds
", recurring" to the row's VoiceOver label or value.

## Settings

- Personalization groups Categories, Tags & rules, Recurring transactions,
  Currency and Number format. Both format pickers preview the effective
  format. Changing currency only relabels amounts. Match device explains
  the inherited English (United States) fallback.
- Hide balances masks money in summaries, lists, previews, announcements
  and widgets. Percentages, dates and chart shapes remain. Editors with
  existing monetary fields require Show amounts first. Backgrounding
  resets that choice. App lock remains independent. Exports always include
  the numeric data.
- Appearance offers Light / Dark / Auto (`setThemeMode`). The selector
  moves below its title when space is tight. At accessibility sizes,
  segments stack and each Settings row gives its text the full card width.
- Currency: the 11 codes the Flutter app offers
  (USD CAD EUR GBP AUD JPY CNY INR KRW MXN BRL) (`setBaseCurrency`).
- Face ID lock toggle (`setAppLockEnabled`), shown with the device's
  biometry name; enabling requires a successful authentication first.
- About: version, "Data diagnostics" (the existing `DiagnosticsView`).
- UI-test identifiers added for the chunk-1 tests: `settings.theme` (the
  Light | Dark | Auto pills container), `settings.tagsRules`,
  `settings.diagnostics`, `settings.licences`.

### Settings > DATA (spec archive/full-app/06 sections 1.7-1.8; Flutter `settings_page.dart`)

- Data contains Export as CSV, CSV format and sample, Import from CSV,
  Save backup file and Restore backup. An import-only page linked from
  empty Home shares the same pickers and review. CSV adds transactions
  and a Budgie JSON restore replaces current data. A backup is a file
  without ongoing sync. Both exports explain that hidden amounts remain.
- The sample has a selectable header `date,type,category,description,amount`
  and two fictional rows. On narrow screens scroll horizontally to keep
  each record on one line. VoiceOver describes the two example records
  and offers a Copy sample CSV action. ShareLink offers the same file.
  In landscape with large text the review actions scroll with the warning.
  When invalid rows exist, preview up to three record numbers and reasons
  without quoting file contents. If no valid new transactions remain, the
  error summary has only a Done action.
- A single operation disables the other data rows. The running row
  identifies the operation to VoiceOver. File actions retain identifiers
  `settings.exportCSV`, `settings.importCSV`, `settings.exportBackup` and
  `settings.importBackup`.
- Share sheet (`SharePresenter`: a `UIActivityViewController` with a
  `UIActivityItemSource`, presented from the topmost presented controller,
  so it is the system's compact sheet, as share_plus): the subject
  ("Budgie Backup", "Budget Transactions Export") is the Mail subject and
  the header's title; the header's subtitle is share_plus's "JSON • 70 KB"
  / "CSV • 6 KB". The success toast ("Backup exported", "Transactions
  exported successfully!") shows only when an activity completed. Both
  files are built off the main thread (`model.exportBackup()`,
  `model.exportCSV()`), written with complete file protection, and passed
  to `model.finishExport` (deleted) when the sheet reports back, or at
  once when the page was left before the file was ready; leftovers are
  swept at launch and when the app goes to the background.
- Document picker: one `.fileImporter` on the page, typed by what it is
  choosing (`.json` for a backup, `.commaSeparatedText` for CSV); the
  file is read in place (security scope, `NSFileCoordinator`) off the
  main thread. Cancel is silent; an unreadable file toasts "Could not
  import backup: The file could not be read" / "Could not import: The file
  could not be read", and a file over 50 MB (checked before reading) "...:
  The file is larger than 50 MB".
- Confirmation: `DataImportDialog`, the centred `budgieDialog` card
  (goalTitle title, bodyMedium secondary message in a `DialogScroll`,
  Cancel and the action as 44pt pills). The action is awaited with the
  card modal and inert (Cancel disabled at 40% opacity, no scrim dismiss;
  the action pill shows an `onAccent` spinner on its fill, identifier
  `<prefix>.busy`, VoiceOver label and announcement "Restoring" /
  "Importing"); a scrim tap is Cancel.
  - Backup: "Replace all data?", `RestorePlan.confirmationMessage`
    (Flutter's text, plus the kept-items sentence for a file that leaves
    sections out), Cancel / Replace (danger fill). Identifiers
    `backup.confirm.title|message|cancel|confirm`. Then "Backup restored"
    (success) or "Could not import backup: <reason>" (danger).
  - CSV: `Summary.confirmTitle` ("Import 2 transactions?"),
    `confirmMessage` (counts only, "2 duplicates will be skipped\n1 row
    could not be read"; no body when nothing was skipped), Cancel / Import
    (accent fill). Identifiers `csvimport.confirm.*`. Then
    `successMessage` (success) once the write verified, else the
    save-failed toast.
- A file the decoder refuses toasts "Could not import backup: <Flutter
  message>" (danger), e.g. "This is not a valid Budgie backup file".
- CSV parsing remains off the main thread. All-duplicate and empty
  results show the existing neutral toast. A missing or invalid header
  produces the existing error.

## Onboarding (spec archive/full-app/07 section B; Flutter `onboarding_tutorial.dart`)

Shown once, when `flutter.onboarding_completed` is not true
(`model.showsOnboarding`, read at bootstrap): `MainView` shows
`OnboardingView` instead of the tabs; the lock
screen and privacy cover (`AppLockWindow`) sit above it (not a `fullScreenCover`), and
VoiceOver cannot reach it while locked. Skip and
"Start budgeting" call `model.completeOnboarding()` (`OnboardingFlag
.markCompleted`: the key is removed, then set to a bool true); the tabs replace the
tour at once (Home) and a queued quick action, widget tap or link opens
then. Launch hook (DEBUG): `BUDGIE_SKIP_ONBOARDING=1` starts past the tour,
`=0` removes the flag.

- The tour uses the page background and a minimum 44pt target for Skip.
- The two swipeable pages introduce local storage and optional OpenAI
  voice entry, then direct the user to expense, income and import actions.
  Artwork contracts on short screens and at large text sizes. The pages
  scroll as needed. The adjustable indicator reads “n of 2”, with
  reduced motion when requested.
- The whole page is a column capped at 600pt (`Metrics.maxContentWidth`) and centred where the window is wider.
- The full-width accent button uses Gabarito Bold 17 with a 56pt
  minimum height. Continue moves to the next page and announces it.
  The second page ends with Start budgeting.
- Identifiers: `onboarding.skip`, `onboarding.next`, `onboarding.dots`,
  `onboarding.page.<n>`.

## App lock

Either Hide balances or App lock covers an inactive or backgrounded
scene. A previously revealed editor needs a fresh reveal after backgrounding.
Only App lock requires authentication. On returning after
`autoLockTimeoutSeconds` (0 = immediately), or at launch, require
`LAContext.evaluatePolicy(.deviceOwnerAuthentication)` before showing data.
The lock never blocks the bootstrap or saves. Only an authentication
unlocks the session: the lock screen's own, or the Settings toggle's (it
authenticates, then calls `markUnlocked()` before turning the lock on). A
backup restore that turns App Lock on locks the session at once
(BackupUITests `testRestoreThatTurnsAppLockOnLocksTheApp`).

The cover and the lock screen are drawn in a second `UIWindow` of the same
scene (`AppLockWindow`, `windowLevel = .alert + 1`), not as an overlay on
`MainView`: sheets, `budgieDialog`s and the over-full-screen `AddFormHost`
are presented inside the app window, so an overlay sat below them (a sheet
stayed in the app-switcher snapshot, and after a relock the lock screen
showed under a still-open sheet). The window is created by the
`SceneDelegate` after the app window (which stays key), hosts
`PrivacyCover` or, while `model.isLocked`, `LockScreen` (theme tokens; it
gets the same `overrideUserInterfaceStyle` as the app window), and is
`isHidden` (no touches, no VoiceOver) whenever neither applies. Nothing is
dismissed: the user's sheets and their input stay as they were underneath.

- Timing: the cover goes up synchronously in `sceneWillResignActive` (and
  `sceneDidEnterBackground`) when the lock is on: window shown, laid out
  and `CATransaction.flush()`ed before the callback returns, with an opaque
  #0A0A12 background on the window's root view as a floor until SwiftUI has
  rendered. It does not wait for `scenePhase`. `sceneDidBecomeActive` relocks
  (`model.relock()`) when the time since `sceneDidEnterBackground` is at
  least `autoLockTimeoutSeconds`, then lowers the cover; a lock screen that
  takes over stays up with no gap. A brief inactive period (Control Center,
  a system alert) only covers.
- Enable prompt: the decision to cover is taken at resign, when the lock is
  not on yet while Settings' Face ID / passcode prompt (`isEnablingAppLock`)
  is up, so no cover flashes over Settings when the lock turns on under the
  prompt (this replaces the old `coverHeld`).
- VoiceOver while locked: the app window has `accessibilityElementsHidden`
  (so the tabs, the tour, any sheet and any over-full-screen host are out of
  the tree, which `AddFormHost`'s own hiding of the screens beneath does
  not cover), and the lock screen is modal. Unhidden again on unlock.
- Keyboard: when the cover goes up the app window's first responder is
  resigned (`endEditing`). The keyboard and its QuickType bar are in system
  windows above any app window and could show typed text in the snapshot.
  Text already typed stays; the field only loses focus.
- Identifier: `applock.lock` on the lock screen. UI tests: `AppLockUITests`
  with the DEBUG hooks `BUDGIE_UITEST_APP_LOCK=<seconds>` (lock on, in
  memory) and `BUDGIE_UITEST_AUTH_SUCCESSES=<n>` (`AppLockTestHooks`).

## Accessibility audit

`BudgieUITests/AccessibilityAuditUITests.swift` runs
`XCUIApplication.performAccessibilityAudit(for:)` (iOS 17+) on every main
screen and sheet; `AuditSupport.swift` holds the runner and the one table of
exclusions (mirrored below). Any issue the audit reports that the table does
not accept fails the test with the screen, the audit type, the element's
identifier and label, its frame and, for contrast, the colours measured in a
screenshot taken at rest (`BUDGIE_AUDIT_REPORT=<file>` writes every issue,
accepted or not, to a file).

### Method

- Seeded through the UI, deleted afterwards (a per-run suffix on everything):
  an expense, an income and an older expense, a tag, a budget, a Worth
  account and a goal. The tab roots, Settings, the CSV sample and the Worth
  account history are audited at the top and scrolled to the bottom (Goals,
  Spend and the CSV sample fit on one screen at the default size, so they
  scroll only at XXXL); every other page is audited at the top.
- FOLLOW-UP: contrast is audited only at rest at the top of a page. On a page
  scrolled to its bottom the screenshot that measures contrast is taken while
  the page may still be settling, so the pixel check cannot clear false
  alarms there and contrast below the fold is not audited.
- The regression runs one pass (`testEveryScreen`, seeded once): light at
  the default size with every audit type but `.textClipped`, on every
  screen. Accessibility-XXXL Dynamic Type (launch argument
  `-UIPreferredContentSizeCategoryName
  UICTContentSizeCategoryAccessibilityXXXL`; `.textClipped`, `.hitRegion`,
  `.dynamicType` on the tab roots, Settings and the main sheets) and dark
  (every type but `.textClipped`, same screens) are opt-in for a manual
  sweep after a design-system change:
  `TEST_RUNNER_BUDGIE_AUDIT_PASSES=light,xxxl,dark`. The theme is chosen
  through Settings and put back. Navigation failures fail the audit at
  every requested size. A separate light test covers both
  onboarding pages, the lock screen (debug hook `BUDGIE_UITEST_APP_LOCK`,
  authentication refused), the voice disclosure and the permission error
  (`BUDGIE_VOICE_MIC_DENIED`). No recording reaches OpenAI.
- Each screen is audited one type at a time: a single call with every
  type timed out ("Audit failed to complete in time") on Categories and
  Home scrolled to their bottom, where each type alone takes under 5s.
- `.textClipped` runs only at XXXL. "May be clipped at larger Dynamic Type
  sizes" is a prediction; at the default size it fired for dozens of
  one-line labels and for every text in any bottom sheet, a plain SwiftUI
  `.sheet` with a `.medium` detent included (checked in a scratch view), and
  at XXXL, where there is no larger size, it names text that does not fit.
- Screens: the five tab roots (Home, Worth, Goals, Spend, Flow), Settings
  and its pushed pages (Categories, Tags & rules, Recurring, Data
  diagnostics, Licences), the transaction forms (add expense, add income,
  edit, the edit form scrolled to its end, the date picker, the recurring
  form), the budget picker and limit sheet, the safe-to-spend sheet, the quick-expense sheet, the Home month
  panel, Home SEE ALL, Flow SEE ALL filtered, its filters and category
  sheet, the Flow range sheet and month detail, the Spend month sheet and
  drill-in, the Worth account editor (and its month grid) and account
  history, the goal form, allocation dialog, actions sheet and delete
  dialog, the currency sheet, the category editor, tag
  dialog and rule editor, the onboarding pages, the lock screen and the
  voice sheet.
- Separate assertions check the filter heading, choices, tag selection,
  dates, currency, amount prompts and button labels. The voice test reads
  the disclosure and verifies its named data, destination and controls.

### Issues found at BASE (light, default size, before any fix)

Counts of reported issues per screen and audit type from the first run on
the unchanged BASE app (screens the run reached; it stopped at Flow month
detail, whose identifier sat on a container that swallowed its children, so
Flow SEE ALL, Settings and the pushed pages were not audited at BASE):

| Screen | contrast | hitRegion | dynamicType | textClipped | elementDetection | sufficientElementDescription |
|---|---|---|---|---|---|---|
| Add Expense form | 7 | 0 | 0 | 1 | 0 | 0 |
| Add Income form | 5 | 0 | 0 | 1 | 0 | 0 |
| Budget limit sheet | 4 | 0 | 0 | 2 | 2 | 0 |
| Budget picker | 1 | 0 | 0 | 5 | 5 | 0 |
| Date picker | 2 | 0 | 30 | 1 | 7 | 0 |
| Edit Transaction form | 8 | 0 | 0 | 1 | 0 | 0 |
| Flow | 16 | 1 | 6 | 8 | 7 | 0 |
| Flow month detail | 5 | 0 | 0 | 4 | 4 | 0 |
| Flow range sheet | 2 | 0 | 1 | 4 | 5 | 0 |
| Goal actions sheet | 2 | 0 | 0 | 0 | 0 | 0 |
| Goal allocation dialog | 3 | 0 | 0 | 1 | 0 | 2 |
| Goal delete dialog | 2 | 0 | 0 | 0 | 0 | 0 |
| Goal form | 3 | 0 | 0 | 1 | 0 | 0 |
| Goals | 4 | 0 | 4 | 2 | 0 | 0 |
| Home | 64 | 3 | 5 | 19 | 1 | 0 |
| Home SEE ALL | 8 | 0 | 2 | 3 | 0 | 0 |
| Home month panel | 45 | 1 | 4 | 7 | 0 | 0 |
| Quick expense sheet | 7 | 0 | 0 | 8 | 1 | 0 |
| Recurring form (from the transaction form) | 6 | 0 | 0 | 0 | 0 | 0 |
| Safe to spend sheet | 1 | 7 | 0 | 9 | 2 | 0 |
| Spend | 2 | 0 | 2 | 4 | 0 | 0 |
| Spend drill-in | 10 | 0 | 10 | 4 | 0 | 0 |
| Spend month sheet | 1 | 0 | 0 | 3 | 3 | 0 |
| Worth | 62 | 0 | 11 | 2 | 0 | 0 |
| Worth account editor | 4 | 0 | 0 | 1 | 1 | 0 |
| Worth account history | 14 | 0 | 17 | 2 | 1 | 0 |
| Worth editor month grid | 4 | 0 | 0 | 1 | 0 | 0 |
| Total | 292 | 12 | 92 | 94 | 39 | 2 |

Mostly: contrast 292 (tokens, below, and false alarms the pixels refute),
dynamicType 92 (every `.caption2`-scaled text, the system date picker, text
in a `ViewThatFits`), textClipped 94 (advisory at the default size, above),
elementDetection 39 (no element named), hitRegion 12 (the "Edit" and "SEE ALL"
links, the safe-to-spend rows, the add budget link), sufficientElementDescription 2
(the allocation chips labelled only "$25.00").

### Accessibility fixes

- Tap areas of at least 44 x 44pt, drawn size and layout unchanged
  (`View.tapArea(horizontal:vertical:)`, Pills.swift: transparent padding
  inside the label, taken back out of the layout): `MonthPill`,
  `SectionHeader` links (EDIT, SEE ALL), `SegmentedPills` (theme, form type,
  categories type, Flow type, Worth range), tag chips (forms, Flow filters),
  the allocation quick-amount chips, the Worth editor's close button, month
  grid cells and step buttons, the Assets / Liabilities toggle, the year
  stepper, RESET, the toast's Retry, "Make this recurring", the Flow bars
  (the column's share of the row, so neighbours do not overlap; narrower
  than 44pt only at 12 months), the tag row's name (a 44pt strip).
- Elements: `flow.monthDetail` and `SegmentedPills` are containers
  (`.accessibilityElement(children: .contain)`, so an identifier on them no
  longer replaces their children: `worth.growth.range`'s pills and the month
  detail's tiles are their own elements); the toast with Retry keeps its
  button as an element (it was combined into the text); the safe-to-spend
  rows are static text; the allocation chips say "Fill amount $25.00".
  Dialog actions have their own accessibility group. The goal test
  rejects overlapping Cancel and Delete frames. On the 402pt phone,
  each measured 150 × 44pt.
- Dynamic Type: `TextSpec` scales `.caption2` text from `.caption`
  (`TextSpec.scalingStyle`: the same size at Large, so every line box is as
  before and `TextLineHeightTests` pass; `.caption2` is the one style that
  stays 11pt up to Large, which the audit reads as "partially unsupported");
  `View.singleLine()` (one line as designed, up to three lines scaled to
  60% at accessibility sizes instead of an ellipsis) replaces `lineLimit(1)` on
  text labels. `View.wrapsWords()` (up to two lines, scaled to 50%) on
  eyebrows and page titles so no word breaks letter by letter ("Catego /
  ries", "6 month / s" at XXXL); the month pill and segmented pills stay on
  one line; the Worth growth header stacks its pills under the title when
  they do not fit. The Spend donut's delta chip may wrap. At large sizes
  the period and comparison move outside the plot. Short cards keep rows
  mounted while resizing. Longer unbounded lists load offscreen rows lazily.
- Colour tokens: see the next section.

### Colour tokens (owner-approved 2026-09-30)

Light accent, income, danger and warning, light textSecondary and
textTertiary, dark textTertiary, `primary`, the unselected segment label and
the primary, income and expense button gradients were adjusted to WCAG AA
(4.5:1 for text and for the white label on a fill); nothing else changed
(dark income, danger, warning and accent already passed). Old and new values
and the ratios before and after are in the table under
"Colour tokens meet WCAG AA" in `PARITY_GAPS.md` (the same table, kept there only).

Also: `BudgieColor.legible(_:tint:)` mixes a pale chart colour towards the primary
text colour until it reads on its own tint (the Spend drill-in chips and the
Worth history Asset / Liability chip); the Spend rank palette and the wash and
glow of the Worth hero and editor banner keep Flutter's lighter values
(`chartAccent`, `chartIncome`, `chartDanger`, `chartWarning`); the home
screen widget's two white-labelled buttons and its mic circle were darkened
the same way. `BudgieAppTests/ColorContrastTests` asserts the pairs.

### Exclusions

Only these are accepted (audit type, element identifier or label, or where
the element is); everything else fails the test. Rows marked FOLLOW-UP are
findings that are not fixed, only accepted for now.

| # | Audit type | Matches | Screens | Reason |
|---|---|---|---|---|
| 1 | dynamicType | `labelPattern("^[0-9]{1,2}$")` | ["Date picker"] | Day numbers of the system UIDatePicker. |
| 2 | all | `inTabBar` | - | The system tab bar (UIKit; Liquid Glass on iOS 26). |
| 3 | contrast, dynamicType, textClipped | `nearTabBar` | - | Content scrolled under the floating tab bar: the audit reads it through the bar's scroll-edge blur. |
| 4 | dynamicType, textClipped | `scrollEdge` | - | A page scrolled to its bottom: the rows at its top edge fade out under the status bar and the navigation bar (some are partly off screen, y < 0), and those at the bottom sit under the tab bar's blur. The same elements are audited, at rest, in the page's top audit. |
| 5 | contrast | `noElement` | - | FOLLOW-UP. Identify the affected elements in reports without a label or frame. |
| 6 | contrast | `disabled` | - | A disabled control (opacity 0.38): WCAG 1.4.3 exempts inactive components. |
| 7 | contrast | `pixelsAtLeast(4.5)` | - | The audit reports a failure, but the rendered pixels of the element measure at least 4.5:1 at rest (it sampled a glow, a border, a tinted tile or the anti-aliased edge of a thin 10-12pt glyph). |
| 8 | contrast | `labelPattern("^[0-9$.,€—-]$")` | ["Home", "Worth"] | Hero amount glyphs (RollingAmount): one node per rolling digit, drawn over a text glow (UI_SPEC Home hero). |
| 9 | elementDetection | `noElement` | sheets and dialogs, pages scrolled to the bottom pages, ["Flow", "Categories", "Worth"] | FOLLOW-UP (name the regions): no element: the page behind a sheet or dialog is dimmed and hidden from accessibility while its text stays visible; on scrolled pages, and on Worth's first account row on a 912pt phone, the text under the tab bar's blur. |
| 10 | textClipped | `labelPattern(".*")` | every sheet and dialog | FOLLOW-UP (give the sheets a scrollable large detent and re-audit): text in a bottom sheet or dialog: the audit scales text without growing the presentation, which is sized from its measured content (and scrolls); even a plain SwiftUI .sheet with a .medium detent is reported. Checked at accessibility-XXXL in the screenshots. |
| 11 | hitRegion | `identifier("onboarding.dots")` | - | The tour's page indicator (8pt dots): one adjustable element (swipe up or down), not a tap target; the pages change by swiping and by Continue (48pt). |
| 12 | textClipped | `noElement` | ["Worth", "Settings"] | FOLLOW-UP (find the element): the audit names no element; the XXXL screenshots of Worth and Settings show every label complete. |
| 13 | all | `inKeyboard` | - | The system software keyboard. |
| 14 | dynamicType | `inNavigationBar` | - | Titles and bar buttons in the system navigation bar: UIKit bar items, which scale to the bar's own cap. |

A contrast report meets `pixelsAtLeast(4.5)` (row 7) when the screenshot, taken after the screen has come to rest, shows
the element at 4.5:1 or better (the commonest colour in its frame against the
colour furthest from it; anti-aliasing can only lower this). Every contrast
issue on a static text that it does not clear is fixed or listed.
