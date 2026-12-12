# Dashboards, Drill-down, Reports

> **Status:** dashboards, drill-down (`/reports/sales`), `/reports/targets`, `/reports/field-activity` and their Excel exports implemented (live in production) · Features: F-21 → F-25
> Every figure comes from the server. Clients never sum lists to produce totals.

## SO dashboard: `GET /dashboard/so` (`dashboard.so`)
Query: `?date=2026-12-10` (default today, Dhaka). The `month` block is that date's month.
```json
{ "data": {
  "distributors": [{ "id": "uuid", "name": "ABC Traders", "code": "D-001", "zone": { "id": "uuid", "name": "Mohammadpur Belt" } }],
  "today": { "date": "2026-12-10", "invoiceCount": 14, "invoiceValue": "48250.00" },
  "month": { "month": "2026-12", "primarySales": "250000.00", "secondarySales": "312500.00", "collection": "100000.00" },
  "targets": { /* same as GET /targets/me?month= */ },
  "openAlerts": 0
} }
```
- `distributors`: current assignments, the same list as `GET /auth/me` (usually one).
- `today`: the SO's active invoices on `date` (cancelled ones don't count).
- `month`: amounts **credited to the SO** (BR-6.2), so they equal `targets.*.achieved`.
- `openAlerts`: the SO's field alerts not yet resolved.

## Management dashboard: `GET /dashboard/management` (`dashboard.management` or `dashboard.so`)
Query: `?month=2026-12&zoneId=&productsBy=` (all optional; month defaults to the current one; `productsBy` = `value` (default) \| `units` picks what `topProducts` and `bottomProducts` rank by). Always limited to the caller's scope: an SO sees only their own figures (their subtree is themselves), a manager their subtree, Admins everything; `zoneId` only narrows. Either permission is enough (SD-041); the web home uses this for every role.
```json
{ "data": {
  "today": { "date": "2026-12-10", "invoiceCount": 412, "invoiceValue": "1480250.00", "activeSOs": 58 },
  "yesterday": { "date": "2026-12-09", "invoiceCount": 398, "invoiceValue": "1402000.00", "activeSOs": 57 },
  "month": { "month": "2026-12", "primarySales": "...", "secondarySales": "...", "collection": "...",
             "targetAchievementPct": { "primary": "61.20", "secondary": "74.05", "collection": null } },
  "previous": { "from": "2026-11-01", "to": "2026-11-10", "primarySales": "...", "secondarySales": "...", "collection": "..." },
  "topSOs":    [{ "id": "uuid", "name": "...", "secondarySales": "...", "invoiceCount": 61 }],
  "topZones":  [{ "id": "uuid", "name": "...", "secondarySales": "..." }],
  "bottomSOs": [{ "id": "uuid", "name": "...", "secondaryPct": "12.00" }],
  "topProducts":    [{ "id": "uuid", "name": "...", "unit": "pcs", "category": { "id": "uuid", "name": "..." },
                       "unitsSold": 1240, "salesValue": "..." }],
  "bottomProducts": [ /* same shape */ ],
  "unsoldProducts": 7,
  "field": { "openAlerts": 3, "inactiveNow": 2, "signalLost": 1, "zoneExit": 0 },
  "pendingApprovals": 2
} }
```
| Field | Meaning |
|---|---|
| `today` | Always today (Dhaka), whatever `month` is. Active invoices of SOs in scope; `activeSOs` = SOs with at least one invoice today |
| `month.secondarySales` | Active invoices of SOs in scope that month (with `zoneId`: invoices in that zone) |
| `month.primarySales`, `collection` | Active records credited to an SO in scope, plus those credited to nobody on a distributor the subtree serves now (Admins: all). With `zoneId`: that zone's distributors |
| `yesterday` | The same figures as `today` for the day before, for today's ▲/▼ |
| `previous` | The three month totals over the comparison period (BR-6.6): the previous month up to the same day when `month` is the current one, otherwise the whole previous month. `from`/`to` are inclusive |
| `targetAchievementPct` | Summed achieved ÷ summed target over the SOs in scope (BR-6.5), same SOs as `GET /targets`; `null` when the summed target is 0 |
| `topSOs` | Up to 5 SOs by secondary sales that month, highest first, with their invoice count |
| `topZones` | Up to 5 zones by secondary sales that month, highest first |
| `bottomSOs` | Up to 5 SOs **with a secondary target**, lowest achievement first |
| `topProducts` | Best sellers (BR-3.8): up to 5 products with sales that month on active invoices in scope (and `zoneId`), highest first by `productsBy` (`value`: `salesValue`, then `unitsSold`; `units`: the reverse), then name. An inactive product that still sold can appear |
| `bottomProducts` | Slow movers (BR-3.8): up to 5 **active** products not in `topProducts`, lowest first by `productsBy`; products with no sales come first with `unitsSold: 0`, `salesValue: "0.00"` |
| `unsoldProducts` | Active products with no sales that month in scope |
| `field` | Unresolved field alerts of SOs in scope: all, inactivity, signal lost, zone exit |
| `pendingApprovals` | Users in scope waiting for approval |

