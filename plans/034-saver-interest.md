# 034 — Bring Saver interest into YNAB

## Goal
Interest that Up pays into a Saver shows on the Reconcile screen and can be
entered in that Saver's own YNAB account, in the Saver's own category. All of it
is one row with one tick. Interest already entered by hand is recognised and
never offered again.

## Why
Up pays interest into each Saver monthly, as a transaction on the Saver's own
account. The app reads transactions from the everyday account only, so interest
just shows as "Differs by". Checked in Up on 2027-01-01: `transactionType` is
`"Interest"`, `transferAccount` is null, the amount is positive and the status
is `SETTLED`. Moves to and from a Saver are `"Transfer"` with a
`transferAccount`.

Decided by the owner on 2027-01-01: interest goes straight into the Saver's own
category, not Ready to Assign; one row for all of it.

## Scope
A new matching step in `TransactionKit` beside the six passes, the app, the
privacy policy and docs. **The six passes, their parameters and their output
don't change**, and no interest ever enters them. Interest never counts in the
balance identity, the totals or the everyday difference.

### 1. `TransactionKit/Sources/TransactionKit/SaverInterest.swift` (new)
Pure, public, `Sendable`:

```swift
public struct SaverInterestResult: Equatable, Sendable {
    public let matched: [InterestMatch]           // upID, ynabID
    public let corrections: [AmountCorrection]    // repaymentID nil
    public let missing: [String]                  // Up ids
}
public enum SaverInterest {
    public static func isInterest(_ transaction: UpTransaction) -> Bool
    public static func match(up:ynab:tolerance:amendTolerance:amendDays:sentIDs:) -> SaverInterestResult
}
```

The rules are the SPEC text in section 7. `match` is called once per YNAB
account, with the interest of every Saver linked to it and the entries of that
account only.

### 2. `YNABPayloadBuilder.swift`
`build` keeps its signature and output. Add a second method that turns interest
selections into ordinary create transactions: the Saver's YNAB `account_id`,
Up's date and amount, payee, category, `cleared: "cleared"`, the usual memo and
`approved`. It gives the same rejections (`missingCategory`, `emptyPayee`,
`unknownRow`) and skips logged ids, like `build`. The view model joins the two
results, **everyday entries first, then interest**, so `selections`, `entries`,
`transactions` and `sourceIDs` stay in one order.

### 3. Refresh (`ReconcileViewModel.performRefresh`)
Only when the setting (section 6) is on, and only for Savers in
`SaverDirectory.transferLinks`:
1. Read each linked Saver's Up transactions since the start date, concurrently,
   and keep what `isInterest` accepts.
2. For each YNAB account linked to a Saver **that has interest**, read its
   entries once, since `historySince`, or 7 days (`tolerance`) before the start
   date if that is earlier. Entries from `tolerance` days before the start date
   on are matched, so that one dated just before it isn't missed; the older ones
   only teach categories (section 5).

Both use clients without a cache, as `fetchedHistory` does. No other YNAB account
is read. Nothing is requested when the setting is off or unanswered, when no Saver
is linked, or with "All accounts".

If any of these reads fails, the refresh still succeeds, no interest is shown, and
`statusMessage` says "Couldn't check Saver interest. Pull down to try again."
Cancelling still cancels, and a 401 from YNAB still renews the token and runs the
refresh again. An earlier message (`logNotSavedMessage`) goes first.

Keep the interest and the Saver entries in the model beside `upTransactions` and
`ynabTransactions`, and clear them wherever those results stop applying. A changed
Saver link, or the setting turned off, drops the interest it no longer covers.

