# 033d — From plan to TestFlight without interruptions, process version 2026-12-31.1

Bring over the template's changes since 2026-12-30.4
(`gabrielfjrfi/ios-app-template`, commit 248ca10). The app doesn't change.

- `scripts/mac-git.sh`: `sync` accepts uncommitted changes that are already
  the same on GitHub.
- `scripts/mac-lock.sh`: the Mac stays awake while a job waits or runs.
- `scripts/test.sh`: restarts a stuck simulator and repeats the run once; new
  `restart-simulator` command.
- `scripts/testflight.sh`: exit 69 when the Mac can't sign or upload now.
- `.claude/settings.json`: Claude can't create, clone, delete or erase
  simulators, or run or edit the template's `mac-setup.sh`.
- `CLAUDE.md`, `DRIVING.md`, `plans/README.md`: the coding agent commits and
  pushes its own plan branch, and work moves to Xcode Cloud by itself when the
  Mac isn't available.

The scripts and settings are protected. The owner approved this change for all
apps on a card in the hub project on 2026-12-31. One template change isn't on
that card and is left out: `mac-lock.sh` naming the next job in its waiting
message.

## Acceptance criteria
1. `bash -n` passes on every script and `.claude/settings.json` is valid JSON.
2. On the Mac, once the owner has run the template's `scripts/mac-setup.sh`: a
   session commits and pushes a `claude/mac-check` branch with
   `scripts/mac-git.sh`, and `scripts/test.sh restart-simulator` works, without
   a question.