## Dashboard chart: `GET /dashboard/management/trend` (`dashboard.management` or `dashboard.so`)
Query: `?year=2026&zoneId=` (both optional; year defaults to the current one, 2000–2100). Daily totals for the calendar year, scoped and filtered exactly as `GET /dashboard/management`, so a day's bars add up to the dashboard's month figures.
```json
{ "data": { "year": 2026,
  "days":   [{ "date": "2026-12-10", "secondary": "1480250.00", "primary": "250000.00", "collection": "100000.00" }],
  "months": [{ "month": "2026-01", "secondary": "...", "primary": "...", "collection": "..." }],
  "total":  { "secondary": "...", "primary": "...", "collection": "..." }
} }
```
- `days`: days with no active invoice, primary sale or collection are left out; the rest are oldest first.
- `months`: all 12, January first, with zeros. `total`: the whole year. Show these rather than adding up `days`.
- Errors: `400 VALIDATION_ERROR` (bad `year` or `zoneId`), `403` without `dashboard.management` or `dashboard.so`.

## Drill-down: `GET /reports/sales` (`reports.view`)

The one endpoint behind every drill-down tap. Scoped like the management dashboard (a manager sees their subtree, Admins everything), so a dashboard figure and its drill-down total always match.

| Param | Values |
|---|---|
| `metric` (required) | `secondary` (invoices) · `primary` · `collection` |
| `groupBy` (required) | `zone` · `distributor` · `so` · `day` |
| `from`, `to` (required) | inclusive business dates, at most 366 days apart |
| `zoneId`, `distributorId`, `soId` | narrow down (the parent you tapped); never widen scope |

```json
// GET /reports/sales?metric=secondary&groupBy=distributor&zoneId=Z1&from=2026-12-10&to=2026-12-10
{ "data": {
  "rows": [
    { "key": { "id": "uuid", "name": "ABC Traders" }, "count": 41, "amount": "152000.00" },
    { "key": { "id": "uuid", "name": "XYZ Enterprise" }, "count": 22, "amount": "80500.00" }
  ],
  "totalCount": 63, "totalAmount": "232500.00" } }
```
- Active records only (cancelled invoices and void entries never count). `count` is the number of invoices or entries.
- Rows are sorted by `amount`, highest first; `groupBy=day` is sorted by date, oldest first, and `key` is `{ "id": "2026-12-10", "name": "2026-12-10" }`. Groups with nothing are left out (no zero days).
- `primary` and `collection`: counted when credited to an SO in scope, or credited to nobody on a distributor the subtree serves now (as the dashboard). With `groupBy=so`, the uncredited ones are one row with `key: null` (not tappable).
- Zone: invoices use the zone saved on the invoice (BR-2.2); primary sales and collections use the distributor's current zone.
- Errors: `400 VALIDATION_ERROR` (unknown `metric`/`groupBy`, bad date, `to` before `from`, range too long), `403` without `reports.view`. An out-of-scope `soId` returns no rows.

**The drill-down path** (e.g. the user taps "Today's invoice value"):
1. `groupBy=zone` for today → tap a zone
2. `groupBy=distributor&zoneId=…` → tap a distributor
3. `groupBy=so&distributorId=…` → tap an SO
4. `GET /invoices?soId=…&from=…&to=…` → tap an invoice
5. `GET /invoices/:id`

Keep `metric`, `from` and `to` the same across all steps. For `primary` and `collection`, the last step lists `/primary-sales` or `/collections` instead of invoices.

## Target achievement: `GET /reports/targets` (`reports.view`)

