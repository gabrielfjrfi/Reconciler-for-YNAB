# 013 — Product name "Reconciler", Up token caption, and build 3

## Goal

iOS names the app "Reconciler" everywhere it names it, the setup caption about
the Up token is accurate, and the app is ready to upload as build 3.

## Why

YNAB's review (2026-12-10) asked that the app's name not lead with "YNAB".
The home-screen name is already "Reconciler" (`CFBundleDisplayName`), but the
bundle name (`CFBundleName`) still comes from the target name, "YNAB
Reconciler". iOS uses the bundle name in the system sign-in prompt, so on a
device with build 2 the prompt reads:

> "YNAB Reconciler" Wants to Use "app.ynab.com" to Sign In

Every user sees that prompt when signing in to YNAB.

Separately, the Up step of setup says the token "is read-only in Up". That is
not accurate: an Up personal access token can also change tags, categories
and webhooks. What is true is that this app only reads from Up.

## Scope

### 1. Product name — `YNAB Reconciler.xcodeproj/project.pbxproj`

For the **app target** (`YNAB Reconciler`), in both Debug and Release:

- `PRODUCT_NAME` changes from `"$(TARGET_NAME)"` to `Reconciler`.
- Add `PRODUCT_MODULE_NAME = YNAB_Reconciler;` so the Swift module keeps its
  name and `@testable import YNAB_Reconciler` keeps working with no source
  changes.

For the **test target** (`YNAB ReconcilerTests`), in both Debug and Release:

- `TEST_HOST` changes from
  `"$(BUILT_PRODUCTS_DIR)/YNAB Reconciler.app/YNAB Reconciler"` to
  `"$(BUILT_PRODUCTS_DIR)/Reconciler.app/Reconciler"`.
- Its own `PRODUCT_NAME` stays `"$(TARGET_NAME)"`.

The app's product file reference (`path = "YNAB Reconciler.app"`) becomes
`Reconciler.app` if Xcode requires it for the build to succeed.

The target names, the scheme name, the project file name and the source
folder names all stay as they are.

### 2. Caption — `YNAB Reconciler/SetupView.swift`

The footer of the Up token step changes from

`"Your token is stored only in this iPhone's Keychain and is read-only in Up."`

to

`"Your token is stored only in this iPhone's Keychain. Reconciler only reads from Up."`

### 3. Build number — `YNAB Reconciler.xcodeproj/project.pbxproj`

`CURRENT_PROJECT_VERSION` changes from `2` to `3` in every build
configuration (app and test targets). `MARKETING_VERSION` stays `1.0`.

## Must not change

- `CFBundleDisplayName` (stays `Reconciler`), the bundle ID
  (`com.gabrielfjrfi.YNABreconcile`), signing settings, the OAuth client ID,
  redirect URI and relay address.
- Target names, scheme name, folder names, the module name, any `import`.
- `TransactionKit/`, `Fixtures/`, `docs/`, `relay/`, `scripts/`, `SPEC.md`.
- Earlier plan and response files that quote the old caption. They are
  history.

## Acceptance criteria

1. The built app's `Info.plist` has `CFBundleName` = `Reconciler` and
   `CFBundleDisplayName` = `Reconciler`, in both Debug and Release builds.
   Show the command used to read them (for example `plutil -p` or
   `PlistBuddy` on the built `Reconciler.app/Info.plist`) and its output.
2. The built product is `Reconciler.app`, and no built `Info.plist` value
   contains "YNAB Reconciler".
3. The Up step of setup shows the new caption, and no Swift source in the
   app target contains "read-only in Up".
4. Settings > About shows Version "1.0 (3)".
5. The app tests run against the renamed host app and all pass, with
   `@testable import YNAB_Reconciler` unchanged.

## Tests

- Engine: no changes. All engine tests pass.
- App: no new tests. All app tests pass (this proves the test host and
  module name settings).
- Simulator checks with screenshots: criterion 3 (fresh launch, Set up, Up
  step) and criterion 4 (`-FixtureData`, Settings > About). For criteria 1
  and 2 give the commands and their output.
- The system sign-in prompt itself cannot be checked with `-FixtureData`
  (those launches use the fake authenticator). Do not try to reach the real
  YNAB sign-in. Criterion 1 stands in for it, and the owner will confirm the
  prompt wording on a device with build 3.
