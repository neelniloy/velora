# Mobile App Implementation Guide

> For the mobile developer. **The app is the complete system**: every role uses it, and everything a role may do is available on the phone.
> Read in this order: [overview.md](overview.md) (what the project is) → this file → [../api/README.md](../api/README.md) (conventions) → [offline-sync.md](offline-sync.md) → [field-tracking.md](field-tracking.md) → [push-notifications.md](push-notifications.md) → [design-guide.md](design-guide.md) (look and feel) → each module doc in [../api/](../api/README.md) as you build it.
> API changes are announced in [../api/changelog.md](../api/changelog.md). **Your work list is [todo.md](todo.md)**: build a row once it says `Ready`.

## Key dates

| Date | Milestone |
|---|---|
| Week 1 (by Dec 9) | **Field-tracking spike on real phones** (Android: Xiaomi or Samsung; iOS: any iPhone). Report what works: background location, locked-screen buzzer, battery use |
| Dec 25 | **V1 launch** |
| Dec 26 → 31 | UAT and fixes |

The whole backend is **live in production** at `https://api.200.97.182.142.sslip.io/api/v1` (since 2026-12-09; demo data until launch, so build and test against it). Every green push to the server's `main` redeploys it within minutes; changes are announced in [../api/changelog.md](../api/changelog.md).

## Recommended stack (your call)

React Native with **Expo** (dev client / prebuild, not Expo Go, because background location needs native config) or **Flutter**. Either works. You'll need:

| Need | React Native (Expo) | Flutter |
|---|---|---|
| Local DB (offline) | `expo-sqlite` / WatermelonDB | `drift` / `sqflite` |
| Secure token storage | `expo-secure-store` | `flutter_secure_storage` |
| Background location | `expo-location` + `expo-task-manager` (or `react-native-background-geolocation`, paid but battle-tested) | `flutter_background_geolocation` (paid) / `geolocator` + foreground service |
| Push | `@react-native-firebase/messaging` + `notifee` (alarm-style notifications, full-screen intent) | `firebase_messaging` + `flutter_local_notifications` |
| UUID | `expo-crypto` `randomUUID()` | `uuid` |
| Network state | `@react-native-community/netinfo` | `connectivity_plus` |
| Error tracking (**required**, D-026) | `@sentry/react-native` | `sentry_flutter` |

**Sentry:** we provide the DSN. Set `sendDefaultPii: false`, attach only the user ID, and never attach location, tokens or request bodies. Include the `X-Request-Id` of the failed API call in the error context.

> The paid background-geolocation plugins (Transistor Software) solve most of the Android OEM-killing and iOS background problems. With the deadline this short, they're worth the licence. Discuss with the client.

## App structure (by permission, never by role name)

```
Login → (twoFactorRequired? → 6-digit code) → (mustChangePassword? → Change password)
      → (!twoFactor.enabled? → two-factor setup screen: no way past it when twoFactor.required (also on any 403 TWO_FACTOR_SETUP_REQUIRED); otherwise, unless twoFactor.skipped, with "Skip for now" → POST /auth/2fa/skip)
      → Home (decided by permissions)
          ├── dashboard.so          → SO Home
          └── dashboard.management  → Management Home
Drawer / tabs (each item shown only if the permission exists):
  New Invoice (invoices.create) · Invoices (invoices.view) · Outlets (outlets.view)
  Targets (targets.view / targets.manage) · Primary Sales (primary_sales.view) · Collections (collections.view)
  Reports & Drill-down (reports.view) · Field Activity (tracking.view)
  Users & Approvals (users.view / users.approve) · Roles (roles.manage)
  Zones & Areas (zones.manage) · Distributors (distributors.manage) · Products (products.manage)
  Announcements · Notifications · Settings (tracking.settings / pricing.manage) · Profile / Change password / Logout
```

### SO Home
- Distributor card (name, zone) from `/auth/me`
- Today: invoice count and value; tap → today's invoices (`/dashboard/so`)
- Month: primary, secondary and collection totals
- Target progress (three bars)
- Big **New Invoice** button
- Sync status chip: "All synced" / "3 pending" / "1 failed"
- Tracking status chip: "Tracking on" / "GPS off!" / "Outside working hours"

### Management Home
- KPI cards from `/dashboard/management`; every number is tappable for drill-down ([../api/dashboard-reports.md](../api/dashboard-reports.md))
- Field card: open alerts, inactive now, signal lost; tap → Field Activity
- Pending approvals badge (if `users.approve`)

## Feature → doc map

| Feature | API doc | Notes |
|---|---|---|
| Login, session, permissions | [auth.md](../api/auth.md) | Token refresh interceptor |
| Users, approvals, roles | [users-roles.md](../api/users-roles.md) | |
| Zones, areas, distributors, SO assignment | [territory.md](../api/territory.md) | Admin screens |
| Products, categories, pricing | [products.md](../api/products.md) | Offline catalog |
| Outlets, invoices | [outlets-invoices.md](../api/outlets-invoices.md) | Offline-first |
| Primary sales, collections | [primary-sales-collections.md](../api/primary-sales-collections.md) | |
| Stock | [stock.md](../api/stock.md) | Available quantity on the order screen |
| Targets | [targets.md](../api/targets.md) | SO read-only |
| Dashboards, drill-down | [dashboard-reports.md](../api/dashboard-reports.md) | One reusable drill-down screen |
| Field tracking, alerts | [tracking.md](../api/tracking.md) + [field-tracking.md](field-tracking.md) | Hardest part |
| Notifications, announcements | [notifications.md](../api/notifications.md) + [push-notifications.md](push-notifications.md) | |
| Own payslips | [payroll.md](../api/payroll.md#own-payslips-app) | Read-only list and detail |

## General rules

1. **Never calculate money.** Display what the server returns. The only exception is the *estimated* total of an unsynced invoice.
2. **Money arrives as strings** (`"1250.00"`). Format for display (Bangladesh format, [D-033](../../../decisions.md): `৳ 1,25,000.00`, dates `DD/MM/YYYY`, 12-hour time in Asia/Dhaka); don't convert to float for math.
3. **Dates:** show in Asia/Dhaka. Send `YYYY-MM-DD` business dates and ISO UTC timestamps as documented.
4. **Errors:** switch on `error.code`, not on `message`. The app is English only, with no translation planned ([D-032](../../../decisions.md)).
5. **Permissions:** hide what the user can't do. A 403 means a UI bug.
6. **Re-fetch `/auth/me` on app foreground.**
7. Send the [device headers](../api/README.md#device-headers) on every request (app version, platform, OS, install ID, model, network type, carrier, time zone, screen). Every action is logged with them.

## Test accounts

You get your own test accounts on production, one per role (Admin, RMM, ASM, and 2 SOs in different zones), **sent to you privately**: never written in this repo. Two-factor login is required for every user by default (D-065); your SO accounts are marked `exempt` until the app has the two-factor screens. Ask for that to be lifted when you build them. Push notifications use the Firebase project **Velora**; you get access to it to register the app and download its config.
