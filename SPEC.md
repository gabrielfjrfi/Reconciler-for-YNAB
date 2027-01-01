# Reconciliation specification

How an Up Bank account is reconciled against a hand-maintained YNAB account.
Language-agnostic: implement from this document, not by transliterating the
Python reference.

Two fixture pairs and their expected output accompany this spec. **A correct
implementation reproduces `expected.json` and `edge_expected.json` exactly.**

---

## 1. Money and dates

**Money is integer cents everywhere. Never use a floating-point type.**

- Up reports cents directly in `amount.valueInBaseUnits`.
- YNAB reports *milliunits*: divide by 10 for cents. All YNAB amounts should
  divide evenly; if one does not, round to nearest and log a warning rather
  than silently truncating.
- Negative is money out, on both sides. The conventions already agree.

**Dates are Up's local calendar day.** `createdAt` carries an explicit UTC
offset (`2026-09-14T21:30:00+10:00`). Take the calendar date *in that offset*,
not after converting to UTC — otherwise a late-evening purchase lands on the
following day and stops matching.

YNAB's `date` is already a plain calendar date.

Up's `settledAt` is never used for matching.

---

## 2. Inputs and filtering

**Up:** every transaction in the response, including `status: "HELD"`
(pending). Held transactions are real and participate in every pass.

**YNAB:** every transaction except `deleted: true`. Split parents match on
their own total; their subtransactions are ignored, because the bank only ever
saw the parent. A transaction with a `transfer_account_id` is kept — a transfer
out of the Up account is still a real Up transaction.

**Partners** is a list of Up display names belonging to people who repay you
for shared costs (for example `$partner_handle`). An inflow counts as a
possible repayment only if its description contains one of these, case
insensitively. If the list is empty, every inflow qualifies — which is
permissive and degrades accuracy; warn the user.

**Shared account** (`sharedAccount`, default off) is for a joint Up account,
where everyone's money and spending are in one place and nobody repays
anybody. It overrides the partner rule: `partners` and the user's split
decisions are ignored, there is no empty-list warning, and the passes that
look for a repayment are skipped (§3).

**Transfers.** Up names the other account of a transfer between two Up
accounts in `relationships.transferAccount`. `transferLinks` maps such an
account, normally a Saver, to the YNAB account that holds its money. An Up
transaction whose `transferAccount` is in the map is a **linked move**. Having
a `transferAccount` is not enough by itself: money arriving from someone's
personal Up account has one too, and it is income.

**Sent transactions** (`sentIDs`, default empty) are the Up transactions known
to have been entered in YNAB by the app. They only break ties: at the same date
gap, a sent transaction goes first in passes 1t, 1a, 1p and 1b. Being sent never
makes or rejects a pair, and doesn't change the order of the stages.

---

## 3. Passes, in order

Each pass consumes transactions from the pool and hands the remainder on.
**The order is load-bearing.** Running the passes in a different order produces
different, wrong answers — see §8.

| # | Pass | Consumes |
|---|------|----------|
| 1t | Transfers to and from linked Savers | one Up + one YNAB |
| 1a/1s/1p | Direct match or shared cost, names agree, or payment to a partner; closest date first | one Up + one YNAB, or two Up + one YNAB |
| 1h | Held-amount corrections | one Up + one YNAB |
| 1b | Direct match, amount only | one Up + one YNAB |
| 2 | Merchant reversals | two Up |
| 3 | Shared costs already in YNAB | two Up + one YNAB |
| 4 | Shared cost shortlists | claims two Up (reversible by the user) |
| 4f | Repaid half of a bill entered at full price | one Up (plus a pass 1 pair) |
| 5 | Full repayments, partners only | two Up |
| 4r | Full repayment of a bill entered at full price | one Up (plus a pass 1 pair) |
| 6 | Amount corrections | one Up + one YNAB |

Everything left over is a genuine gap.

