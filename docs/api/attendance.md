# Attendance

> **Status:** check-in, check-out, lists, selfies and leave implemented (local; not deployed yet) · Features: F-46 → F-48 · Rules: [BR-11](../business-rules.md) (D-047, D-053)
> Check-in and check-out are **manual**. In the app each one needs an exact GPS fix and a selfie from the **in-app camera** (never the gallery).

## Endpoints

| Method | Path | Permission | Purpose |
|---|---|---|---|
| POST | `/attendance/check-in` | `attendance.self` | Check in. Body below. 201 new, 200 retry of the same `id` |
| POST | `/attendance/check-out` | `attendance.self` | Check out of the day the `recordedAt` falls on. Same body, its own `id` |
| GET | `/attendance/me` | `attendance.self` | Own days. Filters: `from`, `to`, `status`, `page`, `limit` |
| GET | `/attendance` | `attendance.view` | Days for users in scope (own plus subtree; Admins all). Filters: `userId`, `from`, `to`, `status`, `page`, `limit` |
| GET | `/attendance/stats` · `/attendance/me/stats` | `attendance.view` · `attendance.self` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)) for the two lists above, same filters: `{ days, checkedOut, open, people, previous }` (`open`: checked in, never out) |
| GET | `/attendance/daily` | `attendance.view` | Everyone in scope on one day, with their record or `null` (not checked in). Filter: `date` (default today). A plain array sorted by name, not a page |
| GET | `/attendance/monthly` | `attendance.view` | Everyone in scope over one month with their recorded days (the month grid). Filter: `month` (`YYYY-MM`, default this month). A plain array sorted by name |
| GET | `/attendance/:id/selfie/in` · `/out` | `attendance.self` | The check-in or check-out selfie (`image/jpeg`, `Cache-Control: private, no-store`). Your own, or a subtree member's if you also hold `attendance.view`; otherwise 404 |
| PUT | `/attendance/leave/:userId/:date` | `attendance.manage` | Marks a day as leave, or changes its reason. Body `{ "reason" }` (1–500 characters). Returns the [leave](#leave) |
| DELETE | `/attendance/leave/:userId/:date` | `attendance.manage` | Removes the leave mark. 204; 404 if the day isn't marked |

`from` and `to` are inclusive Dhaka dates (`YYYY-MM-DD`); `status` is `checked_in` (no check-out yet) or `checked_out`.

### Check-in / check-out body

**App:** `multipart/form-data`. **Web** (`X-Client: web`, Admin and Super Admin only): the same fields as JSON, no selfie.

| Field | Type | Notes |
|---|---|---|
| `id` | uuid v4 | Generated on the phone at the tap (D-008). Check-in and check-out each have their own |
| `recordedAt` | ISO 8601 | Phone time it happened. At most 7 days old and 10 minutes ahead (BR-4.4 window) |
| `lat`, `lng` | number | Exact GPS fix taken at the same moment |
| `accuracyM` | number | Metres, ≥ 0 |
| `isMocked` | boolean | Mock-location flag. Stored and shown to managers; not refused |
| `selfie` | file | JPEG, max 5 MB. **Required from the app**; ignored on the web |

### Response

```json
{
  "data": {
    "id": "0b6c…",
    "user": { "id": "…", "name": "Rahim" },
    "date": "2026-12-04",
    "status": "checked_out",
    "checkIn": {
      "at": "2026-12-04T03:01:12.000Z", "lat": 23.7808, "lng": 90.4093, "accuracyM": 8.5,
      "isMocked": false, "source": "app", "hasSelfie": true, "syncedAt": "2026-12-04T03:01:13.204Z"
    },
    "checkOut": { "…same shape…": true }
  }
}
```

`id` is the check-in's id. `checkOut` is `null` until the user checks out.

### Leave

An Admin marks a day as leave (BR-11.4): it isn't an absence, so it isn't deducted from pay (BR-9.4). Only for a user in scope (else 404), not before the day their account was created (`400 VALIDATION_ERROR`) and not on a day they checked in (`409 DAY_HAS_ATTENDANCE`). Future days can be marked. A check-in on a leave day is still accepted and counts as present. Audited as `attendance.leave_mark` / `attendance.leave_unmark` (entity `user`).

```json
{ "date": "2026-12-10", "reason": "Sick", "markedBy": { "id": "…", "name": "Admin" }, "markedAt": "2026-12-09T04:12:00.000Z" }
```

Working days (weekly off days and holidays) come from [`GET /settings/calendar`](settings-audit.md#work-calendar-f-48-br-115).

### Daily response

```json
{
  "data": [
    { "user": { "id": "…", "name": "Karim", "role": "ASM" }, "day": null, "leave": null },
    { "user": { "id": "…", "name": "Rahim", "role": "SO" }, "day": { "…the day object above…": true }, "leave": null }
  ]
}
```

Lists active users who had an account by the end of that day, plus anyone with a record that day (a deactivated user keeps their past rows). Scope as `GET /attendance`: own plus subtree, Admins everyone.

### Monthly response

```json
{
  "data": [
    { "user": { "id": "…", "name": "Karim", "role": "ASM" }, "since": "2026-12-10", "days": [], "leaves": [] },
    { "user": { "id": "…", "name": "Rahim", "role": "SO" }, "since": "2026-11-02", "days": [{ "…the day object above…": true }], "leaves": [{ "…the leave object above…": true }] }
  ]
}
```

Same people rules as daily, over the month: active users with an account before the month ends, plus anyone with a record or a leave in it. `leaves` is oldest first. `days` is oldest first; a date missing from it had no check-in. `since` is the Dhaka date the account was created: days before it aren't absences.

### Errors

| Code | When |
|---|---|
| `SELFIE_REQUIRED` (422) | App request without a `selfie` |
| `INVALID_SELFIE` (422) | The file isn't a JPEG |
| `WEB_ATTENDANCE_NOT_ALLOWED` (403) | `X-Client: web` from anyone but Admin or Super Admin |
| `ALREADY_CHECKED_IN` (409) | A second check-in for the same Dhaka day |
| `NOT_CHECKED_IN` (409) | Check-out with no check-in that day |
| `ALREADY_CHECKED_OUT` (409) | A second check-out for the day |
| `DAY_HAS_ATTENDANCE` (409) | Marking leave on a day the user checked in |
| `ATTENDANCE_ID_CONFLICT` (409) | The `id` was used by another user: generate a new UUID |
| `CLIENT_TIME_OUT_OF_RANGE` (422) | `recordedAt` older than 7 days or more than 10 minutes ahead |
| `VALIDATION_ERROR` (400) | Bad fields, or check-out earlier than the check-in |
| `PAYLOAD_TOO_LARGE` (413) | Selfie over 5 MB |

## App implementation

- An **Attendance** screen, plus a check-in / check-out button on the home screen.
- Open the camera inside the app (front camera); don't offer the gallery. Take a fresh GPS fix at the same moment. Compress to JPEG (≈ 1280 px on the long side is plenty).
- Offline: queue the mark with its `id` and photo and send it when online; `recordedAt` is the phone time it happened. A retry with the same `id` returns 200 with the stored day.
- A check-out belongs to the Dhaka day of its `recordedAt`: one after midnight finds no check-in (`NOT_CHECKED_IN`). The forgotten day stays "checked in" (BR-11.5).
- **SOs only:** location tracking and the inactivity buzzer start at check-in and stop at check-out (D-052). Other roles aren't tracked.
- Show selfies by fetching the endpoint with the bearer token; never cache them on disk longer than needed.
