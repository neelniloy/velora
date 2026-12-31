# Offline Sync Guide

> Goal (from the brief): **orders can be taken with no internet, saved on the phone, and synced automatically when back online, with no duplicates.**

## What works offline

| Works offline | Needs network |
|---|---|
| Create outlets and invoices | Dashboards (shows the last loaded copy) |
| Browse the cached product catalog, outlets, own targets, own invoice history | Reports, drill-down |
| Inactivity timer and buzzer | Admin and manager actions (create users, set targets, …) |
| Queue location pings and field alerts | Login (first time) |

## Local storage

Use a real local DB (SQLite), not key-value storage.

| Table | Source | Refresh |
|---|---|---|
| `products`, `categories` | `GET /products?limit=0`, `/categories` | Delta with `updatedSince` on foreground and every 30 minutes |
| `outlets` | `GET /outlets?distributorId=<mine>&limit=0` | Delta with `updatedSince` |
| `me` | `GET /auth/me` | On login and every foreground |
| `targets` | `GET /targets/me?month=` | After sync and on push |
| `invoices` | Own created ones plus the last 30 days from the server | After sync |
| `outbox` | Things created on the phone | Drained by the sync worker |
| `ping_buffer` | Location fixes | Drained by the ping uploader |

## The outbox pattern

Every offline-creatable record (outlet, invoice, alert, alert response) is written to its local table **and** to `outbox`:

```
outbox: id (same UUID as the record), kind (outlet|invoice|alert|alert_response),
        payload (JSON), status (pending|sending|failed), attempts, lastError, createdAt
```

### Rules
1. **Generate the UUID once, at creation time**, and never regenerate it on retry. This is what prevents duplicates: the server returns the existing record (`200`) if it already has that ID.
2. **Order matters:** send `outlet`s first, then `invoice`s, then `alert`s, then `alert_response`s. Within each kind, oldest first.
3. **Triggers:** the network comes back, the app comes to the foreground, a record is created while online, and a periodic background task (every ~15 minutes, best effort).
4. **Results:**
   | Response | Action |
   |---|---|
   | 200 / 201 | Replace the local record with the server's version (e.g. `invoiceNo`, final total); delete the outbox row |
   | Network error / 5xx / 429 | Keep `pending`; retry with backoff (5 s, 30 s, 2 min, 10 min, …) |
   | 401 | Refresh the token, then retry |
   | 4xx with a business `code` | `failed`; show it in a "Needs attention" list with the reason; the SO can edit and resend or delete |
5. **One sync worker at a time** (a mutex). A crash mid-send is fine: on restart, `sending` goes back to `pending`, and the server's idempotency handles the rest.
6. Keep `clientCreatedAt` as the time the SO saved the invoice, not the sync time. The server uses it for the business date. Automatic retries never change it. **One exception:** when the SO edits an order refused with `STOCK_INSUFFICIENT` and saves it again, send a new `clientCreatedAt` (now) and the same `id`: it's a new order decision, and with the old time the server would take it for an offline order and skip the stock check (BR-12.4).

## Showing state to the SO

- Unsynced invoices appear at the top of history with a **"Pending sync"** badge and an **"Estimated total"**.
- After sync, the server total replaces it. If it differs (a price changed while offline), show the new total. That's expected and the server is correct (D-009).
- A home-screen chip shows pending and failed counts. Tapping it opens the outbox list with a **Sync now** button.

## Delta sync for reference data

```
GET /products?updatedSince=2026-12-10T05:00:00.000Z&includeInactive=true&limit=0
→ data: [changed products], meta: { serverTime: "2026-12-10T07:40:00.000Z" }
```
Upsert each item; delete locally if `isActive: false`. Save `meta.serverTime` as the next `updatedSince`. **Use the server's time, not the phone's clock.**

## Edge cases

| Case | Handling |
|---|---|
| Phone clock wrong | The server rejects `clientCreatedAt` more than 10 minutes in the future → `failed` with `CLIENT_TIME_OUT_OF_RANGE`. Compare the phone clock with `/auth/me → serverTime` at login and warn if it's off by more than 5 minutes |
| Product deactivated while offline | `PRODUCT_INACTIVE` → the SO edits the order |
| Distributor ran out while offline | Accepted with `stockShort: true` once it syncs more than 5 minutes after it was taken (BR-12.4); sent sooner, `STOCK_INSUFFICIENT` → the SO lowers the quantities |
| SO reassigned to another distributor while offline | `DISTRIBUTOR_NOT_ASSIGNED` → show it; admin resolves |
| App uninstalled with unsynced data | Data lost. Warn on logout if the outbox isn't empty, and **block logout** until it's synced (or the user explicitly confirms the loss) |
| Order older than 7 days | Rejected. Sync often |
