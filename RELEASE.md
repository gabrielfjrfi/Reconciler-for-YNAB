# Release checklist

The coordinator works through this when the owner says `release`: it ticks
what it can check or write itself, and gives the owner a short list of the
rest (mostly App Store Connect settings). Everything before the first App
Store submission; starred items again before every release.

Status for 1.0 as of the template migration (2026-12-20): submitted, build 3
rejected (1.5 support URL, fixed; 3.1.1 answered; 2.1 asked for an Up token).
Plan 014 (review token with demo Up data) answers 2.1 and needs a new build.
Details in project memory, not here.

## App Store Connect
- [x] App record created with the final bundle ID and name
      (`com.gabrielfjrfi.YNABreconcile`, "Reconciler for YNAB").
- [ ] * The whole unit plan passes on the release commit (`scripts/test.sh` on
      the Mac).
- [x] TestFlight builds upload from the Mac (`scripts/testflight.sh`), and both
      Xcode Cloud backup workflows ("Pull Requests" and "TestFlight") have
      worked once from a `cloud-check/` and a `cloud-upload/` branch
      (2026-12-30: builds 20261231.523430 and 20261233).
- [x] Internal TestFlight testing on my own phone for at least a week
      (group "Me", builds 1-4).
- [ ] * Version (`MARKETING_VERSION`) set for this release (1.0); build numbers
      are set at upload and never committed (`plans/README.md`). Builds 1-4
      were archived by hand.

## Privacy and legal
- [x] `PrivacyInfo.xcprivacy` lists every required-reason API used
      (UserDefaults) and no data collected.
- [ ] * App privacy ("nutrition label") answers in App Store Connect match
      what the app actually does, including the sign-in relay.
- [x] `docs/privacy.md`, `docs/index.md` and `docs/support.md` published with
      GitHub Pages; URLs entered in App Store Connect.
- [x] Terms of every third-party API checked (YNAB API terms and OAuth
      review; Up's personal-use terms, each user pastes their own token).
- [x] Export compliance: `ITSAppUsesNonExemptEncryption = NO` in the app's
      Info settings.
- [x] Age rating questionnaire answered (done for the 1.0 submission).

## App Review
- [x] Demo or sample mode reachable without a real account ("Try with
      sample data"); how to reach it is in the review notes.
- [ ] Review token with demo Up data (plan 014) built, uploaded and
      described in the review notes.
- [x] No app account of its own, so no in-app account deletion needed;
      "Sign out" of YNAB is in Settings.
- [ ] No placeholder text, broken links or debug UI in the Release build.
- [x] App name and icon respect third-party trademarks ("Reconciler for
      YNAB", as YNAB's naming rule requires).

## Quality
- [ ] * Accessibility: VoiceOver walk-through of every screen, largest
      Dynamic Type size, Dark Mode, Reduce Motion.
- [ ] * Every screen state (from the plans) checked on the smallest and
      largest supported iPhone.
- [ ] * If stored data changed since the last release: migration tested by
      upgrading from the previous TestFlight build with real data on device.
- [ ] Crash reports and energy reports reviewed in Xcode Organizer.

## Store listing
- [ ] Screenshots for the required iPhone sizes (from sample data).
- [x] Description, keywords, subtitle, support URL, privacy policy URL.
- [ ] * "What's new" text taken from `CHANGELOG.md`.

## After release
- [ ] * Tag the release commit `v<version>` and push the tag. (A `v1.0` tag
      already exists from before the submission; move it only with the
      owner's OK.)
- [ ] Watch Organizer crashes and TestFlight / App Store feedback for a week.
