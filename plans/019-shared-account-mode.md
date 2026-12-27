# 019 — Shared account mode

## Goal
A "Shared account" setting for a joint Up account (2Up). While it is on, the
app never suggests a half, never treats money in as a repayment, and never
cancels a purchase against someone's deposit. The app offers it once when Up
says the chosen account is joint. It is off by default, so a personal account
with a partner who repays half works exactly as today.

## Why
In a joint account both people's money and spending are in one place, so
nobody repays anybody. The shared-cost passes then do harm: a contribution
equal to a purchase cancels it in pass 5, both rows vanish, and the balance
identity (SPEC §7) stays green. Clearing "Partner handles" makes it worse:
`isPartner` returns true for every inflow when the list is empty.

Mockups: screens 1 and 2 of "Reconciler: shared account and Savers mockups"
(owner's Claude design canvas; the wording that matters is below).

## Scope
Engine, networking, report tool, app, SPEC.md, API.md. No change to what is
sent to YNAB.

### 1. `TransactionKit/Sources/TransactionKit/Reconciliation.swift`
Add `public var sharedAccount: Bool` to `ReconciliationParameters`, last in
the initialiser with default `false`. When it is `true`:

| Pass | With `sharedAccount` |
|---|---|
| 1a, 1h, 1b direct and held-amount matches | unchanged |
| 1s shared costs, names agree | skipped: no triples generated |
| 1p payments to a partner | skipped: no partner pairs, whatever `partners` holds. Such a payment can still match in 1a or 1b |
| 2 merchant reversals | unchanged |
| 3 shared costs already in YNAB | skipped: everything passes through |
| 4 shortlists | skipped: no blocks, nothing claimed |
| 4f, 4r | skipped |
| 5 full repayments | skipped: everything passes through |
| 6 corrections | unchanged |

- `partners` and `splitDecisions` are ignored, and `.noPartnersConfigured`
  is not added to `warnings`.
- Do not implement this by changing `isPartner` or by giving an empty partner
  list a second meaning.
- Each skipped pass still reports progress once (0 of 0), so the percentage
  keeps moving through six passes.

### 2. `TransactionKit/Sources/Networking/UpClient.swift`
Add `ownershipType: String?` to `UpAccountSummary` (Up's
`attributes.ownershipType`: `INDIVIDUAL` or `JOINT`), decoded in
`fetchAccounts`. Give the initialiser parameter a `nil` default so existing
callers compile.

### 3. `TransactionKit/Sources/ReconcileReport/ReconcileReport.swift`, `scripts/report.sh`
Read `SHARED_ACCOUNT` from `.env` (`1` is on, anything else off), pass it to
the parameters, and print `Shared account: on` in place of the `Partners:`
line when on. Add the key to the `case` list and the comment in `report.sh`.

### 4. `YNAB Reconciler/ReconcileViewModel.swift`
- `ReconcileSettings.sharedAccount: Bool`, default `false`, stored under
  `sharedAccount` in `persistParameters` / `loadSettings`, and passed in
  `reconciliationParameters`.
- `performRefresh` also fetches `upClient.fetchAccounts()` concurrently.
  A failure fails the refresh, as the balance request does. Keep the result
  in `private(set) var upAccounts: [UpAccountSummary]`.
- `var sharedAccountQuestion: SharedAccountQuestion?` with cases `.turnOn`
  and `.turnOff`:
  - `.turnOn` when a specific Up account is selected, it is `JOINT`, the
    setting is off, and the question is unanswered for that account;
  - `.turnOff` when it is `INDIVIDUAL`, the setting is on, and unanswered;
  - `nil` for "All accounts", an unknown ownership type, or sample mode.
- `answerSharedAccountQuestion(apply: Bool)`: records the Up account ID in
  `sharedAccountAnsweredFor` (string array in `UserDefaults`); when `apply`,
  flips the setting, saves it and re-runs `reconcile()` at once.
- Saving Settings after changing the toggle by hand also records the current
  account as answered.

### 5. `YNAB Reconciler/ReconcileView.swift`
A card (feature-card background) under the balance summary while there is a
question:
- `.turnOn`: title "Is this a shared account?", text "Up says <account name>
  is a joint account. With Shared account on, the app never halves a purchase
  or treats money in as a repayment.", buttons "Turn on" and "Not now",
  caption "You can change this in Settings."
- `.turnOff`: title "Turn off Shared account?", text "Up says <account name>
  is a personal account. Turn it off if a partner pays you back their half.",
  buttons "Turn off" and "Keep it on", same caption.

At accessibility text sizes the buttons stack.

### 6. `YNAB Reconciler/SettingsView.swift`
Section "Shared costs" starts with a toggle "Shared account".
- Off: the partner handles field, its warning and footer as today.
- On: hide the partner handles field and warning, the "Settlement window"
  stepper and the whole "Split ranking" section; label the reimbursement
  stepper "Refund window". Footer: "Amounts are entered in full. Turn this
  off for an account where a partner pays you back their half, and the
  partner handles come back here."
- The stored partner handles and hidden values are kept, not cleared.

### 7. Debug data: `YNAB Reconciler/FakeSharedAccount.swift` (new), `ContentView.swift`
Launch argument `-FixtureSharedAccount` (`#if DEBUG`), modelled on
`fixtureLaunch`: no network, Keychain or real defaults. Results are on screen
at launch and the question is unanswered. No partner handles, no YNAB rows,
Up account "2Up Spending" (`JOINT`), balances Up $2,940.55 and YNAB $1,474.75.
Include the `transferAccount` ids now; plan 020 starts reading them.

| Up description | Cents | Date | transferAccount |
|---|---|---|---|
| Transfer from Alex | 180000 | 2027-01-05 | `fake-alex` |
| Transfer to Holiday | -30000 | 2027-01-05 | `fake-saver-holiday` |
| Greengrocer | -8420 | 2027-01-04 | none |
| Transfer from Rainy day | 15000 | 2027-01-03 | `fake-saver-rainy` |
| Transfer to Car | -10000 | 2027-01-02 | `fake-saver-car` |

`ReviewUpClient` and `FakeSetupUpClient` accounts get
`ownershipType: "INDIVIDUAL"`.

### 8. Docs
- `SPEC.md`: §2 (what the mode is, and that it overrides the partner rule),
  the table above in §3, `sharedAccount` / default `false` in §10, and in §8
  a note on why pass 5 must not run on a joint account.
- `API.md`: `ownershipType` on Up accounts.
- `plans/README.md`, "Launch arguments": add `-FixtureSharedAccount`.

## Must not change
- Results with `sharedAccount == false`: every golden fixture and existing
  engine test passes unedited.
- `isPartner`, scoring, and the meaning of an empty partner list.
- Sample mode and `-FixtureData` screens.

## Acceptance criteria
1. `-FixtureSharedAccount` opens with the "Is this a shared account?" card.
   (Before plan 020 it also paired the $300.00 and $150.00 Saver moves under
   "Enter your half"; 020 stops that even with the setting off.)
2. "Turn on" removes the card; "Enter in YNAB" lists
   all five rows, $1,465.80.
3. "Not now" removes the card and changes no rows; pulling to refresh does
   not bring it back.
4. Settings with the toggle on hides the partner handles, settlement window
   and split ranking; turning it off brings them back with their old values.
5. `-FixtureData` looks as before, with no card.

## Tests
Engine (`EngineRulesTests.swift`), each asserting `identityHolds`:
- `sharedAccountKeepsPurchaseAndEqualDeposit`: purchase -8000, partner
  deposit +8000, `partners: ["$partner"]`. Two adds, `repaid` empty.
- `sharedAccountOffersNoHalf`: purchase -8000, deposit +4000. Two adds, no
  share blocks.
- `sharedAccountIgnoresExistingSplits`: YNAB -4000 with that pair. One query,
  two adds, `splitsInYNAB` empty, for agreeing and for differing names.
- `sharedAccountDoesNotCorrectRepaidBills`: bill entered in full, then a half
  and a full repayment. No amends.
- `sharedAccountStillCancelsRefunds` (pass 2), `sharedAccountStillFindsTypos`
  (pass 6) and `sharedAccountStillFindsHeldAmounts` (1h).
- `sharedAccountHasNoPartnerWarning`.

Networking: `ownershipType` decoded, and nil when absent.

App (new suite `SharedAccountTests`): settings saved before this plan (no
`sharedAccount` key) load with it off and everything else intact; the setting
survives a relaunch; the question's cases for joint, individual, all accounts
and unknown; an answer is remembered per account; "Turn on" re-reconciles.

Not a milestone's last plan.

## To check on the phone
With the real 2Up account: the card appears after the first refresh, and
after "Turn on" there is no "Enter your half" section.
