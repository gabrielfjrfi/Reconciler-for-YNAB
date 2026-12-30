# 033b — The Release build and engine tests wait their turn too

The first run of plan 033 showed that the Release build and `swift test` don't
wait for other apps' builds, that two runs started in the same second share one
log file, and that Claude can't delete the `cloud-` branches. Bring over the
template's fixes (`gabrielfjrfi/ios-app-template`, commit b765faa, process
version 2026-12-30.2): `scripts/test.sh` gets `release` and `core`, and the docs
use them. No app code and no protected file changes.

## Acceptance criteria
On the Mac, each with its own log file:
1. `scripts/test.sh core` passes the engine tests.
2. `scripts/test.sh release` succeeds.
3. `scripts/test.sh build` then `scripts/test.sh` passes the whole unit plan.