With `sharedAccount` on, 1s, 1p, 3, 4, 4f, 5 and 4r are skipped and everything
passes through them. 1t, 1a, 1h, 1b, 2 and 6 are unchanged. A payment to a
listed partner can still match in 1a or 1b. Saver interest is matched
separately, outside the passes (§12).

### Pass 1t — Transfers to and from linked Savers

Pair a linked move (§2) with a YNAB transaction where:

- the signed amounts are identical, and
- `|up.date − ynab.date| ≤ tolerance`, and
- the YNAB transaction's `transfer_account_id` is the account the Saver is
  linked to.

Rank by date gap, sent first (`sentIDs`, §2), Up date, Up id, YNAB id; claim
one-to-one. The output is a direct match.

Linked moves and YNAB transfers to any linked account that are still unmatched
are then **held back** from every pass up to 4r. Pass 6 sees them again, but
pairs a linked move only with a transfer to the same account, and an ordinary
Up transaction only with an ordinary YNAB row. A linked move left over is
entered in YNAB as a transfer.

With no links nothing is held back and this pass does nothing.

**Unlinked Savers** (`unlinkedSavers`) are the owner's Savers with no link yet.
A move to or from one can match a YNAB row on amount in pass 1 and be corrected
in pass 6, but it is never a bill or a repayment: 1s, 2, 3, 4, 4f, 5 and 4r
don't see it. Otherwise 150.00 back from one Saver reads as half of 300.00
moved to another.

### Pass 1 — Direct match

Pair an Up transaction with a YNAB transaction where:

- the **signed amounts are identical**, to the cent, and
- `|up.date − ynab.date| ≤ tolerance` days (default 7).

Pass 1 runs in stages, and payee text decides only **which stage** a pair
is tried in — it never rejects a pair, and amount and date rules are
identical in every stage:

1. **1a/1s/1p**, one claiming stage. Every 1a candidate (a pair whose Up
   description and YNAB payee *look alike*, below), every 1s candidate
   (a pass 3 triple whose purchase description and YNAB payee look alike)
   and every 1p candidate (a pair whose Up side is a payment to a partner,
   see "Pass 1p") is generated from the same pool and claimed together,
   greedily and one-to-one across all Up and YNAB ids, in order of:
   1. ascending date gap (1a, 1p: `|up.date − ynab.date|`; 1s:
      `|purchase.date − ynab.date|`)
   2. at equal gap, 1a, then 1s, then 1p: a name match wins a tie
   3. then each kind's own tie-breaks (1a, 1p: sent first, Up date, Up id —
      below; 1s: evenness, YNAB id, purchase id, deposit id — as pass 3).
2. **1h** runs on what is left (see its own section).
3. **1b** claims whatever is left on amount and date alone.

Without this, a YNAB row holding your half of one bill is taken by an
unrelated purchase of the same amount — a −12.00 coffee claiming the −12.00
row that is really your half of a −24.00 snack bar — and both shared costs are
stranded (§8).

**Names look alike** when, after folding case and accents, removing
apostrophes, dropping a card-processor prefix (`SQ *`, `SP `, `PAYPAL *`,
`ZLR*` and similar) and a leading `the`, and splitting on anything that is not
a letter or digit:

- the first words are equal and at least three letters long, or
- with spaces removed, the shorter name (at least four characters) is
  contained in the longer.

`Market Lane` ≈ `Market Lane Coffee`; `SQ *COFFEE WEEKEND P,Melbourne` ≈
`Coffee Weekend`; `SQ *COFFEE WEEKEND` ≉ `Diggy Doos Coffee`. Payees typed
differently from the bank (`CommBank Savings` → `The Gladstone`) still match
in 1b. The anonymised fixtures never have agreeing names, so 1a and 1s find
nothing there and the fixture results are unchanged.

### Pass 1p — Payments to a partner

When you pay a partner for something they bought, the YNAB payee is usually
the shop, so the names can never agree. A direct match pair is a 1p candidate
when the Up transaction is an outflow whose description contains a listed
partner. **An empty partner list gives no 1p candidates**, unlike the inflow
rule in §2.

