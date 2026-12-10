# Targets

> **Status:** implemented 2026-12-04 (local only; not deployed yet) · Features: F-19, F-20

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/targets/me?month=2026-12` | `targets.view` | The caller's targets with achievement: an SO's own; a manager's summed over every SO below them (BR-6.5). `so` is the caller |
| GET | `/targets?month=2026-12` | `targets.view` | Array (not paged) of SOs in scope, by name: active ones plus any with a target that month. An SO gets only their own row. Filters: `soId`, `distributorId`, `zoneId` (both by current assignment) |
| GET | `/targets/:soId/:month` | `targets.manage` | Who the SO is and every change to that month's targets (below) |
| PUT | `/targets/:soId/:month` | `targets.manage` | Set or revise one SO's targets. Returns the target object |
| PUT | `/targets/bulk` | `targets.manage` | `{ "month": "2026-12", "items": [{ "soId", "primaryTarget", "secondaryTarget", "collectionTarget" }] }` (1 to 500 items). All or nothing. Returns the saved SOs' target objects |

`month` is `YYYY-MM` and defaults to the current month in Asia/Dhaka. Amounts are decimal strings ≥ 0 with at most 2 decimals; `0` is allowed.

```json
// PUT /targets/:soId/2026-12
{ "primaryTarget": "500000.00", "secondaryTarget": "350000.00", "collectionTarget": "450000.00" }
```
Setting or revising a target sends the SO a `target_assigned` notification and writes an audit log (`target.set` or `target.revise`). Saving the same figures again changes nothing and sends nothing.

| Error | When |
|---|---|
| `VALIDATION_ERROR` (400) | Bad month or amount; an SO twice in one bulk request (`items.N.soId`) |
| `NOT_FOUND` (404) | The SO doesn't exist or is outside your scope |
| `NOT_A_SALES_OFFICER` (422) | The user isn't an active SO (`soId` or `items.N.soId`) |

Target-with-achievement object:
```json
{
  "so": { "id": "uuid", "name": "Rahim Uddin" },
  "month": "2026-12",
  "isSet": true,
  "primary":    { "target": "500000.00", "achieved": "250000.00", "remaining": "250000.00", "pct": "50.00" },
  "secondary":  { "target": "350000.00", "achieved": "312500.00", "remaining": "37500.00",  "pct": "89.29" },
  "collection": { "target": "450000.00", "achieved": "100000.00", "remaining": "350000.00", "pct": "22.22" },
  "updatedAt": "2026-12-01T04:00:00.000Z"
}
```
- `pct` is `null` when the target is 0. It can be over 100.
- `isSet: false` (with zero targets) if no target has been assigned for that month; achievement is still counted. For `/targets/me` it is true if any SO below has one.
- `updatedAt` is the last change to the target (the latest among the SOs for a manager), `null` if unset.
- Achievement rules: [business-rules.md BR-6](../business-rules.md).

Detail object (`GET /targets/:soId/:month`), for whoever sets targets:
```json
{
  "so": { "id": "uuid", "name": "Abdur Rahim", "phone": "01711000000", "employeeCode": "SO-014", "status": "active" },
  "chain": [{ "id": "uuid", "name": "Karim (ASM)", "role": "ASM" }, { "id": "uuid", "name": "Hasan", "role": "RMM" }],
  "distributors": [{ "id": "uuid", "name": "Agrabad Traders", "code": "D-01", "zone": { "id": "uuid", "name": "Chattogram" }, "area": { "id": "uuid", "name": "Agrabad" }, "startsOn": "2026-01-01T00:00:00.000Z" }],
  "month": "2026-12",
  "history": [
    { "id": 912, "action": "target.revise", "actor": { "id": "uuid", "name": "Admin" }, "at": "2026-12-04T05:10:00.000Z",
      "before": { "primaryTarget": "400000.00", "secondaryTarget": "350000.00", "collectionTarget": "450000.00" },
      "after":  { "primaryTarget": "500000.00", "secondaryTarget": "350000.00", "collectionTarget": "450000.00" } }
  ]
}
```
- `chain` is who the SO reports to, nearest first, up to the top. `distributors` are the current assignments only.
- `history` comes from the audit log, newest first; `before` is `null` on the first set and `history` is empty if no target was ever set. Out-of-scope or non-SO users read as `NOT_FOUND`.

## App implementation

- **SO target card:** three progress bars (primary, secondary, collection) from `/targets/me`. Read-only, with **no edit UI for SOs ever**. Cache it for offline display, and refresh after each invoice sync and on the `target_assigned` push.
- **Manager screen:** `/targets?month=` table sorted by lowest secondary %. Tap a row to open that SO's detail.
- **Set targets** (`targets.manage`): month picker, then the SO list with three amount fields each, then `PUT /targets/bulk`.
