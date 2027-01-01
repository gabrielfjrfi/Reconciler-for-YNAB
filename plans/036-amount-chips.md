# 036 — Show the amounts left as YNAB-coloured chips

## Goal
In the category card, what each category has left is a coloured chip that means the
same as in YNAB. The card after a send is simpler: name, chip and bar.

## Why
The owner asked for it on 2027-01-01 after seeing plan 035, and approved these mockups:
`plans/036-amount-chips/mockups/`. The colours are YNAB's own (its dark theme
stylesheet; the text on green and yellow is what its iPhone app shows). The mockups
show layout and colour; use the app's own components and type.

## Scope
`TransactionKit/Sources/Networking` (two more fields of a request the app already makes)
and its tests, the app, and docs. The engine isn't touched. No new request.

### 1. `YNABClient.swift`
`fetchCategoryBalances` returns `[String: YNABCategoryBalance]` instead of `[String: Int]`:

```swift
public struct YNABCategoryBalance: Equatable, Sendable {
    public let cents: Int
    /// YNAB still wants money in it this month to meet its target, and the target isn't snoozed.
    public let isUnderfunded: Bool
}
```

`isUnderfunded` is `goal_under_funded` above zero with `goal_snoozed_at` null. Both
keys can be null or missing; then it is false. Read `goal_snoozed_at` only as present or
not, so that no date format can make the answer fail to decode.

### 2. What a chip says
One type in the app decides it, used by both cards, in this order:

| State | When | Background | Text |
|---|---|---|---|
| overspent | below zero | `#BF2E3B` | `#FFFFFF` |
| underfunded | `isUnderfunded`, also at $0.00 | `#F6C91D` | `#362C05` |
| empty | $0.00 | `#3C3E53` | `#9B9CAA` |
| funded | otherwise | `#77BA21` | `#1D300D` |

sRGB, in `AppTheme`, the same in light and dark appearance (the cards are always dark).
YNAB also shows yellow for credit card overspending and for a scheduled transaction
that isn't covered. The app doesn't know about those and doesn't try to.

### 3. The chip (one shared view)
A capsule with the amount in monospaced digits, medium weight, tight padding as in the
mockup. The minus sign stays. With "Differentiate Without Color" on, an underfunded chip
has a small `exclamationmark.circle.fill` before the amount. It never wraps or truncates;
at accessibility text sizes it goes under the name, as the amount does now.

### 4. Category card (`CategoryPickerView`)
The chip takes the place of the plain amount everywhere. Everything else from plan 035
stays: "Left to spend" once, nothing for Ready to Assign or an unknown amount, the
checkmark after it. Rows don't get noticeably taller. VoiceOver: as now, plus ", underfunded" at the
end for a yellow one.

### 5. Card after a send (`SendResult.swift`)
- Each category has its name, a larger chip (`.title3` or `.title2` semibold, as in the
  mockup) and the bar. **Remove the line with "was …" and "Overspent".**
- The bar takes the chip's background colour instead of `AppTheme.suggestion`; the rules for its length and
  for when there is none don't change. Overspent: an empty track.
- The chip shows the state after the send.
- VoiceOver keeps what it says today, "was $350.00" and "overspent by" included, plus
  "underfunded".
- Remove what this leaves unused (`previousText`, `leftToSpendStyle`, and so on).

### 6. The send
The amounts around a send are compared by `cents` only. No change in which reads are made, when,
or what happens if they fail.

### 7. Sample and debug data
- Sample mode and `-FixtureSharedAccount`: one category of each state. In the fixture,
  Groceries stays funded at $350.00 and Transport ($45.00) is underfunded.
- The fake YNAB answers `goal_under_funded` and `goal_snoozed_at`.

### 8. Docs
- `API.md`: the two fields, and the table's rule. `ARCHITECTURE.md`: "What each category has left".
- `docs/privacy.md` section 1: "categories (including the amount available in each)"
  becomes "categories (including the amount available in each and whether its target is
  funded)".

## Must not change
The engine, `Fixtures/`, every `*expected.json`, sending, the log, the main screen, and
the review before Send.

## Acceptance criteria
1. `-FixtureSharedAccount -FixtureSaverLinks -FixtureSaverInterest`, tap Greengrocer: four chip
   colours, one of each state, as in the mockup; "Left to spend" once.
2. Searching keeps the chips.
3. Send Greengrocer as Groceries: "1 sent", a green $265.80 chip, a green bar about three
   quarters full, and no "was" on screen.
4. Send it as Eating out: a red -$21.70 chip, an empty track, and no "Overspent" on screen.
5. Send it as Transport ($45.00, underfunded): red. Interest into a category: a chip, no bar.
6. `-FixtureCategoryAmountsFail`: no chips, no message, as today.
7. Sample mode: chips in the category card.
8. Largest text size and Dark Mode: both cards hold, the longest amount isn't cut. This time
   also an overspent category on the result card at the largest text size.
9. The chip colours in a screenshot are those of the table (check one pixel of each).

## Tests
- `NetworkingTests`: underfunded; zero, null and missing `goal_under_funded`; snoozed.
- App: the four states and their order (overspent and underfunded together is overspent;
  $0.00 and underfunded is underfunded); spoken texts; the fixture and sample mode have every state; the send reads
  again when the cents haven't moved, whatever the target says. Update the tests of plan 035
  for the new type and the removed line; drop none that still applies.

## To check on the phone
1. The chips in the category card have the same colours as in the YNAB app, yellow ones
   and snoozed targets included.
2. After a real send, the card shows the new amount as a chip with its bar.
