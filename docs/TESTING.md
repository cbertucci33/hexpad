# Testing Hexpad

## Full gate

```sh
Tools/run-regression.sh
```

Stages, in order:

1. **lint** — `swiftlint lint --quiet --no-cache`; zero violations required.
2. **kit** — `swift test` for the `HexpadKit` package.
3. **app** — app-hosted XCTest (`HexpadAppTests`) through `Tools/run-app-tests.sh`.
4. **ui** — `HexpadUITests` scheme (XCUITest) against the Debug build.
5. **open-with** — `Tools/open-with-regression.sh --fix`; requires exactly one
   offered Hexpad app (`/Applications/Hexpad.app`).

Options: `--quick` (lint + kit), `--no-ui`, `--no-app`, `--no-kit`, `--no-lint`.

## UI tests

`Tests/HexpadUITests/` contains:

- `LaunchSmokeUITests` / `EditorFlowUITests` / `FeatureRoundTripUITests` —
  general flows, isolated via `HEXPAD_TEST_SUPPORT_DIR` pointing at a fresh
  temp directory (session, prefs, themes, backups never touch real data).
- `DebugRealFileAutoInsertUITests` — real-file auto-insert: brackets/quotes
  after words, `don't`, HTML `<section>` auto-close, `</` tag-name completion.
- `DebugJSONAutoInsertUITests` — bare quote/bracket edits in a real JSON file.
- `PerfUITests` — 1 MB and 10 MB perf guard (workboard `b94c68f4`): times the
  full AX snapshot, a Text menu open, typing, save and find against a 1 KB
  baseline. Prints `PERF <label>: <seconds>`. Run the Release gate with
  `xcodebuild test -project Hexpad.xcodeproj -scheme HexpadUITests -configuration Release -derivedDataPath ~/Library/Developer/Xcode/DerivedData/Hexpad-UITests ENABLE_HARDENED_RUNTIME=NO -only-testing:HexpadUITests/PerfUITests`
  (the ad-hoc Release build needs hardened runtime off to load Sparkle; the
  snapshot limit is < 1s there, 4s in Debug).
- `RealFileVerificationUITests` — real-file sweep: language detection for 11
  extensions, edit/save, backup, custom pairs, word completion, function list,
  document list. Targets the **installed app**; when checking installed builds
  launch by URL (`XCUIApplication(url: /Applications/Hexpad.app)`), never by
  `bundleIdentifier` alone — LaunchServices duplicates can make XCUITest pick a
  Debug copy.

### Real-file fixtures

`Tests/HexpadUITests/Fixtures/baseline/` holds the 12 source files used by the
real-file suites. `Tools/prepare-real-file-fixtures.sh` stages them at
`/tmp/hexpad-manual-tests/{baseline,work}` on the boot volume (the app opening
files on a removable volume triggers a TCC prompt). The regression runner runs
this staging step before the UI stage.

## LaunchServices / Open With

`xcodebuild test` re-registers every build product with LaunchServices, so
after a test run the Open With menu can list stale Debug copies. The regression
runner cleans this as its last stage; `Tools/open-with-regression.sh --fix`
does it by hand. `release/build-release.sh` cleans build-product registrations
at the end of a release build. Individual test runs that skip the regression
runner leave the stale entries behind until `--fix` is run.

## Manual test list

`docs/TEST-CASES-1.1.md` (T1–T31) mirrors the manual pass used on 1.1.0.
