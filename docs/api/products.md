# Products, Categories, Pricing, Excel Import

> **Status:** categories, products, pricing settings and Excel import implemented (live in production) · Features: F-08, F-09, F-10

The catalog is the same for everyone: reads need `products.view` and aren't scoped.

## Categories

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/categories` | `products.view` | Every category on one page, sorted by `sortOrder` then name. `updatedSince`, `includeInactive` |
| POST | `/categories` | `products.manage` | `{ "name": "Biscuits" }` (201). Optional `sortOrder` 0–9999; absent puts it after the last category |
| PATCH | `/categories/:id` | `products.manage` | `name`, `sortOrder`, `isActive` |
| PUT | `/categories/order` | `products.manage` | `{ "ids": ["uuid", …] }` (204): every category's id, inactive too, in the new order; sets `sortOrder` to 0, 1, 2… |

```json
// 200 GET /categories
{ "data": [ { "id": "uuid", "name": "Biscuits", "sortOrder": 1, "isActive": true, "updatedAt": "2026-12-05T04:00:00.000Z",
              "productCount": 12, "activeProductCount": 10 } ],
  "meta": { "page": 1, "limit": 0, "total": 1, "serverTime": "2026-12-05T04:00:01.000Z" } }
```

- Names are unique regardless of case (`409 CONFLICT`, field `name`).
- A category with active products can't be deactivated (`409`, field `isActive`): deactivate or move them first.
- Renaming a category bumps its products' `updatedAt`, since products carry the category name.
- `productCount` counts inactive products too. Product changes don't bump the category's `updatedAt`, so a synced copy's counts can be stale: they're for admin screens, not the catalog.
- `PUT /categories/order` with a missing, extra or unknown id is `409 CONFLICT` (field `ids`; the list changed, reload it); a repeated id is `400`. Reordered categories get a new `updatedAt`. Audited once as `category.reorder`.

## Products

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/products` | `products.view` | Paged list with **calculated prices**, sorted by category then name unless `sort` is given. `sort` = `name` \| `category` \| `mrp` \| `unit` \| `unitsSold` \| `salesValue`, `order` = `asc` (default) \| `desc`; ties fall back to name. TP, DP and invoice price can't be sorted (calculated). **Sales (web):** `salesMonth=YYYY-MM` adds `sales` to each product: units and value sold that month on active invoices of SOs in the caller's scope (BR-3.8). Sorting by `unitsSold` or `salesValue` adds it too, for `salesMonth` or else the current month. Both need `dashboard.management` (else `403 FORBIDDEN`). Filters: `categoryId`, `search` (name, brand or SKU), `brand` and `unit` (exact, case-insensitive), `mrpMin` / `mrpMax` (inclusive, money strings), `pricing` (`global`: no TP/DP override; `custom`: either one), `hasSku` (`true` / `false`), `isActive` (`true`: only active; `false`: only inactive; overrides `includeInactive`), `updatedSince`, `includeInactive`, `page`, `limit` (max 100; `limit=0` = all on one page, for the offline catalog) |
| GET | `/products/stats` | `products.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters except `updatedSince`, `sort`, `order`, `salesMonth`; `{ count, active, inactive, customPricing, categories }` (`categories`: distinct categories among them) |
| GET | `/products/facets` | `products.view` | What the list filters choose from, across every product (inactive too): `{ brands: string[], units: string[], maxMrp: string \| null }`. Brands and units are A–Z, one spelling each |
| GET | `/products/:id` | `products.view` | Detail (inactive too) |
| POST | `/products` | `products.manage` | Create (201) |
| PATCH | `/products/:id` | `products.manage` | Edit any field below, plus `isActive`. `null` clears `brand`, `sku` and the overrides |
| PATCH | `/products/status` | `products.manage` | Bulk activate or deactivate (web): `{ ids: uuid[] (1–500, unique), isActive: boolean }` → `{ updated }`. All or none: an unknown id is `404`; activating any product in an inactive category is `409` (field `isActive`). Products already in that status are skipped, not counted. Each change is audited as `product.update` |

Product object:
```json
{
  "id": "uuid",
  "name": "Choco Cream 100g",
  "brand": "Olympic",      // optional, free text (max 100); null when unknown
  "sku": "CC-100",
  "unit": "pcs",
  "category": { "id": "uuid", "name": "Biscuits" },
  "mrp": "120.00",
  "tpPctOverride": null,
  "dpPctOverride": "15.00",
  "tpPct": "10.00",        // effective % (override or global)
  "dpPct": "15.00",
  "tp": "108.00",          // calculated by the server
  "dp": "102.00",
  "invoicePrice": "108.00",// the price a new invoice would use right now (per settings)
  "isActive": true,
  "updatedAt": "2026-12-05T04:00:00.000Z",
  "sales": { "month": "2026-12", "unitsSold": 340, "salesValue": "36720.00" } // only when asked for (salesMonth or a sales sort)
}
```
```json
// POST /products
{ "categoryId": "uuid", "name": "Choco Cream 100g", "brand": "Olympic", "sku": "CC-100", "unit": "pcs",
  "mrp": "120.00", "tpPctOverride": null, "dpPctOverride": "15.00" }