### 4. The rows
- Every interest payment is an `ActionRow` of its own (kind `.add`, id = Up id,
  title "Holiday interest" with the Saver's name in Up, payee "Interest"), with a
  new optional property that says which Saver and which YNAB account (id and
  name) it belongs to. Drafts, the category picker and the pushed log then work
  as for any row. **These rows are not engine rows**: keep them out of
  `reconciliation` and of everything that computes the everyday account.
- **Main screen:** all unsent missing interest is one row at the top of "Enter
  in YNAB", whatever its dates: title "Saver interest", the total with a plus
  sign, the latest date, and under the category line "3 Savers" (different
  Savers). With interest from one Saver only, the title is "Holiday interest"
  and there is no count. It counts once in "N to sort" and in the selected count.
  The group shows when this is its only row.
- Category line, in the existing styles:
  - some payment has no category and no suggestion: orange "Choose a category",
    can't be ticked;
  - otherwise, until ticked or chosen: the suggestion style (diamond, lavender,
    orange circle). One Saver: the category's name. Several: "Each Saver's own
    category";
  - all chosen: settled grey, same words.
- Ticking confirms every suggestion and selects all the payments; unticking
  deselects them all. Nothing is ticked automatically. Choosing a category in the
  picker never ticks interest. It is never partly selected: if a payment is added
  or loses its category after a reconcile, all are deselected.
- Tapping the row opens a new screen, `SaverInterestView.swift`, title "Saver
  interest": one line per payment (Saver, date, amount, category in the same
  three styles). Tapping a line opens the existing `CategoryPickerView` for it.
  Footer: "Each is entered in the Saver's own YNAB account."
- **Group subtotal:** the sum of the rows shown, interest included.
  `resultTitle`'s "All sent" check and everything else compared with the
  everyday difference use everyday rows only.
- **Corrections** (`corrections`) go in "These amounts don't match", title
  "Holiday interest", with the existing detail screen. `whatToDo` names the
  account: "In YNAB, in Holiday, change the amount of …".
- **Sent** lists each sent payment that YNAB doesn't show yet.
- Matched interest shows nowhere. A YNAB entry in a Saver account that matches
  nothing is never reported: the app doesn't reconcile those accounts.
- `SaverBalances`: interest sent but not seen in YNAB yet counts as sent, so the
  Saver says "Matches after the next refresh". Otherwise the Savers section is
  unchanged.
- `hasNoDiscrepancies` is false while interest is still to enter or correct.

### 5. Which category
For each payment, the first that gives a category that can be chosen now:
1. When only one Saver is linked to the YNAB account: the category of its latest
   past entry that is money in, not a transfer, not a split, and whose payee
   contains "interest" (ignoring case and accents); else of the latest entry that
   this refresh matched to interest.
2. Same condition: `categoryHabits.categoryIDs(coveredFrom:)`, if it has exactly
   one.
3. The one category named like the Saver (`PayeeNames.alike`), if exactly one.

