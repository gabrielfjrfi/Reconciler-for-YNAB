# 036b — Close cards with an X icon (lite)

## Goal
The "Close" button is an X icon wherever the app has one, in the same build as
plan 036 and on its branch, `plan/036-amount-chips`.

## Why
The owner asked for it on 2027-01-01 and approved a mockup. It was given to the
coding agent in the session that built plan 036; this file records it.

## Change
`Button("Close", systemImage: "xmark")` in the category card
(`RowDetailView.swift`), the review (`ReviewSheet.swift`) and Set up
(`SetupView.swift`). Position, action, colour and disabled state stay. "Done"
stays as text.

## Acceptance
1. The X shows and closes in all three places.
2. In the review it is disabled while sending.
3. The accessibility label is "Close" in all three.
4. It holds at the largest text size and in Dark Mode.

The report is in `036-amount-chips.response.md`, under "036b".
