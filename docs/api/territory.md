# Territory: Zones, Areas, Distributors, SO Assignments

> **Status:** implemented (local; not deployed yet) · Features: F-05, F-06, F-07

## Zones and areas

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/zones` | any logged-in user | List zones in scope (with `areas` nested, `distributorCount` = active distributors in scope). Admins see all; everyone else sees only zones and areas holding a distributor that an SO in their subtree currently serves. `?includeInactive=true` |
| POST | `/zones` | `zones.manage` | `{ "name": "Mohammadpur Belt", "code": "Z-01" }` |
| PATCH | `/zones/:id` | `zones.manage` | Rename, `isActive` |
| POST | `/zones/:id/merge` | `zones.manage` | `{ "intoZoneId": "uuid" }` moves all areas and distributors, then deactivates this zone. Returns the target zone (201) |
| POST | `/areas` | `zones.manage` | `{ "zoneId": "uuid", "name": "Chandrima" }` |
| PATCH | `/areas/:id` | `zones.manage` | Rename, `isActive`, `zoneId` (moves the area and its distributors), or `boundary` (see below) |
| GET | `/areas/:id/sales-officers` | `assignments.manage` | SOs currently posted to the area |
| POST | `/areas/:id/sales-officers` | `assignments.manage` | `{ "soId": "uuid", "startsOn": "2026-12-05" }` posts an SO to the area (201) |
| DELETE | `/areas/:id/sales-officers/:soId` | `assignments.manage` | Ends the posting today (200) |

Writes return the zone (or the area) and are audited. Names (and zone codes) are unique regardless of case; an area name is unique within its zone.

Errors (all `409 CONFLICT`, with `details[].field`):
- the name or code is taken
- deactivating a zone or area that still has active distributors, or an area with SOs posted to it (`isActive`)
- creating an area in, or moving one into, an inactive zone (`zoneId`); reactivating an area whose zone is inactive
- merging a zone into itself or into an inactive zone (`intoZoneId`)
- merging when both zones have an area with the same name: `details` lists each one (`field: "areas"`); rename first

Zone object:
```json
{ "id": "uuid", "name": "Mohammadpur Belt", "code": "Z-01", "isActive": true,
  "areas": [{ "id": "uuid", "zoneId": "uuid", "name": "Mohammadpur Ring Road", "isActive": true,
              "boundary": { "type": "Polygon", "coordinates": [[[90.35, 23.75], [90.37, 23.75], [90.37, 23.77], [90.35, 23.75]]] },
              "salesOfficerCount": 2 }],
  "distributorCount": 3 }
```
`salesOfficerCount` counts SOs currently posted to the area that the caller may see.

### Area boundary and SO postings (F-34, D-062)
The area is the belt an SO works in. An Admin marks it on the map (`boundary`) and posts SOs to it; an SO must stay inside the boundary of one of their areas during working hours, or a zone-exit alert follows (BR-7.7, raised by the server from pings).

**`boundary`** is a GeoJSON Polygon (RFC 7946) or `null` (not drawn). Send it in `PATCH /areas/:id`; `null` removes it, leaving it out keeps it.
- Exactly one ring (no holes) of `[lng, lat]` points (longitude first), closed: the last point equals the first.
- 3 to 500 corners, no two consecutive points the same, enclosing an area, and the outline never crosses or touches itself. Otherwise `400 VALIDATION_ERROR` with `details[0].field: "boundary"` and the reason.
- Anything else in the object is dropped; only `type` and `coordinates` are stored. Audited with the old and new shape.

**Postings** are separate from distributor assignments (those drive sales and scope; these drive zone exit). An SO may be posted to several areas at once, and an area may have several SOs.
- `POST` needs an active SO (`422 NOT_A_SALES_OFFICER` otherwise) and an active area (`409 CONFLICT`); `startsOn` is optional (default today) and can't be in the future (`400`). Posting twice is `409 ALREADY_ASSIGNED`. The SO must be in your scope (`404`).
- `DELETE` ends the posting today; history is kept. `404` if the SO isn't posted there.
- All three return the area's current SOs: `[{ "id": "uuid", "name": "Rahim", "phone": "01711000000", "startsOn": "2026-12-05" }]`. Postings are audited (`area.assign_so`, `area.unassign_so`).

## Distributors

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/distributors` | any logged-in user (scoped) | Paged list. Filters: `zoneId`, `areaId`, `search` (name, code or owner), `isActive` (omit for both), `page`, `limit`. Each row also carries `outstanding` |
| GET | `/distributors/stats` | any logged-in user (scoped) | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, active, inactive, outstanding }`, `outstanding` summing the matching distributors' balances |
| GET | `/distributors/:id` | any logged-in user (scoped) | Detail with the current SOs |
| GET | `/distributors/:id/summary?month=2026-12` | any logged-in user (scoped) | Month totals plus the all-time outstanding balance. `month` defaults to the current Dhaka month |
| POST | `/distributors` | `distributors.manage` | Create (201) |
| PATCH | `/distributors/:id` | `distributors.manage` | Edit, move zone or area, `isActive` |

**Scope** (BR-2.6): Admin and Super Admin see every distributor. A user with `distributors.manage` or `reports.view` (RMM, ASM) sees distributors that an SO in their subtree currently serves. Anyone else (an SO) sees only the distributors they serve. Out of scope is `404`.

```json
// POST /distributors   (areaId, ownerName, phone, address optional; phone is an 11-digit BD mobile)
{ "name": "ABC Traders", "code": "D-001", "zoneId": "uuid", "areaId": "uuid",
  "ownerName": "Mr. Abul", "phone": "01811000000", "address": "Ring Road, Dhaka" }
