# Plans — how changes are made in this repo

Changes are planned in one place and implemented in another. Every plan and
every implementation report lives in this folder, so the history of *why* the
code looks the way it does stays next to the code.

## This app

- **Engine:** `TransactionKit/` (targets `TransactionKit`, `Networking`,
  `ReconcileReport`). `SPEC.md` is its contract; explain engine behaviour in
  terms of its six passes. The golden fixtures (`Fixtures/` and the copies in
  `TransactionKit/Tests/*/TestResources/`) must keep passing and are never
  edited to make a test pass.
- **Docs:** `PRODUCT.md`, `ROADMAP.md`, `ARCHITECTURE.md`, `SPEC.md`,
  `API.md`. There is no `SCREENS.md` or `DESIGN.md`: plans list the screen
  states they touch in their acceptance criteria, and the shared look lives
  in `YNAB Reconciler/AppTheme.swift` (add to it rather than styling one view
  by hand).
- **Launch arguments** (Debug only): `-FixtureData` (fake data, no network),
  with `-FixtureRefreshFails`, `-FixtureSessionExpired`,
  `-FixtureSessionExpiredEmpty`, `-FakeExpiredYNABSession` for failure
  paths; `-FixtureRepaidBill` (a bill the app sent, then repaid in full);
  `-FakeSetupData` (with `-ResetFakeSetup`) for guided setup;
  `-FixtureSharedAccount` (a joint Up account with Savers), with
  `-FixtureSaverLinks` (Shared account on, three Savers linked) and
  `-FixtureAlreadyInYNAB` (the check before sending finds one entry) or, from
  plan 029, `-FixtureCoveredPurchase` (a purchase covered from a Saver) or
  `-FixtureTwinPurchases` (two equal purchases on one day), both with
  `-FixtureSendUnclear` (YNAB saves a send but answers 500). From plan 032,
  `-FixtureClearFails` (clearing the Saver side of a transfer answers 500).
- **Real data:** the owner runs `scripts/report.sh [--since YYYY-MM-DD]` and
  the coordinator reads `reports/<latest>/report.txt` (gitignored, never
  committed).
- **Numbering:** plans 001-016 went straight to `main` before this process.
  New plans continue at 017. Plan 014 (review token) was written but is not
  merged: its work continues on `plan/014-review-token`, copied from the old
  `wip-014-review-token` branch. Lettered revisions (`011b`) still work as
  before.
- **TestFlight:** Xcode Cloud's "TestFlight" workflow (since 2026-12-30), with
  `scripts/testflight.sh` as the fallback; no hand archives. See "TestFlight
  builds". `CURRENT_PROJECT_VERSION` stays at 4 in the project and is never
  bumped by a plan.
- **Checks:** Xcode Cloud's "Pull Requests" workflow runs the app tests on
  every pull request into `main` that changes app code.

## The loop

The owner directs with a few commands (`DRIVING.md`); the coordinator runs
this loop.

0. **Before the first plan** (new apps only; done for this app). The coordinator interviews the owner (at most
   three questions a round, each with a recommendation, no docs until the
   idea is clear). Then
   `PRODUCT.md` is agreed, then `SCREENS.md` and `ROADMAP.md` if the app
   needs them (see "Small apps" below), then `ARCHITECTURE.md` (and
   `SPEC.md` only if the app has core logic). Plan 001 can follow.
   **Design** comes before the first feature plan: mockups of the main
   screens and a draft app icon in `design/`, approved by the owner, then
   the design plan (the next number after 001) that builds them into the
   in-code style guide and sets the icon (`DESIGN.md`). Every screen uses
   the style guide.
1. **Plan.** In its cloud clone, the coordinator starts a branch
   `plan/NNN-short-name` from an up-to-date `main`, writes
   `plans/NNN-short-name.md` (three-digit number, kebab-case name), commits
   and pushes it. Before taking a number it checks open `plan/*` branches,
   since parallel threads may hold some.
2. **Implement.** The coordinator starts the coding agent on the Mac: a
   Claude Code session through Remote Control, in the app's folder, whose
   instructions first sync the plan's branch with `scripts/mac-git.sh` (see
   "Git on the Mac") and then give the prompt at the end of this file. It
   implements one plan, on that branch. The owner pastes nothing. One
   coding agent at a time: the Mac has one checkout.
