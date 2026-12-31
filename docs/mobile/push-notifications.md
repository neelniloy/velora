# Push Notifications Guide

> Server side: Firebase Cloud Messaging via `firebase-admin`. API: [../api/notifications.md](../api/notifications.md).

## Setup

1. We create the Firebase project and share `google-services.json` (Android) and `GoogleService-Info.plist` (iOS) with you. For iOS, upload an **APNs auth key** to Firebase (needs the client's Apple Developer account).
2. After login, and on every token refresh: `POST /devices { token, platform }`.
3. On logout: `DELETE /devices/:token`.

## Message format

All pushes are sent as **data messages** (so the app controls how they're displayed and can ring), with `priority: high` (Android) and `apns-priority: 10` / `content-available: 1` (iOS). Non-buzzer types also include a `notification` block so the OS shows them even if the app is killed.

```json
{
  "data": {
    "type": "field_alert_buzzer",
    "notificationId": "uuid",
    "title": "Rahim Uddin inactive 25 min",
    "body": "Mohammadpur Belt · tap to respond",
    "alertId": "uuid", "soId": "uuid", "soName": "Rahim Uddin", "level": "1", "alertType": "inactivity"
  }
}
```
All `data` values are strings. A push may arrive twice (a retried send): dedupe by `notificationId`.

iOS: the buzzer carries an `aps.alert` with `interruption-level: time-sensitive` and `sound: "velora_buzzer.caf"`. Bundle that file in the iOS app (30 s or shorter); without it iOS plays the default sound. Other shown types carry the `notification` block; `tracking_config_changed` is silent (`content-available`, priority 5).

## Handling by type

| type | Foreground | Background or killed |
|---|---|---|
| `field_alert_buzzer` | Full-screen alarm UI plus sound and vibration | Ring via local notification with alarm channel / full-screen intent (Android); time-sensitive notification with 30 s sound (iOS) |
| `field_alert_info`, `field_alert_resolved` | Update in-app lists; resolved stops any ringing | Normal notification |
| `target_assigned`, `announcement`, `user_*` | In-app banner plus inbox badge | Normal notification; tap deep-links (see the table in [notifications.md](../api/notifications.md)) |
| `tracking_config_changed` | Silent: re-fetch config | Silent |

## Inbox

The notification list screen uses `GET /notifications`. The badge uses `GET /notifications/unread-count`. Opening an item calls `POST /notifications/:id/read`.

## iOS limits (tell the client)

Without Apple's **Critical Alerts** entitlement, iOS won't play sound in silent mode or Focus, and a notification sound can't exceed 30 seconds. Time-sensitive notifications break through Focus but not silent mode. Apply for the entitlement early (it's at Apple's discretion).
