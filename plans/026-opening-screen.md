# 026 — A greeting instead of the "Ready to reconcile" card

## Goal
The app opens on a clear, friendly screen: a greeting and one line that says
how to begin.

## Why
The owner finds the opening screen "toolish". They want no old results on it,
and no refresh on opening, which was a bad experience. Layout chosen 2026-12-28
from the mockup "Reconciler opening screen", version "Arrow in line". The
coordinator implements it.

## Scope
The app target, its tests and the docs. Nothing under `TransactionKit/`.

1. `OpeningView.swift` (new): "Good morning" (5:00 to 11:59), "Good afternoon"
   (12:00 to 16:59) or "Good evening", large and on the left. Under it, a small
   arrow in a circle beside "Pull down to see where you stand". The arrow moves
   softly inside the circle; the circle always stays in line with the text. The
   arrow stays still with Reduce Motion on.
2. `ReconcileView.swift`: before the first refresh, no card, no title and no
   Review button. "From 28 Dec 2026" is a small note above the tabs.
   With a message on the screen, or at accessibility text sizes, the note comes
   after the content instead, so it never covers it. The pull indicator shows
   below the Dynamic Island.
3. `ReconcileViewModel.swift`: `openingHint`, and `readyCardDateLine` becomes
   `openingDateLine`.

## Must not change
- Pull to refresh, its indicator and the refresh pop-up. No refresh on opening.
- Everything after a refresh, including the title and Review.
- Refresh failures and the YNAB sign-in prompt still show on this screen, in
  their cards below the greeting. While the sign-in prompt shows, it is the only
  instruction. Without credentials, the line still points to Settings.
- The sample data and review demo banners.

## Acceptance criteria
1. On launch: the greeting for the time of day, the arrow beside its line, the
   date note above the tabs, and nothing else.
2. Pulling down moves the screen, shows the indicator and then the pop-up. The
   results follow, with their title and Review.
3. Cancelling the first refresh returns to the greeting.
4. A failed first refresh and an expired session show their card under the
   greeting, fully visible without scrolling at the default text size.
5. Sample mode shows its banner above the greeting.
6. At the largest accessibility text size no word breaks in the middle and
   everything can be reached.
7. VoiceOver reads the greeting as a heading, then the line, then the date.

## Tests
`OpeningTests.swift`: the greeting at each boundary. The date line tests keep
passing with the new name. The whole unit plan passes.