3. **Report.** The coding agent writes `plans/NNN-short-name.response.md` and
   ends its session with the same text as its final report, which reaches the
   coordinator. The coordinator then stops the session and reviews.
4. **Review.** The coordinator checks the response *and the uncommitted diff*
   against the plan, tests and `SPEC.md`, and looks at every
   screenshot. Good: commit on the branch by path through
   `scripts/mac-git.sh commit` (screenshots included), add a `CHANGELOG.md`
   line if the user sees a change, push from the cloud clone, and open a
   pull request in the format below. Not good: a follow-up plan, either a lettered revision
   (`NNNb-...`) on the same branch for a fix to the same plan, or the next
   number for new work.
5. **Merge.** Xcode Cloud tests the pull request. A failure becomes a fix
   plan on the same branch. The owner merges when it's green, or the
   coordinator does if the owner has said "merge when green" (merge by API;
   auto-merge is off on free private repos). A pull request that changes only docs or plans needs no
   checks: Xcode Cloud's workflow only runs when app code changes. The Mac
   goes back to a clean, current `main` (`scripts/mac-git.sh sync main`),
   and the thread that merged updates `ROADMAP.md`, project memory and the
   status dashboard. A merge that changes app code also starts
   a TestFlight build (see "TestFlight builds").

A milestone in `ROADMAP.md` is a group of plans. It closes when the owner
has checked its last plan on the phone and says so.

## Small apps

For an app with one or two screens, `PRODUCT.md` can be five lines, and
`SCREENS.md` and `ROADMAP.md` can be deleted: plans then list screen states
in their acceptance criteria, and `PRODUCT.md`'s must-haves are the roadmap.
Most small apps also have no core package: no `SPEC.md`, `TransactionKit/` or
`Fixtures/`, and the core steps below are skipped. Mockups and the in-code
style guide stay, even if it's two mockups and an accent colour.

## Lite plans

For a small fix or tweak that touches a few files, no data model and no core
logic, the coordinator writes a lite plan instead of the full format:

```markdown
# NNN — <Title in plain words>

<One paragraph: what's wrong or wanted, and exactly what to change, naming
files and types.>

## Acceptance criteria
1. With <launch argument>, <action> shows <result>.
```

Everything else is the same: its own branch, the coding agent's rules and
verification below, a response file, screenshots and a pull request. If a
lite plan turns out bigger than it looked, the coding agent stops with an
open question and the coordinator rewrites it as a full plan.

## Pull request format

The owner approves from the pull request, often on a phone, so it must be
judgeable without opening Xcode:

```markdown
## What changes for the user
One or two sentences, from the plan's goal.

## Screenshots
One per acceptance criterion, captioned with the criterion, embedded from
`plans/NNN-short-name/` on the branch. Largest-text and Dark Mode shots
underneath, grouped by screen.

## Checks
Build, Release build, tests, accessibility: one line each, from the response.

## Decisions made
Technical choices the coordinator or agent made, one line each. Anything
the owner must decide goes in the chat, not here.

Plan: `plans/NNN-short-name.md` · Response: `plans/NNN-short-name.response.md`
```

## Plan format

```markdown
# NNN — <Title in plain words>

## Goal
What the user will see or get when this is done. Two or three sentences.

## Milestone
The `ROADMAP.md` milestone this plan belongs to, and the `SCREENS.md` states
it builds or changes (by ID). Omit if the app has neither file. A plan that
builds a screen names its mockup in `design/`.

## Why
The report, bug or decision behind it, with its cause if known.

## Prerequisites (owner, before implementing)   <- only if needed
Anything the owner must do first (accounts, keys, settings).

## Scope
Which targets are touched, and which are not.

### 1. `Path/To/File.swift`
Exactly what changes. Name types, properties, functions. Code snippets for
anything where wording or signatures matter.

### 2. `Path/To/NewFile.swift` (new)
...

## Must not change
Files, behaviours, public APIs and fixtures that stay as they are.

## Acceptance criteria
Numbered, each checkable on a simulator or by a test:
1. With <launch argument / state>, <action> shows <result> (state `S1-content`).

## Tests
Tests to add or update, by name and what each asserts, and whether this is a
milestone's last plan (then the whole unit plan runs).

## To check on the phone
What only a real device can show (camera, notifications, sounds, widgets,
performance). The owner checks these on the TestFlight build.
```

