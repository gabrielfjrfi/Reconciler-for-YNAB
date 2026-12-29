# Roadmap

Milestones of a few plans each, in the order they'll be built. No estimates
or dates: if a milestone grows, cut scope rather than extend it. The
coordinator writes and maintains this file; the owner reorders or cuts
milestones.

| # | Milestone | Delivers (from `PRODUCT.md`) | Plans | Status |
|---|---|---|---|---|
| M1 | 1.0 on the App Store | Reconcile Up against YNAB on the phone, sign in to YNAB, guided setup, sample data, App Review demo | 001-016 | In App Review; 014 to merge and ship in a new build |
| M2 | Process foundations | The iOS app template's workflow: scripts, pull requests, a guard against tests on the phone, pull-request checks | template migration, 017 | In progress |
| M3 | Not chosen yet | Pick from "After v1" below | | |

## After v1
Ideas from earlier reviews, not ordered and not planned until the owner
moves them into the table.
- Fix to be decided: with "All accounts" chosen for Up, the app adds up every
  Up account, Savers included, and compares that with one YNAB account, so the
  difference includes the Savers' total. The option's name should say that it
  adds them up, and point people whose Savers have their own YNAB accounts to
  the single-account option.
- The category card's title shows small instead of large, as in the mockup.
- Two purchases of the same amount on the same day, only one of them sent:
  YNAB's entry can be matched to the other one, so after an unclear answer a
  second Send could create a duplicate.
- Row details screen goes stale after "Use recommended match".
- "Paired with repayment" row text is cut off.
- Engine (pass 4r): a full repayment that also got a pass-4 shortlist stays
  a shortlist row instead of "These amounts don't match".
- Split picker: "Your share" sign doesn't match the row it came from.
- In-app support link still points to GitHub Issues, not the support page.
- Setup's plan picker: hidden checkmarks are read by VoiceOver.
- Debug builds: a pasted YNAB token and a held renewal token can both exist.
- Move user-facing text into a String Catalog; switch the app target to
  Swift 6 language mode.
- Declined for now: the app remembering what it sent, with links.
