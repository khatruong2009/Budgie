# Budgie UI and UX audit

**23 December 2026** · iOS 4.1.0 (5) · `626a907` · Review and implementation checklist

[Implementation review](#implementation-review) · [Illustrated review](../../output/pdf/budgie-ui-ux-audit.pdf) · [Six interactive comparisons](../../output/budgie-design-studies.html) · [Original audit coverage](#original-audit-coverage) · [Suggested rollout](#suggested-rollout)

**Preserve the identity. Fix the moments when the app contradicts a person’s work.** Gabarito, the monospaced amounts, the bird, the warm Paper palette and the dark Midnight palette make Budgie recognizable. Month totals, category drills, actionable Flow insights, the voice review step and the detailed Worth timeline are worth retaining. Most of the opportunity is in how Budgie moves between them.

Start with the eight [priority fixes](#first-fixes). Then use the design studies to try a shorter Home screen, a first transaction, a repeat schedule, a search, a spending breakdown and a large-text budget editor. The studies are static screen concepts with working comparison controls. All money and names are fictional.

Source line links open the audited revision. For the implemented screen behavior, see the [current UI specification](UI_SPEC.md) and the [changes from Flutter](PARITY_GAPS.md).

## Decisions at a glance

| Sequence | Start here | Scope | Illustrated pages |
|---|---|---|---|
| [01–08 · First fixes](#first-fixes) | Explain the cutoff and protect manual choices. Keep controls visible with the keyboard open. Define the privacy and widget boundaries. | Text, layout and state | 3–4, 8–13, 20 |
| [09–13 · Daily use](#daily-use) | Keep filters local, share a transaction list and support a first entry. | Navigation and forms | 5–7, 14–15 |
| [14–17 · Charts and plans](#reading-the-charts-and-planning-ahead) | Match bars to percentages, name active months, reveal history and explain contributions. | Chart presentation and copy | 16–19 |
| [18–19 · Refinements](#refinements) | Guide file actions and tune the palette, type and movement. | Targeted visual changes | 20–21 |

For the first implementation pass, add a truthful cutoff note, keep amounts and keyboard actions visible, preserve the recurring draft and ensure manual corrections win. Address the privacy and currency issues alongside those changes. The broader ledger and dashboard proposals can be tested independently.

## Reading the checklist

- **P1** addresses a misleading number, a hidden action or amount, a lost choice, or an unexpected disclosure. **P2** addresses repeated effort and interpretation. **P3** improves consistency or occasional workflows. Priorities are an expert assessment. There is no telemetry or user-study sample behind them.
- **S** means localized text or layout, **M** means state or component work across screens, **L** means coordinated navigation, data or interaction changes. Estimates describe scope. The first safe improvement may be smaller.
- **Observed** means a captured simulator interaction. **Code** means a traced path without a live end-to-end check. **Measured** means view frames, arithmetic or token contrast. Each checkbox is a proposed acceptance test.
- This is a point-in-time review. [Screen behavior](UI_SPEC.md), [cross-cutting rules](FULL_APP_PLAN.md), [migration contracts](MIGRATION_SPEC.md) and [documented Flutter differences](PARITY_GAPS.md) remain authoritative. Check each intentional behavior change against the relevant specification. Keep the store, legacy keys, dates, formatting, local-first operation and verified writes intact.

## First fixes

### 01 · Explain why a new expense is missing from the estimate

**P1 · S for disclosure, L for any change in dates · Observed + code**

On a clean SE, add **New shoes**, $42.50, General, and leave the date at its default. Recent activity shows the exact expense on Dec 23. Home rounds expenses to $43. Open **Safe to spend** and **Expenses recorded** still reads $0.00. The conflict is between those two records. A $0 safe allowance alone would not prove a problem.

The default date contains the current time. Picking a day explicitly gives midnight. The estimate compares the full timestamp with the start of the effective day. This is a [documented compatibility decision](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/docs/PARITY_GAPS.md#L38). The same rule merits a check on the last day of a closed month.

**Change** the breakdown to identify its cutoff and flag excluded entries. In this example, “Through Dec 23 at 12:00 AM · 1 later entry excluded” with a link to that entry is truthful. Make the card say “Estimate” and surface the exclusion before someone relies on it. Avoid including an amount in that explanation when balances are hidden.

- [ ] Compare a default-time expense, an explicit same-day selection, a same-day income, a future entry, midnight rollover and the last day of a past month. Verify the recorded rows individually. A budget reserve can offset an expense in the final number.
- [ ] If product owners choose to include entries through now, specify future dates, month boundaries, DST, recurring bills and reserves first. Add a fixture for the intended delta and record the parity change. Avoid rewriting stored timestamps.

[Entry date](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L136) · [Estimate inputs](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeView.swift#L110) · [Timestamp check](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/SafeToSpend.swift#L43) · [Day clamp](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/SafeToSpend.swift#L99)

### 02 · Reserve space for actions where people read amounts

**P1 · M · Observed + measured**

On the 375 × 667 pt SE, the Expenses comparison extends from x=210.5 to 326 and y=459.3 to 473.8. The mic starts at x=306 and y=454. Their frames overlap by **20 × 14.5 pt**. On the 402 × 874 pt phone after one swipe, Voice and Add cover parts of the $7.95 and $47.50 rows. Scrolling farther uncovers them. Worth’s segment and Goals’ status badge also sit under a floating action in captured positions.

**Change** the common action placement. Try an opaque inset above the five tabs with a labeled primary action and a separate mic. Reuse the existing bottom-band layout where appropriate. A shorter header or a trailing action in the navigation bar may work better on very short screens. Extra bottom padding alone only helps at the end of the list.

- [ ] At the top, midway and at rest after scrolling, no amount, status or selector shares space with a fixed action. Check Home, Worth and Goals in both themes, enlarged text, landscape and the compact rail layout.
- [ ] Keep single-tap Add, Voice, quick expense and accessibility actions. Aim for 44 × 44 pt targets with adequate separation. Preserve system tab navigation.

[Home actions](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeView.swift#L36) · [Shared placement](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Components/Chrome.swift#L224) · [Apple’s guidance on buttons](https://developer.apple.com/design/human-interface-guidelines/buttons)

### 03 · Carry an expense into its repeat schedule

**P1 · M · Observed + code**

Enter **$39.95 · Gym membership · Health**. Tap **Make this recurring**. The next form shows a $0.00 placeholder, an empty description and General. Cancel dismisses the entire sheet. Only the transaction type was passed forward. No saved transaction was deleted.

**Change** to a reversible scheduling step. Retain type, amount, description, available category and the intended first date. Keep the draft in memory. Carry over the existing three-date preview. A due schedule can generate transactions immediately, so show the count and total that will post on save. Explain when tags cannot be applied to the recurring template. Preserve them on Back.

- [ ] Back recovers every field. Submitting a new schedule due today creates exactly one first instance for that schedule. Future starts create none today. A past start previews catch-up entries. Test income, day 31, a localized decimal, invalid dates and a failed save.
- [ ] The existing transaction editor also offers “Make this recurring”. When the original is already recorded, propose the next date and make any first-day duplication risk explicit. Keep template editing and generated history separate. Check the agreed divergence from the Flutter form.

[Switch](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L107) · [Initial fields](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Recurring/RecurringFormView.swift#L47) · [Preview](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Recurring/RecurringFormView.swift#L246) · [Generation on save](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/App/AppModel+Transactions.swift#L42)

### 04 · Let a manual correction outrank a rule

**P1 · M · Observed + code**

With a Cafe rule for Eating Out and Work, enter $17 and “Cafe”. Set the category to Groceries, then append 5 to make $175. **Eating Out silently returns.** The same assignment also replaces the selected tag set in code. This can silently change which budget receives an expense.

**Change** to suggestions with an origin, for example “Suggested by Cafe · Undo”. Track user changes separately for category and tags. After an override, offer **Apply rule** instead of silently reapplying that field. Explain a category reset when a switch to Income invalidates it.

- [ ] Check both typing orders, amount thresholds, changed descriptions, tag removal, an existing record, prefilled voice entries and type switches. An untouched field can still benefit from rules. A manually corrected field stays corrected through save and reopen.
- [ ] Record the deliberate interaction change from Flutter. Leave rule priority, matching, stored identifiers and string comparison unchanged.

[Edit triggers](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L181) · [Suggestion assignment](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L310) · [Apple’s data-entry guidance](https://developer.apple.com/design/human-interface-guidelines/entering-data)


### 05 · Make the boundary around voice entry visible

**P1 · M · Observed with a local stub + code**

The skippable tour mentions sending a recording to OpenAI. On Voice, the sheet starts the recording flow on appearance. During recording the prominent action says **Stop**. Stop, the 30-second limit and a background event can start processing. Dismissing can cancel, but the choice is hard to see. The configured client sends audio for transcription, then the transcript, local date and expense and income category names to prepare a draft. These names can include custom categories. The editable preview is a strength. No payment or entry is committed by Stop.

**Change** the first use from every entry point to a brief explanation before recording. Suggested copy reads “OpenAI uses your recording, transcript, today’s date and category names to draft an entry. You review it before saving.” Give **Discard** and **Stop and send** clear, separate actions. On interruption, keep a stopped recording local pending a choice, or discard it. Do not treat a lock, time limit or call as a send gesture.

- [ ] Starting from Home, a quick action, deep link or widget reaches the same explanation. Check mic denial, timeout, interruption, no speech, retry, cancellation, no network and app lock. Explain whether Retry uses the same audio or starts a new recording.
- [ ] With a stubbed client, verify no send after Discard or unintended backgrounding. Check file cleanup and confirm exactly one explicit Add is required to save. Review the change against the project's approved voice behavior and copy.

[Tour copy](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/OnboardingView.swift#L33) · [Recorder](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Voice/VoiceRecordingSheet.swift#L85) · [Background event](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Voice/VoiceEntryModel.swift#L197) · [Stop path](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Voice/VoiceEntryModel.swift#L260) · [Voice service](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Voice/VoiceEntryModel.swift#L51) · [Client inputs](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Voice/OpenAIVoiceClient.swift#L141) · [Apple’s privacy guidance](https://developer.apple.com/design/human-interface-guidelines/privacy)


### 06 · Keep forms operable at the largest text size

**P1 · M · Observed + measured**

At Accessibility XXXL on the 402 × 874 pt phone, open the Groceries budget with the software keyboard. Save spans y=542.7–594.7 and Remove y=606.7–658.7. The keyboard frame starts at y=589. It covers the lower part of Save and the whole Remove button. XCTest reported `isHittable == false` for Remove at that moment. This does not establish that it is impossible to dismiss the keyboard by another route.

In Add savings goal, “Jun 23, 2027” breaks into fragments and Cancel becomes “Can…”. Submitting a name without a target leaves the validation message below the visible field area. Expense and Income truncate to “Expe…” and “Inco…” in Add Expense. The accessibility tree retains the full labels, which does not solve the visual problem.

**Change** the limit editor to allow a large sheet and scrolling content, a keyboard-safe action stack and an explicit Done control. Stack dialog buttons, date labels and values when they cannot fit. Let the type selector take the available width or change to labeled rows. Focus and scroll to the first invalid field. Preserve existing announcements.

- [ ] With keyboard visible on the smallest and regular phone, reach and operate Save, Remove, Cancel and both types without shrinking text. Keep destructive confirmation. Validate with the software keyboard, a hardware keyboard, long dates, VoiceOver, Bold Text and the largest size.
- [ ] Check the amount itself. Worth split $38,064 after the 0, Flow split $2,039 after the 0, and Spend truncated “vs November” inside the donut. Give the number a full row, stack metrics and move comparisons outside the plot. Verify all digits and the sign are readable.

[Limit sheet](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/BudgetLimitSheet.swift#L45) · [Target date](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Goals/GoalForm.swift#L97) · [Date component](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Components/Fields.swift#L242) · [Dialog buttons](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Components/Chrome.swift#L555) · [Type control](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L507) · [Worth split](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Worth/WorthView.swift#L230) · [Flow metrics](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowView.swift#L156) · [Apple’s typography guidance](https://developer.apple.com/design/human-interface-guidelines/typography)


### 07 · Set a clear boundary for Hide balances

**P1 · M · Observed + code**

The setting promises “Mask amounts throughout the app”. All five dashboards masked amounts in this run. Tapping the masked Blue Bird Cafe row immediately exposed **7.95** in the focused Amount field. On Goals → Add money, both the $25 and $100 chips displayed **••••**. Both were exposed to accessibility as “Fill amount ••••”. The second chip filled **100.00**. People have to guess which amount they are choosing.

**Change** the subtitle to describe the actual boundary, for example “Hide amounts in summaries and lists. Editing and exported files show values.” For a stronger privacy mode, require a deliberate reveal before reading an existing amount. Treat the two presets as non-personal constants with distinguishable labels, or hide them entirely while masking. Explain what Finish goal will reveal.

- [ ] Check app, widget, accessibility values, app switcher, edit, undo, export, presets and remaining-goal amounts with masking on and off. Never expose a hidden amount through an announcement or confirmation. Distinguish the two actions visually and verbally.
- [ ] Keep App lock separate. This is about visibility while using an unlocked app. Preserve the local settings and widget privacy sync.

[Setting](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/SettingsView.swift#L142) · [Editor initialization](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L72) · [Goal presets](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Goals/AllocationDialog.swift#L56) · [Money formatting](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Formatting/MoneyFormatter.swift#L27)


### 08 · Use one currency across the app and widgets

**P1 for the widget, P2 for Settings copy · M · Code**

The app formats amounts with the selected base currency and number format. The two widget surfaces read a cached amount, month and mask flag. Their formatter fixes the locale to `en_US` and uses a currency style without the app’s currency code. A euro or yen amount can appear with a dollar sign. This is a source finding. I did not install a widget on a Home Screen.

Currency selection relabels stored numbers without conversion. “Match device” also resolves a missing locale to English formatting under the current compatibility contract. These two settings deserve separate previews.

**Change** to a sample such as “€1,234.56 · Changes the display currency. Existing amounts keep their numeric value.” Offer a neutral display when legacy widget data lacks currency metadata. Evaluate an optional, separately named App Group value for currency and format. Preserve existing keys, widget kinds, masking and upgrade behavior. Reuse app formatting where the extension permits.

- [ ] Check the app and both widgets with USD, EUR, JPY, negative amounts, different number formats, old caches, a rolled-over month and Hide balances. Confirm a currency change refreshes the widget and leaves stored values untouched.
- [ ] Verify the effective format is previewed before selection. Review any change to locale fallback against the Flutter contract, then run the widget and system flows.

[Settings selection](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/SettingsView.swift#L298) · [Relabeling](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/App/AppModel+Settings.swift#L10) · [Locale fallback](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Formatting/MoneyFormatter.swift#L119) · [App Group writes](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/App/AppModel.swift#L464) · [Shared keys](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Shared/WidgetShared.swift#L8) · [Widget formatter](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgetWidgets/BudgetWidgets.swift#L96)

## Daily use

### 09 · Make the month predictable across screens

**P2 · M · Observed + code**

Start on Dec 2026. In Flow → Transactions → See all, pick November. Results drop to 15 of 199. Reset restores all 199, the pill still says November, Home now shows November, and Home → See all opens December. Spend also shows December. Dec 2025 and Dec 2026 both read “December” after dismissing its picker. The two totals are $2,355.56 and $2,926.24, a difference of $570.68.

The dimmed Flow pill has an accessible “not filtering” value. The text on screen does not communicate that distinction. Choosing a search month also calls `model.selectMonth`. Home and Flow use the shared month, Spend keeps a local month and Home’s list chooses the newest one. The previews on Home and Flow both use the latest three transactions across all dates.

**Change** to explicit scope rules. Use one named reporting month for Home, Spend and the end of Flow’s chart window. Treat search dates as local. Keep Worth’s independently selected snapshot and goal deadlines separate. Display the year and label cross-month previews “Latest across all dates”. If a preview is specific to the selected month, pass that month into the list.

- [ ] Reset always says **All dates**, never changes the dashboard, and removes every applied date filter. A November drill opens November, even when it has no rows. Back restores the originating month, filter and scroll position.
- [ ] Check both Decembers, a month with only income, deletion of the last row, reopening the app and month rollover. Document the proposed change in period ownership before changing state.

[Home preview](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeView.swift#L142) · [Home list default](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/TransactionsView.swift#L80) · [Flow preview](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowView.swift#L47) · [Flow month selection](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowTransactionsView.swift#L113) · [Spend month](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Spend/SpendView.swift#L24)

### 10 · Bring one searchable ledger to both entry points

**P2 · L for unification, S for empty results · Observed + measured**

“See all transactions” opens different tools. Home offers day groups, monthly totals and no search. Flow offers search and filters. Tapping a Home preview row opens its editor. Tapping a Flow preview row opens the list. On the 874 pt phone the first unfiltered Flow result starts at y=729.7, about 84% down the screen. Once the keyboard appears, scrolling to results hides the query. The no-results panel provides no direct recovery action.

**Change** to one list with a visible search field, a date pill, **Filters (n)** and a compact results summary. Put amount, category, tag, type and custom dates in the filter sheet. Keep active filters visible as removable chips. Preserve day grouping and quick month switching. In small increments, make **Clear filters** available directly on no matches, then add search to Home and share the result components.

- [ ] From either tab find “Cafe” across all dates. The sample has three entries totaling $23.85 in expenses. With Dec 2026 selected there is one for $7.95. The query, date range, count and sign of net remain legible. Test a no-match query, clear, edit, pagination and Back.
- [ ] Use the same row action on both previews. Make dismissal of the decimal and search keyboards obvious. Test optional tags and very long category names.

[Home list](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/TransactionsView.swift#L27) · [Flow filters](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowTransactionsView.swift#L42) · [Reset and fields](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowTransactionsView.swift#L309) · [Apple’s search guidance](https://developer.apple.com/design/human-interface-guidelines/search-fields)


### 11 · Turn first launch into a useful first action

**P2 · M · Observed**

The three skippable tour pages describe the app before someone uses it. At the largest text size on the SE, the large wallet illustration and the beginning of the title consume the first viewport above Continue. The rest can scroll. After the tour, Home says **Breaking even** above zero totals, flat lines, Edit and See all. Spend offers no direct way to enter an expense. Empty Flow shows flat graphs and “new” comparisons. Worth and Goals already offer direct first actions.

**Change** the zero-record Home to a short introduction with Add an expense, Add income, Set a category limit and Import a backup or CSV. Link to the existing pickers and confirmations. Use the first real entry to reveal the dashboard. Defer secondary feature explanations to their surfaces. Move the voice disclosure to the point of use.

- [ ] A brand-new user can enter an expense in one tap from Home. Import remains discoverable by an upgrader. Never show the start-over state while loading, on a failed read or just because the selected month is empty.
- [ ] In a previous empty month offer **Return to this month**. In a real break-even month show the actual equal totals. Offer a direct entry point in empty Spend and an explanation of when Flow comparisons become available.

[Tour](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/OnboardingView.swift#L25) · [Home sections](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeView.swift#L119) · [Empty Spend](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Spend/SpendView.swift#L41) · [Flow composition](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowView.swift#L24) · [Apple’s onboarding guidance](https://developer.apple.com/design/human-interface-guidelines/onboarding)

### 12 · Let Home answer the daily question in one glance

**P2 · M · Observed + code**

On the SE the 236 pt ring alone is 35% of the viewport height. The estimate starts near the tabs. With six budgets on a regular phone, recent transactions sit below three rows of cards. The first expense appears as an unsigned **$43** with “Short this month”. Only the legend gives $42.50 precisely. The card says **+100.0% vs November** without a November expense. A zero baseline cannot support a meaningful percent increase.

**Change** to a signed, exact net amount beside a smaller ring, paired income and expense totals, then an estimate with days left and a clear drill-in. Show the tightest two budgets and a link to the whole list. Use the existing forecast breakdown to explain the $1,425.16 difference between net cash flow of $2,593.76 and the forecast of $1,168.60 in the sample. Upcoming bills are $45, the flexible reserve is $267.30 and suggested goal contributions are $1,112.86.

- [ ] Identify a deficit without color. Test a negative amount smaller than one unit as well as a negative month, a zero month and no income. Avoid negative rounded zero. Keep the exact amount accessible.
- [ ] Without a comparison period use “No November data” or “First spending this month”. Distinguish no records from recorded zero. Keep all six budgets, adding, editing, trends, activity and quick expense reachable.
- [ ] Validate the hierarchy with people who rely on every budget at once. Keep an expanded option if reducing the overview slows that task.

[Hero](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeHero.swift#L15) · [Home deltas](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/HomeSummary.swift#L12) · [Cards](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeCards.swift#L32) · [Estimate formula](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/SafeToSpend.swift#L19)

### 13 · Make fast entry easy to finish and verify

**P2 · M · Observed + code**

The amount field receives focus immediately. Inline validation and the calendar picker work well. On the SE the footer and keyboard fade out the date until the user scrolls. The plain **Add** for an expense uses the same red as destructive actions in Paper. A long press on Add opens a useful category shortcut that is hard to discover. The current-month save dismisses to an updated dashboard without a specific confirmation. Off-month saves already have one.

**Change** to **Add expense** and **Add income** using the primary action color. Keep income and expense semantics in the fields. Add a keyboard Done action, show the active date near the commit action if needed and offer favorite categories as suggestions without requiring a long press. Offer a short, accessible “Added · New shoes · View” after the verified write. Preserve a quiet path for frequent entry.

- [ ] Make the selected date, category and transaction type reviewable at every size. Preserve a dirty draft or ask before discarding substantial edits. Empty forms dismiss immediately.
- [ ] A failed write never announces success. Keep the existing unsaved-changes banner and Retry. A retry persists the in-memory mutation once. Never offer a second Add that can duplicate it. Keep off-month feedback and honor Hide balances.

[Add and long press](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Home/HomeView.swift#L43) · [Footer](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L230) · [Save result](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/TransactionFormView.swift#L376) · [Retry](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/App/AppModel.swift#L426) · [Unsaved banner](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/MainView.swift#L114) · [Palette](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Shared/PaletteHex.swift#L13)

## Reading the charts and planning ahead

### 14 · Give spending bars a single denominator

**P2 · M · Observed + measured**

The text uses each category’s share of the total. Each bar uses the category amount divided by the largest category. Budget wording appears on the same line. In December, Groceries is over budget despite a bar that is barely a quarter full.

| Sample category | Amount | Share of $2,926.24 | Current bar | Budget status |
|---|---:|---:|---:|---|
| Housing | $1,650.00 | 56.4% | 100% | No limit |
| Groceries | $430.84 | 14.7% | 26.1% | 107.7% used, $30.84 over |
| Eating Out | $210.20 | 7.2% | 12.7% | 87.6% used, $29.80 left |

**Change** the default track to share of total spending. Separate the budget amount in plain language. If the rank comparison is valuable, label it explicitly. A second view can show progress against limits. Keep category drill-down, a readable list for the donut and access to the grouped tail. The concept tries a smaller distribution bar in place of the large donut. Test which communicates distribution faster.

- [ ] Housing fills 56% of the share track, Groceries 15%. Tapping a slice or a category still resolves the correct transactions for the named month. No category relies on its color for identity. In a budget view, distinguish overage from exactly 100%, and no limit from zero spent.
- [ ] Preserve the original ranking and Flutter calculations until the display change is agreed. Compare across months where a category changes rank and therefore color.

[Share, rank palette and bar formula](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/CategoryBreakdown.swift#L232) · [Rows](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Spend/CategoryRows.swift#L133) · [Apple’s chart guidance](https://developer.apple.com/design/human-interface-guidelines/charts)


### 15 · Say which months Flow counts

**P2 · M · Observed + code**

With records in only six months, **6 months** plotted Dec 2025, Jan, Mar, Jun, Oct and Dec 2026. Both endpoints read “DEC”. Switching to 12 months left the average and savings rate unchanged because only six data months existed. The metric strip and bars skip gaps. The 12-month trend fills empty calendar months with zero. Its accessibility value gives the first and last point. The tappable bars already open a useful exact breakdown.

**Change** to “6 active months · Dec 2025 to Dec 2026” with a short explanation of the average. Label the period end year, identify missing months and provide a month-by-month list or adjustable cursor for the trend, following Worth’s existing pattern. For a less busy first view, show the strongest actionable insight, then the chart, with the rest one tap away.

- [ ] The six-month sample can be interpreted from its labels without inspecting code. Distinguish an unrecorded month from a measured zero. Check a single month, a loss, a gap, two Decembers, an all-empty ledger and a hidden balance.
- [ ] Let people read every month and its exact amount without color, scrubbing precision or a long press. Keep the current denominator unless the change is explicitly documented and tested against the calculation fixtures.

[Window rules](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/CashFlowMath.swift#L6) · [Page composition](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/FlowView.swift#L21) · [Monthly bars](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/NetCashFlowCard.swift#L74) · [Trend semantics](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/TrendCard.swift#L25)


### 16 · Reveal the history of an account

**P2 · S · Observed + code**

Worth’s Investments row opens Edit Balance on tap. A long press reveals View History. An accessible custom action exists. The timeline behind it is especially useful, with 12 snapshots in the sample, exact dates, individual changes and peak and low values. Growth’s **ALL** operates on an already limited series of up to 24 points. Older days can be grouped by month. The selected Worth month and the chart’s latest endpoint serve different purposes.

**Change** to a visible trailing menu or history button with an explicit label. Keep Edit Balance as the fast primary tap. Give the chart a date range and use **Max** with a note about available points when history is limited. Show the account’s last updated date where a carried-forward value might be mistaken for a fresh one.

- [ ] From the account list, reach History without holding a row. Edit remains one tap and Delete remains a confirmed action. Verify the paths with VoiceOver actions, long names, a prior month, more than 24 distinct months, multiple same-month snapshots and liabilities.

[Row tap](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Worth/WorthAccounts.swift#L99) · [Menu actions](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Worth/WorthAccounts.swift#L130) · [Growth](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Worth/WorthGrowthChart.swift#L5) · [Point limit](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/NetWorth.swift#L112)

### 17 · Explain what a goal contribution changes

**P2 · S · Observed + code**

**Add money** opens “Allocation amount” with presets and Finish goal. Selecting $100 fills the field. The underlying mutation changes progress on the goal without adding a transaction or moving funds. Suggested contributions in the spending forecast can subsequently change. The sample goal goes from $600 to $700 of $1,800 in the proposed preview. I canceled before saving.

**Change** to **Record savings**. Preview “$600 → $700 of $1,800” and “Updates this goal only. No transfer or expense.” Retain completion, overfunding and masks. Show a target year whenever it avoids ambiguity.

- [ ] Check the preview after a typed amount, a preset, exact completion and excess savings. Verify the new goal value after a successful save, unchanged ledger and account balances, adjusted suggestions and the hidden-balances case.

[Allocation dialog](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Goals/AllocationDialog.swift#L24) · [Goal mutation](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/App/AppModel+Goals.swift#L45) · [Forecast input](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Domain/SafeToSpend.swift#L74)

## Refinements

### 18 · Put recurring payments and file guidance where people need them

**P3 · S · Observed + code**

Recurring transactions sit under **Data**, alongside import and export. “Import from CSV” sounds general. The parser expects exactly five ordered columns. “Everything, as a JSON file” and a cloud icon do little to distinguish a local backup file from ongoing sync. The existing import confirmations already preview counts and distinguish replacement from addition.

**Change** to a link from Upcoming recurring bills and a Settings grouping with categories, tags and rules. Keep the original route available. Try “Save backup file” with a document icon and “Restore backup · Replaces current data”. Explain that exports contain actual values even when masked. Offer a CSV sample with `date,type,category,description,amount` and show the first invalid rows. Fix count grammar such as “6 tags · 1 rules”.

- [ ] Before file selection the person can identify accepted files and which action replaces data. After selection preserve the preview counts, the current restore protection, invalid-row summaries and cancellation. Verify only with disposable data and staged files per the repository instructions.

[Settings rows](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/SettingsView.swift#L105) · [CSV header](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/CSV/CSVImport.swift#L107) · [Confirmation](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Settings/SettingsView+Data.swift#L207) · [Backup contents](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/BudgieCore/Sources/BudgieCore/Backup/BackupEnvelope.swift#L12)

### 19 · Tighten the visual language without losing character

**P3 · S to M · Observed + measured**

Keep Paper and Midnight, native tab navigation, Gabarito headings, aligned monospaced amounts and the small bird. The visual repetition comes from nested card outlines, repeated header metrics, repeated plus buttons and multiple status colors competing at once. Some tiny axis labels are doing work that a short sentence would do better.

| Area | Suggested treatment | Verification |
|---|---|---|
| Hierarchy | Use one dominant exact figure, a quieter explanatory line and at most one emphasized next action per section. Group rows with a hairline. | A five-second glance should identify the period, result and a next step. |
| Type | Start with 16–17 pt body, 13–15 pt supporting copy, 20–22 pt section headings and 32–40 pt display amounts. Map to existing scaled text styles. | At larger sizes, reflow labels and move amounts to their own rows. Avoid relying on the 0.3 minimum scale of Home cards. |
| Affordance | Use chevrons for drill-down, a clear active chip for selection, plain typography for static metrics and explicit verbs for commit actions. | Try the same row from Home, Flow and Spend. Avoid two primary Add controls in an empty state. |
| Color | Reserve danger for removal, errors and negative status. Use the accent for a routine save. Pair color with words and signs. | Both themes, increased contrast, grayscale and color filters. Recheck the year-over-year track below. |
| Motion | The rolling amount uses 0.9 seconds. Try a faster settle on repeated month changes. Keep the existing Reduce Motion path and avoid replaying decoration after every save. | Compare recognition with and without animation. Check VoiceOver reads one final value. No measured latency claim is implied. |

**Chart contrast.** The previous-year bar is the meaningful fill of its own track. Using the source sRGB colors, Paper `#CFC6B4` on `#E4DDCE` gives **1.25:1**. Midnight `#2A3140` on `#161B24` gives **1.33:1**. Try a dedicated comparison series color, `#756E61` on Paper (**3.73:1**) and `#6B798E` on Midnight (**3.91:1**), with explicit labels. Check the actual composited result. Ordinary secondary text on its card already measures **6.73:1** and **7.19:1** respectively. There is no reason to darken the entire palette.

These ratios use the sRGB relative luminance formula. The [W3C non-text contrast guidance](https://www.w3.org/WAI/WCAG22/Understanding/non-text-contrast.html) supplies the 3:1 comparison benchmark for necessary graphics. These figures are a native design check only.

- [ ] In both themes, distinguish the previous-year fill from the track at a glance and verify the rendered contrast meets the 3:1 design target. Confirm the comparison can also be read without color. Change months with Reduce Motion on and verify immediate, legible results with one spoken final value.

[Comparison bars](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Flow/YearOverYearCard.swift#L68) · [Track tokens](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Tokens/Colors.swift#L20) · [Type](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Typography/TextStyles.swift#L120) · [Rolling amount](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/DesignSystem/Components/RollingAmount.swift#L53) · [Apple’s accessibility guidance](https://developer.apple.com/design/human-interface-guidelines/accessibility)


## Implementation review

All 19 changes are in the native app. This index links each finding to
one implementation file and a related regression test. The checkboxes
above preserve the original acceptance plan, including exercises for
people using the app and tests that need separate hardware. The illustrated
review and interactive comparisons show the original audit and proposals.

| Finding | What changed | Code and tests |
|---|---|---|
| 01 | Open the estimate to see its cutoff and inspect excluded entries. | [Source](../Budgie/Views/Home/SafeToSpendSheet.swift) · [Checks](../BudgieUITests/HomeUITests.swift) |
| 02 | Scroll past a balance, then tap Add, hold it for a quick expense, or start Voice. | [Source](../Budgie/DesignSystem/Components/Chrome.swift) · [Checks](../BudgieUITests/HomeUITests.swift) |
| 03 | Open a repeat schedule, review what is due and go Back to the entry with every field intact. | [Source](../Budgie/Views/Recurring/RecurringFormView.swift) · [Checks](../BudgieAppTests/EntryWorkflowTests.swift) |
| 04 | Correct the proposed category or remove a tag. Change the amount and check that the correction sticks. | [Source](../Budgie/Views/TransactionFormView.swift) · [Checks](../BudgieUITests/TagsRulesUITests.swift) |
| 05 | Choose when to start recording and when to send. After an interruption, the recording stays local until a choice is made. | [Source](../Budgie/Views/Voice/VoiceRecordingSheet.swift) · [Checks](../BudgieUITests/VoiceUITests.swift) |
| 06 | At the largest text size, enter a balance, choose a month and return to a field that needs correction. | [Source](../Budgie/Views/Worth/AccountEditorDialog.swift) · [Checks](../BudgieUITests/WorthUITests.swift) |
| 07 | With Hide balances on, open an editor. Reveal its figures, leave the app and return to the covered draft. | [Source](../Budgie/DesignSystem/Components/AmountDisclosure.swift) · [Checks](../BudgieUITests/SettingsUITests.swift) |
| 08 | Preview currency and number format. Both widgets use the app’s format or a plain number for old caches. | [Source](../Shared/WidgetShared.swift) · [Checks](../BudgieAppTests/WidgetBalanceTests.swift) |
| 09 | Change months across Home, Spend and Flow. Filters in the ledger stay local, as does Worth’s balance month. | [Source](../Budgie/App/AppModel.swift) · [Checks](../BudgieAppTests/SelectedMonthTests.swift) |
| 10 | Search the same transaction list from Home and Flow. Reset to All dates, inspect the count and net, then return. | [Source](../Budgie/Views/TransactionsView.swift) · [Checks](../BudgieUITests/SpendFlowUITests.swift) |
| 11 | Finish or skip the shorter tour. Empty Home offers an entry, a budget and import help. | [Source](../Budgie/Views/OnboardingView.swift) · [Checks](../BudgieUITests/OnboardingUITests.swift) |
| 12 | Read a signed balance down to the cent. Expand the two budgets closest to their limits to see all budgets. | [Source](../Budgie/Views/Home/HomeHero.swift) · [Checks](../BudgieAppTests/DashboardPresentationTests.swift) |
| 13 | Use a category shortcut. Review a verified addition from its receipt, or retry a failed save without entering it twice. | [Source](../Budgie/DesignSystem/Components/ToastHost.swift) · [Checks](../BudgieAppTests/EntryWorkflowTests.swift) |
| 14 | Read each category’s share of all spending. Switch to Limits for a comparison with its budget. | [Source](../Budgie/Views/Spend/SpendView.swift) · [Checks](../BudgieUITests/SpendFlowUITests.swift) |
| 15 | See which months count toward a Flow average and inspect individual months, including gaps. | [Source](../Budgie/Views/Flow/FlowView.swift) · [Checks](../BudgieAppTests/DashboardPresentationTests.swift) |
| 16 | Open History beside an account. Compare its snapshots with the dated Max growth view. | [Source](../Budgie/Views/Worth/WorthAccounts.swift) · [Checks](../BudgieUITests/WorthGoalsDepthUITests.swift) |
| 17 | Preview the before and after figures for a goal. Recording savings changes only that goal. | [Source](../Budgie/Views/Goals/AllocationDialog.swift) · [Checks](../BudgieAppTests/EntryWorkflowTests.swift) |
| 18 | Open recurring bills from the estimate. Review the CSV sample and backup replacement warning before selecting files. | [Source](../Budgie/Views/Settings/CSVSampleSheet.swift) · [Checks](../BudgieAppTests/DashboardPresentationTests.swift) |
| 19 | Compare this year with last year, check larger labels in both themes and review an immediate total with Reduce Motion. | [Source](../Budgie/Views/Flow/YearOverYearCard.swift) · [Checks](../BudgieAppTests/ColorContrastTests.swift) |

See the [screen specification](UI_SPEC.md) for the full interactions and
the [device checklist](REAL_DEVICE_CHECKLISTS.md) for manual checks.

### Implementation checks

The regenerated project built for the iOS Simulator with no warnings.
Across the implementation runs, 413 core tests, 165 app tests and 71 UI
tests passed. The UI count uses the latest result for each test, including
focused reruns of affected screens after fixes. Tests used a separate
app identifier, App Group and synthetic data on one iPhone 18 Pro.
The Flutter verification harness passed 69 cases in each of New York,
Santiago and Beirut. It also read the saved store from the final UI flow.

The accessibility sweep covered 57 light, 32 maximum-text and 31 dark
screen states. Targeted reruns checked the revised expense shortcuts and
CSV example in all three configurations. The checks retain documented
[system audit exclusions](../BudgieUITests/AuditSupport.swift).
The previous-year bars measured 3.73:1 in Paper and 3.91:1 in Midnight
against their tracks in the rendered views.

Widget views were rendered in isolation. Voice tests used local responses.
The upgrade rehearsal, system integration suite, staged backup and CSV
file-picker tests, performance measurements and physical-device checks
remain outside this verification.

## Suggested rollout

| Order | Deliverable | Ready when |
|---|---|---|
| 1 · Protect | 01–08. Start with the cutoff disclosure, safe action placement, accessible forms, mistaken rule overrides and recurring drafts. Resolve the privacy and currency boundaries in the same release cycle. | The reproduced cases pass on a small phone and at Accessibility XXXL. No surprise send, wrong currency, silent change or new duplicate entry. |
| 2 · Simplify | 09–15. Agree on period ownership, use one ledger experience and test the compact Home and Spend studies. | Both transaction routes agree. A person can explain the month, the forecast and the spending bars. |
| 3 · Refine | 16–19. Reveal existing history, explain goal contributions, guide file actions and tune chart colors and motion. | Each chart has a readable alternative. Destructive and ordinary actions are visually distinct. |

For changes to the native app, use the repository’s [engineering rules](../../AGENTS.md) and [device checklist](REAL_DEVICE_CHECKLISTS.md). Keep tests serial on this machine. Run core fixtures for calculations and grammar, use targeted UI flows for the changed surfaces, and verify the appropriate upgrade or widget routes. Any agreed differences from Flutter belong in [PARITY_GAPS.md](PARITY_GAPS.md). The implementation index above describes the changes since the review.

### Five tasks for a moderated comparison

Try the current build and a working prototype in alternating order. Include new budgeters, people who already track spending and participants who use enlarged text or VoiceOver. Use only sample records. Record unprompted completion, first wrong tap, repeated typing, elapsed time and the participant’s explanation. These are proposed tests, with no participant results implied.

| Task prompt | What to observe |
|---|---|
| “You bought shoes for $42.50. Add them, then check how much you can spend.” | Can they verify the save and explain any expense excluded by the cutoff? |
| “Make this $39.95 gym entry monthly. Show me what will post today. Go back once.” | No retyping, lost draft or duplicate. The first occurrence is understood. |
| “Find every Cafe visit, then return to the month you were looking at.” | Three matches, correct expense total, original month unchanged. |
| “How much of this month’s spending went to Groceries? How far over budget are you?” | About 15% of spend and $30.84 over. No confusion with 108% of limit. |
| “With larger text, change a category limit. Then show how to cancel a voice draft and how to review an account’s history.” | Reachable controls, understandable send boundary and discoverable history without coaching. |

## Original audit coverage

**Build and method.** Review of the iOS app at `626a907` on 23 December 2026. Xcode 27.3 (27C47) timed out type-checking the original [Worth account row](https://github.com/khatruong2009/Budgie/blob/626a9074d4383b13d6d4b80193d1f60b46846d99/native/Budgie/Views/Worth/WorthAccounts.swift#L115). In an isolated checkout, I separated the existing balance column, row content and button into local SwiftUI values with the same view hierarchy and modifiers. All illustrated app captures come from that temporary build. The issue occurred at compile time. Production source and project files were left unchanged.

| Captured set | Conditions | Screens |
|---|---|---:|
| First visit | SE, Paper, onboarding, empty states and switching to repeat | 11 |
| Compact | SE, first expense, breakdown, largest tour text and stubbed voice | 13 |
| Everyday | 17 Pro, Paper and Midnight, tabs, editors, search, month changes, rules, chart details, settings | 60 |
| Larger text | 17 Pro, Accessibility XXXL, five tabs, pickers, validation and dialogs | 20 |
| Masking | 17 Pro, hidden balances, editor, goals and drill-downs | 15 |
| Long values and gaps | 17 Pro, JPY, long names and descriptions, 86 entries across six active months | 15 |
| **Total** | **134 captured states, including repeat views and scroll positions** | **134** |

The iPhone SE (3rd generation) was 375 × 667 pt. The iPhone 17 Pro was 402 × 874 pt. Both ran iOS 27.3 in portrait. The regular and masked scenarios used 199 fictional transactions over 14 months, six budgets, four goals, four accounts, three recurring templates, six tags and a Cafe rule. The JPY stress case used scaled sample amounts to exercise layout. It did not test exchange rates. Large amounts generally remained readable at the default text size. “Joint checking · Househ…” and “Weekend birthday cele…” were shortened. Keep full names in detail and when spoken.

**Accessibility triage.** A targeted XCTest scan on the five populated Midnight tab roots at standard text size collected flags for contrast, hit regions, element descriptions, Dynamic Type and traits. Issue handling recorded observations and continued. The run collected evidence only. It does not certify accessibility.

| Automated signal | Home | Worth | Goals | Spend | Flow | What to do with it |
|---|---:|---:|---:|---:|---:|---|
| Contrast | 14 | 31 | 2 | 1 | 1 | Of 49 flags, 40 were individual digits consistent with animated amount columns. Eight others were near bottom chrome. Recheck the selected Worth range and composited controls in context. |
| Dynamic Type | 0 | 4 | 0 | 0 | 0 | Worth Growth and 6M, 1Y, ALL. The header visibly reflows at large sizes. Inspect manually. The more serious editor issues in 06 came from separate interaction checks. |

**Limits.** This was an expert audit and scripted simulator walkthrough. It did not cover the full regression suite, older iOS versions, Duo or landscape layouts, real-device performance, VoiceOver speech, Switch Control, biometrics, hardware haptics, real recordings, live voice requests, installed widgets, file import or restore, forced disk failures or Flutter upgrade rehearsals. The voice flow used local responses and synthetic audio. Widget, file, failure and outbound payload details are source findings. The [visual studies](../../output/budgie-design-studies.html) are proposed layouts, including an illustrative large-text budget sheet that has yet to run in SwiftUI. Their controls were checked offline at 320, 390, 615, 820, 1024 and 1360 px. Native accessibility, interaction cost and preference require validation in a working prototype.
