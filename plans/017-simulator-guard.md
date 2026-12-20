# 017 — Tests refuse to run on a physical device

## Goal
If the app tests are ever started on the owner's iPhone instead of a
simulator, every test fails at once with a clear message, instead of running
against a real device (and its Keychain). Nothing changes for the user.

## Milestone
M2 Process foundations (`ROADMAP.md`). No screen changes.

## Why
The iOS app template requires a `SimulatorGuard` in the app test target
(template `plans/001-project-setup.md`, section 4). Xcode's test tools run
on whatever destination is active, which can be the owner's phone. The
template migration found no such guard here. Tests already read data only
from the app bundle (no `#filePath` reads), so nothing else is needed.

## Scope
Only the `YNAB ReconcilerTests` target. Not the app target, not
`TransactionKit/` (its tests run on the Mac through `swift test`).

### 1. `YNAB ReconcilerTests/SimulatorGuard.swift` (new)
A Swift Testing trait that fails a test before it runs when not on a
simulator:

```swift
import Testing

/// Fails every test it is applied to when the tests run on a physical device.
struct SimulatorGuard: SuiteTrait, TestTrait, TestScoping {
    var isRecursive: Bool { true }

    func provideScope(
        for test: Test,
        testCase: Test.Case?,
        performing function: @Sendable () async throws -> Void
    ) async throws {
        #if targetEnvironment(simulator)
        try await function()
        #else
        Issue.record("App tests run only on a simulator (scripts/test.sh). This is a physical device; nothing was run.")
        #endif
    }
}

extension Trait where Self == SimulatorGuard {
    static var simulatorOnly: Self { SimulatorGuard() }
}
```

If the installed Swift Testing has no `TestScoping`, stop with an Open
question rather than choosing another mechanism.

### 2. `YNAB ReconcilerTests/YNAB_ReconcilerTests.swift`
Add `@Suite(.simulatorOnly)` to each of the nine top-level suites
(`StartDateTests`, `AppLinksTests`, `YNABSignInTests`, `GuidedSetupTests`,
`SampleModeTests`, `SampleDataPolishTests`, `RepaidAmendRowTests`,
`SignInPromptTests`, `UnmatchedRepaymentTests`), keeping `@MainActor`. No
other change to any test.

### 3. `YNAB ReconcilerTests/SimulatorGuardTests.swift` (new)
`@Suite(.simulatorOnly) struct SimulatorGuardTests` with one test,
`runsOnASimulator()`: `#expect` that
`ProcessInfo.processInfo.environment["SIMULATOR_DEVICE_NAME"] != nil`. It
documents the guard and passes under `scripts/test.sh`.

## Must not change
- App code, the app target's build settings, signing, versions.
- `TransactionKit/`, `Fixtures/`, `SampleData/`.
- Any existing test's body or expectations.

## Acceptance criteria
1. `scripts/test.sh build` succeeds.
2. `scripts/test.sh` (the whole unit plan) passes on iPhone 18 Pro, with one
   more test than before (90 app tests before this plan).
3. Reading the code shows every top-level suite carries `.simulatorOnly`.
No screenshots: nothing on screen changes. State this in the response.

## Tests
`SimulatorGuardTests/runsOnASimulator` (new). Run the whole unit plan once
(acceptance criterion 2). Engine tests: `swift test --package-path
TransactionKit`, unchanged, all pass.

## To check on the phone
None. Do not run the tests on a device to prove the guard.
