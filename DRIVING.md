# Driving an app

You direct; Claude runs the process. You decide what the app does, approve
what ships, and test on your phone. The coordinator (the Claude project chat)
and its threads handle everything else: docs, plans, numbering, branches,
pull requests, syncing your Mac with GitHub, CI failures, the changelog,
project memory and release paperwork.

This file is also the coordinator's playbook. The project instructions tell
it to follow this file.

## What you say

| You say | What happens |
|---|---|
| `new app: <idea>` | Interview first: at most three questions a round, each with a recommended answer, nothing written until the idea is clear (one round is enough if it already is). Then `PRODUCT.md` (and `SCREENS.md`, `ROADMAP.md` if the app needs them) for you to approve in one go. Then the design step: mockups of the main screens and a draft app icon for you to react to, then a design plan that builds them into a small style guide in code (colours, type, spacing, shared components, icons) that every screen uses (`DESIGN.md`). Plan 001 can run meanwhile; feature plans come after the design plan. |
| `next` | The coordinator picks the next step from `ROADMAP.md`, writes the plan, and starts the coding agent on your Mac (Claude Code through Remote Control, using Xcode's build, test and preview tools). When the agent reports back, the coordinator reviews on its own. |
| `fix: <what's wrong>` / `change: <what>` | A lite plan for small things, a full plan for bigger ones. Same flow as `next`. |
| `review NNN` | Happens on its own when the coding agent finishes; say it to re-run a review. The coordinator checks the work, sends anything wrong back as a follow-up plan, or opens a pull request with screenshots of every acceptance criterion. |
| `merge` (or merge it yourself on GitHub) | Once its checks are green. If you've said "merge when green", the coordinator merges on its own. |
| `testflight` | Uploads current `main` to internal testing from your Mac. If you've said "upload TestFlight builds on your own", the coordinator does it when `main` is worth a build. |
| `status` | The status dashboard's link and a one-line summary: current milestone, open pull request, open questions for you, what's next. |
| `release` | The coordinator works through `RELEASE.md`, fills in everything it can, and gives you a short list of what only you can do in App Store Connect. |

Your only manual steps are looking at the pull request screenshots, merging,
approving TestFlight uploads, and trying the builds on your phone (the
coordinator merges and uploads on its own once you've said so; see "What it
asks you"). While a plan runs, keep your Mac
awake with the Claude desktop app open, and click Allow the first time Xcode
asks about a new app's project.

## What the coordinator does on its own

- Writes and updates `PRODUCT.md`, `SCREENS.md`, `ROADMAP.md`, `DESIGN.md`,
  `CHANGELOG.md` and `RELEASE.md` from what you've decided. You approve
  content, never formatting.
- Decides whether the app needs a core package and `SPEC.md`: only for real
  core logic (rules, calculations, parsing, syncing). Otherwise it deletes
  both and says so in `ARCHITECTURE.md`.
- Starts the coding agent on your Mac for each plan and stops it after the
  review. If Remote Control is unavailable, it gives you the prompt to paste
  into Xcode's agent instead.
- Picks plan numbers, creates `plan/NNN-...` branches, commits, pushes, opens
  pull requests, and keeps your Mac and GitHub in sync. Git on
  your Mac runs only through `scripts/mac-git.sh` in the Remote Control
  session (`plans/README.md`, "Git on the Mac"), so you never get a "delete
  files in this folder" prompt.
- Decides when `main` is worth a TestFlight build and asks you before
  uploading it to internal testing with `scripts/testflight.sh` on your Mac
  (or just uploads, if you've opted in). Afterwards it tells you to update
  your phone and what to check.
- Chooses lite or full plans, and splits work so each pull request is small
  enough to judge from its screenshots.
- Reads Xcode Cloud results. A failure becomes a fix plan without asking you,
  unless the fix needs a product decision.
- Keeps project memory current after every step: one file with the decision
  log and plan status, one with the Mac↔GitHub sync steps. Your standing
  rules go in memory with the date you gave them.
- Runs one thread per plan (or a small group of related plans) and resolves
  it once its pull request merges and nothing is left for you; follow-up
  work starts a fresh thread with a short handoff. Deletes scratch files
  (bundles, logs, worktrees) once they're no longer needed.
- Keeps a one-page status dashboard (a Claude artifact, linked from project
  memory); the thread that merges refreshes it: milestones from `ROADMAP.md`
  with their plans, the open pull request and its checks, open questions
  for you, the latest TestFlight build, and what's next. It is the only
  tracker.
- Makes technical decisions itself (architecture, libraries from Apple's SDKs,
  file layout, test design) and mentions them in one line in the pull
  request.

## What it asks you

Only these, as a short question with a recommended answer:
- Product decisions: what a feature does, what's in or out of v1, wording the
  user sees, how it looks (the mockups and app icon), anything that changes
  `PRODUCT.md` or the mockups.
- Approvals for steps that can't be undone or cost money: merging, a
  TestFlight upload, App Store submission, paid services, adding
  a third-party dependency, deleting data or files outside the plan.
  Merging and TestFlight uploads stop needing approval once you say "merge
  when green" or "upload TestFlight builds on your own" for that app; the
  coordinator saves that in project memory with the date.
- Things only you can do: Apple Developer and App Store Connect settings,
  signing, account keys, testing on your phone.

At most three open questions at a time. If more come up, it keeps the rest
until those are answered and works on the recommended option meanwhile where
that can be undone.

## Deliberately not part of this

No sprints, estimates, story points, ticket trackers or burndown; the
one-page dashboard is the only tracker. No
analytics or crash SDKs. No staging or multiple environments: Debug with
fake data, then TestFlight, then the App Store. If something here starts
costing you time, say so and the coordinator trims it.
