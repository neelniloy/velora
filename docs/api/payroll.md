# Payroll

> **Status:** built 2026-12-05 (F-36 to F-39, D-048; live in production). Rules: [BR-9](../business-rules.md). Day-rate settings: [settings-audit.md](settings-audit.md#work-calendar-f-48-br-115). **Mobile:** the app shows the user's own payslips, read-only: [Own payslips](#own-payslips-app).

Money is a 2-decimal string everywhere (`"25000.00"`), in requests too: never a float (SD-002). Dates are `YYYY-MM-DD` and months `YYYY-MM`, Asia/Dhaka.

**Who sees what (BR-9.5):** `payroll.view` reads are scoped to the caller's subtree (RMM, ASM), or everyone (Admin, Super Admin). Something outside your scope is a 404. `payroll.manage` (Admin, Super Admin) changes pay and records payments. `payroll.edit_locked` (Super Admin) unlocks. Everyone with `payroll.own_payslip` reads their own payslips. **Nobody changes their own pay** (`403 PAYROLL_SELF_CHANGE`, BR-9.6).

| Method | Path | Permission | Purpose |
|---|---|---|---|
| GET | `/payroll/profiles?search=&profile=with\|without&companyId=&page=&limit=` | `payroll.view` | Active users in scope with their salary profile (or `null`); `companyId` keeps one company (D-082) |
| GET | `/payroll/profiles/stats?search=&profile=&companyId=` | `payroll.view` | Stat cards ([Stats](README.md#stats-headline-figures-for-a-list)): `{ people, withProfile, withoutProfile, monthlyGross }`, `monthlyGross` summing the profiles' `gross` |
| GET | `/payroll/profiles/:userId` | `payroll.view` | One user's profile |
| PUT | `/payroll/profiles/:userId` | `payroll.manage` | Set or replace a user's pay |
| GET | `/payroll/runs` | `payroll.view` | Every month, newest first, with totals |
| POST | `/payroll/runs` | `payroll.manage` | `{ "month": "2026-12" }`: make the month's payslips |
| GET | `/payroll/runs/:id` | `payroll.view` | The month with its payslips (the monthly report) |
| GET | `/payroll/runs/:id/export` | `payroll.view` + `reports.export` | The same month as an Excel file, `payroll-<month>.xlsx` (F-25): payslips in scope, then the totals; audited (`payroll_run.export`) |
| DELETE | `/payroll/runs/:id` | `payroll.manage` | Remove a month run by mistake (`204`): never locked, no payment recorded |
| POST | `/payroll/runs/:id/recalculate` | `payroll.manage` | Bring unlocked payslips up to date (absences, salary); add anyone new |
| POST | `/payroll/runs/:id/pay-all` | `payroll.manage` | Pay what is due on every unlocked payslip in scope |
| POST | `/payroll/runs/:id/lock` | `payroll.manage` | Lock the month after disbursement |
| POST | `/payroll/runs/:id/unlock` | `payroll.edit_locked` | `{ "reason", "userId"? }`: unlock the month, or one payslip |
| GET | `/payroll/payslips?userId=&page=&limit=` | `payroll.view` | Payslips in scope, newest month first (one person's history with `userId`) |
| GET | `/payroll/payslips/:id` | `payroll.view` | One payslip with its payments |
| GET | `/payroll/payslips/:id/pdf` | `payroll.view` | The payslip as an A4 salary slip PDF ([Payslip PDF](#payslip-pdf-f-38)); someone else's is audited (`payroll_item.pdf`) |
| PATCH | `/payroll/payslips/:id` | `payroll.manage` | Change this month's `basic`, `components` or `note` |
| POST | `/payroll/payslips/:id/payments` | `payroll.manage` | Record a payment |
| POST | `/payroll/payments/:id/void` | `payroll.manage` | `{ "reason" }`: void a payment |
| GET | `/payroll/me/payslips?page=&limit=` | `payroll.own_payslip` | Own payslips |
| GET | `/payroll/me/payslips/:id` | `payroll.own_payslip` | One own payslip with its payments |
| GET | `/payroll/me/payslips/:id/pdf` | `payroll.own_payslip` | One own payslip as a PDF |

The action routes (`recalculate`, `pay-all`, `lock`, `unlock`, `void`) answer `200`, `DELETE` answers `204`; `POST /payroll/runs` and `POST …/payments` answer `201`.

## Salary profiles (F-36)

A profile is the user's current pay: `basic` plus up to 30 recurring parts. `PUT` replaces it as a whole and is audited.

```json
{
  "basic": "20000.00",
  "components": [
    { "kind": "allowance", "name": "House rent", "amount": "8000.00" },
    { "kind": "incentive", "name": "Sales", "amount": "1500.00" },
    { "kind": "deduction", "name": "Advance repayment", "amount": "1000.00" }
  ]
}
```

`kind` is `allowance`, `bonus`, `incentive` or `deduction`; `name` 1 to 100 characters; amounts ≥ 0. A row is `{ user: { id, name, role }, profile: { basic, components, gross, updatedBy, updatedAt } | null }`. Users with no profile aren't paid; a run lists them in `withoutProfile`.

A month already run keeps its own copy: changing a profile never changes a past payslip. To change one month, edit its payslip.

## Runs (F-37)

`POST /payroll/runs` makes one payslip for each user who has a profile, whose account existed by the month's end, and who is active or checked in that month. The month can't be after the current one; a second run for the same month is `409 CONFLICT`.

Each payslip ([BR-9.1, BR-9.4](../business-rules.md)):

- `company` `{ id, name }` (D-082): who employs them on this payslip, their company when it was last worked out. An unlocked payslip follows a move at the next recalculation; a locked one keeps its company. It heads the salary slip PDF.
- `gross = basic + allowances + bonuses + incentives + overtimePay`; `deductions` is the sum of the deduction parts.
- Overtime (BR-9.8): `overtimeMinutes` is the paid overtime on checked-out days up to `attendanceThrough`, counted by the overtime settings (threshold, weekends and holidays, minutes or whole hours; see [settings-audit.md](settings-audit.md#payroll-settings-br-94-br-97-br-98-d-054)). `overtimePay = round2(overtimeRate × overtimeMinutes ÷ 60)`, with `overtimeRate` (taka per hour) from the payroll settings, unless an admin set it by hand (`overtimeAdjusted: true`).
- `absentDates`: working days (BR-11.5) from the day the account was created, up to `attendanceThrough`, with no check-in and not marked as leave. `attendanceThrough` is the month's last day, or yesterday for the current month: only days that are over count, so nobody is absent today before the day ends. On a month's first day it falls before the month, and nothing is counted yet.
- `dayRate = round2(base ÷ divisor)`, from the day-rate settings at the time (`dayRateBasis`, `dayRateBase` are stored on the payslip); a `gross` base leaves overtime out. `absenceDeduction = dayRate × absent days`.
- `net = gross − deductions − absenceDeduction`, never below 0. `due = net − paidAmount`, never below 0. `overpaid = paidAmount − net`, never below 0: above 0 when a recalculation or an edit lowered the net after it was paid (`paymentStatus` stays `paid`).
- `paymentStatus`: `paid` once paid ≥ net, `partial` while something is paid, else `unpaid`.

**Recalculate** brings every unlocked payslip up to date: it re-counts absences and overtime with the current attendance, leave, calendar, day-rate settings and overtime rate and rules (keeping an overtime amount set by hand), and rereads `basic` and `components` from the salary profile, except on a payslip edited by hand (`edited: true`), which keeps its pay. Use it after setting or correcting salaries, after leave is marked late, or at month end. While the month has never been locked (or after it's fully unlocked), it also adds anyone newly eligible. Every payslip whose figures change is audited.

**Delete** (`DELETE /payroll/runs/:id`, `204`) removes a month run by mistake with its payslips, audited (`payroll_run.delete`). Only while it was never locked and has no payment recorded, voided ones included: otherwise `423 PAYROLL_MONTH_LOCKED` or `409 CONFLICT`. **Lock** on a month with no payslips is `409 CONFLICT`.

A run (`GET /payroll/runs/:id`):

```json
{
  "id": "…", "month": "2026-12", "status": "open",
  "lockedAt": null, "lockedBy": null, "createdBy": { "id": "…", "name": "…" }, "createdAt": "…",
  "totals": { "people": 42, "gross": "…", "absenceDeduction": "…", "overtimePay": "…", "net": "…", "paid": "…", "due": "…", "overpaid": "…",
              "unpaid": 40, "partial": 1, "paidCount": 1 },
  "items": [ /* payslips, sorted by name */ ],
  "withoutProfile": [ { "id": "…", "name": "…", "role": "SO" } ]
}
```

`status` is `open` (nothing locked), `locked` (every payslip) or `partly_locked` (a Super Admin unlocked some). `totals` and `items` cover only the payslips in your scope; `status` covers the whole month. `GET /payroll/runs` returns the same without `items` and `withoutProfile`.

## Payslips and payments (F-38)

A payslip: `{ id, run: { id, month }, user: { id, name, role }, basic, components, allowances, bonuses, incentives, gross, deductions, workingDays, attendanceThrough, absentDates, lateDates, lateRule, absentPenaltyDays, lateDeductDays, lateDeductionDays, lateDaysUntilNext, deductionDays, dayRateBasis, dayRateBase, dayRate, absenceDeduction, overtimeMinutes, overtimeRate, overtimePay, overtimeAdjusted, net, paidAmount, due, overpaid, paymentStatus, note, edited, lockedAt }`. The detail adds `payments`, newest first, voided ones included: `{ id, amount, paidOn, method, reference, status: active|void, voidReason, recordedBy, createdAt }`.

`lateDeductionDays = floor(lateDates.length ÷ lateRule) × lateDeductDays`, `deductionDays = absentDates.length × absentPenaltyDays + lateDeductionDays` and `absenceDeduction = round(deductionDays × dayRate)` to the paisa (BR-11.13). Day counts may be halves (`1.5`). `lateRule`, `absentPenaltyDays` and `lateDeductDays` are the current attendance settings while the payslip is unlocked (once recalculated) and the ones it was worked out with once locked.

`PATCH /payroll/payslips/:id` takes any of `basic`, `components` (replaces the month's parts, e.g. to add a festival bonus), `overtimePay` and `note` (shown on the payslip; `""` clears it). `overtimePay` (an amount, `0` allowed) sets this month's overtime by hand (`overtimeAdjusted: true`), kept through recalculation; `null` hands it back to `overtimeRate × overtimeMinutes`. It doesn't set `edited`. Absences stay as counted; the figures are worked out again. Changing `basic` or `components` sets `edited: true`: from then on recalculating keeps this month's pay (a `note` alone doesn't). Audited with before and after.

`POST /payroll/payslips/:id/payments`:

```json
{ "amount": "15000.00", "paidOn": "2026-12-31", "method": "bank", "reference": "TRX-1029" }
```

`method` is `cash`, `bank`, `mobile_banking`, `cheque` or `other`. `amount` is above 0 and at most what is `due` (more is `400 VALIDATION_ERROR` on `amount`); `paidOn` is not after today. A payment is never edited: void it with a reason and record it again. `pay-all` takes `{ paidOn, method, reference? }` and records one payment of the due amount on every unlocked payslip in your scope, except your own.

## Lock (F-39, BR-9.3)

`POST /payroll/runs/:id/lock` locks every payslip of the month. A locked payslip can't be edited, paid or have a payment voided: `423 PAYROLL_MONTH_LOCKED`. A Super Admin unlocks with `POST /payroll/runs/:id/unlock` and a `reason`: the whole month, or with `userId` one user's payslip (the rest stay locked). Lock the month again when done. Every lock and unlock is audited, with the reason.

## Own payslips (app)

`GET /payroll/me/payslips` (paged, newest month first) and `GET /payroll/me/payslips/:id` return the caller's own payslips in the shapes above, read-only, locked or not. Someone else's id is a 404. Suggested screen: a list of months with `net` and `paymentStatus`; the detail shows earnings (`basic`, the allowance, bonus and incentive parts, and `overtimePay` with `overtimeMinutes` as hours), deductions (the deduction parts and `absenceDeduction` with its days: `absentDates.length` absent × `absentPenaltyDays` plus `lateDeductionDays` for the late days, e.g. *2 absent × 3 + 1 for 3 late = 7 days*), `net`, `paidAmount`, `due` and the payments that aren't void.

## Payslip PDF (F-38)

`GET /payroll/payslips/:id/pdf` and `GET /payroll/me/payslips/:id/pdf` answer `200` with `Content-Type: application/pdf` and `Content-Disposition: inline; filename="payslip-<month>.pdf"`, under the same rule as the JSON payslip (out of scope or someone else's own: 404). The layout is the client's salary slip, headed by the payslip's `company` name: employee details (name, employee code, role as designation, month, last payment date and methods, account status, working days), earnings (basic, then the allowance, bonus and incentive parts) beside deductions (absence and late deduction with its days, then the deduction parts), gross and total deductions, net in figures and in words, notes (still due, month not locked yet, the payslip's note) and three signature lines. Built from the stored figures, so it always matches the JSON. Department and joining date are on the client's template but not held in the system, so they're left out.

**Mobile:** offer "Download PDF" on the payslip detail: fetch `/payroll/me/payslips/:id/pdf` with the usual bearer token and open it with the system viewer (which also prints and shares).

## Errors

| Code | Status | When |
|---|---|---|
| `PAYROLL_SELF_CHANGE` | 403 | Changing your own profile, payslip or payment |
| `PAYROLL_MONTH_LOCKED` | 423 | Editing, paying or voiding on a locked payslip |
| `CONFLICT` | 409 | The month already has a run; unlocking what isn't locked; voiding a voided payment |
| `VALIDATION_ERROR` | 400 | Future month or `paidOn`; amount above what is due; bad amounts or kinds |
| `NOT_FOUND` | 404 | Unknown, or outside your scope |
