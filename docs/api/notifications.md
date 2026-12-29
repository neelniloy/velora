# Notifications and Announcements

> **Status:** notifications and announcements implemented (live in production) · Features: F-26, F-27
> Push setup on the phone: [../mobile/push-notifications.md](../mobile/push-notifications.md)

## Notifications (in-app inbox)

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/notifications` | any | Own notifications, newest first. `?unread=true&page&limit` (a page) |
| GET | `/notifications/unread-count` | any | `{ "count": 3 }` |
| GET | `/notifications/stats` | any | The web inbox's stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): `{ count, unread, today, last7Days }` over the types the list shows; days are Dhaka days |
| POST | `/notifications/:id/read` | any | Mark one as read; returns the notification. Someone else's id is `404`. Reading again keeps the first `readAt` |
| POST | `/notifications/read-all` | any | Mark all as read; returns `{ "count": n }` (how many were unread) |

```json
{ "id": "uuid", "type": "target_assigned", "title": "New target for December",
  "body": "Your December targets have been set.", "data": { "month": "2026-12" },
  "readAt": null, "createdAt": "2026-12-01T04:00:00.000Z" }
```

### Notification types and `data` payload (same in push and inbox)

| type | data | Tap opens |
|---|---|---|
| `target_assigned` | `{ month }` | Targets screen |
| `announcement` | `{ announcementId }` | Announcement detail |
| `user_pending_approval` | `{ userId }` | Pending approvals |
| `user_approved` | `{ userId }` | User detail |
| `super_admin_created` | `{ userId }` | User detail (Super Admins only, D-072) |
| `field_alert_buzzer` | `{ alertId, soId, soName, level, alertType }` | Alert screen (alarm) |
| `field_alert_info` | `{ alertId, soId, soName, level, alertType }` | Alert detail |
| `field_alert_resolved` | `{ alertId }` | Alert detail |
| `tracking_config_changed` | `{}` | (silent) re-fetch config |
| `checkout_request_submitted` | `{ requestId, userId, date }` | Missed check-out requests (Admins and Super Admins) |
| `checkout_request_approved` | `{ requestId, date }` | Attendance history |
| `checkout_request_rejected` | `{ requestId, date, priority: "high" }` | Attendance history (an admin set the final time) |
| `leave_submitted` | `{ applicationId, userId }` | The leave request (leave managers who can see the employee) |
| `leave_approved` | `{ applicationId, comment }` | The leave request |
| `leave_rejected` | `{ applicationId, comment, priority: "high" }` | The leave request |

Push messages carry `data` with all values as **strings** (FCM requirement), including `type`, `notificationId`, `title` and `body`. Numbers become strings (`level: "2"`).

Every type above is sent. `field_alert_buzzer` with `level: 0` goes to the SO for a `zone_exit` alert (their own alert; answer with `/so-response`). `field_alert_resolved` goes to everyone buzzed or informed (and the SO, for zone exit), except whoever resolved it. `tracking_config_changed` goes to the SO when their override changes, and to every active tracked user when the global tracking settings change; a save that changes nothing sends nothing.

`tracking_config_changed` is a signal, not a message: it's stored already read and never appears in `GET /notifications` or the unread count.

### Live updates (WebSocket, D-058)

For the web (the app uses FCM). Socket.IO 4 at the API origin, **path `/api/v1/socket.io`**, WebSocket transport. Clients only listen; nothing sent to the server is handled.

```js
const socket = io(API_ORIGIN, { path: '/api/v1/socket.io', transports: ['websocket'], auth: { token: accessToken } })
```

- **Handshake:** the access token goes in `auth.token` (never the URL). It is checked like an HTTP request. A refusal arrives as `connect_error` with `err.data.code`: `UNAUTHENTICATED`, `TOKEN_EXPIRED` (refresh, then reconnect) or `PASSWORD_CHANGE_REQUIRED`. Browsers must come from an allowed origin (`CORS_ORIGINS`).
- **The server closes the socket** (`disconnect` reason `io server disconnect`) when the access token expires and when the session ends (logout, password change on another session, token reuse, deactivation or rejection, password reset). Socket.IO does not reconnect after a server close: the client refreshes its token and connects again, or stops if the session is gone.
- **After any reconnect, re-read** the unread count and lists: events sent while disconnected are not replayed.

| Event | To | Payload |
|---|---|---|
| `notification:new` | The recipient's sockets | The notification, same shape as in `GET /notifications`. Not sent for silent types |
| `notifications:unread` | The user's sockets, after `POST /notifications/:id/read` or `/read-all` | `{ "count": 2 }`, so the user's other tabs update |
| `tracking:live` | Everyone with `tracking.view` who may see the SO, when the SO moves, an alert opens or ends, or they check in or out | One live map row, same shape as in [`GET /tracking/live`](tracking.md#get-trackinglive-web-f-35) |

## Announcements

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/announcements` | any | Those I received or sent, newest first. `?page&limit` (a page) |
| GET | `/announcements/stats` | any | The web page's stat cards over the same announcements: `{ count, thisMonth, sent, received }` (`thisMonth`: since the 1st, Dhaka) |
| GET | `/announcements/:id` | any | Detail. One I neither received nor sent is `404` |
| POST | `/announcements` | `announcements.send` | Send. `201` with the announcement plus `recipientCount` |

