# Business Rules

> Every formula and rule the server enforces. **If code and this doc disagree, fix one of them immediately.**
> Rules tagged *(assumption Q-xx)* follow a working assumption from `../../decisions.md` and may change.

## BR-1 Users and hierarchy

- **BR-1.1** No self sign-up. A user can create users only for roles with a **lower `level`** than their own, and only if their role has `users.create`. One exception (D-072): a Super Admin can create another Super Admin after re-entering their own password, writing a reason and confirming they understand; it's audited with the reason and the other Super Admins are notified.
- **BR-1.2** Users created by Admin or Super Admin are `active` immediately. Users created by anyone else are `pending` until an Admin or Super Admin approves them (`users.approve`). Approval sends a notification to the creator.
- **BR-1.3** Only `active` users can log in or refresh tokens. Deactivating a user revokes all their refresh tokens (access tokens expire within 15 minutes).
- **BR-1.4** `reports_to` must point to an active user whose role level is higher. Super Admin has no manager.
- **BR-1.5** A user sees themselves plus their **subtree** (everyone below via `reports_to`). Admin and Super Admin see everything.
- **BR-1.6** A system role can't be deleted or renamed (the seed matches it by name). A custom role can be deleted only if no user has it.
- **BR-1.7** Nobody can edit their own role or permissions.
- **BR-1.8** Every action on another user (edit, approve, reject, deactivate, activate, reset password) needs that user in the caller's scope and at a **lower** role level. A new user's manager must also be in the caller's scope, so the creator keeps seeing the user. Changing a user's role must keep it above the roles of their direct reports, so levels always fall down the tree (which also rules out `reports_to` cycles).
- **BR-1.9** A password set by someone else (at creation or by an admin reset) is temporary: the user must change it at next login. A reset also clears any login lockout and ends all the user's sessions. Every user action is audited, never with a password.
- **BR-1.10** Roles are managed only below your own level, and a role can only be given permissions its editor holds, so no one can create a role more powerful than themselves. A system role keeps its name and level. Changing a custom role's level must keep every holder below their manager and above their direct reports. Every role change is audited.

## BR-2 Territory

- **BR-2.1** A distributor belongs to exactly one zone (and optionally one area inside that zone).
- **BR-2.2** **Merge zone A into B:** all of A's areas and distributors move to B, and A becomes inactive. Past invoices keep their snapshot `zone_id` (history doesn't change). Reports by zone use the snapshot.
- **BR-2.3** Moving an area to another zone moves its distributors too. Areas live only in active zones: one can't be created in, moved into or reactivated in an inactive zone.
- **BR-2.5** A zone or area can't be deactivated while it has active distributors. A merge is refused if both zones have an area with the same name (case-insensitive); the admin renames one first.
- **BR-2.4** An SO has 0..n current assignments, each made by an Admin (D-039). An invoice's distributor must be one the credited SO is currently assigned to. Only an active user with the system SO role can be assigned, once per distributor at a time, to an active distributor. An assignment starts today or earlier and is current until it's ended; ending it takes effect at once and keeps the row as history.
- **BR-2.6** Distributor codes are unique (case-insensitive). A distributor's area must be an active area of its zone, and the zone active. A distributor can't be deactivated while SOs are assigned to it. Who sees a distributor: Admins all; users with `distributors.manage` or `reports.view` those an SO in their subtree currently serves; anyone else only those they serve themselves.

## BR-3 Pricing

- **BR-3.1** `effective_tp_pct = product.tp_pct_override ?? settings.pricing.tp_pct`. The same pattern applies to DP.
- **BR-3.2** `TP = round2(MRP × (1 − effective_tp_pct / 100))`, and `DP = round2(MRP × (1 − effective_dp_pct / 100))`.
  *Example:* MRP 120.00, TP% 10 → TP 108.00; DP% 15 → DP 102.00.
