import SwiftUI

/// Picks the playlist groups that are locked behind the PIN, or hidden completely.
struct GroupPickerView: View {
    enum Mode {
        case locked, hidden
    }

    let mode: Mode

    @EnvironmentObject private var store: PlaylistStore
    @EnvironmentObject private var parental: ParentalControl

    private var title: String {
        switch mode {
        case .locked: return String(localized: "Locked groups")
        case .hidden: return String(localized: "Hidden groups")
        }
    }

    private var explanation: String {
        switch mode {
        case .locked: return String(localized: "Locked groups are shown only after the PIN is entered.")
        case .hidden: return String(localized: "Hidden groups are never shown.")
        }
    }

    private func isOn(_ group: String) -> Bool {
        switch mode {
        case .locked: return parental.lockedGroups.contains(group)
        case .hidden: return parental.hiddenGroups.contains(group)
        }
    }

    private func toggle(_ group: String) {
        let newValue = !isOn(group)
        switch mode {
        case .locked: parental.setLocked(newValue, group: group)
        case .hidden: parental.setHidden(newValue, group: group)
        }
    }

    var body: some View {
        List {
            Section {
                if store.groups.isEmpty {
                    Text("The playlist has no groups yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(store.groups, id: \.self) { group in
                        Button {
                            toggle(group)
                        } label: {
                            HStack {
                                Text(group)
                                    .foregroundStyle(.primary)
                                Spacer()
                                if isOn(group) {
                                    Image(systemName: "checkmark")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                }
            } footer: {
                Text(explanation)
            }
        }
        .navigationTitle(Text(title))
    }
}
