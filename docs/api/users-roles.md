# Users, Roles and Permissions

> **Status:** Users and roles implemented (local, not deployed) · Features: F-02, F-03, F-04, F-43

## Users

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/users` | `users.view` | List yourself and your subtree (everyone for Admin and Super Admin), sorted by name. Filters: `status`, `roleId`, `twoFactorPolicy` (`inherit`, `required` or `exempt`), `reportsTo` (direct reports), `search` (name, phone or employee code), `page`, `limit`. A `zoneId` filter comes with the territory module |
| GET | `/users/stats` | `users.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): the list's filters; `{ count, active, pending, inactive, rejected }` |
| GET | `/users/:id` | `users.view` | Detail |
| POST | `/users` | `users.create` | Create a user for a lower role |
| POST | `/users/super-admins` | `security.manage`, and the caller must be a Super Admin | Create another Super Admin with consent (D-072). See [below](#post-userssuper-admins) |
| PATCH | `/users/:id` | `users.update` | Edit name, email, `reportsTo`, `roleId` (still below your level) |
| POST | `/users/:id/approve` | `users.approve` | pending → active. The creator gets a `user_approved` notification |
| POST | `/users/:id/reject` | `users.approve` | pending → rejected. Body `{ "reason": "..." }` |
| POST | `/users/:id/deactivate` | `users.deactivate` | active → inactive. Ends all their sessions at once |
| POST | `/users/:id/activate` | `users.deactivate` | inactive → active |
| DELETE | `/users/:id/two-factor` | `security.reset_2fa` (Super Admin only) | Turns the user's two-factor login off (lost phone and recovery codes) and ends all their sessions → `204`; their next login starts the setup again when it's required of them ([auth.md](auth.md#two-factor-login-f-43-d-027)). Allowed on another Super Admin, never on yourself (`403 FORBIDDEN`). `409 TWO_FACTOR_NOT_ENABLED` when it isn't set up. Audited (`user.reset_2fa`) |
| PUT | `/users/:id/two-factor-policy` | `security.manage` (Super Admin only) | Body `{ "policy": "inherit" \| "required" \| "exempt" }` → the user. `inherit` follows the global setting ([settings-audit.md](settings-audit.md#security-settings-d-064)); `required` and `exempt` override it either way (D-065). Applies at the user's next request, sessions are kept. Allowed on another Super Admin and on yourself. Audited (`user.2fa_policy`) |
| POST | `/users/:id/reset-password` | `users.update` | Body `{ "password": "..." }` (8 to 128 chars). Sets a temporary password, clears a login lockout and ends all their sessions → `204`. The user must change it at next login |

### POST /users
```json
{
  "name": "Rahim Uddin",
  "phone": "01711000000",
  "email": null,
  "password": "Temp@1234",
  "roleId": "uuid",
  "reportsTo": "uuid",
  "employeeCode": "SO-0042"
}
```
- `phone`: 11-digit Bangladesh mobile number (`01[3-9]` + 8 digits). It's the login and can't be changed with PATCH.
- `password`: 8 to 128 characters. It's a **temporary** password: the user must change it at first login (`mustChangePassword`).
- `reportsTo` is required. `email` and `employeeCode` are optional.

→ `201` with the user. `status` is `active` if the creator is Admin or Super Admin, otherwise `pending`, and everyone with `users.approve` gets a `user_pending_approval` notification.

### POST /users/super-admins
The one way to create a user at your own level (D-072). Same fields as `POST /users` without `roleId` and `reportsTo` (the role is Super Admin, with no manager), plus the caller's consent:
```json
{
  "name": "Karim Ahmed",
  "phone": "01811000000",
  "email": null,
  "employeeCode": null,
  "password": "Temp@1234",
  "currentPassword": "<the caller's own password>",
  "reason": "Second owner of the business, needs full control",
  "acknowledged": true
}
```
- `currentPassword`: checked again. Wrong → `401 INVALID_CREDENTIALS` with `details: [{ field: "currentPassword" }]`; it counts toward the login lockout (`429 TOO_MANY_ATTEMPTS`) and is audited (`user.create_super_admin_failed`). It doesn't end the session.
- `reason`: 10 to 500 characters. `acknowledged` must be `true`. Otherwise `400`.
- Caller without the Super Admin role → `403 FORBIDDEN` (even with `security.manage` on a custom role).

→ `201` with the user: `active`, temporary password (`mustChangePassword`), `reportsTo: null`. Audited as `user.create_super_admin` with the reason; every other active Super Admin gets a `super_admin_created` notification (`data.userId`). Like any peer, the new Super Admin can't then be edited or deactivated through the API.

**Who can act on whom.** Every action on another user (`PATCH`, approve, reject, deactivate, activate, reset password) needs that user to be in your scope (otherwise `404`) and to have a **lower** role level than yours (otherwise `403 ROLE_LEVEL_NOT_ALLOWED`). So nobody can change their own account here; use `/auth/change-password`. Status actions return `409 CONFLICT` if the user isn't in the expected status (e.g. approving someone already active).

`PATCH` accepts `name`, `email`, `employeeCode`, `roleId`, `reportsTo`; `email` and `employeeCode` take `null` to clear them. A new role must still be below your level and above the roles of everyone who reports to the user.

User object:
```json
{
  "id": "uuid", "name": "Rahim Uddin", "phone": "01711000000", "email": null,
  "employeeCode": "SO-0042",
  "role": { "id": "uuid", "name": "Sales Officer", "level": 10 },
  "tracked": true,
  "twoFactorEnabled": false,
  "twoFactorPolicy": "inherit",
  "reportsTo": { "id": "uuid", "name": "ASM Karim" },
  "status": "pending",
  "createdBy": { "id": "uuid", "name": "RMM Hasan" },
  "approvedAt": null,
  "lastLoginAt": null,
  "createdAt": "2026-12-05T04:00:00.000Z"
}
```
`twoFactorEnabled`: the user has two-factor login on (D-027). `twoFactorPolicy`: `inherit`, `required` or `exempt` (D-065).

`tracked`: the role has `tracking.ping` and is below Admin level (field staff; Admins hold every permission but aren't tracked), so the user is tracked in the field and can have per-SO tracking settings ([tracking.md](tracking.md)).

Errors: `ROLE_LEVEL_NOT_ALLOWED` (403), `PHONE_TAKEN` (409, `details[0].field` is `phone`), `CONFLICT` (409: email or employee code already used, `details[0].field` says which; or wrong status), `INVALID_MANAGER` (422: `reportsTo` must be an active user in your scope with a higher level), `HIERARCHY_CONFLICT` (422: a role change would put the user at or below someone who reports to them).

## Roles and permissions

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/roles` | `users.view` | Every role, highest level first (not paged; there are few) |
| GET | `/roles/:id` | `roles.manage` | Role plus its sorted permission codes |
| POST | `/roles` | `roles.manage` | Create a custom role → `201` with the role detail |
| PATCH | `/roles/:id` | `roles.manage` | Edit `name`, `level`, `description` (`null` clears it) |
| PUT | `/roles/:id/permissions` | `roles.manage` | Replace the whole permission list `{ "permissions": ["invoices.view", ...] }` |
| DELETE | `/roles/:id` | `roles.manage` | Custom roles that no user has → `204` |
| GET | `/permissions` | `roles.manage` | Catalog `[{ code, group, description }]`, sorted by group then code |

### POST /roles
```json
{ "name": "Supervisor", "level": 30, "description": "Team lead", "permissions": ["users.view", "invoices.view"] }
```
- `name`: 1 to 50 chars, unique regardless of case.
- `level`: integer 1 to 99, and **below your own level**. It places the role in the hierarchy (who can create it, and who it can manage).
- `permissions`: codes from `GET /permissions`, no duplicates; may be empty.

Role object (`GET /roles` items):
```json
{ "id": "uuid", "name": "Supervisor", "level": 30, "isSystem": false, "description": "Team lead", "userCount": 0 }
```
The detail (`GET /roles/:id` and every write) adds `"permissions": ["invoices.view", "users.view"]`.

**Rules.**
- You can only change roles **below your level** (otherwise `403 ROLE_LEVEL_NOT_ALLOWED`), so nobody edits their own role or one above it.
- You can only **add** permissions you hold yourself (otherwise `403 PERMISSION_NOT_GRANTABLE`, `details` lists each code). Removing is always allowed.
- System roles (Super Admin 100, Admin 90, RMM 70, ASM 50, SO 10): the name and level can't change and they can't be deleted (`409 CONFLICT`). Their description and permissions can be edited.
- A custom role's new level must keep every user with it below their manager and above their direct reports (otherwise `422 HIERARCHY_CONFLICT`).
- Deleting a role someone still has → `409 CONFLICT`.
- Permission changes apply on the users' **next request**; no new login is needed. Refresh `/auth/me` to update the app's menus.

Errors: `ROLE_LEVEL_NOT_ALLOWED` (403), `PERMISSION_NOT_GRANTABLE` (403), `CONFLICT` (409: name taken with `details[0].field = "name"`, system role change, role in use), `HIERARCHY_CONFLICT` (422), `VALIDATION_ERROR` (400: unknown permission code, bad level).

## App implementation

- **Create user screen** (shown if `users.create`): role picker lists only roles with a lower level (use `/roles` and filter `level < me.role.level`). Manager picker: `/users?status=active` filtered to higher levels.
- **Pending approvals screen** (shown if `users.approve`): `/users?status=pending` with Approve and Reject buttons. A badge count comes from the same call with `limit=1` (read `meta.total`).
- **My team** (managers): `/users?reportsTo=<me>`, then tap a user to see their subtree.
- **Roles screen** (`roles.manage`): list roles; edit permissions as a checklist grouped by `group` from `/permissions`.