```json
// POST /announcements
{ "title": "Eid stock update", "body": "New stock arrives on Sunday.",
  "audience": { "all": false, "roleIds": ["uuid"], "zoneIds": ["uuid"] } }

// Response (list items and detail have no recipientCount)
{ "id": "uuid", "title": "Eid stock update", "body": "New stock arrives on Sunday.",
  "audience": { "all": false, "roleIds": ["uuid"], "zoneIds": [] },
  "sentBy": { "id": "uuid", "name": "Admin" }, "createdAt": "2026-12-04T06:00:00.000Z", "recipientCount": 12 }
```

- `title` 1–120 characters, `body` 1–2000, plain text (keep line breaks when showing it).
- `audience.all: true` sends to every active user and must not list roles or zones. Otherwise give at least one of `roleIds` / `zoneIds` (each id must exist, else `400`): the audience is users with **any** listed role **and** (if zones are given) in **any** listed zone. Someone is in a zone when they currently serve a distributor there, or someone below them does, so a zone's managers get it too.
- Only active users receive it, never the sender. The audience is resolved when it's sent: someone who joins the zone later doesn't get it.
- Each recipient gets an `announcement` notification (inbox and push, `data: { announcementId }`). An audience that matches nobody is `422 NO_RECIPIENTS`, and nothing is stored.
## App implementation

- **Inbox screen:** `GET /notifications?page=1&limit=20`, newest first; an unread dot on rows with `readAt: null`. Tap a row: `POST /notifications/:id/read`, then open the screen from the type table above using `data` (e.g. `target_assigned` opens Targets for `data.month`). "Mark all read" calls `POST /notifications/read-all`.
- **Badge:** `GET /notifications/unread-count` on app start, on resume, and after each push arrives. Reading one or all lowers it; set it from the response instead of guessing.
- **Push:** register the FCM token with `POST /devices` after login and whenever FCM rotates it; `DELETE /devices/:token` on logout ([auth.md](auth.md)). Every `data` value is a string, so parse `level` and similar fields. Handling per type, alarms and iOS limits: [../mobile/push-notifications.md](../mobile/push-notifications.md).
- **Silent `tracking_config_changed`:** show nothing; re-fetch `GET /tracking/config` ([tracking.md](tracking.md)).
- **Announcements:** list `GET /announcements`, detail `GET /announcements/:id` (show `body` with its line breaks). The `announcement` push opens the detail for `data.announcementId`. Show a "New announcement" action only with `announcements.send`: title, message, then Everyone, or roles and/or zones; on `422 NO_RECIPIENTS` say nobody matches and keep the form.
- **The WebSocket above is for the web.** The app relies on FCM, and re-reads the count and lists when it comes to the foreground.
