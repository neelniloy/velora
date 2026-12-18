# Velora: notes for Claude

Claude is the **mobile app developer** for Velora (Flutter, Android + iOS). The server and web app are another team's: when the app needs something from them, write it down for the user to pass on (task.md, "For the backend team"); don't change server or web code.

**Start with [task.md](task.md), "Start here".** It has the current state, what's next and what was checked on a phone. Then [README.md](README.md) (run, toolchain, layout, project rules) and the docs it points to.

## Working rules (from the user)

- **Commit after every change** without asking (end the message with the Co-Authored-By line). **Never push without asking.**
- Keep task.md up to date as work is done (what was done, the commit, what was checked on a phone and what wasn't).
- Mobile work only. Backend or web needs go to the user for the backend team.
- **Never write a password in the repo** (task.md included), code, tests, commit messages or logs. The test accounts share one demo password: ask the user for it.
- The API is live with **dummy demo data**: real test saves are fine without asking, but undo them afterwards (put values back, remove test photos, check out test check-ins).
- Newest API docs are on the live server, `GET /dev-docs` (sign in with an account that has `dev_docs.view`, e.g. Farhana). At the start of a session compare its `api/changelog` with `docs/api/changelog.md` and copy over what changed.
- Before finishing: `flutter analyze` clean and `flutter test` passing.

## Test accounts (live demo API, phone + shared password)

| Role | Name | Phone |
|---|---|---|
| Super Admin | Niloy Super | 01700000000 |
| Admin | Farhana Rahman | 01712458903 |
| Admin | Tanvir Ahmed | 01819347265 |
| RMM | Mahmudul Hasan | 01913582047 |
| ASM | Rakibul Islam | 01682935471 |
| SO | Arif Hossain | 01836471925 |
| SO | Shakil Ahmed | 01923768540 |
| SO | Imran Kabir | 01371846259 |

Chains: Farhana → Mahmudul → Rakibul → Arif / Shakil; Tanvir → Sabrina (RMM, 01558724136) → Nusrat (ASM, 01745290318) → Imran. Two-factor setup offers "Skip for now". Work hours for tracking: 09:00–18:00 (Bangladesh time), Friday off.

## Machines

- **Windows PC** (where the app was built so far): Android builds, the test phone (Galaxy A14 over adb, pattern lock: the user unlocks it). The phone also has another app of the user's (contract_farming): leave it alone.
- **Mac** (from 19/12): iOS builds. See task.md, "iOS on the Mac". Three files are kept out of git and must be copied by hand: `ios/Runner/GoogleService-Info.plist` and `lib/firebase_options.dart` (both needed on the Mac), `android/app/google-services.json` (Android only). The Android signing key (`android/key.properties`, `android/velora-upload.jks`) stays on the Windows PC.
