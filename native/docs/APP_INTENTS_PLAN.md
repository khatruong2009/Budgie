# App Intents: implementation plan

Status: **implemented, unbuilt** (2026-11-29; owner answers in section 9).
Phases 1 to 4 are written (section 12 lists what was built and what was
skipped) but have not been compiled: the project still needs
`xcodegen generate`, a zero-warning Xcode build and the tests of section 10.
Screen and behaviour notes now live in their owner docs (`UI_SPEC.md` "App
Intents and Siri", `PARITY_GAPS.md` "Swift-only additions",
`MIGRATION_SPEC.md` D15, `REAL_DEVICE_CHECKLISTS.md` "App Intents"); this
file keeps the decisions and what is still to do.

## 1. Goal and scope

Expose Budgie's main actions and numbers to the system through the App
Intents framework: Siri, Shortcuts, Spotlight's App Shortcuts, the Action
button, Control Center (iOS 18+), automations and, later, interactive
widgets. Users should be able to say "Log a $12 expense in Budgie", ask
"What's safe to spend in Budgie?", or build an automation that tops up a
goal on payday, without opening the app.

Out of scope: any network layer (AGENTS.md), any change to the store
format, Apple Intelligence assistant schemas (there is no finance domain to
adopt), and Live Activities.

## 2. What exists today

| Entry point | Code | Notes |
|---|---|---|
| Quick actions | `AppModel.registerShortcuts()`, `handleShortcut(_:)` (`App/AppModel+Routing.swift`) | Three dynamic items, same types and order as Flutter (`action_add_expense`, `action_add_income`, `action_voice_add`). |
| Deep links | `AppModel.open(_:)`, `SceneDelegate` | `budgetapp://add-income`, `add-expense`, `voice-add` (and `_` forms). |
| Widgets | `BudgetWidgets/BudgetWidgets.swift` | `BudgetQuickActions`, `BudgetVoiceAdd`: static, link via URL. Read cash flow from the App Group (`WidgetShared`). |
| Routing | `AppModel.pendingAdd: AddRoute?`, `takePendingAdd()`, `canOpenRoutes`, `AddFormPresenter` | A route waits for bootstrap, App Lock, onboarding and a running restore, then opens over whatever is showing (D14). |

Facts that shape the design:

- **The store lives in the app's Application Support, not the App Group.**
  The widget extension cannot read or write financial data; only the app
  process can. So every data intent is compiled into the **app target** and
  runs in the app process (iOS launches it in the background when needed).
- **One model.** `AppDelegate.model` is the single `@MainActor @Observable`
  `AppModel`. Intents must use that instance, never a second `AppModel`
  (two models would race on the same store file and the persistence
  tracker).
- **Bootstrap waits for protected data** (`ProtectedDataMonitor`, store file
  `completeUntilFirstUserAuthentication`) and runs migrations and the
  recurring generator. An intent that runs before the first unlock after a
  reboot cannot read anything.
- **Mutations** go through `AppModel` methods that `await persist(...)` and
  return a verified `Bool` / `SaveOutcome`. Writes already update the widget
  (`transactionsChanged()` → `syncWidget()`).
- **App Lock** (`appSettings.appLockEnabled`) gates the UI with Face ID /
  passcode, and **Hide balances** masks amounts in the app and the widget
  (D12). Siri and Shortcuts are a way around both unless the intents honour
  them (section 4).
- Minimum iOS is 17 (D17). App Intents, `AppShortcutsProvider`,
  `AppEntity`, `AppDependencyManager` and interactive widget buttons are
  iOS 16/17; `ControlWidget` and `IndexedEntity` are iOS 18 and need
  `#available` gates.

## 3. Architecture

### 3.1 Files and targets

New folder `native/Budgie/Intents/` (app target only):