```
```json
// Distributor (list item, detail, and the result of every write)
{ "id": "uuid", "name": "ABC Traders", "code": "D-001",
  "zone": { "id": "uuid", "name": "Dhaka" }, "area": { "id": "uuid", "name": "Mirpur" },
  "ownerName": "Mr. Abul", "phone": "01811000000", "address": "Ring Road, Dhaka", "isActive": true,
  "salesOfficers": [ { "id": "uuid", "name": "Rahim", "phone": "01711000000", "startsOn": "2026-12-01" } ],
  "outstanding": "140000.00" }   // list items only
```
```json
// GET /distributors/:id/summary?month=2026-12
{ "data": { "month": "2026-12", "primarySales": "540000.00", "secondarySales": "312500.00",
            "collection": "400000.00", "outstanding": "140000.00" } }
```
- Money is a decimal string with 2 places. Only active records count: cancelled invoices and voided entries are left out. Secondary sales are by invoice date.
- `outstanding` (summary and list items) = Σ active primary − Σ active collections, all-time (BR-5.4, D-041). It can be negative (an advance).

`409 CONFLICT` (with `details[0].field`):
- `code`: the code is taken (case-insensitive)
- `zoneId` / `areaId`: the zone or area is inactive, or the area isn't in the zone
- `isActive`: deactivating while SOs are assigned (end their assignments first)

On `PATCH`, a new `zoneId` without `areaId` clears the area. `areaId: null` clears it too.

## SO assignments

| Method | Path | Permission | Purpose |
|---|---|---|---|
| POST | `/distributors/:id/sales-officers` | `assignments.manage` | `{ "soId": "uuid", "startsOn": "2026-12-05" }`. `startsOn` is optional (default today) and can't be in the future. Returns the distributor (201) |
| DELETE | `/distributors/:id/sales-officers/:soId` | `assignments.manage` | Ends the assignment today. It stops counting at once (gone from `/auth/me`); the history row is kept. Returns the distributor (200) |

The current SOs are in the distributor's `salesOfficers`.

Errors: `NOT_A_SALES_OFFICER` (422, not an active user with the SO role), `ALREADY_ASSIGNED` (409), `409 CONFLICT` (the distributor is inactive), `404` (the SO or distributor is out of your scope, or no current assignment to end).
An SO may be assigned to several distributors (D-039). The app shows a distributor picker when `/auth/me → distributors` has more than one.

## App implementation

- **Territory admin screens** (shown if `zones.manage`): zone list with expandable areas; add, rename, move area, merge zone (with a confirmation dialog explaining it moves everything).
- **Distributor list and detail** (`distributors.manage` / `reports.view`): detail shows the current SOs, the month summary and an "Assign SO" button (`assignments.manage`).
- **SO home:** the distributor comes from `/auth/me → distributors` (picker if more than one). Show its name, zone, and the month summary via `/distributors/:id/summary`.
