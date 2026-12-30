# 033 — Tests and TestFlight uploads run on the Mac first

Xcode Cloud's 25 free hours a month are shared by all the owner's apps, so it
becomes the backup. This brings in process version 2026-12-30 from
`gabrielfjrfi/ios-app-template` (commit 042ec47). The app doesn't change.

- `scripts/`: new `mac-lock.sh` (one app builds at a time) and
  `cloud-build-number` (the last build Xcode Cloud uploaded); `mac-git.sh`,
  `test.sh` and `testflight.sh` from the template, with this app's names.
- `.claude/settings.json`: the coding agent can't edit `mac-lock.sh`.
- `plans/README.md`, `CLAUDE.md`, `DRIVING.md`, `RELEASE.md`,
  `ARCHITECTURE.md`: the template's wording, keeping this app's facts.
- App Store Connect (not in the repo): "Pull Requests" starts only on
  `cloud-check/` branches and "TestFlight" only on `cloud-upload/` branches.

Must not change: anything in `YNAB Reconciler/`, `TransactionKit/`,
`Fixtures/` or the Xcode project.

## Acceptance criteria
Before the merge:
1. On the Mac, the whole unit plan, the engine tests and the Release build pass.
After the merge:
2. `scripts/testflight.sh` uploads a build numbered `N.M` that TestFlight accepts.
3. A `cloud-check/` branch starts only "Pull Requests", and it passes.
4. A `cloud-upload/` branch starts only "TestFlight", and its build arrives.
5. A pull request and its merge start nothing in Xcode Cloud.
6. Two `scripts/test.sh build` runs at once: the second waits for the first.
