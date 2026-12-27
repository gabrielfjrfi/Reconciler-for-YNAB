import Networking
import SwiftUI

/// Links each Up Saver to the YNAB account that holds its money. Nothing is saved until the
/// person confirms.
struct SaverLinksView: View {
    let model: ReconcileViewModel
    @Environment(\.dismiss) private var dismiss
    @State private var choices: [String: SaverLink]
    /// Savers whose choice came from their name and hasn't been changed.
    @State private var suggested: Set<String>

    init(model: ReconcileViewModel) {
        self.model = model
        let directory = model.saverDirectory
        let unlinked = Set(directory.unlinkedSavers.map(\.id))
        let suggestions = directory.suggestions
        var choices: [String: SaverLink] = [:]
        for saver in directory.savers {
            if !unlinked.contains(saver.id) {
                choices[saver.id] = directory.links[saver.id]
            } else if let accountID = suggestions[saver.id] {
                choices[saver.id] = .ynabAccount(id: accountID)
            }
        }
        _choices = State(initialValue: choices)
        _suggested = State(initialValue: Set(suggestions.keys))
    }

    var body: some View {
        let directory = model.saverDirectory
        Form {
            Group {
                Section {
                    Text("Choose the YNAB account that holds each Saver's money. Moves to and from it are then sent as transfers.")
                }

                Section {
                    ForEach(directory.savers, id: \.id) { saver in
                        NavigationLink {
                            SaverAccountPicker(
                                saverName: saver.displayName,
                                accounts: directory.eligibleYNABAccounts,
                                selection: choices[saver.id]
                            ) { link in
                                choices[saver.id] = link
                                suggested.remove(saver.id)
                            }
                        } label: {
                            SaverLinkLabel(
                                name: saver.displayName,
                                choice: choiceName(for: saver.id, in: directory),
                                isSuggested: suggested.contains(saver.id)
                            )
                        }
                    }
                } header: {
                    Text("Up Savers")
                } footer: {
                    Text("Choose \"Not in YNAB\" for a Saver your plan doesn't track. Its moves then ask for a category. Tracking accounts aren't listed, because YNAB needs a category for those.")
                }

                Section {
                    Button {
                        confirm()
                    } label: {
                        Text("Confirm links")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .tint(AppTheme.standout)
                    .foregroundStyle(.white)
                    .disabled(choices.isEmpty)
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle("Saver links")
    }

    /// Nil while nothing is chosen.
    private func choiceName(for saverID: String, in directory: SaverDirectory) -> String? {
        switch choices[saverID] {
        case let .ynabAccount(id): directory.ynabAccountName(id: id)
        case .notInYNAB: "Not in YNAB"
        case nil: nil
        }
    }

    private func confirm() {
        // Links of Savers that aren't listed here, such as those of another Up account, stay.
        var links = model.saverLinks
        for saver in model.saverDirectory.savers {
            links[saver.id] = choices[saver.id]
        }
        model.setSaverLinks(links)
        dismiss()
    }
}

private struct SaverLinkLabel: View {
    let name: String
    let choice: String?
    let isSuggested: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent {
                Text(choice ?? "Choose")
                    .foregroundStyle(choice == nil ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            } label: {
                Text(name)
            }
            if isSuggested {
                Text("Suggested by name")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct SaverAccountPicker: View {
    let saverName: String
    let accounts: [YNABAccountSummary]
    let selection: SaverLink?
    let choose: (SaverLink) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Group {
                Section("YNAB accounts") {
                    if accounts.isEmpty {
                        Text("Your YNAB plan has no other open accounts on budget. Add one in YNAB, then refresh.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(accounts, id: \.id) { account in
                        choiceRow(account.name, link: .ynabAccount(id: account.id))
                    }
                }
                Section {
                    choiceRow("Not in YNAB", link: .notInYNAB)
                }
            }
            .appCardRows()
        }
        .appListSurface()
        .navigationTitle(saverName)
    }

    private func choiceRow(_ title: String, link: SaverLink) -> some View {
        Button {
            choose(link)
            dismiss()
        } label: {
            HStack {
                Text(title)
                Spacer()
                if selection == link {
                    Image(systemName: "checkmark")
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
        }
        .foregroundStyle(.primary)
        .accessibilityAddTraits(selection == link ? .isSelected : [])
    }
}

#if DEBUG
#Preview("Saver links · Suggested") {
    NavigationStack {
        SaverLinksView(model: .sharedAccountLaunch())
    }
}

#Preview("Saver links · AX5") {
    NavigationStack {
        SaverLinksView(model: .sharedAccountLaunch(linked: true))
    }
    .environment(\.dynamicTypeSize, .accessibility5)
}
#endif
