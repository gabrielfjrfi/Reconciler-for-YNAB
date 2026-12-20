# Response to 018b-free-up-token-wording

## Status
Done — the three strings now say the Up token is free; builds, tests and all three criteria pass.

## Changes
- `YNAB Reconciler/SetupView.swift` — `UpTokenStep`: the `SecureField` placeholder is now "Enter your free Up API token", and the `Link` reads "Up tokens are free. How do I get one?" (same URL).
- `YNAB Reconciler/SettingsView.swift` — Credentials section: the `SecureField` placeholder is now "Enter your free Up API token".

## Deviations from the plan
None.

## Verification
- Build: succeeded on iPhone 18 Pro (Xcode `BuildProject`). Warnings in changed files: none.
- Release build: succeeded (`xcodebuild -configuration Release`, iPhone 18 Pro simulator).
- Engine tests: 50 passed, 0 failed (`swift test --package-path TransactionKit`: 29 + 21).
- App tests: `scripts/test.sh GuidedSetupTests WelcomeTourTests`: 14 passed, 0 failed. No tests added (wording only).
- Simulator checks (iPhone 18 Pro):
  1. `-FakeSetupData -ResetFakeSetup`, Skip, Set up: the placeholder reads "Enter your free Up API token" and the link "Up tokens are free. How do I get one?" — pass — [screenshot](018b-free-up-token-wording/01-up-token-step.png). Tapping the link opens api.up.com.au's getting-started page in Safari — pass — [screenshot](018b-free-up-token-wording/02-link-opens-safari.png)
  2. Same step at the largest accessibility text size: the placeholder fits on one line without truncating; the link wraps to three lines; nothing overlaps — pass — [screenshot](018b-free-up-token-wording/03-up-token-step-largest-text.png)
  3. `-FixtureData`, Settings: the fixture's Up token field is already empty, and it shows "Enter your free Up API token" — pass — [screenshot](018b-free-up-token-wording/05-settings-placeholder.png)
- Accessibility: the Up token step and Settings each have a largest-text screenshot ([setup](018b-free-up-token-wording/03-up-token-step-largest-text.png), [settings](018b-free-up-token-wording/06-settings-largest-text.png)) and a Dark Mode screenshot ([setup](018b-free-up-token-wording/04-up-token-step-dark.png), [settings](018b-free-up-token-wording/07-settings-dark.png)). The field's accessibility label is still "Up API token", and the link's label is its visible text. Missing labels or layout problems: none.
- Strings: the app has no String Catalog yet (`CLAUDE.md`), so there is nowhere to add them; the changed strings stay inline, as before.

## To check on the phone
None.

## Open questions
None.

## Suggestions
- At the largest text size, the field's placeholder is drawn smaller than the text around it. That is how the system draws `SecureField`; I left it as it is.
