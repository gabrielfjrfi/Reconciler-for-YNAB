# Reconciler for YNAB — product brief

Written at the template migration (2026-12-20) from the app as built and the
decisions in its plans. If something here changes, later docs follow it.

## Problem
I keep my YNAB account by hand: no bank import, payee names typed from
scratch and often shortened. Checking it against my Up Bank account means
finding what I forgot to enter, what I entered with the wrong amount, and
which repayments from my partner belong to which shared purchase. Before
this app I did it with a Python script (`ynab_gap.py`) on the Mac.

## Who it's for
Me first. Then other Up Bank customers who keep YNAB by hand, each pasting
their own Up token and signing in to their own YNAB.

## Jobs it does
- When I open the app, I want to see what's in Up but missing from YNAB, so I
  can enter it without hunting through both apps.
- When my partner repays half a purchase, I want the purchase and the
  repayment paired, so I enter only my half.
- When an amount in YNAB is wrong, I want a row that corrects it, so the
  balances agree.
- When I've chosen categories and payees, I want to send the rows to YNAB in
  one step, safely and never twice.

## v1 must-haves
- Reconcile Up against one YNAB account with the engine's six passes
  (`SPEC.md`), from the 1st of the current month by default.
- Shared-cost shortlist to pick or reject the purchase behind a repayment.
- Review and send to YNAB, with duplicate protection.
- Sign in with YNAB and stay signed in; guided setup without typing IDs.
- Enter the interest Up pays into Savers in their own YNAB accounts.
- Show what each category has left to spend, when choosing it and after sending.
- "Try with sample data" for anyone without accounts, including App Review.

## Non-goals
- Banks other than Up.
- Editing or deleting transactions already in YNAB.
- Budgeting advice.
- Importing files.

## How I'll know it works
I reconcile every week with the app instead of `ynab_gap.py`, and the App
Store version is approved.

## Constraints
- Up API: personal access tokens only, for personal use; each user pastes
  their own, and the app only reads from Up.
- YNAB API: OAuth for other users, with the client secret held by the relay
  (`relay/`), never in the app; the app's only write is creating
  transactions. App name must not lead with "YNAB".
- Bank and budget data: tokens in the Keychain, cached data protected and
  excluded from backup, no analytics, nothing leaves the phone except to Up,
  YNAB and the sign-in relay.
- Cost: free app, no paid services beyond the Apple Developer Program and the
  free Cloudflare Worker.

## App Store positioning
"Reconciler for YNAB" (home screen "Reconciler"), free. Category and
countries as set in App Store Connect.
