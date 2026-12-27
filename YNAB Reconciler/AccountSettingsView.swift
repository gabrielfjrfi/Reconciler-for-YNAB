import Observation
import SwiftUI

/// The YNAB sign-in, the Up token and which accounts are compared.
struct AccountSettingsView: View {
    private enum FocusedField: Hashable {
        case upToken
        case ynabToken
        case ynabPlanID
        case ynabAccountID
        case upAccountID
    }

    @Bindable var model: ReconcileViewModel
    let didSave: () -> Void
    let runSetup: () -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: FocusedField?

    var body: some View {
        Form {
            Group {
                Section("YNAB") {
                    ynabSignInRow
                    pickerRow("YNAB plan", kind: .ynabPlan)
                    pickerRow("YNAB account", kind: .ynabAccount)
                }

                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Up API token")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField("Enter your free Up API token", text: $model.upToken)
                            .textContentType(.password)
                            .focused($focusedField, equals: .upToken)
                            .accessibilityLabel("Up API token")
                    }
                    pickerRow("Up account", kind: .upAccount)
                    if !model.saverDirectory.savers.isEmpty {
                        saverLinksRow
                    }
                } header: {
                    Text("Up")
                } footer: {
                    Text("Your token is stored only in this iPhone's Keychain.")
                }

                Section {
                    Button("Run setup again", action: runSetup)
                }

                #if DEBUG
                Section {
                    DisclosureGroup("Developer") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("YNAB API token")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            SecureField("Enter YNAB API token", text: $model.ynabToken)
                                .textContentType(.password)
                                .focused($focusedField, equals: .ynabToken)
                                .accessibilityLabel("YNAB API token")
                                .accessibilityHint("Stored only in the device Keychain")
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("YNAB plan ID")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Enter YNAB plan ID", text: $model.settings.ynabPlanID)
                                .focused($focusedField, equals: .ynabPlanID)
                                .accessibilityLabel("YNAB plan ID")
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("YNAB account ID")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Enter YNAB account ID", text: $model.settings.ynabAccountID)
                                .focused($focusedField, equals: .ynabAccountID)
                                .accessibilityLabel("YNAB account ID")
                        }
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Up account ID (optional)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            TextField("Enter Up account ID", text: $model.settings.upAccountID)
                                .focused($focusedField, equals: .upAccountID)
                                .accessibilityLabel("Up account ID, optional")
                        }
                    }
                }
                #endif

                SettingsStatusSection(message: model.statusMessage)
            }
            .appCardRows()
        }
        .appListSurface()
        .toolbarBackground(.hidden, for: .tabBar)
        .navigationTitle("Accounts")
        .toolbar {
            SettingsSaveButton {
                focusedField = nil
                if model.saveSettings() {
                    dismiss()
                    didSave()
                }
            }
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    focusedField = nil
                }
            }
        }
    }

    private func pickerRow(_ title: String, kind: AccountPickerKind) -> some View {
        NavigationLink {
            AccountPickerScreen(model: model, kind: kind, title: title)
        } label: {
            LabeledContent(title, value: model.selectionDisplayName(for: kind))
        }
    }

    private var saverLinksRow: some View {
        let unlinkedCount = model.saverDirectory.unlinkedSavers.count
        return NavigationLink {
            SaverLinksView(model: model)
        } label: {
            LabeledContent("Saver links") {
                Text(unlinkedCount == 0 ? "All linked" : "\(unlinkedCount) to link")
                    .foregroundStyle(unlinkedCount == 0 ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
            }
        }
    }

    @ViewBuilder
    private var ynabSignInRow: some View {
        switch model.ynabSignInState {
        case .signedOut, .expired:
            VStack(alignment: .leading, spacing: 6) {
                Button("Sign in with YNAB") {
                    Task { await model.signInToYNAB() }
                }
                .buttonStyle(.borderedProminent)
                .tint(AppTheme.standout)
                .foregroundStyle(.white)
                if model.ynabSignInState == .expired {
                    Text("Your YNAB session has expired.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        case let .signedIn(expiresAt):
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Signed in to YNAB")
                    // A session with a refresh token renews itself, so its expiry doesn't matter.
                    if let expiresAt, !model.hasYNABRefreshToken {
                        Text("Expires at \(expiresAt.formatted(date: .omitted, time: .shortened))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                Button("Sign out") {
                    model.signOutOfYNAB()
                }
            }
        }
    }
}

#if DEBUG
#Preview("Accounts") {
    NavigationStack {
        AccountSettingsView(model: .sharedAccountLaunch(linked: true), didSave: {}, runSetup: {})
    }
}
#endif
