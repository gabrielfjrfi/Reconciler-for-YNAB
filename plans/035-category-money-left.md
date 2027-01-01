# 035 — Show what each category has left to spend

## Goal
When choosing a category, the person sees how much is left to spend in each one.
After sending, the review card stays up and shows, for every category used, what
is left now and what it was before.

## Why
The owner asked for it on 2027-01-01 and chose, from mockups, to see the result on
the review card rather than on the main screen (the Reconciled screen stays clean).
Mockups: `plans/035-category-money-left/mockups/`. They show layout and wording;
use the app's own components, type and colours (`AppTheme`), not their exact sizes.

## Scope
`TransactionKit/Sources/Networking` (one new read) and its tests, the app, and docs.
The engine (`TransactionKit/Sources/TransactionKit`) isn't touched.

### 1. `YNABClient.swift`
Add to `YNABClientProtocol` and `YNABClient`:

```swift
/// What each category has left in a month, in cents, by category id.
func fetchCategoryBalances(planID: String, month: LocalDate) async throws -> [String: Int]
```

It reads `GET /plans/{planId}/months/{YYYY-MM-01}` (with the usual fallback to
`/budgets`), and takes `data.month.categories[]`: `id`, `balance` (milliunits) and
`deleted`; deleted ones are left out. Use `Money.fromYNAB` as `fetchAccounts` does.
`month` may be any day of the month; the path always uses the 1st. Not cached.

Why not the `balance` in `GET /categories`, which the app already reads: YNAB gives
that one for the current month **in UTC**, so on the 1st it is last month's until
late morning in Melbourne. The month asked for is the one of today's date in
`Calendar.current`, never the start date's.

### 2. Refresh (`ReconcileViewModel.performRefresh`)
Read the balances concurrently with the rest, without a cache, as `fetchedHistory`
does: a failure never fails the refresh and shows no message; then there are simply
no amounts. Cancelling still cancels. Keep them in the model as
`private(set) var categoryBalances: [String: Int]`, replaced by every successful
refresh (empty if the read failed), and cleared wherever `categories` stops
applying. They are never stored on disk.

### 3. Category card (`CategoryPickerView`)
- Each category shows its amount at the right, in monospaced digits, in every
  section, Suggested included: plain when positive, `.secondary` at $0.00,
  `AppTheme.standout` with its minus sign when negative ("-$18.40"). The checkmark of
  the chosen category stays, after the amount.
- "Left to spend" appears once, in secondary style at the right of the first section
  header that lists categories with amounts: Suggested, or the first group when there
  is none or while searching. Not on "Money in".
- Ready to Assign shows no amount. A category without a known amount shows nothing.
  With no amounts at all, the card looks exactly as today.
- The amount is YNAB's own. It doesn't subtract this entry or others not yet sent.
- Accessibility: one element per row: "Groceries, $350.00 left to spend", "Gifts,
  overspent by $18.40"; a suggestion still starts "Suggested category:". At
  accessibility text sizes the amount goes under the name. Nothing is cut short.

The card opened from "Saver interest" is the same view and gets the same amounts.

### 4. Sending
- **Before:** at the check just before the create, read the balances again, at the
  same time as the entries. They are the "was" amounts: another phone may have
  entered something since the last refresh. If only this read fails, the send goes on
  and the amounts of the last refresh are used.
- **After:** once the app knows that everything in the review arrived (a clear
  success, or an unclear one found in YNAB), and before the review closes, read the
  balances again. If a category whose entries don't add up to $0.00 still has
  exactly its amount from before, for every such category, wait 3 seconds
  (`pause`) and read once more; then use whatever it says. Update
  `categoryBalances`, so the category card is right for the next entry.
- Nothing about what is sent, checked, logged or matched changes. The new reads can
  never stop, repeat or fail a send, or turn its answer into an error. The log is
  saved before the read after it.
- A review without any category other than Ready to Assign (transfers only, income
  only) makes no balance reads and closes as today.

### 5. The card after a send (`ReviewSheet`)
When everything arrived and the amounts after it are known, the sheet stays open and
its content changes, with a plain transition (none with Reduce Motion), to:
- Title: "1 sent", "3 sent": the same count as the review's header.
- Section "Left to spend", a dark card as in the mockup: one line per category in the
  review, in the order of the review, each once, without Ready to Assign. Name;
  the amount now, larger (`.title2` semibold, monospaced digits); under it, "was
  $350.00" in secondary. Negative: `AppTheme.standout`, and "Overspent" in secondary
  under the name. "was" is left out when that amount isn't known or equals the new one.
