# Leave

> **Status:** implemented (live in production) · Feature: F-53 · Module: `leave` · Rules: [BR-13](../business-rules.md#br-13-leave-f-53-d-080)
> Leave types with a yearly allowance, a balance per person, type and year, and applications an admin approves or rejects. **Approval marks the days as leave in attendance and recalculates the person's open payslips**, so a day already deducted as absent is paid back.

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/leave/types` | `leave.apply` or `leave.manage` | Active types in order (managers: `includeInactive=true`, plus `usageCount`) |
| GET | `/leave/types/:id` | `leave.apply` or `leave.manage` | One type (an inactive one: managers only) |
| POST | `/leave/types` | `leave.manage` | Create a type (201) |
| PATCH | `/leave/types/:id` | `leave.manage` | Change any field |
| DELETE | `/leave/types/:id` | `leave.manage` | Delete an unused type (204; `LEAVE_TYPE_IN_USE` otherwise) |
| GET | `/leave/balance` | `leave.apply` or `leave.manage` | Own balance per active type for a year (managers: `userId`) |
| GET | `/leave/applications/mine` | `leave.apply` | Own requests, newest first |
| GET | `/leave/applications/mine/stats` | `leave.apply` | Own counts for the stat cards |
| POST | `/leave/applications` | `leave.apply` | Apply (multipart, 201) |
| PATCH | `/leave/applications/:id` | `leave.apply` | Edit own pending request (multipart) |
| POST | `/leave/applications/:id/cancel` | `leave.apply` | Cancel own request |
| GET | `/leave/applications/:id` | owner, or `leave.manage` in scope | One request |
| GET | `/leave/applications/:id/attachments/:attachmentId` | owner, or `leave.manage` in scope | Download a document |
| GET | `/leave/applications` | `leave.manage` | Everyone's requests in scope |
| GET | `/leave/applications/stats` | `leave.manage` | Counts in scope |
| POST | `/leave/applications/:id/approve` | `leave.manage` | Approve with a comment |
| POST | `/leave/applications/:id/reject` | `leave.manage` | Reject with a comment |
| GET | `/leave/summary` | `leave.manage` | Every person in scope × every active type |

**Who sees what:** every role has `leave.apply`: their own requests and balance only. `leave.manage` (Admin and Super Admin by default) sees everyone; a custom role given it sees its subtree. Someone else's request is `404`, never `403`. **Nobody decides their own request** (`LEAVE_SELF_DECISION`): an Admin's leave is decided by another Admin or a Super Admin.

## Leave types

```json
// GET /leave/types
{ "data": [
  { "id": "uuid", "name": "Sick", "totalDays": 14,
    "requiresDocuments": true, "documentsFromDays": 2, "allowPastDates": true,
    "description": null, "isActive": true, "sortOrder": 0, "updatedAt": "2026-12-22T05:00:00.000Z" }
] }
```
Managers also get `usageCount` (applications of any status); delete is possible only at 0.

`POST /leave/types` body: `name` (1–100, unique whatever the case, else `409 CONFLICT`), `totalDays` (1–365), and optional `requiresDocuments` (default `false`), `documentsFromDays` (1–365, default 1: documents are required only for leave at least this long), `allowPastDates` (default `false`: may the first day be before today), `description` (≤ 500), `isActive` (default `true`). `PATCH` takes any subset. **A new `totalDays` reaches only balances created afterwards.**

## GET /leave/balance

`?year=2027` (default this year, Asia/Dhaka) `&userId=` (leave managers, someone in scope; else `404`). One row per **active** type; a missing balance is created at the type's allowance on the way.

```json
{ "data": [
  { "leaveType": { "id": "uuid", "name": "Casual" }, "year": 2027,
    "totalAllowed": 10, "carryForward": 0, "used": 3, "available": 7, "pending": 2 }
] }
```
`available = totalAllowed + carryForward − used`. `pending` is the days in pending requests of that type and year: **they don't hold days back** (approval is the check). Leave resets every year: `carryForward` is always 0, and past years stay readable with `year` (D-083), so warn the user when `pending + new request > available`.

## POST /leave/applications

`multipart/form-data` (or JSON without files): `leaveTypeId`, `startDate`, `endDate` (`YYYY-MM-DD`, both included), `reason` (10–1000), and up to **5** files in `attachments` (PDF, DOC, DOCX, JPEG, PNG, WEBP; **5 MB each**; the type is read from the file's bytes).

- `days` = calendar days from first to last, **weekends and holidays included**. `year` = the first day's year. **Each day counts against its own year's balance:** 30 Dec to 3 Jan takes 2 days from the old year and 3 from the new one, and both must have enough.
- Refused with: `LEAVE_TYPE_INACTIVE` (400), `LEAVE_PAST_DATE` (400, first day before today and the type doesn't allow it), `VALIDATION_ERROR` (last day before first, over 366 days, short reason), `LEAVE_INSUFFICIENT_BALANCE` (400, *"Insufficient leave balance. Available: X days, Requested: Y days"*; for a leave crossing 31 December *"Insufficient leave balance for 2027. Available: …"*, with that year's days), `LEAVE_OVERLAP` (409, a pending or approved request of yours shares a day), `LEAVE_DOCUMENTS_REQUIRED` (400, the type requires documents and `days ≥ documentsFromDays`), `INVALID_ATTACHMENT` (400), `PAYLOAD_TOO_LARGE` (413, a file over 5 MB), `400` for a 6th file.
- Leave managers who can see you get `leave_submitted`.

Response (`201`), the application:

```json
{ "data": {
  "id": "uuid",
  "user": { "id": "uuid", "name": "Rahim", "employeeCode": "E-104", "avatarUrl": "/avatars/….webp", "role": "SO" },
  "leaveType": { "id": "uuid", "name": "Sick" },
  "startDate": "2027-03-04", "endDate": "2027-03-05", "days": 2, "year": 2027,
  "reason": "Fever, doctor advised rest",
  "status": "pending",
  "adminComment": null, "decidedBy": null, "decidedAt": null,
  "cancelledAt": null, "cancelReason": null,
  "attachments": [ { "id": "uuid", "originalName": "prescription.pdf", "mimeType": "application/pdf", "size": 81234, "createdAt": "…" } ],
  "createdAt": "2027-03-04T04:12:00.000Z", "updatedAt": "…"
} }
```
`status`: `pending` → `approved` | `rejected` (a manager), or `cancelled` (you). `createdAt` is when it was applied for. `user.role` stands in for a department.

## PATCH /leave/applications/:id

Own request, **pending only** (`LEAVE_NOT_PENDING`, 409). Multipart, any subset of `leaveTypeId`, `startDate`, `endDate`, `reason`, new files in `attachments`, and `keepAttachmentIds`: a JSON array (as text) of the current attachment ids to keep. Leave it out to keep them all; `[]` removes them all. Kept + new ≤ 5. New dates or a new type go through the past-date, overlap (this request left out) and document checks; the balance isn't checked again.

## POST /leave/applications/:id/cancel

Body `{ "reason"?: "1–500" }` (default *"Cancelled by employee"*). Own request: `pending`, or `approved` with the first day after today. An approved one gives its days back. Otherwise `LEAVE_NOT_CANCELLABLE` (409): *"Cannot cancel approved leave that has already started"*, or a rejected or cancelled request. **Ask the user to confirm first.**

## Lists

`GET /leave/applications/mine` and (managers) `GET /leave/applications`: `status` (`pending` · `approved` · `rejected` · `cancelled` · `all`), `leaveTypeId`, `year` (`YYYY` or `all`; **default this year**; a leave with any day in the year is included, so one crossing 31 December is in both), `search`, `page`, `limit` (max 100). Own list: `search` matches the reason or the type's name. Managers' list adds `userId` and `roleId`; `search` matches the employee's name or code, or the reason. Newest applied first. `{ data: [application], meta: { page, limit, total } }`.

`GET /leave/applications/mine/stats` and `/leave/applications/stats`: `?year=` as above.

```json
{ "data": { "pending": 1, "approved": 4, "rejected": 0, "cancelled": 1, "upcoming": 2 } }
```
`upcoming` = approved and not started yet.

## Approve and reject

`POST /leave/applications/:id/approve` and `/reject`, body `{ "comment": "…" }`: **required for both** (1–1000, `VALIDATION_ERROR` *"Admin comment is required"*). Pending only (`LEAVE_NOT_PENDING`). Never your own (`LEAVE_SELF_DECISION`, 403).

Approval, in one transaction:
1. Takes each year's days off that type's balance for that year, only if every year has enough left: otherwise `LEAVE_INSUFFICIENT_BALANCE` (*"Employee has insufficient leave balance"*) and the request stays pending. Two approvals at once can't both spend the same days.
2. Marks every day as leave in attendance (a day already marked by hand stays as it was).
3. Recalculates the person's payslip in each month of the leave that has a payroll run: an absence deducted for one of those days is paid back. If that payslip is **locked**, the approval is refused with `PAYROLL_MONTH_LOCKED` (423) and nothing changes: a Super Admin unlocks it first.

The employee gets `leave_approved` or `leave_rejected` (high priority), with the comment in `data`.

## GET /leave/applications/:id/attachments/:attachmentId

The file, as a download (`Content-Disposition: attachment`, `Cache-Control: private, no-store`). Owner or a leave manager in scope; else `404`.

## GET /leave/summary

`?year=` (default this year) `&roleId=` `&companyId=` (D-082) `&search=` (name or employee code). Every **active** person in scope against every **active** type. A person without a balance yet shows the type's allowance with 0 used. Creates nothing.

```json
{ "data": {
  "year": 2027,
  "leaveTypes": [ { "id": "uuid", "name": "Casual" } ],
  "rows": [ { "user": { "id": "uuid", "name": "Rahim", "employeeCode": "E-104", "avatarUrl": null, "role": "SO" },
              "balances": [ { "leaveTypeId": "uuid", "total": 10, "used": 3, "available": 7 } ],
              "total": 10, "used": 3, "available": 7 } ]
} }
```
`total` = allowed + carry forward.

## App implementation

A **Leave** screen for every user ([todo.md](../mobile/todo.md) M-04):

1. **Balance cards** from `GET /leave/balance`: name, *used of total* bar, available days, and *Apply* preset to the type (disabled at 0 available). No types: *"HR hasn't set up any leave types."*
2. **Stat row** from `GET /leave/applications/mine/stats`: days available (sum of `available`), days used (sum of `used`), waiting for approval (`pending`), coming up (`upcoming`).
3. **My requests** from `GET /leave/applications/mine`: status tabs, year filter, pull to refresh. Each row: type name, dates (one date for a 1-day leave), days, status, applied on.
4. **Apply / edit form**: type (show each type's available days), first and last day (no date before today unless `allowPastDates`; last ≥ first), the live line *"N days · X of Y {Type} days left after this, once approved"*, or a red *"N days requested, X available"* when over (don't send). **When the dates cross 31 December** (M-09), load `GET /leave/balance` for both years, split the days by year, show the line once per year (*"2026: 2 days · …"*), and block when either year is over. Warn when pending requests already exceed the balance. Reason (10+ characters). Documents: show the picker, marked required, when `requiresDocuments && days >= documentsFromDays`; camera or files; 5 files, 5 MB each, PDF / Word / images. Keep the typed input as a draft until a successful submit.
5. **Detail**: everything above plus the approver's comment, cancel reason, a timeline (applied → decided or cancelled, who and when), documents (download with the bearer token), Edit (pending) and Cancel (pending, or approved and not started) with a confirmation.
6. **Push**: `leave_approved` and `leave_rejected` open the request's detail (`data.applicationId`). Leave managers on the app: `leave_submitted` opens the request; approving and rejecting can stay on the web.
