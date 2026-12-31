# API Guide (for mobile and web developers)

> **Read this first.** It explains the conventions every endpoint follows. Then read the module doc for the feature you're building, and [../mobile/](../mobile/README.md) for app-side implementation guides.
> **Contract status:** `draft`. Shapes may still change until each module is marked `live-staging`. Watch [changelog.md](changelog.md).
> **Exact schemas:** Swagger at `<base>/../docs` (now `https://api.veloraglobal.com.bd/api/docs`, available until launch). Once a module is live, Swagger is the source of truth for field-level shapes; these guides keep the flows, rules, error handling and app behavior (D-031).

## Base URLs

| Env | Base URL |
|---|---|
| Local | `http://localhost:3000/api/v1` |
| Production | `https://api.veloraglobal.com.bd/api/v1` (live since 2026-12-09; this address since 2026-12-31; the old `api.200.97.182.142.sslip.io` works until the app has moved, M-10) |
| Staging | none yet: build against production, which holds demo data until launch |

## Modules

| Doc | Covers | Status |
|---|---|---|
| [auth.md](auth.md) | Login, tokens, `/me`, password, device tokens | implemented (local) |
| [users-roles.md](users-roles.md) | Users, approval, roles, permissions | users implemented (local); roles draft |
| [territory.md](territory.md) | Zones, areas, distributors, SO assignments | implemented |
| [products.md](products.md) | Categories, products, pricing, Excel import | implemented (local); import draft |
| [outlets-invoices.md](outlets-invoices.md) | Outlets, invoices (secondary sales), offline sync | implemented (local); invoice PDF draft |
| [primary-sales-collections.md](primary-sales-collections.md) | Primary sales, collections | implemented |
| [stock.md](stock.md) | Company and distributor stock, movements, adjustments | implemented |
| [leave.md](leave.md) | Leave types, balances, applications, approve and reject (feeds attendance and payroll) | implemented |
| [targets.md](targets.md) | Monthly targets and achievement | implemented |
| [dashboard-reports.md](dashboard-reports.md) | Dashboards, drill-down, reports | dashboards and `/reports/sales` implemented; other reports draft |
| [tracking.md](tracking.md) | Location pings, field alerts, escalation, tracking settings | implemented |
| [notifications.md](notifications.md) | Notifications, announcements | implemented |
| [settings-audit.md](settings-audit.md) | System settings, shifts, companies, audit log | implemented |
| [attendance.md](attendance.md) | Check-in, check-out (selfie + GPS), attendance history, leave | implemented |
| [payroll.md](payroll.md) | Payroll | implemented |
| [dev-docs.md](dev-docs.md) | These guides served to the web, with shared "done" marks | implemented |

## Conventions

