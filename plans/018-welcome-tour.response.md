# Response to 018-welcome-tour

## Status
Done. The four-page welcome tour replaces setup's Welcome step. All nine acceptance criteria pass on the iPhone 18 Pro simulator.

## Changes
- `YNAB Reconciler/WelcomeTour.swift` (new): `WelcomeTourPage` (`welcome`, `findsGaps`, `addsForYou`, `whatYouNeed`, with `isLast` and `next`) and `WelcomeTour`. It is a paged `TabView` with page dots always shown. Each page is a `ScrollView` holding an illustration card (`AppTheme.card`, about 180 pt at the default size), a `.title2` semibold title, then the approved text. Next and Skip sit fixed below on pages 1-3; Set up, Try with sample data and its caption sit there on page 4. The illustrations are SF Symbols and static made-up rows, and each is one accessibility element with the label from the plan. Page 4's symbols are hidden from VoiceOver.
- `YNAB Reconciler/SetupView.swift`: `.welcome` shows `WelcomeTour`, with the same `onSetUp` (`completeSetupWelcome()` then `.up`) and `onTrySampleData` as before. The navigation title is empty on `.welcome` and "Set up" on every other step. `WelcomeStep` is deleted. `SetupPrimaryButton` is now internal; its look is unchanged.
- `YNAB ReconcilerTests/YNAB_ReconcilerTests.swift`: new `@MainActor` suite `WelcomeTourTests` with `pagesAreInOrder` and `nextStopsAtLastPage`. Plan 017 is not on this branch, so the suite has no `.simulatorOnly`.

## Deviations from the plan
- Text-size caps on two areas. At the largest accessibility size, the first build's illustration card filled the whole page, so the title was only reachable by scrolling. The fixed bottom buttons also took half the screen, and the page 4 caption was cut off ("…with…").
  - The illustration card is capped at `xxxLarge`. It is a picture with one VoiceOver label, so nothing readable is lost. This is done through a small private `IllustrationCard` view so that its 180 pt `@ScaledMetric` is capped too.
  - The fixed button area is capped at `accessibility1`, which is still very large.
  - The caption wraps (`fixedSize(vertical:)`) instead of truncating.
  - The page text, titles and page 4's list still scale fully and scroll.
  - None of this changes anything at default sizes.
- Page 4's numbered items are drawn as two cards: symbol, number, then the bold line, the text and (for item 1) the link. The plan gave the content but not the exact layout.

## Verification
- Build: succeeded (Xcode `BuildProject`, iPhone 18 Pro). Warnings in changed files: none.
- Release build: succeeded (`xcodebuild -configuration Release`, iPhone 18 Pro simulator), with no warnings in changed files.
- Engine tests: 50 passed, 0 failed (`swift test --package-path TransactionKit`: 29 + 21).
- App tests: 19 passed, 0 failed (`scripts/test.sh WelcomeTourTests GuidedSetupTests SampleModeTests`). Added: `WelcomeTourTests/pagesAreInOrder`, `WelcomeTourTests/nextStopsAtLastPage`.
- Simulator checks (iPhone 18 Pro, `-FakeSetupData -ResetFakeSetup`):
  1. Launch shows page 1 with its illustration, title, text, page dots, Next and Skip: pass. [screenshot](018-welcome-tour/01-page1-welcome.png)
  2. Next shows page 2, then page 3: pass. [page 2](018-welcome-tour/02-page2-finds-gaps.png), [page 3](018-welcome-tour/03-page3-adds-for-you.png)
  3. Swiping moves between pages and the dots follow: pass. [left to page 4](018-welcome-tour/03b-swipe-left-to-page4.png), [right, back](018-welcome-tour/03c-swipe-right-back.png). One fast 500-pt fling to the right went back two pages (4 to 2); normal swipes move one page.
  4. Skip on page 1 jumps to page 4 with the two items, the link, the footnote, Set up, Try with sample data and its caption: pass. [screenshot](018-welcome-tour/04-skip-to-page4-what-you-need.png)
  5. "How to get your Up token" opens Up's getting-started page in Safari: pass. [screenshot](018-welcome-tour/05-link-opens-safari.png)
  6. "Set up" opens the Up token step: pass. [screenshot](018-welcome-tour/06-set-up-opens-up-token-step.png)
  7. Relaunch without `-ResetFakeSetup` resumes at the Up token step: pass. [screenshot](018-welcome-tour/07-relaunch-resumes-at-up-token.png)
  8. From a fresh reset, "Try with sample data" opens sample mode, and Exit returns to the tour on page 1: pass. [sample mode](018-welcome-tour/08a-sample-mode-opens.png), [back on page 1](018-welcome-tour/08b-exit-sample-returns-to-page1.png)
  9. After finishing fake setup, Settings > Run setup again opens the tour on page 1 with Close, and Close returns to the tabs: pass. [tour with Close](018-welcome-tour/09a-run-setup-again-opens-tour-with-close.png), [back to tabs](018-welcome-tour/09b-close-returns-to-tabs.png)
- Accessibility:
  - Largest text size (AX5), all four pages: text scrolls and the buttons stay on screen. [p1](018-welcome-tour/10a-largest-text-page1.png), [p2](018-welcome-tour/10b-largest-text-page2.png), [p3](018-welcome-tour/10c-largest-text-page3.png), [p4](018-welcome-tour/10d-largest-text-page4.png), [p4 link](018-welcome-tour/10e-largest-text-page4-scrolled.png), [p4 footnote](018-welcome-tour/10f-largest-text-page4-footnote.png)
  - Dark Mode, all four pages: [p1](018-welcome-tour/11a-dark-page1.png), [p2](018-welcome-tour/11b-dark-page2.png), [p3](018-welcome-tour/11c-dark-page3.png), [p4](018-welcome-tour/11d-dark-page4.png). These look the same as light mode because the setup surface is always dark.
  - VoiceOver labels on the three illustrations, read from the accessibility tree: "Up and YNAB, compared"; "Examples: a purchase missing from YNAB, an amount that differs, and a repayment paired with a dinner"; "Example: a purchase with a category, ready to add to YNAB".
  - The page dots read "page N of 4". Every control has visible text.
  - Problems: none left after the caps described above. At AX5 the page dots float over the scrolling text, as the system page style does.
- Strings: skipped as the plan says. The app has no String Catalog yet, so strings stay inline.

## To check on the phone
1. Page swipes feel right (one page per swipe) and the dots follow.
2. Nothing is cut off at Gabriel's text size.
3. "How to get your Up token" opens Safari.

## Open questions
None.

## Suggestions
- The Up token step's link reads "How do I get one?" while the tour's reads "How to get your Up token". They could share one wording later.
