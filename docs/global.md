# Global Plan: Velora

> **Current stage:** Phase 0, Foundation. Docs are written, the tech stack is final, and both repos are scaffolded, the DB schema v1 is migrated and seeded, the global guards and `ScopeService` are in, server auth, the web API client, web auth and pg-boss are done (2026-12-03); web formatting is done; P1 master data has started: Users, Roles and Territory, Distributors, Products, the Excel product import, tracking settings and the audit log reader on the server are done, so P1 server work is complete (2026-12-03); the user's UI guide is ported into the web component library (D-055); the web Products, Excel import and Settings pages (pricing, tracking, audit log) are done (2026-12-03), Users and approvals, Roles, Territory, Distributors with SO assignment and Categories (2026-12-04), so P1 is complete; P2 Transactions has started: Outlets, Invoices with the PDF, Attendance, Primary sales and collections and Targets on the server are done (2026-12-04), so P2 server work is complete; the web Invoices, Attendance, Primary sales, Collections and Targets pages are done (2026-12-04), so P2 is complete; invoices now also carry a silent, admin-only location (D-057); P3 has started: the dashboard, drill-down and target report APIs are done (2026-12-04); the web dashboard, drill-down, daily invoices and target achievement pages are done (2026-12-04); tracking on the server is done (pings, alerts, escalation, signal lost, per-SO settings; 2026-12-04); notifications and announcements on the server are done (push, inbox, every type; 2026-12-04); the web announcements page is done (2026-12-04); the developer guides are in the web app with done tracking (F-49, 2026-12-04); the field activity report, the web field alerts log and per-SO tracking settings are done, and timestamps are stored in UTC (SD-035, 2026-12-04), so P3 is complete; the former V1.1 scope is now V1 (D-060, 2026-12-04); the live SO map is done, ahead of order at the user's request (F-35, 2026-12-04); zone exit is done (F-34, 2026-12-05); CI and Dependabot run in both repos (F-44, 2026-12-05); two-factor login is done (F-43, 2026-12-05); leave, the work calendar and day-rate settings are done on server and web (F-48, 2026-12-05); payroll is done on server and web (F-36 to F-39, 2026-12-05); Excel export is done on server and web (F-25, 2026-12-05), so P3b is complete. P4 hardening is under way: e2e, security, the load test, the backup drill, the role walkthrough, the Coolify `deploy/` files and the production seed with the first data load are done (2026-12-05); next is the logged-in ZAP scan, then ISS-004 and ISS-003. Deploy last (P5, D-061). Client answered the open questions (2026-12-03): V1 gains attendance check-in with selfie, invoice PDF and admin setup on the web. Tasks: §7.
> **Last updated:** 2026-12-05
> **Quality bar:** production grade and security first (D-030). Single client, single-tenant (D-020).

## 1. What we're building

An internal system for a consumer products company that sells through distributors across geographic zones. It covers the distributor network, Sales Officers (SOs), territories, product pricing, invoices (secondary sales), primary sales, collections, monthly targets, field activity tracking with escalation, and payroll. The full requirements are in [brief.md](brief.md).

**Goal:** give management real-time visibility into distributor operations and SO activity, and make daily field sales and target tracking simple.

## 2. Who builds what

| Part | Built by | Where | Notes |
|---|---|---|---|
| Backend: REST API, database, background jobs, push | **Us** | [server/](server/) | One shared backend. **All calculations happen here.** |
| Web app (companion for big-screen work) | **Us** | [client/](client/) | Dashboards, reports, Excel upload, payroll, settings |
| Mobile app (Android & iOS, the complete system) | **External mobile dev (friend)** | Their own repo | Built against our API. Their docs: [server/docs/mobile/](server/docs/mobile/) and [server/docs/api/](server/docs/api/) |

**The mobile dev is blocked until the API exists.** So the API contract docs and a live **staging API** come first, and we ship modules to staging as soon as each one is done instead of waiting for the end.

## 3. Release plan

| Release | Date | Content |
|---|---|---|
| **V1 (launch)** | **2026-12-25** (target) | Everything in [features.md](features.md), including payroll, two-factor login, zone exit, the live map and Excel export. |
| Testing and finalization | 2026-12-26 → 2026-12-31 | Per the brief. UAT with the client, bug fixes, real data loaded. |

There is no V1.1 (D-060). We launch once everything is done: if the full scope isn't ready by Dec 25, the launch moves rather than features being cut.

