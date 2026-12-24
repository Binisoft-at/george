import SwiftUI
import BinisoftKit
import GeorgeCore

/// What partners see: everything from George's own training unless turned off here. Apple Health
/// is never shared. Also the place to delete all partner data (App Review 5.1.1(v)).
struct SharingChoicesView: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var confirmDelete = false
    @State private var deleting = false

    var body: some View {
        GroundedForm {
            Section {
                ForEach(PartnerSharing.Choice.allCases) { choice in
                    Toggle(isOn: Binding(get: { partners.sharing[choice] },
                                         set: { partners.setSharing(choice, $0) })) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(choice.title)
                            Text(choice.detail)
                                .font(.caption)
                                .foregroundStyle(Ink.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            } header: {
                Text("Your circles see")
            } footer: {
                Text("A change reaches your circles within a minute and covers the last 12 weeks.")
            }

            Section {
                Label {
                    Text("Nothing from Apple Health is ever shared – no heart rate, calories, body values or workouts from other apps.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "heart.slash")
                        .foregroundStyle(Ink.secondary)
                }
                .font(.subheadline)
                .foregroundStyle(Ink.secondary)
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    HStack {
                        Label("Delete Partner Data", systemImage: "trash")
                        if deleting {
                            Spacer()
                            ProgressView()
                        }
                    }
                }
                .disabled(deleting)
            } footer: {
                Text("Leaves every circle, ends the circles you made, deletes what you shared and your partner name. Your workouts stay.")
            }
        }
        .navigationTitle("What Partners See")
        .inlineTitle()
        .confirmationDialog("Delete all partner data?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Delete Partner Data", role: .destructive) { delete() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your circles lose what you shared, and circles you made end for everyone. This can't be undone.")
        }
        .macSheet(width: 520, height: 680)
    }

    private func delete() {
        deleting = true
        Task {
            let done = await partners.deleteAllPartnerData()
            deleting = false
            if done {
                Haptics.success()
                toasts.show("Partner data deleted", symbol: "trash")
                dismiss()
            } else {
                Haptics.warning()
            }
        }
    }
}
