# Original Client Brief (read-only)

> Received 2026-12-02. Do not edit. Confirmed answers to TBCs are recorded in [decisions.md](decisions.md).

---

# Distributor & Sales Management System: Project Overview

## What this is

An internal system for a consumer products company that sells through distributors across geographic zones. It manages the distributor network, Sales Officers, territories, product pricing, orders and invoices, collections, monthly targets, field activity tracking and payroll from one place.

Goal: give management real-time visibility into distributor operations and Sales Officer activity, and make daily field sales and monthly target tracking simple.

Timeline: development complete by **25 December 2026**; testing and finalization by **31 December 2026**.

## Platforms

- **Mobile app (Android & iOS): the complete system.** Every role uses it, and everything a role is allowed to do is available on the phone, including all Admin management.
- **Web: a companion for big-screen work.** Every role can log in, but the web has only a subset: management dashboards and reports, Excel product upload, payroll and settings.
- One shared backend. All calculations (prices, totals, targets, balances) happen centrally so every screen shows the same numbers.

## Business terms

| Term | Meaning |
|---|---|
| Zone / Belt | Geographic territory made of areas, e.g. "Mohammadpur Belt" containing Mohammadpur, later Chandrima. About 13 at launch; can be added, expanded or reorganized anytime. |
| Area | A sub-region inside a zone. |
| Distributor | Business assigned to a zone. The company supplies goods to them. |
| Sales Officer (SO) | Field staff assigned to a distributor. Visits retailers/outlets and takes orders. |
| Outlet / Retailer | Shop the SO sells to on behalf of the distributor. |
| Primary sales | Goods the company supplies to a distributor. |
| Secondary sales | Goods a distributor sells to outlets, recorded through SO invoices. |
| Collection | Payments from a distributor to the company. |
| MRP / TP / DP | Maximum Retail Price / Trade Price / Distributor Price. |

Primary sales, secondary sales and collection are always tracked separately.

## Roles and hierarchy

Super Admin > Admin > RMM > ASM > Sales Officer

Permissions are configurable per role, and custom roles can be created without code changes. Each manager role can see the roles and activity of every position below it.

### Super Admin / Admin
- Full control of the whole system.
- Approve new users; manage roles, custom roles and permissions.
- Create and manage zones and areas.
- Create distributors, assign them to zones, assign SOs to distributors.
- Manage products and categories; bulk upload from Excel; set MRP and the TP/DP percentages.
- Record primary sales and collections (who records these is still TBC).
- Set monthly targets for each SO.
- Configure field tracking settings (time limit, radius, working hours), globally or per SO.
- Run payroll and generate payslips.
- See all dashboards and reports, with drill-down to individual invoices.
- Send announcements and notifications.
- Last level of alert escalation (buzzer).
- **Super Admin only:** can edit a locked (already paid) payroll month, and every such change is logged in detail.