**Order of work (D-061):** everything that doesn't need a server is finished first, on the dev machine: the remaining features (P3b), then hardening, security and load tests (P4). Only then do we deploy server and web (P5), which needs the client's hosting and domain (Q-017, expected in 3–4 days from 2026-12-04).

### Scope summary

- **V1 (core, done on server and web):** auth and users with approval; roles, permissions and custom roles; zones, areas, distributors and SO assignment; categories, products, pricing and Excel import; outlets; invoices with offline sync, cancel and PDF; primary sales; collections and outstanding balance; targets and achievement; attendance check-in and check-out (app selfie plus GPS); admin setup on the web too (D-044); SO and management dashboards; drill-down; core reports; announcements and push; location pings; inactivity buzzer, "I'm working" and field activity log; escalation; tracking settings; audit log.
- **V1 (added by D-060, formerly V1.1):** two-factor login (TOTP) for Admin and Super Admin, payroll (profiles, runs, payslips, attendance deductions, leave marking, lock and audit, D-048), zone-exit detection (area boundaries drawn on the web, SOs posted to areas, D-062), live SO map, Excel/PDF exports.
- **Planned, not scheduled:** bulk invoice PDF (D-043).

## 4. Phases (V1)

| Phase | Dates | Work | Exit criteria |
|---|---|---|---|
| **P0 Foundation** | Dec 2 → Dec 4 | Docs, scaffold server and client, Prisma schema v1, auth, pg-boss, Sentry, Dockerfile and Compose, API contract draft to mobile dev, staging VPS up (CI/CD and Dependabot as soon as remotes are connected) | Mobile dev has docs and can log in on staging |
| **P1 Master data** | Dec 5 → Dec 9 | Users and approval, roles and permissions, zones and areas, distributors, SO assignment, categories, products, pricing, Excel import, settings | Admin can set up the full territory and product catalog |
| **P2 Transactions** | Dec 10 → Dec 14 | Outlets, invoices and offline-sync idempotency, primary sales, collections, targets and achievement | An SO can invoice (online and offline) and targets update |
| **P3 Visibility and field** | Dec 15 → Dec 20 | Dashboards, drill-down, reports, notifications, announcements, push, location pings, alerts, escalation jobs, activity log | Managers see live numbers and alerts escalate |
| **P3b Extended scope** (D-060) | Dec 5 → Dec 16 | CI and Dependabot, two-factor login, attendance leave and working-day calendar, payroll, Excel export, zone boundaries and zone exit, live map | Every feature in [features.md](features.md) is done on server and web; payroll runs for a month; Admin and Super Admin log in with 2FA |
| **P4 Hardening, local** (D-061) | Dec 17 → Dec 21 | E2E and isolation tests for every module, security tests (ZAP against a local build, audit, gitleaks), load test on seeded data, backup and restore drill, every role tested in the browser, open issues closed, `deploy/` files written | Pre-launch checklist done except the items that need the server; no open bugs |
| **P5 Deploy and launch** (needs hosting, Q-017) | Dec 22 → Dec 25 | VPS and Coolify, staging, GlitchTip, `deploy.yml`, ZAP and TLS on staging, staging smoke test with every role, mobile dev handoff, production deploy, real data load, `v1.0.0` | **V1 live** |
| Testing | Dec 26 → Dec 31 | UAT, fixes | Client sign-off |

