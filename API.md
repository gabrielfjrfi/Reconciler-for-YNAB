# API contract

Everything the app sends and receives. Both APIs are called directly from the
device.

---

## Up Bank

Base `https://api.up.com.au/api/v1`, bearer token, JSON:API shaped.

### Fetching transactions

```
GET /transactions?page[size]=100&filter[since]=2026-09-01T00:00:00+10:00
GET /accounts/{accountId}/transactions?...        # when scoped to one account
```

`filter[since]` is a **full ISO-8601 timestamp with an offset**, not a date.
Derive the offset from the user's time zone *for that specific date* — Melbourne
is `+10:00` in winter and `+11:00` under daylight saving, and a hardcoded offset
silently gains or loses an hour of transactions at the boundary.

Percent-encode the parameters. The `+` in an offset must become `%2B` or the
API reads it as a space.

**Pagination:** follow `links.next` until it is null. Page size maxes at 100.
Accumulate across pages and **de-duplicate by `id`** — cursor pagination should
not repeat, but a HELD transaction settling mid-run can shift position.

`filter[until]`, `filter[status]`, `filter[category]` and `filter[tag]` exist
and are optional.

### Accounts

```
GET /accounts?page[size]=100
```

Each account has `attributes.displayName`, `accountType` (`TRANSACTIONAL`,
`SAVER` or `HOME_LOAN`), `ownershipType` (`INDIVIDUAL` or `JOINT`) and
`balance`. One token can list both a person's own accounts and the joint ones.

Interest shows up in the transactions of the Saver it was paid into, not in the
everyday account: `transactionType` is `"Interest"`, the amount is positive and
there is no `transferAccount`. To read it, scope the request to the Saver
(`GET /accounts/{saverId}/transactions`). The engine goes by `transactionType`,
never by the description (SPEC.md §12).

### Response shape

```jsonc
{
  "data": [{
    "type": "transactions",
    "id": "8f4e...",                          // UUID, always 36 chars
    "attributes": {
      "status": "SETTLED",                    // or "HELD"
      "description": "Merchant 12",           // the payee as Up sees it
      "rawText": "MERCHANT 12 AU",            // card-network string, nullable
      "message": null,
      "amount": {
        "currencyCode": "AUD",
        "value": "-41.50",
        "valueInBaseUnits": -4150             // cents — use this one
      },
      "foreignAmount": null,
      "cardPurchaseMethod": { "method": "CARD_ON_FILE", "cardNumberSuffix": "0000" },
      "settledAt": "2026-09-14T12:00:00+10:00", // null while HELD; unused
      "createdAt": "2026-09-14T09:00:00+10:00", // the matching date
      "transactionType": "Purchase",          // "Deposit", "Refund", "Pay Anyone",
                                              // "Payment", "BPAY Payment", or null
      "note": null,
      "performingCustomer": { "displayName": "..." }
    },
    "relationships": {
      "account":        { "data": { "type": "accounts",   "id": "..." } },
      "transferAccount":{ "data": null },
      "category":       { "data": { "type": "categories", "id": "restaurants-and-cafes" } },
      "parentCategory": { "data": { "type": "categories", "id": "good-life" } },
      "tags":           { "data": [] }
    }
  }],
  "links": { "prev": null, "next": "https://api.up.com.au/api/v1/transactions?page[after]=..." }
}
```

`category` and `parentCategory` data are **nullable** — plenty of transactions
are uncategorised. The ids are Up's public taxonomy, shared across all users.

`transferAccount` names the other Up account when the transaction is a transfer
between two of them, and is null otherwise. It is also set for money from an
account this token can't list, such as a partner's personal account.

`transactionType` is nullable; treat a missing value as ordinary.

Token format is `up:yeah:…`. `GET /util/ping` validates one cheaply.

---

## YNAB

Base `https://api.ynab.com/v1`, bearer token. **200 requests per hour per
token** — cache aggressively.

YNAB renamed every `budget_id` to `plan_id`; `/plans/` is current and
`/budgets/` still answers. Prefer `/plans/` and fall back on a 404.

### Fetching transactions

```
GET /plans/{planId}/accounts/{accountId}/transactions?since_date=2026-09-01
```

`since_date` is a plain date, inclusive, open-ended. `until_date` bounds the
other end. **This endpoint does not paginate** — one response is everything.

Do **not** send `last_knowledge_of_server` unless implementing delta sync: it
switches the endpoint to returning only what changed, which looks exactly like
an incomplete result.

**Pending transactions are excluded** from this endpoint. Irrelevant for a
hand-entered account, but worth knowing.

```jsonc
{ "data": { "transactions": [{
    "id": "...", "date": "2026-09-14",
    "amount": -41500,                          // MILLIUNITS: ÷10 for cents
    "memo": null,
    "cleared": "cleared",                      // "uncleared" | "cleared" | "reconciled"
    "approved": true,
    "account_id": "...", "account_name": "Up",
    "payee_id": "...", "payee_name": "Payee 07",
    "category_id": "...", "category_name": "Category 03",
    "transfer_account_id": null,
    "transfer_transaction_id": null,           // a transfer's entry in the other account
    "deleted": false,
    "subtransactions": []
  }], "server_knowledge": 1926 } }
```

### Categories, for the picker

```
GET /plans/{planId}/categories
```

