import SwiftUI
import BinisoftKit
import GeorgeCore

/// "Join with a link": for an invite link that didn't open George by itself (copied from a chat,
/// or a link a friend read out). Tapped links and scanned QR codes open George directly.
struct JoinWithLinkView: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(ToastCenter.self) private var toasts
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var joining = false
    @State private var editProfile = false

    var body: some View {
        GroundedForm {
            Section {
                TextField("https://www.icloud.com/share/…", text: $text, axis: .vertical)
                    .lineLimit(1...3)
                    .urlKeyboard()
                    .onSubmit(join)
                    .onChange(of: text) { _, _ in partners.clearProblem() }
                PasteButton(payloadType: String.self) { strings in
                    guard let first = strings.first else { return }
                    Task { @MainActor in text = first }
                }
                .labelStyle(.titleAndIcon)
            } header: {
                Text("Invite link")
            } footer: {
                if let problem = partners.problem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Tone.badText)
                } else {
                    Text("Paste the link a partner sent you. Tapping the link in Messages or Mail, or scanning its QR code with the camera, works too.")
                }
            }

            if !partners.hasProfile {
                Section {
                    Button("Choose Your Name First") { editProfile = true }
                } footer: {
                    Text("Your circle sees this name.")
                }
            }

            Section {
                Button(action: join) {
                    HStack {
                        Text("Join Circle")
                            .font(.headline)
                            .onAccentLabel()
                        if joining {
                            ProgressView()
                                .padding(.leading, Space.xs)
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .primaryActionStyle()
                .disabled(joining || PartnerStore.inviteURL(from: text) == nil || !partners.hasProfile)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
        }
        .navigationTitle("Join with a Link")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
        }
        .sheet(isPresented: $editProfile) {
            NavigationStack { ProfileEditorView() }
        }
        .macSheet(width: 480, height: 460)
    }

    private func join() {
        guard !joining else { return }
        joining = true
        Task {
            let joined = await partners.join(link: text)
            joining = false
            if joined {
                Haptics.success()
                toasts.show("You joined the circle", symbol: "person.3.fill")
                dismiss()
            } else {
                Haptics.warning()
            }
        }
    }
}
