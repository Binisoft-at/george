#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKitCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Paste the Anthropic API key, check it with Anthropic and save it in the Keychain.
///
/// The key is never shown: a secure field, a Paste button (no clipboard prompt on iPhone) and a
/// clear result – "The key works", "Saved – checked when you're online" or what's wrong.
public struct AIKeyField: View {
    private let service: AIService
    private let onSaved: (() -> Void)?

    @State private var draft = ""
    @State private var isSaving = false
    @State private var problem: String?
    @State private var success: String?

    public init(service: AIService, onSaved: (() -> Void)? = nil) {
        self.service = service
        self.onSaved = onSaved
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SecureField("Paste your API key (sk-ant-…)", text: $draft)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                #endif
                .privacySensitive()
                .accessibilityLabel("Anthropic API key")
                .accessibilityHint("Paste the key you created in the Claude Console.")
                .onSubmit { save() }
                .onChange(of: draft) { _, text in
                    guard !text.isEmpty else { return }
                    problem = nil
                    success = nil
                }

            HStack(spacing: 12) {
                PasteButton(payloadType: String.self) { strings in
                    guard let text = strings.first else { return }
                    Task { @MainActor in draft = AIKey.normalized(text) }
                }
                .labelStyle(.titleAndIcon)
                .buttonBorderShape(.capsule)

                Spacer(minLength: 0)

                Button {
                    save()
                } label: {
                    if isSaving {
                        ProgressView()
                            .accessibilityLabel("Checking the key")
                    } else {
                        Text("Check and Save")
                    }
                }
                .primaryActionStyle()
                .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || isSaving)
            }
            #if os(iOS)
            // The separator below starts at the row's inset, not at "Check and Save".
            .alignmentGuide(.listRowSeparatorLeading) { _ in 0 }
            #endif

            if isSaving {
                Text("Checking the key with Anthropic…")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            } else if let problem {
                Label(problem, systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
                    .foregroundStyle(.orange)
                    .accessibilityElement(children: .combine)
            } else if let success {
                Label(success, systemImage: "checkmark.circle.fill")
                    .font(.footnote)
                    .foregroundStyle(.green)
                    .accessibilityElement(children: .combine)
            }
        }
        .padding(.vertical, 4)
    }

    private func save() {
        guard !isSaving else { return }
        let key = AIKey.normalized(draft)
        if let format = AIKey.problem(with: key) {
            problem = format
            AIAnnouncement.post(format)
            return
        }
        isSaving = true
        problem = nil
        success = nil
        Task { @MainActor in
            let message: String
            do {
                let status = try await service.saveKey(key)
                draft = ""
                let place = service.keyLocation == .thisApp
                    ? "It's saved in the Keychain for this app."
                    : "It's saved in your iCloud Keychain for all Binisoft apps."
                message = status == .valid
                    ? "The key works. " + place
                    : "Saved. Anthropic couldn't be reached to check it – that happens again later."
                success = message
                onSaved?()
            } catch let error as AIKeyFormatError {
                message = error.message
                problem = message
            } catch let error as AIError {
                message = error.message
                problem = message
            } catch let error as AIKeychain.SaveError {
                message = error.message
                problem = message
            } catch {
                message = "The key couldn't be saved. Try again."
                problem = message
            }
            isSaving = false
            AIAnnouncement.post(message)
        }
    }
}

/// Reads a result aloud with VoiceOver (checking a key takes a moment).
enum AIAnnouncement {
    @MainActor
    static func post(_ text: String) {
        guard !text.isEmpty else { return }
        #if os(iOS)
        UIAccessibility.post(notification: .announcement, argument: text)
        #elseif os(macOS)
        NSAccessibility.post(element: NSApplication.shared, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        #endif
    }
}
#endif
