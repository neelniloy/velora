# Field Activity Tracking

> **Status:** implemented (2026-12-04, live in production); zone exit added 2026-12-05. All tracking pushes are sent, `tracking_config_changed` included (2026-12-04) · Features: F-28 → F-35
> **Read [../mobile/field-tracking.md](../mobile/field-tracking.md) first.** It explains the on-phone logic. This file is the API.

## Who does what

| On the phone | On the server |
|---|---|
| Collect location during working hours | Store pings, keep the last location |
| Ring when a `field_alert_buzzer` for the SO's own alert arrives | Detect **zone exit** (SO outside all their belts, BR-7.7) |
| Run the inactivity timer (works offline) | Detect **signal lost** (no pings) |
| Buzz and vibrate the SO; show "I'm working" / "Acknowledge" | **Escalation:** buzz ASM → RMM → Admins on timeouts |
| Report the alert and the SO's response | Activity log, durations, reports |

## Endpoints

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/tracking/config` | `tracking.ping` | Effective settings for me (same as `/auth/me → tracking`) |
| POST | `/tracking/pings` | `tracking.ping` | Batch upload location fixes |
| POST | `/tracking/alerts` | `tracking.ping` | SO's phone raises an alert (idempotent by `id`) |
| POST | `/tracking/alerts/:id/so-response` | `tracking.ping` | SO answers their own alert |
| POST | `/tracking/alerts/:id/respond` | `tracking.respond` | Manager answers an escalated alert (stops escalation) |
| GET | `/tracking/alerts/mine` | `tracking.ping` | The caller's own alerts (an SO's open ones to answer). Filters: `type`, `status`, `page`, `limit` |
| GET | `/tracking/alerts` | `tracking.view` | Field activity log. Filters: `soId`, `zoneId`, `type`, `status`, `from`, `to`, `page` |
| GET | `/tracking/alerts/stats` | `tracking.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, open, resolved, escalated, salesOfficers, previous }`. `escalated`: reached a manager (level 1+) |
| GET | `/tracking/alerts/:id` | `tracking.view` | Detail including the escalation timeline |
| GET | `/tracking/live` | `tracking.view` | Live map: every SO in scope with their last location (web) |
| GET | `/tracking/route` | `tracking.view` | One SO's route for a day, check-in to check-out (web). Query: `soId`, `date` |
| GET | `/tracking/routes` | `tracking.view` | Every SO in scope on a day, each with their route (web). Query: `date` |
| GET / PUT | `/settings/tracking` | `tracking.settings` | Global defaults |
| GET / PUT / DELETE | `/users/:id/tracking-settings` | `tracking.settings` | Per-SO override (DELETE = back to global) |

### POST /tracking/pings
Send in batches (every 1–5 minutes, or when the network returns). Max 500 per request.
```json
{ "pings": [
  { "recordedAt": "2026-12-10T05:10:00.000Z", "lat": 23.76561, "lng": 90.35892,
    "accuracyM": 12.5, "speed": 0.4, "battery": 64, "isMocked": false }
] }
```
→ `200 { "data": { "accepted": 37, "rejected": 0 } }`. Only `recordedAt`, `lat` and `lng` are required; `battery` is 0–100; `isMocked` defaults to `false`.

- `accepted`: stored, or already stored by an earlier send. Safe to resend: duplicates by `(user, recordedAt)` are ignored.
- `rejected`: dropped, without an error: outside the SO's working hours (plus a 30-minute grace period at each end), at a time the SO wasn't checked in (BR-7.1, D-052), or a phone time more than 7 days old or more than 10 minutes ahead. Don't resend these.
- The newest accepted fix becomes the SO's last location; an older fix sent late never replaces a newer one.
- **Zone exit (BR-7.7):** if the SO is posted to an area with a boundary, each fix is checked against it. Send `accuracyM`: a fix worse than 100 m is not checked. Two accurate fixes in a row outside all the SO's areas open a `zone_exit` alert (started at the first one); the first one back inside resolves it. Sending fixes in time order and promptly keeps this accurate; late fixes are counted in their time order.

### POST /tracking/alerts
```json
{ "id": "uuid-v4-from-phone", "type": "inactivity",
  "startedAt": "2026-12-10T05:20:00.000Z",   // when the 20-minute stationary period began
  "lat": 23.7656, "lng": 90.3589 }
