# Changelog

User-facing changes, newest first. The coordinator adds a line under
*Unreleased* when it merges a plan that changes what the user sees. At
release, the section is renamed to the version and becomes the App Store
"What's new" text. Plan numbers are in brackets.

## Unreleased
- The category card shows what each category has left to spend, in YNAB's colours:
  green, yellow when the target needs more, grey at zero and red when overspent.
  After sending, the review card stays up with the new amounts and a bar for how
  much is left of what was there. [035, 036]
- After sending, the card shows each amount move: a gray chip with what was sent
  comes out of the amount and flies off while the amount and its bar go down.
  Money coming in slides into the amount, which goes up. [037]
- The category card, the review and Set up close with an X. [036b]
- Interest that Up pays into your Savers can be entered in YNAB: one "Saver
  interest" row, each amount in the Saver's own account and category. Interest
  you've already entered isn't offered again. The app asks once before it reads
  those accounts, and you can change your answer in Settings, Advanced. [034]
- The app can mark the Saver side of a transfer as cleared right after sending.
  It asks once, and you can change your answer in Settings, Advanced. [032]
- Suggested categories have the same diamond and colour in the category card as
  in the list. [032]
- A purchase covered from a Saver suggests the category that Saver usually pays
  for. You still confirm it or choose another. [031]
- Fixed: after sending one of two equal purchases from the same day, the other
  one could leave the list without being entered. [030]
- After an unclear answer from YNAB, the app recognises entries that arrive
  late, so an equal purchase isn't sent twice. [030]
- A purchase covered from a Saver is one entry: one row, one tick and one line
  in the review, with "Covered from" and the Saver's name. [029]
- After sending, the app checks YNAB by itself and returns to the main screen
  with the new balances and whatever is left to sort. [029]
- Fixed: sending a transfer said "YNAB may have received these" although YNAB
  had saved it. [029]
- Savers have their own section, and one that doesn't match says by how much:
  "Differs by -$62.40". [029]
- The review shows what each YNAB account will move by, next to Send. Transfers
  are no longer ticked for you. [029]
- The category card shows every group with categories in use, including those
  YNAB marks as internal or hidden. [028, 028b]
- The balances card and the "No gap" line say "2Up" when the chosen account is
  a joint one. [027]
- The app opens with a greeting on a clear screen instead of the "Ready to
  reconcile" card. Pull down to see where you stand, as before. [026]
- Settings fits on one screen: start date, Shared account, Accounts, Advanced
  and About. Matching has one "Reset to defaults" button. [025]
- Simpler entries: name, category, amount and date. Tapping one opens whatever
  it still needs, or its details when it's complete. [024]
- The app suggests the category you last used for a payee. Tap the orange circle
  to confirm it, or the entry to choose another. [024]
- Categories open in a card that slides up, with suggestions on top. [024]
- Savers take one line while they all match. Only one that differs gets its
  own row, under the balances. [024]
- The title of Reconcile says where you stand: "4 to sort", "$25.00 apart" or
  "Reconciled". "No gap between UP and YNAB" appears only with "Reconciled". [024]
- Friendlier labels, such as "These amounts don't match" and "In YNAB, but not
  in Up", and dates written as "Today" or "4 Jan". [024]
- Shared account: for a joint Up account, amounts are always entered in full
  and money in is never treated as a repayment. The app asks once when Up says
  the account is joint. [019]
- Moves to and from a Saver go to YNAB as transfers, with no category. Link
  each Saver to its YNAB account once, in Settings. [020]
- Money coming in can go to Ready to Assign. [021]
- A Savers section compares each Saver's balance in Up and in YNAB. [022]
- The app checks YNAB again just before sending, so two people can use it
  without entering things twice. It never repeats a send on its own, and says
  so when it can't know whether YNAB received one. [023]
- Corrections on purchases the app sent itself, such as a bill a partner
  repaid in full, now show under "Correct the amount" instead of "Sent to
  YNAB", and say what happened and what to change in YNAB.
- A payment to your partner now keeps the YNAB entry closest to its date,
  instead of losing it to a later purchase of the same amount at that shop.
- New users see a four-page welcome tour: who the app is for, what it
  does, and what you need (a free Up token and a YNAB account). [018, 018c]
- The Up token field and its link now say Up tokens are free. [018b]
- For App Review: typing the public review token in the Up token field
  shows built-in demo Up data, labelled "Demo Up data (review token)";
  YNAB stays real. [014]

## 1.0 (in App Review; TestFlight builds 1-4)

### Build 4
- An "Enter your half" repayment with no purchase selected can be tapped to
  choose the purchase yourself, or to say it is not a split. [015]
- A shared cost whose names agree and whose date is closer now wins over a
  direct match further away. [016]

### Build 3
- iOS names the app "Reconciler" everywhere, including the YNAB sign-in
  prompt. The Up token caption now says the app only reads from Up. [013]

### Build 2
- You stay signed in to YNAB: the app renews its access by itself. [009]
- When a partner repays the whole of a bill already in YNAB, one "Correct the
  amount" row sets the YNAB entry to 0.00. [010]
- Refresh failures and the YNAB sign-in prompt show on the main screen,
  whether or not results are on screen. [011, 011b]
- Links point to the renamed repository and website; memos say "Added by
  Reconciler for YNAB". [012]

### Build 1
- Sign in with YNAB instead of pasting a token. [005]
- Guided setup: check the Up token, then pick the YNAB plan and accounts from
  lists. [006]
- "Try with sample data" explores the whole app without an Up or YNAB
  account; nothing is sent. [007, 008]
- The start date is the 1st of the current month on every launch, shown on
  the main screen. [001, 001b, 001c, 003]
- About screen, privacy manifest, iPhone only. [004]
