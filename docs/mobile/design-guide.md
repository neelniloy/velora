# Velora Mobile App: Design Guide

> For the mobile developer. This guide covers how the app should **look and behave**. How it **works** (endpoints, offline sync, tracking, push) is in the other mobile guides and the API docs.
>
> The web app is already built and in use. The phone app must look like the **same product**: same brand, colours, type, icons, words and formats. It should not copy the web layout, though. Managers use the web on big screens. The phone is mostly used by Sales Officers (SOs) outdoors, one-handed, on mid-range Android phones with patchy internet. **Design for that person first.**
>
> Where this guide says **must**, it is a project rule. Where it says **recommended**, use your judgment, but keep the result consistent across the app.

---

## 1. Principles

1. **One product, two screens.** Someone who uses both the web and the app should feel at home in both: same colours, words, status names, number formats and icons.
2. **Field first.** The main user is an SO standing in a shop. Big touch targets, the main action within thumb reach, readable in sunlight, few steps to finish an invoice.
3. **Offline is normal, not an error.** Saved-but-not-synced is a calm, everyday state. Show it clearly, but never as a failure.
4. **Calm and premium.** The client is a beauty products distributor. The brand is deep emerald with a touch of champagne gold on warm ivory. Use plenty of white space, flat cards and very little decoration. Colour carries meaning (status), not decoration.
5. **Show what the server says.** Every total, percentage and achievement comes from the API. The app formats it; it never calculates it (the only exception is the estimated total of an unsynced invoice, labelled as such).
6. **Hide what the user can't do.** Menus, tabs and buttons appear only when the user has the matching permission. Don't show greyed-out or locked items.

---

## 2. Brand

| | |
|---|---|
| Product name | **Velora** (one word, capital V) |
| Logo | The Velora wordmark (PNG, sent with this guide). Use it on the splash screen, login screen and drawer header. Don't recolour, stretch or add effects to it |
| App icon | The Velora mark on an emerald `#064E3B` background. Ask us for the source files at the sizes you need |
| Splash | Emerald `#064E3B` background, white or light wordmark centred, nothing else |
| Language | **English only.** There is no translation or Bangla UI, now or planned |

### Brand colours (from the client)

| Name | Hex | Role |
|---|---|---|
| **Emerald** | `#064E3B` | Primary: main buttons, active tab, links, focus, selected states |
| **Champagne Gold** | `#C9A45C` | Accent only: small highlights, calendar marks, a featured figure. **Never** use it for text or icons on a light background (contrast is too low, 2.3:1) |
| **Warm Ivory** | `#F7F4EC` | Background family. Screens use it lightened to `#FCFBF8` (the full ivory looks too dark) |
| **Deep Charcoal** | `#202B26` | Text: headings, values |
| **Soft Sage** | `#DDE8DF` | Supporting tints: selected rows, icon tiles, chips |

---

## 3. Colour tokens

Set these up once as named constants (a theme file) and use **only** the names in your screens. Never write a raw hex in a screen. If you need a new colour, add a token. These match the web's tokens, so the two stay in sync.

### Surfaces

| Token | Hex | Use |
|---|---|---|
| `bg` | `#FCFBF8` | Screen background |
| `surface` | `#FFFFFF` | Cards, sheets, dialogs, inputs, the bottom tab bar |
| `surfaceSubtle` | `#F6F9F7` | Grey boxes inside a card (totals, summaries) |
| `muted` | `#E4ECE7` | Pressed and selected fills, progress tracks, read-only inputs |
| `thumb` | `#E8EFE9` | Round icon thumbnails in lists |

### Text (strongest first)

| Token | Hex | Use |
|---|---|---|
| `fg` | `#202B26` | Screen titles, headings, values, selected items |
| `text` | `#323D38` | List row text, menu items, body text in cards |
| `textLabel` | `#404B45` | Form labels |
| `textSecondary` | `#515C56` | Intros under titles, list headers, nav labels |
| `textTertiary` | `#606B65` | Dialog intros, keys in a summary |
| `mutedFg` | `#808984` | Timestamps, sub-lines, captions |
| `placeholder` | `#A7AEA9` | Input placeholders only |

### Borders

| Token | Hex | Use |
|---|---|---|
| `border` | `#E2E8E4` | Cards, list dividers |
| `borderStrong` | `#D3DCD6` | Inputs and controls |
| `borderFocus` | `#064E3B` | A focused input |

### Primary and secondary