`?month=YYYY-MM` (default: this month, Asia/Dhaka) `&zoneId&distributorId`. The same SOs and figures as `GET /targets` (scoped to the caller's subtree), rolled up:

```jsonc
{ "data": {
  "month": "2026-12",
  "total": { "soCount": 4, "primary": { "target": "400.00", "achieved": "200.00", "remaining": "200.00", "pct": "50.00" }, "secondary": { … }, "collection": { … } },
  "zones":        [ { "key": { "id": "uuid", "name": "Dhaka North" }, "soCount": 2, "primary": { … }, "secondary": { … }, "collection": { … } },
                    { "key": null, "soCount": 1, … } ],
  "distributors": [ { "key": { "id": "uuid", "name": "ABC Traders" }, "soCount": 2, … } ],
  "sos": [ /* one TargetResponse per SO, as GET /targets */ ]
} }
```
- Rollups sum the SOs' targets and achieved amounts (BR-6.5), then compute `remaining` and `pct` (BR-6.3; `pct` is `null` when the summed target is 0).
- Groups come from the SOs' **current** distributors. An SO serving several distributors counts in each distributor, and once in each zone it serves. `total` counts every SO once, so the groups can add up to more than `total`. SOs with no current distributor are one `key: null` group, last; other groups are sorted by name.
- With `zoneId` or `distributorId`, only SOs assigned there now are listed, and only those assignments roll up.
- Errors: `400 VALIDATION_ERROR` (bad `month` or ID), `403` without `reports.view`.

## Field activity: `GET /reports/field-activity` (`reports.view`)

`?from=YYYY-MM-DD&to=YYYY-MM-DD` (required, inclusive business dates of the alerts' start, at most 366 days) `&soId&zoneId&type`. Field alerts per SO in the caller's subtree (Admins: every SO). The alerts themselves: `GET /tracking/alerts` with the same filters.

```jsonc
{ "data": {
  "rows": [
    { "so": { "id": "uuid", "name": "Rahim" }, "zone": { "id": "uuid", "name": "Dhaka North" },
      "alertCount": 3, "inactivity": 2, "signalLost": 1, "zoneExit": 0, "open": 1, "escalated": 1, "minutes": 42 }
  ],
  "total": { "alertCount": 3, "inactivity": 2, "signalLost": 1, "zoneExit": 0, "open": 1, "escalated": 1, "minutes": 42 }
} }
```
| Field | Meaning |
|---|---|
| `open` | Not resolved yet |
| `escalated` | Reached a manager (level 1 or higher) |
| `minutes` | How long the alerts lasted, rounded to whole minutes: `duration_s` for resolved ones, until now for open ones (BR-7.6) |
| `zone` | The zone of the SO's first current distributor (as the alert list); `null` if none |

- Only SOs with at least one alert are listed, most `minutes` first. `total` sums the rows.
- `zoneId`: SOs currently serving a distributor in that zone (as `GET /tracking/alerts`). An out-of-scope `soId` returns no rows.
- Errors: `400 VALIDATION_ERROR` (bad date or `type`, `to` before `from`, range too long), `403` without `reports.view`.

## Other reports (`reports.view`)

| Path | Returns |
|---|---|
| Daily invoice stats | Use `GET /reports/sales?metric=secondary&groupBy=day` (the separate `/reports/daily-invoices` was dropped) |

## Excel export (F-25, `reports.view` + `reports.export`)

| Path | Takes the query of | File |
|---|---|---|
| `GET /reports/sales/export` | `GET /reports/sales` | `<metric>-by-<groupBy>-<from>-to-<to>.xlsx`: one sheet, the rows, then a **Total** row |
| `GET /reports/targets/export` | `GET /reports/targets` | `target-achievement-<month>.xlsx`: sheets *Sales officers* (with the total), *Zones*, *Distributors* |
| `GET /reports/field-activity/export` | `GET /reports/field-activity` | `field-activity-<from>-to-<to>.xlsx`: one sheet, the rows, then a **Total** row |

- Same validation, scope and figures as the JSON report; the server builds the file, clients only download it (`Content-Type: application/vnd.openxmlformats-officedocument.spreadsheetml.sheet`, `Content-Disposition: attachment`). Amounts and percentages are numeric cells (2 decimals); text cells are never formulas.
- Every download is audited (`report.export`, `entityId` = the report, `after` = the filters).
- Errors: as the report, plus `403` without `reports.export` (SOs). The payroll month: `GET /payroll/runs/:id/export` ([payroll.md](payroll.md)).

## App implementation

- Build **one reusable drill-down list screen** that takes `{ metric, groupBy, filters, from, to }`, renders rows (name, count, amount), and on tap pushes the next level. Breadcrumb: Zone › Distributor › SO.
- Every KPI number on a dashboard is tappable, opening that screen at `groupBy=zone` (managers) or straight to the invoice list (SOs: `GET /invoices?soId=me&from=today&to=today`).
- Pull-to-refresh. Dashboards aren't cached for offline use beyond the last loaded copy (show "last updated hh:mm").
