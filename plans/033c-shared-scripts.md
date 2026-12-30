# 033c — Shared scripts, process version 2026-12-30.4

Bring over the template's changes since 2026-12-30.2
(`gabrielfjrfi/ios-app-template`, commit 09ce5ec). The app doesn't change.

- `scripts/mac-lock.sh`: waiting jobs run in the order they arrived.
- `scripts/mac-git.sh`: also accepts `claude/...` branches.
- `scripts/test.sh`: prints the totals and failures from Xcode's result
  bundle, and keeps the bundle only if something went wrong.
- `plans/README.md`: the matching wording and the version line.

`mac-lock.sh` and `mac-git.sh` are protected in `.claude/settings.json`, so
changing them needs the owner's own word.

## Acceptance criteria
On the Mac:
1. `scripts/test.sh build`, then `scripts/test.sh`, passes the whole unit plan
   and prints a `tests: ...` line that agrees with the log's own total.
2. After the merge, `scripts/mac-git.sh sync main` leaves a clean `main`.