## Rules for the coding agent

Follow these whenever you implement a plan.

1. **Read first.** Read the plan in full, then `ARCHITECTURE.md`, and
   `SPEC.md` if the plan touches reconciliation behaviour. Views use
   `AppTheme.swift`; add to it rather than styling one view by hand. Then check
   `git status`: if anything is left over that the plan didn't create, stop
   and say so.
   Post a short numbered list of your steps, then one progress line per
   finished step (`CLAUDE.md`).
2. **Do only what the plan says.** No drive-by refactors, renames, formatting
   sweeps or extra features. If you notice something worth changing, list it
   under *Suggestions* in your response instead.
3. **Ambiguity stops you.** If the plan is unclear, contradicts the code, or
   would break something, do not guess. Implement what is unambiguous, stop,
   and explain the problem under *Open questions*.
4. **The engine is protected.** Do not modify anything under `TransactionKit/`
   (including its tests and fixtures) unless the plan explicitly says so.
   Never edit `Fixtures/` or any `*expected.json` to make a test pass.
5. **Plans are read-only.** Never edit a plan file. Write only the response
   file for the plan you implemented.
6. **Verify before reporting.** All of these are required. Use Xcode's
   tools (see "Tools on the Mac" below).
   - **Build** the `YNAB Reconciler` scheme for an iPhone simulator. Read the build
     log and list every warning in files you changed, or "none".
   - **Release build:** also build `YNAB Reconciler` with the Release configuration
     for an iPhone simulator. It must succeed.
   - **Engine tests:**
     `swift test --package-path TransactionKit`. All pass.
   - **App tests:** only through `scripts/test.sh` (never Xcode's
     `RunAllTests`/`RunSomeTests`). Build once with `scripts/test.sh build`,
     then run the suites you touched (`scripts/test.sh Suite1 Suite2`). The
     whole unit plan (`scripts/test.sh`) only when the plan says it is a
     milestone's last; the full UI plan only on the owner's word. All pass.
     If the plan changes app logic (view models, formatting, rules), add or
     update tests.
   - **Simulator checks:** on the iPhone 18 Pro simulator (the one
     `scripts/test.sh` pins), launch the app, carry out **every** acceptance
     criterion, and take a screenshot as evidence for each. Use the
     `-FixtureData` launch argument (fake data, no network) for anything that
     needs content on screen, and the failure-path arguments under "This
     app" where a criterion needs them. Save screenshots as
     `plans/NNN-short-name/NN-what-it-shows.png` and link them.
   - **Accessibility checks:** for every screen the plan touches, one
     screenshot at the largest accessibility text size and one in Dark Mode,
     and confirm every control without visible text has an accessibility
     label. List any problem found.
   - **Strings:** every new user-facing string is in `Localizable.xcstrings`.
   - A check may be skipped only if it is impossible (say exactly why), and
     then the status is **Blocked**, not "Partially done". "I didn't run it"
     is not a reason.
7. **Never commit, push or switch branches.** No `git add`, commit, stash,
   reset or checkout. Leave changes in the working tree of the branch you
   were given; the coordinator reviews, commits, pushes and opens the pull
   request. The one exception is `scripts/mac-git.sh`, and only the exact
   commands the coordinator's instructions give you.
8. **No secrets.** Never write tokens, keys, values from `.env`, or real
   personal data into code, plans, responses, screenshots or logs.
9. **Don't touch versions or product docs.** Leave `MARKETING_VERSION`,
   `CURRENT_PROJECT_VERSION`, `PRODUCT.md`, `SCREENS.md`, `ROADMAP.md`,
   `DESIGN.md`,
   `RELEASE.md` and `CHANGELOG.md` alone unless the plan says otherwise.

## Tools on the Mac