Being a partner is weaker evidence than a name, so when a 1p candidate's turn
comes it is skipped if a rival explains the row at least as closely: an
unclaimed Up transaction, not a partner's, whose date gap to the YNAB row is
no larger and whose amount, or held amount as in 1h, equals the row's. A
skipped payment can still match in 1b.

### Pass 1h — Held-amount corrections

A YNAB row entered while a transaction was pending, after which the hold
settled for a different amount (a tip, a fuel pre-authorisation, a hotel
deposit). Up keeps the original amount in `holdInfo.amount` on the settled
transaction.

- the Up transaction is settled, its held amount differs from its amount, and
- `ynab.cents == held amount` exactly, and
- `|up.date − ynab.date| ≤ tolerance`.

Rank by date gap, YNAB id, Up id; one-to-one. Output is an amount correction
(`up.cents − ynab.cents`), whatever the size of the difference.

### Pass 1s — Shared costs already in YNAB, names agree

Pass 3, restricted to triples whose purchase description and YNAB payee look
alike. Claimed together with 1a, closest date first, before 1h and 1b, for
the reasons given above and in §8 ("Closest date before kind").

Matching is **one-to-one**. A set difference is wrong here: identical amounts
recur, so each transaction may be consumed by at most one partner.

Generate every candidate pair satisfying the two conditions, then claim them
greedily in order of:

1. ascending date gap (same-day pairs first)
2. Up transactions in `sentIDs` (§2) before the others
3. ascending Up date
4. ascending Up id

Skip a candidate if either side is already claimed. The last two keys exist
only to make runs reproducible.

### Pass 2 — Merchant reversals

An Up purchase cancelled by an equal and opposite Up credit **from the same
merchant** — a refund. Nets to zero, so there is nothing to enter in YNAB.

Conditions:

- `credit.cents == −purchase.cents`
- `|credit.date − purchase.date| ≤ reimbursementWindow` days (default 14)
- descriptions are equal, case insensitively
- if both sides have a category, the category **and** parent category must match

Claim greedily by ascending date gap, then purchase id, then credit id.
One-to-one.

### Pass 3 — Shared costs already in YNAB

You paid a whole bill, someone repaid their share, and YNAB holds only your net
share. Up shows two transactions where YNAB shows one, so no single amount
matches.

For each **unmatched YNAB outflow** `y`, find an Up purchase `p` and an Up
inflow `d` where:

- `p.cents < y.cents` (both negative, so the bill exceeds your share)
- `|p.date − y.date| ≤ tolerance`
- `p.cents + d.cents == y.cents` **exactly**
- `|d.date − p.date| ≤ reimbursementWindow`

Rank candidate triples by:

1. ascending `|p.date − y.date|`
2. ascending `|d.cents − |p.cents| / 2|` — nearer an even split first
3. YNAB id, purchase id, deposit id

Claim greedily, one-to-one across all three transactions.

### Pass 4 — Shared cost shortlists

The same shape, but nothing was ever entered in YNAB. Both Up transactions are
unmatched, so passes 1–3 all miss it. Left alone, the report would ask the user
to enter the full bill *and* the repayment as two rows — two entries they would
never make. What they want is one entry for their share.

This pass does **not** consume anything outright. It produces, for each
qualifying repayment, a **ranked shortlist** of purchases it might belong to,
with at most one pre-selected. The user can re-pair or reject any of them, so
the result must remain revisable. See §4 for scoring and §5 for pre-selection.

Candidate repayments are Up inflows that:

- match the partner list (§2), **and**
- do **not** have `transactionType == "Refund"`

Candidate purchases are Up outflows where:

- `−2 ≤ (deposit.date − purchase.date) ≤ settleWindow` days (default 30) — a
  repayment follows the purchase, allowing a couple of days for someone who
  pays up front
- the descriptions differ, case insensitively — identical descriptions on both
  sides mean a reversal, not a split
- `purchase.cents + deposit.cents < 0` — your share must be positive
- the pair scores at or above `scoreFloor` (default 25)

Keep the top `shortlistSize` (default 5) candidates per repayment.

