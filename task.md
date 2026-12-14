# Velora mobile app: task tracker

Launch target: **25/12/2026**. `[x]` done · `[~]` in progress · `[ ]` to do.
Specs live in [docs/](docs/): `docs/mobile/*` for the app, `docs/api/*` for endpoints.

## Start here (next session)

**State at 11:15 pm 13/12.** 283 tests pass, analyzer clean, everything committed (not pushed; last code commit `9a06bc9`). The phone (Galaxy A14) has the **debug** build of `9a06bc9`, signed in as **Rakibul**, every permission granted (location "Allow all the time", no battery limits, full-screen alarm, notifications), text size normal (1.0). The phone has a **pattern lock**: ask the user to unlock it when needed. Install debug builds with `adb install -r build/app/outputs/flutter-apk/app-debug.apk`: a release build is signed with another key and the phone refuses it as an update (it would need an uninstall, losing sign-in and permissions). Work hours are 09:00–18:00. Test password: ask the user (never written down).

**Client check build** (given to the user 13/12 to pass on): `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-13.apk` (release, demo server, upload key, 1.0.0 (1), `9a06bc9`). Only the .apk goes to the client, never that folder (its README has the key password).

**Done 13/12**
- Day: Shakil's missed check-out popup (sent 6:00 pm + reason); Shakil's and Rakibul's check-ins; Rakibul's buzzer after unlock (Acknowledge resolved it); Roles / Zones & Areas / Settings as Farhana; first real server pushes (zone-exit buzzer, alert resolved); tracking stopped by itself at 6:00:23 pm and took its notification with it.
- Code: SO open-alert card opens the alert to answer, or a sheet (`6ec072b`); screen header wraps to two lines at the largest text (`b3f63f9`); Play's location notice before every location prompt (`9a06bc9`).
- Evening phone checks: Approvals (empty state) and New announcement at the largest text (Farhana); Imran (Chattogram) has the 11/12 Chattogram announcement; sign-in and two-factor setup screens in the new style (Imran, skipped); Imran's open-alert card opens the sheet; the location notice → system prompt → ± 23 m (Rakibul, check-out screen left without checking out).
- **Evening alarm run** (user OK'd a temporary override for Shakil, `workEnd 23:30`, `inactivityMinutes 5`, removed at 10:30 pm with `DELETE`; he's back on the global 09:00–18:00, 20 min):
  - [x] **Stillness alarm over the lock screen (fix `f098f6d`): passed 9:34:54 pm.** Shakil checked in, Velora swiped away, screen off: `notify(7001)`, `Should show fullScreenIntent while screen off`, `START … MainActivity`; the phone woke with "Are you working?" over the lock (`isKeyguardShowing=true`). I'm working resolved it on the server (`working`) and the app went back behind the lock.
  - [x] **Manager buzzer over the lock, screen off: passed 10:25:23 pm.** Shakil signed out while still checked in → the server's `signal_lost` → buzzer to Rakibul (signed in, phone locked): woke with the buzzer over the lock, no unlock.
  - [x] **Manager buzzer details (`b087b81`): passed.** "Shakil Ahmed: signal lost", "No signal for 21m", map pin, Acknowledge, Call Shakil, Open the alert. Acknowledge from the lock screen resolved it (by Rakibul Islam). Call not tapped (real number).
  - [x] **Badge clearing: passed 10:42 pm.** Firebase console test push (phone locked): in the shade, badge 20; Mark all read → shade empty, badge 0. Push token read with `adb shell run-as com.velora.app cat shared_prefs/com.google.android.gms.appid.xml`.

**Open on the phone, from 09:00 14/12 (in this order)**
1. **Missed check-out popups.** Rakibul's sent 14/12 8:51 am (6:00 pm, "App test day left open on purpose"); he's signed in again, not checked in. Still to do: Rakibul's check-in. Then sign in as Shakil: same for him, then check in (Tracking on).
2. **Zone exit and the open-alert card (`6ec072b`).** Needs the user to carry the phone out of Shakil's area (Mohammadpur) for 10–15 min, signed in and checked in as Shakil. Check: the "You left your area" buzzer; then, once it's gone from the shade (e.g. swipe Velora away and back, or a restart), Home's "1 field alert is still open" brings the buzzer screen back; I'm working resolves it and the card goes after the refresh.
3. **Field tracking card and battery** in Sync status during tracking (section 4).
4. **Camera screen at the largest text** at a check-in or check-out (section 2).
5. ~~Two-factor code entry~~: passed 14/12 (section 1).

