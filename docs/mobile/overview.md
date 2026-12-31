# Velora: Project Overview for the Mobile Developer

> **Start here.** This explains what Velora is, who uses it, what the app must do and the rules that shape it. It's the confirmed, current picture: where it differs from the client's original brief, this file is right.
>
> Then read, in order: [README.md](README.md) (how to build the app) → [design-guide.md](design-guide.md) (how it looks) → [../api/README.md](../api/README.md) (API conventions) → [offline-sync.md](offline-sync.md) → [field-tracking.md](field-tracking.md) → [push-notifications.md](push-notifications.md) → the module docs in [../api/](../api/README.md) as you build each part. Business formulas: [../business-rules.md](../business-rules.md).

---

## 1. What Velora is

Velora is an internal sales and distribution system for one company in **Bangladesh** that sells beauty and consumer products (brand: Oporajita) through **distributors** spread across geographic **zones**. It runs the whole operation from one place:

- the distributor network, territories and Sales Officers
- products and pricing
- outlet orders and invoices (taken in the field, also offline)
- primary sales, collections and each distributor's outstanding balance
- monthly targets and their achievement
- attendance with a selfie and GPS
- live field tracking with an inactivity alarm that escalates up the chain
- payroll and payslips
- dashboards, reports and drill-down
- notifications and announcements

**The goal:** management sees in real time what every distributor and Sales Officer is doing, and an SO's daily work (taking orders, hitting targets) is quick and simple.

It's a **single company** system (no multi-company), **English only** (no Bangla, no translation planned), and every figure is in **Bangladeshi Taka (৳)** and **Asia/Dhaka** time.

---

## 2. The three parts

| Part | Who builds it | Who uses it |
|---|---|---|
| **Backend API** (NestJS + PostgreSQL) | Us. **Done and live** | Both apps |
| **Web app** (React) | Us. **Done** | Managers and admins on a computer |
| **Mobile app** (Android + iOS) | **You** | Everyone, above all Sales Officers in the field |

- **The mobile app is the complete system.** Every role uses it, and everything a role is allowed to do must be possible on the phone, admin work included.
- **The web does nearly everything too**, for big-screen work. Only these are **phone-only**: the inactivity alarm (buzzer), background location tracking, selfie check-in and offline sync.
- **One backend, one set of numbers.** The server calculates every price, total, target achievement and balance. The app **displays** what the server returns. It never does the maths itself (the one exception is the estimated total of an invoice that hasn't synced yet).

The production API is live at `https://api.200.97.182.142.sslip.io/api/v1` (demo data until launch). Build and test against it. Exact fields for every endpoint are in Swagger at `https://api.200.97.182.142.sslip.io/api/docs` (available until launch).

---

## 3. Business terms

Use these words exactly, in the UI too.

| Term | Meaning |
|---|---|
| **Zone** | A large territory (about 13 at launch). Can be created, merged or reorganised at any time |
| **Area** (belt) | A part of a zone, e.g. "Mohammadpur Ring Road". An Admin can draw its boundary on a map. SOs are posted to areas |
| **Distributor** | A business in a zone that buys goods from the company and sells them on to outlets |
| **Sales Officer (SO)** | Field staff working for a distributor. Visits outlets and takes orders |
| **Outlet** | A shop the SO sells to on the distributor's behalf |
| **Primary sales** | Goods the company supplies to a distributor (one amount per entry, with date, reference and note) |
| **Secondary sales** | Goods a distributor sells to outlets, recorded as **SO invoices** |
| **Collection** | Money a distributor pays the company |
| **Outstanding** | A distributor's balance: total primary sales minus total collections. Calculated by the server |
| **MRP / TP / DP** | Maximum Retail Price / Trade Price / Distributor Price |

Primary sales, secondary sales and collection are **always tracked separately**.

---

## 4. Roles and hierarchy

```
Super Admin  >  Admin  >  RMM  >  ASM  >  Sales Officer (SO)
```

- Each user has one direct manager. A manager **sees everyone below them** (their whole subtree), and alarms escalate **up** the chain.
- **Roles are configurable.** Permissions can be changed per role, and custom roles can be created without code changes. **So the app must decide what to show from the user's permissions (from `GET /auth/me`), never from the role name.**

| Role | Mainly does |
|---|---|
| **Super Admin / Admin** | Everything: users and approvals, roles, zones and areas, distributors, products and pricing, primary sales and collections, targets, tracking settings, payroll, all reports, announcements. Last level of the alarm escalation. **Super Admin only:** unlock a paid payroll month, set two-factor rules |
| **RMM** | Monitors sales, distributors, targets, reports and field activity for everyone below. Creates ASM and SO users (an Admin must approve). Second level of the alarm |
| **ASM** (Area Sales Manager) | Monitors their area's SOs and distributors, reports and field alerts; acknowledges alerts. Creates SO users (an Admin must approve). **First** to get the alarm |
| **SO** | Takes orders and creates invoices, adds outlets, checks in and out, sees their own dashboard, targets (read-only), invoices and payslips. Tracked during working hours |

**Order taking as an exception:** anyone **except Admin and Super Admin** can take an order for the people below them (if an SO falls short, the ASM covers; then the RMM). The server credits that invoice to the SO who covers the distributor, and also records who actually took it. A manager's target is the **sum of their SOs' targets**.

### User accounts
- No self sign-up. A manager creates users for roles below theirs; **an Admin approves** each new user before they can log in.
- **Login: phone number + password.** Then a **6-digit two-factor code** (authenticator app), which is **required of everyone by default**, SOs included. A Super Admin can exempt a user.
- New users may be forced to **change their password** on first login, and must **set up two-factor** if they haven't.
- **Sessions last exactly 7 days**, then the user logs in again. The app refreshes its access token in the background during those 7 days.

---

## 5. Features and what the app must do

Everything below is in **V1**. The API for all of it is **done**; the web is done; the app is to build.

### 5.1 Sign-in and account
Login, two-factor code (or recovery code), forced password change, two-factor setup (QR code or key, then 10 recovery codes), change password, profile, logout. Re-load the user's profile and permissions every time the app comes to the foreground.

### 5.2 SO Home
Assigned distributor and zone, today's invoice count and value, this month's primary, secondary and collection totals with **target progress**, a big **New Invoice** button, a **Check In / Check Out** button, a **sync status** chip and a **tracking status** chip.

### 5.3 Outlets (offline-capable)
SOs add outlets in the field **with their GPS location**, even offline. Admins fix and merge duplicates. The SO sees outlets of their distributor(s).

### 5.4 New Invoice (offline-capable, the core flow)
1. Pick the **distributor** (only if the SO has several; an SO can only use distributors an Admin assigned).
2. Pick or add the **outlet**.
3. Pick **products** and quantities from the cached catalogue.
4. The app shows an **estimated** total; the **server** calculates the real one.
5. Save. **Offline, it's saved on the phone and syncs automatically later with no duplicates** (the app generates the invoice's ID once; sending it again returns the same invoice).
6. Silently attach a GPS fix to the invoice (no prompt; best-effort; only Admins ever see it).

