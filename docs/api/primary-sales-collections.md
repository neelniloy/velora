# Primary Sales and Collections

> **Status:** implemented (local only; not deployed yet) · Features: F-16, F-17, F-18 · Module: `ledger`
> Primary sales = goods the company supplies to a distributor. Collection = money the distributor pays the company. They're tracked **separately** from each other and from invoices.

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/primary-sales` | `primary_sales.view` | List in scope. Filters: `distributorId`, `soId`, `zoneId`, `from`, `to` (inclusive `YYYY-MM-DD`), `status` (`active` \| `void`), `page`, `limit` |
| GET | `/primary-sales/stats` | `primary_sales.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, active, voided, amount, distributors, previous }`. `amount` sums the active entries; `distributors` counts those with an active entry |
| POST | `/primary-sales` | `primary_sales.create` | Record (201) |
| POST | `/primary-sales/:id/void` | `primary_sales.void` | `{ "reason": "Duplicate entry" }` (200) |
| GET | `/collections` | `collections.view` | Same filters |
| GET | `/collections/stats` | `collections.view` | Same as `/primary-sales/stats`, for collections |
| POST | `/collections` | `collections.create` | Record (201) |
| POST | `/collections/:id/void` | `collections.void` | `{ "reason": "..." }` (200) |

The outstanding balance (F-18) is in `GET /distributors/:id/summary` → `outstanding` ([territory.md](territory.md#distributors)).

```json
// POST /primary-sales
{ "distributorId": "uuid", "soId": "uuid", "saleDate": "2026-12-10",
  "amount": "250000.00", "reference": "CH-5531", "note": "December stock" }
```
```json
// POST /collections
{ "distributorId": "uuid", "soId": "uuid", "collectionDate": "2026-12-10",
  "amount": "100000.00", "method": "bank", "reference": "TRX-9921", "note": "" }
```
- `amount`: a decimal **string**, above 0, at most 12 digits and 2 decimals.
- `saleDate` / `collectionDate`: a Dhaka business date, not after today.
- `method`: `cash | bank | mobile_banking | cheque | other`
- `reference` (≤ 100) and `note` (≤ 500) are optional and trimmed.
- `soId` is **optional** and decides whose target gets the credit (BR-5.2). The SO must have served the distributor **on the record's date**. If omitted: the one SO who did is set; with none the record has no SO (`so: null`); with several, `SO_REQUIRED` (422).
- Records are never edited; void and re-enter. Recording and voiding are audited.

Record object:
```json
{ "id": "uuid", "distributor": { "id": "uuid", "name": "ABC Traders" },
  "so": { "id": "uuid", "name": "Rahim Uddin" }, "saleDate": "2026-12-10",
  "amount": "250000.00", "reference": "CH-5531", "note": "December stock",
  "status": "active", "voidReason": null, "recordedBy": { "id": "uuid", "name": "Admin" },
  "createdAt": "2026-12-10T06:00:00.000Z" }
```
A collection has `collectionDate` and `method` in place of `saleDate`.

**Who sees what:** Admins all. Anyone else: records credited to someone in their subtree, plus all records of a distributor an SO in their subtree serves now (so an SO sees the history from before they took the distributor over). Out of scope is 404.

| Error | Status | When |
|---|---|---|
| `SO_REQUIRED` | 422 | No `soId` and several SOs served the distributor on that date |
| `DISTRIBUTOR_NOT_ASSIGNED` | 422 | The `soId` given didn't serve the distributor on that date |
| `NOT_FOUND` | 404 | Unknown or out-of-scope distributor or record |
| `CONFLICT` | 409 | Voiding a record that's already void |

## App implementation

- **SO:** read-only lists for their distributor: `GET /primary-sales?distributorId=<mine>&from=<month start>&to=<today>`, and the same for collections. Month totals are on the dashboard.
- **Recorders** (`*.create`): a form with distributor picker, then SO picker (auto-selected when only one), date (default today), amount, reference and note.
- **Void** is shown only with `*.void`, and needs a confirmation plus a reason.