- **BR-3.3** `round2` = round half up to 2 decimals (D-038). All arithmetic uses Decimal, never float.
- **BR-3.4** Percentages are between 0 and 100. MRP > 0.
- **BR-3.5** A change to % or MRP applies to **new** invoices only. Existing invoices keep their snapshots.
- **BR-3.6** Category names are unique, and product names unique per category; SKUs are unique overall. All ignore case. A category with active products can't be deactivated, and a product can't be active in an inactive category, so every orderable product sits in a visible category.
- **BR-3.7** Excel import: a row matches a product by SKU, else by category and name (both ignoring case); a match is updated, the rest created, and unknown categories created. A blank SKU keeps the product's SKU. The import is all or nothing: one row with an error rejects the file. Rows that change nothing aren't written.
- **BR-3.8** A product's sales over a period = the sum of `qty` (units sold) and `line_total` (sales value) on lines of **active** invoices dated in the period, credited to SOs in the caller's scope (optionally one zone). Products rank by value, then units, then name; ranking by units (an option on the dashboard and the product list) puts units first, then value. Units are counted as sold, whatever the product's unit. On the management dashboard, *best sellers* are the top 5 with any sales; *slow movers* are the 5 lowest among **active** products (unsold ones first, value 0), leaving out any already listed as a best seller.

## BR-4 Invoices (secondary sales)

- **BR-4.1** Input: outlet, distributor, items (product ID and qty ≥ 1), `clientCreatedAt`, optional note. An SO creates invoices for themselves. As an exception, a manager below Admin (ASM, RMM) may take orders up the hierarchy (D-042): if an SO falls short the ASM covers, and if the ASM falls short too the RMM covers. The invoice is credited by area: to the distributor's current SO, who must be in the manager's subtree; the manager doesn't pick. The invoice stores the manager as the one who took it (D-051). No current SO in the manager's subtree → `NO_SO_FOR_DISTRIBUTOR` (422); several (not expected, D-040) → `SO_AMBIGUOUS` (422) until a rule is decided. Admin and Super Admin never take orders (`ORDER_TAKING_NOT_ALLOWED`, 403), whatever their permissions. Unit prices and totals are **always computed by the server**.
- **BR-4.2** Unit price = the price of type `settings.pricing.invoice_price_type` (TP, DP or MRP) at the moment the server receives the invoice (default TP, D-038). `line_total = round2(unit_price × qty)`. `total = Σ line_total`.
- **BR-4.3** Products must be active. Duplicate product lines in one invoice are merged (qty added).
- **BR-4.4** `invoice_date` = the Dhaka date of `clientCreatedAt` (when the order was taken, not when it synced). Rejected if `clientCreatedAt` is more than 7 days old or more than 10 minutes in the future (clock-skew guard).
- **BR-4.5** **Idempotency:** the same `id` from the user who took the order returns the stored invoice (200), even past the 7-day window or after losing the distributor. The same `id` from another user gets `409 INVOICE_ID_CONFLICT`.
- **BR-4.6** `invoice_no` = `INV-YYMM-NNNNNN`, a sequence per month of `invoice_date`, assigned by the server. A rejected or raced create rolls its number back, so numbers have no gaps from failed requests.
- **BR-4.7** Cancelled invoices are excluded from every total. Only users with `invoices.cancel` (seeded for Admin and Super Admin) can cancel, with a mandatory reason; the cancel is audited. Invoices are never edited (D-043).
- **BR-4.8** Any user who can view an invoice can download its PDF, generated by the server from the stored snapshots (D-043).
- **BR-4.10** **Invoice location (D-057):** the app captures a GPS fix (`lat`, `lng`, `accuracyM`, `isMocked`) silently at save and sends it with the invoice. It is **best-effort** — if location is off or denied the invoice syncs without it (never blocked) — and **admin-only**: the fix is returned on `GET /invoices/:id` to Admin / Super Admin only, `null` for every other role, and is never echoed to the user who took the order. This is a single per-invoice fix, separate from the live SO tracking of D-052. The web invoice form captures nothing (D-057).
- **BR-4.9** **Outlets:** an outlet belongs to one distributor and takes its area. SOs (and managers covering, D-042) add outlets for distributors their subtree currently serves, with a phone-generated id and the same idempotency as invoices (BR-4.5, `OUTLET_ID_CONFLICT`). Admins edit outlets and merge duplicates of the same distributor: the duplicate's invoices move to the outlet that stays and the duplicate is deactivated, never deleted (D-038). An invoice synced later against the merged-away outlet is still accepted (the outlet is inactive, not gone); merging again moves it over. Outlets are visible through their distributor's scope.