Rules: invoices use **TP** prices (a setting can switch it). Invoices **can't be edited**. Only an Admin can **cancel** one, with a reason. Every invoice has a **PDF** to share. Lines keep the price at the time of sale, so later price changes never alter old invoices.

### 5.5 Invoices
History with filters and detail; PDF share; cancel (Admin only).

### 5.6 Products and pricing
Products in categories, **no images**. MRP is entered; TP and DP are **calculated by the server** from global percentages, which a product can override. The app caches the catalogue for offline use and refreshes it with delta sync. Admins manage products and pricing (bulk Excel import is web-only).

### 5.7 Primary sales, collections and outstanding
Recorded by **Admin and Super Admin**. SOs and managers view those of their distributors. The outstanding balance comes from the server.

### 5.8 Targets
Three monthly targets per SO: **primary, secondary and collection**. The server calculates achieved, remaining and %. **SOs can only view their targets**, never edit them. Admins set and revise them (every change is logged). Managers see their team's.

### 5.9 Attendance
- **Manual** check-in and check-out, never automatic.
- **App:** an exact GPS fix on check-in **and** check-out, **plus a selfie from the in-app camera** (front camera, no gallery uploads) for SO, ASM and RMM; optional for Admins. Available on an Attendance screen and as a quick button on Home.
- Everyone checks in; **only SOs are tracked**, and only while checked in.
- Check-in and check-out are **today only, at the server's time, online**. Every role can record in the app; on the web only Admins can. Optional breaks.
- A working day without a check-in counts as **absent** (and costs the days of pay set in Settings, 1 to 31) unless an Admin marks it as leave. Every 3 late days (a setting) cost more (also a setting).
- **Forgot to check out?** The next day the app opens with a popup that can't be closed: when did you leave, and why. The time applies at once and check-in works again; an admin reviews it later (approve, or set the correct time).
- Views: own history, plus a daily and monthly view of the team for managers.