Returns `data.category_groups`, each with nested `categories`. Filter out any
category where `internal`, `hidden` or `deleted` is true, and any deleted
group. A group's own `internal` and `hidden` don't decide: YNAB marks some of
people's own groups as internal (seen 2026-12-28), and they hold categories in
use. YNAB's own groups are left out by name when they are internal: "Internal
Master Category", "Credit Card Payments" and "Hidden Categories". A group with
no category left is dropped. "Inflow: Ready to Assign" is then
looked up by that exact name among the internal categories and kept apart: the
app offers it only for money coming in. Deleted categories appear only in
delta requests.

### What each category has left

```
GET /plans/{planId}/months/2026-09-01
```

The month is always given as its 1st. Returns `data.month.categories[]` with
`id`, `balance` (milliunits, negative when overspent), `deleted`,
`goal_under_funded` and `goal_snoozed_at`; drop the deleted ones. The app asks for
the month of today's date on the phone.

`goal_under_funded` (milliunits) is what the category's target still needs this
month, and `goal_snoozed_at` is set while the target is snoozed. Both can be null or
missing. A category is **underfunded** when `goal_under_funded` is above zero and
`goal_snoozed_at` is null. The app only looks at whether there is a snooze date,
never at its format. It colours the amount as YNAB does, by the first that applies:

| State | When | Colour |
|---|---|---|
| overspent | below zero | red |
| underfunded | the rule above, also at $0.00 | yellow |
| empty | $0.00 | grey |
| funded | otherwise | green |

YNAB also shows yellow for credit card overspending and for a scheduled transaction
that isn't covered. The app doesn't know about those.

`GET /categories` has a `balance` too, but for the current month **in UTC**: on
the 1st it is still last month's until late morning in Melbourne. So the app
doesn't use that one.

### Payees, for the type-ahead

```
GET /plans/{planId}/payees
```

Drop entries with `deleted: true` or a non-null `transfer_account_id`.

### Accounts, for the pickers, transfers and Saver balances

```
GET /plans/{planId}/accounts
```

Drop `closed` and `deleted` accounts. `transfer_payee_id` is the payee that
makes a transaction a transfer to that account. `on_budget` is false for a
tracking account; a transfer to one needs a category, so the app doesn't offer
those for Savers.

### Creating transactions

```
POST /plans/{planId}/transactions
```

Body `{ "transactions": [ … ] }` creates many in one request; `{ "transaction": … }`
creates one. Prefer the array — it is a single call against a tight rate limit.

```jsonc
{
  "account_id": "...",
  "date": "2026-09-14",          // Up's LOCAL createdAt date; future dates rejected
  "amount": -41500,              // cents × 10
  "payee_name": "Payee 07",      // max 200 chars; payee_id takes precedence if both
  "category_id": "...",
  "memo": "Pushed by mobile app",// max 500 chars
  "cleared": "cleared",
  "approved": true               // REQUIRED: omitted means unapproved
}
```

**A transfer** is created with `payee_id` set to the other account's
`transfer_payee_id`, and without `payee_name` or `category_id`. Send one side
only; YNAB creates the other, **always as uncleared**, whatever `cleared` was
sent. The answer's `data.transactions[].transfer_transaction_id` is that other
entry's id.

**A create is never repeated after a 5xx or a lost connection**, because YNAB
may already have saved it. The app reads the account's transactions again
before every send, which finds whatever arrived.

**`import_id` is deliberately omitted.** Consequences, both intended:

- Entries are true user-entered transactions, not imported ones.
- The typed payee is exactly what lands. Payee rename rules only fire when
  `import_id` is present.
- **YNAB provides no duplicate protection.** The app's own pushed-log and its
  check just before sending prevent second copies. See ARCHITECTURE.md.

If `import_id` is ever reintroduced: max 36 chars, unique per account, and an
Up transaction id is exactly 36 characters so it fits with nothing to spare.
YNAB would then also try to match each imported transaction to an existing
user-entered one with the same amount within **10** days — wider than the
default `tolerance` of 7.

Response `data.transaction_ids` lists what was created. With an array body,
`data.duplicate_import_ids` lists any skipped — always empty while `import_id`
is omitted.

`data.transaction_ids` repeats the id of a transfer: one transfer gives the same
id twice, and a purchase plus a transfer gives three ids, two of them different
(measured 2026-12-29). To check that everything was created, count the
different ids, not the length of the list.

### Clearing the other side of a transfer

```
PATCH /plans/{planId}/transactions
```

```jsonc
{ "transactions": [ { "id": "...", "cleared": "cleared" } ] }
```

The only change the app makes to an existing entry, and only to the other side
of a transfer it has just sent as cleared, if the person agreed. Fields left out
stay as they are: tried on 2026-12-29 on four transfers, where the side sent,
the amounts and both balances didn't change. Setting the same value twice is
harmless, so a 5xx is retried like a read.

### Other useful endpoints

| endpoint | use |
|---|---|
| `GET /user` | validate a token cheaply |
| `GET /plans` | list plans, to pick `planId` during setup |
| `GET /plans/{id}/accounts` | list accounts, to pick `accountId` |
| `PUT /plans/{id}/transactions/{txId}` | update one — for amount corrections |
| `PATCH /plans/{id}/transactions` | update many; see above for the one use |

---

## Errors worth handling distinctly

| status | meaning | response |
|---|---|---|
| 401, 403 | token invalid or revoked | send the user to settings; do not retry |
| 404 | wrong plan or account id | on `/plans/`, retry once against `/budgets/` |
| 429 | rate limited | honour `Retry-After`; otherwise exponential backoff |
| 5xx | transient | reads: retry with backoff, up to 5 attempts. Creates: never repeat. Clearing: like reads |

A 4xx other than 429 will not fix itself — fail loudly rather than retrying.

Never log a token, and never write one into an error message shown to the user.