## BR-5 Primary sales and collections

- **BR-5.1** Recorded by users with `primary_sales.create` / `collections.create` (seeded for Admin and Super Admin) (D-041).
- **BR-5.2** Each record may carry an `so_id` for target attribution: an SO who served the distributor **on the record's date** (an assignment ended on that day no longer counts). Omitted: the one SO who did; none → no SO; several → the recorder must choose (`SO_REQUIRED`). Shared distributors aren't expected; if they happen, the credit rule is decided then (D-040). The date is not after today. A non-Admin given `*.create` may record only for distributors their subtree serves now.
- **BR-5.3** Records aren't edited. They're **voided** with a reason (excluded from totals) and re-entered. Both actions are audited.
- **BR-5.4** Outstanding balance = Σ active primary − Σ active collections for the distributor, all-time or up to a date (D-041).

## BR-6 Targets

- **BR-6.1** One target row per SO per month, with three amounts ≥ 0.
- **BR-6.2** Achieved, for the SO and month (Dhaka month boundaries):
  - secondary = Σ `total` of the SO's **active** invoices with `invoice_date` in the month
  - primary = Σ `amount` of active primary sales with `so_id` = SO and `sale_date` in the month
  - collection = Σ `amount` of active collections with `so_id` = SO and `collection_date` in the month
- **BR-6.3** `remaining = max(target − achieved, 0)`. `pct = target > 0 ? round2(achieved / target × 100) : null`. Can exceed 100.
- **BR-6.4** SOs can read only their own targets and can never write them; managers read their subtree's. Revising is allowed for `targets.manage` and is audited (D-038). Setting or revising a target notifies the SO.
- **BR-6.5** A manager's (ASM's, RMM's) target and achievement are the **sums over all SOs in their subtree**; managers have no target rows of their own (D-042).
- **BR-6.6** A month's ▲/▼ on the dashboard compares like with like: the current month (which runs to today) against the previous month from the 1st up to the same day, clamped to that month's last day (31 Mar → 1–28 Feb); any other month against the whole previous month.

## BR-7 Field activity

