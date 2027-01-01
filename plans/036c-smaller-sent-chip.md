# 036c — Same chip size after a send (lite)

## Goal
On the card after a send, the amount is the same chip as in the category card, so
it no longer towers over the category's name.

## Why
The owner tried plan 036 on the phone on 2027-01-01: everything works, but the
numbers on the card after a send are huge.

## Change
- `AmountChip.swift`: remove `isLarge`. Every chip has the small size: `.callout`
  medium, padding 9 and 2. Simplify the preview to match.
- `SendResult.swift`: `AmountChip(balance: category.balance)`. The name, the bar,
  the spacing and the VoiceOver text stay.
- Nothing else. `TransactionKit/` isn't touched, so its tests needn't run.

## Acceptance
On the simulator that `scripts/test.sh` names, with the same fixture as plan 036:
1. Sending Greengrocer as Groceries shows "1 sent", the name, $265.80 in a green chip
   as large as the ones in the category card, and the green bar.
2. Several categories on the card: names and chips line up on their text, and the
   bars keep their place.
3. At the largest accessibility text size, in Dark Mode, nothing is cut.
4. The category card looks as before.
5. The whole unit plan and `scripts/test.sh release` pass on the finished code.

Screenshot: `plans/036c-smaller-sent-chip/01-sent-card.png` (check 1).