| File | Contents |
|---|---|
| `IntentRuntime.swift` | `@MainActor` helper every intent calls first: `await model.start()`, then maps the model's state to an `IntentError` (below). Registered once in `AppDelegate.didFinishLaunching` with `AppDependencyManager.shared.add { AppDelegate.model }`; intents read it with `@Dependency var model: AppModel`. |
| `IntentError.swift` | `enum BudgieIntentError: Error, CustomLocalizedStringResourceConvertible`: `.deviceLocked` ("Unlock your iPhone first"), `.storeUnavailable` (phase `.blocked`), `.appLocked` (section 4), `.restoring`, `.notSaved` (persist returned false: "Saved on this iPhone's memory only; open Budgie and tap Retry"), `.rejected(String)` (validation copy the form would show), `.notFound`. |
| `Entities/*.swift` | `CategoryEntity`, `GoalEntity`, `AccountEntity`, `TagEntity`, later `TransactionEntity`, each with its `EntityQuery`. |
| `Enums.swift` | `TransactionTypeAppEnum` (expense, income), `BudgieTabAppEnum` (Home, Worth, Goals, Spend, Flow), `MonthAppEnum`-free: months are a `Date` parameter converted once (3.3). |
| `OpenIntents.swift`, `TransactionIntents.swift`, `GoalIntents.swift`, `WorthIntents.swift`, `ReadIntents.swift`, `SettingsIntents.swift` | The intents (section 5). |
| `BudgieShortcuts.swift` | `AppShortcutsProvider` (section 6). |
| `Snippets/*.swift` | Small SwiftUI result views (they run in the app process, so the design system and fonts are available). |

`native/Shared/Intents/` (compiled into both the app and the widget
extension) holds only the **open-app** intents that Control Center controls
and widget buttons need (section 7). They carry no data logic.

Regenerate the project with `xcodegen generate` and commit `project.pbxproj`.
No `project.yml` changes are needed beyond the new source paths (they are
inside existing `sources` folders).

### 3.2 The intent lifecycle

Every data intent follows the same steps, in `IntentRuntime.run { model in ... }`:

1. `await model.start()` (a no-op once `.ready`). If protected data is not
   available, do **not** wait indefinitely (bootstrap deliberately has no
   timeout): check `UIApplication.shared.isProtectedDataAvailable` first and
   throw `.deviceLocked`. Intents that touch data also set
   `static let authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication`,
   so iOS asks for the device passcode before running from the Lock Screen
   (this is the device unlock, not App Lock).
2. `phase == .blocked` → `.storeUnavailable`. `isRestoring` → `.restoring`
   (a write during a restore is refused today by `persist`; reads would show
   data about to be replaced).
3. App Lock and Hide balances policy (section 4).
4. Validate exactly as the matching form does (reuse its validation
   helpers; reject non-finite amounts; Dart-equivalent `trim`).
5. Call the existing `AppModel` mutation. `false` / `.failed` → `.notSaved`
   (memory is changed; the unsaved banner and the background retry take
   over, as for any failed save). `.rejected` → `.rejected(copy)`.
6. Return a value (for Shortcuts), a dialog (for Siri) and, where useful, a
   snippet view.

No intent writes to the store directly or adds a new mutation path. If an
intent needs something the model cannot do yet, the method is added to
`AppModel` (and to BudgieCore with a Dart-oracle fixture where it is a
calculation), and the UI can use it too.

### 3.3 Dates, money and strings at the boundary

- App Intents hand over `Date`. Convert once, in one helper
  (`DartDateTime(date:timeZone:)` via `model.calendar`), to the local
  calendar day, then use only `DartDateTime` / `DartCalendar` (rule
  "Dates and time"). A transaction date with no time keeps what the form
  stores for a picked day. Unit-test the helper across DST in New York,
  Santiago and Beirut (the zones `verify-swift-output-in-dart.sh` uses).
- Amounts are `Double` parameters with
  `@Parameter(..., inclusiveRange:)` > 0, checked for `isFinite`. Not
  `IntentCurrencyAmount`: the app has one base currency
  (`appSettings.baseCurrency`) and stores plain numbers; a currency picker
  in Shortcuts would suggest a conversion the app does not do.
- Every amount in a dialog or snippet goes through `model.moneyFormatter`,
  so Hide balances and the locale override apply.
- Entity queries that match names (Siri "in Dining") compare with the same
  case-insensitive rule the app's pickers use; ordering follows the app's
  lists (categories in `sortOrder`, goals in `SavingsGoalRecord.sorted`).

### 3.4 Routes that open the app

Open-app intents reuse the existing route queue: set `model.pendingAdd`
(or a new pending route) and let `MainView` / `AddFormPresenter` open it
when `canOpenRoutes` is true, exactly as a quick action does. This keeps
App Lock, onboarding and restore gating in one place.

Two route additions:

- `AddRoute` gains an optional prefill: `case expense(Prefill?)`,
  `income(Prefill?)` (amount, description, category, date), carried into
  `TransactionFormView` the way the voice flow's draft already is. The URL
  and quick-action paths keep passing `nil`, so their behaviour is
  unchanged (`RoutingTests`).