- **BR-7.1** Tracking is active only inside the SO's **effective working hours** (override ?? global): `work_days` and `work_start`–`work_end` in Dhaka time, **and only while the SO is checked in** (D-052). Only SOs are tracked: a role is tracked when it holds `tracking.ping` and is below Admin level (Admins hold every permission but aren't in the field). Other roles check in for attendance only.
- **BR-7.2** **Inactivity (detected on the phone):** the SO stays within `radius_m` of an anchor point for `inactivity_minutes`. The timer **resets** when the SO moves beyond the radius, creates an invoice or outlet, or interacts with the app. Fixes with `accuracy_m > 100` are ignored for distance checks.
- **BR-7.3** When the timer fires, the phone buzzes and vibrates and calls `POST /tracking/alerts` (queued if offline). The SO can answer **"I'm working"** or **"Acknowledge"**. Either one closes the SO step, and the response is logged.
- **BR-7.4** **Escalation (server):** an alert starts at level 0 (SO). If the SO hasn't responded within `escalation.level_timeout_minutes` (5, D-038):
  - Level 1: buzzer to the SO's `reports_to` (normally the ASM); **info** notification to everyone above that person.
  - Level 2: if level 1 hasn't responded within the timeout, buzzer to the next manager up (normally the RMM).
  - Level 3: if level 2 hasn't responded, buzzer to **all** active Admin and Super Admin users.
  - If a level's manager is missing or inactive, skip to the next level immediately.
  - A response at any level (SO late acknowledgement, or a manager's response) **stops** escalation and resolves the alert. Any manager with the SO in their subtree may respond, buzzed or not. If a manager resolved it first, a late SO answer is still recorded.
- **BR-7.5** **Signal lost (server):** a checked-in SO inside working hours, not seen for `tracking.signal_lost_minutes` → a `signal_lost` alert that follows the same escalation. "Last seen" is the latest of their last ping, their check-in and today's work start, and is the alert's `started_at`. One alert per silence: none is raised again until a newer ping arrives, even if a manager resolves it. The first ping after that auto-resolves it.
- **BR-7.6** Alert `duration_s` = `resolved_at − started_at`. "How long has an SO been inactive" = `now − started_at` for open alerts.
- **BR-7.7** Zone exit: an Admin marks each area (belt) on the map and posts SOs to areas, one or more each (D-062, built 2026-12-05; replaces D-038's per-zone shape). A boundary is one ring of 3 to 500 corners that encloses an area and never crosses or touches itself. **Detection (server, built 2026-12-05):** each ping inside working hours (no grace period) with `accuracy_m ≤ 100` (or none sent) is marked inside or outside on arrival; a point on the outline counts as inside. 2 consecutive marked pings since today's check-in outside the boundaries of **all** the SO's current areas (active, with a boundary) → `zone_exit` alert, started at the first outside ping, escalated like any other (BR-7.4). The server buzzes the SO at level 0 (their phone can't know). The first marked ping back inside auto-resolves it. One alert per excursion: none is raised again until a ping inside is seen, even if a manager resolves it. Areas without a boundary don't count; an SO with no bounded area raises none. Marks use the boundaries at arrival time, so redrawing a belt doesn't change past pings.
- **BR-7.8** Pings with `is_mocked = true` are stored and flagged in the activity log (possible fake GPS).
- **BR-7.9** Pings, alerts and the activity log are kept forever; nothing is deleted unless the client asks (D-049).
- **BR-7.10** Tracking settings limits: 1 to 7 working weekdays; `work_start` before `work_end` (no overnight shifts); inactivity 1–240 min; radius 10–1000 m; ping interval 15–600 s; signal lost 1–240 min; escalation timeout 1–60 min per level. Wide enough for any real setting, narrow enough that a typo can't switch tracking off or flood the server.

## BR-8 Notifications

- **BR-8.1** Events that notify: user pending approval (to Admins), user approved, target set or revised (to the SO), announcement (to the audience), field alert (per BR-7.4).
- **BR-8.2** Announcement audience = all active users, or users matching role(s) and/or zone(s): any listed role, and (if zones are given) any listed zone. A user is in a zone when they, or someone below them, currently serve a distributor there. Resolved once at send time; the sender is left out; an audience matching nobody is refused.

## BR-9 Payroll (D-048, F-36 to F-39)

- **BR-9.1** Every user with an account and a salary profile is on payroll. A month's run makes one payslip per user who has a profile, whose account existed by the month's end and who is active or checked in that month; it copies their pay. Recalculating an unlocked month rereads pay from the profiles, except on a payslip edited by hand for that month, which keeps its pay; a locked month never changes. A month run by mistake can be deleted while it was never locked and has no payment. `gross = basic + Σ allowances + Σ bonuses + Σ incentives`. `net = gross − Σ deductions − absence_deduction`, never below 0. Money is worked in whole paisa.
- **BR-9.2** `payment_status`: `paid` if paid ≥ net; `partial` if 0 < paid < net; otherwise `unpaid`.
- **BR-9.3** **Disbursing a month locks it.** Only Super Admin (`payroll.edit_locked`) can unlock the whole month or one user's month, with a mandatory reason; every unlock and change writes an audit log with full before and after. A locked payslip can't be edited, paid or have a payment voided (`PAYROLL_MONTH_LOCKED`). Payments are never edited: voided with a reason and entered again (like BR-5.3); a payment can't exceed what is due.
- **BR-9.4** `absence_deduction = absent_days × day_rate`. An absent day is a working day with no check-in that isn't marked as leave (BR-11.4). `day_rate = round2(base ÷ divisor)`, where `base` follows `payroll.day_rate_base` (`gross` by default, or `basic`, D-054) and the divisor follows `payroll.day_rate_basis`: `calendar_30` → 30; `working_days` → the month's working days (BR-11.5). Days before the account was created aren't absences *(assumption: the account date stands in for the joining date; edit the payslip's basic for a part month)*. Attendance is counted up to the month's end, or yesterday for the current month (a day counts only once it's over); recalculating a run re-counts absences on its unlocked payslips.
- **BR-9.5** Each user sees their own payroll and attendance history, and those of everyone in their subtree (disbursed or not). Admin and Super Admin see everyone.
- **BR-9.6** Nobody changes their own pay: their profile, payslip or payments (`PAYROLL_SELF_CHANGE`). Another Admin or Super Admin does it (SD-038).
- **BR-9.7** **Salary structure.** Up to 4 named allowances (`payroll.allowance_split`, `{ name, percent }`) take their share of gross and basic takes the rest (100% minus them, never set directly), so the structure always makes 100%. The allowances must leave basic at least 0.01%, and the names are distinct (Basic counts). When a salary or payslip is entered on the web, the gross is split into `basic` plus one `allowance` part per name: each allowance is `floor(gross × percent ÷ 100)` in paisa and basic takes the rest, so the parts always add up to the gross. Bonuses, incentives and deductions are added on top by hand. Saving the structure re-splits every salary profile in the same transaction: its gross (basic plus one allowance per old structure name, first match, any case) is split by the new structure and every other part is kept after the new allowances. Each changed profile is audited as `salary_profile.restructure`; its "last changed by" stays, since nobody edited that person's pay. Payslips keep their copy until their month is recalculated (BR-9.1). The API still takes `basic` and `components`.