### Pass 4f — Repaid half of a bill entered at full price

A partner repaid half of a bill that YNAB already holds at the full amount, so
pass 1 consumed the bill and the repayment has nothing to pair with. The YNAB
row should be corrected to your half.

Candidate repayments are partner inflows (§2), not `Refund`, without a user
decision, that either got no shortlist in pass 4 or whose shortlist has
nothing selected and is not tied. A convincing unentered bill therefore keeps
priority. Candidate bills are the Up outflows of pass 1 pairs where:

- `|total − 2 × deposit.cents| ≤ 1` — exactly half, as band A
- `−2 ≤ (deposit.date − purchase.date) ≤ settleWindow`
- descriptions differ, case insensitively

Rank by ascending `|offset|`, purchase date, purchase id, deposit id; claim
one-to-one. Each claim becomes an amount correction on the pair's YNAB row:
`ynab_cents` the full price, `up_cents` your share (`purchase + deposit`),
`delta_cents` the deposit, and the deposit id recorded as the repayment. The
deposit leaves its shortlist, if it had one.

### Pass 5 — Full repayments

As pass 2, but the credit comes from someone else rather than the merchant.
Identical conditions **except** that descriptions need not match, and the
credit must match the partner list (§2). Categories still must agree, where
both are set. Without the partner rule, a Saver transfer or a stranger's
payment that happens to equal a purchase cancels it, and because the pair nets
to zero the balance identity cannot notice.

This runs *after* pass 4 because a repayment that is exactly half of one bill
can also be equal and opposite to another — see §8.

### Pass 4r — Full repayment of a bill entered at full price

A partner repaid the whole of a bill that YNAB already holds at the full
amount, so pass 1 consumed the bill and pass 5 never saw it. The YNAB row
should be corrected to 0.00 (or deleted). It runs after pass 5 and before
pass 6, and takes only what pass 5 leaves; the name is kept although it runs
after 5, as 4f's is.

Candidate repayments are the Up transactions left after pass 5 that are
partner inflows (§2), not `Refund`, without a user decision, and that either
got no shortlist in pass 4 or whose shortlist has nothing selected and is not
tied. Candidate bills are the Up outflows of pass 1 pairs not already used by
pass 4f, where:

- `deposit.cents == −purchase.cents` exactly
- `|deposit.date − purchase.date| ≤ reimbursementWindow` (default 14)
- descriptions differ, case insensitively
- categories agree, where both are set (as pass 5)

Rank by ascending absolute date gap, purchase id, deposit id; claim
one-to-one. Each claim becomes an amount correction on the pair's YNAB row:
`ynab_cents` the full price, `up_cents` 0, `delta_cents` the deposit, and the
deposit id recorded as the repayment. The deposit leaves its shortlist, if it
had one, and is not offered to pass 6.

### Pass 6 — Amount corrections

A YNAB row and an Up transaction of nearly the same amount: a mistyped figure.

- same direction (both outflows, or both inflows)
- `0 < |up.cents − ynab.cents| ≤ amendTolerance` cents (default 100)
- `|up.date − ynab.date| ≤ amendDays` days (default 3)

Rank by ascending `|delta|`, then ascending date gap, then YNAB id, then Up id.
A 4c difference two days apart is a likelier typo than a 90c difference on the
same day. Claim greedily, one-to-one.

---

## 4. Scoring a shared-cost candidate

Let `total = |purchase.cents|`, `theirs = deposit.cents`,
`yours = total − theirs`. Reject outright if `yours ≤ 0`.

Let `offset = deposit.date − purchase.date` in days, and
`nearness = max(0, 1 − max(offset, 0) / settleWindow)`.

Two transactions have the **same category** when both have a non-empty category
id, the ids are equal, and the parent category ids are equal. Two uncategorised
transactions agreeing counts for nothing.

### Band A — exactly half

If `|total − 2 × theirs| ≤ 1` cent:

```
score = 90 + round(4 × nearness)
if same category: score += 6
score = min(score, 100)
```