```
`type`: `inactivity` only. `signal_lost` and `zone_exit` are created only by the server. `lat`/`lng` are optional.
→ `201` new / `200` repeat by the same SO, with the alert (detail shape). `409 ALERT_ID_CONFLICT` if the id belongs to another user; `422 CLIENT_TIME_OUT_OF_RANGE` if `startedAt` is more than 7 days old or more than 10 minutes ahead. The server starts the escalation clock **from receipt**, so send it immediately and queue it if offline.

### POST /tracking/alerts/:id/so-response
```json
{ "response": "working", "respondedAt": "2026-12-10T05:41:10.000Z", "note": "With retailer" }
```
`response`: `working` (I'm working) · `acknowledged`. Resolves the alert and stops escalation, with `resolvedAt = respondedAt` (never before `startedAt`). A late response (after escalation started) still resolves it. If a manager resolved it first, the SO's answer is recorded and the alert stays as the manager left it. Answering twice changes nothing (`200`). Only the SO's own alerts (`404` otherwise); same time window as above. Returns the alert.

### POST /tracking/alerts/:id/respond (managers)
```json
{ "action": "acknowledged", "note": "Called him, he's at a shop" }
```
Stops escalation and resolves the alert (`resolvedBy` = the caller, `resolvedAt` = now). Any manager with the SO in their subtree may answer, buzzed or not; Admins any. The SO can't use this route (`403`); an alert outside your subtree is `404`. Answering a resolved alert changes nothing (`200`). Returns the alert.

### GET /tracking/alerts/mine
Only the caller's own alerts, never anyone else's: this is how an SO finds an alert that is still open after the buzzer is gone (app restarted, push missed), then answers it with `so-response`. Same [alert objects](#alert-object) and paging as the list below, newest `startedAt` first. Filters: `type`; `status` (`open` · `resolved`); `page`, `limit` (≤ 100). Any other filter is `400`. Open ones for the SO: `GET /tracking/alerts/mine?status=open`.

### GET /tracking/alerts
Scoped by the SO: managers see their subtree's alerts, Admins all. Newest `startedAt` first, paged (`page`, `limit` ≤ 100). Filters: `soId`; `zoneId` (SOs currently serving a distributor in that zone); `type`; `status` (`open` · `resolved`); `from` / `to` (inclusive Dhaka dates of `startedAt`). List items have no `escalations`; `GET /tracking/alerts/:id` adds them.

### Alert object
```json
{
  "id": "uuid", "type": "inactivity", "status": "resolved",
  "so": { "id": "uuid", "name": "Rahim Uddin", "phone": "01711000000" },
  "zone": { "id": "uuid", "name": "Mohammadpur Belt" },
  "startedAt": "2026-12-10T05:20:00.000Z", "lat": 23.7656, "lng": 90.3589,
  "soResponse": "working", "soRespondedAt": "2026-12-10T05:41:10.000Z",
  "currentLevel": 1, "resolvedAt": "2026-12-10T05:41:10.000Z", "durationS": 1270,
  "escalations": [
    { "level": 1, "user": { "id": "uuid", "name": "ASM Karim" }, "kind": "buzzer",
      "notifiedAt": "2026-12-10T05:45:00.000Z", "respondedAt": null }
  ]
}
```
Also `resolvedBy` (`{ id, name }`, or `null` when the server resolved it: the first ping after a `signal_lost`, or the first ping back inside after a `zone_exit`) and `note`. `status` is `open` or `resolved`. `zone` is the zone of a distributor the SO currently serves, or `null`. `durationS` is `null` while open. `escalations` (detail only) lists level 1 (the SO's manager: `buzzer`; everyone above them: `info`), level 2 (the next manager up: `buzzer`) and level 3 (every active Admin and Super Admin: `buzzer`); a missing or inactive manager's level is skipped.

### GET /tracking/live (web, F-35)
Every active SO in scope (managers: their subtree; Admins: all), by name. Field staff only: tracked roles (`tracking.ping`) below Admin level.
```json
{ "data": [ {
  "so": { "id": "uuid", "name": "Rahim Uddin", "phone": "01711000000" },
  "zone": { "id": "uuid", "name": "Mohammadpur Belt" },
  "location": { "lat": 23.76561, "lng": 90.35892, "recordedAt": "2026-12-10T05:10:00.000Z", "battery": 64 },
  "attendance": "checked_in",
  "openAlert": { "id": "uuid", "type": "inactivity", "startedAt": "2026-12-10T05:20:00.000Z" }
} ] }
```
`location` is the newest stored ping (`null` if none, ever). `attendance` is today's (Asia/Dhaka): `checked_in` · `checked_out` · `absent`. `openAlert` is the newest open alert, or `null`. `zone` as in the alert object. Not a page: one row per SO.

**Live:** after a change the server sends the SO's row, same shape, as the Socket.IO event `tracking:live` to everyone who may see them (the SO's managers up the chain and Admins, with `tracking.view`). Sent when a ping moves the last location, an alert opens or is resolved, and the SO checks in or out. Replace the row by `so.id`; after a reconnect, re-read the list (events aren't replayed). See [notifications.md](notifications.md#live-updates-websocket-d-058).

### GET /tracking/route (web, F-51)
Where one SO went on one business day: `?soId=<uuid>&date=YYYY-MM-DD` (Asia/Dhaka), both required. Any SO in scope, active or not; anyone else (out of scope, not field staff, unknown) is `404 NOT_FOUND`.
```json
{ "data": {
  "so": { "id": "uuid", "name": "Rahim Uddin", "phone": "01711000000" },
  "date": "2026-12-10",
  "checkIn": { "at": "2026-12-10T03:02:00.000Z", "lat": 23.76561, "lng": 90.35892 },
  "checkOut": null,
  "points": [ { "at": "2026-12-10T03:03:00.000Z", "lat": 23.7657, "lng": 90.3590 } ],
  "alerts": [ { "id": "uuid", "type": "inactivity", "status": "resolved",
                "startedAt": "2026-12-10T05:20:00.000Z", "lat": 23.77, "lng": 90.36 } ],
  "stays": [ { "from": "2026-12-10T04:10:00.000Z", "to": "2026-12-10T05:23:00.000Z", "minutes": 73,
               "lat": 23.80712, "lng": 90.36850, "outlet": { "id": "uuid", "name": "Rabbani Store" } } ]
} }
```
`points` are the stored pings from check-in to check-out (to the end of the day while still checked in), oldest first, leaving out fixes worse than 100 m and mocked ones. `alerts` are those that started in the same window, oldest first; `status` as in the alert object. `stays` are the places they stayed (BR-7.11): runs of those points each within 75 m of the run's centre spanning 20 minutes or more, oldest first; `lat`/`lng` is the centre, `to` the last fix there (the latest one while they're still there), `minutes` = `to − from` rounded down. `outlet` is the nearest active outlet within 75 m of the centre among those the caller may see (as `GET /outlets`), else `null`. No check-in that day: `checkIn` is `null` and every list is empty. Not a page: one SO-day is about 500–600 points.

### GET /tracking/routes (web, F-51)
Every SO in scope on one day, for the live map's past-day view: `?date=YYYY-MM-DD`, required. `{ "data": [ …route objects… ] }` by name, each shaped as `GET /tracking/route`. Lists the active SOs in scope plus anyone since deactivated who checked in that day; an SO without a check-in has `checkIn: null` and empty lists. `points` are thinned to at most 300 per SO, evenly spaced, first and last kept; `GET /tracking/route` has them all. `stays` come from every point, before thinning.

### Settings shape (`/settings/tracking`, `/users/:id/tracking-settings`)
```json
{ "workDays": [6,7,1,2,3,4], "workStart": "09:00", "workEnd": "18:00",
  "inactivityMinutes": 20, "radiusM": 50, "pingIntervalS": 60,
  "signalLostMinutes": 15, "escalationTimeoutMinutes": 5 }
