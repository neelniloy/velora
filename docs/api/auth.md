# Auth

> **Status:** implemented (local; not on staging yet) · Features: F-01, F-04, F-43
> Exact field shapes: Swagger, tag `auth`. This page keeps the flows and app behavior.

| Method | Path | Auth | Permission | Purpose |
|---|---|---|---|---|
| POST | `/auth/login` | none | none | Log in |
| POST | `/auth/refresh` | none | none | Get a new token pair |
| POST | `/auth/logout` | yes | none | End this session |
| GET | `/auth/me` | yes | none | Current user, permissions, scope, assignments, tracking config |
| POST | `/auth/change-password` | yes | none | Change own password |
| POST | `/auth/2fa/verify` | none | none | Second login step: the code from the authenticator app |
| POST | `/auth/2fa/setup` | yes | none | Start two-factor setup: secret and QR code |
| POST | `/auth/2fa/enable` | yes | none | Turn two-factor login on with a code; returns recovery codes |
| POST | `/auth/2fa/recovery-codes` | yes | none | Replace the recovery codes (needs a code) |
| POST | `/devices` | yes | none | Register or refresh a push token |
| DELETE | `/devices/:token` | yes | none | Unregister a push token (on logout) |

## POST /auth/login
```json
// request
{ "phone": "01711000000", "password": "secret123" }
```
`phone`: spaces, dashes and a leading `+88` / `88` are ignored (BR-1.13), so `+8801711000000` logs in as `01711000000`.
```json
// 200
{
  "data": {
    "accessToken": "eyJ...",
    "refreshToken": "Xq3v...",        // mobile only; web gets an httpOnly cookie instead (send header X-Client: web)
    "accessTokenExpiresIn": 900,
    "mustChangePassword": false,
    "user": { /* same shape as GET /auth/me */ }
  }
}
```
Errors: `INVALID_CREDENTIALS` (401, same for an unknown phone and a wrong password), `ACCOUNT_PENDING` (403), `ACCOUNT_INACTIVE` (403), `TOO_MANY_ATTEMPTS` (429: 5 failures in 15 minutes lock the account for 15 minutes; the 5th failure already answers 429), `TOO_MANY_REQUESTS` (429: more than 20 logins in a minute from one IP address, counted together with `2fa/verify`; `details.retryAfterSeconds` says how long to wait. Many SOs behind one mobile network's address may share it).

`ACCOUNT_PENDING` and `ACCOUNT_INACTIVE` are only returned when the password is right.

When the user has two-factor login on, a correct password returns a challenge instead of tokens (next section).

## Two-factor login (F-43, D-027)
An authenticator app (Google Authenticator, Microsoft Authenticator, Authy, 1Password…) shows a 6-digit code that changes every 30 seconds. **It's required of every user by default, SOs on the app included (D-065).** A Super Admin can turn the global requirement off, and can mark one user *required* or *exempt* whatever the global setting says ([settings-audit.md](settings-audit.md#security-settings-d-064), [users-roles.md](users-roles.md)). `GET /auth/me` → `twoFactor.required` is the result for this user. **Only when it isn't required does the user choose:** after login, when `required: false, enabled: false, skipped: false`, offer the setup with a "Skip for now". **Skip** = `POST /auth/2fa/skip` (no body) → `204`: `twoFactor.skipped` becomes `true` and logins stop asking, on every device (`403 TWO_FACTOR_SETUP_REQUIRED` while required; `409 TWO_FACTOR_ALREADY_ENABLED` if it's on). They may still turn it on later from a menu, and off again with a code; turning it off also counts as skipped. A Super Admin reset clears `skipped`, so they're asked again. When it's required there's no choice (next section).

### Login with a code
1. `POST /auth/login` with the right password returns:
   ```json
   { "data": { "twoFactorRequired": true, "challengeToken": "Jx8…", "expiresIn": 300 } }
   ```
   No tokens yet. Keep `challengeToken` in memory only.
2. `POST /auth/2fa/verify` (send `X-Client: web` on the web, as for login):
   ```json
   { "challengeToken": "Jx8…", "code": "123456" }       // or { "challengeToken": "Jx8…", "recoveryCode": "7K3QD-M9XWP" }
   ```
   Returns the normal login response (`200`, same shape as `POST /auth/login`).

- Each code works once; the one before and after the current one is also accepted (phone clock drift).
- A recovery code works once; dashes, spaces and case are ignored. Send `code` **or** `recoveryCode`, not both.
- Errors: `INVALID_TWO_FACTOR_CODE` (401: wrong or already used; ask again with the same challenge), `TWO_FACTOR_CHALLENGE_EXPIRED` (401: over 5 minutes, already used, or 2FA was reset; go back to the password step), `TOO_MANY_ATTEMPTS` (429: wrong codes count toward the same 5-in-15-minutes lockout as wrong passwords; logging in again doesn't reset it), `TOO_MANY_REQUESTS` (429: the per-IP limit shared with login).

### Setup (first login of a required user)
Until the user has turned it on, their login works but the session is restricted: `GET /auth/me` shows `twoFactor.required: true, enabled: false`, and every route except `/auth/me`, `/auth/logout`, `/auth/change-password`, `/devices` and the two below answers **`403 TWO_FACTOR_SETUP_REQUIRED`**; the socket is refused with the same code. A temporary password is changed first (`PASSWORD_CHANGE_REQUIRED` takes precedence). **App:** after login (and the password change), when `required && !enabled`, show the setup screen and nothing else; also go there on any `403 TWO_FACTOR_SETUP_REQUIRED`, which an already logged-in user gets as soon as a Super Admin makes it required.

1. `POST /auth/2fa/setup` (no body) →
   ```json
   { "data": { "secret": "JBSWY3DP…", "otpauthUri": "otpauth://totp/Velora%3A01711000000?secret=…", "qrCode": "data:image/png;base64,…" } }
   ```
   Show `qrCode` as an image to scan, and `secret` for typing in by hand. Calling it again replaces a secret not yet enabled. `409 TWO_FACTOR_ALREADY_ENABLED` if it's on.
2. `POST /auth/2fa/enable { "code": "123456" }` with the code the app now shows →
   ```json
   { "data": { "recoveryCodes": ["7K3QD-M9XWP", "…10 in all"] } }
   ```
   **Show the recovery codes once** and ask the user to keep them safe (they're never shown again). This session continues with full access; **every other session of the user ends**. Errors: `INVALID_TWO_FACTOR_CODE` (401, counts toward the lockout), `TWO_FACTOR_SETUP_NOT_STARTED` (409).

### Recovery codes
`POST /auth/2fa/recovery-codes { "code": "123456" }` → `{ "recoveryCodes": [...] }`: 10 new codes; the old ones stop working. `GET /auth/me` shows how many are left (`twoFactor.recoveryCodesLeft`). Errors as for enable, plus `TWO_FACTOR_NOT_ENABLED` (409).

### Turn off
`POST /auth/2fa/disable { "code": "123456" }` → `204`. Turns the caller's own two-factor login off: the secret and recovery codes are deleted, and the next login needs only the password. Only when `twoFactor.required` is false (hide the option otherwise): else `403 FORBIDDEN`. Other sessions stay. Errors as for recovery codes (`INVALID_TWO_FACTOR_CODE` counts toward the lockout; `TWO_FACTOR_NOT_ENABLED` 409). Audited as `auth.2fa_disabled`.

### Lost phone
Another Super Admin resets it (`DELETE /users/:id/two-factor`, [users-roles.md](users-roles.md)); the user's sessions end and their next login starts the setup again when it's required of them. Nobody can reset their own.

## POST /auth/refresh
```json
{ "refreshToken": "Xq3v..." }   // web: empty body plus header X-Client: web, the cookie is used
```
Returns the same shape as login, with a **new** refresh token. **Replace the stored one immediately**: the old one is now invalid. Presenting an old one again is treated as theft and **ends that login session** (its refresh and access tokens all stop working). Any failure is `401 UNAUTHENTICATED`: go to the login screen.

- Never refresh twice in parallel. Queue requests while one refresh runs (mobile), and on the web serialize across tabs (Web Locks API), or the second call counts as reuse.
- A session ends **7 days after login**, however often it refreshes (D-066): the refresh then returns `401`, so go to the login screen. Refreshing never shortens it either.

## POST /auth/logout
No body. → `204`. Ends the session of the access token used: its access token stops working at once and its refresh token is revoked (web: the cookie is cleared). Call `DELETE /devices/:token` first so this phone stops getting pushes. If logout itself fails with 401, just clear local data.

## GET /auth/me
```json
{
  "data": {
    "id": "uuid",
    "name": "Rahim Uddin",
    "phone": "01711000000",
    "email": null,
    "employeeCode": "SO-0042",
    "avatarUrl": "/avatars/3f2a…-….webp",
    "role": { "id": "uuid", "name": "Sales Officer", "level": 10 },
    "permissions": ["dashboard.so", "invoices.create", "invoices.view", "outlets.create", "targets.view", "tracking.ping"],
    "reportsTo": { "id": "uuid", "name": "ASM Karim" },
    "company": { "id": "uuid", "name": "Velora", "logoUrl": "/logos/9c1d…-….webp" },
    "workHours": {
      "shift": { "id": "uuid", "name": "Evening" },
      "officeStart": "14:00",
      "lateThreshold": "14:15",
      "earlyCheckOutThreshold": "22:00",
      "officeClose": "22:00"
    },
    "scope": {
      "zones": [{ "id": "uuid", "name": "Mohammadpur Belt" }],
      "areas": [{ "id": "uuid", "name": "Mohammadpur" }]
    },
    "distributors": [
      { "id": "uuid", "name": "ABC Traders", "code": "D-001", "zone": { "id": "uuid", "name": "Mohammadpur Belt" } }
    ],
    "tracking": {
      "enabled": true,
      "workDays": [6, 7, 1, 2, 3, 4],
      "workStart": "09:00",
      "workEnd": "18:00",
      "inactivityMinutes": 20,
      "radiusM": 50,
      "pingIntervalS": 60
    },
    "mustChangePassword": false,
    "twoFactor": { "required": false, "enabled": false, "recoveryCodesLeft": 0 },
    "sessionExpiresAt": "2026-12-17T05:00:00.000Z",
    "serverTime": "2026-12-10T05:30:00.000Z"
  }
}
```
- `company` (D-082): who employs the user. **Show its name and logo** in the app (splash after login, header, drawer). `logoUrl` is relative to the API base like `avatarUrl`; `null` means no logo: show the name. Two companies share one app and one login.
- `workHours` (BR-11.15): the hours their late and early flags follow, `HH:mm` Asia/Dhaka. `shift` is `null` when they work the office hours. Show them on the Attendance screen ("Your hours 14:00–22:00, late after 14:15").
- `distributors` holds the SO's current assignments (empty for non-SOs). An SO may have several (D-039); if so, show a picker. An ended assignment drops out at once.
- `tracking.enabled` is true only for users who are tracked (SOs: `tracking.ping` below Admin level). Admins hold `tracking.ping` too but get `false`: don't track them.
- `scope` lists the zones and areas of the current distributor assignments of the user and everyone under them. Admin and Super Admin get every active zone and area.
- `mustChangePassword` is also here, so the app can force the change-password screen at start-up.
- `twoFactor.required && !twoFactor.enabled`: force the two-factor setup screen (after any password change).
- `sessionExpiresAt`: when this login session ends and the user must log in again (7 days after login, D-066). Show it on the profile screen. `null` only if the session has just been ended.

## POST /auth/change-password
```json
{ "currentPassword": "old", "newPassword": "newSecret1" }
```
→ `204`. This session stays logged in; every other session of the user ends at once. New password: 8 to 128 characters, different from the current one. Errors: `INVALID_CREDENTIALS` (401, wrong current password; counts toward the login lockout), `TOO_MANY_ATTEMPTS` (429), `VALIDATION_ERROR` (400).

## Temporary password
After an admin creates a user or resets a password, `mustChangePassword` is `true`. Until the password is changed, only `GET /auth/me`, `POST /auth/change-password`, `POST /auth/logout` and `/devices` work; every other endpoint answers `403 PASSWORD_CHANGE_REQUIRED`.

## POST /devices
```json
{ "token": "<FCM token>", "platform": "android" }   // android | ios | web
```
→ `204`. Call it after login, and whenever FCM gives you a new token. A token already registered to another user moves to the caller (shared phone).

## DELETE /devices/:token
→ `204`. Removes the caller's own token; any other token is silently ignored.

## App implementation

1. **Login screen:** phone and password, then `POST /auth/login`. Store `refreshToken` in **secure storage** (Keychain / Android Keystore via `expo-secure-store`, `flutter_secure_storage` or similar). Keep `accessToken` in memory.
2. If `mustChangePassword` is set, force the change-password screen (the server blocks everything else with `403 PASSWORD_CHANGE_REQUIRED`).
3. **Two-factor:** if login returns `twoFactorRequired`, show a "6-digit code" step (with a "use a recovery code" option) and call `POST /auth/2fa/verify`. If `user.twoFactor.required && !user.twoFactor.enabled`, force the setup screen: QR code, then the code, then show the recovery codes once. Admins normally do this on the web; the app only needs it if an Admin logs in on a phone first.
4. Map the error `code` to friendly messages ("Your account is waiting for admin approval").
5. **HTTP client interceptor:** on 401 `TOKEN_EXPIRED`, call refresh **once** (queue other requests while refreshing), then retry. On any other 401 (`UNAUTHENTICATED`: the session was ended), or if refresh fails, clear storage and go to the login screen.
6. **App start:** if a refresh token is stored, call refresh, then `/auth/me`, then the role-based home. If you're offline, use the cached `/me` (the user was already logged in) and refresh when back online.
7. Cache `/auth/me` and **re-fetch it on app foreground** (permissions, assignment or tracking settings may change).
8. **Role-based home**, decided by permissions:
   - `dashboard.so`: SO home (distributor card, today's invoices, targets, New Invoice button)
   - `dashboard.management`: management home (KPIs, drill-down)
9. Register the FCM token (`POST /devices`) after every login and on token refresh.
