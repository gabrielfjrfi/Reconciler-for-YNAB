# 028 — The category card shows every category in use

The category card left out whole groups whose categories are in use in YNAB.
`YNABClient.fetchCategories` drops a group when YNAB marks the group itself as
hidden, whatever the categories in it say. A group can be in that state when
its original categories were hidden and new ones were added later. In
`TransactionKit/Sources/Networking/YNABClient.swift`, stop reading the group's
`hidden` flag: each category's own flag decides, and a group with no visible
category is still left out. `API.md` says the same. The engine's passes don't
change, and nothing is written to YNAB. Asked for by the owner on 2026-12-28;
the coordinator implements it.

## Acceptance criteria
1. A hidden group with one hidden and one visible category is listed with only
   the visible one.
2. A hidden group whose categories are all hidden is not listed.
3. Internal and deleted groups are still not listed, and Ready to Assign is
   still found.
4. On the owner's phone, after a refresh, the missing groups appear.
