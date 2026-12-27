# 025 — A shorter Settings screen

## Goal
Settings fits on one screen without scrolling. What people rarely change moves
to two screens behind it.

## Why
The owner finds Settings a very long list. Layout agreed 2026-12-27 from the
mockup "Reconciler settings mockup". The owner asked for it to be built and sent
to TestFlight; the coordinator implements it.

## Scope
The app target, its tests and the docs. Nothing under `TransactionKit/`.

1. `SettingsView.swift`, in this order:
   - Start date, with "Use 1st of this month" while another date is chosen.
   - Shared account. Off: the partner handles appear under it.
   - Accounts, with "Up account · YNAB account" under it. When YNAB needs a
     sign-in, the line says so in orange instead.
   - Advanced.
   - About Reconciler.
2. `AccountSettingsView.swift` (new): YNAB sign-in, plan and account; Up token,
   account and Saver links; "Run setup again"; the Debug-only fields.
3. `AdvancedSettingsView.swift` (new): matching, amount corrections and split
   ranking, one "Reset to defaults" for those three, then sending: status of
   pending transactions, dry run, logged transactions, "Clear pushed log".
4. `ReconcileViewModel.swift`: `usesDefaultMatching`, `resetMatching()` and
   `accountsSummary`. The message about an unreadable log names Advanced.
5. Save is on all three screens, saves everything and returns to Reconcile.
   Settings is then back on its first screen.
6. A status message shows on whichever of the three screens is open.

## Must not change
- What each setting does, its range, its default and how it is stored.
- The pickers, Saver links, setup and About screens.
- Sample mode: no start date or Accounts; dry run can't be changed.
- The gradient, cards and system font.

## Acceptance criteria
1. At the default text size, the first screen fits without scrolling on an
   iPhone 18 Pro, with Shared account on.
2. Every setting that existed before can be found and changed.
3. Turning Shared account off shows the partner handles, and in Advanced the
   settlement window and split ranking.
4. "Reset to defaults" is disabled at the defaults, enabled after a change, and
   restores all matching settings only.
5. Clearing the log still asks first.
6. With an expired YNAB session, Accounts says so in orange, and signing in is
   possible from there.
7. Save from Accounts and from Advanced returns to Reconcile; Settings then
   opens on its first screen.
8. The three screens hold at the largest accessibility text size.

## Tests
`SettingsTests.swift`: reset and the Accounts line. The whole unit plan passes.