The web client follows the server by about a day for each module. The mobile dev should run a **field-tracking spike on real Android and iOS phones in week 1** (it's the biggest technical risk).

## 5. Tech stack (final as of 2026-12-03; see [decisions.md](decisions.md) for why)

| Layer | Choice | Decision |
|---|---|---|
| Backend | Node.js 24 LTS, TypeScript (strict), **NestJS**, **Prisma**, **PostgreSQL 16** | D-003, D-023 |
| Auth | JWT access token (15 min) + rotating refresh token (session ends 7 days after login, D-066), argon2id passwords; TOTP two-factor, required of everyone by default (global and per-user rule) | D-027, D-065 |
| Background jobs | **pg-boss** (queue inside PostgreSQL): escalation as delayed jobs, signal check and cleanup as schedules. No Redis | D-022 |
| Push | Firebase Cloud Messaging (Android, plus iOS via APNs) through `firebase-admin` | D-013 |
| Excel | `exceljs` | |
| API docs | Hand-written guides in `server/docs/api/` plus generated OpenAPI (Swagger) | D-014 |
| Web | **React 19 + Vite + TypeScript, TanStack Router, TanStack Query (API data), Zustand (browser-only state)**, plain CSS (tokens + CSS Modules), Radix primitives, react-hook-form + zod, Recharts, react-i18next | D-021, D-035 |
| Web ↔ API types | Generated from the server's OpenAPI with `openapi-typescript` (no shared monorepo) | |
| Mobile (recommendation only) | React Native (Expo) or Flutter. It's the mobile dev's call; see [server/docs/mobile/README.md](server/docs/mobile/README.md) | D-005 |
| Hosting | **Hostinger VPS with Coolify** running our Docker images; staging and production kept separate. Domain still TBC ([Q-017](decisions.md)) | D-024, D-045 |
| CI/CD | **GitHub Actions**: lint, typecheck, tests, `npm audit`, gitleaks, image build to GHCR; Coolify deploys `main` to staging on push and `release` to production by hand (SD-039) | D-025 |
| Dependency updates | **Dependabot**: weekly updates plus immediate security updates | D-028 |
| Error tracking | **Sentry SDKs** on server, web and mobile, reporting to a **self-hosted GlitchTip**, with PII off | D-026, D-050 |
| Logging | pino (structured JSON), request IDs, no secrets in logs | |

### Beyond the frameworks (operational plan)

1. **Docker Compose deployment** (D-024): rebuild any server with one command. Set up in P0.
2. **CI/CD** (D-025): every push is checked; staging deploys automatically. Set up as soon as remotes are connected.
3. **Error tracking** (D-026, D-050): Sentry SDKs on server and web in P0, the mobile dev adds the SDK; GlitchTip is self-hosted on the VPS.
4. **Two-factor login for everyone** (D-027, D-065): V1 (D-060). Required by default; Super Admin sets it globally and per user.
5. **Location data growth** (D-029, D-049): pings are kept forever; partition by month once the table passes ~50M rows (about year 3).
6. **Dependabot** (D-028): enabled with the remotes.

## 6. Environments

| Env | API | Web | Purpose |
|---|---|---|---|
| Local | `http://localhost:3000/api/v1` | `http://localhost:5173` | Dev |
| Staging | `https://api-staging.<domain>/api/v1` | `https://app-staging.<domain>` | Mobile dev integration and client demos. Seeded test data |
| Production | `https://api.<domain>/api/v1` | `https://app.<domain>` | Live from Dec 25 |

## 7. Task checklist (the only task list; tick with the date)

> Feature-level status lives in [features.md](features.md). Task-level work lives here. Nowhere else.

### P0 Foundation (Dec 2 → Dec 4)
**Project**
- [x] Read the brief, flag risks and gaps (2026-12-02)
- [x] Create `server/` and `client/` with separate git repos (2026-12-02)
- [x] Write the global and per-folder docs, the API contract draft and the mobile guide (2026-12-02)
- [x] Finalize the tech stack and operational plan (2026-12-03)
- [x] Docs cleanup: one place for status (2026-12-03)
- [x] Send the open questions to the client; answers recorded as D-038 to D-050 (2026-12-03)
- [x] Get answers to Q-015 and Q-024 to Q-026, plus the day-rate base (D-046, D-051 to D-054) (2026-12-03)
- [ ] Still open: the domain (Q-017, client will tell us) and check-in without check-out (Q-027)
- [x] Connect the git remotes and push both repos to GitHub (2026-12-03)

**Server**
- [x] NestJS scaffold: config validation, Prisma service, health, response and error format, Swagger, pino plus request ID, Sentry (2026-12-03)
- [x] `Dockerfile` (multi-stage, non-root), `compose.yml` (local db), `.dockerignore` (2026-12-03; not yet built locally: no Docker on the dev machine)
- [x] `schema.prisma` v1 and the first migration; DB users `dsms_owner` and `dsms_app` (2026-12-03)
- [x] Seed: permission catalog, 5 system roles plus mapping, Super Admin, settings defaults, demo data (non-prod) (2026-12-03)
- [x] Global deny-by-default guards (JWT, permissions) plus the route-enumeration test; `ScopeService` (subtree CTE) (2026-12-03)
- [x] Auth: login, refresh (rotation and reuse detection), logout, `/me`, change password, device tokens (2026-12-03)
- [x] pg-boss setup (module, worker toggle, dead-letter to Sentry) (2026-12-03)

**Client**
- [x] Vite + React + TS scaffold, plain CSS (D-035), Sentry (2026-12-03)
- [x] TanStack Router (file-based) with AppShell (top bar since D-055), 404/403 (2026-12-03)
- [x] API client (refresh logic, request ID), generated types script (2026-12-03)
- [x] Zustand `authStore` (memory only); login, splash refresh, `me`, `can()` / `<Can>`, `beforeLoad` guards, logout, change password (2026-12-03)
- [x] `format.ts` with tests, Bangladesh formats only (D-033); react-i18next removed (D-032) (2026-12-03)

### P1 Master data (Dec 5 → Dec 9)
**Server**
- [x] Users: CRUD, approval flow, deactivate, reset password, subtree listing (2026-12-03)
- [x] Roles: CRUD custom roles, set permissions (2026-12-03, server)
- [x] Territory: zones and areas CRUD, move area, merge zones (2026-12-03)
- [x] Distributors: CRUD, SO assignments, summary (2026-12-03)
- [x] Products: categories, products, `PricingService`, pricing settings (2026-12-03)
- [x] Excel import (dry run, then commit) and template download (2026-12-03)
- [x] Settings module (tracking settings) and audit log reads (2026-12-03)

**Client**
- [x] Gate: the user's design guide received and ported in full to tokens and `ui/` (D-055); guide folder deleted (2026-12-03)
- [x] Products list and edit, categories (`/products` 2026-12-03; `/products/categories` 2026-12-04)
- [x] Excel import (template, preview, commit) (2026-12-03)
- [x] Settings: pricing, roles and permission matrix (pricing 2026-12-03; roles `/settings/roles` 2026-12-04)
- [x] Admin setup pages: users and approvals, territory, distributors and SO assignment (D-044) (2026-12-04)

### P2 Transactions (Dec 10 → Dec 14)
**Server**
- [x] Outlets (client UUID, `updatedSince`, admin edit and merge) (2026-12-04)
- [x] Invoices: idempotent create (SO, or ASM/RMM covering below them, D-042), numbering, snapshots, list and detail, cancel (audited) (2026-12-04)
- [x] Invoices: silent admin-only location per invoice (D-057, BR-4.10; best-effort, app-only capture) (2026-12-04)
- [x] Invoice PDF (D-043; Bangla-capable, SD-032) (2026-12-04)
- [x] Attendance: check-in and check-out with GPS and selfie (private photo storage), list and history in scope (D-047) (2026-12-04)
- [x] Primary sales and collections (create, void, SO attribution) (2026-12-04)
- [x] Targets: set and revise, `AchievementService`, `/targets/me` (2026-12-04)

**Client**
- [x] Invoices list, detail, create, cancel and PDF (2026-12-04)
- [x] Attendance: Admin check-in on the web, attendance list and history (2026-12-04)
- [x] Primary sales and collections (list plus record) (2026-12-04)
- [x] Targets grid (set and bulk) (2026-12-04)

### P3 Visibility and field (Dec 15 → Dec 20)
**Server**
- [x] Dashboard: SO and management (2026-12-04)
- [x] Reports: drill-down `GET /reports/sales` (grouped by zone, distributor, SO, day; covers daily invoice stats and collections) (2026-12-04)
- [x] Reports: target achievement (`/reports/targets`) (2026-12-04)
- [x] Reports: field activity (`/reports/field-activity`) (2026-12-04)
- [x] Notifications: FCM via `push.send` job, list, read; field alert pushes (2026-12-04)
- [x] Notifications: send the other types (target set or revised, user pending approval and approved, tracking config changed) (2026-12-04)
- [x] Live updates: Socket.IO gateway, authenticated handshake, `notification:new` and `notifications:unread`, sockets closed when the session ends (D-058) (2026-12-04)
- [x] Announcements on the server (2026-12-04)
- [x] Tracking: config, pings batch, last location, alerts, SO response, manager response (2026-12-04; pushes 2026-12-04)
- [x] Jobs: `alert.escalate`, `signal.check` (no ping cleanup: data is kept forever, D-049) (2026-12-04)
- [x] Tracking settings: global and per-SO overrides (2026-12-04)

**Client**
- [x] Management dashboard (KPI cards; link to the plain lists until the drill-down page exists) (2026-12-04)
- [x] Drill-down page (`/reports/drill`; dashboard cards open it) (2026-12-04)
- [x] Reports: daily invoices, targets, field activity (2026-12-04)
- [x] Field alerts log and detail; tracking settings, global and per SO (2026-12-04)
- [x] Notifications inbox, announcements, audit log page (audit log page done 2026-12-03; notifications bell and inbox 2026-12-04; announcements 2026-12-04)
- [x] Web: live notifications over the socket (D-058); polling only while disconnected (2026-12-04)
- [x] Developer guides in the app (F-49, D-059): API `/dev-docs` plus web `/dev-docs` with copy, download and shared done marks; "App implementation" added to the notifications, tracking and settings guides (2026-12-04)

### P3b Extended scope (formerly V1.1, D-060), **current**
- [x] Web: main menu moved into a left drawer, top bar keeps 5 quick links on a PC (CD-024) (2026-12-04)
- [x] Web: management dashboard redesigned from the user's reference (CD-027): gradient hero, sales chart (month and year), today's figures, targets, rankings, team, alerts, recent invoices; server adds comparison period, top SOs and `/dashboard/management/trend` (2026-12-05)
- [x] CI and Dependabot (F-44): `ci.yml` (lint, format, typecheck, tests, e2e on Postgres, `npm audit`, gitleaks, docker build) and `dependabot.yml` in both repos; CI-003/004/005 closed first (2026-12-05). Deploy workflows: P5
- [x] Two-factor login (server and web; app via the API docs): code step at login, setup with QR plus recovery codes (F-43) (2026-12-05)
- [x] Attendance leave marking, working-day calendar, day-rate basis setting (F-48) (2026-12-05)
- [x] Payroll (server module and web pages): salary profiles, monthly run, payslips, month lock and unlock, rules in D-048 (F-36 to F-39) (2026-12-05)
- [x] Area boundaries drawn on the web and SOs posted to areas (F-34, D-062) (2026-12-05)
- [x] Zone-exit detection from pings (F-34, BR-7.7) (2026-12-05)
- [x] Live location endpoint and map page (F-35) (2026-12-04)
- [x] Report Excel export (F-25) (2026-12-05)

### P4 Hardening, local (Dec 17 → Dec 21; nothing here needs the server)
- [x] Server e2e: auth, isolation for every module, privilege escalation, invoice idempotency and offline sync, escalation jobs, payroll maths, 2FA (2026-12-05; cross-module `isolation` e2e added, server 1f3d3f5)
- [x] Security: the local items of the pre-launch checklist ([server/docs/security.md](server/docs/security.md#pre-launch-security-checklist-p4)): route-guard test, `npm audit` (high and critical) and gitleaks on full history in both repos, OWASP ZAP scan against a local production build, with findings fixed (2026-12-05; server 50d4a7a, 43b42a8. ZAP with a login: ISS-008)
- [x] Load test on seeded data (100+ SOs, a year of invoices and pings): ping batches, invoice sync, dashboard and report timings; add indexes where slow (2026-12-05; 120 SOs, 749k invoices, 20M pings, ~85× write headroom, no index needed; [server/test/load/](server/test/load/README.md), server 8eb6bae)
- [x] Backup and restore drill on the local database (`pg_dump` → fresh database → app runs), written up as the runbook (2026-12-05; 5.2 GB dumped in 2.5 min, restored in 3.5 min, 52 tables identical, API healthy; runbook in [server/docs/deployment.md](server/docs/deployment.md#restore-runbook), server 6aa0dc6)
- [x] Web tested in the browser with every role (Super Admin, Admin, RMM, ASM, SO); production build and bundle size check (2026-12-05; 8 accounts × 36 routes, dev and production build identical, no errors; drawer links match guards exactly; core chunk 173 kB gzipped, CD-025)
- [x] Close every open item in `server/docs/issues.md` and `client/docs/issues.md`, or record why it waits (2026-12-05; ISS-001, 003, 004 and 008 each say why they wait; the client has none open)
- [x] `deploy/`: production Compose, nginx (web plus the CSP and security headers), backup script, env templates. Written now, run in P5 (no Docker on the dev machine) (2026-12-05; Coolify-native, SD-039 and CD-026; web CSP checked in the browser; the per-IP login limit moved into the API; server a0d0dc3, ce5a468, client 9abc651)
- [ ] ZAP scan logged in as Admin and as SO against a throwaway seeded database (ISS-008)
- [ ] Close ISS-004 (decompressed-size check on the product import) and ISS-003 (an e2e run gets its own job queue)
- [x] Production seed and the real-data load path (zones, distributors, products) tested locally (2026-12-05; runbook in server/docs/deployment.md)
- [x] Stat cards on every list page (F-50, D-064; user request 2026-12-05): `GET …/stats` beside 12 lists with e2e checks, cards on 25 web pages, checked in the browser as Admin (2026-12-05)

### P5 Deploy and launch (needs the client's hosting and domain, Q-017)
> Live state, problems solved and the detailed open list: [deployment.md](deployment.md) (D-070).
- [x] Coolify on the VPS, GitHub App, Coolify on HTTPS; temporary sslip.io addresses until the domain (2026-12-09)
- [ ] VPS hardening (SSH keys, close port 8000), real DNS for `api`, `app`, `errors` (Q-017)
- [x] ~~Staging deploy~~ dropped for now (SD-040). CI-gated deploy from `main` working (server d29ac79, POST fix 256b84e; first run green 2026-12-09)
- [ ] GlitchTip on the VPS; server and web DSNs set (F-45)
- [ ] Security items that need the server: ZAP baseline against staging, SSL Labs A and HSTS, unique production secrets, backup restore on the VPS
- [ ] Smoke test on staging with every role; mobile dev gets the docs, staging URL and test accounts
- [x] Production deploy, server: `velora-prod` live, health ok, local data copied for the client demo, daily backup tested, tag `v1.0.0` (2026-12-09)
- [x] Production deploy, web: `velora-web-prod` live with CI auto-deploy from `main` (CD-028) (2026-12-09)
- [ ] Off-server backup copies; restore tested on the VPS
- [ ] Before real go-live: clean demo/test data out of production (keep products), then the real data load


## 8. Next steps (in order)

1. **Web UI first (user request, 2026-12-04):** ~~menu restyle~~ (done 2026-12-04) → ~~dashboard redesign with charts~~ (done 2026-12-05).
2. **P3b (D-060), in this order:** ~~CI and Dependabot (F-44)~~ (done 2026-12-05) → ~~two-factor login (F-43)~~ (done 2026-12-05) → ~~leave marking and working-day calendar (F-48)~~ (done 2026-12-05) → ~~payroll (F-36 to F-39)~~ (done 2026-12-05) → ~~Excel export (F-25)~~ (done 2026-12-05). P3b complete. ~~Live map (F-35)~~ and ~~zone exit (F-34, server and web)~~ done 2026-12-05, ahead of order.
3. **P4 hardening, local:** ~~tests~~, ~~security~~, ~~load~~, ~~backup drill~~, ~~role walkthrough~~, ~~issues~~, ~~`deploy/` files~~, ~~production seed and data load~~ (done 2026-12-05) → logged-in ZAP scan (ISS-008) → ISS-004, ISS-003 (§7).
4. **P5 deploy:** the server is live in production (2026-12-09). Server and web are live with CI auto-deploy (2026-12-09). Next: housekeeping, the mobile dev handoff, off-server backups. Full list: [deployment.md](deployment.md) §9.

## 9. Risks

| # | Risk | Impact | Mitigation |
|---|---|---|---|
| R-1 | 23 days for the full scope, now larger (attendance with selfie, invoice PDF, web admin pages) | Late launch | Launch moves instead of scope being cut (D-060); work stays in the P3b order |
| R-2 | Background buzzer on iOS when locked (Critical Alerts entitlement rarely granted; notification sound limited to ~30 s) | Field tracking weaker on iOS | Week-1 device spike; time-sensitive notifications plus a repeating local notification; apply for the entitlement early |
| R-3 | Android OEMs (Xiaomi, Oppo, Vivo, Samsung) kill background services | Missed pings and alerts | Foreground service, battery-optimization exemption onboarding, server-side "signal lost" detection |
| R-4 | GPS drift indoors (30–80 m) against a 50 m radius | False alerts | Ignore low-accuracy fixes; radius is configurable; tune with field data |
| R-5 | Mobile dev blocked on the API; staging only comes in P5 (D-061) | Late app | Contract docs and in-app developer guides (F-49) first; deploy the day hosting is ready if P4 is done |
| R-6 | Blocking TBCs unanswered | Rework | Working assumptions recorded; the schema is designed to absorb either answer |
| R-7 | Root docs aren't in git | Docs lost | Back up the root folder; move docs into a repo later if needed |
| R-8 | A security hole in access control (one user reading another's data, privilege escalation) | Data leak; loss of client trust | Deny-by-default guards, `ScopeService` on every query, automated isolation tests per module, OWASP ZAP scan before launch |

## 10. Repo map

See [CLAUDE.md](CLAUDE.md). Server docs index: [server/README.md](server/README.md). Client docs index: [client/README.md](client/README.md).