Reasons: `"exactly half"`, plus `"same category"` when it applied.

Halving a bill is the one pattern distinctive enough to stand alone, so it
occupies its own band and **nothing else can reach it**.

### Band B — everything else, capped at 85

Start at 0 and accumulate:

| condition | points | reason string |
|---|---|---|
| same category | +40 | `same category` |
| same category id but different parent | +26 | `same category, different parent` |
| `\|total − 3 × theirs\| ≤ 1` | +22 | `exactly a third` |
| `\|total − 4 × theirs\| ≤ 1` | +12 | `exactly a quarter` |
| `\|2 × total − 3 × theirs\| ≤ 1` | +12 | `exactly two thirds` |
| `yours % 100 == 0` | +10 | `leaves a round N.NN` |
| `theirs % 100 == 0` | +5 | `round repayment` |
| — | `+ round(8 × nearness)` | — |
| `theirs / total > 0.8` or `< 0.1` | −12 | `lopsided share` |

The first two rows are mutually exclusive. The three fraction rows are checked
in the order third → quarter → two-thirds and **only the first match applies**.

Final score is clamped to `0 … 85`.

Reason strings are asserted in the expected output, so match them exactly. The
round-share reason formats the amount with two decimals and a thousands
separator, e.g. `leaves a round 1,234.50`.

---

## 5. Pre-selection and ties

Scores rank a shortlist; they do **not** decide whether to pre-select. Bands of
evidence do, because points are the wrong instrument: an uncategorised bill
split exactly in half scores 93, below three same-category near-misses at 95+,
yet it is the one you can trust.

Assign each candidate an **evidence band**:

| band | condition |
|---|---|
| 0 | exactly half **and** same category |
| 1 | exactly half |
| 2 | same category **and** any `exactly …` fraction |
| 3 | same category **and** a round remaining share |
| none | anything else — never pre-selected |

For each repayment, let `best` be the lowest band present among its candidates,
and `contenders` be every candidate in that band.

- Exactly one contender → it is **eligible** for pre-selection.
- More than one → all contenders are flagged `joint_best`, the block is marked
  `tied`, and **nothing is pre-selected**. Their order among themselves carries
  no meaning.
- No candidate has a band → nothing is pre-selected.

Then assign claims **globally across all repayments**, so two of them can never
pre-select the same purchase. Order eligible blocks by ascending band, then
descending score, then deposit id; claim each one's purchase if still free,
otherwise leave that block unassigned.

The shortlist itself is always sorted by descending score, then ascending
purchase date, then purchase id.

---

## 6. Output

Four actionable groups, all resolved in YNAB:

| group | contents | balance effect per row |
|---|---|---|
| **Enter in YNAB** | unmatched Up transactions not represented by a shortlist | its own amount |
| **Enter your half** | one row per shortlist; if a purchase is selected, your share | `purchase + deposit`, or the deposit's own amount when unassigned |
| **These amounts don't match** | pass 1h, 4f, 4r and 6 pairs | `up.cents − ynab.cents` (4f and 4r: the repayment) |
| **In YNAB, but not in Up** | unmatched YNAB rows | `−ynab.cents`, assuming deletion |

A repayment with a shortlist is represented **only** by its shortlist row, never
also in "Enter in YNAB", or the same transaction appears twice.

Reconciled groups (matched, reversals, shared costs already entered, full
repayments) are shown as an audit trail with no action.

## 7. The balance identity

```
upTotal   = sum of every Up transaction in the period
ynabTotal = sum of every YNAB transaction in the period
gap       = upTotal − ynabTotal
```

**The balance effects of all four action groups sum to exactly `gap`.** Assert
this after reconciling; a mismatch means a transaction was consumed twice or
lost. `expected.json` records it as `identity_holds`.

Because grouping is delta-neutral — one row of −30.59 moves the balance exactly
as far as −61.18 and +30.59 separately — the user re-pairing a shortlist can
never change the totals, only the wording of an instruction. Preserve this
property: it is what makes the picker safe.