### 5.10 Field tracking and the alarm (the hardest part)
For **SOs, only while checked in**, during working hours:
- The phone sends **location pings** in batches, efficient on battery, and keeps them while offline.
- If the SO stays within **~50 m of one spot for 20 minutes**, the **phone itself** rings a loud alarm and vibrates, **even in the background, with the screen locked, and offline**. Activity in the app (taking an order, moving) resets the timer. The SO taps **"I'm working"** or **"Acknowledge"**.
- If the SO leaves **all the areas they're posted to** (zone exit), the server detects it and the SO's phone rings with "You are outside your area".
- If GPS is off or pings stop for 15 minutes, the **server** raises a "signal lost" alert.
- **Escalation** (run by the server): the **ASM** gets the alarm first, everyone higher gets a normal notification. No response in **5 minutes** → the **RMM** gets the alarm. Still none → **Admin and Super Admin**. The manager's alarm shows the SO, how long they've been inactive, a map pin, and **Call SO** / **Acknowledge**.
- Radius, time limit, working hours and escalation wait are **settings**, global and per SO.
- Everything is logged in a **field activity log** managers can browse.

The live map of SOs is **web-only**; the app's pings and alerts feed it.

### 5.11 Management Home, reports and drill-down
- Headline figures (sales, collection, target achievement, invoices, field alerts, pending approvals). **Every figure can be tapped** to drill down.
- **Drill-down:** zone → distributor → SO → individual invoices, for secondary sales, primary sales or collection, over any period.
- Reports: sales, collection, target achievement, daily invoice stats, field activity. (Excel export is web-only.)

### 5.12 Notifications and announcements
Push via **Firebase** (project "Velora"): new targets, announcements, user approvals, field alerts and alarms, plus a silent message when tracking settings change. In-app notification list with unread count. **Announcements** are sent by managers to everyone, to roles or to zones; the app shows the received ones (and lets permitted users send them).

### 5.13 Payroll (read-only in the app)
Every user sees **their own payslips** (month, earnings, deductions, net pay, paid or unpaid). Managers see those of people below them. Running payroll is web-only.

### 5.14 Admin screens
Users and approvals, roles and permissions, zones and areas, distributors and SO assignments, products, tracking settings. These are all available in the API and must be reachable in the app for users with the permission.

---

## 6. Rules that shape the whole app

1. **Permissions decide everything visible.** Hide what the user can't do. A `403` from the API means the app showed something it shouldn't have.
2. **Never calculate money.** Display the server's figures. Money arrives as strings (`"1250.00"`); format them, don't do float maths on them.
3. **Offline-first for field work.** Outlets, invoices, location pings and alarm responses work offline and sync later, in order, without duplicates. Dashboards show their last loaded copy offline.
4. **Formats:** money `৳ 1,25,000.00` (lakh/crore grouping), dates `DD/MM/YYYY`, 12-hour time `11:30 am`, everything in **Asia/Dhaka**.
5. **Errors:** switch on the API's `error.code`, show a friendly English sentence. Never show raw server messages.
6. **Send the device headers** (app version, platform, OS, install ID, model, network type, carrier, time zone, screen) on every request. Every action is logged with them.
7. **Error tracking is required:** the Sentry SDK, pointed at our own server (we give you the address). Send the user ID only: no location, tokens or request bodies.
8. **All data is kept for life**, location pings included. Nothing is deleted by the app.
9. **Security first:** tokens in secure storage (Keychain / Keystore), never in plain storage or logs.

---

## 7. Platforms and stores

- **Android and iOS.** Most SOs use mid-range Android phones (Xiaomi, Samsung, Oppo, Vivo, Realme), so Android is the priority for testing background location and the alarm.
- **iOS ships on the public App Store.** The client will apply for Apple's **Critical Alerts** entitlement (so the alarm can sound in silent mode). App Review will look closely at "Always" location; the purpose text must be clear.
- Recommended stack: React Native with Expo (dev client) or Flutter. Details in [README.md](README.md).

---

## 8. Timeline

| Date | Milestone |
|---|---|
| By 9 Dec 2026 | Field-tracking test on real phones: background location, alarm on a locked screen, battery use |
| **25 Dec 2026** | **V1 launch** (everything in section 5) |
| 26–31 Dec 2026 | Testing with the client (UAT) and fixes |

If the launch has to move, it moves; the scope isn't cut.

---

## 9. What you get from us

| | |
|---|---|
| API docs | This folder and [../api/](../api/README.md), also readable inside the web app's developer guides with "mark as done" tracking |
| API changes | Announced in [../api/changelog.md](../api/changelog.md). Check it before each build |
| Test accounts | One per role on production (Admin, RMM, ASM and two SOs in different zones), **sent to you privately**, never written in the docs |
| Firebase | Access to the "Velora" project to register the apps and download their config |
| Error tracking | The Sentry DSN for our self-hosted error server |
| Brand assets | The Velora logo; app icon source files to follow |

**Questions:** ask us before guessing. When an answer changes a rule, we update these docs so the app, the web and the server stay in step.
