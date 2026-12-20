# Response to 015-choose-purchase-for-unmatched-repayment

## Status
Done. A repayment row with no purchase selected now opens the "Choose purchase" sheet. All builds, tests and the seven acceptance criteria pass.

## Changes
- `YNAB Reconciler/ReconcileView.swift`:
  - In `ActionRowContainer`, a `.share` row with `isSendable == false` is now a button. Tapping the label or a new orange chevron opens `SplitPickerView(model:depositID:)` in a `.sheet`. The chevron is a new private `PurchaseSelectionChevron` with the same layout as `CategorySelectionLink`.
  - Both the label and the chevron have the accessibility label `Choose the purchase for <title>` and the hint `Opens the ranked purchases this repayment could belong to`.
  - `ActionRowLabel.Status` has a new case `.purchaseRequired`, which shows "Purchase required" in the same style as `.categoryRequired`.
  - These rows have no send circle. All other rows work as before.
- `YNAB Reconciler/ReconcileViewModel.swift`: when `shareRow` has no purchase, the detail is now `Two purchases fit equally. Choose one.` if `block.tied`, and `Choose the purchase it repays` otherwise.
- `YNAB ReconcilerTests/YNAB_ReconcilerTests.swift`: new suite `UnmatchedRepaymentTests` with the four tests from Scope §4.

## Deviations from the plan
None.

Note: the working tree already held uncommitted plan 014 changes when I started. These were `ReviewUpClient.swift`, `FakeSetupData.swift`, `project.pbxproj`, the review-demo parts of `ReconcileView.swift`/`ReconcileViewModel.swift`, and `ReviewDemoTests`. I left them as they were. They share files with this plan, so the diffs of those files contain both plans.

## Verification
- **Build:** Debug succeeded on iPhone 18 Pro (iOS 27.2) Simulator, built through Xcode with test targets.
  - Warnings in changed files: one, in `YNAB_ReconcilerTests.swift:347`: "Call to main actor-isolated initializer 'init()' in a synchronous nonisolated context". It was there before this plan (in `YNABSignInTests`) and is not in the new code. No warnings in `ReconcileView.swift` or `ReconcileViewModel.swift`.
- **Release build:** succeeded (`xcodebuild -configuration Release`, iPhone 18 Pro iOS 27.2 Simulator). The only warning is the usual appintentsmetadataprocessor "Metadata extraction skipped".
- **Engine tests:** `swift test --package-path TransactionKit` ran 47 tests (26 in 3 suites plus 21 in 1 suite). 47 passed, 0 failed. The count is unchanged.
- **App tests:** `YNAB ReconcilerTests` ran 90 tests. 90 passed, 0 failed. Added in `UnmatchedRepaymentTests`:
  - `tiedBlockAsksToChooseOneOfTwo`: the $25.00 block is not sendable and shows the tied detail.
  - `unbandedBlockAsksToChooseThePurchase`: the $7.77 block is untied with nothing chosen and shows "Choose the purchase it repays".
  - `choosingACandidateMakesTheRowSendable`: the row becomes sendable, the title is the purchase's description, the share is −$25.00, the identity holds and there is no warning.
  - `notASplitReturnsBothAsSeparateRows`: the share row is gone, the repayment and both joint-best purchases are in "Enter in YNAB", and the identity holds.
- **Simulator checks** (iPhone 18 Pro, iOS 27.2, `-FixtureData`, after pull to refresh):
  1. The $25.00 tied row shows "Two purchases fit equally. Choose one.", an orange "Purchase required" and an orange chevron, with no send circle. **Pass** — [screenshot](015-choose-purchase-for-unmatched-repayment/01-tied-row-purchase-required.png)
  2. Tapping the row label opens the "Choose purchase" sheet. It says "No purchase is selected" and lists Merchant J and Merchant I (score 94, your share $25.00, exactly half), neither one selected. **Pass** — [screenshot](015-choose-purchase-for-unmatched-repayment/02-sheet-two-candidates-none-selected.png)
  3. Choosing Merchant J closes the sheet. The row now reads "Merchant J −$25.00, Paired with repayment from $partner_handle" with a send circle and "Category required". There is no balance warning, and the group totals add up to the difference of −$293.96. **Pass** — [screenshot](015-choose-purchase-for-unmatched-repayment/03-candidate-chosen-row-sendable.png), [summary](015-choose-purchase-for-unmatched-repayment/03b-candidate-chosen-summary-top.png)
  4. Row → Transaction details → "Review split match" → "Use recommended match" puts the row back in the criterion 1 state. **Pass** — [screenshot](015-choose-purchase-for-unmatched-repayment/04-use-recommended-back-to-tied.png)
  5. Tapping the chevron this time opened the same sheet, then I chose "Not a split". **Pass** — [share row gone](015-choose-purchase-for-unmatched-repayment/05a-not-a-split-share-row-gone.png), [Enter in YNAB](015-choose-purchase-for-unmatched-repayment/05b-not-a-split-enter-in-ynab.png)
     - The sheet closed and the $25.00 share row is gone.
     - "Enter in YNAB" now lists $partner_handle $25.00, Merchant J −$50.00 and Merchant I −$50.00.
     - There is no balance warning, and the totals still add up to −$293.96.
  6. The $7.77 row shows "Choose the purchase it repays" and "Purchase required", and opens the same sheet with its one candidate, Merchant K. **Pass** — [row](015-choose-purchase-for-unmatched-repayment/06a-unbanded-row.png), [sheet](015-choose-purchase-for-unmatched-repayment/06b-unbanded-sheet.png)
  7. **Pass** for the label — [screenshot](015-choose-purchase-for-unmatched-repayment/07-accessibility-row.png). The UI hierarchy (the accessibility tree) shows these lines for the $7.77 row; the $25.00 row has the same label:
     ```
     Button, …, label: 'Choose the purchase for $partner_handle', value: $7.77
     Button, identifier: 'chevron.right', label: 'Choose the purchase for $partner_handle'
     ```
     The hierarchy dump does not include hints, so the hint is checked only in code, not on screen.
  - Extra check: a share row that already has a purchase (Merchant K) still opens "Transaction details", not the sheet. **Pass** — [screenshot](015-choose-purchase-for-unmatched-repayment/08-selected-share-row-detail-unchanged.png)

## Open questions
None.

## Suggestions
- After "Use recommended match" on the review-match path, the picker pops back to a Transaction details screen that still shows the old pairing (−$25.00, Merchant J). The screen is out of date until you go back to the list ([screenshot](015-choose-purchase-for-unmatched-repayment/04a-after-use-recommended-details-screen.png)). The same thing happened before this plan.
- "Paired with repayment from $partner_handle" is cut off ("…from $part…") in rows on the iPhone 18 Pro. Two lines, or a shorter wording, would keep the partner's name visible.
- The sheet and the screen pushed from "Review split match" are both titled "Choose purchase". This is fine, but a later plan could give the pushed one a different title such as "Review split match".