**Know what this check cannot catch.** A wrongly matched pair that nets to zero
(passes 2 and 5) removes both transactions and the arithmetic still balances.
The identity catches double-counting, never wrongful cancellation.

---

## 8. Ordering traps

Real bugs, each fixed by the ordering in §3. A port that reorders the passes
will reintroduce them, and both fixtures cover them.

**Reversals before shortlists.** An $11.17 grocery repayment once cancelled an
unrelated $11.17 cafe bill purely on equal-and-opposite amounts, swallowing
both. The cafe bill was then unavailable to the $5.58 repayment that genuinely
belonged to it. Requiring the categories to agree fixes it — and because the
pair nets to zero, the balance identity stayed green throughout and gave no
hint anything was wrong.

**Shortlists before full repayments.** A $103.99 refund sat beside a $149.99
charge at the same merchant. With pass 5 running first — or with refunds
allowed into pass 4 — the refund claimed the larger charge on the strength of a
round $46.00 remainder, and the true cancellation never happened. Excluding
`Refund` transaction types and same-merchant pairs from pass 4, and running
pass 5 after it, fixes it.

**Full repayments before entered bills.** A partner repayment equal to a bill
can belong to an unentered bill (pass 5) or to one YNAB already holds at the
full price (pass 4r). Pass 4r runs after pass 5 because the unentered bill is
the likelier owner. Before this rule, a full repayment of an entered bill was
left over and shown as "Enter in YNAB".

---

**Names before amounts.** A −12.00 coffee was paired with a −12.00 YNAB row
that was really your half of a −24.00 snack bar, two days earlier on amount
alone. The coffee's own half (−6.00) was left as "check this yourself" and both
repayments were offered to unrelated bills. Running agreeing-name matches and
agreeing-name shared costs before amount-only matches fixes it (pass 1).

**Closest date before kind.** Two bills at the same merchant a week apart,
both split with a partner: −25.00 with a +12.50 repayment the same day, and
−50.00 a week later with a +25.00 repayment two days after it. YNAB held your
halves, −12.50 and −25.00, each dated on its bill. When agreeing-name direct
matches ran before agreeing-name shared costs, the first −25.00 bill took the
second −25.00 row (names agree, same amount, 7 days apart). The −12.50 row
was left as "check this yourself", the first repayment then asked to "correct"
the stolen row to −12.50, and the second bill went to a shortlist. Claiming
1a and 1s together by date gap gives two same-day shared costs (pass 1).

**Payments to a partner against names.** You paid a partner −4.80 for bread,
and YNAB held it the same day under the bakery's name. Six days later you
bought something for −4.80 at that bakery yourself. The names agreed, so the
later purchase took the row in 1a, and the payment to the partner was shown as
"Enter in YNAB" instead of the purchase. Both are −4.80, so the balance
identity gave no hint. Letting payments to a partner compete on date in the
same stage (1p) fixes it. Ranking them there without the rival check would
bring back the opposite error: a payment four days away taking a row that a
same-day purchase matches on amount in 1b.

**Full repayments on a joint account.** A contribution of 80.00 to a joint
account sat beside an 80.00 purchase. Pass 5 cancelled one against the other,
so both disappeared, and the balance identity stayed green. An empty partner
list makes it worse, because then every inflow counts as a repayment. With
`sharedAccount` on, the pass does not run.

**Transfers on amount alone.** A move of 300.00 to a Saver had been entered in
YNAB as spending. Matching it on amount and date hid the wrong entry, and the
Saver's YNAB account drifted from its real balance. Pass 1t needs the row to be
a transfer to that same account, so the wrong entry shows under "Check these
yourself" and the transfer under "Enter in YNAB". Both need attention.

**Two equal purchases, one of them sent.** Two coffees of −5.00 at the same
cafe on the same day, and the app entered one of them in YNAB. Nothing in the
entry says which, so the Up id decided. When the other coffee's id sorted first,
it took the entry: it left the list although nobody had entered it, and the one
sent looked as if it still had to be entered. The amounts are equal, so the
balance identity gave no hint. Putting `sentIDs` first at the same date gap
fixes it (passes 1t and 1). They don't go before a closer date: a coffee sent
two days earlier has its own entry.

