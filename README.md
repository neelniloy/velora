# Velora mobile app

The Velora app for Android and iOS, built in Flutter against the live Velora API. The app is the complete system: every role uses it.

**Read first:** [docs/mobile/overview.md](docs/mobile/overview.md), then [docs/mobile/README.md](docs/mobile/README.md) and [docs/api/README.md](docs/api/README.md) (API conventions, device headers, error codes). Then read [the design guide](docs/mobile/design-guide.md), and the module doc in [docs/api/](docs/api/) for each feature as you build it.

**Before each build, check [docs/api/changelog.md](docs/api/changelog.md).** The `docs/api`, `docs/mobile` and `docs/business-rules.md` files are copies of the server team's guides, downloaded on 2026-12-10. The live versions are at `https://app.<host>/dev-docs` (sign in with an account that has `dev_docs.view`). Re-download them when the changelog moves.

## Run

```sh
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # drift database code
flutter run                                                # Android device or emulator
```

Build-time settings (`--dart-define`):

| Name | Default | |
|---|---|---|
| `API_BASE_URL` | `https://api.200.97.182.142.sslip.io/api/v1` | Live API with demo data until launch. Exact fields are in Swagger at `/api/docs` |
| `SENTRY_DSN` | empty (reporting off) | Our self-hosted GlitchTip DSN |
| `APP_ENV` | `development` | Tags error reports |

Tests: `flutter test`. Static checks: `flutter analyze`.

## Toolchain

Flutter 3.38 and Dart 3.10, with JDK 17. Android `minSdk` is 24. `drift` is pinned below 2.35 because newer versions need a newer Flutter SDK. iOS builds need a Mac or a macOS CI runner.

## Layout

```
lib/
  main.dart            startup: time zones, device headers, DB, Sentry
  app/                 MaterialApp and router (sign-in gate in router.dart)
  core/
    config/env.dart    --dart-define settings
    theme/             design tokens: colours, type, spacing, icons, theme
    format/            Bangladesh formats in Asia/Dhaka (money is never a float)
    network/           ApiClient (token refresh, device headers), errors
    storage/           secure storage (tokens, cached profile, install ID)
    db/                drift database: outbox, ping buffer, sync state
    widgets/           shared components (button, text field, code input)
  features/
    auth/              login, 2FA code, change password, 2FA setup, session
    home/              tab shell by permission, More, placeholder tabs
docs/
  mobile/              app guides: overview, design, offline sync, tracking, push
  api/                 API guides per module, conventions, changelog
  business-rules.md    formulas and rules (BR-x.y)
  brief.md, decisions.md, global.md   the client brief and the project plan
```

## Project rules (from the docs)

- What a screen shows depends on the user's **permissions** from `/auth/me`, never on the role name. Hide what the user can't use.
- The **server calculates** every price, total and percentage. Money arrives as a string, and the app only formats it with `core/format`.
- Use **theme tokens only** in screens: no raw hex values and no raw font sizes. Icons come only from `AppIcons`.
- Switch on the API's `error.code` and show the sentence from `friendlyError()`: the app's own wording for known codes, otherwise the server's 4xx `message` (written for users since D-071). Never show a 5xx message.
- Tokens live only in secure storage. Never put them in the database, in logs or in error reports.

## Open items

- **`X-Network-Carrier`:** the optional carrier header isn't sent yet. It needs a native call, which will come with the tracking work.
- **Icon stroke:** the Lucide weight is set in `AppIcons`. Compare it with the web's 1.75 stroke.
- **Brand assets:** the app icon files are still to come. A larger wordmark (or SVG) would be sharper than the current 161 px PNGs.
- **Firebase config:** `google-services.json` and `GoogleService-Info.plist`, from the server team.
