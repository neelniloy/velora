# Mobile App To-Do (handoff list)

> For the mobile developer. **This is your work list.** Each row is one change the app needs, usually from a client meeting.
> Work on a row only when its status is **Ready**. Until then the backend side is still being built.
> Only changes **you** have to make are listed here. Web-only and server-only changes never appear. The API details for each row are in the linked doc.

## Status

| Status | Meaning | Who sets it |
|---|---|---|
| `Pending` | Agreed with the client; backend or decision not ready yet. **Don't start.** | Us |
| `Ready` | Backend is live in production and the docs are written. **Start.** Date = handed over | Us |
| `Done` | Built in the app and in a build we can test | Mobile dev |
| `Verified` | We tested it on the phone and it works | Us |

## Open

| ID | Source | What the app must do | Docs | Status |
|---|---|---|---|---|
| M-01 | 2026-12-20, stock (D-078) | **Stock.** (1) Order screen: show each product's available stock for the picked distributor (`GET /stock/distributors/:id`), cache it, subtract unsynced orders, and block a quantity above it, online and offline. (2) On `STOCK_INSUFFICIENT` at sync, show the products short (`details.items`), refresh the stock, let the SO lower the quantities and resend. (3) A "Short stock" tag on synced invoices with `stockShort: true`. (4) If the app records primary sales: product lines with quantities instead of an amount, and show a sale's `items` | [stock.md](../api/stock.md#app-implementation), [primary-sales-collections.md](../api/primary-sales-collections.md#app-implementation) | Done 2026-12-30 |
| M-03 | 2026-12-22, overtime pay (BR-9.8) | **Overtime on My payslips.** In the payslip detail's earnings, add an *Overtime* line: `overtimePay`, with `overtimeMinutes` shown as hours and minutes (e.g. *Overtime · 12h 30m*); hide it when `overtimePay` is `"0.00"`. `gross` already includes it. Read-only | [payroll.md](../api/payroll.md#own-payslips-app) | Done 2026-12-30 |
| M-04 | 2026-12-22, leave applications (F-53, BR-13) | **Leave screen for every user.** Balance cards per type, a stat row, *My requests* with status tabs and a year filter, an apply / edit form (type with days left, first and last day, live days-left line, over-balance block, reason, documents when the type needs them: camera or files, 5 × 5 MB), a detail view with the approver's comment, a timeline, document downloads, Edit and Cancel (with confirmation). Push `leave_approved` / `leave_rejected` open the request. Deciding stays on the web | [leave.md](../api/leave.md#app-implementation) | Done 2026-12-30 |
| M-05 | 2026-12-22, absence penalty (BR-11.13, D-081) | **Deduction days on My payslips.** One absence may now cut more than a day's pay, and day counts may be halves (`1.5`). In the payslip detail, label the attendance deduction with its days: `absentDates.length` absent × `absentPenaltyDays` (omit the × when it's 1) plus `lateDeductionDays` for the late days, e.g. *Attendance · 2 absent × 3 + 1 for 3 late = 7 days*. Show day counts with up to one decimal. Read-only | [payroll.md](../api/payroll.md#own-payslips-app) | Done 2026-12-30 |
| M-06 | 2026-12-24, group companies and shifts (D-082, BR-1.14, BR-11.15) | **Company branding and work hours.** (1) Read `company` from `/auth/me` and show its **name and logo** after login (header, drawer, splash once known); `logoUrl` is relative to the API base, `null` = name only. In-house staff and Velora staff use the same app. (2) On the Attendance screen show the person's hours from `workHours` ("Your hours 14:00–22:00 · late after 14:15"), and judge any on-device late hint by them, not by `/settings/attendance`. (3) Where the app creates users (managers), nothing changes: `companyId` defaults to the manager's. In-house staff have a role without `tracking.ping`, so `tracking.enabled` is `false` for them: no pings, buzzer or background location, only the GPS on check-in and check-out | [auth.md](../api/auth.md#get-authme), [settings-audit.md](../api/settings-audit.md#companies-f-54-d-082) | Done 2026-12-30 |
| M-02 | 2026-12-22, phone format (BR-1.13) | **Phone inputs (login, users, profile, outlets, distributors).** Bangladesh only: drop any space, dash or letter as it's typed or pasted (a single leading `+` may stay while typing), and once the field holds `+8801…` or `8801…` with 11 digits after the `88`, replace it with the 11 digits (`01…`). Validate `^01[3-9]\d{8}$` before sending. The API does the same cleanup, so this is for the user's eyes, not correctness | [users-roles.md](../api/users-roles.md#post-users), [auth.md](../api/auth.md#post-authlogin) | Done 2026-12-30 |
| M-07 | 2026-12-30, app dev's question (BR-12.4) | **Resending an order refused for stock.** When the SO edits an order refused with `STOCK_INSUFFICIENT` and saves it again, send a new `clientCreatedAt` (now) and keep the same `id`. Automatic retries without an edit keep the original time | [stock.md](../api/stock.md#app-implementation), [offline-sync.md](offline-sync.md) | Ready 2026-12-30 |
| M-08 | 2026-12-30, app dev's request | **iPhone buzzer sound.** Bundle `velora_buzzer.caf` (30 s or shorter) in the iOS app; `field_alert_buzzer` pushes name it. Check it rings with the app in the background and closed | [push-notifications.md](push-notifications.md) | Pending |

## Closed

Move a row here once it is `Verified`, newest first.

| ID | Source | What the app must do | Verified |
|---|---|---|---|
| | | | |