## 9. Defaults learned from history

Two conveniences mined from already-reconciled pairs (pass 1 and pass 3
results). Both are suggestions and must remain editable.

**Payee renames.** Where a YNAB payee name differs from the Up description,
record the mapping; the most frequent target wins. These are reliable —
`Merchant 12` consistently becomes `Payee 07`.

**Category defaults.** Map an Up description to a YNAB category id, but only
where that description has appeared under **exactly one** category. Ambiguous
merchants get no default.

**Do not use Up's own category to predict a YNAB category.** It is a poor
predictor: `restaurants-and-cafes` alone lands in four different YNAB
categories in the fixture.

---

## 10. Parameters

| name | default | used by |
|---|---|---|
| `tolerance` | 7 days | passes 1t, 1, 3 |
| `reimbursementWindow` | 14 days | passes 2, 3, 5 |
| `settleWindow` | 30 days | pass 4 |
| `amendTolerance` | 100 cents | pass 6 |
| `amendDays` | 3 days | pass 6 |
| `scoreFloor` | 25 | pass 4 |
| `shortlistSize` | 5 | pass 4 |
| `partners` | — | passes 1p, 4, 4f, 5, 4r |
| `heldStatus` | `cleared` | output only |
| `sharedAccount` | off | skips passes 1s, 1p, 3, 4, 4f, 5, 4r |
| `transferLinks` | empty | passes 1t, 6 |
| `unlinkedSavers` | empty | kept out of passes 1s to 4r, except 1a, 1h, 1b |
| `sentIDs` | empty | tie-break in passes 1t, 1a, 1p, 1b |

---

## 11. Verifying a port

Load each fixture pair, reconcile with the parameters in the expected file's
`parameters` block, and assert the result matches **exactly**: every
classification, every pairing by id, every score, every reason string, every
candidate's position in its shortlist, and every total.

`Fixtures/up.json` + `ynab.json` — 182 Up and 79 YNAB transactions of real
shape, anonymised. Covers direct matching at scale, one-to-one claiming with
duplicate amounts, reversals, shared costs both entered and not, odd-cent
splits, and pre-selection across all four bands.

`Fixtures/edge_up.json` + `edge_ynab.json` — 21 Up and 7 YNAB synthetic
transactions covering what the real data never reaches: an amount correction, an
unexplained YNAB row, a tied shortlist with nothing pre-selected, a repayment
nothing fits, a merchant refund competing against a larger same-merchant charge,
a pending transaction, and a cost fully repaid.

Between them every branch in §3 to §5 is exercised.

---

## 12. Saver interest

Interest is paid into a Saver, so it isn't among the transactions of the
account being reconciled. It is matched on its own, after the passes and
independently of them: it never enters a pass, the output of §6 or the
balance identity of §7.

**Interest** is an Up transaction on a linked Saver's own account with
`transactionType == "Interest"`, no `transferAccount`, a positive amount and
status `SETTLED`. Nothing else on a Saver is used: a move to or from it is
already handled in pass 1t, and reading it again from the other side would
count it twice.

For each YNAB account, take the interest of every Saver linked to it and the
account's own entries, from `tolerance` days before the period on. An entry can
match when it is money in, not deleted and not a transfer. Payee and category
don't matter, because people enter interest under any name.

1. **Match:** the same amount and `|up.date − ynab.date| ≤ tolerance`. Rank by
   date gap, sent first (`sentIDs`), Up date, Up id, YNAB id; one-to-one.
2. **Correction:** on what is left, `0 < |up.cents − ynab.cents| ≤
   amendTolerance` and a date gap of at most `amendDays`. Rank by difference,
   date gap, YNAB id, Up id; one-to-one.
3. **Missing:** the rest of the interest. It is entered in the Saver's YNAB
   account as money in.

Entries left over are not reported.
