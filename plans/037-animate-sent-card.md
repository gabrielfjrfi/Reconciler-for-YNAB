# 037 — The amounts move on the card after a send

## Goal
When the card after a send appears, each category starts at what it had. A gray
chip with what changed appears beside the amount. Then the gray chip leaves, and
the amount and its bar move to what is left now. The person sees what the send did.

## Why
The owner asked for it and approved this motion and these speeds on a mockup on
2027-01-02. Money coming in moves the other way, and gets a bar, which it doesn't
have today.

## The motion
In seconds from the card appearing. Every category moves at the same time.

| From | For | Spending (amount went down) | Money in (amount went up) |
|---|---|---|---|
| 0 | 0.45 | The amount and bar before the send. No gray chip. | Same |
| 0.45 | 1.4 | The gray chip (`-$84.20`) slides out from behind the main chip to its left | The gray chip (`+$80.00`) fades in at its place on the left, coming down 16 pt |
| 1.85 | 0.7875 | The gray chip rises 16 pt and fades | The gray chip slides right, behind the main chip, and is gone |
| 1.85 | 1.575 | Amount and bar move to the new value | Same |

All is still at 3.425 s. Cubic curves, with `p` the progress of a step from 0 to 1:
`inOut(p)` is `4p³` below 0.5, else `1 - (2 - 2p)³ / 2`.

## Scope
App target and its tests, and ARCHITECTURE.md (the coordinator has already changed
it on this branch). `TransactionKit/` isn't touched, so its tests needn't run.

### 1. `YNAB Reconciler/SentAmountMotion.swift` (new)
The motion as plain values, so that it can be tested without a view:

```swift
/// Where everything in a row of the card after a send is, some time after the card appeared.
struct SentAmountMotion: Equatable {
    static let duration = 3.425
    /// The amount to show now, in cents.
    let cents: Int
    /// The amount's progress from before to now, 0 to 1. Also moves the main chip's width.
    let progress: Double
    /// How far left of the main chip the gray one is: 0 behind it, 1 beside it.
    let grayDistance: Double
    /// How far above its place the gray chip is: 0 in place, 1 is 16 points.
    let grayLift: Double
    let grayOpacity: Double

    init(from previous: Int, to now: Int, elapsed: TimeInterval)
}
```

With `come` the progress of the 1.4 s step, `leave` of the 0.7875 s step and `move`
of the 1.575 s step, each clamped to 0...1:
- `progress = inOut(move)`; `cents` is the rounded value between the two; at the end
  exactly `now`.
- Spending: `grayDistance = 1 - (1 - come)³`, `grayLift = leave²`,
  `grayOpacity = min(1, grayDistance * 4) * (1 - grayLift)`.
- Money in: `grayDistance = 1 - inOut(leave)`, `grayLift = (1 - come)²`,
  `grayOpacity = come * min(1, grayDistance * 4)`.

### 2. `YNAB Reconciler/SendResult.swift`
- `CategoryChange`: replace `remainingShare` with
  `func barShare(showing cents: Int) -> Double?`: `max(cents, 0)` over the larger of
  `previousCents` and `balance.cents`. Nil when `previousCents` is unknown or that
  larger one isn't above zero. So money in starts at its old share and fills the bar.
- `CategoryChange`: `var changeCents: Int?`, `balance.cents - previousCents`, nil when
  unknown or zero. The gray chip shows it with `Money.signedDollars`.
- `SendResultView`: keep the time the card appeared in `@State`, set once in
  `onAppear`. One `TimelineView(.animation(paused:))` drives the rows and is paused
  for good once `duration` has passed, so nothing redraws after that. The clock
  belongs to the card, not a row, so a row scrolled into view later doesn't start again.
- The row shows `AmountChip` with the amount of the moment and the final
  `isUnderfunded`, so the color follows what is shown: a category going below zero
  turns red as it passes it. The bar takes the same color.
- A row without `changeCents` shows its final state from the start, as today.
- **The main chip's width** goes evenly from its width before to its width now, with
  the text centered, so it doesn't jump when the amount loses a digit. A small
  `Layout` that measures the two texts and takes `progress` does this, and can also
  place the gray chip: its right edge 8 pt left of the main chip's widest width.
- **The gray chip** is behind the main one and in front of the name, and never
  changes the row's height or the name's width. Same font and padding as
  `AmountChip`; background `AppTheme.empty`, text a new `AppTheme.changeText`
  (sRGB #E4E5EE). Share the chip's look with `AmountChip` rather than copying it.
- **Reduce Motion:** the final state from the start, no gray chip, nothing moves.
- **Accessibility text sizes** (`isAccessibilitySize`): there's no room beside the
  amount, so no gray chip. The amount and bar still move.
- **VoiceOver** reads what it reads today, the final amount and what it was, from the
  start. The gray chip is hidden from it.
- Done works at any moment.
- The preview "Send result" gets a category with money coming in.

## Must not change
Sending, what is read from YNAB and when, `SendResult.count`, the VoiceOver text, the
category card, the look of the card once it is still (except the full bar for money
in). No new dependency.

## Acceptance criteria
On the simulator that `scripts/test.sh` names. Record the card with
`xcrun simctl io "iPhone 18 Pro" recordVideo` and check frames from it; don't commit
the video.
1. With `-FixtureSharedAccount -FixtureSaverLinks`, sending Greengrocer as Groceries
   and "Transfer from Alex" as a category of its own (Power if offered, which starts
   below zero): Groceries goes from $350.00 to $265.80 with a gray `-$84.20` that
   comes out to the left and flies off; the other goes up with a gray `+$1,800.00` or
   as the app writes it, which slides into its chip. Both leave at the same moment.
2. With `-FixtureSharedAccount -FixtureCoveredPurchase`, sending Car Rental as
   Transport goes from $45.00 past zero to red, with an empty bar.
3. The motion has no jumps: the chip's width and the bar change a little in every
   frame, and the row's height never changes.
4. Once still, nothing keeps redrawing, and Done closes the card, also halfway.
5. With Reduce Motion on, the card shows the final amounts at once. If the
   simulator can't set it from the command line, show it with a preview or a test.
6. At the largest accessibility text size and in Dark Mode nothing is cut.
7. A long category name isn't cut differently from today; the gray chip may pass over
   its end.

Screenshots in `plans/037-animate-sent-card/`: `01-gray-chips.png` (both gray chips in
place, criterion 1), `02-moving.png` (both leaving), `03-done.png`.

## Tests
- New `SentAmountMotionTests`: before the pause ends everything is at the old amount
  and the gray chip can't be seen; at 1.85 s it is in place and fully visible in both
  directions and the amount hasn't moved; at `duration` and after it, the amount is
  exactly the new one and the gray chip is gone; the amount only ever goes one way;
  a change past zero passes through it.
- `CategoryAmountTests.theBarIsWhatIsLeftOfWhatThereWas`: same cases through
  `barShare(showing:)`. 12,000 from 10,000 is now 1 at the end and 10/12 at the
  start; 5,000 from nothing known and -500 from 0 stay nil; -900 from -500 stays nil;
  5,000 from -500 is 0 at the start and 1 at the end.
- `changeCents`: down, up, unchanged and unknown.

## To check on the phone
Send a purchase: the motion is smooth and its speed feels right. Money coming in
slides the other way.