The coding agent runs in Claude Code with Xcode's MCP server (`mcp__xcode__*`
tools). Xcode must have the project open, so start with `XcodeOpenWorkspace`
on the `.xcodeproj` (the first time for an app, the owner clicks Allow).

- **Build and issues:** `BuildProject`, then `GetBuildLog` and
  `XcodeListNavigatorIssues` for warnings.
- **Release build:** `xcodebuild -scheme 'YNAB Reconciler' -configuration Release
  -destination 'platform=iOS Simulator,name=iPhone 18 Pro' build`.
- **Tests:** `scripts/test.sh` only (it pins the simulator), and
  `swift test --package-path TransactionKit` for the core, if there is one.
  Never `RunSomeTests` / `RunAllTests`: they use the active destination,
  which can be the owner's phone; `.claude/settings.json` blocks them.
- **Previews:** `RenderPreview` to check a SwiftUI view quickly. A preview is
  not acceptance evidence; screenshots come from the running app.
- **Simulator screenshots:** build with `xcodebuild ... -derivedDataPath
  build/` for the simulator, then `xcrun simctl boot`, `install`,
  `launch <bundle id> -FixtureData`, and `xcrun simctl io booted screenshot
  plans/NNN-short-name/NN-what-it-shows.png`.
- **Accessibility screenshots:** `xcrun simctl ui booted content_size
  accessibility-extra-extra-extra-large` and `xcrun simctl ui booted
  appearance dark`; reset both afterwards.
- **Apple docs:** `DocumentationSearch` before guessing at an API.