- A `pendingTab: MainView.Tab?` (and later `pendingGoal` / `pendingAccount`)
  that `MainView` consumes to switch tabs and push a detail page. Move
  `MainView.Tab` to `AppModelTypes.swift` so the model can name it.

Open-app intents use `static let openAppWhenRun = true` on iOS 17 (and
`supportedModes = .foreground` where the iOS 26 SDK requires it, behind
`#available`).

## 4. Privacy: App Lock and Hide balances (owner decision)

Siri can speak results on a locked phone and Shortcuts can pass numbers to
other apps, so the intents must not undo App Lock or Hide balances.

Policy (Q1 and Q2 decided 2026-11-29):

| Intent kind | App Lock off | App Lock on |
|---|---|---|
| Open the app (add form, voice, tab) | Opens | Opens; the lock screen shows first (existing route gating). |
| Write without reading back (log a transaction, add to a goal, update a balance) | Runs in the background | Runs, and Siri confirms without amounts or totals ("Added to Budgie"). |
| Read (safe to spend, summaries, net worth, goal progress, find transactions) | Runs; amounts masked when Hide balances is on | Refuses with "Budgie is locked. Open Budgie to see this" and a `needsToContinueInForegroundError` continuation that opens Home. |
| Entity queries (category, goal, account names for parameters) | Returns names | Goal and account names are returned (they appear in Shortcuts' editor); balances and amounts are never part of an entity's display representation. |
| Transaction queries, edit and delete (5.2) | Runs | Refuses like a read: transaction descriptions are financial data. The `TransactionEntity` query returns nothing, so Shortcuts' editor shows no rows. |

Hide balances on: dialogs and snippets show the masked form by default.
Every read intent has a **"Show real amount"** Boolean parameter (default
off). When the user turns it on in their shortcut, or says so to Siri, the
output value, the dialog and the snippet carry the real number; when it is
off, the output value is nil and the dialog masked. With Hide balances off
the parameter has no effect. App Lock still wins: a read never runs in the
background while it is on.

Spotlight indexing of app data (`IndexedEntity`) is not planned (Q4).
The App Shortcuts in section 6 already show in Spotlight without indexing
anything, and indexing goal or account names would put financial labels
outside App Lock for little gain.

Record the approved policy in `PARITY_GAPS.md` (Swift-only feature) and the
App Lock section of `UI_SPEC.md`.

## 5. Intent catalogue

Priority: **P1** ships first, **P2** next, **P3** later or only if asked.

### 5.1 Open the app (foreground)

| Intent | Parameters | Does | P |
|---|---|---|---|
| `AddExpenseIntent` / `AddIncomeIntent` | optional amount, description, category, date | Opens the add form, prefilled (3.4). Same form, same Save. | P1 |
| `AddByVoiceIntent` | none | `pendingAdd = .voice`. Voice stays foreground-only (FULL_APP_PLAN section 6), so this never records in the background. | P1 |
| `OpenTabIntent` | tab (`BudgieTabAppEnum`) | Switches tab. | P2 |
| `OpenGoalIntent` / `OpenAccountIntent` / `OpenTransactionIntent` | goal / account / transaction entity | Goals tab, Worth account history, or the transaction's edit form. | P3 |

These three P1 intents replace nothing: quick actions and `budgetapp://`
links stay, byte for byte, because Flutter-era home screens, widgets and
the `SystemIntegrationUITests` depend on them.

### 5.2 Transactions (background)

| Intent | Parameters | Does | P |
|---|---|---|---|
| `LogTransactionIntent` | type (default expense), amount, description, optional category, optional date (default today), optional tags | `model.addTransaction`. With no category, apply `gatedSuggestion(type:description:amount:)` (the form's rule suggestion), else the type's default category as the form does. Dialog: "Added $12.50 Coffee to Dining." Returns the new `TransactionEntity`. | P1 |
| `GenerateDueRecurringIntent` | none | `model.generateDueNow()`; returns the count. Mostly redundant (launch already generates), useful for automations. | P3 |

#### Find, edit and delete (Q5, P2)

| Intent | Parameters | Does | P |
|---|---|---|---|
| `FindTransactionsIntent` | optional type, month, category, tags, description contains, amount range; sort (newest first by default); limit (default 20, at most 200) | Returns `[TransactionEntity]`. Implemented as an `EntityPropertyQuery` so Shortcuts' own "Find Transactions where..." action works too. | P2 |
| `EditTransactionIntent` | transaction entity; optional amount, description, category, date, tags, type | `model.updateTransaction(id:_:)`. Fields left empty keep the stored value exactly (rule "Numbers"). Same validation as the edit form. | P2 |
| `DeleteTransactionIntent` | transaction entity(s) | `requestConfirmation` ("Delete Coffee, $12.50, Nov 28?"), then `model.deleteTransaction(id:)` for each. A transaction made by a recurring template is deleted as the app's swipe-to-delete does. | P2 |

`TransactionEntity`: id = transaction id; display = description and date,
amount as the subtitle through `model.moneyFormatter` (masked under Hide
balances); properties type, amount, category, date, tags for Shortcuts.
Queries read `model.ledger` (`LedgerIndex`, already built off the main
thread), never re-scan `data` rows; `entities(for:)` looks ids up in it and
drops missing ones. Suggested entities: the latest 20. Filtering by month
uses `DartCalendar` month bounds; description matching uses the app's
search rule (D8: description only, case-insensitive). `LogTransactionIntent`
returns the new `TransactionEntity`, so "log, then add a tag" chains work.

### 5.3 Goals and Worth (background)

| Intent | Parameters | Does | P |
|---|---|---|---|
| `AddToGoalIntent` | goal entity, amount | `model.allocateToSavingsGoal` (no transaction, as in the app). When it completes the goal, the dialog says so; the in-app celebration is not shown. | P1 |
| `UpdateAccountBalanceIntent` | account entity, amount, optional date | `model.updateNetWorthEntry` with the entity's current name and type and a snapshot for the date's month (same rules as the Worth editor's "update balance"). | P2 |
| `AddGoalIntent` | name, target, target date | `model.addSavingsGoal` (the form's validation). | P3 |

### 5.4 Reads (background, return values)

| Intent | Returns | Source | P |
|---|---|---|---|
| `GetSafeToSpendIntent` | safe to spend, daily allowance | `SafeToSpendBreakdown` for the current month, as Home's hero | P1 |
| `GetMonthSummaryIntent` | income, expenses, net for a month (default current) | `model.ledger.summary(forMonth:)` | P1 |
| `GetBudgetStatusIntent` | spent, limit, remaining for a category | `budgetOverview(forMonth:)` | P2 |
| `GetNetWorthIntent` | net worth, change vs last month | `currentWorthCache()` / `netWorthChange(forMonth:)` | P2 |
| `GetGoalProgressIntent` | saved, target, percent | the goal record | P2 |

Each returns `ReturnsValue<Double>` (or a small `AppEntity`/struct with
named properties where there are several numbers) plus a dialog and a
snippet that reuses the design system's card look. Percentages use
`DartFixed.toStringAsFixed`. Values are the same functions the screens call,
so no new calculation and no new fixture; any helper that has to be
extracted into BudgieCore gets one.

### 5.5 Settings (background)

| Intent | Does | P |
|---|---|---|
| `SetHideBalancesIntent` (on, off, toggle) | `model.setHideBalances`; widget follows via `syncWidgetPrivacy()`. | P2 |
| `HideBalancesFocusFilter` (`SetFocusFilterIntent`) | Hide balances while a Focus is on (e.g. Work), restore the user's own setting after. Needs a "set by Focus" flag kept in preferences, not the store. | P3 |

No intents turn App Lock off or change currency or locale.

Known limit of the Focus filter: it needs the store, and the store is
readable only while protected data is available. When Budgie is not
already running and the Focus starts or ends on a locked, passcode-protected
phone (the usual case for a scheduled Focus), the filter fails with "unlock
your device" and the setting stays as it was: balances are not hidden when
the Focus begins, and stay hidden when it ends (the safe side). Lifting this
would mean bootstrapping against the store file's own protection class
(`completeUntilFirstUserAuthentication`) instead of
`isProtectedDataAvailable`, an `AppModel` bootstrap change left to the owner.

### 5.6 Entities

| Entity | id | Display | Query |
|---|---|---|---|
| `TransactionEntity` | transaction id | description, date; amount subtitle (masked under Hide balances) | `LedgerIndex`; property query (5.2). |
| `CategoryEntity` | `CategoryInfo.id` (plus type) | name, SF Symbol from the category's icon mapping | `categoryDefinitions(type:includeArchived: false)`; string search by name; suggested = the type's list in order. Parameter filtered by the chosen transaction type through `@IntentParameterDependency`. |
| `GoalEntity` | goal id | name | `savingsGoals`; incomplete goals suggested first. |
| `AccountEntity` | net worth entry id | name, asset or liability | `data.netWorthEntries` (non-deleted). |
| `TagEntity` | tag id | name | `model.tags`. |

Transactions store the category **name**; the intent resolves the entity
back to the name at perform time and fails with `.notFound` if it was
renamed or archived since the shortcut was built.

## 6. App Shortcuts (Siri phrases, Spotlight, Action button)

`BudgieShortcuts: AppShortcutsProvider` (at most 10). Every phrase contains
`\(.applicationName)`. Proposed set:

1. Log an expense: "Log an expense in \(.applicationName)", "Add an expense to \(.applicationName)" → `LogTransactionIntent` (expense), asks for amount and description.
2. Log income → `LogTransactionIntent` (income).
3. Add by voice: "Add a transaction by voice in \(.applicationName)" → `AddByVoiceIntent`.
4. Safe to spend: "What's safe to spend in \(.applicationName)" → `GetSafeToSpendIntent`.
5. This month: "How am I doing this month in \(.applicationName)" → `GetMonthSummaryIntent`.
6. Add to a goal: "Add money to \(\.$goal) in \(.applicationName)" → `AddToGoalIntent` (parameterised phrase; call `BudgieShortcuts.updateAppShortcutParameters()` after goal changes).
7. Update a balance: "Update \(\.$account) in \(.applicationName)" (P2).
8. Net worth (P2).
9. Recent transactions: "Show my recent transactions in \(.applicationName)" → `FindTransactionsIntent` (P2).

Titles, SF Symbols and `shortTitle`s match the app's copy; the tile colour
uses `AppShortcutsProvider.shortcutTileColor`. English only, as the app.

`updateAppShortcutParameters()` is called from the goal and account
mutation paths (once per saved change, not per render).

## 7. Control Center, Lock Screen and widgets

- **Controls (iOS 18+, P2).** Add `ControlWidgetButton`s to the widget
  bundle, behind `if #available(iOS 18, *)`: "Add Expense", "Add Income",
  "Add by Voice". Their intents live in `native/Shared/Intents/` (built into
  both targets) and only open the app with the matching route, so they need
  no store access. A spike must first confirm on a device that an
  `openAppWhenRun` intent compiled into both targets runs its `perform()` in
  the app process on iOS 18 and 26 (and that the route then opens over a
  presented sheet, as `RouteOverPresentationUITests` checks for links).
  These also give Action button and Lock Screen placements.
- **Interactive widget buttons (P3).** Buttons on a widget run their intent
  in the extension, which cannot reach the store. Converting the existing
  `widgetURL` / `Link`s to intents is therefore no gain, and the URLs must
  stay for Flutter parity. Leave the widgets as they are. A future
  "log a usual expense" widget would need the store (or a write queue) in
  the App Group, which is a store-format change: out of scope.
- **Widget kinds, families and App Group keys stay unchanged** (UI_SPEC,
  Home screen widgets).

## 8. Phases

| Phase | Contents | Size |
|---|---|---|
| 0. Spike | Spike: a throwaway intent that runs `model.start()` from Shortcuts with the app killed, on a device after reboot (before and after first unlock), with App Lock on. Confirms 3.2 step 1 and the dependency injection with the UIKit lifecycle (`AppDelegate` / `Runner.SceneDelegate`). | S |
| 1. Foundations | `IntentRuntime`, errors, `AppDependencyManager` registration, date helper and tests, `AddRoute` prefill, `pendingTab`, `CategoryEntity`, `GoalEntity`, `TransactionEntity` (display and id lookup), enums, the "Show real amount" parameter helper. | M |
| 2. P1 intents | Add expense / income / voice (open), `LogTransactionIntent`, `AddToGoalIntent`, `GetSafeToSpendIntent`, `GetMonthSummaryIntent`, App Shortcuts 1-6, snippets. | M |
| 3. P2 | Find / edit / delete transactions, `OpenTabIntent`, `AccountEntity`, `UpdateAccountBalanceIntent`, budget / net worth / goal reads, Hide balances intent, Control Center controls. | M |
| 4. P3 (optional) | Focus filter, open-entity intents, `AddGoalIntent`, recurring. | M |
| 5. Docs and release | PARITY_GAPS, UI_SPEC, REAL_DEVICE_CHECKLISTS, privacy label review (no new data leaves the device), App Store "What's New". | S |

Each phase is a separate PR that passes the gates in section 10.

## 9. Decisions (owner, 2026-11-29)

- **Q1** App Lock on, background writes: run, and Siri confirms without amounts or totals.
- **Q2** Hide balances on: the real number is given when the user asks for it, through the read intents' "Show real amount" parameter (default off). Masked otherwise.
- **Q3** `LogTransactionIntent` applies categorisation rules when no category is given.
- **Q4** Spotlight indexing: owner unsure. Recommendation adopted: do not index (section 4). Revisit only if users ask to find goals or accounts from Spotlight.
- **Q5** Find, edit and delete transactions from Shortcuts: yes (5.2, P2).

## 10. Testing and verification

- **App unit tests** (`BudgieAppTests/IntentTests.swift`): each intent's
  `perform()` against an `AppModel` on a scratch Application Support and
  preferences suite (as the other model tests do), injected through the
  dependency. Cases: happy path, non-finite or zero amount, unknown or
  archived category, renamed goal, App Lock on, Hide balances on with
  "Show real amount" off and on, a find query's filters and limit, an edit
  that leaves fields empty (stored values unchanged), a deleted or missing
  transaction entity, restore
  running, failed save (`.notSaved`), store blocked. Plus routing tests for
  the prefilled `AddRoute` and `pendingTab`, and the date helper across DST.
- **Store parity:** intents only call existing mutations, so the format does
  not change, but run `native/scripts/verify-swift-output-in-dart.sh` on a
  store written by `LogTransactionIntent`, `EditTransactionIntent`,
  `DeleteTransactionIntent`, `AddToGoalIntent` and
  `UpdateAccountBalanceIntent` (New York, Santiago, Beirut) to prove the
  boundary conversions write the same records as the forms.
- **UI tests:** extend `RouteOverPresentationUITests` with the open-app
  intents (run through a DEBUG launch hook that calls the intent, since
  XCUITest cannot drive Siri); keep `SystemIntegrationUITests` and
  `system_flow.sh` green to prove quick actions and links are untouched.
- **Accessibility:** snippets use the design system's text styles, VoiceOver
  labels and a Reduce Motion path; add them to the accessibility audit
  screens.
- **Real device** (`REAL_DEVICE_CHECKLISTS.md`, new section): Siri phrases,
  Shortcuts with the app killed, Lock Screen run (passcode prompt), first
  run after reboot (`.deviceLocked`), App Lock on, Hide balances on, Action
  button, Control Center controls on iOS 18 and 26, widget value updating
  after a background log.
- **Gates before each PR:** `cd native/BudgieCore && swift test`,
  `xcodegen generate`, a zero-warning simulator build (Swift 6 strict
  concurrency: intents are `@MainActor` where they touch the model), and
  `native/scripts/ui_flow.sh`.

## 11. Doc updates when it lands (done 2026-11-29)

- `PARITY_GAPS.md`, "Features added after the MVP": App Intents are
  Swift-only; the Flutter app ignores them, and an in-place downgrade to
  3.4.0 loses nothing (no store or preference format change; a Focus
  filter flag, if built, is a Swift-only preference).
- `UI_SPEC.md`: snippets, the intent copy, and the App Lock section.
- `MIGRATION_SPEC.md` section 3: any new preference key (Focus filter).
- `AGENTS.md`: add `Budgie/Intents/` to the native table.

## 12. Implementation status (2026-11-29)

Written in `native/Budgie/Intents/`, `native/Shared/Intents/` and
`native/BudgetWidgets/BudgetControls.swift`, with small route changes in
`App/AppModelTypes.swift`, `App/AppModel+Routing.swift`, `Views/MainView.swift`,
`Views/AddFormPresenter.swift` and `Views/TransactionFormView.swift`. Not yet
compiled: no Swift toolchain was available, so nothing below has passed a
build, `swift test` or the app tests.

### Built

- **Foundations:** `IntentRuntime` (start-up checks without waiting on a
  locked device, App Lock / Hide balances policy per `IntentAccess`, save
  outcome mapping, the form's amount rule, Dart `trim`), `IntentSession`
  (formatter with "Show real amount", day and month conversion),
  `BudgieIntentError`, `AppDependencyManager` registration in
  `AppDelegate.didFinishLaunching`, the date helper
  (`BudgieCore/Dates/DartCalendar+Date.swift`, `DateBoundaryTests` across
  DST in New York, Santiago and Beirut), `AddRoute.expense(AddPrefill?)` /
  `.income(AddPrefill?)`, a new `.edit(transactionID:)` route, `AppTab` and
  `pendingTab`, the enums, and the entities `CategoryEntity`, `GoalEntity`,
  `AccountEntity`, `TagEntity`, `TransactionEntity` (with
  `TransactionQuery: EntityPropertyQuery`).
- **P1:** `AddExpenseIntent`, `AddIncomeIntent` (prefilled form),
  `AddByVoiceIntent`, `LogTransactionIntent` (rules when no category, Q3),
  `AddToGoalIntent`, `GetSafeToSpendIntent`, `GetMonthSummaryIntent`, the
  `ReadSnippet` card.
- **P2:** `FindTransactionsIntent` (titled "Search Transactions", since
  Shortcuts builds its own "Find Transactions" from the property query),
  `EditTransactionIntent`, `DeleteTransactionIntent` (with
  `requestConfirmation`), `OpenTabIntent`, `UpdateAccountBalanceIntent`,
  `GetBudgetStatusIntent`, `GetNetWorthIntent`, `GetGoalProgressIntent`,
  `SetHideBalancesIntent`, and the three Control Center controls (iOS 18,
  new kinds; open-app intents in `Shared/Intents/ControlIntents.swift`, which
  reach the app's routing through a conformance only the app target adds).
- **P3:** `HideBalancesFocusFilter` (with the Swift-only preference
  `native.intents.hideBalancesSetByFocus`), `OpenTransactionIntent`,
  `AddGoalIntent`, `GenerateDueRecurringIntent`.
- **App Shortcuts:** the nine of section 6, all phrases with
  `\(.applicationName)`, tile colour navy.
- **Tests (unbuilt):** `BudgieAppTests/IntentTests.swift` (35 cases: start
  and restore checks, App Lock, Hide balances with "Show real amount",
  validation, a failed save, rules, category rename / archive / type, the
  add-form prefill, find filters / limit / sort, an edit with empty fields,
  a missing transaction, the delete confirmation, the date range, goals,
  accounts, the Focus filter, the App Shortcuts limit and the parameter
  refresh), routing cases in `RoutingTests.swift`, and `DateBoundaryTests`.

### Changed from the plan

- `updateAppShortcutParameters()` is called by one observer of the model
  (`ShortcutParameterRefresh` in `BudgieShortcuts.swift`) when the goal or
  account names change, instead of from each mutation path; it also covers
  a restore and a CSV import.
- `GetGoalProgressIntent`'s percent is returned under Hide balances (it is
  not an amount); its amounts follow Q2.
- The Settings toggle for Hide balances and `SetHideBalancesIntent` both
  clear the Focus flag (`setHideBalancesByUser`): a value the user picks
  is theirs, so a Focus ending later leaves it alone (MIGRATION_SPEC D15).

### Skipped

- `OpenGoalIntent`, `OpenAccountIntent` (P3): the routing has no pending
  goal or account page to push; `OpenTabIntent` covers the tab switch.
- `supportedModes` (iOS 26): left out until the project builds with the
  iOS 26 SDK; `openAppWhenRun` still works there.
- `IndexedEntity` / Spotlight indexing (Q4) and interactive widget buttons
  (section 7): not planned.
- Snippets for writes: writes answer with a dialog only.

### Still to do

1. `cd native && xcodegen generate`, commit `project.pbxproj`, build with
   zero warnings (Swift 6), fix what the compiler finds, run
   `cd native/BudgieCore && swift test` and the app tests.
2. `native/scripts/ui_flow.sh` and `system_flow.sh` (quick actions, links
   and widgets unchanged).
3. `verify-swift-output-in-dart.sh` on a store written by Log, Edit, Delete,
   Add to Goal and Update Account Balance (section 10).
4. UI tests for the open-app intents (`RouteOverPresentationUITests`
   through a DEBUG launch hook) and the snippet in the accessibility audit:
   not written.
5. The device spike and checklist (`REAL_DEVICE_CHECKLISTS.md` "App
   Intents"), including the controls spike on iOS 18 and 26.
6. Release: privacy label review (no new data leaves the device) and the
   App Store "What's New".