**Waiting on the backend team** (pass on; not app work):
- `GET /invoices` has no `search`.
- ~290 inactive test accounts ("2fa-e2e …") crowd the Users list: remove before launch.
- One pending user below Admin, to try Approve / Reject on the phone.
- An SO has no way to answer their own open alert once the buzzer is gone: the SO dashboard gives only `openAlerts` (a count) and `GET /tracking/alerts` needs `tracking.view`. Could SOs get their own open alerts (ids, type, started) to answer with `/so-response`?
- A zone exit seems to be raised once when the SO leaves their area: Shakil stayed outside after his 9:05 alert was resolved at 9:24 and no new one came (pings kept arriving). Is that the intended rule?
- Docs disagree on Settings in the app: mobile README, overview, design guide and field-tracking.md list a Settings screen; settings-audit.md says "No settings or audit screens in the app" and tracking.md says "Never show the global or per-SO settings screens in the app". The app now shows them read-only; which is right, and should the app ever edit them?

**Waiting on the client:** Play Console account, a Mac + Apple Developer account (iOS build, APNs key, iOS Maps key), Transistor licence.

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
- [x] App icon: the V mark cut from the wordmark, white on emerald (#064E3B); adaptive and themed (monochrome) icons on Android, iOS set; white V status-bar icon for notifications (`dart run flutter_launcher_icons`)
- [x] Firebase config files (Android + iOS): apps registered with `flutterfire configure` in the Firebase project `velora-elegance` ("Velora") on 12/12; `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist` and `lib/firebase_options.dart` kept out of git (rerun `flutterfire configure`, settings in `firebase.json`); APNs key still needs the client's Apple account
- [x] First git commit

## 1. Sign-in
- [x] Login, 2FA code, recovery code
- [x] Forced password change, 2FA setup (QR, key, recovery codes, skip)
- [x] Session restore, offline start from the saved profile
- [x] Restricted-session handling (password change / 2FA setup required)
- [x] Tests: 29 passing (247 in the app now)
- [x] 2FA setup screen and "Skip for now" checked on the phone (Rakibul, Mahmudul, Farhana; all three skipped)
- [x] 2FA code entry on the phone (14/12 8:55–8:58 am, debug build with `d8ba453`/`d1107a9`): two-factor turned on for Tanvir through the API for the test; sign-in → code screen with the keyboard up → Home and back to Velora: keyboard came back by itself → code → Home. More → Two-factor showed On, 10 codes left; Turn Off sheet: Back hid the keyboard, a tap on the boxes brought it back; the code turned it off in the app ("Two-factor login is off"; server `enabled: false`, now `skipped: true`). Key deleted; phone back on Rakibul. Not tried: recovery-code login, setup with a QR code. The keyboard report came from the client's own Admin account on their phone with the 13/12 check build: the next client build needs `d8ba453`
- [x] Code input: keyboard comes back on return to the app (it stayed hidden after switching to the authenticator app, focus kept) and on a tap when the field already has focus (`d8ba453`). Both seen on the phone 14/12
- [x] More → Profile (read only from `/auth/me`: name, role, mobile, email, reports to, distributors, zones/areas, work days and hours for tracked staff, when this sign-in ends; pull to refresh; offline from the saved profile). Checked on the phone (Arif): every field right, sign-in ends 18/12/2026 4:51 pm
- [x] More → Two-factor: on/off, required or optional, recovery codes left (red at 3 or fewer); Turn On (the setup screen with Back, no Skip or Log Out), Make New Recovery Codes (code sheet, then the codes once: Back blocked until "I've saved these codes"), Turn Off only when not required; buttons off while offline. Recovery codes can now be shared as well as copied (tests incl. 1.4× on a 360 dp phone)
- [x] Code input: the 6 boxes narrow to fit (overflowed 2 px in the sign-in card on a 360 dp phone)
- [~] Two-factor screen from More seen on the phone (Arif: Off, optional, Turn On only). Turn On / new codes / Turn Off not tried: they change the account; ask the server team to lift the SO accounts' `exempt` mark now that the app has the two-factor screens (docs/mobile/README.md)
- [x] A new sign-in starts on the Home tab (it kept the last user's tab)
- [x] Phone number checked on the phone before sending: digits only, at most 11, `01[3-9]` + 8 digits; a pasted `+880…` becomes `01…` (same rule for Add outlet, `lib/core/format/phone.dart`, tests)

## 2. Design system (from the reference UI)
- [x] Soft rounded cards on warm ivory, floating emerald pill tab bar (active tab shows its label)
- [x] Shared pieces in `lib/core/widgets/soft.dart`: circle icon button, stat tile, pill chips with counts, search pill, status pill, gold tag, progress bar, section header
- [x] Restyle the sign-in screens to match: warm ivory wash, wordmark, the form in a soft card, the circle Back button or a white "Log Out" pill in place of the app bar, pill buttons (`AppButton`, used only by these screens and Two-factor); sign in, two-factor code, forced password change, two-factor setup, recovery codes (tests at 1.0× and 1.4× on a 360 dp phone). Change Password from More seen on the phone in the new style (Back circle, wordmark, soft card, pill button); the other sign-in steps not seen on the phone yet (need a sign-out, which clears the phone's data)
- [~] Largest text size on a small phone (font 2.0 → the app's 1.4 cap, 360 dp wide), screen by screen on the phone:
  - Shared: `isLargeText` (body text ≥ 1.25×), `AdaptiveRow` (side by side, or stacked full width), `StatTileRow` (stacks when a label won't fit, measured with the real font); tab bar sizes the selected tab to its label, keeps 48 dp tabs, label capped at 1.2× (tests with the real fonts)
  - [x] SO Home: buttons and Today cards stacked, month tiles stacked
  - [x] Invoices: rows stacked (full name and number; amount and status on their own line), range line wraps; filter sheet; invoice detail
  - [x] Outlets: names and owners wrap, icon dropped; outlet detail: Call / Open Map stacked, latest invoices stacked
  - [x] Attendance: calendar cells capped at 1.2× and fitted (was overflowing by 4 px on today's cell); day sheet; check-out confirm
  - [x] More: Targets, Primary Sales / Collections (entry rows stacked), Payslips + detail, Announcements (footer wraps), Field tracking (Allow buttons under the text), Notifications (Mark all read moves to the chips row; rows full width), Sync status (empty)
  - [x] New Invoice (airplane mode, nothing sent): summary bar grows with the text (was overflowing 2 px and cutting the summary), selected product puts the stepper under its name, outlet card and picker names wrap; Review sheet; unsent invoice detail (shared `FactRow`: label above value); Sync status row (was an 8-letter column beside the pill); Add outlet form; the test invoice was deleted on the phone
  - [x] Change Password (rule text ran 73 px off screen; back arrow added), sign-in with the phone error
  - [x] Manager (Rakibul): Management Home (Today tiles, month cards stacked; ranking and product rows: names were cut to "Oporajita Arg…"), Reports (metric switch broke words; rows), Field Activity list and alert detail (OpenStreetMap credit overflowed 143 px: own wrapping credit now)
  - [x] Approvals (empty state; no pending user for rows) and New announcement with role and zone chips (Farhana 13/12): header cut to "New announcem…", so `SoftHeader` takes two lines now
  - [ ] Camera screen at the largest text (next check-in or check-out)
  - [x] Add outlet: Back (header and system) asks "Discard this outlet?" once anything is typed beyond the name brought from the search (4 tests). Checked on the phone (Arif, 12/12): empty form closes; after typing, system Back and the header arrow both ask; Keep editing keeps the text; Discard closes, nothing saved

## 3. SO screens
- [x] SO Home: greeting, distributors, today, month totals, target progress, sync chip, offline copy (live data, checked on the phone)
- [x] SO Home: tracking chip (Tracking on / GPS off / Tracking from HH:mm / Tracking off; hidden on days off and after check-out)
- [x] Offline catalog and outlets: local tables, delta sync with `serverTime`, refreshed on start, foreground, network return and every 30 min
- [x] New Invoice: distributor picker, outlet search, categories, quantity steppers (tap the number to type), estimated total, review sheet with note; works in airplane mode (checked on the phone)
- [x] Add outlet offline, with a GPS fix (checked on the phone, ±15 m)
- [x] Sync engine: outlets before invoices, client UUIDs, backoff on 5xx/network, failed list with reason, one run at a time, only the owner's rows (7 tests)
- [x] Sync status screen: Needs attention / Waiting to send, Sync now, retry, delete
- [x] Silent GPS fix attached to the invoice when permission already exists (BR-4.10)
- [x] Logout warns about unsent work and clears the phone's data
- [x] First real sync against the server: INV-2612-000173 (Arif, New Rupali Store, ৳ 450.00, 10/12/2026). Test data: an Admin can cancel it
- [x] Background sync when the app is closed (Android WorkManager, every ~15 min with a network; one pass, rows claimed one by one so the app and the job never send a row twice; shares the token lock; live lists re-read on return to the app). Checked on the phone: invoice saved offline, app process stopped, network on; the job sent it at its next run (INV-2612-000174, Arif, New Rupali Store, ৳ 350.00, test data an Admin can cancel)
- [ ] Background sync on iOS (BGTaskScheduler; needs native config and a Mac)
- [x] Edit a failed invoice instead of only retry/delete: Edit (Sync status, invoice detail) reopens it in the order screen with its lines and note, the outlet fixed; products the catalog dropped come off with a notice; Save and send keeps the id, time and location. `PRODUCT_INACTIVE` / `VALIDATION_ERROR` offer Edit in place of Try again (tests: resend, local copy, only when failed, no empty order)
- [x] Clock warning: the phone's clock vs the server's `Date` header on every response; a red card on Home (SO and manager), New Invoice and check-in when off by more than 5 minutes, with "Open date & time settings" (Android); clears on the next response once fixed (tests; not seen on the phone: the phone's clock is right)
- [x] Invoices tab: search, date chips (Today, Yesterday, 7 days, This month, Custom), status filter, paging, unsent invoices first, offline falls back to this phone's copy (checked on the phone: 34 this month)
- [x] Invoice detail: lines, totals, copyable number, cancelled reason, Share PDF (checked on the phone), Cancel with reason (`invoices.cancel` only; not tried yet: needs an Admin)
- [x] After saving a new invoice, its detail opens
- [ ] Invoices: server-side search (the API has no `search` on `/invoices`; search only covers the loaded pages)
- [x] Outlets tab: offline list, search (name, owner, phone, address, area), distributor chips with counts, location pin, Not synced badge, pull to refresh, add outlet (asks the distributor when there are several) (checked on the phone: 20 outlets)
- [x] Outlet detail: details, Call, Open Map (opens Google Maps, checked), New Invoice with the outlet chosen, latest invoices (server + unsent)
- [x] Attendance tab: today banner (also on Home), month grid with letters (P, I, A, O, H, S), day list with time spans, day sheet with both selfies (checked on the phone with Arif's real December)
- [x] Check In / Check Out: in-app front camera (no gallery), GPS fix with accuracy, saved offline, sent as multipart with the selfie; a check-out waits for its check-in; Already checked in/out counts as done (6 sync tests)
- [x] Real check-in on the phone: Arif, 11/12/2026 9:06 am, selfie stored, GPS ± 15 m, synced in 7 s
- [x] Real check-out on the phone: Arif 12/12, 1:09 pm (server time), selfie and GPS ± 37 m, tracking stopped; also a 3-minute break (12:49–12:52), late and early check-out reasons, all seen in Rakibul's team view (worked 2h 28m, breaks, both reasons in the day sheet)
- [x] **Check-ins refused since 12/12** (`400 VALIDATION_ERROR`, `date: date must be a valid ISO 8601 date string`): the server now wants a `date` field (not in our docs copy). The app sends `date` = the Dhaka day of `recordedAt` with every check-in and check-out (and `recordedAt` in milliseconds). Arif's check-in went through on the phone (Tracking on) (test)
- [x] **Server stamps the send time, not `recordedAt`**: by design since 2026-12-11 (changelog): check-in and check-out are today only, at the server's time; `recordedAt` is ignored. Docs re-downloaded 12/12
- [x] **Attendance rework for the 2026-12-11 rules (launch blocker)**, spec in docs/api/attendance.md "App implementation":
  - [x] Online only: send check-in / check-out at the tap (no outbox), retry a lost response with the same `id`; stop sending `recordedAt`; handle `NOT_TODAY`, `ALREADY_*`, `SELFIE_REQUIRED`
  - [x] Missed check-out popup at app start (`GET /attendance/me/blocking`), not closable: time + reason (≥ 10) + suggestion chips, draft kept; also opened on `409 MISSED_CHECKOUT_PENDING`
  - [x] Start break / End break while checked in (home banner)
  - [x] "Add a reason" on late or early check-out days (home banner and the month's day list) (`PUT /attendance/me/days/:date/reason`)
  - [x] Month screen from the server: `/attendance/me/month` statuses and totals (Present / Late / No check-in, worked, attendance %), late days `Lt`, missed check-out, worked minutes and breaks per day, "Add a reason" on past days, reasons and notes in the day sheet; team views use `statuses`/`totals` too
  - [x] Selfie optional for Admin and Super Admin ("without a photo" button); tracking still follows `me.tracking.enabled`
  - [x] Check-out notes (`address` not sent: no reverse geocoding in the app)
  - [x] Missed check-out popup seen on the phone with a real missed day (Shakil 12/12, sent 13/12 9:04 am; can't be skipped, back after a restart)
- [x] Missed check-out popup asked again on every return to the app (`d1107a9`): Rakibul's app was left open overnight and showed Home with no popup on 14/12 although the server had the 13/12 day blocking; it only asked at start. After the fresh install (14/12 8:44 am) the popup showed. The return-to-app path itself not yet seen on the phone
  - [x] Payslip: `lateDates`, `lateDeductionDays`, `lateDaysUntilNext`, `deductionDays`
  - [x] Notification types `checkout_request_*`: approved and rejected open the day's month in Attendance; submitted (Admins) shows the text, since reviewing is on the web
- [x] **Maps: Google Maps (D-056)** on Android: key in `android/local.properties` (`MAPS_API_KEY`, not in git), into the manifest at build time; the field alert map shows Google Maps with the white-ringed dot (seen on the phone 12/12, Rakibul, Shakil's zone-exit alert); without a key the app keeps OpenStreetMap (tests). Package `com.velora.app`, debug SHA-1 `75:4D:77:FC:E3:F3:0D:98:84:FF:F4:8F:41:32:90:16:18:B7:49:AB`, upload SHA-1 `04:66:47:EC:D5:B5:96:97:1B:1B:62:3D:33:13:70:F3:61:29:C0:53`
- [ ] Maps: add the Play App Signing SHA-1 to the Android key after the first Play upload; iOS key (created) goes in AppDelegate with the iOS build
- [x] A failed record now keeps the field the server refused and why (Sync status showed only "Some fields are not valid") (test)
- [x] Tracking stops when there's no check-in after all (a refused or deleted one started it while it waited to send; only a check-out stopped it). Seen on the phone 12/12: service running with Arif not checked in; stopped after the fix
- [x] Attendance days list: a check-in the server refused shows "Not accepted" in red, not "Waiting to sync" (seen on the phone)
- [x] Camera: a permission prompt during check-in no longer crashes the camera start (two starts overlapped; seen on the phone 12/12)
- [x] Attendance: holidays and leave days for SOs: now from the server's day statuses (`/attendance/me/month`), no calendar needed
- [x] Attendance: team daily / monthly views for managers (`attendance.view`): Mine / Team by day / Team by month on the Attendance screen. By day: everyone in scope on a date (‹ › or tap to pick; today by default), All / Checked in / Not in / Leave chips with counts, time span, leave reason, mock-location note, tap for the day sheet with both selfies. By month: each person's present / absent / leave / no-check-out counts; a row opens their month grid (leave days **L**, days before the account not counted) and days list. Offline from the last load. Managers had no way into attendance (the tab doesn't fit their bar): now More → Attendance, and the check-in banner on Management Home (8 tests incl. 1.4× on a 360 dp phone with the real fonts)
- [x] Team attendance checked on the phone (Rakibul, 12/12): More → Attendance; Team by day shows Arif checked in 10:38 am with his selfie (± 25 m), Rakibul and Shakil not checked in, chips All 3 / Checked in 1 / Not in 2; Team by month tallies match each person's grid (Rakibul 5 present, 4 absent, 2 no check-out); Arif's month grid and days. Check-in banner on Management Home (was under the month bar: fixed)
- [x] Team attendance as Farhana (12/12): day view lists all 12 (2 checked in, 10 not), Checked in filter, month view with the server's totals for everyone (Sabrina's leave day shown), Shakil's month grid. Fixed: an open late day showed Checked in / P (3c4d1b8)
- [x] A manager's own check-in from Management Home (Rakibul 13/12 9:57 am)
- [ ] Leave: mark / unmark a day (`attendance.manage`, Admin) not built in the app (web tool)
- [x] Targets (view only): own targets by month (More → Targets, or tap This month on Home), achieved of target, coloured progress, to go; managers also get team totals and each SO; works offline from the last load (checked on the phone)
- [x] Targets: set targets (`targets.manage`; Farhana has it, Rakibul and Mahmudul don't): "Set targets for {month}" on Targets opens every SO in scope with Primary / Secondary / Collection (current figures filled in, `৳` lakh preview under each); only changed SOs are sent with `PUT /targets/bulk` (each gets a notification), a changed SO needs all three (0 for none), confirm before saving, refused SOs marked on their card (`items.N.*`), Back asks before discarding. Each SO's sheet: Change targets (that SO only) and the month's changes from `GET /targets/:soId/:month` (who, when, only the figures that moved), reports-to and distributors (8 tests incl. 1.4× on a 360 dp phone). Not yet seen on the phone
- [x] Primary sales, collections, outstanding (More → Primary Sales / Collections): month of entries, distributor chips (a picker beyond 4), month total, all-time outstanding or advance per distributor or summed, entry details, Void for `*.void` only; works offline from the last load (checked on the phone: Dec primary ৳ 6,45,000.00, collections ৳ 4,61,000.00, outstanding ৳ 12,72,000.00, matching Targets)
- [ ] Primary sales / collections: recording form (`*.create`, Admin tool); Void not tried (needs an Admin); distributor list loads the first 100 only (enough for SOs, not for a large manager scope)
- [x] Payslips (read only, More → Payslips): months with net pay and Paid / Partly paid / Unpaid; detail with net pay, paid and due, earnings and gross, deductions in red incl. absence (days × day rate), payments, office note; works offline from the last load (checked on the phone: Nov 2026 ৳ 28,000.00 − ৳ 700.00 − ৳ 1,076.92 = ৳ 26,223.08)

## 4. Field tracking (overdue since 09/12)
- [x] Background service (Android foreground service, type location): starts at check-in in work hours, stops at check-out / end of hours / sign-out / tracking disabled; pings buffered in SQLite and sent in batches of 500 every 2 min and on network return; own DB connection and API client, token shared with the app without reusing a refresh token (test); restarts after reboot or app update
- [x] Background pings with the screen locked: Shakil 12/12, locked 2:21–2:36 pm, pings kept reaching the server (last 2:35 pm, seen in `/tracking/live`); phone charging over USB, so Doze was gentler than in the field
- [x] Background pings with the app swiped away: Shakil 12/12, task removed 2:43 pm, screen off; the service kept running and pings kept reaching the server (last 3:02 pm)
- [x] Inactivity on the phone (BR-7.2): no move beyond `radiusM` for `inactivityMinutes` and no app use → alert raised on the server, alarm rings 1 min, pauses 2 min, until answered (tests)
- [x] Full-screen alarm: alarm sound, insistent, over the lock screen, I'm working / Acknowledge in the app and in the notification (checked on the phone with the test alarm; locked, in the background and in the app)
- [x] Real alarm end to end: Shakil 12/12, still from 2:17 pm, alarm at 2:37 pm with the inactivity alert on the server; "I'm working" stopped it and the alert was resolved with the answer `working`
- [x] Real alarm with the app closed and the screen off: Shakil 12/12, still from 2:42 pm, inactivity alert opened on the server and the alarm notification posted at 3:02 pm
- [x] Full-screen alarm permission asked at a tracked check-in when it's missing ("Let the field alarm wake your phone": Allow opens the setting, Not now), at most once a day (tests incl. 1.4×). Play revokes `USE_FULL_SCREEN_INTENT` on Android 14+ for apps that aren't calling or alarm apps, so store installs will need it; this debug install has it (granted=true, the Field tracking screen shows the check)
- [x] **Real alarm takes over the locked screen with the app swiped away** (13/12, Shakil): a real zone-exit buzzer push at 9:07:18, app swiped away, screen off; the background handler posted the alarm and Android launched the app over the lock screen (screen on). **But it showed Home, not the alarm screen**: the notifications plugin gives no payload for notifications in the shade on Android, so `buzzerPayload()` was always null and `syncBuzzer()` silenced the buzzer the launch had just rung (also on every return to the app). Fixed in ba3d4e8 (payload kept in a file while the buzzer is shown; 3 tests). Still to see: the fixed build showing the alarm screen for a real buzzer
- [ ] (12/12 note) Real alarm with the app swiped away didn't take over the lock screen (Shakil 12/12, 3:02 pm): only edge lighting and the notification. Not the permission (granted; Android's appops "rejectTime" shows up even when it works). The test alarm with the app in the background and the screen off did take over the locked screen (3:32 pm). Next: a real alarm with the app swiped away, the screen off, and the system log kept, to see why it isn't launched
- [x] Field tracking screen (More → Field tracking): needed / recommended checks with fixes, brand tips (Samsung, Xiaomi, OPPO/realme/OnePlus, vivo, Huawei), Test the alarm (sends nothing)
- [x] `X-Network-Carrier` header on every request (value not checked on the phone)
- [ ] iOS: background tracking not built for real (the plugin only wakes ~30 s every 15 min there); untested
- [~] Push parts (zone exit, manager buzzer, `tracking_config_changed`): built (444eb3b). Zone-exit buzzer to the SO and `field_alert_resolved` ("Shakil Ahmed: alert resolved") both arrived from the server on 13/12; manager buzzer and config change not seen yet
- [x] Sync status shows field-tracking data still on the phone (a "Field tracking" card: locations waiting and since when, alarms not yet reported, alarm answers not yet sent; no Delete). Sync now, the app's sync runs and the background job also send it, so what was left when tracking stopped offline (a check-out with no signal) no longer waits for the next check-in; one sender shared with the tracking service (`TrackingUploader`), safe to run together (the server ignores repeats). Battery level (0–100, read each tick) sent with every ping (`battery_plus`; `dbus` pinned to 0.8 in `dependency_overrides`: its Linux part clashed with connectivity_plus's; Linux isn't a target) (8 tests)
- [x] SO Home "N field alerts are still open" card is tappable: the phone keeps the SO's own zone-exit buzzer (`own_alert.json`) until it's answered, resolved, someone else's, older than 12 h or signed out, and the tap shows it again to answer; otherwise a sheet says what happens with an open alert (6 tests). Sheet seen on the phone (Imran 13/12); bringing back a kept buzzer not yet seen
- [ ] Field tracking card and battery seen on the phone: need a check-in on a work day (Sync status opens fine on the phone with nothing waiting)

## 5. Manager and admin screens
- [x] Management Home (`dashboard.management`): emerald hero with the month's secondary sales and target meter; month and zone filters; today vs yesterday; primary / secondary / collection with ▲/▼ against the comparison period; target % (taps to Targets); field card; approvals; sales by day (tap a bar); top SOs, needs attention, top zones, best sellers / slow movers; works offline from the last load (tests incl. a small-phone render)
- [x] Management Home checked on the phone (Rakibul; Farhana for zone chips): figures match the drill-down and Arif's Targets; fixed "1 invoices"
- [x] Approvals (`users.approve` + `users.view`; More → Approvals with a red count, and the Management Home approvals row): pending users with role, phone, employee code, reports to, added by and when; Approve (confirm) and Reject (reason required); someone else deciding first or a role at/above mine handled; count and dashboard refresh after each decision (tests)
- [x] Approvals opens for Admins only (Farhana; RMM and ASM correctly don't see it); empty state checked
- [ ] Approvals: Approve / Reject on the phone (needs a pending user: someone below Admin adds one on the web)
- [x] Drill-down (`reports.view`; Reports tab, and the Management Home month cards and Today card): zone › distributor › SO › the SO's invoices (or primary sales / collections), metric switch and period (today, this month, last month, custom up to 366 days) kept as you go deeper, tappable breadcrumb, back steps up a level, total and % of total per row, uncredited row not tappable, invoices open their detail, ledger entries their details (tests incl. the full tap path against a fake server)
- [x] Drill-down checked on the phone (Rakibul): zone › distributor › SO › invoices › invoice detail, totals add up at every level
- [x] Field Activity (`tracking.view`, Field tab; the Management Home field card opens it on open alerts): team alerts newest first, Open / Today / 7 days / 30 days / type filters, SO, type, zone, started, how long, Open / Resolved, escalation level; re-read every minute and on return to the app; load more
- [x] Alert detail: Call SO, location on an OpenStreetMap map (credit shown) with Open in Google Maps, escalation timeline (start, each manager buzzed or told and when they answered, the SO's answer, resolved by whom / automatically, note), Acknowledge with an optional note for `tracking.respond` (tests)
- [x] Field Activity checked on the phone (Rakibul): 9 alerts in 30 days, detail with map and timeline
- [x] Field Activity: Acknowledge on the phone: Rakibul 12/12, 6:14 pm, Shakil's zone-exit alert (open 3h 56m, level 3) with a note; the screen shows Resolved, the timeline ends "Resolved by Rakibul Islam" with the note, and the server has it resolved
- [ ] Field Activity live updates (Socket.IO `tracking:live`) not used: the list re-reads instead
- [x] Manager buzzer seen on the phone (Rakibul 13/12 9:48, a real escalation): alarm screen with Acknowledge / Open the alert; Acknowledge resolved it on the server. With the screen off the launch stayed behind the lock (fixed in f098f6d, not yet seen)
- [x] Manager buzzer screen now has what field-tracking.md asks for: "Not moving for 25m" (or outside their area / no signal), a map pin when the alert has a location, and **Call {SO}** next to Acknowledge and Open the alert. Shown to managers with `tracking.view`; it loads the alert, since the push carries none of this (tests). Not yet seen on the phone
- [ ] Admin screens (by permission)

## 6. Notifications
- [x] FCM token registration, `DELETE /devices` on logout (12/12: Rakibul's phone registered with the server; a test push from the Firebase console showed up on the phone)
- [x] Server side of push works (13/12: Shakil's zone-exit buzzer and the alert-resolved push reached the phone). Earlier note: unconfirmed that the API sends through FCM with credentials for `velora-elegance` (tokens only work with that project's service account). No server push seen on the phone yet; ask the server team, or watch for one on the next work day (field alert, missed check-out request)
- [x] Notifications screen: inbox with All / Unread, unread dot and white rows, tap marks read and opens Targets (at the notification's month) / Approvals / alert detail by type and permission, otherwise the full text in a sheet; Mark all read; Load more; bell dot on both Homes from `unread-count`, re-read on resume and on return (checked on the phone with Arif's inbox)
- [x] Announcements: list (received and sent, newest first), detail with line breaks kept (sender sees who it went to), opened from More and from `announcement` notifications; a removed one says so (checked on the phone with Arif's)
- [x] New announcement (`announcements.send`): title and message with limits, Everyone or roles (with `users.view`) and/or zones, confirm before sending, `NO_RECIPIENTS` keeps the form (tests only: Arif can't send)
- [x] Announcements as Farhana: Sent tags, "To: SO, ASM, RMM", form with roles and zones from the server (Rakibul and Mahmudul can't send)
- [x] Announcements: real send as Farhana on 11/12 ("Test – please ignore", Chattogram only): shows as Sent, "To: Everyone in Chattogram"; Arif (Dhaka) didn't get it. Keyboard now closes so the "Sent to …" message shows
- [x] Announcements: Imran (Chattogram) has "Test - please ignore" from Farhana (13/12)
- [x] User detail (read-only, `GET /users/:id`): opened from `user_approved` / `super_admin_created` and from a team member's month (Details); Call and Attendance shortcuts. Seen on the phone as Farhana (Shakil); the notification route is tested in code (Farhana has no such notification)
- [x] Users list (More > Users, `GET /users` + `/users/stats`): search, status chips with counts (opens on Active), pages of 50, offline copy, Approvals link when people are waiting. Seen on the phone 12/12: Farhana 12 active of 305 (the rest are old inactive test accounts), search "shakil" finds him and opens his details; Rakibul sees only Arif, himself and Shakil
- [x] Distributors (More, `distributors.manage` / `reports.view`): list with search, Active/Inactive/All chips and counts, pages of 50, offline copy; detail with contact and Call, this month's totals and the SOs serving it. Seen on the phone 12/12 as Rakibul: his 3 distributors; Lake View Traders shows December totals and Arif
- [x] Products (More, `products.view`): price list from the offline catalog, category chips, search by name, brand or SKU; MRP shown only when it differs from the selling price. Seen on the phone as Rakibul: 16 products
- [x] Roles (More, `roles.manage`), read-only: every role highest level first, System tag, level and user count, description; a role opens its permissions grouped as `/permissions` groups them, "INVOICES · 1 OF 2", held ticked, others greyed; codes the catalog doesn't know listed under Other; offline copy
- [x] Zones & Areas (More, `zones.manage`), read-only: `/zones?includeInactive=true`, search zones and areas, Active / Inactive / All chips with counts, a zone opens to its areas (code, area and distributor counts; per area SOs posted and boundary drawn or not). An area opens its boundary on a map (Google Maps with the key, else OpenStreetMap) and, with `assignments.manage`, the SOs posted to it (`/areas/:id/sales-officers`); offline copy
- [x] Settings (More, `tracking.settings` / `pricing.manage` / `settings.manage`), read-only: field tracking, pricing (TP/DP % below MRP, which price invoices use), attendance rules, this year's work calendar with holidays, payroll (day rate, salary split), security (Super Admin); each group only with its read permission, fails on its own with Try again; offline copy (19 tests for the three screens incl. 1.4× on a 360 dp phone)
- [x] Roles, Zones & Areas and Settings seen on the phone (Farhana 13/12): 5 system roles with counts, SO's 13 permissions grouped; Dhaka and Chattogram, Mohammadpur's boundary on Google Maps with Arif posted since 11/12; all six setting groups from the server (Security hidden: not Super Admin). Fixed after: a label touching its value ("Early check-out before"), Roles sharing Two-factor's icon, the missed check-out time as "6:00 PM", the sign-in error staying after typing (378c15f)
- [x] Work hours shown in 12-hour time everywhere (Profile, the SO Home tracking chip, Field tracking, the tracking notice showed `09:00`)
- [x] App icon badge count: built (21adbd4, 2614b49): the server's unread count, 0 at sign-out. This Samsung (One UI 7) takes the count but draws badges only from notifications in the shade; read ones are cleared at 0 unread. Seen on the phone: the badge with a test push (12/12), and cleared by Mark all read (13/12, 20 → 0)
- [ ] App icon badge on an iPhone

## 7. Release
- [x] Release signing: upload key `android/velora-upload.jks` (git-ignored) read through `android/key.properties` (git-ignored); password also in `C:/Users/niloy/velora-release/README.txt`. Back it up: without it the app can't be updated on Play
- [x] Release build on the phone (`flutter build apk --release --dart-define=APP_ENV=staging`, 69.6 MB; AAB 52.8 MB): sign-in, Home, invoices, Share PDF, outlet, Open Map, background job registered, no crashes
- [x] Release build (upload key) on the phone 12/12: sign-in (Rakibul, Shakil), notification prompt at sign-in, Google Maps on the field alert, check-in camera and location, test alarm over the lock screen. Found: the camera failed on a first check-in (overlapping starts after the permission prompts); fixed in d0d3ddc and checked on the phone with permissions reset
- [x] Play's location notice ("prominent disclosure", User Data policy): "Velora uses your location", shown in the app right before the system location prompt (check-in/out camera, Add outlet, Field tracking → Location permission) and before the settings page for "Allow all the time"; says what is collected and why, and for tracked staff that it is collected in the background, even when the app is closed, only on work days from check-in to check-out or the end of hours. Not now asks nothing (4 tests incl. 1.4× on a 360 dp phone). Seen on the phone 13/12 (Rakibul, location revoked over adb): notice → Continue → system prompt → ± 23 m; not checked out
- [ ] Play Console declarations, for the first upload (client's account): background location (in-app notice done; Play also wants a short video of the notice → prompt → tracking, and the reason: work-route tracking of field staff during work hours), foreground service type `location` (same video), `USE_FULL_SCREEN_INTENT` (Play allows it only for alarm and calling apps: argue it's a work alarm, or the alarm falls back to a loud notification on store installs), `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS` (restricted: needs a reason, may be refused; the brand tips still work without it), Data safety form (location, photos/selfies, name, phone, device ids; shared with the employer), and a **privacy policy URL** (client or web team to host)
- [x] Client check build 13/12 11:12 pm: `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-13.apk` (release, `APP_ENV=staging`, demo server, upload key SHA-1 `04:66:47…C0:53`, 1.0.0 (1), code `9a06bc9`, 73.5 MB). Not installed on the test phone (it has the debug build)
- [ ] Play Store listing (needs the Play Console account), turn on Play App Signing on the first upload; `APP_ENV=production` for the store build
- [ ] Transistor licence (client approval needed)
- [ ] iOS build (needs a Mac and Apple Developer account)