- Under each, a thin bar: the amount now as a share of what it was, in
  `AppTheme.suggestion` on a faint track, empty when nothing is left. No bar when the
  amount before is unknown, zero or negative, or when it went up (a refund,
  interest). Hidden from VoiceOver.
- "Done", prominent in `AppTheme.standout`, pinned at the bottom like Send. No Close
  button. Swiping the card down does the same as Done.
- VoiceOver moves to the title; each line reads "Groceries, $265.80 left to spend, was
  $350.00" or "Fuel, overspent by $12.00, was $45.00".
- It scrolls with many categories, and holds at the largest text size.

Behind the card, the new results are installed right away, as today. What the main
screen does when a send completes (`completedSendCount`: back to the top, the
confetti when reconciled) happens when the card has gone, so the person sees it.
While the card shows the result nothing can be sent from it: a second tap or a late
call to `confirmSend` does nothing. It is gone for good once dismissed, and a later
review starts clean.

Otherwise the review behaves as today: if the amounts can't be read after the send,
it closes at once; if only some entries arrived, or the answer stays unclear, or the
log can't be saved, or it is a dry run, nothing new is shown. The Saver-side message
on the main screen (`saverSideNotClearedMessage`) still appears after Done.

### 6. Sample and debug data
- Sample mode: made-up amounts for its categories, one of them negative and one zero.
  It is always a dry run, so it has no result card.
- `-FixtureSharedAccount` (with any of its other arguments): amounts for the fake
  categories, one zero and one negative. The fake YNAB answers the new request and
  subtracts what is sent, so the result card works there. Groceries has $350.00, so
  that Greengrocer (−$84.20) leaves $265.80.
- New argument `-FixtureCategoryAmountsFail`, with `-FixtureSharedAccount`: that
  request answers 500.

### 7. Docs
- `docs/privacy.md` section 1, YNAB bullet: "accounts, categories, payees" becomes
  "accounts, categories (including the amount available in each), payees". "Last
  updated" = the day of the merge. YNAB already sends these amounts in the category
  list the app reads today; they are now shown to the user, and go nowhere else.
- `API.md`: the month request, and why it is used.
- `ARCHITECTURE.md`: refresh step, suggested categories or picker, and Sending.
- `PRODUCT.md`, must-haves: "- Show what each category has left to spend, when choosing
  it and after sending."
- `plans/README.md`, "This app", launch arguments: the new one.

## Must not change
- The engine, `Fixtures/`, every `*expected.json`, the JSON of a create, duplicate
  protection, the pushed log and Face ID.
- `GET /categories` and how groups are filtered.
- The main screen and the review before Send.

## Acceptance criteria
1. `-FixtureSharedAccount -FixtureSaverLinks -FixtureSaverInterest`, tap Greengrocer:
   every category has its amount, "Left to spend" shows once, zero is grey, the
   negative one is orange with a minus sign. Ready to Assign isn't there.
2. Searching keeps the amounts, and the heading moves to the first group shown.
3. Tick Greengrocer, Review, Send: "1 sent", Groceries $265.80, "was $350.00", a bar
   about three quarters full. Done returns to the main screen, updated.
4. Tick the interest as well: "2 sent" (or the review's own count), and each
   category once; those that went up have no bar.
5. After criterion 3, opening the category card for another entry shows Groceries at
   $265.80.
6. An entry bigger than what is left shows the category as overspent, in orange.
7. Swiping the result card down equals Done; the confetti, when reconciled, plays
   after it.
8. Only transfers ticked: the review closes as today.
9. With `-FixtureCategoryAmountsFail`: no amounts and no message in the category card;
   sending works and the review closes as today.
10. With `-FixtureSendUnclear`: the result card appears once the send is found in YNAB.
11. Sample mode: amounts in the category card; its dry run is unchanged.
12. Largest text size and Dark Mode: category card and result card hold.

## Tests
- `NetworkingTests`: path and 1st of the month for a day late in the month, milliunits
  to cents, negative and zero, deleted left out, the `/budgets` fallback.
- App, a new suite `CategoryAmountTests`: the month asked for is today's, not the start
  date's; a failed read keeps the refresh, without a message; "was" comes from the
  check, or from the last refresh if that read fails; neither read failing affects the
  send or the log; categories once each, in review order, Ready to Assign left out;
  transfers only makes no balance read and closes; a clear success and a late-found one
  show the card, a partial one and a dry run don't; unchanged amounts are read once
  more, once only; `completedSendCount` changes at dismissal; `confirmSend` with the
  result showing sends nothing; the next review starts without an old result; bar share
  (normal, empty, went up, unknown).
- Existing tests that list every request may gain the new one; nothing else in them
  changes.

## To check on the phone
1. The amounts in the category card are the ones in the YNAB app.
2. After a real send, the new amount matches YNAB.
