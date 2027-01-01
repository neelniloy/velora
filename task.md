# Velora mobile app: task tracker

`[x]` done · `[~]` in progress · `[ ]` to do. Specs live in [docs/](docs/): `docs/mobile/*` for the app, `docs/api/*` for endpoints. Rules for working here: [CLAUDE.md](CLAUDE.md).

**In this file:** [Start here](#start-here) · [Round 2: M-01 to M-06](#round-2-m-01-to-m-06-handover-2812) · [For the backend team](#for-the-backend-team) · [Still open from round 1](#still-open-from-round-1) · [Log 14–20/12](#log-1420-december) (with "iOS on the Mac" and "Android") · Round 1 by area: sections 0 to 7

## Start here

**02/01, company logo and name placed better (`a528c6d`, `851280b`), in client build 1.0.0 (7).** Asked by the user. 504 tests pass, analyzer clean.
- Home (SO, in-house, managers): the logo beside the bell at a readable size; below it the greeting and name on the left, the date and the company's name on the right (`lib/features/home/greeting_lines.dart`). The person's name comes first, a long company name is shortened. More: logo and name on a card. Opening screen: Velora's logo is no longer shown under its own wordmark
- [x] **Passed on the phone with the client APK (Galaxy A14):** Arif, Farhana and the Elegance account 01700000001: Home and More; the opening screen for Velora; nothing moves while the logo loads. Not seen on the phone: Elegance's logo on the opening screen (too quick), large text, a company without a logo (tests only)

**01/01, the backend team answered:** the server stops alerts when a phone's session ends (logout, password changed elsewhere, 7-day limit, deactivated), live with their deploy of 01/01. M-07, M-09 and M-10 (Android) are Done on their list. The old address stays until we say everyone has updated, the iPhone included.
- [x] **`POST /devices` after every login, same token or not:** yes, read in the code (`_register` in `push_controller.dart`): after each login, with or without two-factor, at each app start while signed in, and when Firebase changes the token
- [x] **Build 6 reports errors to `errors.veloraglobal.com.bd`:** yes, that address (project 3) is the only one in the APK file, and the server answers. Not confirmed: a report arriving there from build 6
- [x] **Gap in build 6, fixed (`a53dd40`), in client build 1.0.0 (7):** if that `POST /devices` failed (network lost just after login), it wasn't tried again until the app was restarted or the next login, so no alerts until then. Now it's tried again after 15 s, 1, 5 and 15 minutes (then every 15), when the network is back and when the app is opened (`lib/features/push/push_registration.dart`). 498 tests pass (10 new), analyzer clean
- [x] **Checked on the phone with both client APKs** (Galaxy A14, Arif): signed in, network off before the phone could register, network back, then a real alert (`leave_rejected`): build 6 got nothing, build 7 got it. On build 7 also a normal log out and in as the same user: the alert arrived. Not tried by itself: the timed retries and the one on opening the app (tests only), an iPhone
- **Client build 1.0.0 (7) is ready, it replaces (6):** `C:/Users/niloy/velora-release/Velora-1.0.0-7-client-check-2027-01-01.apk` (release, `APP_ENV=staging`, code `851280b`, 76.5 MB, SHA-256 starts `074ed547`; same upload key and permissions as (6), the buzzer inside, the final address). It updated (6) on the phone with the sign-in kept, no crash. **Made again on 02/01 with the new header, still number 7 (the user's choice); the file of 01/01 (`73e40b15`) is replaced.** The phone checks of the alerts above were on that one; the alert code is the same
- The team attendance test failed on 1 January only (the test, not the app), fixed in `38c89fc`
- The logo on Home is the company's, from the server (M-06, `/auth/me`): they uploaded it 31/12, so it showed up without an app update
- Left on the demo server: three rejected Casual requests of Arif's (17, 18 and 19/02/2027)
- [ ] Not known: whether their deploy of 01/01 was live during these checks

**01/01, their guides checked:** the only new things are M-10's row and the new address (already in the app); five guides copied into `docs/`, 26 of 26 match. The old address still answers; they remove it once we say everyone has updated, the iPhone included.

**31/12, night (Windows PC): alerts and ringing after sign-out, fixed (`52a7837`).** Reported by the user. 488 tests pass (6 new), analyzer clean. **In client build 1.0.0 (6), not in (5).**
- (Replaced by (7), above) **Client build 1.0.0 (6):** `C:/Users/niloy/velora-release/Velora-1.0.0-6-client-check-2026-12-31.apk` (release, `APP_ENV=staging`, code `99bbc08`, 76.5 MB, SHA-256 starts `2fb90e43`; same upload key and permissions as (5), the buzzer inside, the final address). On the phone it updated (5) without a crash, and the sign-out fix passed in this very file (01/01, below). The next build needs 1.0.0+7
- Release builds write no `debugPrint` lines to the phone's log (Sentry takes them): use a debug build to see "Push token deleted"
- [x] **Cause, seen on the phone with the old build:** Rakibul logged out in airplane mode, back online, and 5 minutes later the phone rang for "Arif Hossain: not moving" on the sign-in screen. At sign-out the app told the server once (`DELETE /devices`) and gave up without network; a session ended by the server was never told at all; and the phone rang without checking that anyone was signed in
- [x] **Fix:** when the server can't be told, the phone deletes its own push token (`lib/features/push/push_token.dart`), tried again when the network is back, at the next start and by the 15-minute background job. A push that still arrives doesn't ring. At any sign-out everything showing or ringing is cleared and tracking stops
- [x] **Passed on the phone (Galaxy A14, debug build):** updated while signed out, the old token was deleted on opening; logged out offline, deleted 18 s after logging out, once back online; logged out offline and the app closed, the background job deleted it 3 minutes after the network was back, and the real alert 2 minutes later (the server did buzz Rakibul) made no sound and showed nothing
- [x] **Passed with the client APK 1.0.0 (6) itself, 01/01:** Rakibul logged out offline, the app closed, the phone kept offline until the alarm had gone out. Back online, the alarm's push arrived before the clean-up and woke the app in the background: no sound, nothing shown
- [ ] Not tried on the phone: a session ended by the server; the iPhone (no push yet). An announcement or approval that arrives in that short time can still show once: Android shows those itself
- Left on the demo server: three answered inactivity alerts of Arif's, 31/12 23:18 and 23:31, 01/01 00:50. Their notices also went to Mahmudul, Farhana and Mitul

**31/12, evening (Windows PC): M-09, M-10 and client build 1.0.0 (5).** 482 tests pass, analyzer clean, pushed up to `b247f4c`.
- [x] **M-10, the server's final address (`b247f4c`):** `veloraglobal.com.bd` for the API, photos, logos, downloads and error reports: one line in `lib/core/config/env.dart`. The app has no live socket. Nothing saved on the phone holds the address. Checked on the phone, twice: an order taken offline on the old build (debug, then the 30/12 client APK) was still there after the update and synced to the new address by itself, with its own time; the sign-in stayed too. Location pings wait in the same database, but weren't tried on the phone (that needs a check-in during work hours)
- [x] **M-09, leave across 31 December (`5d492d4`):** the form splits the days, shows what's left per year and stops only when a year is over its own balance; the request shows the days of each year. Checked on the phone (Arif, Casual, 31/12 to 02/01): 1 + 2 days, the same on the server; to 12/01 only 2027 turned red. Cancelled afterwards
- [x] **M-06 with the in-house accounts, on the phone:** Elegance's name and logo, the simple Home, no Field tracking and no tracking service; 01700000001 *2:00 pm – 10:00 pm · late after 2:15 pm · Evening shift*, 01700000002 *10:00 am – 6:00 pm · late after 10:20 am*. 01700000003 was read on the server only (Evening, tracking off). A check-in with one of them wasn't tried
- [x] The three in-house accounts have a new password (all three the same; not the shared one: ask the user). Two-factor skipped on 1 and 2
- (Replaced by (6), above) **Client build 1.0.0 (5):** `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-31.apk` (release, `APP_ENV=staging`, code `b247f4c`, 76.5 MB, SHA-256 starts `05fe7fed`; same upload key and permissions, the buzzer inside, only the new address in it). That file updated the 30/12 one on the phone, no crash. 
- Niloy and Mitul are real Admin accounts: no passwords for us. Arif's payslip and the in-house shifts were enough for the backend team
- December may be used for tests again
- Left on the demo server: cancelled invoices INV-2612-000187 and 000188, Arif's cancelled Casual request 31/12 to 02/01
- **Next:** the user passes the APK on. On the Mac: the iPhone needs a new build too (new address). M-08 waits for the paid Apple account

**31/12, the backend team answered (Windows PC):** two new rows in their list, [docs/mobile/todo.md](docs/mobile/todo.md); the eight changed guides are copied into `docs/` (26 of 26 match).
- [x] **M-07, resending an order refused for stock (`df6a0da`):** edited and sent again, it now goes with a new `clientCreatedAt` (now) and the same id, so the server checks the stock again. The invoice's date on the phone moves with it. Automatic retries, and orders refused for another reason, keep their time. 475 tests pass, analyzer clean. **Not in the client APK of 30/12**
  - **Passed on the phone 31/12** (Galaxy A14, debug build of `df6a0da`, Arif): 5 ordered offline at 10:29, stock down to 2 meanwhile, refused; lowered to 2 and sent at 10:35, more than 5 minutes after the first try, with 1 left: refused again, so the server did check the stock (with the old time it would have gone through as short); lowered to 1, accepted, dated with the last edit. Undone: INV-2612-000184 to 000186 cancelled, stock back to 5
- [ ] **M-08, iPhone buzzer:** nothing to add, `velora_buzzer.caf` (27.2 s) has been in the iOS app since 18/12 (`a7adbb9`) and the push names it now. Hearing it by push, in the background and closed, needs the paid Apple account (no push without it) and the Mac
- [x] **Phone checks of their test data** (done in the evening, see above; then: needs the passwords they send separately; the phone must be unlocked). Read from the server with Farhana's account 31/12, nothing saved:
  - Niloy (01774529736, Admin): December has overtime 3h = 300, 6.5 days = 6,500, net 19,800, as they say. The app should show *2 absent × 3 + 0.5 for 3 late = 6.5 days*
  - Mitul (01867841278, Admin): shift Evening, 14:00–22:00, late after 14:15, as they say
  - In-house Test (01700000001): **not on the server.** No user with that number, Elegance has 0 people and no logo. Asked back, see "For the backend team"
- [x] **M-03 and M-05 on the phone, on a real payslip (31/12, Arif's December):** *Overtime · 5h 15m* ৳ 525.00 above Gross; *17 absent × 3 = 51 days*, ৳ 1,076.92 a day, − ৳ 54,922.92; "every 3 late days cost half a day's pay". The same as the server. A half day in the sum (*+ 0.5 for 3 late*) is on Niloy's only: still to see
- (Over since the evening) **Don't change December's attendance or payroll** (their request): no check-ins, leave decisions or recalculation for December until they've finished
- Settled: in-house Home is right as built (attendance, leave, payslips, announcements); they clear our test stock and enter the real opening stock before launch
- Optional, not built: payslips now carry `overpaid` (paid − net). They leave it to us whether to show it

**State on 30/12 (Windows PC):** all six app tasks (M-01 to M-06) are built, and everything that can be tried with today's test data **passed on the phone** (Galaxy A14, 30/12). 474 tests pass, analyzer clean. The live docs match the repo's copies (26 of 26, newest changelog entry 2026-12-28). Pushed up to `1c85667` (30/12). In the evening (30/12, 7 pm) the client APK itself was tried on the phone and passed; the docs still match and the backend team's test data isn't there yet. Nothing is left for the app on this PC until it is: pick up at **Next**.

| Commit | What |
|---|---|
| `c9ca5f7` | M-02: the typing test (no app change was needed) |
| `683f814` | M-03, M-05: overtime and deduction days on My payslips |
| `ed95a96` | M-01 part D: primary sales by product (repairs the broken screen) |
| `1d5987c` | M-01 parts A to C: orders respect the distributor's stock |
| `ef65558` | M-06: company, own work hours, Home for in-house staff |
| `b20e790` | M-04: Leave |
| `a518945` | Fixes from the phone checks (below) |
| `1087f23` | "Acknowledge" no longer cut off on SO Home's open-alert card |

**Test data entered 30/12 with Farhana's account (the user's OK), note "Test opening stock (app testing, demo data)":** company 2,000 of each of the 16 products; each of the five distributors 200 of each. Rahman Enterprise (Arif's) differs on purpose: *Acne Defence Essential Oil 20ml* 0, *Acne Purifying Mask 200ml* 5. Leave types: Casual (10 days), Sick (14; documents from day 2, past dates allowed), Annual (15). Orders sent straight away work again. Still missing on the server: a shift, a company logo, an in-house account, an overtime rate, a penalty above 1.

**Next:**
1. (Replaced by 1.0.0 (5), above) **Client build 1.0.0 (4) is ready** (rebuilt 30/12 with `1087f23`, the old file is replaced): `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-30.apk`. The user passes it on, then tells the backend team it holds M-01 to M-06: they move them to `Done`, test, and mark them `Verified`.
2. **Backend team** (the user sends the list below): when the test data is there, check on the phone overtime and deduction days on payslips, the company logo, a shift, the in-house Home.
3. **On the Mac:** `git pull`, `flutter pub get`, `pod install` (new package `file_selector`), install again (the signing ended 26/12), try "Choose files" on an iPhone, then the open iPhone checks under "Still open from round 1".
4. **Android:** no phone check is left that today's test data allows.

**Phone checks for M-01 to M-06, 30/12 (debug build 1.0.0 (4), Arif and Farhana)**
- Passed, M-02: `+880…`, `880…`, spaces and dashes, typed and pasted at sign-in, all end as `01…`
- Passed, update over the 18/12 build: the database moved to schema 4 with an unsent order still in it
- Passed, M-01: + stops at the stock, online and in airplane mode; unsent orders come off it; an order refused because the stock fell meanwhile (Failed, "2 available · 5 ordered"), lowered with Edit and sent; a late order over the stock tagged *Short stock*; a primary sale of two products recorded (estimate and server total both ৳ 1,062.50) and voided, the company's stock back to 2,000
- Passed, M-06: the company name on both Homes and More; "Your hours 10:00 am – 6:00 pm · late after 10:20 am"
- Passed, M-04: Sick leave across the year end with a PDF and a camera photo, the PDF opened, edited (photo removed), approved (the notification opened the request, L on the 31st in Attendance), cancelled (balance and day back); Casual rejected while it was open on the screen
- Still need test data: M-03 and M-05 (overtime rate, penalty above 1, a recalculated month), M-06 (a logo, a shift, an in-house account)

**Found on the phone and fixed (`a518945`), each seen working afterwards:**
- A leave request already open kept saying *Waiting* after it was decided, even when opened from the notification. It's read again when a leave push arrives (seen) and when the app comes back to the front (same code, not tried by itself)
- An order that had failed a few times offline waited up to 30 minutes after the network came back. It goes at once now: 5 failed tries, then sent within about 6 s
- Leave form: a camera photo was named `scaled_911f7756-….jpg`, now `photo-2026-12-30-101657.jpg`; "Check the fields marked in red" stayed after they were fixed
- SO Home: "Saved 7m a…" was cut off, and the status pills weren't level. Order bar: "1 products", "1 units"
- One sync test could fail on a busy PC (a retry timer after its database was closed)

**Checked on the live API 30/12, nothing saved:** `STOCK_INSUFFICIENT` for an order (Arif) and a primary sale (Farhana), `PRODUCT_INACTIVE`, `LEAVE_TYPE_INACTIVE` and the leave form's field errors, every leave list and count (all empty). The app reads each of these shapes.

**Full round trips on the live API 30/12, all undone:** 8 of a product with 5 in stock refused, the same order lowered to 3 accepted; 6 with 2 left, taken 10 minutes earlier, accepted as short (stock −4); a primary sale of 20 (৳ 7,650.00) moved the goods, and its void was refused while the distributor no longer held them, then went through; Sick leave of 2 days refused without a document, sent with two PDFs, edited keeping one, a second request on the same days refused, approved by Farhana (`leave_approved` arrived with `applicationId`), then cancelled. Left behind: two cancelled invoices (INV-2612-000179, 000180), one void sale, one cancelled leave request (so Sick can no longer be deleted, only made inactive). From the phone checks: INV-2612-000181, 000182 and 000183 (cancelled), a void sale of ৳ 1,062.50, Arif's cancelled Sick and rejected Casual requests for 31/12 (so the same goes for Casual).

**Android build on the PC:** the first build on 30/12 downloads NDK 28.2 (Flutter's version, about 750 MB), once.

**Client build 1.0.0 (4), 30/12:** release, `APP_ENV=staging`, code `1087f23`, 76.5 MB, SHA-256 starts `2c50b3d8`, demo server. Checked: versionCode 4, same upload key as before (SHA-1 `04:66:47…C0:53`), same permissions as the 16/12 one, the buzzer sound inside. The next build needs `pubspec.yaml` at 1.0.0+5. Run one build at a time: a stopped `flutter build` goes on in Gradle's background process.

**The client APK on the phone, 30/12 about 7 pm (Galaxy A14, that same file, a fresh install):**
- Passed: opens in 1.8 s; sign-in and sign-out (Arif, Farhana); both Homes; Leave, its form and the phone's file picker; a payslip and its PDF; a new order stops at the stock (5 of 5, six taps; not sent); a zone's boundary on Google Maps (so the Maps key takes the upload key's signature); a push in the background within 3 s, a tap on it opened the leave request; the test alarm from the background: banner, Velora's buzzer, I'm working on the notice stopped it. No crash in the log
- Not tried on this file: check-in with the camera, tracking, offline orders, the alarm over the lock screen, an update over an older client build. The first four passed on the debug build of the same code
- Left behind: one more cancelled Casual request of Arif's (16/02/2027). The phone has the debug build again, signed out, with its permissions given back

**From the user:**
- [ ] Send the new APK to the client (only the .apk, never the folder)
- [ ] Send the backend team the list in "For the backend team", the missing test data first
- [x] Test stock and leave types may be entered with Farhana's account: yes (30/12), done
- [x] Phone unlocked and plugged in for the phone checks (30/12; its "Stay awake while charging" was on meanwhile and is off again)

## Round 2: M-01 to M-06 (handover 28/12)

Their list: [docs/mobile/todo.md](docs/mobile/todo.md). The live docs win over the handover file.

| ID | What | Size | State | Needs from others to test |
|---|---|---|---|---|
| M-02 | Phone fields clean themselves | Small | Checked on the phone 30/12 | Nothing |
| M-03 | Overtime on My payslips | Small | Built 30/12 | An overtime rate and a recalculated month |
| M-05 | Deduction days on My payslips | Small | Built 30/12 | *Days cut per absence* set to 3 |
| M-01 | Stock: orders, short-stock errors, tag, primary sales by product | Large | Checked on the phone 30/12 | Nothing (test stock is in) |
| M-06 | Company name and logo, own work hours | Medium | Name and hours checked on the phone 30/12 | A logo, a shift, an in-house account |
| M-04 | Leave | Large | Checked on the phone 30/12 | Nothing (test leave types are in) |

### M-02: Phone fields

Spec: [users-roles.md](docs/api/users-roles.md#post-users). Already covered by `BdMobileFormatter` (`lib/core/format/phone.dart`): sign-in, My details, Add a person, Edit person, Add outlet. The app has no distributor form. It drops a typed `+` at once (the spec says it *may* stay), with the same result.

- [x] Test: `+8801711000000` and `8801711000000` typed one key at a time end as `01711000000` (today's tests cover pasting only)
- [x] Phone: type and paste both on the sign-in screen (30/12)

### M-03 + M-05: My payslips

Spec: [payroll.md](docs/api/payroll.md#own-payslips-app). Files: `lib/features/payslips/data/payslips.dart`, `ui/payslip_detail_screen.dart`. Both change the same two files: do them together.

- [x] Read `overtimeMinutes`, `overtimePay`, `absentPenaltyDays`, `lateDeductDays` (a copy saved offline by the old version has none of them: no overtime, 1 day, 1 day)
- [x] **Fix:** `lateDeductionDays` and `deductionDays` are cut to whole numbers (`toInt()`), so 1.5 shows as 1. Keep halves, show at most one decimal (`1.5`, `7`)
- [x] Earnings: *Overtime · 12h 30m* with `overtimePay`, above Gross; hidden at `"0.00"`
- [x] Deductions: *2 absent × 3 + 1 for 3 late = 7 days*; no "× N" when it's 1; the day rate stays visible
- [x] **Fix:** "every 3 late days cost a day's pay" must use `lateDeductDays`
- [x] Tests: overtime shown / hidden, penalty 1 / 3 / 2.5, half days, an old saved copy, 1.4× text on a 360 dp phone
- [x] Phone: against a payslip with real overtime and a penalty above 1 (31/12, Arif)

### M-01: Stock

Spec: [stock.md](docs/api/stock.md#app-implementation), [outlets-invoices.md](docs/api/outlets-invoices.md), [primary-sales-collections.md](docs/api/primary-sales-collections.md#app-implementation), BR-12 in [business-rules.md](docs/business-rules.md).

**A. Stock kept on the phone**
- [x] New table for stock per distributor and product, with when it was read (`app_database.dart`, schema 3 → 4 with a migration; cleared in `clearReferenceData`)
- [x] `GET /stock/distributors/:id?limit=0` (`stock.view`) when a distributor is picked, after each sync, and on pull to refresh
- [x] Available = saved quantity − this phone's unsent orders for that distributor, never shown below 0. The order being edited doesn't count against itself
- [x] When an order syncs, take its quantities off the saved figure until the next refresh, so stock doesn't seem to come back

**B. Order screen** (`new_invoice_screen.dart`, `review_order_sheet.dart`)
- [x] Available quantity on each product; + and typed numbers stop at it, online and offline; 0 can't be added
- [x] Stock never loaded for this distributor (first use, offline): say so and let the order through; the server decides
- [x] Check again on Review: stock may have changed meanwhile

**C. Refused and short orders**
- [x] `ApiException` keeps `details` only when it's a list; here it's an object (`{holder, items: [{productId, productName, available, requested}]}`), so the products are lost today. Read it and keep it with the failed row
- [x] Sync status and invoice detail: list the short products (available / ordered), refresh the stock, offer **Edit** (reuses `resendEdited`)
- [x] Add `STOCK_INSUFFICIENT` to `_editOnly` (`outbox_screen.dart`). **Why it matters:** an edited order keeps its first `clientCreatedAt`, so a plain "Try again" more than 5 minutes later would be accepted beyond the stock, as short. (Since M-07, 31/12, an edited one gets a new time)
- [x] "Short stock" tag on synced invoices with `stockShort: true`, in the list and the detail

**D. Primary sales by product** (`ledger.dart`, `record_entry_screen.dart`, `ledger_screen.dart`)
- [x] Record form: product lines with quantities (1–200 lines) in place of the amount, estimated total at DP ("the server's amount is final"). DP comes from `GET /products`; the offline catalog doesn't hold it. Collections keep the amount
- [x] Company stock on each product from `GET /stock/company`: Admins only, so on `403` show the form without it
- [x] `STOCK_INSUFFICIENT` (company short) and `PRODUCT_INACTIVE` shown on their lines
- [x] Details: a sale's `items`; older ones have none and show just the amount
- [x] Void: explain `STOCK_INSUFFICIENT` (the distributor has already sold the goods)

**Checks**
- [x] Tests: migration from schema 3, available with unsent orders, cap by button and by typing, refused → edit → resend, short tag, the primary sale form, 1.4× text
- [x] Phone (Arif + Farhana, 30/12): cap online and in airplane mode; a refused order lowered and sent; an order kept offline more than 5 minutes comes back tagged; a primary sale recorded, then voided. Undo the test data

Not planned (optional, on the web): stock screens and adjustments for Admins.

### M-06: Company and work hours

Spec: [auth.md](docs/api/auth.md#get-authme). Files: `lib/features/auth/models/me.dart`, `splash_screen.dart`, both Home headers, `more_screen.dart`, `attendance_screen.dart`.

- [x] `Me` reads `company` (`id`, `name`, `logoUrl`) and `workHours`; both optional, since a profile saved by the old version has neither
- [x] Logo and name on SO Home, Management Home and More (the app has no drawer), and on the splash once a profile is saved. No logo: the name only. Wide logos keep their shape (up to 512 px); kept for offline like the profile photos. Sign-in stays Velora
- [x] Attendance: "Your hours 2:00 pm – 10:00 pm · late after 2:15 pm" (12-hour time, as everywhere in the app)
- [x] Late hints: nothing to change. The app works none out; it shows the server's flags
- [x] **In-house staff would open on an unfinished page.** Someone with neither `dashboard.so` nor `dashboard.management` gets `PlaceholderTab`: "Home is coming next. This screen is being built." Build a simple Home: today's attendance with Check In / Check Out, their hours, Leave, Payslips, Announcements, a working bell
- [x] Check with `tracking.enabled: false`: no tracking service, no field-tracking setup or prompts, check-in still takes GPS
- [x] Tests: no logo, wide logo, old saved profile, shift / no shift, in-house Home; 1.4× text
- [x] Phone: company name and own hours (30/12)
- [ ] Phone: a company with a logo, an account on a shift, an in-house account

### M-04: Leave

Spec: [leave.md](docs/api/leave.md#app-implementation), BR-13. New folder `lib/features/leave/`. For everyone with `leave.apply`; needs the server (no offline sending). Deciding stays on the web.

**A. Screen** (More → Leave; also on the in-house Home)
- [x] Balance cards (`/leave/balance`): used of total, available, Apply set to that type (off at 0). None: "HR hasn't set up any leave types."
- [x] Stat row (`/leave/applications/mine/stats` + balances): available, used, waiting, coming up
- [x] My requests (`/leave/applications/mine`): status tabs, year filter, paging, pull to refresh, last load kept for offline

**B. Apply and edit**
- [x] Type with days left, first and last day (nothing before today unless `allowPastDates`), live "N days · X of Y left after this", red and blocked when over. Days are calendar days, weekends and holidays included; the first day's year counts
- [x] Warn when pending requests + this one exceed the balance
- [x] Reason 10–1000 characters; the typed form kept as a draft until it's sent
- [x] Documents: camera or files, 5 at most, 5 MB each, PDF / Word / JPEG / PNG / WebP; required when `requiresDocuments` and days ≥ `documentsFromDays`. Needs a file picker package (new): done with `file_selector` (Flutter's own; the phone's system picker). The built app's permission list is the same as before it
- [x] Edit (pending only): same form, `keepAttachmentIds` for the documents kept

**C. Detail**
- [x] Dates, days, reason, status, approver's comment, cancel reason, timeline, documents downloaded with the token and opened
- [x] Cancel with a confirmation and an optional reason: pending, or approved and not started

**D. Notifications and errors**
- [x] `leave_approved`, `leave_rejected`, `leave_submitted` (inbox and push) open the request by `applicationId`; icons for them. Today they'd only show their text
- [x] The ten codes in the handover's table. `PAYLOAD_TOO_LARGE` → "Each file must be 5 MB or less". Also **`PAYROLL_MONTH_LOCKED` (423) when cancelling an approved leave**: in the live docs, not in the handover

**Checks**
- [x] Tests: balance and over-balance, past dates, required documents, edit keeping some files, cancel rules, each notification, 1.4× text
- [x] Phone (30/12, Arif applies, Farhana decides through the API): apply with a photo and a PDF, edit, cancel, an approval and a rejection by push; the approved day shows L in Attendance

## For the backend team

- **(Done on the server, 01/01)** 31/12, please drop a phone's push token when its session ends (logout, password changed elsewhere, 7-day limit, deactivated). The app can't call `DELETE /devices/:token` once the session is over; until it has deleted the token itself, pushes still go to that phone

**Closed 31/12, evening:** they added three in-house accounts and both logos. Before that: the in-house test account (01700000001) and Elegance's logo aren't on the demo server (`api.…/users` finds nobody, `GET /companies` gives Elegance `userCount: 0`, `logoUrl: null`). Please add them, with a role that has neither `dashboard.*` nor `tracking.ping`.

**Answered 31/12** (kept as sent; what came of each is in "Start here"). Checked against the live API on 29/12.

1. **Opening stock:** test stock was entered from the app team on 30/12 (demo server only; note "Test opening stock"). Before go-live the real opening stock has to be entered for the company and every distributor, or every order sent straight away is refused.
2. **Please confirm (M-01):** an order refused for stock, then lowered and resent, keeps its first `clientCreatedAt`. Resent more than 5 minutes later, the server treats it as an offline order and no longer checks stock. The app will cap the quantities itself. Is keeping the first time right?
3. **Question (M-06):** which permissions will in-house staff's role have? Without `dashboard.so` or `dashboard.management` the app has no Home for them; we'll build a simple one with attendance, leave and payslips. Is anything else expected there?
4. **Test data, please:**
   - M-06: a logo on a company, a test account on an Evening shift (no shifts exist), an in-house test account
   - M-05: *Days cut per absence* = 3 and a half-day late cut; M-03: an overtime rate (0.00 now). Then recalculate a month with absences and overtime
5. **iOS buzzer sound (since 18/12):** `field_alert_buzzer` pushes to iPhones use the default sound (`aps.sound`). Please send `"sound": "velora_buzzer.caf"` for that type, so Velora's buzzer plays when the app is closed or in the background.

## Still open from round 1

**Windows PC / Android**
- [x] New client build (30/12, 1.0.0 (4)): the 16/12 one, 1.0.0 (3), can show the last user's invoices (fixed in `df3e67c`)
- [x] A check-in and the test alarm on the same code (30/12, debug build of `a518945`, Arif, phone on vibrate, alarm volume 1). Location off: the check-in page says so, Turn On opens the setting, and the place is found on return. Checked in 10:51 (Late, right), tracking started by itself; checked out 10:55, tracking stopped. Test alarm: rang with Velora open, from the background (banner) and with the phone locked (woke it, over the lock screen); I'm working stops it each time. His check-in, check-out and short route stay on the demo server
- [x] SO's open-alert card on the phone (30/12, Shakil and Imran; the phone is outside their areas, so a check-in raises *You left your area* after about 2 minutes, with the buzzer screen). App restarted without answering: the card is on Home, I'm working (Shakil) and Acknowledge (Imran) both closed the alert on the server. Found and fixed: "Acknowledge" was cut off (`1087f23`, seen fixed). Both checked in and out; the days, short routes and the two answered alerts stay on the demo server

**Mac / iPhone**
- [ ] The test install's signing ended 26/12: install again before any iPhone check
- [ ] Hear the alarm; only one notice when Velora is closed from the app switcher; the end of work hours; an unsent invoice sent by the background job (steps in the log)
- [ ] With the paid Apple account: push, badge, Time Sensitive Notifications, TestFlight

**Waiting on the client:** Play Console account and privacy policy URL (section 7), paid Apple Developer account, Critical Alerts approval, iOS Maps key.

## Log, 14–20 December

Kept as written at the time; "next" and "still open" in here are replaced by the lists above.

**State at the end of 18/12 (Mac, late evening):** 383 tests pass, analyzer clean, everything committed and **pushed** (`origin/master`). Android is feature-complete for launch (25/12); what's left needs the client (Play Console, privacy policy URL) or is iOS. iPhone background tracking is built and passed on the simulator. The live API docs matched the repo's copies on 18/12. Rules for working here: [CLAUDE.md](CLAUDE.md).

**19/12:** the live API docs match the repo's copies (23 of 23).

**Next, 19/12, on the Mac:**
1. **Missed check-out fix: done 19/12 (`2cd86ef`, Android too).** Return to Velora and pull to refresh on Home (SO and managers) read today's attendance again, so a check-out made elsewhere shows and tracking stops; an app left open overnight also moves to the new day. 2 new tests (they fail without the fix), 385 pass, analyzer clean. **Passed live on the iPhone 12 mini:** Arif checked out from the server at 8:42 while Velora was in the background; on return (same process, 10:26) Home said "Checked out at 8:42 am" and Field tracking said "Not tracking / Off". Pull to refresh: in tests only.
   - **Tracking also ends by itself after it (`889825c`, the user's request, Android too):** the first fix only acted when Velora was opened (Arif's phone went on recording 8:42–10:26; the server refuses those fixes). The tracking service now asks `GET /attendance/me` for today every 5 minutes and stops on a check-out or a cleared check-in; no answer never stops it. Home then re-reads today. 5 new tests, 390 pass, analyzer clean. **Passed live on the iPhone 12 mini (Imran, 19/12):** tracking on from ~13:06, Farhana set his check-out from the server at 13:06:41 (admin correction), Velora left in the background and the phone locked afterwards: last fix 13:10:26, none after, Velora still running. Not tried on Android; what Home shows on the next opening wasn't looked at in this run.
2. **Real iPhone: installed 19/12** on the user's iPhone 12 mini (iOS 27.2.1), release build of `2cd86ef`, over Wi-Fi. Signed with the user's free Personal Team under a test id, `com.niloysarker.veloraDev`, so `com.velora.app` stays free for the client's account; the project files are unchanged. **The signing ends 26/12 (8:20 am): install again after that.** No push on it. The first opening needs Settings → General → VPN & Device Management → trust the developer.
   - **Passed on it 19/12 (Arif):** sign-in; the location notice, location Always + Precise; notifications; "Tracking starts at …" before work hours; tracking starting by itself in the background (temporary start 8:40, a fix recorded 8:42:07 reached the server); Test the alarm with another screen in front (banner after 10 s, alarm screen on return, I'm working closes it).
   - **Two hours in the background: passed (Shakil, 11:00–13:00).** 121 fixes recorded 10:59:48–13:00:28, one a minute, none missing; the phone was locked whenever the Mac looked, except when the user opened Velora around 12:43. Battery 50 % → 40 % (iOS gives it in steps of 5; everything on the phone counted). The server got nothing 11:22–11:42 and raised `signal_lost`, but all those fixes were on the phone and went out when the connection came back (cause not proven; a power cut the same hour). The stood-still alarm reached the server after ~20 min; nobody answered it on the phone.
   - **Still to check on it:** the camera screen (check-ins and check-outs were sent through the API with a grey picture), hearing the alarm (also in silent mode), the location-off notice.
   - Test data: Arif's 19/12 check-in 8:29, check-out 8:42 and route stay on the demo server; his temporary work start was removed (all global again). Shakil's 19/12 check-in 10:35, check-out 13:01, route and 4 alerts stay too (two were closed from the Nasir Mitul account). Imran's 19/12: check-in 13:01, check-out 13:06 (reopened once by an admin correction for the test). The phone has `889825c` since 13:01 and is signed in as Imran. The small UI driver app (`com.niloysarker.veloraDrv`) used for the taps is on the phone too.
   - How: build with `flutter build ios --release --no-codesign`; get a profile from a throwaway `flutter create` app with the test id (`xcodebuild -allowProvisioningUpdates`, the Personal Team); in a copy of `Runner.app` set that id, embed the profile, `codesign` the frameworks, then the app; `xcrun devicectl device install app`.
   - **The phone has the build with the background sync fix since 19/12, 9:12 pm** (same test id, data kept).
3. **Background sync on iOS: built 19/12 (`2f520fd`, fix after it), the job runs on a real iPhone.** The same job as Android, as a `BGAppRefreshTask` (`velora.outbox`): iOS picks the time (15 min apart at least), and not after Velora is closed from the app switcher. The pass ends at 20 s (iOS gives about 30) and the row being sent goes back in the queue. 1 new test, 391 pass, analyzer clean.
   - Checked on the simulator, signed out: the app starts and asks iOS for the job; the job's worker, started through background fetch, ran the Dart code and ended well. The simulator can't schedule the job itself.
   - **Bug found and fixed on the iPhone 12 mini (19/12):** iOS keeps one refresh job per app, and `flutter_foreground_task` took the place each time Velora went to the background, for a job that only waits 25 s. Ours was dropped with no error. The plugin's id is now out of `Info.plist`, and `AppDelegate.swift` cancels one left waiting by an older version. Don't put it back.
   - **Passed on it after the fix (9:12 pm, the installed Velora's own id):** our job is the one pending; triggered by hand, the Dart code ran and ended well (`newData`, 0.06 s); in the background iOS refuses the plugin's job. Low Power Mode made no difference to the old fault.
   - **Not checked:** an unsent invoice going out this way (save one offline, Velora in the background, network on); a run that iOS starts by itself; field tracking after this change (it runs on the location stream, not on that job: do one check-in).
   - These tests replaced the UI driver app (`com.niloysarker.veloraDrv`) on the phone with a Velora copy. It is signed in as Imran too (the two test builds can read each other's sign-in): delete it, **don't sign out in it** (that would end the shared session). Build the driver again when needed.
   - **Invoice test (19/12):** Imran's INV-2612-000177 (৳ 675.00), saved offline at 9:17 pm, was sent within 45 s of being saved, with Velora in the background: by Velora itself when Wi-Fi came back, not by the job (the job's own record on the phone says it last ran at 9:12 pm). So an invoice sent by the job is still not shown.
   - **Next for it:** save an invoice in airplane mode, go to the Home Screen, wait two minutes so iOS pauses Velora, network on, and leave the phone alone for some hours (Velora not opened, not closed from the app switcher, Low Power Mode off). Then, before opening Velora, compare the invoice with `lastFinishedAt` in `Library/Preferences/dev.fluttercommunity.workmanager.userDefaults.plist` (copied with `devicectl device copy from`). Triggering it by hand also wakes Velora, which may send the invoice first.
   - **Overnight look (20/12, 11:24 am): the job did not send the invoice.** Imran's second one ("Flight mode test", Konika Cosmetics, ৳ 315.00, saved 9:24 pm on 19/12) was still `pending` on the phone (4 tries, `NETWORK_ERROR`, due again since 9:41 pm), and the job's record still says it last ran at 9:12 pm. Velora was not running, and there is no crash or memory report for it after 9:34 pm. Cause not known: closing Velora from the app switcher would explain it (iOS then never runs the job). Not a pass, and not proof of a fault. Velora opened from the Mac at 11:26 am on 20/12: the app itself sent it within 20 s (INV-2612-000178), so the row was sound and only the job had not run. To repeat with Velora left in the app switcher.
   - Test data: INV-2612-000177 and INV-2612-000178 stay on the demo server until an Admin cancels them.
   - **Check-in after the sync fix (iPhone 12 mini, Imran, 20/12):** done in the app at 11:28 am; the server has it with its photo and a 6 m fix, nothing left in the outbox, and the tracking job started and records fixes. Checked out in the app at 12:35 pm, with a photo. Both stay on the demo server, with the route and the 11:29 alert.
   - **Driven from the Mac on the iPhone 12 mini (20/12, Imran checked in, 11:38–11:47 am):**
     - Test the alarm: passed with Velora open and from the background (notification after 10 s, alarm screen on return, I'm working closes it). iOS started `velora_buzzer.caf` but its log says it only vibrated (`mShouldPlayAudio 0`), so the phone was most likely on silent: hearing it is still to do by ear.
     - Precise Location off: passed, Field tracking shows the warning with Open settings; gone when it's back on.
     - Location off: the screens in Velora are right, but **the "Turn on location" notice only came when Velora was opened** (tried twice). iOS suspends Velora within the same second, before any of its code runs.
     - **Fixed the same day (iOS only):** while tracking runs, each 15 s tick leaves a notice with iOS two minutes ahead ("Field tracking has stopped. Check that location is on, then open Velora to go on.", `TrackingNotifications.armStopped`). When Velora is suspended or closed by iOS the ticks stop and it shows. 1 new test, 392 pass, analyzer clean. **Passed on the iPhone 12 mini:** location off and Velora suspended 12:11:11, notice delivered with sound 12:13:03 (iOS's log; nobody looked at the banner); none in 2.5 min of normal background tracking; Velora tracks again once location is on and it's opened. A check-out clears it (12:35 pm, none came after).
     - **Closing Velora from the app switcher gave two notices** (12:33 pm: its own after 8 s, the new one at 2 min). `AppDelegate.swift` now drops the scheduled one when Velora is closed. **Built and installed, not yet tried on the phone** (it needs an open check-in): check in, close Velora from the app switcher, only one notice may come in 2.5 min. The end of work hours is not tried either.
     - The phone has the build with both fixes since 12:37 pm (same test id). The UI driver app is back on it under `com.niloysarker.veloraDrv`, in place of the second Velora copy.
     - Camera screen (Check Out, 12:24 pm): passed up to the photo. It asks "Check out for today?", then shows a live, upright preview filling its frame, "Location captured ± 9 m" and Take photo; Back returns to Home still checked in. The taken photo is upright and not stretched (12:35 pm).
     - The server raised "You left your area" at 11:29 (the phone is in Dhaka, Imran's area is Chattogram): expected, left open.
4. Still open (simulator or iPhone): the alarm by ear, one notice only when Velora is closed from the app switcher.
5. **On the Windows PC:** a new Android build for the client (the 16/12 APK can show the last user's invoices, fixed in `df3e67c`); on it, try a check-in and the test alarm.
6. **To pass on:** the iOS buzzer sound to the backend team ("For the backend team"); the client's list under "Ask the client".

### iOS on the Mac

The user arranged a Mac and will clone the repo there. Launch on 25/12 is Android; iOS follows when the Apple account allows.

**Done 18/12 on the Mac (evening)**
- Mac set up: Xcode 26.4, CocoaPods 1.16.2, both Firebase files in place. The Mac's own Flutter is 3.50.2, so 3.38.2 sits beside it: use `~/Development/flutter-3.38.2/bin/flutter` (and `dart`) for Velora, not plain `flutter`. Packages match the lockfile; analyzer clean, 379 tests pass.
- **First iOS build** (simulator, debug): deployment target 13.0 → **15.0** (project + new `Podfile`; Firebase 12 needs it), `Podfile.lock` committed. Not checked yet: a real iPhone, a release build.
- Seen in the log: push registration fails without the `aps-environment` entitlement (expected, step 4); iOS warns that apps must move to the `UIScene` lifecycle in future (to do before a later iOS SDK, not blocking now); Firebase says `GoogleService-Info.plist` isn't in the bundle (the app starts Firebase from `firebase_options.dart`; recheck with push).
- **Alarm sound for iOS:** `ios/Runner/velora_buzzer.caf` (IMA4, the Android beep repeated 14 times, 27 s: iOS plays a notification sound once, under 30 s), used by the field alarm and the buzzer (`TrackingNotifications.iosAlarm`). Checked: in the built app, same loudness as the .ogg; 380 tests pass (1 new).
- **Docs:** all 23 live guides (changelog included) match the repo's copies, 18/12 ~11 pm.
- **Bug found and fixed, Android too (`df3e67c`):** after a sign-out and a new sign-in without closing the app, the Invoices tab still showed the **last user's invoices**; its filter and search, the alert filter and the unread count were kept too. They now reset with the user (`currentUserIdProvider`; 1 test). Live on the simulator: Arif 36, then Farhana 97, then Rakibul 72. **The client's 16/12 Android APK still has this bug: make a new build on the PC.**
- **Simulator pass (iPhone 17, iOS 26.4), signed in as Arif, Rakibul, Mahmudul, Farhana, Super Admin:** every tab and every More page opened, swipe back works, no layout errors. Payslip PDF opens in the iPhone's preview; invoice Share PDF opens the share sheet; sign-in form stays above the keyboard. Nothing was saved; all signed out. Not done: a real check-in, saving an invoice, camera, date pickers, two-factor, small or large text, iPad.
- Fixed from it: managers' Home had black clock icons on the emerald header, and content scrolled under the clock (`59462ae`; not seen on Android yet); Field tracking said "Allow all the time", iPhones say "Always" (`25204b6`).
- **Test alarm (Arif):** rings with the app open (alarm screen) and from the background (banner after 10 s); the log shows iOS playing `velora_buzzer.caf`. On a real iPhone iOS may pause the app before the 10 s are up: check there.
- **Background tracking built (`10c5f29`)** with `geolocator` + `flutter_foreground_task` (the user's choice; no Transistor licence needed). The location stream keeps the app awake; the blue location mark shows while it runs. It records at the set interval and nothing before work hours. The alarm shows again every ~30 s until answered, with I'm working / Acknowledge on the notification. The setup screen asks for Precise Location when it's off. 383 tests pass, analyzer clean.
  - **Passed live on the simulator (Arif, 18/12 11:28–11:51 pm):** starts after check-in; with another app in front the server got a fix recorded ~4 min after leaving Velora; alarm reached the server ~2 min after he stopped moving (limit set to 2 min for the test); it rang again after 29 s; "I'm working" pressed on the notification closed the alert on the server; tracking goes on after Velora is reopened; sign-out ends it.
  - **Closing Velora from the app switcher stops tracking** (iOS rule). The SO gets "Field tracking has stopped. Open Velora to go on." (seen on the simulator). Tell the client's staff: leave Velora open in the background until check-out.
  - **Not checked:** a real iPhone (2 h locked, battery use, silent mode); the wait before work hours; the location-off notice; the Precise Location check; Android after this change (its paths are meant to be the same: try a check-in and the test alarm on the next PC build).
  - **Test data undone:** Arif checked out 11:45 pm, his own tracking settings removed (back to the global ones). His 18/12 check-in and check-out, route and 2 answered alerts stay on the demo server.
- **Small gap found, Android too (fixed 19/12, `2cd86ef`):** a check-out made elsewhere (by a manager, or another phone) isn't noticed when the SO returns to Velora or pulls Home to refresh, so Home still says Check Out and tracking runs on. Likely fix: re-read `todayAttendanceProvider` on both.

**Set up the Mac** (done, kept for another Mac)
1. Xcode (App Store, latest; open it once, accept the licence, install the iOS platform), Flutter **3.38** (same as the PC: 3.38.2 stable), CocoaPods (`brew install cocoapods` or `sudo gem install cocoapods`).
2. `git clone https://github.com/neelniloy/velora.git`, then copy from the PC (USB / AirDrop, not chat): `ios/Runner/GoogleService-Info.plist` and `lib/firebase_options.dart` (kept out of git; without the second the app won't compile). Not the Android signing files.
3. `flutter pub get`, `dart run build_runner build --delete-conflicting-outputs`, `flutter doctor` (iOS part green), then `flutter test` and `flutter analyze` to see the clone is good.

**What the iOS side has today**
- Bundle id `com.velora.app`, deployment target iOS 15.0 (project and `Podfile`).
- `Info.plist`: camera (selfie, profile photo), photo library (profile photo), location when in use and always (texts written for the client's staff), `UIBackgroundModes` `location` (+ entries for `flutter_foreground_task`), `BGTaskSchedulerPermittedIdentifiers`.
- Firebase registered for iOS (project `velora-elegance`, 12/12, `flutterfire configure`).
- Plugins with iOS parts: `geolocator`, `flutter_foreground_task`, `firebase_messaging`, `flutter_local_notifications`, `google_maps_flutter`, `image_picker`, `camera`, `flutter_secure_storage`, `battery_plus`, `connectivity_plus`, `sentry_flutter`. `packages/velora_alarm_sound` (our plugin that rings the alarm on silent) is **Android only**: on iOS calls must be skipped or answered (checked in the code 18/12: the plugin returns early off Android).

**Work, in order**
1. **First build in the simulator:** done 18/12 except the gaps listed above. Was: sign in as each role and go through the main screens; note anything that looks wrong on iOS (safe areas, keyboard, back swipe, date and time pickers, share sheet, file opening of the payslip PDF).
2. **Real iPhone with a free Apple ID** (Xcode → Signing & Capabilities → Personal Team): camera selfie, check-in with location, photo pick. Free signing lasts 7 days and has **no push**.
3. **Google Maps iOS key:** created already (client's Google Cloud): ask the user for it; set it in `AppDelegate.swift` (`GMSServices.provideAPIKey`) from a build setting, not hard-coded in git if it can be avoided.
4. **Push (needs the paid Apple Developer account, the client's):** Push Notifications + Background Modes (remote notifications) capabilities, an APNs key (.p8) uploaded to Firebase (project `velora-elegance`), then test a buzzer and a field alert push on the iPhone. Pushes the app handles: see `docs/mobile/push-notifications.md` and `lib/features/push/`.
5. **Alarm sound:** made and wired in (18/12). Left: hear it on an iPhone. Ringing on silent / Do Not Disturb needs Apple's **Critical Alerts** entitlement (Apple must approve a request from the client's account); without it the alarm is a normal notification on iPhones. With push (step 4): check that a server buzzer doesn't show twice (iOS shows the push itself, and the app's push handler shows its own). To swap in the client's sound: replace the .caf under the same name (under 30 s).
6. **Background tracking:** built 18/12 (`10c5f29`, above). Left: a day on a real iPhone, and the **Time Sensitive Notifications** capability with the paid account (the alarm asks for it; without it iOS treats it as a normal notification, so Focus can hold it back). Spec: `docs/mobile/field-tracking.md`.
7. **Background sync** (`BGTaskScheduler`): built 19/12 (`2f520fd`, "Start here"), an invoice sent by it still to check. The outbox job that sends unsent invoices; Android uses WorkManager (`lib/core/sync/`).
8. **TestFlight** build for the client once the paid account exists (needs an App Store Connect app record, `com.velora.app`).

**Ask the client (through the user):** a paid Apple Developer account (organisation enrolment needs a D-U-N-S number and can take days to weeks), the iOS Maps key, Critical Alerts approval, and an iPhone for tests.

### Android (Windows PC)


**Phone and Android notes (from 15/12, still true unless said below).** The phone (Galaxy A14) has a **debug** build of 30/12 (`1087f23`), signed out, alarm volume at 1, every permission granted, text size normal (1.0), Gboard set to Bangla typing (`adb shell input text` comes out in Bangla letters in plain text fields). The phone also has the user's other app (contract_farming): it's a separate project, leave it alone (don't open it or bring it to the front). The phone has a **pattern lock**: ask the user to unlock it when needed. Install debug builds with `adb install -r build/app/outputs/flutter-apk/app-debug.apk`: a release build is signed with another key and the phone refuses it as an update (it would need an uninstall, losing sign-in and permissions). Work hours are 09:00–18:00. Test password: ask the user (never in the repo). All demo data is dummy: real test saves need no OK, but clean up after. At the start of a session, check the live `api/changelog` (dev-docs) against `docs/api/changelog.md` (it matched on 18/12).

**Client check build** (made 15/12, for the user to pass on): `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-15.apk` (release, demo server, upload key, 1.0.0 (2), `c867117`, 74.5 MB; installs over the 13/12 one, which is `Velora-1.0.0-2026-12-13.apk` in the same folder). Only the .apk goes to the client, never that folder (its README has the key password). Newest: `Velora-1.0.0-client-check-2026-12-16.apk` (1.0.0 (3), 16/12). The next one is 1.0.0 (4): `pubspec.yaml` is already at 1.0.0+4 (19/12), so on the PC only pull and build.

**Next session**
- Phone check left from 18/12: SO open-alert card (needs an open alert in work hours).
- No app work is left in this file that doesn't need the client (Play Console, Mac + Apple account, Transistor licence) or the backend team. Check the changelog for new API work first.
- **Buzzer sound on the phone (16/12 9:00, Shakil, Field tracking → Test the alarm):** normal mode: Velora's buzzer plays (system UI's player opened the 15,962-byte `velora_buzzer.ogg` from the APK on `USAGE_ALARM`; the user heard it). Channel `field_alarm_v2` has the sound; `field_alarm_v1` shows deleted. **Vibrate mode: no sound, only vibration** (no player started): Samsung mutes notification sounds outside normal mode, even on the alarm stream. field-tracking.md wants Android to ring through silent mode: needs the app to play the sound itself (open question to the user, 16/12).
- **Rings on silent and vibrate (16/12, user OK'd):** the app plays the buzzer itself on the alarm stream when the phone isn't in normal ringer mode: local plugin `packages/velora_alarm_sound` (Android, registered in every engine: app, tracking service, push handler, notification buttons). One looping player per process with a partial wake lock; started after the alarm or buzzer is shown, stops by itself within 1 s once neither notification (7001 / 7003) is showing, and at once on cancel or a button answer. In normal mode it stays off (the notification's own sound rings). On the phone (Shakil, Test the alarm): vibrate: rang, I'm working stopped it; **silent, screen off and locked: the phone woke with the alarm over the lock and rang** (`ringer mode 0`), I'm working from the lock screen stopped it; normal: only the system's sound, no second one. Phone back on vibrate. 3 tests. **Manager buzzer, app closed, silent, locked: passed 9:53 am.** Shakil checked in 9:29 and signed out 9:32 (tracking stopped); Rakibul signed in, Velora swiped away (process gone), phone silent and locked. The server's `signal_lost` (from 9:32:12) buzzed Rakibul at 9:53:14: the push handler started the app, showed the buzzer and rang it on the alarm stream (`ringer mode 0`), over the lock screen; the user acknowledged it on the phone at 9:53:48 (resolved by Rakibul Islam), and the sound stopped at once.
- Cleanup 16/12: Shakil checked out 9:54:56 am through the API (a plain grey test selfie, note "App test…"; not flagged early, so no reason needed). His 9:30 `zone_exit` alert was acknowledged by accident (a tap meant for More landed on the alarm's Acknowledge). Rakibul's 15/12 missed check-out answered from the popup: 6:00 pm, "App test day left open on purpose". **Phone:** signed in as Rakibul (not checked in), on vibrate, **alarm volume turned down to 1** (the user is at home; it was 6, 11 before the tests): turn it up again for the next sound test.
- **Phone check: payslip PDF (16/12, Tanvir):** Download PDF → Android's "Open with" list (no default PDF app on the phone) → Drive PDF viewer opened `payslip-2026-11.pdf` (the page's text reads right; it shows blank in screen captures only).
- **`tracking_config_changed` seen on the phone (16/12 9:30, Shakil checked in, Velora swiped away), and fixed:** the running tracking service never got new settings: the push only reloaded the profile in the open app (nothing at all when closed), so the service kept the old ones until its own 30-minute refresh. Now the push (open or closed app) tells the service through `TrackingBus.refreshConfig()` to fetch `/tracking/config` at once (2 tests). On the phone: Farhana set Shakil's override `inactivityMinutes 25`: push 9:30:41, the service applied "still 25 min" at 9:30:42; `DELETE` put him back on global and the phone was back on 20 min at 9:30:57. The service logs the settings it applies (`Tracking settings: …`).

**Done 18/12** (backend answers of 17–18/12; docs copied from dev-docs: auth, changelog, products, settings-audit, tracking, users-roles, business-rules)
- SO's own open alerts (`b8629a8`): Home lists them from `GET /tracking/alerts/mine?status=open` with I'm working / Acknowledge (`so-response`), re-read on start, foreground, pull to refresh, field-alert pushes and after an answer; the dashboard count stands in while it loads. The phone-kept copy of the last zone-exit push (`own_alert.json`) is gone. 6 tests. Live: Shakil had none open on 18/12 evening; **not seen on the phone yet** (needs an open alert in work hours).
- Phone checks 18/12 evening (all passed): own photo by camera, saved and removed (Rakibul); Rakibul sees no Edit or Tracking settings on Shakil; as Farhana on Shakil: phone read-only with the hint, employee code saved and put back, photo saved and removed, manager list, tracking override 25 min saved, shown as own, then all back to company; Settings → Edit for pricing (now TP 10 %, DP 15 %; DP 5 % stopped on the phone, discarded) and company tracking (left unchanged). Fixed after it (`a8bb8cc`): Edit moved to the header so Call and Attendance keep their size; work hours show one source line. Temporary password and Deactivate not pressed on the phone (tested in code).
- Super Admin on the phone (test account `01700000000`, 18/12 ~9 pm; its first sign-in forced a new password; set back to the shared one afterwards, two-factor skipped): My details saved an employee code and cleared it; a new own number asks for the password, a wrong one shows "That password isn't right. The number wasn't changed."; Shakil's phone is editable, "Change their sign-in number?" → saved 01923768549 → changed back to 01923768540 (he signs in with it again).
- Settings editable (D-075, `470d77f`): Edit on Pricing (`pricing.manage`, now also needed to see it) and Field tracking (`tracking.settings`); the per-SO override from a tracked person's page (Tracking settings): own vs company per field, Use company (`null`), Use company settings for all (`DELETE`). The other groups stay read-only. DP never above TP (BR-3.9): pricing and product forms check DP % ≥ TP % and show the server's `dpPct` / `dpPctOverride` message (checked live: `PUT dpPct 1.00` → 400 with the message). 11 + 1 tests.
- Edit people and photos (`11cdcfa`, the user's request): user page → Edit (`users.update`, lower role): photo saved at once, name, email, employee code, role, manager (cleared when it no longer outranks the role); phone only with `security.manage` (confirm; `PHONE_TAKEN` / `FORBIDDEN` on the field; checked live: an Admin's phone change → 403 with the field); Set a temporary password (shown with Share / Copy); Deactivate / Activate (`users.deactivate`). My profile: own photo for everyone; the Super Admin edits their own details (`PATCH /users/me`, a new phone asks the password). Photos shrunk on the phone (`image_picker`, ~1024 px, JPEG 80 %), shown from a disk cache (`cached_network_image`), initials when none; in the Users list and user page too. Live: a photo on Shakil as Farhana → WebP served publicly → removed. 14 tests. **Not seen on the phone yet.**
- Tests: 379 pass on any day. `team_attendance_test` "day → filter → month" used to fail on Fridays (a fixed Friday day off made today "Day off"); its day off is now two days after today, so it never lands on today or yesterday (fixed 18/12).

**Done 15/12**
- Before 09:00: invoice search on the server (`844324b`) and payslip "Download PDF" via the share sheet (`b0688d2`), both checked on the phone as Farhana (section 3).
- Phone checks (all passed): Rakibul's and Shakil's check-ins; **zone exit at the desk** (Shakil is posted only to Uttara, the phone sits in Mohammadpur, Arif's area): buzzer at 9:02, Home's card brought it back, posting Shakil to Mohammadpur for a few minutes made the server resolve it and stop the alarm (9:04:28), ending the posting gave new buzzers (9:13, 9:23); Sync status field-tracking card and battery (`battery: 100` on the live map); camera screen at the largest text; every two-factor action (Turn On, new recovery codes, Turn Off) as Tanvir.
- Fixes: Home re-reads the open-alert count on field-alert pushes and on return to the app (`53a75fc`) and after answering a buzzer (`42cd0c6`); Continue after Turn On no longer reopens the setup screen (`41f7e55`, now closed through the router; new test drives a real GoRouter).
- Client check build 1.0.0 (2) (`c867117`).
- 16/12: the user decided the alarm screen stays emerald. The user noticed the buzzer played the default notification sound when the phone wasn't on silent. The field alarm and the buzzer now play Velora's own sound, `android/app/src/main/res/raw/velora_buzzer.ogg` (an original 2 s two-tone beep, made for the app; loops while ringing, on the alarm stream so it also rings in silent mode), on a new channel `field_alarm_v2`; the old `field_alarm_v1` is deleted at start. **To swap in the client's sound:** replace that file under the same name (Android takes .ogg / .mp3 / .wav) and bump the channel id to v3 in `tracking_notifications.dart` (add v2 to `_oldChannels`). Kept in release builds (`keep.xml`, checked in the release APK). iOS: needs a .caf in the Runner bundle with the Mac build.
- Afternoon: changelog checked (matches). Payslip Download PDF opens in the system PDF viewer (`35c1105`): `open_filex` added; the storage and media permissions it merges in are removed in the manifest (checked in the merged manifest; Play restricts `READ_MEDIA_*`). 348 tests pass.

**Done 14/12**
- Day: two-factor code entry and the keyboard fix (`d8ba453`); targets set and recorded / voided entries as Farhana; My team and Add a person as Rakibul, Reject as Farhana.
- Evening: every Admin action left in the docs built and saved for real on the phone (section 5): assign / end an SO on a distributor, post / end an SO on an area, zones and areas (add, rename, move, merge, (de)activate), a role's permissions, products (add, edit, deactivate, inactive list). Ledger distributor list now loads every page.

**Done 13/12**
- Day: Shakil's missed check-out popup (sent 6:00 pm + reason); Shakil's and Rakibul's check-ins; Rakibul's buzzer after unlock (Acknowledge resolved it); Roles / Zones & Areas / Settings as Farhana; first real server pushes (zone-exit buzzer, alert resolved); tracking stopped by itself at 6:00:23 pm and took its notification with it.
- Code: SO open-alert card opens the alert to answer, or a sheet (`6ec072b`); screen header wraps to two lines at the largest text (`b3f63f9`); Play's location notice before every location prompt (`9a06bc9`).
- Evening phone checks: Approvals (empty state) and New announcement at the largest text (Farhana); Imran (Chattogram) has the 11/12 Chattogram announcement; sign-in and two-factor setup screens in the new style (Imran, skipped); Imran's open-alert card opens the sheet; the location notice → system prompt → ± 23 m (Rakibul, check-out screen left without checking out).
- **Evening alarm run** (user OK'd a temporary override for Shakil, `workEnd 23:30`, `inactivityMinutes 5`, removed at 10:30 pm with `DELETE`; he's back on the global 09:00–18:00, 20 min):
  - [x] **Stillness alarm over the lock screen (fix `f098f6d`): passed 9:34:54 pm.** Shakil checked in, Velora swiped away, screen off: `notify(7001)`, `Should show fullScreenIntent while screen off`, `START … MainActivity`; the phone woke with "Are you working?" over the lock (`isKeyguardShowing=true`). I'm working resolved it on the server (`working`) and the app went back behind the lock.
  - [x] **Manager buzzer over the lock, screen off: passed 10:25:23 pm.** Shakil signed out while still checked in → the server's `signal_lost` → buzzer to Rakibul (signed in, phone locked): woke with the buzzer over the lock, no unlock.
  - [x] **Manager buzzer details (`b087b81`): passed.** "Shakil Ahmed: signal lost", "No signal for 21m", map pin, Acknowledge, Call Shakil, Open the alert. Acknowledge from the lock screen resolved it (by Rakibul Islam). Call not tapped (real number).
  - [x] **Badge clearing: passed 10:42 pm.** Firebase console test push (phone locked): in the shade, badge 20; Mark all read → shade empty, badge 0. Push token read with `adb shell run-as com.velora.app cat shared_prefs/com.google.android.gms.appid.xml`.

**Waiting on the backend team** (pass on; not app work):
- Answered 17–18/12 (done on their side): SO accounts no longer two-factor exempt; test accounts and app-test leftovers removed; `GET /tracking/alerts/mine` live; settings editable in the app (D-075); DP ≥ TP enforced (they're replacing the demo pricing with the client's numbers).
- iOS buzzer sound (18/12): moved to "For the backend team" above.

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
- [x] Two-factor from More, every action on the phone (Tanvir, 15/12, codes worked out on the PC from the setup key): Turn On (setup, code, recovery codes with Back blocked until "I've saved these codes"), Make New Recovery Codes, Turn Off; turned on again and off at the end, so Tanvir is back to off. **Fixed** on the way (`41f7e55`): Continue after Turn On reopened the setup screen ("Two-factor login is already on"); it now closes through the router. Still: ask the server team to lift the SO accounts' `exempt` mark (docs/mobile/README.md)
- [x] A new sign-in starts on the Home tab (it kept the last user's tab)
- [x] Phone number checked on the phone before sending: digits only, at most 11, `01[3-9]` + 8 digits; a pasted `+880…` becomes `01…` (same rule for Add outlet, `lib/core/format/phone.dart`, tests)

## 2. Design system (from the reference UI)
- [x] Soft rounded cards on warm ivory, floating emerald pill tab bar (active tab shows its label)
- [x] Shared pieces in `lib/core/widgets/soft.dart`: circle icon button, stat tile, pill chips with counts, search pill, status pill, gold tag, progress bar, section header
- [x] Restyle the sign-in screens to match: warm ivory wash, wordmark, the form in a soft card, the circle Back button or a white "Log Out" pill in place of the app bar, pill buttons (`AppButton`, used only by these screens and Two-factor); sign in, two-factor code, forced password change, two-factor setup, recovery codes (tests at 1.0× and 1.4× on a 360 dp phone). Change Password from More seen on the phone in the new style (Back circle, wordmark, soft card, pill button); the other sign-in steps not seen on the phone yet (need a sign-out, which clears the phone's data)
- [x] Largest text size on a small phone (font 2.0 → the app's 1.4 cap, 360 dp wide), screen by screen on the phone:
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
  - [x] Camera screen at the largest text: Shakil's check-out screen 15/12 (left without checking out)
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
- [~] Background sync on iOS (BGTaskScheduler): built 19/12 (`2f520fd`), the job runs on a real iPhone; an invoice sent by it still to check
- [x] Edit a failed invoice instead of only retry/delete: Edit (Sync status, invoice detail) reopens it in the order screen with its lines and note, the outlet fixed; products the catalog dropped come off with a notice; Save and send keeps the id, time and location. `PRODUCT_INACTIVE` / `VALIDATION_ERROR` offer Edit in place of Try again (tests: resend, local copy, only when failed, no empty order)
- [x] Clock warning: the phone's clock vs the server's `Date` header on every response; a red card on Home (SO and manager), New Invoice and check-in when off by more than 5 minutes, with "Open date & time settings" (Android); clears on the next response once fixed (tests; not seen on the phone: the phone's clock is right)
- [x] Invoices tab: search, date chips (Today, Yesterday, 7 days, This month, Custom), status filter, paging, unsent invoices first, offline falls back to this phone's copy (checked on the phone: 34 this month)
- [x] Invoice detail: lines, totals, copyable number, cancelled reason, Share PDF (checked on the phone), Cancel with reason (`invoices.cancel` only; not tried yet: needs an Admin)
- [x] After saving a new invoice, its detail opens
- [x] Invoices: server-side search (`844324b`). Typing filters what's on screen at once; after a 400 ms pause `GET /invoices?search=` reloads (further pages keep it); offline it searches this phone's copy. Checked on the demo API 15/12 (invoice number, part of an outlet name, a distributor name). `/invoices/stats` isn't used by the app. On the phone 15/12 (Farhana): "Rahman Enterprise" → 23 invoices, as the API (a distributor name, which the old on-screen search couldn't match); cleared → 97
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
- [x] Targets: set targets (`targets.manage`; Farhana has it, Rakibul and Mahmudul don't): "Set targets for {month}" on Targets opens every SO in scope with Primary / Secondary / Collection (current figures filled in, `৳` lakh preview under each); only changed SOs are sent with `PUT /targets/bulk` (each gets a notification), a changed SO needs all three (0 for none), confirm before saving, refused SOs marked on their card (`items.N.*`), Back asks before discarding. Each SO's sheet: Change targets (that SO only) and the month's changes from `GET /targets/:soId/:month` (who, when, only the figures that moved), reports-to and distributors (8 tests incl. 1.4× on a 360 dp phone). Seen on the phone 14/12 (Farhana): Arif's Primary 33,50,000 → 34,00,000 from his sheet's Change targets, then back with the bulk screen ("Save 1 change", confirm, "Targets saved for December 2026"); his sheet lists both changes with only Primary shown. Arif got two notifications
- [x] Primary sales, collections, outstanding (More → Primary Sales / Collections): month of entries, distributor chips (a picker beyond 4), month total, all-time outstanding or advance per distributor or summed, entry details, Void for `*.void` only; works offline from the last load (checked on the phone: Dec primary ৳ 6,45,000.00, collections ৳ 4,61,000.00, outstanding ৳ 12,72,000.00, matching Targets)
- [x] Primary sales / collections: recording form (**primary sales broken by the API since 28/12, see M-01 D**) (`*.create`; Farhana has it): Record on either list. Distributor (active ones, with their SOs; the list's distributor to start), date (today by default, never later), credit to (the SOs serving it on that date: the only one picked, a choice when several, none: the server credits whoever served), amount (more than 0, 12 digits, 2 decimals, lakh preview), Paid by for a collection, reference and note. Asks before saving ("Record ৳ 1,25,000.00?", whose target, can't be edited later), `DISTRIBUTOR_NOT_ASSIGNED` on the SO, `SO_REQUIRED` explained; after saving, the list shows that month (7 tests incl. 1.4×). Seen on the phone 14/12 (Farhana, Collections): Record → Lake View Traders, Arif picked by himself, ৳ 1,25,000.00 Cash, confirm shown, Check again, Back asked to discard. Then saved for real 14/12 10:18: ৳ 1.00 Cash for Lake View Traders, credited to Arif ("Collection of ৳ 1.00 recorded", Dec total ৳ 17,34,501.00, outstanding ৳ 25,07,999.00), then voided with "App test entry" ("Collection voided", totals back to ৳ 17,34,500.00 / ৳ 25,08,000.00; the entry stays, crossed out, "6 entries · 1 void"). The reference typed on the phone didn't land (a tap missed the field after the keyboard moved the layout), nothing wrong in the app
- [x] Primary sales / collections: the distributor list (filter and Record picker) loads every page of 100, not only the first (14/12, test with 150)
- [x] Payslips (read only, More → Payslips): months with net pay and Paid / Partly paid / Unpaid; detail with net pay, paid and due, earnings and gross, deductions in red incl. absence (days × day rate), payments, office note; works offline from the last load (checked on the phone: Nov 2026 ৳ 28,000.00 − ৳ 700.00 − ৳ 1,076.92 = ৳ 26,223.08)
- [x] Payslip "Download PDF" (`b0688d2`, docs/api/payroll.md#payslip-pdf-f-38): under the net pay card, fetches `GET /payroll/me/payslips/:id/pdf` as `payslip-<month>.pdf` and opens the share sheet (PDF viewer, print, save), like the invoice PDF. Opening straight in the system viewer needs a new package (`open_filex`): adding it was blocked 15/12, ask the user. On the phone 15/12 (Farhana, November 2026): share sheet with `payslip-2026-11.pdf`, a real 18.9 KB PDF in the app's cache (Print reached the office printer's dialog, offline; nothing printed or sent)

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
- [x] (12/12 note, resolved 13/12: the payload fix `ba3d4e8` and lock-screen launch fix `f098f6d` passed in the 13/12 evening run) Real alarm with the app swiped away didn't take over the lock screen (Shakil 12/12, 3:02 pm): only edge lighting and the notification. Not the permission (granted; Android's appops "rejectTime" shows up even when it works). The test alarm with the app in the background and the screen off did take over the locked screen (3:32 pm). Next: a real alarm with the app swiped away, the screen off, and the system log kept, to see why it isn't launched
- [x] Field tracking screen (More → Field tracking): needed / recommended checks with fixes, brand tips (Samsung, Xiaomi, OPPO/realme/OnePlus, vivo, Huawei), Test the alarm (sends nothing)
- [x] `X-Network-Carrier` header on every request (value not checked on the phone)
- [ ] iOS: background tracking built 18/12 (`10c5f29`), passed on the simulator; a real iPhone still to do
- [x] Push parts (zone exit, manager buzzer, `tracking_config_changed`): built (444eb3b). Zone-exit buzzer and `field_alert_resolved` on 13/12 and 15/12 (walking back in stops the alarm); manager buzzer 13/12. `tracking_config_changed` not seen yet (needs a settings change)
- [x] Sync status shows field-tracking data still on the phone (a "Field tracking" card: locations waiting and since when, alarms not yet reported, alarm answers not yet sent; no Delete). Sync now, the app's sync runs and the background job also send it, so what was left when tracking stopped offline (a check-out with no signal) no longer waits for the next check-in; one sender shared with the tracking service (`TrackingUploader`), safe to run together (the server ignores repeats). Battery level (0–100, read each tick) sent with every ping (`battery_plus`; `dbus` pinned to 0.8 in `dependency_overrides`: its Linux part clashed with connectivity_plus's; Linux isn't a target) (8 tests)
- [x] SO Home open alerts: each of the SO's own open alerts from `GET /tracking/alerts/mine?status=open`, with I'm working / Acknowledge (18/12; replaced the phone-kept zone-exit buzzer and its sheet). Not yet seen on the phone
- [x] Field tracking card and battery seen on the phone (15/12)

## 5. Manager and admin screens
- [x] Management Home (`dashboard.management`): emerald hero with the month's secondary sales and target meter; month and zone filters; today vs yesterday; primary / secondary / collection with ▲/▼ against the comparison period; target % (taps to Targets); field card; approvals; sales by day (tap a bar); top SOs, needs attention, top zones, best sellers / slow movers; works offline from the last load (tests incl. a small-phone render)
- [x] Management Home checked on the phone (Rakibul; Farhana for zone chips): figures match the drill-down and Arif's Targets; fixed "1 invoices"
- [x] Approvals (`users.approve` + `users.view`; More → Approvals with a red count, and the Management Home approvals row): pending users with role, phone, employee code, reports to, added by and when; Approve (confirm) and Reject (reason required); someone else deciding first or a role at/above mine handled; count and dashboard refresh after each decision (tests)
- [x] Approvals opens for Admins only (Farhana; RMM and ASM correctly don't see it); empty state checked
- [x] Approvals: Approve / Reject on the phone. Reject 14/12 ("App Test Person"). Approve 11:26 pm 14/12: Rakibul sent "App Test Approve" (01799123458, SO under him); Farhana's More showed "Approvals, 1 waiting"; Approve → confirm → "App Test Approve approved", empty state; Users shows them Active, created and approved times on their page. Leftover: they stay an active SO (the app has no deactivate; ask the backend team to remove before launch)
- [x] Drill-down (`reports.view`; Reports tab, and the Management Home month cards and Today card): zone › distributor › SO › the SO's invoices (or primary sales / collections), metric switch and period (today, this month, last month, custom up to 366 days) kept as you go deeper, tappable breadcrumb, back steps up a level, total and % of total per row, uncredited row not tappable, invoices open their detail, ledger entries their details (tests incl. the full tap path against a fake server)
- [x] Drill-down checked on the phone (Rakibul): zone › distributor › SO › invoices › invoice detail, totals add up at every level
- [x] Field Activity (`tracking.view`, Field tab; the Management Home field card opens it on open alerts): team alerts newest first, Open / Today / 7 days / 30 days / type filters, SO, type, zone, started, how long, Open / Resolved, escalation level; re-read every minute and on return to the app; load more
- [x] Alert detail: Call SO, location on an OpenStreetMap map (credit shown) with Open in Google Maps, escalation timeline (start, each manager buzzed or told and when they answered, the SO's answer, resolved by whom / automatically, note), Acknowledge with an optional note for `tracking.respond` (tests)
- [x] Field Activity checked on the phone (Rakibul): 9 alerts in 30 days, detail with map and timeline
- [x] Field Activity: Acknowledge on the phone: Rakibul 12/12, 6:14 pm, Shakil's zone-exit alert (open 3h 56m, level 3) with a note; the screen shows Resolved, the timeline ends "Resolved by Rakibul Islam" with the note, and the server has it resolved
- [x] Manager buzzer seen on the phone (Rakibul 13/12 9:48, a real escalation): alarm screen with Acknowledge / Open the alert; Acknowledge resolved it on the server. With the screen off the launch stayed behind the lock (fixed in f098f6d, not yet seen)
- [x] Manager buzzer screen now has what field-tracking.md asks for: "Not moving for 25m" (or outside their area / no signal), a map pin when the alert has a location, and **Call {SO}** next to Acknowledge and Open the alert. Shown to managers with `tracking.view`; it loads the alert, since the push carries none of this (tests). Not yet seen on the phone
- [x] Add a person (`users.create`: Farhana, Mahmudul and Rakibul all have it): Users → Add. Name, mobile (the sign-in, same 11-digit rule and `+880` paste fix), role (only roles below mine; picked when there's one, so an ASM gets SO), reports to (active people in scope above that role; me by default; search past 8), temporary password made for them (two groups like `Kq7m-Tx4p`, no look-alike letters; Make a new one), optional email and employee code. Admin: active at once ("Add"); anyone else: "Send for approval", pending, Approvals count refreshed. After saving, the mobile and password shown once with Copy and Share. `PHONE_TAKEN`, email or code taken, `INVALID_MANAGER`, `ROLE_LEVEL_NOT_ALLOWED` shown on their field; Back asks before discarding (7 tests incl. 1.4×). Form seen on the phone 14/12 (Rakibul): SO picked, Rakibul as manager, a password made, "Send for approval"; Back on the untouched form asked "Discard?" (fixed `7752f49`: only typing or a hand pick counts). Saved 14/12 as Rakibul: "App Test Person" (01799123456) sent for approval, password shown once, Users showed Pending 1; then as Farhana, Approvals listed them and Reject with a reason worked ("App Test Person rejected"). "Copy password" wrapped on two lines, now "Copy"
- [x] **Admin work list** (14/12, all done): the phone is signed in as Farhana (Admin). Remaining mobile work, all Admin-only, in this order:
  1. Territory: ~~Assign SO to a distributor / end an assignment~~ and ~~posting SOs to an area~~ and ~~zones and areas (add, rename, move, merge; `zones.manage`)~~ (all built 14/12, not yet seen on the phone)
  2. ~~Roles: edit a role's permissions (`roles.manage`, docs/api/users-roles.md)~~ (built 14/12, not yet seen on the phone)
  3. ~~Products: create and edit (`products.manage`, docs/api/products.md)~~ (built 14/12)
  All five seen on the phone and saved for real 14/12 10:05–10:52 pm as Farhana (the user says all demo data is dummy: test saves need no OK, but clean up after):
  - Area posting: Shakil posted to Mohammadpur (count 1 → 2 SOs), then ended (→ 1)
  - Zones: added "App Test Zone" (ATZ-01) with "App Test Area"; area moved to Chattogram and back; area deactivated and reactivated (Move hidden while inactive); App Test Zone merged into Chattogram (Chattogram 3 areas, test zone inactive); test zone reactivated and deactivated again; deactivating Dhaka refused with "Dhaka still has active distributors…". **Left over (no delete in the API):** inactive zone "App Test Zone" and inactive area "App Test Area" under Chattogram
  - Role permissions: SO + Send announcements (13 → 14, confirm listed it and the 150 people), then removed (→ 13)
  - New product: "App Test Product" (Personal Care, pcs, MRP ৳ 99.00): 17 products; then made inactive (confirm said SOs can no longer pick it): back to 16, listed under See inactive products. **Left over:** that inactive product
  - Form check on the phone: "Enter the MRP." stopped a save when a value landed in the TP field
  Then the user-side checks below, and a client build when the user asks (it needs `d8ba453` and everything after it)
- [x] Assign an SO to a distributor / end an assignment (`assignments.manage`, docs/api/territory.md "SO assignments"): distributor detail → **Assign SO** (active distributors only) opens a shared Assign screen: the SO (active SOs in scope from `/users?roleId=<SO system role, level 10>&status=active`, searched on the server; those already there listed but not pickable), starts on (today by default, never later), asks before saving, `ALREADY_ASSIGNED` / `NOT_A_SALES_OFFICER` on the SO, inactive (`CONFLICT`) and `NOT_FOUND` explained. Each SO's ⋮ → **End assignment** (confirm: stops counting today, history kept) → `DELETE`. Detail re-read after each (6 tests incl. 1.4× on a 360 dp phone). Seen on the phone 14/12 9:43 pm (Farhana, nothing saved): Lake View Traders shows Arif's ⋮ and Assign SO; the picker lists the 3 active SOs from the server (Arif "Serves it now"); the confirm for Shakil read right; Check again, Back. Real saves 14/12 10:05 pm (user OK'd, undone): Shakil assigned to Lake View Traders from 14/12 ("SO assigned…", listed since 14/12), then ended ("no longer serves", back to Arif only); a second cycle at 10:20 pm after the fix below. Fixed: the page jumped to the top while it reloaded after a change. Note: both histories leave a one-day Shakil row on 14/12 for Lake View Traders, so a primary sale or collection dated 14/12 for it may ask whose target (`SO_REQUIRED`)
- [x] Post an SO to an area / end a posting (`assignments.manage`, docs/api/territory.md "Area boundary and SO postings"): area detail → **Post SO** (area and zone active; not from an offline copy) with the same Assign screen ("Posted here now" for those already there; `ALREADY_ASSIGNED` on the SO); each SO's ⋮ → **End posting** (confirm: no zone-exit alert for leaving it from today, history kept); the SO list and the zone's counts re-read after each (3 tests). Seen on the phone 14/12 (Farhana, nothing saved): Mohammadpur shows Arif with ⋮, Post SO and the header ⋮
- [x] Zones and areas editing (`zones.manage`, docs/api/territory.md "Zones and areas"; only on a live list, not an offline copy): Zones & Areas header **+** adds a zone (name, optional code); each zone's ⋮: Rename (name and code; nothing sent when unchanged), Add an area, Merge into another zone (pick an active zone, confirm that everything moves and the zone is deactivated; a same-name area clash named), Deactivate (refused while it has active distributors, explained) / Reactivate. Area screen ⋮: Rename, Move to another zone (confirm: distributors move, boundary and postings stay; a name clash in the target explained), Deactivate (refused with distributors or SOs posted) / Reactivate (refused while the zone is inactive). Taken names and codes shown on the field; the list re-read after each (9 tests incl. 1.4×). Boundary drawing not built (docs ask only add / rename / move / merge). Seen on the phone 14/12 (Farhana, nothing saved): + in the header, Dhaka's ⋮ with all four actions, the Rename sheet above the keyboard with DHK filled in. Real save 14/12 10:07 pm (user OK'd): Mohammadpur → "Mohammadpur Test" ("Area saved", boundary and Arif's posting kept) → back to Mohammadpur
- [x] Roles: edit a role's permissions (`roles.manage`, `PUT /roles/:id/permissions`): **Edit permissions** on a role below mine (live copy only) opens a checklist grouped as the catalog groups them, counts per group; I can tick only permissions I hold, untick anything (a held one that isn't mine says it can't be given back); the button shows "Save · +1 −1"; confirm lists what's added and removed and how many people get it; `PERMISSION_NOT_GRANTABLE` marks the refused codes, `ROLE_LEVEL_NOT_ALLOWED` / `VALIDATION_ERROR` explained; Back asks before discarding (5 tests incl. 1.4×). Role name / level / description, new roles and delete not built (the docs ask only for the checklist). Seen on the phone 14/12 (Farhana, nothing saved): SO's checklist from the live catalog; a tick showed "Save · +1"; Back asked and Discard left it at 13 permissions
- [x] Products: create and edit (`products.manage`, docs/api/products.md): Products header **+** and a tap on a product open the product form (fresh from `GET /products/:id`): category (the phone's active categories), name, brand, SKU, unit, MRP, TP / DP % overrides (blank = the global %, shown from `/settings/pricing`), Active when editing; the server's current TP / DP / invoice price shown; only changed fields sent (`null` clears brand, SKU, overrides); asks before a price or status change; taken name / SKU, inactive category on their field; Back asks before discarding; the offline catalog refreshed after saving. **See inactive products** (from the server, since the catalog drops them) opens them to reactivate (8 tests incl. 1.4×). Categories admin, bulk status and Excel import not built (web). Seen on the phone 14/12 (Farhana, nothing saved): + in the header, a product's form filled from the server with the global 20 % / 16 % shown. Fixed after: the Active switch's thumb was invisible (emerald on emerald), the price line wrapped mid-figure (now three lines), and grey sample hints in an empty Brand / SKU read like values. Real save 14/12 10:10 pm (user OK'd): Oporajita Acne Defence Essential Oil's brand → "Oporajita Test" (the price list showed it at once) → back to Oporajita. Added after: "{product} saved" message
- [x] My team: Users → My team (above SO level) opens my own details; a person's details now list their direct reports (`/users?reportsTo=`, any status, pending marked) under Team, each opening their details, so a manager walks down the tree (test). Seen on the phone 14/12 (Rakibul): My team → his details, Team: Arif and Shakil (2 people); the Call button on your own details is gone (`7752f49`)
- [x] Field Activity live updates over Socket.IO: not needed. notifications.md and tracking.md say the socket is for the web; the app uses FCM and re-reads on return

## 6. Notifications
- [x] FCM token registration, `DELETE /devices` on logout (12/12: Rakibul's phone registered with the server; a test push from the Firebase console showed up on the phone)
- [x] Server side of push works (13/12: Shakil's zone-exit buzzer and the alert-resolved push reached the phone). Earlier note: unconfirmed that the API sends through FCM with credentials for `velora-elegance` (tokens only work with that project's service account). No server push seen on the phone yet; ask the server team, or watch for one on the next work day (field alert, missed check-out request)
- [x] Notifications screen: inbox with All / Unread, unread dot and white rows, tap marks read and opens Targets (at the notification's month) / Approvals / alert detail by type and permission, otherwise the full text in a sheet; Mark all read; Load more; bell dot on both Homes from `unread-count`, re-read on resume and on return (checked on the phone with Arif's inbox)
- [x] Announcements: list (received and sent, newest first), detail with line breaks kept (sender sees who it went to), opened from More and from `announcement` notifications; a removed one says so (checked on the phone with Arif's)
- [x] New announcement (`announcements.send`): title and message with limits, Everyone or roles (with `users.view`) and/or zones, confirm before sending, `NO_RECIPIENTS` keeps the form (tests only: Arif can't send)
- [x] Announcements as Farhana: Sent tags, "To: SO, ASM, RMM", form with roles and zones from the server (Rakibul and Mahmudul can't send)
- [x] Announcements: real send as Farhana on 11/12 ("Test – please ignore", Chattogram only): shows as Sent, "To: Everyone in Chattogram"; Arif (Dhaka) didn't get it. Keyboard now closes so the "Sent to …" message shows
- [x] Announcements: Imran (Chattogram) has "Test - please ignore" from Farhana (13/12)
- [x] User detail (`GET /users/:id`; photo, Edit and Tracking settings added 18/12): opened from `user_approved` / `super_admin_created` and from a team member's month (Details); Call and Attendance shortcuts. Seen on the phone as Farhana (Shakil); the notification route is tested in code (Farhana has no such notification)
- [x] Users list (More > Users, `GET /users` + `/users/stats`): search, status chips with counts (opens on Active), pages of 50, offline copy, Approvals link when people are waiting. Seen on the phone 12/12: Farhana 12 active of 305 (the rest are old inactive test accounts), search "shakil" finds him and opens his details; Rakibul sees only Arif, himself and Shakil
- [x] Distributors (More, `distributors.manage` / `reports.view`): list with search, Active/Inactive/All chips and counts, pages of 50, offline copy; detail with contact and Call, this month's totals and the SOs serving it. Seen on the phone 12/12 as Rakibul: his 3 distributors; Lake View Traders shows December totals and Arif
- [x] Products (More, `products.view`): price list from the offline catalog, category chips, search by name, brand or SKU; MRP shown only when it differs from the selling price. Seen on the phone as Rakibul: 16 products
- [x] Roles (More, `roles.manage`), read-only: every role highest level first, System tag, level and user count, description; a role opens its permissions grouped as `/permissions` groups them, "INVOICES · 1 OF 2", held ticked, others greyed; codes the catalog doesn't know listed under Other; offline copy
- [x] Zones & Areas (More, `zones.manage`), read-only: `/zones?includeInactive=true`, search zones and areas, Active / Inactive / All chips with counts, a zone opens to its areas (code, area and distributor counts; per area SOs posted and boundary drawn or not). An area opens its boundary on a map (Google Maps with the key, else OpenStreetMap) and, with `assignments.manage`, the SOs posted to it (`/areas/:id/sales-officers`); offline copy
- [x] Settings (More, `tracking.settings` / `pricing.manage` / `settings.manage`); pricing and field tracking editable since 18/12 (D-075), the rest read-only: field tracking, pricing (TP/DP % below MRP, which price invoices use), attendance rules, this year's work calendar with holidays, payroll (day rate, salary split), security (Super Admin); each group only with its read permission, fails on its own with Try again; offline copy (19 tests for the three screens incl. 1.4× on a 360 dp phone)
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
- [x] Client check build 13/12 11:12 pm: `C:/Users/niloy/velora-release/Velora-1.0.0-2026-12-13.apk` (release, `APP_ENV=staging`, demo server, upload key SHA-1 `04:66:47…C0:53`, 1.0.0 (1), code `9a06bc9`, 73.5 MB). Not installed on the test phone (it has the debug build)
- [x] Client check build 15/12 9:59 am: `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-15.apk` (release, `APP_ENV=staging`, same upload key SHA-1 `04:66:47…C0:53`, 1.0.0 (2), code `c867117`, 74.5 MB). Adds since 13/12: two-factor code entry, every Admin action (SO postings, zones and areas, role permissions, products), invoice search on the server, payslip PDF, Home's field-alert card kept up to date, two-factor Turn On fix. Not installed on the test phone (debug build there)
- [x] Client check build 16/12 10:04 am: `C:/Users/niloy/velora-release/Velora-1.0.0-client-check-2026-12-16.apk` (release, `APP_ENV=staging`, same upload key SHA-1 `04:66:47…C0:53`, 1.0.0 (3), code `ce9b7f9`, 74.6 MB; checked: versionCode 3, the buzzer sound inside, no media or storage permissions). Adds since 15/12: payslip PDF opens in the phone's PDF viewer, Velora's own buzzer sound (new channel `field_alarm_v2`), the alarm and buzzer ring on silent and vibrate too, tracking settings changes reach a running tracking service at once. Installs over the 15/12 one. Not installed on the test phone (debug build there). The next one needs 1.0.0+4
- [ ] Play Store listing (needs the Play Console account), turn on Play App Signing on the first upload; `APP_ENV=production` for the store build
- [ ] Transistor licence (client approval needed)
- [ ] iOS build (needs a Mac and Apple Developer account)