Ready to Assign is never suggested (owner's decision), but it can be chosen in the
picker, as for other money in. Nothing new is stored: what is sent teaches the next
month.

### 6. Asking once, and the setting
`docs/privacy.md` §7 promises a notice and renewed consent in the app before it
reads data it didn't read before. So `ReconcileSettings` gets `saverInterest: Bool?`
(stored like `clearSaverSide`; missing means not asked).
- While it is nil, with results on screen, at least one linked Saver, not in
  sample mode, and no `sharedAccountQuestion`, a card in the style of
  `SharedAccountCard` (share the view rather than copying it) shows:
  - title "Enter Saver interest?"
  - text "Up pays interest into your Savers. To enter it without duplicates, the
    app needs to read the entries of the YNAB accounts linked to them. It didn't
    read those before."
  - "Turn on" / "Not now", and "You can change this in Settings."
- "Turn on" saves and refreshes at once. "Not now" saves no and never asks again.
- Settings, Advanced, in the section with "Mark the Saver side of transfers as
  cleared": toggle "Enter Saver interest". Off until answered; changing it counts
  as the answer.

### 7. `SPEC.md`
In §3, after the sentence on `sharedAccount`, add: "Saver interest is matched
separately, outside the passes (§12)." At the end of the file:

> ## 12. Saver interest
>
> Interest is paid into a Saver, so it isn't among the transactions of the
> account being reconciled. It is matched on its own, after the passes and
> independently of them: it never enters a pass, the output of §6 or the
> balance identity of §7.
>
> **Interest** is an Up transaction on a linked Saver's own account with
> `transactionType == "Interest"`, no `transferAccount`, a positive amount and
> status `SETTLED`. Nothing else on a Saver is used: a move to or from it is
> already handled in pass 1t, and reading it again from the other side would
> count it twice.
>
> For each YNAB account, take the interest of every Saver linked to it and the
> account's own entries, from `tolerance` days before the period on. An entry can
> match when it is money in, not deleted and not a transfer. Payee and category
> don't matter, because people enter interest under any name.
>
> 1. **Match:** the same amount and `|up.date − ynab.date| ≤ tolerance`. Rank by
>    date gap, sent first (`sentIDs`), Up date, Up id, YNAB id; one-to-one.
> 2. **Correction:** on what is left, `0 < |up.cents − ynab.cents| ≤
>    amendTolerance` and a date gap of at most `amendDays`. Rank by difference,
>    date gap, YNAB id, Up id; one-to-one.
> 3. **Missing:** the rest of the interest. It is entered in the Saver's YNAB
>    account as money in.
>
> Entries left over are not reported.

### 8. Sending
One review and one create hold everyday entries and interest together.
- **Review:** a line per payment: "Holiday interest", category, date, amount.
  `ReviewRow` says which YNAB account an entry is made in when it isn't the
  everyday one. Such an entry doesn't count in `everydayMovement`; it adds its
  amount, with its own sign, to that account's line under "Savers in YNAB",
  together with any transfer to the same account.
- **The check before sending** also reads the YNAB accounts of the interest in the
  review (and of interest in the unresolved send), since `tolerance` days before
  the start date, and matches interest again. Interest found there is taken out
  with "Already in YNAB", one found with another amount with "In YNAB with a
  different amount", exactly as for everyday entries. If one of these reads
  fails, nothing is sent, as today. A review without interest makes the same
  requests as today.
- **After a send** the same accounts are read again with the everyday one, and
  interest is matched again. A clear success waits once for what isn't there yet,
  interest included.
- **`UnresolvedSend`** handles entries in several accounts: an entry has arrived
  only when it is in the account it was sent to. An account that wasn't read says
  nothing about what was sent to it. `knownYNABIDs` holds the ids of every account
  read at the check.
- The pushed log, Face ID, dry run and sample mode work as today.
- Clearing the Saver side stays for transfers only. Interest is created as cleared.

### 9. Docs
- `docs/privacy.md`: "Last updated" = the day of the merge. In section 1, in the
  YNAB bullet, replace "and the transactions of the account selected by the user."
  with:

  > and the transactions of the account selected by the user. Where the user has
  > consented within the app to the entry of interest paid on savings accounts,
  > the app also reads the transactions of those YNAB accounts that the user has
  > linked to an Up savings account into which interest has been paid, solely to
  > establish whether that interest has already been recorded and to suggest a
  > category for it. That consent may be withdrawn at any time in the app's
  > settings.

  In the introduction, "with one account in the user's YNAB plan" becomes "with
  the user's YNAB plan".
- `docs/support.md`: a short answer, in its own style, on Saver interest.
- `ARCHITECTURE.md`: Savers, suggested categories and sending, and
  `SaverInterestView` / `SaverInterest` under Layers.
- `API.md`: `transactionType` `"Interest"` and what it looks like on a Saver.
- `PRODUCT.md`, must-haves: "- Enter the interest Up pays into Savers in their own
  YNAB accounts."
- `plans/README.md`, "This app", launch arguments: the new ones.

### 10. Debug data (`FakeSharedAccount.swift`, `ContentView.swift`)
With `-FixtureSharedAccount -FixtureSaverLinks`:
- `-FixtureSaverInterest`: the setting is on, and only these rows: Greengrocer
  −$84.20, and interest dated 1 January 2027 for Holiday +$6.20 (category "Holiday
  trip", by name), Rainy day +$14.35 ("Emergency fund", from a past entry with
  payee "Interest" in its YNAB account) and Home +$21.45, already entered by hand in
  its YNAB account with another payee, so it isn't offered. Car is "Not in YNAB".
  Balances fit: Holiday and Rainy day differ by their interest, Home matches, and
  the everyday difference is −$84.20. Face ID is skipped.
- with `-FixtureInterestProblems` too: no category fits Holiday, and Rainy day was
  entered by hand as $14.05.
- with `-FixtureInterestQuestion` instead: the setting is unanswered; turning it on
  gives the rows of `-FixtureSaverInterest`.
- All other launches have the setting answered "no", so their screens don't change.
- `-FixtureSendUnclear` works with it.
The fake YNAB keeps entries per account and answers each account's own.

## Must not change
- The six passes, `Fixtures/`, every `*expected.json`, and the JSON of a create for
  everyday entries and transfers.
- With the setting off or unanswered: the same requests, rows, totals and review as
  before.
- Savers' moves stay with the everyday account. Nothing on a Saver but interest is
  ever offered.
- No new write other than creating entries.

## Acceptance criteria
1. `-FixtureSaverInterest`: "2 to sort". "Saver interest" +$20.55, "2 Savers",
   suggestion style, not ticked. Holiday "Differs by $6.20", Rainy day "Differs by
   $14.35", Home among those that match. The balances card still shows −$84.20.
2. Tapping it lists Holiday (Holiday trip) and Rainy day (Emergency fund). Changing
   one shows there, and the main row isn't ticked.
3. Ticking it and Review: two lines, no "YNAB 2Up will move", and +$6.20 and +$14.35
   under "Savers in YNAB". With Greengrocer too: also −$84.20 for 2Up.
4. After Send, both Savers match and the row is gone.
5. With `-FixtureSendUnclear`: the send is recognised as arrived; nothing can be
   sent twice.
6. With `-FixtureInterestProblems`: "Saver interest" becomes "Holiday interest" with
   "Choose a category" and can't be ticked until one is chosen; "Rainy day interest"
   is under "These amounts don't match", $14.05 to $14.35, and its details name the
   YNAB account.
7. With `-FixtureInterestQuestion`: the card shows once; "Turn on" gives criterion 1;
   "Not now" removes it, and Advanced has the toggle off.
8. `-FixtureData` and the other shared-account launches look as before.

## Tests
- `TransactionKit` (`SaverInterestTests`): what counts as interest (transfer, other
  type, negative and held are not); match with another payee and category; a day
  before the period; 7 and 8 days; a transfer or money out of equal amount never
  matches; one-to-one with equal amounts; sent first; correction within and beyond
  100 cents and 3 days; an exact match goes before a correction; two Savers in one
  account. Builder: account, sign, cleared, rejections, logged ids skipped.
- App: requests made with the setting nil, off and on, and only for Savers with
  interest; a failed Saver read keeps the refresh and shows the message; a 401 there
  renews; category order, shared account, Ready to Assign never suggested; one row,
  one tick, never partly selected; counts, subtotal, title and `hasNoDiscrepancies`;
  movements with interest, a transfer to the same Saver and a purchase together;
  interest entered meanwhile is taken out at the check; same with another amount; a
  failed Saver check sends nothing; unclear send arrived in full, in part, and late
  found by a refresh; an equal entry in another account never counts as arrived; the
  log is saved before reading again; the setting persists and loads as nil from older
  versions; the card's conditions.

## To check on the phone
1. Turn on "Enter Saver interest" when the card asks.
2. Interest entered by hand for January isn't offered again.
3. Interest left out on purpose for one Saver is offered, with the right category, and
   sending it makes that Saver match.
