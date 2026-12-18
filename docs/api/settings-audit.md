# Settings and Audit Log

> **Status:** implemented (local, not deployed) · Features: F-10, F-33, F-40, F-48

## Settings

Typed groups (preferred):

| Method | Path | Permission | Doc |
|---|---|---|---|
| GET / PUT | `/settings/pricing` | `products.view` / `pricing.manage` | [products.md](products.md#pricing-settings) |
| GET / PUT | `/settings/tracking` | `tracking.settings` | [tracking.md](tracking.md#settings-shape-settingstracking-usersidtracking-settings) |
| GET / PUT | `/settings/attendance` | `attendance.self` / `settings.manage` | [Attendance rules](#attendance-rules-br-117) below |
| GET / PUT | `/settings/calendar` | `attendance.view` / `settings.manage` | [Work calendar](#work-calendar-f-48-br-115) below |
| POST / DELETE | `/settings/holidays`, `/settings/holidays/:id` | `settings.manage` | [Work calendar](#work-calendar-f-48-br-115) below |
| GET / PUT | `/settings/payroll` | `payroll.view` / `payroll.manage` | [Payroll settings](#payroll-settings-br-94-br-97-d-054) below |
| GET / PUT | `/settings/security` | `security.manage` (Super Admin only) | [Security settings](#security-settings-d-064) below |

All settings changes are audited (`settings.update`, entity `setting`, `entityId` = the group).

### Tracking settings
`GET` returns the global settings (shape in [tracking.md](tracking.md#settings-shape-settingstracking-usersidtracking-settings)). `PUT` takes any subset of the fields and returns the full new settings. Rules (BR-7.10), else `400 VALIDATION_ERROR`:

| Field | Rule |
|---|---|
| `workDays` | 1 to 7 unique ISO weekdays (1 = Monday … 7 = Sunday); stored and returned sorted |
| `workStart`, `workEnd` | `HH:mm`, Asia/Dhaka; `workStart` before `workEnd` (no overnight shift), checked against the stored value when only one is sent |
| `inactivityMinutes` | integer 1–240 |
| `radiusM` | integer 10–1000 |
| `pingIntervalS` | integer 15–600 |
| `signalLostMinutes` | integer 1–240 |
| `escalationTimeoutMinutes` | integer 1–60 |

Numbers must be JSON numbers, not strings. Per-SO overrides are `/users/:id/tracking-settings` ([tracking.md](tracking.md)). A change sends every active tracked user a silent `tracking_config_changed` push.

### Attendance rules (BR-11.7)
`GET` → `{ "officeStart": "10:00", "lateThreshold": "10:20", "earlyCheckOutThreshold": "18:00", "officeClose": "18:00", "lateRuleDays": 3, "timeZone": "Asia/Dhaka" }` (the defaults). `PUT` takes any subset except `timeZone` (fixed) and returns all. Times are `HH:mm`; the result must keep office start < late threshold < closing and office start < early check-out ≤ closing (`400 VALIDATION_ERROR` naming the field). `lateRuleDays` is an integer 1–31. Changes apply to flags set from then on; days already flagged keep their flags.

### Work calendar (F-48, BR-11.5)
Working days are every day except the weekly off days and the holidays. Absences are counted only on working days, and the `working_days` day rate divides by their number in the month (BR-9.4).

- `GET /settings/calendar?year=2026` (default this year) → `{ "weeklyOffDays": [5], "holidays": [{ "id": "uuid", "date": "2026-12-16", "name": "Victory Day" }] }`. Holidays of that year, oldest first.
- `PUT /settings/calendar` `{ "weeklyOffDays": [5, 6] }` → `{ "weeklyOffDays": [5, 6] }`. 0 to 6 unique ISO weekdays (1 = Monday … 7 = Sunday), stored sorted. Default `[5]` (Friday). Separate from tracking's `workDays`, which only decides when SOs are tracked.
- `POST /settings/holidays` `{ "date": "2026-12-16", "name": "Victory Day" }` → 201 with the holiday. One per date: a second one is `409 CONFLICT`. `name` 1–100 characters.
- `DELETE /settings/holidays/:id` → 204. Audited as `holiday.create` / `holiday.delete` (entity `holiday`).

### Payroll settings (BR-9.4, BR-9.7, D-054)
`GET` → `{ "dayRateBasis": "calendar_30", "dayRateBase": "gross", "basicPercent": 100, "allowanceSplit": [] }` (the defaults). `PUT` takes any of them except `basicPercent` and returns all. `dayRateBasis`: `calendar_30` (divide by 30) or `working_days` (divide by the month's working days). `dayRateBase`: `gross` or `basic`.

Salary structure (BR-9.7): `allowanceSplit` is up to 4 `{ "name": "Medical", "percent": 20 }` (name 1–50 characters, percent 0.01–100, at most 2 decimals each); together under 100%, names distinct ignoring case and not `Basic`, otherwise `400 VALIDATION_ERROR` with the field. `basicPercent` is read-only: 100 minus the allowances, so the structure always makes 100%. A `PUT` with `allowanceSplit` also re-splits every salary profile by it, keeping each gross (BR-9.7; audited per profile as `salary_profile.restructure`). The web uses it to split a gross salary into `basic` and allowance parts; the payroll API is unchanged.

### Security settings (D-065)
`GET` → `{ "require2fa": true }` (the default). `PUT { "require2fa": false }` returns the same shape; a JSON boolean, else `400`. When on, every user whose `twoFactorPolicy` is `inherit` must use two-factor login; per-user `required` / `exempt` is `PUT /users/:id/two-factor-policy` ([users-roles.md](users-roles.md)). Turning it on applies at once: users without 2FA keep their sessions but get `403 TWO_FACTOR_SETUP_REQUIRED` everywhere except the setup ([auth.md](auth.md#setup-first-login-of-a-required-user)).

## Audit log

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/audit-logs` | `audit.view` | Newest first. Filters (exact match): `actorId`, `entity`, `entityId`, `action`; `topic` (below); `subjectId` (entries about one person: logged against them or one of their payslips or targets, whoever made them); `removals=true` (only deletes, voids and cancellations); `from`, `to` (business dates, inclusive); `page`, `limit` (max 100). Not scoped: whole system |
| GET | `/audit-logs/actions` | `audit.view` | The list's filters but `action`: `[{ action, count }]`, most frequent first (the action filter's choices) |
| GET | `/audit-logs/stats` | `audit.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, actors, entities, removals, previous }`. `actors`: distinct people (system entries left out); `entities`: distinct record kinds; `removals`: actions ending in `.delete`, `.void` or `.cancel` |

```json
{ "id": 1042, "actor": { "id": "uuid", "name": "Admin" }, "action": "target.update",
  "entity": "target", "entityId": "uuid",
  "before": { "secondaryTarget": "300000.00" }, "after": { "secondaryTarget": "350000.00" },
  "ip": "103.x.x.x", "requestId": "b1c…",
  "context": { "method": "PATCH", "path": "/api/v1/targets/uuid", "sessionId": "uuid",
    "device": { "userAgent": "okhttp/4.12", "platform": "android", "appVersion": "1.0.3", "deviceId": "…",
      "deviceModel": "SM-A155F", "networkType": "cellular", "carrier": "Grameenphone" },
    "network": { "ip": "103.x.x.x", "forwardedFor": "103.x.x.x", "protocol": "https", "origin": "…" } },
  "names": { "uuid": "Rahim Uddin · 2026-02" },
  "createdAt": "2026-12-03T05:00:00.000Z" }
```
`topic` groups actions: `changes` (everything but `access`), `payroll` (salary profiles and restructures, runs, payslips, payments, leave days, payroll and calendar settings, holidays), `sales` (invoices, collections, primary sales, targets), `catalog`, `territory` (zones, areas, distributors, outlets, SO boundaries, tracking overrides), `people` (users, roles, announcements), `settings`, `access` (`auth.*` and every `*.export` download). Omitted: every entry. The stats take it too.

`names` maps each ID in the entry (`entityId` and any ID inside `before` / `after`) to a readable name: a user's or product's name, an invoice number, a payroll month, a payslip or target as `employee · month`, a collection or primary sale as `distributor · date`. An ID whose record no longer exists is left out.

`id` is a number. `actor` is `null` for a background job or an unauthenticated caller (failed login). `context` holds only what the client sent; absent fields are left out. Auth events use entity `user` and actions `auth.*` (see [security.md](../security.md#audit)).
Read-only. There's no API to edit or delete entries.

## App implementation

- **Settings screens in the app (D-075):** users with the permission view and edit them, as on the web: pricing (`pricing.manage`), tracking (`tracking.settings`). Everyone else doesn't see them. The audit log stays web-only.
- The app reads only what it needs: the invoice price type through `GET /settings/pricing` ([products.md](products.md#pricing-settings)) and its own tracking settings through `/auth/me → tracking` or `GET /tracking/config` ([tracking.md](tracking.md)).
- Every request is audited with the device headers the app sends ([README.md](README.md#device-headers)), so send them on every call; that's the app's whole part in the audit log.