## BR-11 Attendance (D-047)

- **BR-11.1** Attendance is manual: the user checks in and checks out. Nothing is automatic. One check-in and one check-out per user per Dhaka day. The day is the Dhaka date of the phone time (`recordedAt`, same 7-day / 10-minute window as BR-4.4); a check-out belongs to the day of its own time and can't be earlier than that day's check-in.
- **BR-11.2** **App:** each check-in and check-out carries an exact GPS fix (lat, lng, accuracy, `is_mocked`) and a **selfie taken with the in-app camera**; gallery uploads aren't accepted. Photos are stored privately and served only through an authorized endpoint. A mocked location is recorded and shown, not refused.
- **BR-11.3** **Web:** only Admin and Super Admin may record attendance on the web, with the browser's location and no selfie. They check in only themselves there (D-053); everyone else must use the app.
- **BR-11.4** An Admin can mark a user's day as **leave** from the attendance list (audited); a leave day isn't deducted (BR-9.4). Not on a day the user checked in, and not before their account existed; future days are allowed. A check-in on a leave day still counts as present.
- **BR-11.5** Working days come from settings: every day except the weekly off days (`calendar.weekly_off_days`, default Friday) and the holiday list. Separate from tracking's work days (BR-7.1). Days with check-in but no check-out count as present and are flagged *(assumption Q-027)*.
- **BR-11.6** Users see their own attendance and their subtree's (BR-9.5).

## BR-10 Time

- **BR-10.1** All "today", "this month" and working-hours logic uses Asia/Dhaka (UTC+6, no DST).