```
- `mrp` and the percentages are **strings** (a JSON number is a `400`). `mrp` > 0 with up to 2 decimals; percentages 0–100 with up to 2 decimals.
- Names are unique per category and SKUs overall, regardless of case (`409`, field `name` or `sku`).
- The category must be active (`409`, field `categoryId`). A product in an inactive category can't be activated (`409`, field `isActive`).
- List responses carry `meta: { page, limit, total, serverTime }`.

Formula: `TP = MRP × (1 − TP%/100)`, rounded half up to 2 decimals. The same applies to DP. Full rules: [business-rules.md BR-3](../business-rules.md).

> ⚠️ **When the pricing settings change, every product's `tp`/`dp`/`invoicePrice` changes**, and every product's `updatedAt` is bumped so offline caches pick it up.

## Pricing settings

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/settings/pricing` | `products.view` | `{ "tpPct": "10.00", "dpPct": "15.00", "invoicePriceType": "TP" }` |
| PUT | `/settings/pricing` | `pricing.manage` | Send any of these fields (percentages as strings, `invoicePriceType` one of `TP`, `DP`, `MRP`). Returns the new settings. Audited as `settings.update` |

**DP is never above TP (BR-3.9):** the effective DP % (the product's own, else the global) must be at least the effective TP %. `PUT /settings/pricing` with `dpPct` below `tpPct` is `400 VALIDATION_ERROR` (field `dpPct`), and `409 CONFLICT` (field `dpPct`) if products with their own percentages would then break the rule (change those first). `POST` / `PATCH /products` with overrides that break it is `400 VALIDATION_ERROR` (field `dpPctOverride`); a `PATCH` that leaves the overrides alone isn't checked. An import row that breaks it is an error row.

## Excel import (web)

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/products/import/template` | `products.import` | Download the `.xlsx` template (header row only) |
| POST | `/products/import?dryRun=true` | `products.import` | `multipart/form-data`, one field `file`. Validates and returns a preview; writes nothing (200) |
| POST | `/products/import` | `products.import` | Same file; applies every row in **one transaction** (200) |

**File:** `.xlsx` only (extension, MIME type and zip signature are checked), at most 5 MB (`413 PAYLOAD_TOO_LARGE`), at most 64 MB once unzipped (`400 VALIDATION_ERROR`, "too large once unzipped") and 5,000 product rows. The first sheet is read. A file that can't be read, lacks a required column or has no rows is `400 VALIDATION_ERROR` with field `file`.

**Columns** (row 1, any order, case ignored): `Category` · `Brand` (optional) · `Product Name` · `SKU` (optional) · `Unit` · `MRP` · `TP % Override` (optional) · `DP % Override` (optional) · `Active` (`Y`/`N`, blank = `Y`). Text limits match `POST /products` (category 100, brand 100, name 150, SKU 50, unit 20). `MRP` may contain thousands commas; percentages may end in `%`. Type percentages as plain numbers (`10` = 10 %): a cell formatted as an Excel percentage stores `0.1` and imports as 0.1 %.

**Matching** (BR-3.7): by `SKU` (ignoring case), otherwise by `Category + Product Name`. A match is **updated**, everything else is **created**, and a matched row that changes nothing is **unchanged** (not written, so offline caches aren't resynced). A blank `SKU` keeps the product's SKU; blank brand and overrides clear them. Unknown categories are created. Row errors include: a required field missing or invalid, an active product in an inactive category, a name already used in the category by another product, and the same SKU, product or category + name appearing twice in the file.

```json
// 200, dry run (importId is null) or commit (importId is set)
{ "data": {
    "importId": null,
    "rowsTotal": 120, "toCreate": 100, "toUpdate": 15, "unchanged": 3, "errors": 2,
    "rows": [
      { "row": 2, "action": "create", "name": "Choco Cream 100g", "errors": [] },
      { "row": 7, "action": "error", "name": "", "errors": ["Product Name is required", "MRP must be a positive amount with up to 2 decimals"] }
    ] } }
```
`row` is the spreadsheet row (the header is row 1); empty rows are skipped. A commit with any error row is rejected with `422 IMPORT_HAS_ERRORS` (`details.rows` lists the error rows) and nothing is written. If the catalog changes between the check and the write, the commit is `409 CONFLICT`: upload again. Every created category and created or updated product is audited with the `importId`, plus one `product.import` entry.

## App implementation

- **Offline catalog:** on login, call `GET /products?limit=0` and `GET /categories`, store them locally, and keep each response's `meta.serverTime`. On each foreground or every 30 minutes, fetch with `updatedSince=<that serverTime>&includeInactive=true&limit=0` and upsert, removing items with `isActive: false`. Items changed at exactly `updatedSince` may come again; upserting makes that harmless.
- **Show `invoicePrice`** in the order screen. Don't recompute prices on the phone.
- **Admin product screens** (`products.manage`): list by category, create and edit (MRP, overrides). Excel import is web-only.
