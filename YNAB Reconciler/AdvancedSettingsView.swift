import Observation
import SwiftUI

/// Settings most people never change: how entries are matched and sent.
struct AdvancedSettingsView: View {
    @Bindable var model: ReconcileViewModel
    let didSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var showsClearLogWarning = false

    var body: some View {
        Form {
            Group {
                matchingSections

                Section {
                    Button("Reset to defaults") {
                        model.settings.resetMatching()
                    }
                    .disabled(model.settings.usesDefaultMatching)
                    .accessibilityHint("Resets the matching settings above")
                }

                sendingSection

                SettingsStatusSection(message: model.statusMessage)
            }
            .appCardRows()
        }
        .appListSurface()
        .toolbarBackground(.hidden, for: .tabBar)
        .navigationTitle("Advanced")
        .toolbar {
            SettingsSaveButton {
                if model.saveSettings() {
                    dismiss()
                    didSave()
                }
            }
        }
        .confirmationDialog(
            "Clear pushed log?",
            isPresented: $showsClearLogWarning,
            titleVisibility: .visible
        ) {
            Button("Clear log", role: .destructive) {
                model.clearPushedLog()
            }
        } message: {
            Text("Previously sent rows will unlock. Re-sending them will duplicate transactions in YNAB.")
        }
    }

    @ViewBuilder
    private var matchingSections: some View {
        Section("Matching") {
            Stepper(
                "Date tolerance: \(model.settings.tolerance) days",
                value: $model.settings.tolerance,
                in: 0...30
            )
            Stepper(
                model.settings.sharedAccount
                    ? "Refund window: \(model.settings.reimbursementWindow) days"
                    : "Reimbursement window: \(model.settings.reimbursementWindow) days",
                value: $model.settings.reimbursementWindow,
                in: 1...60
            )
            if !model.settings.sharedAccount {
                Stepper(
                    "Settlement window: \(model.settings.settleWindow) days",
                    value: $model.settings.settleWindow,
                    in: 1...90
                )
            }
        }

        Section("Amount corrections") {
            Stepper(
                "Tolerance: \(model.settings.amendToleranceCents) cents",
                value: $model.settings.amendToleranceCents,
                in: 1...1_000
            )
            Stepper(
                "Date window: \(model.settings.amendDays) days",
                value: $model.settings.amendDays,
                in: 1...30
            )
        }

        if !model.settings.sharedAccount {
            Section("Split ranking") {
                Stepper(
                    "Score floor: \(model.settings.scoreFloor)",
                    value: $model.settings.scoreFloor,
                    in: 0...100
                )
                Stepper(
                    "Shortlist size: \(model.settings.shortlistSize)",
                    value: $model.settings.shortlistSize,
                    in: 1...20
                )
            }
        }
    }

    private var sendingSection: some View {
        Section {
            Picker("Pending transactions", selection: $model.settings.heldStatus) {
                Text("Cleared").tag("cleared")
                Text("Uncleared").tag("uncleared")
            }
            .accessibilityHint("The cleared status they get in YNAB")
            Toggle("Mark the Saver side of transfers as cleared", isOn: Binding(
                get: { model.settings.clearSaverSide ?? false },
                set: { model.settings.clearSaverSide = $0 }
            ))
            Toggle("Enter Saver interest", isOn: Binding(
                get: { model.settings.saverInterest ?? false },
                set: { model.settings.saverInterest = $0 }
            ))
            Toggle("Dry run", isOn: $model.settings.dryRun)
                .accessibilityHint("Builds and reports the exact payload without sending it")
                .disabled(model.isSampleMode)
            LabeledContent("Logged Up transactions", value: "\(model.pushedLog.count)")
            Button("Clear pushed log", role: .destructive) {
                showsClearLogWarning = true
            }
            .disabled(model.pushedLog.isEmpty && !model.pushedLogNeedsReset)
        } header: {
            Text("Sending")
        } footer: {
            if model.isSampleMode {
                Text("Sample data never sends anything.")
            } else {
                Text("Clearing the log unlocks sent rows. Sending them again will create duplicates in YNAB.")
            }
        }
    }
}

#if DEBUG
#Preview("Advanced") {
    NavigationStack {
        AdvancedSettingsView(model: .fixturePreview(), didSave: {})
    }
}
#endif