`.claude/settings.json` pre-approves these so the session runs without
prompts (all of Xcode's MCP tools), and blocks git writes, Xcode's test
tools (a deny rule wins over the allow) and edits to the scripts and
settings. If the Xcode tools are missing or refused, say so in the
response and fall back to `xcodebuild`; don't skip the check.

## Git on the Mac

The coordinator's threads reach the Mac through folder tools that can't
delete files without asking the owner again in every thread, and a branch
switch, merge or commit deletes files and git's lock files. The Mac may not
reach GitHub either. So every git write on the Mac goes through
`scripts/mac-git.sh`, run by the Remote Control agent (Claude Code running
on the Mac itself, which can delete), pre-approved in
`.claude/settings.json`. Threads never run git writes with their folder
tools and never ask for delete permission; reads (`git --no-optional-locks
status`, `git diff`, `git log`) are fine. The script and its allow rule must
be on `main` before the first plan runs: the Remote Control agent refuses
to run an unapproved script that writes to git.

| Command | What it does |
|---|---|
| `scripts/mac-git.sh status` | Branch, head, clean or not, whether origin is reachable, files in `.sync/`. |
| `scripts/mac-git.sh sync <branch> [.sync/x.bundle]` | Clean tree only: fetches `main` or `plan/...` from origin, or from the bundle, switches to it and fast-forwards. Deletes the bundle. |
| `scripts/mac-git.sh start <plan/branch>` | Plan 001 only: on `main`, with the new Xcode project still untracked, creates the plan branch and carries the untracked files over. Refuses if tracked files changed or the branch exists. |
| `scripts/mac-git.sh commit <plan/branch> .sync/msg.txt <path>...` | Commits those paths as the owner and writes `.sync/out.bundle` of the new commits. Never pushes. |
| `scripts/mac-git.sh clean` | Empties `.sync/`. |

`.sync/` is git-ignored. The thread makes bundles in its cloud clone with
`git bundle create .sync/x.bundle <base>..<local-branch>` (a local branch
name, not `origin/x`), puts them and commit messages there with
`device_commit_files`, and takes `.sync/out.bundle` back with
`device_stage_files`, then pushes from its cloud clone.

The loop with it:
- **Plan 001:** the owner creates the Xcode project on `main`, so `sync`
  would refuse the untracked files. Run `start plan/001-project-setup`,
  then `commit` with the project's paths. The thread fetches
  `.sync/out.bundle` into its cloud clone, adds the plan file (and the
  filled-in script names) on top, pushes, and the Mac runs
  `sync plan/001-project-setup` to fast-forward before the coding agent
  starts.
- **Start of a plan:** the Remote Control session's instructions begin
  with "Run `scripts/mac-git.sh sync plan/NNN-name [.sync/NNN.bundle]`; if
  it fails, stop and report its output", then the prompt below.
- **After the review:** in the same session if it is still running,
  otherwise a short new one: `commit`, then the thread stages the bundle,
  pushes and opens the pull request; then `sync main` (with a bundle of
  `main` if origin isn't reachable) and `clean`, so the Mac is left on a
  clean, current `main`. Then stop the session. Never leave the Mac and
  origin diverged.

## TestFlight builds

Xcode Cloud's "TestFlight" workflow builds `main` and sends it to the internal
groups Me and Family. It starts by itself when a merge changes `YNAB
Reconciler/`, `TransactionKit/` or `YNAB Reconciler.xcodeproj/`, so docs-only
merges don't build. It can also be started by hand: App Store Connect > Xcode
Cloud > YNAB Reconciler > Start Build. After a build the coordinator tells the
owner to update the phone and what to check. App Store release still needs the
owner.

- **Build numbers** are whole numbers that Xcode Cloud counts up from
  20261231, shared with the "Pull Requests" workflow. The next one is under
  Xcode Cloud > Settings > Build Number and can only be raised.
- **Signing** uses the certificates Xcode Cloud makes itself ("Distribution
  Managed (Xcode Cloud)"). An accent in the Apple team name breaks them with
  "Invalid Signature" (ITMS-90035), which is why the name is "Gabriel
  Fernandez".
- **Fallback:** if Xcode Cloud can't build, and only with the owner's approval
  or their "upload TestFlight builds on your own", start a short Remote Control
  session when the Mac is free (no plan's agent running, tree clean): "Run
  `scripts/testflight.sh` (or with `.sync/main.bundle` if origin isn't
  reachable) and report its last lines. If it fails, stop and report its
  output." `--no-upload` is a dry run. Its build number is the UTC time
  (`YYYYMMDD.HHMM`), so afterwards raise Xcode Cloud's next build number above
  it, or later cloud builds will count as older.
- The coding agent never runs the script while implementing a plan.

## Response file format

Write `plans/NNN-short-name.response.md` with exactly these sections, then
give the same content as your final report:

```markdown
# Response to NNN-short-name

## Status
Done | Partially done | Blocked — one line on why.

## Changes
- `path/to/File.swift` — what changed and why (one line per file).

## Deviations from the plan
Anything done differently from the plan, and why. "None" if none.

## Verification
- Build: succeeded / failed on iPhone 18 Pro. Warnings in changed files: none / list.
- Release build: succeeded / failed.
- Engine tests: N passed, N failed (name any failures).
- App tests: N passed, N failed (name any failures; list tests added).
- Simulator checks (<simulator name>):
  1. <criterion> — pass / fail — [screenshot](NNN-short-name/01-....png)
  2. ...
- Accessibility: largest text size and Dark Mode screenshots per screen;
  missing labels or layout problems: none / list.
- Strings: all new user-facing strings in the String Catalog: yes / list.

## To check on the phone
Numbered, what only a real device shows. "None" if none.

## Open questions
Anything that needs a decision before this can be called done, each with
your recommendation. "None" if none.

## Suggestions
Optional: things noticed but deliberately not changed.
```

## Prompt for the coding agent

The coordinator starts a Remote Control session on the owner's Mac, in the
app's folder, with this prompt for each plan. If Remote Control isn't
available, it gives the owner the same prompt to paste into Xcode's agent.

> Implement `plans/NNN-short-name.md`. Follow `plans/README.md` exactly: read
> the plan, ARCHITECTURE.md and SPEC.md (if the plan touches the engine)
> first; do only what the plan says, and if anything is unclear or
> contradicts the code, implement what is unambiguous and stop with Open
> questions. Show your step plan and progress lines. Open the project in
> Xcode with `XcodeOpenWorkspace` and use Xcode's tools as described under
> "Tools on the Mac", but run tests only through `scripts/test.sh`. Run every verification
> step and screenshot every acceptance criterion on a named simulator into
> `plans/NNN-short-name/`. Do not commit, push or switch branches. When done,
> write `plans/NNN-short-name.response.md` in the format from
> `plans/README.md` and give the same text as your final report.