| Token | Hex | Use |
|---|---|---|
| `primary` | `#064E3B` | Primary button fill, active tab icon and label, links, switches on, checkbox checked |
| `primaryPressed` | `#0A6049` | Primary button while pressed |
| `onPrimary` | `#FFFFFF` | Text and icons on primary |
| `primarySubtle` | `#DDE8DF` | Selected item background (with `primary` text) |
| `secondary` | `#C9A45C` | Gold accents (decorative only) |
| `secondaryStrong` | `#8A6A2C` | Gold where it must be read: gold text or icons on light |
| `secondarySubtle` | `#F6EFDF` | Gold tint behind a gold icon |

### Status (text or icon colour on its pale tint)

| Token | Colour | Tint | Means |
|---|---|---|---|
| `success` | `#16A34A` | `#ECFBF1` | Done, paid, synced, active, checked in, on target |
| `warning` | `#F97316` | `#FFF4E9` | Pending, needs attention soon, partly done, inactive |
| `danger` | `#DC2626` | `#FDEEEE` | Failed, cancelled, rejected, alert, off target |
| `neutral` | `#808984` (dot `#BAC1BC`) | `#E4ECE7` | Draft, unknown, not counted |
| `info` | `#2563EB` | `#EAF0FD` | Leave, informational |
| `alert` | `#EF4444` | | Unread dots, badge counts |

**Colour is never the only signal.** A status always has a word with it ("Synced", "Failed") and a progress bar always has its number beside it.

### Icon tile accents (for KPI cards only)

Small tinted squares behind an icon on headline figure cards. Pick one per metric and keep it the same everywhere that metric appears.

| Accent | Icon | Tint |
|---|---|---|
| green | `#064E3B` | `#DDE8DF` |
| yellow (gold) | `#8A6A2C` | `#F6EFDF` |
| blue | `#2563EB` | `#EAF0FD` |
| teal | `#0EA5B7` | `#E7F6F8` |
| violet | `#8B5CF6` | `#F3EFFE` |
| orange | `#F97316` | `#FFF1E7` |
| pink | `#EC4899` | `#FDEDF5` |
| red | `#EF4444` | `#FDEEEE` |

### Overlays and dark surfaces

| Token | Value | Use |
|---|---|---|
| `backdrop` | `rgba(32, 43, 38, 0.35)` | Behind bottom sheets and dialogs |
| `toast` | `rgba(20, 32, 27, 0.97)` | Toast / snackbar background (white text) |
| `toastSuccess` / `toastError` | `#34C759` / `#FF453A` | The toast's check or alert icon (on the dark toast only) |
| `tooltip` | `#14201B` | Chart tooltips |
| `chartBar` / `chartBarPressed` / `chartActive` / `chartGrid` | `#D8E3DC` / `#B9CCC0` / `#064E3B` / `#EBF0EC` | Chart bars, a pressed bar, the selected bar, grid lines |
| `figureCents` | `#A1A8A3` | The paisa after a big figure's point |
| `up` / `down` | `#16A34A` / `#DC2626` | ▲ / ▼ change pills |
| `heroGradient` | `#02231B → #064E3B → #13664D → #4F8A6E → #A9C7B2 → #DDE8DF → #FCFBF8` (top to bottom) | Optional: the top of the Management Home, fading into the page. Text on its dark part is white |

