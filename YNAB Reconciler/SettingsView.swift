import Observation
import SwiftUI

/// What the person may change often. Accounts and Advanced hold the rest.
struct SettingsView: View {
    @Bindable var model: ReconcileViewModel
    let didSave: () -> Void
    let runSetup: () -> Void
    @FocusState private var isEditingPartners: Bool

    init(
        model: ReconcileViewModel,
        didSave: @escaping () -> Void = {},
        runSetup: @escaping () -> Void = {}
    ) {
        self.model = model
        self.didSave = didSave
        self.runSetup = runSetup
    }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    // Sample mode's start date is fixed to its data (plan 008).
                    if !model.isSampleMode {
                        startDateSection
                    }
                    sharedAccountSection
                    Section {
                        // Sample mode has no credentials or accounts to show.
                        if !model.isSampleMode {
                            NavigationLink {
                                AccountSettingsView(model: model, didSave: didSave, runSetup: runSetup)
                            } label: {
                                accountsLabel
                            }
                        }
                        NavigationLink("Advanced") {
                            AdvancedSettingsView(model: model, didSave: didSave)
                        }
                    }
                    SettingsStatusSection(message: model.statusMessage)
                    Section {
                        NavigationLink("About Reconciler") {
                            AboutView()
                        }
                    }
                }
                .appCardRows()
            }
            .appListSurface()
            .toolbarBackground(.hidden, for: .tabBar)
            .navigationTitle("Settings")
            .toolbar {
                SettingsSaveButton {
                    isEditingPartners = false
                    if model.saveSettings() {
                        didSave()
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        isEditingPartners = false
                    }
                }
            }
        }
    }

    private var startDateSection: some View {
        Section {
            DatePicker(
                "Start date",
                selection: $model.settings.startDate,
                displayedComponents: .date
            )
            .accessibilityLabel("Start date")
            if model.isStartDateCustom {
                Button("Use 1st of this month") {
                    model.useAutomaticStartDate()
                }
            }
        }
    }

    private var sharedAccountSection: some View {
        Section {
            Toggle("Shared account", isOn: $model.settings.sharedAccount)
            if !model.settings.sharedAccount {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Partner handles")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    TextField("Enter Up display names", text: $model.settings.partnerHandles, axis: .vertical)
                        .focused($isEditingPartners)
                        .accessibilityLabel("Partner handles")
                        .accessibilityHint("Separate multiple handles with commas")
                }
            }
        } footer: {
            if model.settings.sharedAccount {
                Text("Amounts are entered in full.")
            } else if model.settings.partners.isEmpty {
                Text("Without partner handles, every inflow can be treated as a repayment.")
                    .foregroundStyle(.orange)
            } else {
                Text("Separate multiple Up display names with commas.")
            }
        }
    }

    private var accountsLabel: some View {
        let summary = model.accountsSummary
        return VStack(alignment: .leading, spacing: 2) {
            Text("Accounts")
            Text(summary.text)
                .font(.subheadline)
                .foregroundStyle(summary.needsAttention ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
        }
    }
}

/// The Save button at the top of each Settings screen.
struct SettingsSaveButton: ToolbarContent {
    let action: () -> Void

    var body: some ToolbarContent {
        ToolbarItem(placement: .confirmationAction) {
            Button("Save", action: action)
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.standout)
                .foregroundStyle(.white)
        }
    }
}

/// The result of the last action, on whichever Settings screen it happened.
struct SettingsStatusSection: View {
    let message: String?

    var body: some View {
        if let message {
            Section {
                Label(message, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
        }
    }
}

#if DEBUG
#Preview("Settings") {
    SettingsView(model: .fixturePreview())
}

#Preview("Settings · Shared account") {
    SettingsView(model: .sharedAccountLaunch(linked: true))
}

#Preview("Settings · AX5") {
    SettingsView(model: .fixturePreview())
        .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
