import SwiftUI
import GeorgeCore

/// The name partners see and an avatar – George or a symbol, in one of eight colours. Synced to
/// the person's own devices; partners see it in their circles.
struct ProfileEditorView: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    /// Shown before joining: the invitation waits for a name.
    var forInvitation = false

    @State private var name = ""
    @State private var avatar: ProfileAvatar = .default
    @State private var problem: String?
    @State private var loaded = false

    private let columns = [GridItem(.adaptive(minimum: 48, maximum: 56), spacing: Space.xs)]

    var body: some View {
        GroundedForm {
            // The preview on the page ground, on its own above the name card.
            Section {
                PartnerAvatarView(avatar: avatar, size: 88)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: Space.xs, leading: 0, bottom: 0, trailing: 0))
            }

            Section {
                TextField("Your name for partners", text: $name)
                    .onSubmit(save)
                    .onChange(of: name) { _, _ in problem = nil }
                    .accessibilityLabel("Your name for partners")
            } header: {
                Text(forInvitation ? "Before you join" : "Your name")
            } footer: {
                if let problem {
                    Label(problem, systemImage: "exclamationmark.circle")
                        .foregroundStyle(Tone.badText)
                } else {
                    Text("Only people in your circles see it. A first name or a nickname is enough.")
                }
            }

            Section("Avatar") {
                LazyVGrid(columns: columns, spacing: Space.xs) {
                    avatarChoice(.buddy(color: avatar.color), label: "George")
                    ForEach(ProfileAvatar.symbols, id: \.self) { symbol in
                        avatarChoice(.symbol(symbol, color: avatar.color), label: symbol)
                    }
                }
                .padding(.vertical, Space.xxs)
            }

            Section("Colour") {
                LazyVGrid(columns: columns, spacing: Space.xs) {
                    ForEach(ProfileAvatar.colors, id: \.self) { token in
                        Button {
                            avatar = ProfileAvatar(kind: avatar.kind, name: avatar.name, color: token)
                            Haptics.tap()
                        } label: {
                            Circle()
                                .fill(ProfileAvatar.tint(for: token))
                                .frame(width: 36, height: 36)
                                .overlay {
                                    if avatar.color == token {
                                        Image(systemName: "checkmark")
                                            .font(.footnote.weight(.bold))
                                            .foregroundStyle(ProfileAvatar.ink(for: token, colorScheme))
                                    }
                                }
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(ProfileAvatar.colorName(token))
                        .accessibilityAddTraits(avatar.color == token ? .isSelected : [])
                    }
                }
                .padding(.vertical, Space.xxs)
            }
        }
        .navigationTitle(forInvitation ? "Your Name" : "Your Profile")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button(forInvitation ? "Join" : "Save", action: save)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            name = partners.displayName ?? ""
            avatar = partners.avatar
        }
        .macSheet(width: 460, height: 620)
    }

    private func avatarChoice(_ choice: ProfileAvatar, label: String) -> some View {
        let isSelected = choice.kind == avatar.kind && choice.name == avatar.name
        return Button {
            avatar = choice
            Haptics.tap()
        } label: {
            PartnerAvatarView(avatar: choice, size: 44)
                .overlay {
                    Circle().strokeBorder(isSelected ? Tone.selected : Color.clear, lineWidth: 2.5)
                        .padding(-3)
                }
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(choice.kind == .buddy ? "George" : label.replacingOccurrences(of: ".", with: " "))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func save() {
        if let problem = partners.saveProfile(name: name, avatar: avatar) {
            self.problem = problem.text
            Haptics.warning()
            return
        }
        Haptics.success()
        dismiss()
    }
}
