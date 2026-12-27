import Foundation
import Testing
@testable import YNAB_Reconciler

/// The shorter Settings screen (plan 025).
@MainActor
struct SettingsTests {
    private func makeModel() -> ReconcileViewModel {
        let defaults = UserDefaults(suiteName: "SettingsTests-\(UUID().uuidString)")!
        return ReconcileViewModel(
            defaults: defaults,
            credentials: PreviewCredentialStore(),
            pushedLogStorage: MemoryPushedLogStorage()
        )
    }

    @Test func resetRestoresEachMatchingSetting() {
        let matching: [WritableKeyPath<ReconcileSettings, Int>] = [
            \.tolerance, \.reimbursementWindow, \.settleWindow,
            \.amendToleranceCents, \.amendDays, \.scoreFloor, \.shortlistSize
        ]
        for setting in matching {
            var settings = ReconcileSettings.defaults()
            #expect(settings.usesDefaultMatching)
            settings[keyPath: setting] += 1
            #expect(!settings.usesDefaultMatching)
            settings.resetMatching()
            #expect(settings == ReconcileSettings.defaults())
        }
    }

    @Test func resetLeavesEverythingElseAlone() {
        var settings = ReconcileSettings.defaults()
        settings.startDate = Date(timeIntervalSince1970: 0)
        settings.ynabPlanID = "plan"
        settings.partnerHandles = "Alex"
        settings.sharedAccount = true
        settings.heldStatus = "uncleared"
        settings.dryRun = true
        #expect(settings.usesDefaultMatching)
        let before = settings
        settings.tolerance = 2
        settings.resetMatching()
        #expect(settings == before)
    }

    @Test func accountsLineAsksForASignIn() {
        let model = makeModel()
        model.ynabToken = ""
        #expect(model.accountsSummary.text == "Sign in with YNAB")
        #expect(model.accountsSummary.needsAttention)
    }

    @Test func accountsLineNamesWhatIsCompared() {
        let model = makeModel()
        model.ynabToken = "ynab-placeholder"
        model.settings.upAccountID = ""
        model.settings.ynabAccountID = ""
        #expect(model.accountsSummary.text == "All accounts · Not selected")
        #expect(!model.accountsSummary.needsAttention)
    }
}
