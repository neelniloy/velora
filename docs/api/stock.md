# Stock

> **Status:** implemented (live in production) · Feature: F-52 · Module: `stock` · Rules: [BR-12](../business-rules.md#br-12-stock)
> What the **company** and each **distributor** hold, per product, in units. Every change is a movement row, so the history always adds up to the balance.

How stock moves:

| Event | Company | Distributor |
|---|---|---|
| Admin adjustment (`POST /stock/adjustments`): opening stock, production received, damage, a count | ± qty | ± qty |
| Primary sale recorded ([primary-sales-collections.md](primary-sales-collections.md)) | − qty | + qty |
| Primary sale voided | + qty | − qty |
| Invoice created ([outlets-invoices.md](outlets-invoices.md)) | | − qty |
| Invoice cancelled | | + qty |

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/stock/company` | `stock.view`, **Admins only** (else `403`) | Company stock per product |
| GET | `/stock/distributors` | `stock.view` | Each distributor in scope with its totals |
| GET | `/stock/distributors/:id` | `stock.view` | One distributor's stock per product. **The app's order screen** |
| GET | `/stock/grid` | `stock.view` | Distributors by product: what each holds of every product (the web's grid) |
| GET | `/stock/grid/export` | `stock.view` + `reports.export` | The grid as an Excel file, every distributor matching the filters. Audited |
| GET | `/stock/movements` | `stock.view` | The history, newest first |
| POST | `/stock/adjustments` | `stock.adjust` (Admin, Super Admin) | Raise or lower stock with a note (201) |

**Who sees what:** Admins see everything. Anyone else sees only distributors an SO in their subtree serves **now**, and never company stock or company movements. A distributor out of scope is `404`.

## GET /stock/company · GET /stock/distributors/:id

Filters: `search` (product name or SKU, contains), `categoryId`, `inStock` (`true`: qty above 0; `false`: 0 or below), `page`, `limit` (max 100; **`0` = every row in one page**). Every **active** product is listed (0 when none is held), plus an inactive one still held. Sorted by product name.

```json
// GET /stock/distributors/:id?limit=0
{ "data": [
  { "product": { "id": "uuid", "name": "Choco Cream 100g", "sku": "CC-100", "unit": "pcs",
                 "category": { "id": "uuid", "name": "Cream" }, "isActive": true },
    "qty": 240 }
], "meta": { "page": 1, "limit": 100, "total": 37 } }
```
`qty` is below 0 only for a distributor, after an offline order synced late (see below).

## GET /stock/distributors

Filters: `search` (name or code), `zoneId`, `page`, `limit`. Active distributors, plus an inactive one still holding stock.

```json
{ "data": [
  { "distributor": { "id": "uuid", "name": "ABC Traders", "code": "D-001" },
    "zone": { "id": "uuid", "name": "Dhaka" },
    "units": 5400,      // sum of products held (qty above 0)
    "products": 31,     // products with qty above 0
    "short": 1 }        // products below 0
] }
```

## GET /stock/grid

Filters: `search` (distributor name or code), `zoneId`, `categoryId` (only that category's products), `page`, `limit` (max 100). Paged by **distributor**, the same distributors as `GET /stock/distributors`. `products` are the columns: every active product, plus an inactive one still held by a distributor matching the filters, by name. `qty` lists only non-zero holdings by product id; a product left out holds 0. `totals` is the units held (qty above 0) of each product across **every** distributor matching the filters, all pages; a product left out totals 0.

```json
{ "data": {
  "products": [ { "id": "p1", "name": "Choco Cream 100g", "sku": "CC-100", "unit": "pcs",
                  "category": { "id": "uuid", "name": "Cream" }, "isActive": true } ],
  "rows": [ { "distributor": { "id": "uuid", "name": "ABC Traders", "code": "D-001" },
              "zone": { "id": "uuid", "name": "Dhaka" },
              "qty": { "p1": 240 } } ],
  "totals": { "p1": 1830 },
  "meta": { "page": 1, "limit": 20, "total": 12 }
} }
```

**Excel:** `GET /stock/grid/export` takes the same filters (`page` and `limit` are ignored: every distributor matching them) and returns `stock-grid-<YYYY-MM-DD>.xlsx` (Dhaka date): one sheet with *Distributor*, *Code*, *Zone*, *Total units* (qty above 0), a column per product (`name (SKU)`, 0 when none is held, negatives as they are), then a bold **Total** row from `totals`. Each download writes a `stock_grid.export` audit row with the filters.

## GET /stock/movements

Filters: `distributorId`, `company=true` (company only, Admins), `productId`, `kind`, `from`, `to` (inclusive Dhaka dates on when it happened), `page`, `limit`.

```json
{ "id": "uuid", "product": { "id": "uuid", "name": "Choco Cream 100g" },
  "distributor": { "id": "uuid", "name": "ABC Traders" },   // null = company stock
  "kind": "invoice",            // adjustment | primary_sale | primary_sale_void | invoice | invoice_cancel
  "qtyChange": -12,             // signed: positive in, negative out
  "balanceAfter": 228,
  "invoice": { "id": "uuid", "invoiceNo": "INV-2612-000123" },   // or null
  "primarySaleId": null,
  "note": null,                 // the reason, on adjustments
  "createdBy": { "id": "uuid", "name": "Rahim Uddin" },
  "createdAt": "2026-12-20T05:12:44.000Z" }
```

## POST /stock/adjustments

```json
{ "distributorId": "uuid",      // omit for company stock
  "note": "Opening stock on go-live",
  "items": [ { "productId": "uuid", "qty": 500 }, { "productId": "uuid", "qty": -3 } ] }
```
- `note`: required, 3–500 characters (trimmed).
- `items`: 1–200 lines; `qty` a signed whole number, never 0, up to ±1,000,000. The same product twice is added together.
- A decrease can't take a balance below 0 (`STOCK_INSUFFICIENT`). Audited as `stock.adjust`.
- Returns `{ "movements": [ … ] }`, one per product.

## Errors

| Error | Status | When |
|---|---|---|
| `STOCK_INSUFFICIENT` | 422 | A decrease would take a balance below 0: an adjustment, a primary sale (company short), voiding a primary sale (distributor no longer holds the goods), or an order taken now (distributor short). `details`: `{ "holder": "company" \| "distributor", "items": [{ productId, productName, available, requested }] }` |
| `FORBIDDEN` | 403 | Company stock asked for by a non-Admin, or a missing permission |
| `NOT_FOUND` | 404 | Unknown or out-of-scope distributor; unknown product on an adjustment (`details.productIds`) |

## Orders and stock (BR-12.4)

- **Taken now** (the server receives it within **5 minutes** of `clientCreatedAt`): refused with `STOCK_INSUFFICIENT` if the distributor holds too little. Nothing is saved.
- **Taken offline and synced later:** the order was already promised to the outlet, so it's **accepted**. The distributor's balance goes below 0 and the invoice carries `stockShort: true` for Admins to follow up (`GET /invoices?stockShort=true`).

## App implementation

- **Order screen:** load `GET /stock/distributors/:id?limit=0` (every product in one page) when the SO picks a distributor, and cache it with the catalogue. Show the available quantity on each product, and **block a quantity above it** while taking the order, online or offline. Subtract the unsynced orders in the outbox from the cached figures. Refresh after each sync and on pull-to-refresh.
- **On `STOCK_INSUFFICIENT`** at sync: show `details.items` (product, available, requested), refresh the stock, and let the SO lower the quantities and resend with a new `clientCreatedAt` (now) and the same `id`, so the stock is checked again. A retry without an edit keeps the original time. Keep the order in the queue as failed until then.
- **History:** a synced invoice with `stockShort: true` shows a "Short stock" tag.
- **Admins:** a stock screen (company and per distributor) and the adjustment form are optional in the app; the web has them.
