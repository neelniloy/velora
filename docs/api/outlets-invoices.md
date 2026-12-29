# Outlets and Invoices (Secondary Sales)

> **Status:** outlets and invoices implemented, PDF included (local) · Features: F-11 → F-15
> Read [../mobile/offline-sync.md](../mobile/offline-sync.md) together with this.

## Outlets

> **Implemented** (live in production).

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/outlets` | `outlets.view` | List in scope, by name. Filters: `distributorId`, `search` (name, owner or phone), `updatedSince`, `includeInactive`, `isActive`, `page`, `limit` (max 100; `0` for all). `meta.serverTime` is the next `updatedSince` |
| GET | `/outlets/stats` | `outlets.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters except `updatedSince`; `{ count, active, inactive, newThisMonth }` (`newThisMonth`: added since the 1st, Dhaka) |
| POST | `/outlets` | `outlets.create` | Create (idempotent by `id`) |
| PATCH | `/outlets/:id` | `outlets.manage` | Edit, move, or deactivate (audited) |
| POST | `/outlets/:id/merge` | `outlets.manage` | Merge this duplicate into `targetId` (audited) |

**Scope:** an outlet belongs to a distributor. You see the outlets of distributors currently served by an SO in your subtree (an SO: their own distributors; Admin: all). Out of scope is `404`. `outlets.manage` is seeded for Admin and Super Admin only.

