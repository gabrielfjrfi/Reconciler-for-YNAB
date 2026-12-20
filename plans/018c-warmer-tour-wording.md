# 018c — Warmer wording on the welcome tour

Gabriel found the tour's text on pages 1-3 machine-like and approved a warmer
rewrite (project chat, 2026-12-20). In `YNAB Reconciler/WelcomeTour.swift`,
`WelcomeTourPageView.content`, replace the page text exactly as below. Titles,
illustrations, their accessibility labels, page 4 and everything else stay as
they are.

- `.welcome`: the two `Text`s become two new ones:
  - "Made for Up Bank customers who enter their spending into YNAB by hand."
  - "Reconciler checks your Up account against YNAB, so you can see what you've missed."
  (No bold lead-in any more: drop the "**Compares.**" markdown.)
- `.findsGaps`: "Spot anything you forgot to enter, amounts that don't match, and which purchase a partner's repayment was for."
- `.addsForYou`: "Choose a category and payee, tap once, and they're in YNAB. Reconciler only adds new transactions. It never changes or deletes anything already there."

## Acceptance criteria
1. With `-FakeSetupData -ResetFakeSetup`, pages 1, 2 and 3 show the new text
   (one screenshot each).
2. Page 1 at the largest accessibility text size: the text scrolls and the
   buttons stay on screen (screenshot).

## Tests
No logic changes; no new tests. Run `scripts/test.sh WelcomeTourTests` to
confirm nothing broke.