```
`escalationTimeoutMinutes` and `signalLostMinutes` are global-only. Override responses include `"source": { "radiusM": "override", "workStart": "global", ... }`.

**Per-SO override** (`/users/:id/tracking-settings`): `PUT` takes any subset of `workDays`, `workStart`, `workEnd`, `inactivityMinutes`, `radiusM`, `pingIntervalS` (same limits as the global settings); `null` puts one field back on the global value. The effective `workStart` must be before the effective `workEnd`, whichever side each comes from (`400 VALIDATION_ERROR`). `DELETE` puts every field back. All three return the SO's effective settings (all eight fields) plus `source`. Only for tracked users (`tracking.ping` below Admin level), else `422 NOT_A_SALES_OFFICER`. Changes are audited (`tracking_override.update` / `.delete`).

## Push messages related to tracking (see [notifications.md](notifications.md))

| `data.type` | Sent to | App does |
|---|---|---|
| `field_alert_buzzer` | Manager at the current escalation level; for `zone_exit`, also the SO at level 0 (`soId` = the user) | **Loud alarm** plus vibration plus full-screen alert. Manager: "Acknowledge" → `/respond`. SO (own alert): "I'm working" / "Acknowledge" → `/so-response` |
| `field_alert_info` | Higher managers (FYI) | Normal notification |
| `field_alert_resolved` | Everyone who was notified (for `zone_exit` the SO too), except whoever resolved it | Stop the alarm if it's ringing; update the list |
| `tracking_config_changed` | The SO when their override changes; every active tracked user when the global settings change (silent) | Re-fetch `/tracking/config` |

## App implementation

Only for users with `tracking.ping` (SOs). The on-phone logic (timers, buzzer, platform limits) is in [../mobile/field-tracking.md](../mobile/field-tracking.md); this is the order of API calls.

1. **Config:** after login read `tracking` from `/auth/me` (or `GET /tracking/config`). Cache it. Fetch it again on the silent `tracking_config_changed` push and on app start.
2. **Working hours, checked in:** track only on `workDays` between `workStart` and `workEnd` (Asia/Dhaka), and only while the SO is checked in ([attendance.md](attendance.md)). Otherwise send nothing and buzz nothing; the server rejects those pings anyway.
3. **Pings:** collect a fix every `pingIntervalS`, keep them in a local queue, and upload in batches with `POST /tracking/pings`. A batch sent again is ignored by the server (one ping per user per phone time), so retrying after a timeout is safe. Without pings for `signalLostMinutes` the server raises **signal lost** on its own.
4. **Inactivity:** if the SO stays within `radiusM` for `inactivityMinutes`, buzz the phone and show "I'm working". Raise the alert with `POST /tracking/alerts` using an `id` (UUID) made on the phone, so a retry never makes a second alert. The SO's answer goes to `POST /tracking/alerts/:id/so-response`. Both work offline: queue them in the outbox ([../mobile/offline-sync.md](../mobile/offline-sync.md)).
5. **Zone exit:** the server decides from the pings; the phone raises nothing. A `field_alert_buzzer` push with `soId` equal to the signed-in user is the SO's own alert (`alertType: zone_exit`): ring like the inactivity alarm with **I'm working** · **Acknowledge** → `POST /tracking/alerts/:id/so-response`. `field_alert_resolved` (the SO walked back in, or a manager answered) stops it.
6. **Managers** (`tracking.respond`): `field_alert_buzzer` plays a loud alarm with a full-screen "Acknowledge"; that button calls `POST /tracking/alerts/:id/respond`, which stops escalation. `field_alert_resolved` stops the alarm if it's still ringing. The activity log is `GET /tracking/alerts` (`tracking.view`), and the timeline is `GET /tracking/alerts/:id`.
7. **Open alerts after a restart:** on app start and on foreground, an SO calls `GET /tracking/alerts/mine?status=open` and shows each one with **I'm working** · **Acknowledge** (`so-response`), so an alert whose buzzer was missed can still be answered.
8. **Settings screens** (`tracking.settings`): global settings (`/settings/tracking`) and the per-SO override (`/users/:id/tracking-settings`) are viewed **and edited** in the app by users with the permission (D-075). Hide them from everyone else.
