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
        settings.clearSaverSide = true
        #expect(settings.usesDefaultMatching)
        let before = settings
        settings.tolerance = 2
        settings.resetMatching()
        #expect(settings == before)
    }

    @Test func settingsFromThePreviousVersionHaveNotBeenAskedAboutTheSaverSide() {
        let suiteName = "SettingsTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defer { defaults.removePersistentDomain(forName: suiteName) }
        // What the previous version saved, all at values that aren't the defaults.
        defaults.set(true, forKey: "sharedAccount")
        defaults.set(9, forKey: "reconcileTolerance")
        defaults.set("uncleared", forKey: "heldStatus")
        defaults.set(true, forKey: "dryRun")
        func load() -> ReconcileViewModel {
            ReconcileViewModel(
                defaults: defaults,
                credentials: PreviewCredentialStore(),
                pushedLogStorage: MemoryPushedLogStorage()
            )
        }

        let model = load()
        #expect(model.settings.clearSaverSide == nil)
        #expect(model.settings.sharedAccount)
        #expect(model.settings.tolerance == 9)
        #expect(model.settings.heldStatus == "uncleared")
        #expect(model.settings.dryRun)

        // Saving other settings isn't an answer; using the switch is.
        #expect(model.saveSettings())
        #expect(load().settings.clearSaverSide == nil)
        model.settings.clearSaverSide = true
        #expect(model.saveSettings())
        #expect(load().settings.clearSaverSide == true)
        model.settings.clearSaverSide = false
        #expect(model.saveSettings())
        #expect(load().settings.clearSaverSide == false)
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
