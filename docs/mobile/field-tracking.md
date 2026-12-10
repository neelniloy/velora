# Field Tracking Implementation Guide

> The hardest part of the app. **Do a real-device spike in week 1** and report back. API: [../api/tracking.md](../api/tracking.md). Rules: [../business-rules.md BR-7](../business-rules.md).

## Requirements recap (from the brief)

- Track SO location **only during working hours**.
- Within ~50 m of one spot for 20 minutes → **buzzer and vibration, even in the background or with the screen locked**.
- The timer pauses or resets while the SO is active: taking an order, using the app, or moving.
- Quick actions: **"I'm working"** / **"Acknowledge"**.
- Every alert is logged (time, location, duration).
- Battery-friendly; handle GPS off and weak networks.
- Settings (time limit, radius, working hours) are configurable globally and per SO.

## Config

From `/auth/me → tracking` (or `GET /tracking/config`). Re-fetch on foreground and on the `tracking_config_changed` push.
```json
{ "enabled": true, "workDays": [6,7,1,2,3,4], "workStart": "09:00", "workEnd": "18:00",
  "inactivityMinutes": 20, "radiusM": 50, "pingIntervalS": 60 }
```
`workDays` are ISO weekdays (1 = Mon … 7 = Sun). Times are Asia/Dhaka.

## Lifecycle

```
App start / login (SO with tracking.enabled)
  → request permissions: location "Always" (Android: fine + background; iOS: When-In-Use then Always),
    notifications, (Android) ignore battery optimizations
  → schedule: inside working hours? start tracking : schedule start at next workStart
At workEnd → stop tracking, flush pings
```

Android: run a **foreground service** (type `location`) with a persistent notification ("Field tracking active"). It's required, and it's also what keeps OEMs from killing the app. iOS: `allowsBackgroundLocationUpdates = true`, `pausesLocationUpdatesAutomatically = false`, plus the `location` background mode. Show the blue status bar indicator.

## Inactivity detection (on the phone)

```
state: anchor (lat,lng,time) | null
on each location fix (every pingIntervalS, or distance-filtered):
  if fix.accuracy > 100 m: buffer ping, skip distance logic
  if anchor == null: anchor = fix
  elif distance(anchor, fix) > radiusM: anchor = fix          // moved → reset
  if now - anchor.time >= inactivityMinutes and no open alert: RAISE ALERT
on user activity (invoice/outlet created, app foregrounded, screen interaction in app):
  anchor = current position, time = now                       // reset timer
```

**Raise alert:**
1. Create the alert locally with `id = uuid()`, `startedAt = anchor.time`, `lat`/`lng`. Put it in the outbox and send it immediately.
2. **Ring:** a loud looping alarm sound plus vibration, with a full-screen / high-priority notification that has two actions: **I'm working** · **Acknowledge**.
3. When the SO taps an action: stop the alarm, then queue `POST /tracking/alerts/:id/so-response`, then reset the anchor.
4. If there's no response, keep ringing for 60 seconds, then repeat every 2 minutes until they respond (the server escalates to the ASM in the meantime).

## Platform notes for the buzzer

| | Android | iOS |
|---|---|---|
| Background ring | Notification channel with `IMPORTANCE_HIGH`, custom alarm sound, `USAGE_ALARM` audio attributes, **full-screen intent** (shows over the lock screen) | A local notification with a custom sound (**max 30 s**) and `interruptionLevel = timeSensitive`. Repeat the notification for persistence |
| Bypass silent mode | Alarm audio stream does | **Only with the Critical Alerts entitlement** (apply to Apple early; not guaranteed). Without it, silent mode mutes the sound but vibration still works |
| Libraries | `notifee` (RN) / `flutter_local_notifications` with fullScreenIntent | same |
| Gotchas | Android 14+ needs the `USE_FULL_SCREEN_INTENT` permission; Xiaomi, Oppo and Vivo need "Autostart" plus "No battery restrictions". **Build an onboarding screen that walks the SO through these settings**, with per-brand instructions (see dontkillmyapp.com) | "Always" location needs a clear purpose string; App Review will ask. Public App Store, Critical Alerts applied for (D-046) |

## Pings (for the activity log and signal-lost detection)

- Buffer fixes in local SQLite and upload with `POST /tracking/pings` every **2 minutes** (batch ≤ 500), or right away when the network returns.
- Battery: use `distanceFilter ≈ 20 m` plus a heartbeat every `pingIntervalS`. Use balanced or high accuracy only while tracking; stop entirely outside working hours.
- **GPS turned off** or location permission revoked: show a persistent "Turn on GPS" notification. The server will raise `signal_lost` after 15 minutes without pings and escalate.
- Send `isMocked` (Android `isFromMockProvider`; iOS 15+ `sourceInformation.isSimulatedBySoftware`).

## Zone exit (detected on the server)

The SO is posted to one or more belts (areas drawn on the web map). The server checks every ping against them (BR-7.7); the phone runs no geofence and raises nothing.
- Send `accuracyM` with every fix: fixes worse than 100 m aren't checked.
- On `field_alert_buzzer` with `soId` = the signed-in SO (`alertType: zone_exit`, `level: 0`): ring like the inactivity alarm, text "You are outside your area", actions **I'm working** · **Acknowledge** → `POST /tracking/alerts/:id/so-response` (queued if offline).
- On `field_alert_resolved` for that alert: stop ringing (the SO came back inside, or a manager answered).

## Manager side (ASM, RMM, Admin)

- Escalation buzzer arrives as an FCM data message `type=field_alert_buzzer` → ring the same way as the SO alarm, with a full-screen alert showing the SO's name, minutes inactive and a map pin, plus buttons **Call SO** (phone from the alert) and **Acknowledge** (`POST /tracking/alerts/:id/respond`).
- `field_alert_resolved` → stop the ringing if it's active.
- **Field Activity screen** (`tracking.view`): `GET /tracking/alerts` with filters; detail shows the escalation timeline and location on a map.
- **Settings screen** (`tracking.settings`): global settings plus a per-SO override.

## Spike checklist (week 1, report results to us)

- [ ] Android (Xiaomi/Redmi or Samsung): pings continue for 2 hours with the screen locked and the app swiped away
- [ ] Android: the alarm rings over the lock screen; the full-screen intent shows
- [ ] iOS: background location continues for 2 hours locked
- [ ] iOS: local notification sound and vibration while locked; behavior in silent mode
- [ ] Battery drain per hour on both
- [ ] FCM high-priority data message wakes the app and rings (manager buzzer), on both
