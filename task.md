# Velora mobile app: task tracker

Launch target: **25/12/2026**. `[x]` done · `[~]` in progress · `[ ]` to do.
Specs live in [docs/](docs/): `docs/mobile/*` for the app, `docs/api/*` for endpoints.

## 0. Setup
- [x] Read the docs; move them into `docs/`
- [x] Flutter project, app ID `com.velora.app`, Android + iOS
- [x] Theme tokens, Poppins + Hind Siliguri (৳), Lucide icons
- [x] Formatters: lakh money, `DD/MM/YYYY`, 12-hour time, Asia/Dhaka
- [x] API client: device headers, request ID, single-flight token refresh
- [x] Error reporting (GlitchTip) with the privacy rules; one-line host change in `env.dart`
- [x] Local database (outbox, ping buffer, sync meta)
- [x] Logos and splash
- [x] Runs on the real phone (Galaxy A14, Android 15)
- [ ] App icon (launcher) from the logo
- [ ] Firebase config files (Android + iOS) from the server team
- [ ] First git commit

## 1. Sign-in
- [x] Login, 2FA code, recovery code
- [x] Forced password change, 2FA setup (QR, key, recovery codes, skip)
- [x] Session restore, offline start from the saved profile
- [x] Restricted-session handling (password change / 2FA setup required)
- [x] Tests: 29 passing (75 in the app now)
- [ ] Verify the 2FA path on the phone with a manager account

## 2. Design system (from the reference UI)
- [x] Soft rounded cards on warm ivory, floating emerald pill tab bar (active tab shows its label)
- [x] Shared pieces in `lib/core/widgets/soft.dart`: circle icon button, stat tile, pill chips with counts, search pill, status pill, gold tag, progress bar, section header
- [ ] Restyle the sign-in screens to match
- [ ] Run the ui-ux-pro-max pre-delivery checklist on every screen (largest text size, small phone)

## 3. SO screens
- [x] SO Home: greeting, distributors, today, month totals, target progress, sync chip, offline copy (live data, checked on the phone)
- [ ] SO Home: tracking chip (after field tracking) (every button is wired now)
- [x] Offline catalog and outlets: local tables, delta sync with `serverTime`, refreshed on start, foreground, network return and every 30 min
- [x] New Invoice: distributor picker, outlet search, categories, quantity steppers (tap the number to type), estimated total, review sheet with note; works in airplane mode (checked on the phone)
- [x] Add outlet offline, with a GPS fix (checked on the phone, ±15 m)
- [x] Sync engine: outlets before invoices, client UUIDs, backoff on 5xx/network, failed list with reason, one run at a time, only the owner's rows (7 tests)
- [x] Sync status screen: Needs attention / Waiting to send, Sync now, retry, delete
- [x] Silent GPS fix attached to the invoice when permission already exists (BR-4.10)
- [x] Logout warns about unsent work and clears the phone's data
- [x] First real sync against the server: INV-2612-000173 (Arif, New Rupali Store, ৳ 450.00, 10/12/2026). Test data: an Admin can cancel it
- [ ] Background sync when the app is closed (WorkManager, every ~15 min)
- [ ] Edit a failed invoice (e.g. remove an inactive product) instead of only retry/delete
- [ ] Warn when the phone clock is off by more than 5 minutes (`/auth/me` serverTime)
- [x] Invoices tab: search, date chips (Today, Yesterday, 7 days, This month, Custom), status filter, paging, unsent invoices first, offline falls back to this phone's copy (checked on the phone: 34 this month)
- [x] Invoice detail: lines, totals, copyable number, cancelled reason, Share PDF (checked on the phone), Cancel with reason (`invoices.cancel` only; not tried yet: needs an Admin)
- [x] After saving a new invoice, its detail opens
- [ ] Invoices: server-side search (the API has no `search` on `/invoices`; search only covers the loaded pages)
- [x] Outlets tab: offline list, search (name, owner, phone, address, area), distributor chips with counts, location pin, Not synced badge, pull to refresh, add outlet (asks the distributor when there are several) (checked on the phone: 20 outlets)
- [x] Outlet detail: details, Call, Open Map (opens Google Maps, checked), New Invoice with the outlet chosen, latest invoices (server + unsent)
- [x] Attendance tab: today banner (also on Home), month grid with letters (P, I, A, O, H, S), day list with time spans, day sheet with both selfies (checked on the phone with Arif's real December)
- [x] Check In / Check Out: in-app front camera (no gallery), GPS fix with accuracy, saved offline, sent as multipart with the selfie; a check-out waits for its check-in; Already checked in/out counts as done (6 sync tests)
- [x] Real check-in on the phone: Arif, 11/12/2026 9:06 am, selfie stored, GPS ± 15 m, synced in 7 s
- [ ] Real check-out on the phone
- [ ] Attendance: holidays for SOs (`/settings/calendar` needs `attendance.view`; SOs see Fridays off only) and leave days (only in the managers' monthly view)
- [ ] Attendance: team daily / monthly views for managers (`attendance.view`)
- [x] Targets (view only): own targets by month (More → Targets, or tap This month on Home), achieved of target, coloured progress, to go; managers also get team totals and each SO; works offline from the last load (checked on the phone)
- [ ] Targets: set targets (`targets.manage`) and SO target history
- [x] Primary sales, collections, outstanding (More → Primary Sales / Collections): month of entries, distributor chips (a picker beyond 4), month total, all-time outstanding or advance per distributor or summed, entry details, Void for `*.void` only; works offline from the last load (checked on the phone: Dec primary ৳ 6,45,000.00, collections ৳ 4,61,000.00, outstanding ৳ 12,72,000.00, matching Targets)
- [ ] Primary sales / collections: recording form (`*.create`, Admin tool); Void not tried (needs an Admin); distributor list loads the first 100 only (enough for SOs, not for a large manager scope)
- [x] Payslips (read only, More → Payslips): months with net pay and Paid / Partly paid / Unpaid; detail with net pay, paid and due, earnings and gross, deductions in red incl. absence (days × day rate), payments, office note; works offline from the last load (checked on the phone: Nov 2026 ৳ 28,000.00 − ৳ 700.00 − ৳ 1,076.92 = ৳ 26,223.08)

## 4. Field tracking (overdue since 09/12)
- [ ] Background location pings on the phone, screen locked
- [ ] Full-screen alarm and respond flow
- [ ] Battery-killer onboarding per brand
- [ ] `X-Network-Carrier` header

## 5. Manager and admin screens
- [ ] Management Home (KPIs, field card, approvals)
- [ ] Drill-down: zone → distributor → SO → invoice
- [ ] Field Activity
- [ ] Admin screens (by permission)

## 6. Notifications
- [ ] FCM token registration, `DELETE /devices` on logout
- [ ] Notifications and announcements screens

## 7. Release
- [ ] Release signing, Play Store listing
- [ ] Transistor licence (client approval needed)
- [ ] iOS build (needs a Mac and Apple Developer account)
