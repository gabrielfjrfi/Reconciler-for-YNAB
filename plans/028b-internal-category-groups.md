# 028b — The category card shows people's groups that YNAB marks as internal

028 fixed the wrong flag. YNAB's live answer on 2026-12-28 marks three of the
owner's own groups `internal: true`, with ordinary categories in them, and
`YNABClient.fetchCategories` drops every internal group. In
`TransactionKit/Sources/Networking/YNABClient.swift`, let each category's own
flags decide, and leave out YNAB's own groups by name when they are internal:
"Internal Master Category", "Credit Card Payments" and "Hidden Categories".
`API.md` says the same, and the `pickerFiltering` test's internal group becomes
"Credit Card Payments". The engine's passes don't change, and nothing is
written to YNAB. The coordinator implements it.

## Acceptance criteria
1. An internal group with ordinary categories is listed with them.
2. YNAB's three own groups are not listed, and Ready to Assign is still found.
3. Hidden, internal and deleted categories are not listed.
4. Run on the owner's plan, the app's own code returns every group in use.
