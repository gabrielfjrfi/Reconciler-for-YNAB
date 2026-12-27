# 027 — The balances card says "2Up" for a joint account

When the chosen Up account is a joint one, the first label on the Reconcile
screen's balances card reads "2Up" instead of "Up". It follows Up's own
`ownershipType` for the account, so there is no new setting and the Shared
account switch doesn't matter. `ReconcileViewModel.isJointUpAccount` decides and
`BalanceSummaryView` in `ReconcileView.swift` shows it. The other mentions of Up
stay as they are, including "No gap between UP and YNAB.". Asked for by the
owner on 2026-12-28; the coordinator implements it.

## Acceptance criteria
1. With `-FixtureSharedAccount -FixtureSaverLinks`, the card reads "2Up",
   "YNAB", "Difference".
2. With `-FixtureData`, it still reads "Up".
3. An account whose kind Up doesn't say keeps "Up".
