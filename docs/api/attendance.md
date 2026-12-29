# Attendance

> **Status:** check-in, check-out, breaks, flags, missed check-outs and requests, admin corrections, lists, selfies and leave implemented (live in production) · Features: F-46 → F-48 · Rules: [BR-11](../business-rules.md) (D-047, D-053, D-073)
> Check-in and check-out are **manual** and **today only**, at the **server's** time. Both need GPS, app and web, every role. In the app each one needs a selfie from the **in-app camera** (never the gallery) below Admin; for Admin and Super Admin it's optional.

## Endpoints

| Method | Path | Permission | Purpose |
|---|---|---|---|
| POST | `/attendance/check-in` | `attendance.self` | Check in today. [Body](#check-in-body). 201 new, 200 retry of the same `id` |
| POST | `/attendance/check-out` | `attendance.self` | Check out today. [Body](#check-out-body). Closes a running break |
| POST | `/attendance/breaks/start` · `/breaks/end` | `attendance.self` | Start or end a break today. Body `{ "date": "YYYY-MM-DD" }` (today). Returns the [day](#day-object) |
| PUT | `/attendance/me/days/:date/reason` | `attendance.self` | Explain a late or early check-out day. Body `{ "kind": "late" \| "early_check_out", "reason" }` (1–500). Doesn't remove the flag or the deduction. Returns the day |
| GET | `/attendance/me/blocking` | `attendance.self` | `{ "day": <day> \| null }`: the missed check-out that blocks check-in (BR-11.9). **Call at app start**: when `day` isn't null, show the blocking popup |
| GET | `/attendance/me/month` | `attendance.self` | The caller's month: every day judged, with totals. Filter `month` (`YYYY-MM`, default this month). One [month object](#monthly-response) |
| GET | `/attendance/me` | `attendance.self` | Own days. Filters: `from`, `to`, `status`, `page`, `limit` |
| GET | `/attendance` | `attendance.view` | Days for users in scope (own plus subtree; Admins all). Filters: `userId`, `companyId` (people now in that company, D-082), `from`, `to`, `status`, `page`, `limit` |
| GET | `/attendance/stats` · `/attendance/me/stats` | `attendance.view` · `attendance.self` | Stat cards for the two lists above, same filters: `{ days, checkedOut, open, missed, people, previous }` (`days`: days with a check-in; `open`: checked in today, not out; `missed`: missed check-outs not fixed) |
| GET | `/attendance/daily` | `attendance.view` | Everyone in scope on one day: their record or `null`, and the day's [status](#day-statuses). Filters: `date` (default today), `companyId` (D-082). A plain array sorted by name |
| GET | `/attendance/monthly` | `attendance.view` | Everyone in scope over one month: recorded days, every day judged, totals. Filters: `month`, `companyId` (D-082). A plain array sorted by name |
| GET | `/attendance/:id/selfie/in` · `/out` | `attendance.self` | The selfie (`image/jpeg`, `Cache-Control: private, no-store`). Your own, or a subtree member's if you also hold `attendance.view`; otherwise 404 |
| PUT | `/attendance/days/:userId/:date` | `attendance.edit` | [Admin correction](#admin-correction): set or clear check-in and check-out, notes |
| PUT | `/attendance/leave/:userId/:date` | `attendance.manage` | Marks a day as leave, or changes its reason. Body `{ "reason" }` (1–500 characters). Returns the [leave](#leave) |
| DELETE | `/attendance/leave/:userId/:date` | `attendance.manage` | Removes the leave mark. 204; 404 if the day isn't marked |
| POST | `/attendance/checkout-requests` | `attendance.self` | [Fix a missed check-out](#missed-check-out). Applied at once |
| GET | `/attendance/checkout-requests/me` | `attendance.self` | Own requests, newest first (latest 100). An array of [requests](#request-object) |
| GET | `/attendance/checkout-requests/suggestions` | `attendance.self` | `{ "reasons": [...] }`: at most 3 one-tap reasons |
| GET | `/attendance/checkout-requests` | `attendance.edit` | Requests in scope, one status at a time: `status=pending` (default, all of them, oldest first) · `approved` · `rejected` (latest 100). `{ data: [request], counts: { pending, approved, rejected } }`. Never your own |
| POST | `/attendance/checkout-requests/:id/approve` | `attendance.edit` | Body `{ "comment"? }`. Keeps the employee's time |
| POST | `/attendance/checkout-requests/:id/reject` | `attendance.edit` | Body `{ "checkOutTime": "HH:mm", "comment"? }`. Sets the final time on the day |
| POST | `/attendance/checkout-requests/approve` | `attendance.edit`, **Admin and Super Admin only** | Bulk approve. Body `{ "ids": [uuid, …] (1–500), "comment"? }` → `{ "approved": [ids actually approved] }` |

`from` and `to` are inclusive Dhaka dates (`YYYY-MM-DD`); `status` is `not_checked_in`, `checked_in`, `checked_out` or `missed_checkout`. `attendance.edit` is held by Admin, Super Admin and the department leads (RMM, ASM), who reach only their subtree.

### Check-in body

**App:** `multipart/form-data` with the selfie. **Web** (`X-Client: web`, Admin and Super Admin only): the same fields as JSON, no selfie. Admins may use the app too.

| Field | Type | Notes |
|---|---|---|
| `id` | uuid v4 | Generated on the device at the tap (D-008); retries with it are safe |
| `date` | `YYYY-MM-DD` | **Required.** The business date the device thinks it is. Anything but today in Asia/Dhaka → `422 NOT_TODAY` |
| `lat`, `lng` | number | **Required.** Exact GPS fix, range-checked |
| `accuracyM` | number | **Required.** Metres, ≥ 0 |
| `isMocked` | boolean | **Required.** Stored and shown; not refused |
| `address` | string | Optional, ≤ 300. A reverse-geocoded address if the device has one |
| `selfie` | file | JPEG, max 5 MB. **Required from the app for SO, ASM and RMM**; optional for Admin and Super Admin (still checked if sent); ignored on the web |
| `recordedAt` | ISO 8601 | **Deprecated and ignored.** The time is always the server's |

### Check-out body

The same fields as check-in (`lat`, `lng`, `accuracyM`, `isMocked` **required**; `selfie` and `address` as above), plus:

| Field | Type | Notes |
|---|---|---|
| `notes` | string | Optional, ≤ 500 |

### Day object

```json
{
  "data": {
    "id": "0b6c…",
    "user": { "id": "…", "name": "Rahim" },
    "date": "2026-12-04",
    "status": "checked_out",
    "checkIn": {
      "at": "2026-12-04T04:31:12.000Z", "lat": 23.7808, "lng": 90.4093, "accuracyM": 8.5, "isMocked": false,
      "address": "Gulshan 1, Dhaka", "source": "app", "hasSelfie": true, "syncedAt": "2026-12-04T04:31:12.204Z"
    },
    "checkOut": { "…same shape…": true },
    "flags": {
      "late": true, "earlyCheckIn": false, "earlyCheckOut": false, "lateCheckOut": true,
      "weekend": false, "holiday": false, "workingDay": true, "overtime": false
    },
    "workedMinutes": 465,
    "breakMinutes": 30,
    "breaks": [{ "id": "…", "startedAt": "…", "endedAt": "…", "minutes": 30 }],
    "lateReason": "Traffic on the bridge",
    "earlyCheckOutReason": null,
    "notes": null
  }
}
```

- `id` is the check-in's id. `checkIn` is `null` only on a day an admin cleared (`not_checked_in`); `checkOut` is `null` until checked out.
- `source` is `app` or `web`, or `null` when an admin set the time or it came from a missed check-out fix. `lat`/`lng`/`accuracyM`/`isMocked` are `null` when not sent.
- `workedMinutes`: finished days `(check-out − check-in) − breaks`, never below 0. Today's open session: live minutes so far (minus breaks), capped at 16 h. A **missed check-out counts 0** until fixed. `breakMinutes` counts finished breaks.
- Flags (BR-11.8, BR-11.11): `late` after the late threshold, `earlyCheckIn` before office start, `earlyCheckOut` before the early check-out threshold, `lateCheckOut` after closing, `overtime` over 8 h worked (flag only, no pay). **Never set on weekends and holidays.** The thresholds are the person's own hours: their [shift](settings-audit.md#shifts-f-55-br-1115) if they have one, else the office hours in [`GET /settings/attendance`](settings-audit.md#attendance-rules-br-117). `/auth/me` → `workHours` gives the ones that apply (BR-11.15).

### Day statuses

Every day of a range gets one status, checked in this order (BR-11.8). The same calculator feeds the month pages, the blocking check and payroll.

| Status | When |
|---|---|
| `before_joining` | Before the account was created |
| `after_leaving` | After a deactivated user's last day (`leftOn`) |
| `late` / `present` | Checked in (`late` if flagged late on a working day). A missed check-out is still present |
| `holiday` / `weekend` | Not a working day |
| `leave` | Marked as leave |
| `absent` | A working day that's over, with neither |
| `pending` / `upcoming` | Today (not over yet) / a later day |

### Monthly response

```json
{
  "data": [
    {
      "user": { "id": "…", "name": "Rahim", "role": "SO" },
      "since": "2026-11-02",
      "leftOn": null,
      "days": [{ "…the day object above…": true }],
      "leaves": [{ "…the leave object below…": true }],
      "statuses": [{ "date": "2026-12-01", "status": "present" }, { "date": "2026-12-02", "status": "absent" }],
      "totals": {
        "workingDays": 26, "workingDaysSoFar": 10, "workingDaysOver": 9, "present": 7, "absent": 1, "late": 2,
        "earlyCheckOut": 0, "leave": 1, "totalWorkedMinutes": 3390, "averageWorkedMinutes": 484, "attendanceRate": 0.875
      }
    }
  ]
}
```

`statuses` has every day of the month. `attendanceRate = (expected − absent) ÷ expected`, `expected = working days over − leave days over` (`null` while nothing is expected). Working days count only while employed. People rules: active users with an account before the month ends, plus anyone with a record or a leave in it. `days` and `leaves` are oldest first.

The daily response is `[{ user, status, day, leave }]` on the same rules.

### Missed check-out

1. **Every night at 00:10** (Asia/Dhaka) a job turns every day still `checked_in` from before today into `missed_checkout` (0 worked minutes, still present). The same happens for a user when they check in or call `/me/blocking`.
2. **Only the last working day before today blocks** (back from yesterday, skipping weekends, holidays, leave and days before joining). If it's `missed_checkout`, check-in answers `409 MISSED_CHECKOUT_PENDING` with `details: { attendanceId, date }`, and `GET /attendance/me/blocking` returns that day. Older missed days never block; an admin fixes those ([correction](#admin-correction)), or the employee may still send a request for them.
3. The employee sends `POST /attendance/checkout-requests`:

   ```json
   { "attendanceId": "0b6c…", "checkOutTime": "18:40", "reason": "Forgot to check out" }
   ```

   `checkOutTime` is `HH:mm` on the missed day (Dhaka), after check-in and after any break started there. `reason` 10–500 characters. The day must be theirs and `missed_checkout`.
4. **Applied at once:** the time goes onto the day (status `checked_out`, a running break closed at that time, minutes and flags worked out again), a `pending` request is opened, every active Admin and Super Admin is notified (`checkout_request_submitted`), and **the employee can check in straight away**. Answers 201 with the [request](#request-object).
5. Review comes after. **Approve** keeps the time (the day isn't touched; `checkout_request_approved` to the employee). **Reject** needs the correct `checkOutTime` (after check-in): it overwrites the day, which is worked out again, and the employee gets `checkout_request_rejected` (`data.priority: "high"`). Only `pending` requests can be decided; nobody decides their own. Leads decide only for their subtree. Bulk approve is Admin and Super Admin only; requests decided meanwhile are skipped.

At most one `pending` request per day, enforced by the database.

#### Request object

```json
{
  "id": "…", "attendanceId": "0b6c…", "user": { "id": "…", "name": "Rahim" }, "date": "2026-12-09",
  "checkInAt": "2026-12-09T04:02:00.000Z", "checkInAddress": null, "checkInLat": 23.78, "checkInLng": 90.4,
  "proposedCheckOutAt": "2026-12-09T12:40:00.000Z", "reason": "Forgot to check out", "status": "pending",
  "finalCheckOutAt": null, "adminComment": null, "decidedBy": null, "decidedAt": null, "createdAt": "…"
}
```

#### Suggestions

`GET /attendance/checkout-requests/suggestions` → `{ "reasons": ["Forgot to check out", "Phone battery died"] }`: the 3 most-used reasons of at most 60 characters across everyone, wordings that differ only in case, spacing or punctuation counted as one, tidied. Text only, never who wrote it.

### Admin correction

`PUT /attendance/days/:userId/:date` (`attendance.edit`): Admins anyone, leads their subtree (else 404). Never your own (`403 ATTENDANCE_SELF_CHANGE`). Any day from account creation to today; creates the day if there is none.

```json
{ "checkIn": "10:05", "checkOut": "18:30", "notes": "Card reader down" }
```

Each field: leave it out to keep, `null` to clear (`checkIn`, `checkOut`, `notes`), a value to set. Times are `HH:mm` that day (Dhaka), not in the future. Clearing check-in → `not_checked_in`; setting a check-out → `checked_out`; clearing it → `checked_in` (a past day becomes `missed_checkout` again at the next nightly run). A check-out needs a check-in and must come after it (`400`); a break that would fall outside the session → `409 BREAK_OUTSIDE_SESSION`; a running break is closed at the new check-out. A month whose payroll is locked → `423 PAYROLL_MONTH_LOCKED`. Audited as `attendance.edit` (entity `user`).

### Leave

An Admin marks a day as leave (BR-11.4): it isn't an absence, so it isn't deducted from pay (BR-9.4). Only for a user in scope (else 404), not before the day their account was created (`400 VALIDATION_ERROR`), not on a day they checked in (`409 DAY_HAS_ATTENDANCE`), not in a locked payroll month (`423`). Future days can be marked. Audited as `attendance.leave_mark` / `attendance.leave_unmark` (entity `user`).

```json
{ "date": "2026-12-10", "reason": "Sick", "markedBy": { "id": "…", "name": "Admin" }, "markedAt": "2026-12-09T04:12:00.000Z" }
```

Working days (weekly off days and holidays) come from [`GET /settings/calendar`](settings-audit.md#work-calendar-f-48-br-115).

### Errors

| Code | When |
|---|---|
| `NOT_TODAY` (422) | `date` isn't today in Asia/Dhaka (check-in, check-out, breaks) |
| `MISSED_CHECKOUT_PENDING` (409) | Check-in while the last working day is a missed check-out. `details: { attendanceId, date }`: show the popup |
| `SELFIE_REQUIRED` (422) · `INVALID_SELFIE` (422) | App request from SO, ASM or RMM without a selfie; any selfie that isn't a JPEG |
| `WEB_ATTENDANCE_NOT_ALLOWED` (403) | SO, ASM or RMM sending check-in, check-out, a break, a reason or a missed check-out request with `X-Client: web`: they use the app |
| `ALREADY_CHECKED_IN` (409) · `NOT_CHECKED_IN` (409) · `ALREADY_CHECKED_OUT` (409) | Second check-in; check-out or break with no check-in today; second check-out, or a break after it |
| `ALREADY_ON_BREAK` (409) · `NOT_ON_BREAK` (409) | Start while on a break; end while not |
| `DAY_NOT_FLAGGED` (409) | A reason for a day that isn't late (or an early check-out) |
| `NOT_MISSED_CHECKOUT` (409) | A request for a day that isn't (or is no longer) a missed check-out |
| `REQUEST_ALREADY_PENDING` (409) · `REQUEST_ALREADY_DECIDED` (409) | A second pending request for the day; deciding a request someone already decided |
| `ATTENDANCE_SELF_CHANGE` (403) | Correcting your own day or deciding your own request |
| `BREAK_OUTSIDE_SESSION` (409) | A correction or a request would leave a break outside the working time |
| `PAYROLL_MONTH_LOCKED` (423) | Correction, rejection or leave in a month whose payroll is locked |
| `DAY_HAS_ATTENDANCE` (409) | Marking leave on a day the user checked in |
| `ATTENDANCE_ID_CONFLICT` (409) | The `id` was used by another user: generate a new UUID |
| `VALIDATION_ERROR` (400) | Bad fields; a check-out not after the check-in; a time in the future |
| `PAYLOAD_TOO_LARGE` (413) | Selfie over 5 MB |

## App implementation

- An **Attendance** screen, plus a check-in / check-out button on the home screen. Every role can record in the app. For SO, ASM and RMM the selfie is mandatory; for Admin and Super Admin offer it but let them skip it. Check-out needs a fresh GPS fix too.
- **At app start, before any other popup,** call `GET /attendance/me/blocking`. When `day` isn't null, show a popup the user **can't close**: "You forgot to check out on <date>", a time field (the date is the missed day) and a reason (at least 10 characters). Show `GET /checkout-requests/suggestions` as one-tap chips while the reason is empty; hide them once it has text; if they fail to load, the form still works. Keep what was typed as a draft until the submit succeeds. After a 201, close the popup: check-in works at once. Also open it on a `409 MISSED_CHECKOUT_PENDING` (its `details` carry the day).
- Open the camera inside the app (front camera); don't offer the gallery. Take a fresh GPS fix at the same moment. Compress to JPEG (≈ 1280 px on the long side is plenty).
- **Online only.** The server stamps its own time, so a mark can't be queued for later: send it at the tap, and on a lost response retry with the same `id` (200 with the stored day). A retry after midnight answers `NOT_TODAY`.
- Breaks: a Start break / End break button while checked in. Check-out closes a running break.
- On a late or early check-out day, offer "Add a reason" (`PUT /attendance/me/days/:date/reason`).
- **SOs only:** location tracking and the inactivity buzzer start at check-in and stop at check-out (D-052). Other roles aren't tracked.
- Show selfies by fetching the endpoint with the bearer token; never cache them on disk longer than needed.
