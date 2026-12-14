# Response to 013-product-name-and-up-token-caption

## Status
Done — the app is now named Reconciler and the Up caption is fixed. The build number is 3. All builds, tests and simulator checks pass.

## Changes
- `YNAB Reconciler.xcodeproj/project.pbxproj`:
  - App target, Debug and Release: `PRODUCT_NAME` is now `Reconciler`, and I added `PRODUCT_MODULE_NAME = YNAB_Reconciler`.
  - Test target, Debug and Release: `TEST_HOST` is now `$(BUILT_PRODUCTS_DIR)/Reconciler.app/Reconciler`.
  - `CURRENT_PROJECT_VERSION` is `3` in all four configurations.
- `YNAB Reconciler.xcodeproj/xcshareddata/xcschemes/YNAB Reconciler.xcscheme` — Xcode rewrote the three cached `BuildableName` values from `YNAB Reconciler.app` to `Reconciler.app` (see Deviations).
- `YNAB Reconciler/SetupView.swift` — the Up step footer now reads "Your token is stored only in this iPhone's Keychain. Reconciler only reads from Up."

## Deviations from the plan
- Xcode changed the shared scheme file on its own, to match the new product name. Only `BuildableName` changed. The scheme name, `BlueprintName` and the target all stay the same. I kept the change because reverting it would just leave the scheme out of date with the product.
- I did not change the product file reference (`path = "YNAB Reconciler.app"`). Both builds succeeded without that change, and the plan only asks for it if the build needs it.

## Verification
- Build: succeeded (Debug, `xcodebuild`, iPhone 18 Pro iOS 27.2 Simulator). Warnings in changed files: none. The only warning is the usual one from appintentsmetadataprocessor: "Metadata extraction skipped".
- Release build: succeeded (`-configuration Release`, same simulator).
- Engine tests: `swift test --package-path TransactionKit` ran 47 tests (26 in 3 suites plus 21 in 1 suite). 47 passed, 0 failed.
- App tests: `YNAB ReconcilerTests` ran 79 tests in 8 suites against the `Reconciler.app` host. 79 passed, 0 failed. I added no tests. `@testable import YNAB_Reconciler` is unchanged.
- Simulator checks (iPhone 18 Pro, iOS 27.2):
  1. `CFBundleName` and `CFBundleDisplayName` are both `Reconciler` in Debug and Release — **pass**. I read them from the built `Info.plist` with this command, run in `Build/Products`:
     ```
     /usr/libexec/PlistBuddy -c "Print :CFBundleName" -c "Print :CFBundleDisplayName" -c "Print :CFBundleExecutable" -c "Print :CFBundleVersion" -c "Print :CFBundleShortVersionString" -c "Print :CFBundleIdentifier" <Config>-iphonesimulator/Reconciler.app/Info.plist
     ```
     The output was identical for Debug and Release:
     ```
     Reconciler
     Reconciler
     Reconciler
     3
     1.0
     com.gabrielfjrfi.YNABreconcile
     ```
  2. The built product is `Reconciler.app`, and no built `Info.plist` value contains "YNAB Reconciler" — **pass**.
     - `ls Build/Products/Debug-iphonesimulator/` and `ls Build/Products/Release-iphonesimulator/` both list `Reconciler.app`.
     - `plutil -p <Config>-iphonesimulator/Reconciler.app/Info.plist | grep -c "YNAB Reconciler"` prints `0` for both Debug and Release.
  3. On a fresh install, Set up opens the Up step, which shows the new caption — **pass** — [screenshot](013-product-name-and-up-token-caption/01-up-step-new-caption.png). `grep -rn "read-only in Up" "YNAB Reconciler"` finds nothing.
  4. With `-FixtureData`, Settings > About shows Version "1.0 (3)" — **pass** — [screenshot](013-product-name-and-up-token-caption/02-about-version-1.0-3.png).
  5. The app tests run against the renamed host app and all pass, with the import unchanged — **pass** (see App tests above).
- I did not trigger the real system sign-in prompt, as the plan says. Criterion 1 stands in for it.

## Open questions
None.

## Suggestions
- The product file reference in the project still says `YNAB Reconciler.app`. It does not affect the build, but it could be renamed to `Reconciler.app` in a later plan so the Products group in Xcode's navigator matches.
- The About screen's accessibility tree still contains a hidden "Save" button left over from Settings. I noticed it during the simulator check and did not change it.
