# 018b — Say the Up token is free where it's entered

Gabriel asked for the Up token field's wording to say the token is free
(project chat, 2026-12-20), to go out in the same build as the welcome tour
(plan 018, same branch). Change two strings in `YNAB Reconciler/SetupView.swift`,
`UpTokenStep`: the `SecureField` placeholder "Enter Up API token" becomes
"Enter your free Up API token", and the `Link` "How do I get one?" becomes
"Up tokens are free. How do I get one?" (same URL). In
`YNAB Reconciler/SettingsView.swift`, the Credentials section's `SecureField`
placeholder "Enter Up API token" becomes "Enter your free Up API token". Change
nothing else: accessibility labels, hints, the caption, the footer and every
other string stay as they are. Do not touch plan 018's files or its response.

## Acceptance criteria
1. With `-FakeSetupData -ResetFakeSetup`, Skip, then Set up: the Up token step
   shows the placeholder "Enter your free Up API token" and the link
   "Up tokens are free. How do I get one?". Tapping the link opens Up's
   getting-started page in Safari.
2. Same step at the largest accessibility text size: the placeholder and link
   wrap or truncate without overlapping anything (screenshot; report which).
3. With `-FixtureData`, Settings shows the Up token field's placeholder
   "Enter your free Up API token" when the field is empty (clear it without
   saving; if the fixture field can't be shown empty, say so and screenshot
   it as it is).

## Tests
No logic changes; no new tests. Run `scripts/test.sh GuidedSetupTests
WelcomeTourTests` to confirm nothing broke. Engine tests unchanged.
