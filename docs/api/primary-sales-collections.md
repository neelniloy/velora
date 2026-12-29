# Primary Sales and Collections

> **Status:** implemented (live in production, product lines and stock included) · Features: F-16, F-17, F-18, F-52 · Module: `ledger`
> Primary sales = goods the company supplies to a distributor. Collection = money the distributor pays the company. They're tracked **separately** from each other and from invoices.

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/primary-sales` | `primary_sales.view` | List in scope. Filters: `distributorId`, `soId`, `zoneId`, `from`, `to` (inclusive `YYYY-MM-DD`), `status` (`active` \| `void`), `page`, `limit` |
| GET | `/primary-sales/stats` | `primary_sales.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, active, voided, amount, distributors, previous }`. `amount` sums the active entries; `distributors` counts those with an active entry |
| POST | `/primary-sales` | `primary_sales.create` | Record (201). Moves the goods from company stock to the distributor's ([stock.md](stock.md)) |
| POST | `/primary-sales/:id/void` | `primary_sales.void` | `{ "reason": "Duplicate entry" }` (200). Moves the goods back |
| GET | `/collections` | `collections.view` | Same filters |
| GET | `/collections/stats` | `collections.view` | Same as `/primary-sales/stats`, for collections |
| POST | `/collections` | `collections.create` | Record (201) |
| POST | `/collections/:id/void` | `collections.void` | `{ "reason": "..." }` (200) |

The outstanding balance (F-18) is in `GET /distributors/:id/summary` → `outstanding` ([territory.md](territory.md#distributors)).

```json
// POST /primary-sales
{ "distributorId": "uuid", "soId": "uuid", "saleDate": "2026-12-10",
  "items": [ { "productId": "uuid", "qty": 500 }, { "productId": "uuid", "qty": 120 } ],
  "reference": "CH-5531", "note": "December stock" }
```
```json
// POST /collections
{ "distributorId": "uuid", "soId": "uuid", "collectionDate": "2026-12-10",
  "amount": "100000.00", "method": "bank", "reference": "TRX-9921", "note": "" }
```
- Primary sale `items` (BR-12.5): 1–200 lines, `qty` 1–1,000,000; the same product twice is merged. Products must be active. **Never send an amount**: each line is priced at **DP** when recorded, and `amount` is their total. The goods leave company stock and join the distributor's; if the company holds too little, `STOCK_INSUFFICIENT` (422) and nothing is saved.
- Collection `amount`: a decimal **string**, above 0, at most 12 digits and 2 decimals.
- `saleDate` / `collectionDate`: a Dhaka business date, not after today.
- `method`: `cash | bank | mobile_banking | cheque | other`
- `reference` (≤ 100) and `note` (≤ 500) are optional and trimmed.
- `soId` is **optional** and decides whose target gets the credit (BR-5.2). The SO must have served the distributor **on the record's date**. If omitted: the one SO who did is set; with none the record has no SO (`so: null`); with several, `SO_REQUIRED` (422).
- Records are never edited; void and re-enter. Recording and voiding are audited. Voiding a primary sale returns its goods from the distributor to the company; if the distributor no longer holds them (already sold), `STOCK_INSUFFICIENT` (422) until an Admin adjusts its stock. Sales recorded before stock existed have no lines (`items: []`) and move no stock.

Record object:
```json
{ "id": "uuid", "distributor": { "id": "uuid", "name": "ABC Traders" },
  "so": { "id": "uuid", "name": "Rahim Uddin" }, "saleDate": "2026-12-10",
  "amount": "51000.00", "reference": "CH-5531", "note": "December stock",
  "items": [ { "productId": "uuid", "productName": "Choco Cream 100g", "mrp": "120.00",
               "pctApplied": "15.00", "unitPrice": "102.00", "qty": 500, "lineTotal": "51000.00" } ],
  "status": "active", "voidReason": null, "recordedBy": { "id": "uuid", "name": "Admin" },
  "createdAt": "2026-12-10T06:00:00.000Z" }
```
A collection has `collectionDate` and `method` in place of `saleDate`, and no `items`.

**Who sees what:** Admins all. Anyone else: records credited to someone in their subtree, plus all records of a distributor an SO in their subtree serves now (so an SO sees the history from before they took the distributor over). Out of scope is 404.

| Error | Status | When |
|---|---|---|
| `SO_REQUIRED` | 422 | No `soId` and several SOs served the distributor on that date |
| `DISTRIBUTOR_NOT_ASSIGNED` | 422 | The `soId` given didn't serve the distributor on that date |
| `NOT_FOUND` | 404 | Unknown or out-of-scope distributor or record |
| `CONFLICT` | 409 | Voiding a record that's already void |
| `PRODUCT_INACTIVE` | 422 | A primary sale line with an inactive or unknown product (`details.productIds`) |
| `STOCK_INSUFFICIENT` | 422 | Recording: the company holds too little. Voiding: the distributor no longer holds the goods. See [stock.md](stock.md#errors) |

## App implementation

- **SO:** read-only lists for their distributor: `GET /primary-sales?distributorId=<mine>&from=<month start>&to=<today>`, and the same for collections. Month totals are on the dashboard.
- **Recorders** (`*.create`): a form with distributor picker, then SO picker (auto-selected when only one), date (default today), product lines with quantities (show company stock from `GET /stock/company` and an estimated total at DP; the server's amount is final), reference and note. Collections keep the amount field.
- **Detail:** show a primary sale's `items`; an old sale with none shows just the amount.
- **Void** is shown only with `*.void`, and needs a confirmation plus a reason.
