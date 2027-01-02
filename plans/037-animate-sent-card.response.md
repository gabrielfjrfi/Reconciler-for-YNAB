# Response to 037-animate-sent-card

## Status
Done. All 7 acceptance criteria pass.

## Changes
- `YNAB Reconciler/SentAmountMotion.swift` (new) — the motion as plain values, with the plan's times and curves.
- `YNAB Reconciler/SendResult.swift` — `barShare(showing:)` replaces `remainingShare`; `changeCents` is new. One `TimelineView` on the card drives the rows and stops at 3.425 s. `MovingAmountLayout` moves the main chip's width evenly and places the gray chip. The preview has a category with money coming in.
- `YNAB Reconciler/AmountChip.swift` — the chip's text size and padding are now shared with the gray chip. It looks the same.
- `YNAB Reconciler/AppTheme.swift` — `changeText`.
- `YNAB ReconcilerTests/SentAmountMotionTests.swift` (new), `YNAB ReconcilerTests/CategoryAmountTests.swift` — the plan's tests.

## Deviations from the plan
None in what it does. One choice the plan left open: the row reserves the width of the final chip from the start, so the name never changes and is cut exactly as today. When the amount before was wider ($1,050.00 to $990.00), the chip starts slightly over the gap beside the name.

## Verification
- Build: succeeded on iPhone 18 Pro. Warnings in changed files: none.
- Release build: succeeded, on the finished code (`b5ce909`).
- Core tests: not run; `TransactionKit/` isn't touched and the plan says they needn't.
- App tests, whole unit plan on the finished code (`b5ce909`): 288 passed, 0 failed. Added: 6 in `SentAmountMotionTests`, and `theGrayChipHasWhatChanged`. A first run stopped before any test because rendering a preview had replaced the built app with one without its tests; after `scripts/test.sh build` it passed.
- Simulator checks (iPhone 18 Pro), from recordings measured frame by frame:
  1. Groceries goes from $350.00 to $265.80: a gray `-$84.20` comes out to the left and flies off. Power goes from -$18.40 to $1,781.60: a gray `+$1,800.00` slides into its chip. Both leave at the same moment — pass. Face ID was the simulator's simulated one.
  2. Transport goes from $45.00 past zero to -$17.40, turns red as it passes, and its bar ends empty — pass
  3. The chip's edge moves at most 2 px a frame. The bar moves up to 44 px a frame at its fastest, without jumps (it crosses almost the whole row in 1.6 s). The rows never change height — pass
  4. The last change on screen is about 3.4 s after the card appears, and nothing changes in the recording after it. Done closed the card 0.8 s into the motion — pass
  5. With Reduce Motion on, the card went to its final amounts in one frame, without gray chips — pass
  6. Largest text size in Dark Mode: nothing is cut, no gray chip, the amount and bar still move, and the last row scrolls clear of Done — pass
  7. Long names, in a throwaway preview beside the old layout: cut at the same place, with the gray chip passing over the end — pass
- Screenshots, frames of the recording for criterion 1: [gray chips in place](037-animate-sent-card/01-gray-chips.png), [both leaving](037-animate-sent-card/02-moving.png), [done](037-animate-sent-card/03-done.png)
- Accessibility: the card was checked at the largest text size and in Dark Mode. Missing labels or layout problems: none. The label is unchanged, for example "Transport, overspent by $17.40, was $45.00".
- Strings: no new ones.

The simulator's text size, appearance, Reduce Motion and simulated Face ID are back as they were.

## To check on the phone
1. Send a purchase: the motion is smooth and its speed feels right.
2. Send money coming in to a category: its gray chip slides the other way, left to right, into the amount.

## Open questions
None.

## Suggestions
- `plans/README.md` could say that `RenderPreview` replaces the built app, so `scripts/test.sh build` is needed before the next test run.
