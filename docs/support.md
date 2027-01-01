---
title: Support · Reconciler for YNAB
permalink: /support
---

# Reconciler for YNAB Support

## Contact

For questions, problems or feedback, email
**[gabrielfjrfi@gmail.com](mailto:gabrielfjrfi@gmail.com?subject=Reconciler%20for%20YNAB%20support)**.
Please include your iPhone model, your iOS version and the app version
(Settings > About Reconciler). Never send your Up token, your YNAB password or
screenshots that show them.

You can also report a problem on
[GitHub Issues](https://github.com/gabrielfjrfi/Reconciler-for-YNAB/issues)
if you have a GitHub account.

## Common questions

**What do I need to use the app?**
An Up account (Up is an Australian bank) and a YNAB account. Both are your own
accounts; the app does not sell or provide either. To look around first, tap
"Try with sample data" on the Welcome screen. It uses built-in example data and
never contacts any service.

**What is the Up personal access token and does it cost anything?**
It is a free credential that Up gives its customers so they can access their
own transaction data. Create one at
[api.up.com.au](https://api.up.com.au/getting_started) and paste it into the
app. It is stored only in your iPhone's Keychain. Reconciler only reads from Up.

**How do I sign in to YNAB?**
Tap Sign in with YNAB. You sign in on YNAB's own website and approve access.
The app never sees your YNAB password. You stay signed in until you sign out.

**What does the app change in YNAB?**
It adds the new transactions you review and confirm. When you send a transfer
to or from a savings account, YNAB creates the entry in that other account
itself and leaves it uncleared. If you agree, the app marks that one entry as
cleared right after sending. The app asks once, and you can change your answer
in Settings > Advanced. It changes nothing else about that entry, and it never
edits, flags or deletes any other existing transaction.

**Can it enter the interest Up pays into my Savers?**
Yes, if you turn it on. Link each Saver to its YNAB account first. The app then
asks once whether to read those YNAB accounts, so that it doesn't enter interest
you have already recorded. Interest that is missing appears as one line on the
main screen; tap it to check or change each Saver's category. Each amount is
entered in the Saver's own YNAB account, and only after you review and confirm
it. You can turn this on or off in Settings > Advanced.

**How do I remove my data?**
In the app, open Settings and tap Sign out next to YNAB, clear the Up token,
and tap Clear pushed log. Deleting the app removes everything it stored. You
can also revoke access in YNAB (Account Settings > Developer Settings) and in
Up by generating a new personal access token. See the
[privacy policy](privacy) for details.

**Does the app cost anything?**
No. Reconciler is free and has no in-app purchases.

---

Reconciler is an independent app and is not affiliated with, sponsored by or
endorsed by YNAB (You Need A Budget) or Up. YNAB and Up are trademarks of their
respective owners. [Home](./) · [Privacy policy](privacy)