### Requests
- JSON bodies, `Content-Type: application/json` (file upload: `multipart/form-data`).
- Auth header on every request except login, refresh and health: `Authorization: Bearer <accessToken>`.
- Device headers: send all that apply on **every** request (see [Device headers](#device-headers)).
- Field names are **camelCase**.
- Unknown fields are **rejected** with 400. Send only the documented fields.

### Device headers
Every action is logged with the device and network it came from (D-034). The server reads the IP, user agent and proxy chain itself; the app adds what only it knows. All optional, plain text, max 255 characters each. Never put secrets in them.

| Header | Example | Notes |
|---|---|---|
| `X-App-Version` | `1.0.3` | May later be used to force updates |
| `X-App-Build` | `42` | |
| `X-Platform` | `android` | `android`, `ios` or `web` |
| `X-OS-Version` | `14` | |
| `X-Device-Id` | `5f0c…` | A random ID made at install and kept; not the IMEI or advertising ID |
| `X-Device-Model` | `SM-A155F` | |
| `X-Device-Manufacturer` | `samsung` | |
| `X-Network-Type` | `cellular` | `wifi`, `cellular`, `ethernet`, `none` (or the browser's `4g`, `3g`…) |
| `X-Network-Carrier` | `Grameenphone` | |
| `X-Timezone` | `Asia/Dhaka` | The device's IANA zone |
| `X-Screen` | `1080x2400` | |

### Success response
```json
{ "data": { ... } }
```
Lists:
```json
{
  "data": [ ... ],
  "meta": { "page": 1, "limit": 20, "total": 134 }
}
```

### Error response
```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Some fields are not valid. Check them and try again",
    "details": [{ "field": "items[0].qty", "message": "qty must not be less than 1" }]
  }
}
```
**Use `code` in app logic. `message` is written for users (D-071):** on any 4xx you can show it as is, unless the app has its own wording for that `code`. A field in `details` names the input the error is about, so show its `message` under that input. On 5xx `message` is always generic. (The per-field reasons from basic input validation are still technical; the app validates those fields itself first.)

### HTTP status codes
| Code | Meaning | App should |
|---|---|---|
| 200 / 201 | OK / created | |
| 400 | Validation error | Show the field errors |
| 401 | Missing or expired access token | Call refresh once, retry; if refresh fails → login screen |
| 403 | No permission | Hide or disable the feature (it shouldn't have been shown) |
| 404 | Not found **or outside your scope** | Show "not found" |
| 409 | Conflict (duplicate, state conflict) | Show `message`, or the field error under its input |
| 422 | Business rule violated | Show `message` (or your own text for the `code`) |
| 429 | Too many requests or login lockout | Wait and retry later |
| 5xx | Server error | Retry with backoff; keep offline data queued |

### Common error codes
| code | When |
|---|---|
| `VALIDATION_ERROR` | Bad input |
| `UNAUTHENTICATED` | No or invalid token |
| `TOKEN_EXPIRED` | Access token expired → refresh |
| `INVALID_CREDENTIALS` | Wrong phone or password |
| `ACCOUNT_PENDING` | User not approved yet |
| `ACCOUNT_INACTIVE` | User deactivated or rejected |
| `TOO_MANY_ATTEMPTS` | Login locked for 15 minutes |
| `PASSWORD_CHANGE_REQUIRED` | User has a temporary password; only the auth routes work until it's changed |
| `TWO_FACTOR_SETUP_REQUIRED` | Two-factor login is required of the user and isn't on yet; only the auth routes, `/devices` and the setup work (403) |
| `INVALID_TWO_FACTOR_CODE` | Wrong or already used two-factor code or recovery code (401; counts toward the login lockout) |
| `TWO_FACTOR_CHALLENGE_EXPIRED` | Two-factor login step expired or already used; enter the password again (401) |
| `TWO_FACTOR_ALREADY_ENABLED` / `TWO_FACTOR_SETUP_NOT_STARTED` / `TWO_FACTOR_NOT_ENABLED` | Two-factor setup called in the wrong state (409) |
| `FORBIDDEN` | Missing permission |
| `NOT_FOUND` | Not found or out of scope |
| `INVOICE_ID_CONFLICT` | Invoice UUID already used by another user |
| `OUTLET_ID_CONFLICT` | Outlet UUID already used by another user |
| `ALERT_ID_CONFLICT` | Field alert UUID already used by another user (409) |
| `PRODUCT_INACTIVE` | A product in the invoice or primary sale is inactive |
| `STOCK_INSUFFICIENT` | A stock decrease would go below 0: an order taken now, a primary sale, a void or an adjustment (422; `details.items`) |
| `DISTRIBUTOR_NOT_ASSIGNED` | SO isn't assigned to that distributor |
| `CLIENT_TIME_OUT_OF_RANGE` | `clientCreatedAt` too old (> 7 days) or more than 10 minutes in the future |
| `ORDER_TAKING_NOT_ALLOWED` | Admin or Super Admin creating an invoice (403) |
| `NO_SO_FOR_DISTRIBUTOR` | A manager's invoice: no SO below them currently serves the distributor (422) |
| `SO_AMBIGUOUS` | A manager's invoice: several SOs below them serve the distributor (422) |
| `SO_REQUIRED` | A primary sale or collection without `soId` when several SOs served the distributor that day (422) |
| `NO_RECIPIENTS` | An announcement whose audience matches no active user (422) |
| `ROLE_LEVEL_NOT_ALLOWED` | Trying to create or edit a user, or change a role, at or above your level |
| `PHONE_TAKEN` | Creating a user with a phone number already in use |
| `INVALID_MANAGER` | `reportsTo` isn't an active user in your scope with a higher level |
| `HIERARCHY_CONFLICT` | A role or level change would put a user at or below someone who reports to them, or at or above their manager |
| `PERMISSION_NOT_GRANTABLE` | Giving a role a permission you don't hold (403) |
| `NOT_A_SALES_OFFICER` | Assigning a distributor to a user who isn't an active SO (422) |
| `ALREADY_ASSIGNED` | The SO is already assigned to that distributor (409) |
| `IMPORT_HAS_ERRORS` | A product import commit has rows with errors; nothing was written (422) |
| `ATTENDANCE_ID_CONFLICT` | Attendance UUID already used by another user (409) |
| `ALREADY_CHECKED_IN` / `ALREADY_CHECKED_OUT` | A second check-in or check-out for the same Dhaka day (409) |
| `DAY_HAS_ATTENDANCE` | Marking leave on a day the user checked in (409) |
| `NOT_CHECKED_IN` | Check-out with no check-in that day (409) |
| `SELFIE_REQUIRED` / `INVALID_SELFIE` | App check-in or check-out by SO, ASM or RMM without a selfie, or a selfie that isn't a JPEG (422) |
| `WEB_ATTENDANCE_NOT_ALLOWED` | Own attendance (marks, breaks, reasons, missed check-out) from the web by SO, ASM or RMM (403) |
| `PAYROLL_MONTH_LOCKED` | Editing, paying or voiding on a locked payroll month, or approving or cancelling leave that falls in one; a Super Admin must unlock it first (423) |
| `LEAVE_TYPE_INACTIVE` | Applying for, or moving a request to, a missing or inactive leave type (400) |
| `LEAVE_TYPE_IN_USE` | Deleting a leave type an application uses; deactivate it instead (409) |
| `LEAVE_PAST_DATE` | A leave starting before today on a type that doesn't allow past dates (400) |
| `LEAVE_OVERLAP` | A leave sharing a day with your pending or approved one (409) |
| `LEAVE_INSUFFICIENT_BALANCE` | Applying for, or approving, more days than the balance has left (400) |
| `LEAVE_DOCUMENTS_REQUIRED` | The leave type needs documents for a leave this long and none came (400) |
| `LEAVE_NOT_PENDING` | Editing or deciding a request that's no longer pending (409) |
| `LEAVE_NOT_CANCELLABLE` | Cancelling a rejected or cancelled request, or an approved one already started (409) |
| `LEAVE_SELF_DECISION` | Approving or rejecting your own leave (403) |
| `INVALID_ATTACHMENT` | A leave document that isn't PDF, Word, JPEG, PNG or WebP (400) |
| `PAYROLL_SELF_CHANGE` | Changing your own salary profile, payslip or payment (403) |
| `BAD_REQUEST` | Any other 4xx without a more specific code |
| `CONFLICT` | Generic 409 without a more specific code |
| `PAYLOAD_TOO_LARGE` | Body over 1 MB (5 MB on the import route and for an attendance selfie) |
| `TOO_MANY_REQUESTS` | Generic rate limit (login lockout uses `TOO_MANY_ATTEMPTS`) |
| `INTERNAL_ERROR` | Server bug. The message is always generic; quote the `X-Request-Id` in the bug report |
| `SERVICE_UNAVAILABLE` | A dependency (e.g. the database) is down. Retry with backoff |

(Each module doc lists its own extra codes.)

### Data types
| Type | Format | Example |
|---|---|---|
| ID | UUID v4 string | `"9b2f…"` |
| Money | **string**, 2 decimals, BDT | `"1250.00"`. Parse with a decimal library or display as-is. **Don't do money math on the phone**, except a provisional offline total |
| Percent | string, 2 decimals | `"12.50"` |
| Timestamp | ISO 8601 UTC | `"2026-12-10T05:30:00.000Z"` |
| Date | `YYYY-MM-DD` (business date, Asia/Dhaka) | `"2026-12-10"` |
| Month | `YYYY-MM` | `"2026-12"` |
| Time of day | `HH:mm` (Asia/Dhaka) | `"09:00"` |

### Pagination and filters
- `?page=1&limit=20` (max 100). The response `meta.total` gives the count.
- Date ranges: `?from=2026-12-01&to=2026-12-31` (inclusive, business dates).
- Search: `?search=text` where supported.

### Stats (headline figures for a list)
Some lists have a `GET /<list>/stats` beside them for the web's stat cards. It takes the list's filters (not `page` or `limit`), needs the same permission and counts only what the caller could list. Money is a 2-decimal string. On a dated list, if both `from` and `to` are given, `previous` holds the same figures for the period of equal length just before (1–7 Dec compares with 24–30 Nov); otherwise it's `null`. The app doesn't need these.

### Sync (offline support)
- Downloadable reference data (products, categories, outlets) supports `?updatedSince=<ISO timestamp>&includeInactive=true`. Store the server time from the response `meta.serverTime` and send it next time. Remove items locally when `isActive: false`.
- Records created offline (outlets, invoices, field alerts) carry an `id` **generated on the phone (UUID v4)**. Re-sending the same record is safe: you get the stored copy back with **200**.
- Full guide: [../mobile/offline-sync.md](../mobile/offline-sync.md).

### Permissions drive the UI
`GET /auth/me` returns `permissions: string[]`. **Show a screen or button only if the user has its permission** (each endpoint lists the permission it needs). Roles are configurable, so never hardcode by role name.

### Health
`GET /health` (no auth) → `{ "data": { "status": "ok", "db": "ok", "jobs": "ok", "version": "1.0.0", "time": "..." } }`. Database or job queue down → `503 SERVICE_UNAVAILABLE`.