```json
// POST /outlets  (id generated on the phone)
{ "id": "6f1c…-uuid-v4", "distributorId": "uuid", "name": "Mayer Doa Store",
  "ownerName": "Jamal", "phone": "01911000000", "address": "Road 3, Mohammadpur",
  "lat": 23.7656, "lng": 90.3589 }
```
- `name` 1–150, `ownerName` 1–100, `address` 1–300, `phone` an 11-digit Bangladesh mobile. All but `id`, `distributorId` and `name` are optional.
- `lat` and `lng`: both or neither (the phone's GPS fix when the outlet was added).
- The area is taken from the distributor; it's not sent.

→ `201` if new, `200` with the stored outlet if this `id` already exists for you (safe retry; the stored copy wins, the resent body is ignored). `OUTLET_ID_CONFLICT` (409) if the id belongs to someone else. `404` if the distributor isn't yours, `409 CONFLICT` if it's inactive.

```json
// Outlet object (every response)
{ "id": "uuid", "name": "Mayer Doa Store", "ownerName": "Jamal", "phone": "01911000000",
  "address": "Road 3, Mohammadpur", "lat": 23.7656, "lng": 90.3589,
  "distributor": { "id": "uuid", "name": "ABC Traders" },
  "area": { "id": "uuid", "name": "Mohammadpur" },          // or null
  "createdBy": { "id": "uuid", "name": "Rahim Uddin" },
  "isActive": true, "createdAt": "2026-12-10T05:12:44.000Z", "updatedAt": "2026-12-10T05:12:44.000Z" }
```

### PATCH /outlets/:id
Any of `name`, `ownerName`, `phone`, `address`, `lat` + `lng`, `distributorId`, `areaId`, `isActive`. `null` clears the nullable ones (`lat` and `lng` together). A new `distributorId` takes that distributor's area unless `areaId` is sent too; `areaId` must be an active area of the distributor's zone (`409`, `field: areaId`). The distributor must be active when it changes or the outlet is reactivated.

### POST /outlets/:id/merge
```json
{ "targetId": "uuid" }   // the outlet that stays
```
Moves every invoice of `:id` to the target and deactivates `:id` (it isn't deleted, so phones drop it on their next delta sync with `includeInactive=true`). Both must be in the same distributor and the target must be active, else `409 CONFLICT` (`field: targetId`). Returns the target outlet (`200`).

## Invoices

> **Implemented** (live in production).

| Method | Path | Permission | Purpose |
|---|---|---|---|
| POST | `/invoices` | `invoices.create` | Create (idempotent by `id`) |
| GET | `/invoices` | `invoices.view` | List in scope, newest first, **without `items`**. Filters: `soId`, `distributorId`, `zoneId`, `outletId`, `from`, `to` (`YYYY-MM-DD`, inclusive, on `invoiceDate`), `status` (`active` \| `cancelled`), `stockShort` (`true`: accepted short of stock, BR-12.4), `search` (invoice number, outlet, distributor or SO name; case-insensitive, contains, max 100), `page`, `limit` (max 100) |
| GET | `/invoices/stats` | `invoices.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, active, cancelled, amount, outlets, previous }`. `amount` sums the active invoices' `total`; `outlets` counts distinct outlets with an active invoice |
| GET | `/invoices/:id` | `invoices.view` | Detail with items |
| POST | `/invoices/:id/cancel` | `invoices.cancel` | `{ "reason": "Wrong outlet" }` (1–300). Returns the invoice (`200`); already cancelled is `409 CONFLICT`. Excluded from all totals; its goods go back to the distributor's stock. Audited. Invoices are never edited |
| POST | `/invoices/cancel` | `invoices.cancel` | `{ "ids": ["…"], "reason": "Duplicate" }` (1–100 ids, one reason). Cancels them all or none in one transaction; returns `{ "cancelled": n }` (`200`). Ones already cancelled are skipped; any id out of scope is `404`. One audit row each |
| GET | `/invoices/:id/pdf` | `invoices.view` | The invoice as an A4 PDF (`application/pdf`, `Content-Disposition: inline; filename="INV-….pdf"`), for sharing (D-043). Same scope as the detail. A cancelled invoice prints marked **CANCELLED** with the reason |
| POST | `/invoices/pdf` | `invoices.view` | Several invoices in one download. Body `{ ids, format }`: 1–100 unique ids and `format` `zip` (one PDF each, named `INV-….pdf`, in `application/zip`) or `merged` (one `application/pdf`, each invoice from a new page with its own page numbers), in the order of `ids`. `Content-Disposition: attachment; filename="invoices-YYYY-MM-DD.zip"` (or `.pdf`, today in Dhaka). All or nothing: an id outside the caller's scope is a 404, as for one invoice. Web only; the app has no need for it |

**Scope:** by the credited SO (`so`). You see invoices credited to you or anyone in your subtree; Admin sees all. Out of scope is `404`.

**Who takes orders (BR-4.1):** an SO for their own distributors, or a manager (ASM, RMM) covering: the invoice is credited to the distributor's current SO below them, and `takenBy` records the manager. Admin and Super Admin get `403 ORDER_TAKING_NOT_ALLOWED`.

### POST /invoices
```json
{
  "id": "a3d9…-uuid-v4",                 // generated on the phone when the order is created
  "distributorId": "uuid",
  "outletId": "6f1c…-uuid",              // may be an outlet created offline (sync outlets first)
  "clientCreatedAt": "2026-12-10T05:12:44.000Z",  // when the order was taken (phone clock)
  "note": "Deliver tomorrow",
  "lat": 23.7501, "lng": 90.3935,        // where the order was taken; capture silently (see below)
  "accuracyM": 12, "isMocked": false,
  "items": [
    { "productId": "uuid", "qty": 12 },
    { "productId": "uuid", "qty": 3 }
  ]
}
```
**Never send prices or totals.** The server calculates them; unknown fields are a `400`.
- `items`: 1–200 lines, `qty` 1–100000. The same product twice is merged into one line (quantities added).
- `note`: up to 500 characters, optional.
- `lat` + `lng` + `accuracyM` + `isMocked`: the GPS fix where the order was taken (BR-4.10), all optional. Send `lat` and `lng` **together** (ranges ±90 / ±180), or omit the whole group — a lone coordinate is dropped. `accuracyM` in metres, `isMocked` whether the OS reported a fake-location app. Best-effort: if GPS is off or denied, send the invoice **without** these; it still succeeds. The fix is for admins only and is **not** echoed back here (see response).
- The outlet must belong to `distributorId`. An outlet an admin has since merged away (inactive) is still accepted.
- **Stock (BR-12.4, [stock.md](stock.md#orders-and-stock-br-124)):** the quantities leave the distributor's stock. An order the server receives within 5 minutes of `clientCreatedAt` (taken now) is refused with `STOCK_INSUFFICIENT` if the distributor holds too little. One synced later (taken offline) is accepted with `stockShort: true`.

```json
// 201 (new) or 200 (already received; same body)
{
  "data": {
    "id": "a3d9…",
    "invoiceNo": "INV-2612-000123",
    "status": "active",
    "invoiceDate": "2026-12-10",
    "so": { "id": "uuid", "name": "Rahim Uddin" },          // credited
    "takenBy": { "id": "uuid", "name": "Rahim Uddin" },     // who took it: the SO, or a manager covering
    "distributor": { "id": "uuid", "name": "ABC Traders" },
    "outlet": { "id": "uuid", "name": "Mayer Doa Store" },
    "zone": { "id": "uuid", "name": "Mohammadpur Belt" },
    "area": { "id": "uuid", "name": "Mohammadpur" },        // or null; the outlet's area, else the distributor's
    "priceType": "TP",
    "items": [
      { "productId": "uuid", "productName": "Choco Cream 100g", "mrp": "120.00",
        "pctApplied": "10.00", "unitPrice": "108.00", "qty": 12, "lineTotal": "1296.00" }
    ],
    "itemCount": 2,
    "subtotal": "1620.00",
    "total": "1620.00",
    "note": "Deliver tomorrow",
    "stockShort": false,     // true: taken offline and synced after the distributor ran out (BR-12.4)
    "clientCreatedAt": "2026-12-10T05:12:44.000Z",
    "syncedAt": "2026-12-10T07:40:02.000Z",
    "cancelReason": null, "cancelledBy": null, "cancelledAt": null,
    "location": null   // Admins only (D-057): { lat, lng, accuracyM, isMocked } on GET /invoices/:id for an Admin, else null
  }
}
```

Errors:
| code | Status | App should |
|---|---|---|
| `VALIDATION_ERROR` | 400 | Should not happen if the UI validates; keep it in the queue as **failed**, show it to the SO |
| `PRODUCT_INACTIVE` | 422 | Mark failed; SO edits the order and removes the product (`details.productIds`; unknown products are listed too) |
| `STOCK_INSUFFICIENT` | 422 | Order taken now beyond the distributor's stock. Mark failed; show `details.items` (product, available, requested), refresh the stock, let the SO lower the quantities and resend |
| `DISTRIBUTOR_NOT_ASSIGNED` | 422 | Mark failed; refresh `/auth/me` (SO not currently assigned to the distributor) |
| `NO_SO_FOR_DISTRIBUTOR` | 422 | Manager: no SO below you currently serves that distributor |
| `SO_AMBIGUOUS` | 422 | Manager: several SOs below you serve it (not expected); contact admin |
| `ORDER_TAKING_NOT_ALLOWED` | 403 | Admins don't take orders; hide the feature |
| `NOT_FOUND` (outlet) | 404 | Outlet not synced yet, or not of that distributor: sync outlets, then retry |
| `CLIENT_TIME_OUT_OF_RANGE` | 422 | Mark failed; contact admin (phone clock wrong or order > 7 days old) |
| `INVOICE_ID_CONFLICT` | 409 | Bug: generate a new UUID and resend |
| 5xx / network | — | Keep queued, retry with backoff |

## App implementation (SO "New Invoice" flow)

1. **Pick outlet:** search the local outlet cache; "Add outlet" creates one locally with a new UUID and the current GPS location.
2. **Pick products:** from the local catalog grouped by category; enter quantities. Show `invoicePrice × qty` and a running total, labelled **"Estimated"** while unsynced. Show the distributor's available stock on each product and block a quantity above it ([stock.md](stock.md#app-implementation)).
3. **Save:** generate a UUID and `clientCreatedAt = now`, capture the current GPS fix in the background (reuse the attendance location permission; **no UI, no prompt at save time** — BR-4.10), store it with the draft, set `syncStatus = pending`, show it in history right away, and **reset the inactivity timer** (BR-7.2). If no fix is available, save without one.
4. **Sync:** the queue sends pending outlets, then invoices. On 200/201, replace the local copy with the server response (`invoiceNo`, final totals) and set `syncStatus = synced`.
5. **History:** `GET /invoices?soId=<me>&from&to` merged with local unsynced ones (shown first, with a "Pending sync" badge).
6. **Detail:** `GET /invoices/:id` (or the local copy if unsynced).
7. **Share:** download `GET /invoices/:id/pdf` (with the bearer token) to a temp file and open the system share sheet. Only for synced invoices; an unsynced one has no PDF yet. Bangla names print correctly.
8. **Cancel** (only shown with `invoices.cancel`; managers or admins).
