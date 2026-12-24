import SwiftUI
import BinisoftKit
import GeorgeCore

/// Something wrong with a partner (a name, a workout's title, unwanted cheers): mute them on this
/// device, remove them (circles you made) or leave, and report it to Binisoft.
struct ReportSheet: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let circleID: UUID
    let user: String

    @State private var confirmRemove = false
    @State private var confirmLeave = false

    var body: some View {
        let circle = partners.circle(id: circleID)
        let name = circle?.content.name(of: user, me: partners.me ?? "") ?? PartnerNames.memberFallback
        GroundedForm {
            Section {
                Toggle(isOn: Binding(get: { partners.isMuted(user, in: circleID) },
                                     set: { partners.setMuted($0, user, in: circleID) })) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mute \(name)")
                        Text("No notifications about them and their cheers are hidden – on this device. They aren't told.")
                            .font(.caption)
                            .foregroundStyle(Ink.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            Section {
                if circle?.isOwner == true {
                    Button("Remove \(name) from \(circle?.name ?? "the Circle")", role: .destructive) { confirmRemove = true }
                } else {
                    Button("Leave \(circle?.name ?? "the Circle")", role: .destructive) { confirmLeave = true }
                }
            } footer: {
                Text(circle?.isOwner == true
                     ? "They leave the circle and what they shared in it is deleted."
                     : "Only the person who made the circle can remove someone. You can always leave.")
            }

            Section {
                Button {
                    if let url = partners.reportMail(about: user, in: circleID) { openURL(url) }
                } label: {
                    Label("Write a Report", systemImage: "exclamationmark.bubble")
                }
            } footer: {
                Text(PartnerStore.supportAddress == nil
                     ? "Opens a mail with the circle and the name. Send it to the support address on George's App Store page and say what happened. Binisoft reads every report."
                     : "Opens a mail to Binisoft with the circle and the name. Say what happened. Binisoft reads every report.")
            }
        }
        .navigationTitle("Report \(name)")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .confirmationDialog("Remove \(name)?", isPresented: $confirmRemove, titleVisibility: .visible) {
            Button("Remove", role: .destructive) {
                Task {
                    if await partners.remove(user, from: circleID) {
                        toasts.show("\(name) removed", symbol: "person.badge.minus")
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Leave this circle?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave", role: .destructive) {
                Task {
                    if await partners.leave(circleID) {
                        toasts.show("You left the circle", symbol: "rectangle.portrait.and.arrow.right")
                        dismiss()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("What you shared in it is deleted.")
        }
        .macSheet(width: 480, height: 480)
    }
}