### RMM
- Mainly view and monitor: sales, distributor performance, reports and drill-down.
- Sees the roles and activity of ASMs and SOs below them.
- Monitors targets and the field activity log.
- Can create ASM / SO users, but they need Admin approval.
- Level 2 alert escalation (buzzer if the ASM doesn't respond).

### ASM (Area Sales Manager)
- Manages and monitors SOs and distributors in their area.
- Sees area reports, live SO location, inactivity and zone breaks.
- Can create SO users, but they need Admin approval.
- Level 1 alert escalation (first to get the buzzer when an SO is inactive or leaves their zone).
- Exact permissions still TBC.

### Sales Officer (SO)
- On login, automatically sees their assigned distributor.
- Takes outlet orders and creates invoices.
- Sees their own dashboard: today's invoice count and value, monthly primary sales, secondary sales and collection, and target progress.
- Views own invoice history, own targets (read-only, can never edit), primary sales and collection for their distributor (view only).
- Location is tracked during working hours; responds to the 20-minute buzzer.

## User accounts

- No self sign-up; this is an internal system.
- Each role can create users for the roles below it. Only Super Admin / Admin can approve a new user before it becomes active.
- Login: credentials created in the system. A user who isn't approved or active can't get in.
- After login, the app loads the user's role, permissions, zone/area and (for SOs) assigned distributor, and shows a role-based home.

## Features and business rules

### Zones and distributors
- Zones and areas can be created, expanded, merged or reorganized anytime without code changes.
- Distributors belong to a zone. SOs are assigned to a distributor.
- Distributor-wise sales and collection are visible to management.
- Whether one SO can work under more than one distributor is still TBC.

### Products and pricing
- Products are organized by category. No product images.
- Names, categories and prices can be bulk uploaded from Excel.
- MRP is entered manually. TP and DP are calculated from MRP using percentages: `TP = MRP − TP%` and `DP = MRP − DP%`.
- There is one global TP% and DP%. Each product can also have its own percentage that overrides the global one.
- Percentages can change anytime. Nothing is hardcoded.
- Which price is used on invoices (TP, DP or another) is still TBC.

### Orders and invoices (secondary sales)
- The SO selects or enters the outlet, picks products, enters quantities, and the total is calculated automatically.
- Every invoice is linked to its SO, distributor and outlet.
- Full invoice history and detail are available.
- Orders can be taken with no internet: they're saved on the phone and synced automatically when back online, with no duplicates.
- Invoice editing, cancellation and PDF sharing are still TBC.

### Targets
- Management sets three monthly targets per SO: primary sales, secondary sales and collection.
- Achieved amount, remaining amount and achievement % are calculated automatically from recorded data.
- SOs can view their targets but never edit them.
- Whether targets can be revised after assignment is still TBC.

### Dashboards and reports
- **SO:** assigned distributor and zone, today's invoices (count and value), monthly totals, target progress.
- **Management:** distributor-wise, SO-wise and zone-wise performance, daily invoice stats, sales and collection reports, target achievement.
- **Drill-down:** tapping any summary figure (e.g. today's invoice value) opens the records behind it: zone, then distributor, then SO, then the individual invoice.

### Field activity monitoring
- The app tracks each SO's location continuously during working hours only.
- If an SO stays within about 50 m of one spot for 20 minutes, the phone sounds a buzzer and vibrates, even in the background or with the screen locked.
- The timer pauses whenever the SO is active: taking an order, using the app, or moving.
- If the SO is genuinely working (e.g. talking to a retailer), quick action buttons let them confirm "I'm working".
- The SO acknowledges the alert. Every alert is logged with time, location and duration in a field activity log managers can view.
- Leaving the assigned zone / belt is also detected and logged. Admins can see how long an SO has been inactive.
- Time limit, radius and working hours are configurable in settings, globally and per SO.
- Must be battery-friendly and handle GPS being off and weak networks.

**Escalation:** if an SO stays inactive for 20 minutes or leaves their zone:
1. The immediate supervisor (ASM) gets a buzzer alert; all higher positions get a normal notification.
2. If the ASM doesn't respond, the next position up (RMM) gets a buzzer alert.
3. If the RMM also doesn't respond, Admin and Super Admin both get a buzzer alert.

### Payroll
- Salary profiles per employee: basic salary, allowances, bonuses, incentives and deductions.
- Monthly payroll with automatic gross, total deductions and net payable.
- Payment status per employee: paid, partially paid or unpaid.
- Individual payslips, payroll history and monthly reports.
- Access is restricted to authorized users only.
- Once a month's salary is disbursed, that month is locked. Only Super Admin can change it, and every change is logged in detail.
- Still TBC: who is covered, salary structure, attendance/leave impact, approval process.

### Notifications
- Push notifications, e.g. new targets, announcements and field alerts.

## Key flows

- **Territory setup:** Admin creates zones → adds areas → creates distributors → assigns distributors to zones → assigns SOs to distributors.
- **Product setup:** Admin uploads products from Excel → sets MRP and TP/DP percentages → products are available for orders.
- **Secondary sale:** SO logs in → distributor loads → records outlet order → picks products and quantities → invoice generated → reports and targets update.
- **Primary sale and collection:** company supplies distributor → primary sale recorded → distributor pays → collection recorded → both monitored separately.
- **Targets:** management assigns monthly targets → activity is recorded → achievement calculated automatically → SO and managers see progress.
- **Field activity:** SO starts the day → location tracked → 20 minutes inactive or leaving the zone → buzzer → SO acknowledges, or the alert escalates up the chain → logged.

## Still to be confirmed

- Exact ASM permissions.
- Whether one SO can work under multiple distributors.
- Which price is used on invoices.
- Invoice edit, cancel and PDF sharing.
- Who records primary sales and collections; whether distributor outstanding balances (primary minus collection) are calculated automatically.
- Whether targets can be revised after assignment.
- Payroll coverage, salary structure, attendance impact and approval.
- Whether SOs can see their payslips in the app.
- Bangla language support.