**Dark mode:** not in V1. Use the light theme only, and lock the app to it (don't follow the system dark setting).

---

## 4. Typography

**Font: Poppins** (Google Fonts, free). Bundle weights 400, 500 and 600 (300 and 700 are optional). The ৳ sign isn't in Poppins: add **Hind Siliguri** 400/500 as a fallback font so ৳ draws properly, or check that the system fallback draws it cleanly on Android and iOS.

Mobile scale (the web scale moved up slightly for phone reading distance; respect the user's system font-size setting):

| Style | Size / line height | Weight | Letter spacing | Use |
|---|---|---|---|---|
| `display` | 28 / 34 | 600 | −0.02em | Home greeting, a hero figure |
| `title` | 22 / 28 | 500 | −0.02em | Screen title (large title style) |
| `headline` | 18 / 24 | 500 | −0.01em | Sheet and dialog titles, section titles |
| `cardTitle` | 16 / 22 | 500 | 0 | Card titles, list item primary line in a detail view |
| `body` | 15 / 22 | 400 | 0 | Default text, list rows |
| `bodyStrong` | 15 / 22 | 500 | 0 | Emphasised values, selected items |
| `label` | 13 / 18 | 500 | 0 | Form labels, button text on small buttons |
| `caption` | 13 / 18 | 400 | 0 | Sub-lines, timestamps (`mutedFg`) |
| `overline` | 11 / 14 | 500, UPPERCASE | +0.06em | Section legends in forms, small group headers (`mutedFg`) |
| `figureL` | 32 / 38 | 600 | −0.02em | Headline money or count on a card |
| `figureM` | 24 / 30 | 600 | −0.02em | KPI values |
| Button | 15 / 20 | 500 | 0 | All buttons |

Rules:
- **Numbers use tabular figures** (`fontVariant: ['tabular-nums']` / `FontFeature.tabularFigures()`) wherever they line up: amounts, quantities, lists.
- **Big money:** show the paisa after the point in a lighter grey (`#A1A8A3`), e.g. **৳ 1,842**`.56`. Same as the web dashboard.
- **Title Case** for screen titles, tab labels and buttons ("New Invoice", "Check In"). Sentence case for everything else.
- Don't go below 11 px, and use 11 px only for `overline`.

---

## 5. Icons

- **Lucide** icons only (https://lucide.dev). Packages: `lucide-react-native` (React Native) or `lucide_icons` / `flutter_lucide` (Flutter). The web uses the same set.
- **Line icons, stroke width 1.75, never filled.** Don't mix in Material or SF Symbols, and don't draw your own.
- Sizes: **24** in the tab bar and top app bar, **20** in list rows and buttons, **16** inline with text.
- Colour follows the text it sits with. In the tab bar: `primary` when active, `mutedFg` when not.
- Use the same icon for the same thing everywhere. Suggested set:

| Thing | Lucide icon |
|---|---|
| Home | `house` |
| New invoice | `plus` (in a button), `file-plus` |
| Invoices | `receipt` |
| Outlets | `store` |
| Products | `package` |
| Targets | `target` |
| Primary sales | `truck` |
| Collections | `wallet` |
| Reports / drill-down | `chart-column` |
| Field activity | `map-pin` |
| Attendance / check in | `clock` / `camera` (selfie) |
| Notifications | `bell` |
| Announcements | `megaphone` |
| Payslips | `banknote` |
| Users | `users` |
| Zones and areas | `map` |
| Distributors | `building-2` |
| Settings | `settings` |
| Sync ok / pending / failed | `cloud-check` / `cloud-upload` / `cloud-alert` |
| Offline | `cloud-off` |
| GPS off | `map-pin-off` |
| Alarm / buzzer | `siren` |
| Call | `phone` |
| More menu | `ellipsis-vertical` |
| Back | `chevron-left` (iOS) / `arrow-left` (Android) |

---

## 6. Spacing, shape, depth and touch

### Spacing
A **4-point grid**. Use these steps only: `4, 8, 12, 16, 20, 24, 32, 48`.
- Screen side padding: **16**.
- Gap between cards and sections: **16**. Inside a card: **16** padding, **12** between items.
- List rows: **16** horizontal, **12** vertical padding.

### Corner radius
| Element | Radius |
|---|---|
| Small chips inside cards, icon tiles | 8 |
| Buttons, inputs | 10 |
| Cards, list groups | 12 |
| Bottom sheets (top corners), dialogs | 16 |
| Dashboard panels (Management Home only) | 20 |
| Pills, badges, avatars, FAB | fully round |

### Depth
- **Cards are flat:** white, 1 px `border`, **no shadow**. Same as the web.
- Only floating things get a shadow: bottom sheets, dialogs, menus, the toast, the FAB, a sticky bottom action bar. Use a soft shadow (y 8–12, blur 24–32, black at 8–18 %).
- Use Android elevation sparingly, for the same floating things only.

### Touch targets
- **At least 48 × 48** for anything tappable (44 is the absolute minimum on iOS). A small icon gets padding to reach it.
- Primary buttons **52** high. Secondary buttons **44**. Inputs **52** high.
- Keep the main action of each screen in the **bottom third** (sticky bottom bar or FAB), where a thumb reaches.
- At least 8 between two separate tap targets.

---

## 7. Navigation

The app shows only what the user's **permissions** allow (from `GET /auth/me`). Never decide by role name. There are two shapes of user, so there are two home screens, but one app.

### Recommended structure

**Bottom tab bar** (max 5 tabs), built from permissions in this priority order, taking the first four that apply plus **More**:

| Tab | Shown when | Notes |
|---|---|---|
| Home | always | SO Home (`dashboard.so`) or Management Home (`dashboard.management`) |
| Invoices | `invoices.view` | List; the **New Invoice** button lives here and on Home |
| Outlets | `outlets.view` | |
| Reports | `reports.view` | Drill-down and reports |
| Field | `tracking.view` | Field activity and alerts |
| Attendance | always (everyone checks in) | |
| More | always | Everything else as a list |

- Typical SO: **Home · Invoices · Outlets · Attendance · More**.
- Typical manager: **Home · Reports · Field · Invoices · More**.
- **More** is a grouped list (icon + label + chevron): Targets, Primary Sales, Collections, Payslips, Announcements, then an "Admin" group (Users & Approvals, Roles, Zones & Areas, Distributors, Products, Settings), then Profile, Change Password, Two-factor, Log Out (in red, last).
- Notifications: a **bell in the top app bar** on Home (red dot or count when unread), not a tab.
- Tab bar: white, 1 px top `border`, icons 24, labels 11–12 medium. Active = `primary`; inactive = `mutedFg`. Badge counts in `alert` red.

### Top app bar
- Home: the greeting or the Velora wordmark on the left; bell (and sync chip on SO Home) on the right.
- Other root tabs: large title (`title` style) that collapses on scroll.
- Pushed screens: back arrow, standard title (`headline`), at most two icon actions on the right; more go in a `⋮` menu.
- Background `bg` or `surface`, no shadow; a 1 px `border` appears under it once content scrolls.

### Patterns
- **Detail views** push a new screen.
- **Short choices and quick forms** (filters, pick a distributor, mark leave, confirm) use a **bottom sheet**.
- **Destructive confirmations** use a dialog that names the thing ("Delete this draft invoice? This can't be undone.").
- Android back button and iOS swipe-back must always work and never lose typed data without asking.

---

## 8. Components

Build these once as shared components and reuse them everywhere. Names match the web, so we can talk about them the same way.

### Button
| Variant | Look | Use |
|---|---|---|
| `primary` | Emerald fill, white text | The one main action on a screen ("Save Invoice", "Check In") |
| `outline` | White fill, `borderStrong` border, `fg` text | Secondary actions ("Cancel", "Export") |
| `ghost` | No fill or border, `fg` text | Low-emphasis actions in a row |
| `destructive` | Pale red fill `#FDEEEE`, red `#DC2626` text | Delete, cancel invoice, log out |
| `link` | `primary` text only | Inline actions ("View all", "Change dates") |

- Heights: `lg` 52 (main action, full width), `md` 44, `sm` 36 (inside cards and chips, still with a 48 touch area).
- Icon in a labelled button goes **after** the text ("New Invoice +"), the same as the web. An icon-only button needs an accessibility label.
- Pressed: `primaryPressed` for primary, `muted` fill for the others. Disabled: 40 % opacity, not tappable.
- Loading: keep the width, show a small spinner in place of the label, disable it. **Never allow a double submit.**
- Only **one** primary button per screen.

### FAB (optional)
A round emerald 56 px button with a white `plus` for **New Invoice** on the SO's Invoices tab. If you use a sticky bottom bar instead, don't use both.

### Card
White, 12 radius, 1 px `border`, 16 padding, no shadow. Optional header: `overline` eyebrow, `cardTitle`, `caption` description, and a `link` action on the right ("View all").

### KPI card (StatCard)
- Icon tile (32 px, 8 radius, accent tint, 18 px icon) top left; label in `caption`/`textSecondary`; value in `figureM`.
- Optional change pill: ▲ green or ▼ red with the % on a matching tint ("▲ 12.4%"), plus what it's compared to in `caption` ("vs last month").
- Optional hint line under the value ("of 19 people").
- Tappable cards show a small `chevron-right` or `arrow-up-right` and open the drill-down.
- Grid: **2 per row** on phones, all the same height. An odd last card spans the full row (never leave a half-empty row).

### List row
- Leading: avatar (initials), round icon thumbnail or none.
- Middle: primary line (`body`, `text`) over a sub-line (`caption`, `mutedFg`). Long text: 1 line with ellipsis (2 for product names).
- Trailing: amount (`bodyStrong`, tabular, right-aligned) and/or a status badge, then a chevron if it opens something.
- 1 px `border` dividers inset from the leading edge. Min height 64 with a sub-line, 52 without.
- Swipe actions are optional; every swipe action must also be reachable from the detail screen.

### Badge (status pill)
Fully round, 6 px dot + label, 12–13 px medium, status colour text on its tint. Variants `success`, `warning`, `danger`, `neutral`, `info`. Use the **same wording as the web** (section 12).

### Chip
For filters and quick toggles: 32–36 high, fully round. Off = white with `borderStrong` border, `text` label. On = `fg` fill with white text (the web's style), or `primarySubtle` fill with `primary` text. Pick one and use it everywhere. An optional count sits in grey after the label.

### Inputs
- 52 high, 10 radius, white, 1 px `borderStrong`. Label **above** the field (`label` style, `textLabel`); never placeholder-only labels.
- Focus: `primary` border plus a soft 3 px emerald ring (`rgba(6,78,59,0.12)`).
- Error: red border, red message under the field with a small `circle-alert` icon. Show errors only after the user has touched the field or tried to submit.
- Read-only: `muted` fill.
- Suffix or prefix units inside the field behind a thin divider: "৳" on money, "%" on percentages.
- Use the right keyboard: numeric for quantities and money, phone for phone numbers, email for email.
- **Quantity stepper:** a number box with − and + buttons (48 touch area each), digits only. Used on New Invoice.
- **Pickers** (distributor, outlet, product, category): open a searchable bottom sheet list with a lead avatar or icon, title, grey sub-line and a check on the chosen item. Search at the top; "Add new outlet" at the bottom where allowed.
- **Date picker:** the platform picker is fine. Weeks start on Monday, there's a **Today** shortcut, and "today" is Asia/Dhaka.
- **One-time code (2FA):** 6 boxes of 48 px, auto-advance, paste and SMS/autofill fill every box, submits on the last digit.

### Segmented control
2–4 choices on a grey `muted` track; the chosen one is a white raised segment. Use for switches like Value / Units, Today / Month.

### Progress bar
6 px high, fully round, `muted` track. Fill colour by value: **< 50 % `danger`, 50–89 % `warning`, ≥ 90 % `success`**. The number is always beside it ("74.10%").

### Bottom sheet
White, 16 top radius, a grab handle, `headline` title, optional intro in `textTertiary`, content that scrolls alone, and a sticky footer with **Cancel** (outline) and the primary action side by side, primary on the right.

### Dialog
For short confirmations only. 16 radius, title, one or two lines of text, buttons at the bottom right (Cancel, then the action; destructive actions use the `destructive` style).

### Toast / snackbar
Dark pill (`toast` colour), white text, at the **top** of the screen (same as the web), a green check or red alert icon, an optional detail line, auto-hide after 5 s, swipe to dismiss. One at a time; a new one replaces the old. Examples: "Invoice saved", "Invoice synced", "Couldn't sync 1 invoice".

### Empty state
Centred in the list area: a round `muted` icon tile, a short title ("No invoices yet"), and the next step as a button or link ("Create your first invoice").

### Skeleton
Grey `muted` blocks shaped like the content they stand for, with a gentle shimmer (none when the system's reduce motion setting is on). Use them for first loads instead of a full-screen spinner.

### Banner (StatusBanner)
A full-width strip at the top of a screen for where things stand right now: a 44 px tinted icon tile, title, one line under it, and an optional action on the right. Used for: today's attendance ("Checked in at 9:02 am"), offline ("You're offline. Invoices will sync when you're back online."), GPS off, tracking state.

### Charts (Management Home and Reports)
- Bars: thin, rounded tops, light sage `#D8E3DC`; the selected bar is emerald `#064E3B`. Dashed grid lines `#EBF0EC`. Compact axis labels (৳ 25K, ৳ 2.5L, ৳ 1.2Cr).
- Tooltip: dark `#14201B` with white text.
- Donut: green, grey, blue and red parts with thin gaps; the total in the hole.
- Every chart has a list or numbers next to it, so nobody depends on reading the chart alone.
- Animate in once (around 600 ms), not under reduce motion.

### Map
Google Maps (D-056), the same provider as the web: the Maps SDK for Android and iOS through `react-native-maps` (Google provider) or `google_maps_flutter`. Markers are a white-ringed dot in a status colour. An "Open in Google Maps" link opens the Google Maps app or website from coordinates (free, no key).

**API key:** the app needs its own key, restricted to the app (Android package name plus signing SHA-1, iOS bundle ID) and to the Maps SDKs only. The web keys won't work. Send the package name, bundle ID and the debug and release SHA-1s to the project owner, who creates the key in the client's Google Cloud project (`velora-517313`). Never commit the key; it goes in the build config.

---

## 9. Formats (must match the web exactly)

| Value | Format | Example |
|---|---|---|
| Money | ৳, a space, **lakh/crore** grouping, 2 decimals | `৳ 1,25,000.00` |
| Compact money (charts, tight KPIs) | K, L (lakh), Cr (crore), 1 decimal | `৳ 25K`, `৳ 2.5L`, `৳ 1.2Cr` |
| Number | Lakh/crore grouping | `1,25,000` |
| Percent | 2 decimals | `74.10%` |
| Date | `DD/MM/YYYY` | `10/12/2026` |
| Date + time | `DD/MM/YYYY, h:mm am/pm` | `10/12/2026, 11:12 am` |
| Time | 12-hour, lowercase am/pm | `9:02 am` |
| Month | Full month and year | `December 2026` |
| Short date (chips, pickers) | Day and short month | `20 Aug`, `20 Aug, 2026` |
| Duration | Hours and minutes | `8h 58m`, `46m` |
| Relative time (notifications) | Short | `just now`, `5m ago`, `2h ago`, then the date |

- **Every date and time is shown in Asia/Dhaka**, whatever the phone's time zone.
- Money arrives from the API as strings (`"1250.00"`). Format the string for display; don't turn it into a float.
- An empty value shows **"—"**, never a blank.
- Amounts in lists are right-aligned with tabular figures.

---

## 10. Words

Use the business terms **exactly** as below, with this capitalisation. They match the web and the client's own language.

| Use | Not |
|---|---|
| Zone, Area | Region, Territory (except the "Zones & Areas" admin screen) |
| Distributor | Dealer, Supplier |
| Sales Officer (SO) | Salesman, Rep, Agent |
| Outlet | Shop, Store, Retailer |
| Primary sales | Purchases, Stock-in |
| Secondary sales | Retail sales |
| Collection | Payment, Recovery |
| Invoice | Order, Memo, Bill |
| MRP, TP, DP | Spelled out (in UI labels) |
| Check In, Check Out | Clock in, Punch |
| Target | Goal, Quota |

Tone: short, plain and polite. Say what happened and what to do next.
- ✅ "No internet. Your invoice is saved and will sync automatically."
- ❌ "Network error 503. Request failed."
- Error messages come from the API's error **code** (map each code to a friendly sentence), never from showing a raw server message or code.

---

## 11. States every screen needs

| State | Show |
|---|---|
| Loading (first time) | Skeletons matching the layout |
| Refreshing | Pull-to-refresh spinner; keep showing the old data |
| Empty | Empty state with the next step |
| Error | Friendly message from the error code, and a **Retry** button |
| Offline | The last loaded copy, with an "Offline · updated 10:42 am" line at the top. Disable actions that need the network and say why |
| No permission | Shouldn't happen (we hide what you can't use). If it does: "You don't have access to this." |

---

## 12. Status names and colours

Use the same words and colours as the web, so a manager sees the same thing on both.

| Thing | Status → badge |
|---|---|
| Invoice | Active `success` · Cancelled `danger` |
| Invoice (on the phone only) | Saved offline `neutral` · Syncing `warning` · Synced `success` · Failed `danger` |
| User | Active `success` · Pending approval `warning` · Rejected `danger` · Inactive `neutral` |
| Attendance day | Present `success` · Checked in now (live) `success` outlined · Late or partial `warning` · Absent `danger` · Leave `info` · Day off `neutral` |
| Field alert | Open `danger` · Acknowledged `warning` · Resolved `success` |
| Payslip / payment | Paid `success` · Unpaid `warning` |
| Target progress | < 50 % `danger` · 50–89 % `warning` · ≥ 90 % `success` |
| Primary sale / collection | Recorded `success` · Void `neutral` (amount struck through) |

If the API returns a status not in this table, check the API docs for its label and tell us so we add it here.

---

## 13. Key screens

These describe content and hierarchy. The layout inside each is your call, within this guide.

### 13.1 Splash and session restore
Emerald background, wordmark. While restoring the session, a small white spinner under it. No text unless it takes more than 3 s ("Signing you in…").

### 13.2 Login flow
- **Login:** ivory background, wordmark at the top (80 px tall), a white card with "Sign In" (`title`), phone/email and password fields, show/hide password eye, a full-width primary **Sign In** button. Errors in an alert box above the button.
- **Two-factor code:** the 6-box code input, "Use a recovery code instead" link (switches to a plain text field).
- **Change password** (when the account must): two fields, rules listed under them, live ticks as each rule is met.
- **Two-factor setup:** steps 1–2–3 (install an authenticator app → scan the QR code or copy the key → enter the code), then the **10 recovery codes** in a 2-column monospace grid with Copy and Download/Share buttons and a "I've saved these codes" checkbox before Continue. When setup is optional: a "Skip for now" link.

### 13.3 Permissions onboarding (SOs, first run)
One screen per permission, each with an illustration-free icon tile, a one-sentence **why**, and one primary button:
1. Location, **Allow all the time** ("Velora tracks your location only while you're checked in, so your manager can see you're safe and working.")
2. Notifications ("So the alarm can reach you even when the phone is locked.")
3. Camera ("For your check-in selfie.")
4. Battery optimisation off and Autostart on, with **per-brand steps** (Xiaomi, Oppo, Vivo, Samsung, Realme) and an "Open settings" button.

Show a checklist screen at the end with a green tick per item, and let the SO come back to it from More → Settings. If any item is off later, show a `warning` banner on Home that opens it.

### 13.4 SO Home
Top to bottom:
1. **App bar:** greeting ("Good morning, Rahim") and the date; bell on the right.
2. **Status row:** two chips: **sync** ("All synced" success / "3 pending" warning / "1 failed" danger, tap → Outbox) and **tracking** ("Tracking on" success / "GPS off" danger / "Outside working hours" neutral).
3. **Attendance banner:** "You haven't checked in" with a primary **Check In** button, or "Checked in at 9:02 am · 3h 12m" with **Check Out**.
4. **Distributor card:** name and zone; a "Change" link when the SO has more than one.
5. **Today:** invoice count and value, two KPI cards. Tap → today's invoices.
6. **This month:** primary, secondary and collection totals with **three target progress bars** (achieved / target, %).
7. **New Invoice:** full-width primary button, sticky at the bottom of the screen (or a FAB).

### 13.5 New Invoice (the most important screen)
Must be fast, one-handed, and work offline.
1. **Distributor** (only shown when the SO has several) and **Outlet** (searchable picker with "Add new outlet" at the bottom).
2. **Catalogue:** search bar and category chips that scroll sideways, then product rows: name (up to 2 lines), SKU or brand in grey, TP price, and a quantity stepper on the right. A row with quantity > 0 gets a `primarySubtle` background.
3. **Sticky bottom bar:** "5 items · ৳ 12,450.00 (estimated)" on the left, a primary **Review** button on the right.
4. **Review** (bottom sheet or next screen): the order lines (name, quantity stepper, unit price, line total, remove), the estimated total in a summary box, then **Save Invoice**.
5. **After saving:** a success toast and the invoice detail. Offline: "Saved. It will sync when you're back online." with a `Saved offline` badge.

Label the total **"Estimated"** until the server has confirmed it. If the server total differs after sync, show the new total and a short note ("Total updated by the server: a price changed.").

### 13.6 Invoices
List with search, date filter chips (Today, Yesterday, 7 days, This month, Custom) and a status filter. Rows: outlet name over invoice number and time, amount and status on the right. Unsynced invoices show their phone-only badge. Detail: header (outlet, number as a copyable chip, date, status), line items, totals box, and actions (Share PDF; Cancel only for users allowed to).

### 13.7 Outbox (Sync)
Opened from the sync chip. Groups: **Needs attention** (failed, with the reason and Edit / Delete), **Waiting to sync**, **Synced today**. A primary **Sync now** button at the bottom. Offline: the button is disabled with "Waiting for internet".

### 13.8 Outlets
List with search; rows show the name, area and a `map-pin` if it has a location. **Add outlet:** name, owner, phone, address, and **location captured from GPS** (show "Location captured ± 12 m" with a refresh button and a small map preview). Works offline.

### 13.9 Attendance
- **First thing at app start:** the missed check-out popup when `GET /attendance/me/blocking` returns a day (a sheet that can't be dismissed: the date, a time field, a reason box with up to 3 suggestion chips that hide once typing starts, a primary **Submit**; the draft survives closing the app).
- Banner with today's state and the **Check In / Check Out** button; while checked in, **Start break / End break**.
- Late or early check-out days show a `warning` badge and an "Add a reason" link.
- Check In opens the **in-app camera** (front camera, no gallery): a round or 3:4 frame, a capture button, retake / use photo, and the GPS accuracy shown. Then a confirmation toast.
- History below: a month view with a coloured square per day (section 12 colours, with a letter for colour-blind users: P, A, L, …) and a list of days with check-in and check-out times as a time span (`9:02 am ●── 8h 58m ──● 6:00 pm`).

### 13.10 Inactivity / zone-exit alarm (SO)
This must break through everything (see the field-tracking guide for the technical side).
- **Full screen**, `danger` red top half with a large `siren` icon pulsing gently, white text: "Are you still working?" and "You haven't moved for 20 minutes." (zone exit: "You are outside your area.")
- Two big buttons, full width, at least 56 high, in the bottom half: **I'm Working** (primary, emerald) and **Acknowledge** (outline, white).
- Looping alarm sound and vibration until one is tapped.
- Must also work from the lock screen notification's action buttons.

### 13.11 Manager alarm (escalation)
Same full-screen style. Shows the SO's photo or initials, name, "Inactive for 25 minutes", the area, and a small map with the last location. Buttons: **Call SO** (primary, opens the dialler) and **Acknowledge** (outline).

### 13.12 Management Home
1. Optional emerald **hero** at the top (`heroGradient`): greeting, date, and one headline figure (this month's sales) in white `display` with a target meter.
2. **Filters:** period and zone as chips under the hero.
3. **KPI grid** (2 per row): primary, secondary, collection, target %, invoices, outlets visited. Every card opens the drill-down.
4. **Field card:** open alerts, inactive now, signal lost. Tap → Field.
5. **Approvals:** "3 users waiting for approval" row with a count badge (when allowed).
6. Charts: sales by day (bars), top and bottom products (ranked list).

### 13.13 Drill-down (one reusable screen)
- Breadcrumb at the top that scrolls sideways: `All zones › Mohammadpur Belt › ABC Traders`; each crumb is tappable.
- Metric switch (segmented: Secondary / Primary / Collection) and the period, both kept as you go deeper.
- List rows: name, amount, % of total with a small bar, chevron. Sorted by amount, highest first. Tap goes one level deeper; the last level opens the matching invoice list.

### 13.14 Field activity
Filter chips (Open, Today, Type), rows with the SO's name, alert type, duration, and a status badge. Detail: map with the location, the **escalation timeline** (vertical, each step with time and who was notified), and Acknowledge.

### 13.15 Notifications and announcements
- Notifications: unread rows have a red dot and a white background; read rows are plain. Title (`bodyStrong`), body (2 lines max, `caption`), relative time on the right. "Mark all as read" in the app bar. Tapping opens the related screen.
- Announcements: title, sender and date, then the message as plain text with its line breaks kept (never rendered as HTML).

### 13.16 Payslips
List by month (`December 2026`), net pay and a status badge. Detail: a summary box with earnings (basic, allowances, bonuses), deductions (in red with a minus sign), and the **net pay** as a big figure at the bottom. Read-only.

### 13.17 Admin screens (Users, Roles, Zones & Areas, Distributors, Products, Settings)
Same list → detail → form pattern as everything else: a searchable list with filter chips, a detail screen, and a form screen (or a full-height bottom sheet for short forms) with grouped sections under `overline` headers. These are used less often on the phone; consistency matters more than polish here.

---

## 14. Forms

- One column. Group related fields under `overline` section headers ("OUTLET DETAILS").
- Labels above fields; helper text under the field in `caption`.
- The primary action is a full-width button in a **sticky bottom bar**, above the keyboard when it's open.
- Validate on the phone for format (required, phone length), but treat the server's errors as the truth: show each field error from the API's `details` under its field.
- Disable the submit button while saving. On success: go back, show a toast naming the record ("Outlet added · ABC Traders").
- Leaving a form with changes asks first ("Discard changes?").

---

## 15. Motion

Quick and quiet. Nothing bounces except the toast.

| What | How |
|---|---|
| Screen push | Platform default |
| Bottom sheet | Slides up ~250 ms, ease-out |
| Dialog | Fades in and scales from 0.98, 180 ms |
| Menus and small panels | Fade and drop 4 px, 140 ms |
| Toast | Springs in from the top, lifts away |
| Chevrons | Rotate 180° when a section opens, 200 ms |
| Charts, progress | Animate in once on first show, ~600 ms |
| Alarm | Gentle pulse on the siren icon only |

When the system **reduce motion** setting is on, replace movement with plain fades and skip chart animations.

---

## 16. Accessibility

- Text contrast at least **4.5:1** (the tokens already meet it; gold text must use `secondaryStrong`).
- Every icon-only button has an accessibility label ("Notifications, 3 unread").
- Support the system font size up to at least 130 % without text being cut off; let rows grow taller.
- Touch targets 48 × 48.
- Colour is never the only signal: badges have words, progress has numbers, attendance squares have letters.
- Screen readers announce toasts and the result of sync ("Invoice synced").
- The alarm screen is usable with TalkBack/VoiceOver: buttons labelled and reachable first.

---

## 17. Platform notes

- **Android first.** Most SOs use mid-range Android phones (Xiaomi, Samsung, Oppo, Vivo, Realme). Test on a ~6" 720p screen and a large one.
- Respect the safe areas (notch, gesture bar). The bottom tab bar and sticky buttons sit above the gesture area.
- Android: edge-to-edge with a light status bar (dark icons) on `bg` screens and a dark one (white icons) on emerald screens (splash, alarm, hero).
- iOS: follow standard iOS navigation (swipe back, large titles) using this guide's colours, type and icons.
- Portrait only for V1.
- Keep the app light: bundle only the font weights you use; no heavy animation libraries for small effects.

---

## 18. Hand-off checklist

Before each build you send us, check:

- [ ] Only theme tokens in screens, no raw hex or font sizes.
- [ ] Poppins everywhere; ৳ draws correctly.
- [ ] Lucide icons only, stroke 1.75, no filled icons.
- [ ] Money, dates and times match section 9 exactly, all in Asia/Dhaka.
- [ ] Business words match section 10.
- [ ] Every list and dashboard has loading, empty, error and offline states.
- [ ] Nothing is shown that the user lacks the permission for.
- [ ] All touch targets ≥ 48; main actions within thumb reach.
- [ ] Unsynced invoices are clearly marked and their totals say "Estimated".
- [ ] The alarm shows full screen over the lock screen and both buttons work from the notification.
- [ ] Reduce motion and a large system font both look right.

**Questions or a case this guide doesn't cover?** Ask us before inventing a new pattern, and we'll add the answer here so the web and the app stay one product.
