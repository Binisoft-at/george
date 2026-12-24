import SwiftUI
import BinisoftKit
import GeorgeCore

/// Settings → George AI: the Anthropic key, the model and the consent (the kit's section), what
/// George may read, the reply language, live coaching, the review after a workout, what George
/// remembers and the chats on this device.
struct GeorgeAISettingsView: View {
    @Environment(GeorgeAIModel.self) private var ai: GeorgeAIModel?

    var body: some View {
        Group {
            if let ai {
                GeorgeAISettingsForm(ai: ai)
            } else {
                MessageView(title: "George AI Isn't Ready", systemImage: "sparkles", message: "Open George again to set up the coach.")
            }
        }
        .navigationTitle("George AI")
        .inlineTitle()
    }
}

/// Settings → George AI on its own (from the chat's menu and its error cards, and `ai-settings`).
struct GeorgeAISettingsSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            GeorgeAISettingsView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .macSheet(width: 560, height: 680)
    }
}

private struct GeorgeAISettingsForm: View {
    @Bindable var ai: GeorgeAIModel

    @State private var addingNote = false
    @State private var confirmDeleteChats = false
    @State private var stored: (count: Int, bytes: Int) = (0, 0)

    var body: some View {
        GroundedForm {
            AISettingsSection(service: ai.service, appName: GeorgeAI.appName, sent: GeorgeAI.sent, notSent: GeorgeAI.notSent)
            if ai.service.hasKey || ai.isDemo {
                sharingSection
                repliesSection
                liveSection
                reviewSection
                memorySection
                chatsSection
            }
        }
        .onAppear {
            // A key added or removed in another Binisoft app shows at once.
            if !ai.isDemo { ai.service.reload() }
            stored = ai.storedChats()
        }
        .sheet(isPresented: $addingNote) {
            MemoryNoteEditor { note in
                ai.updateExtras { $0.addMemoryNote(note) }
            }
        }
        .confirmationDialog("Delete all chats on this device?", isPresented: $confirmDeleteChats, titleVisibility: .visible) {
            Button("Delete All Chats", role: .destructive) {
                ai.deleteAllChats()
                stored = ai.storedChats()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Your workouts, templates and what George remembers stay. Chats can't be brought back.")
        }
    }

    // MARK: What George may read

    private var sharingSection: some View {
        Section {
            Toggle(isOn: $ai.shareHealth) {
                SettingLabel(title: "Share Apple Health values",
                             detail: "Heart rate, active energy, sleep and recovery from Apple Health. Off: George AI only sees what you logged in George.")
            }
            Toggle(isOn: $ai.shareNina) {
                SettingLabel(title: "Share Nina data",
                             detail: "Your recent calories and protein from Nina, to judge energy and recovery.")
            }
            Toggle(isOn: $ai.shareThalia) {
                SettingLabel(title: "Share Thalia goals and Planbasis",
                             detail: planBasisDetail)
            }
        } header: {
            Text("What George may read")
        } footer: {
            Text("These switches are for this device only. Your workouts in George are always part of a chat; photos and your partners' data never are.")
        }
    }

    private var planBasisDetail: String {
        if !ai.sisters.hasPlanBasis {
            return "Your Thalia goals linked to George. Thalia doesn't share your Planbasis yet."
        }
        return "Your Thalia goals linked to George, and your Planbasis from Thalia."
    }

    // MARK: Replies

    private var repliesSection: some View {
        Section {
            Picker("Reply language", selection: Binding(get: { ai.replyLanguage }, set: { ai.replyLanguage = $0 })) {
                ForEach(GeorgeAI.ReplyLanguage.allCases) { language in
                    Text(language.title).tag(language)
                }
            }
            Toggle("Show token use", isOn: $ai.showTokenUse)
        } header: {
            Text("Replies")
        } footer: {
            Text(GeorgeAI.ReplyLanguage.footer + " George picks how much Claude thinks for each task by itself, so the depth above doesn't change George's answers.")
        }
    }

    // MARK: Live coaching

    private var liveSection: some View {
        Section {
            ForEach(GeorgeAI.CueTrigger.allCases) { trigger in
                Toggle(trigger.title, isOn: Binding(
                    get: { ai.liveCueTriggers.contains(trigger) },
                    set: { on in
                        var triggers = ai.liveCueTriggers
                        if on { triggers.insert(trigger) } else { triggers.remove(trigger) }
                        ai.liveCueTriggers = triggers
                    }
                ))
                .disabled(trigger == .slowHeartRateRecovery && !ai.shareHealth)
            }
        } header: {
            Text("Live coaching")
        } footer: {
            Text("During a workout, Ask George answers in one line. These cues come by themselves – at most \(GeorgeAI.maxAutomaticCues) per workout, and only on iPhone, iPad and Mac. Heart-rate cues need Share Apple Health values.")
        }
    }

    private var reviewSection: some View {
        Section {
            Toggle("Review each workout", isOn: Binding(get: { ai.postWorkoutReview }, set: { ai.postWorkoutReview = $0 }))
        } footer: {
            Text("When you finish, George writes a short review: what went well, what to watch and what to change next time. Off: ask for one on the finish screen.")
        }
    }

    // MARK: Memory

    private var memorySection: some View {
        Section {
            if ai.memoryNotes.isEmpty {
                Text("Nothing yet. George asks before it remembers something – or add a note yourself.")
                    .font(.subheadline)
                    .foregroundStyle(Ink.secondary)
            } else {
                ForEach(ai.memoryNotes) { note in
                    MemoryNoteRow(note: note)
                }
                .onDelete { offsets in
                    let ids = offsets.map { ai.memoryNotes[$0].id }
                    ai.updateExtras { extras in
                        for id in ids { _ = extras.removeMemoryNote(id: id) }
                    }
                }
            }
            Button {
                addingNote = true
            } label: {
                Label("Add a Note", systemImage: "plus")
            }
            .disabled(ai.memoryNotes.count >= GeorgeAI.MemoryNote.maxNotes)
        } header: {
            Text("What George remembers")
        } footer: {
            Text("Synced to your devices through iCloud and sent with each chat. Swipe a note to delete it.")
        }
    }

    // MARK: Chats

    private var chatsSection: some View {
        Section {
            LabeledContent("Chats on this device") {
                Text(stored.count == 0 ? "None" : "\(stored.count) · \(ByteCountFormatter.string(fromByteCount: Int64(stored.bytes), countStyle: .file))")
                    .monospacedDigit()
            }
            Button("Delete All Chats", role: .destructive) { confirmDeleteChats = true }
                .disabled(stored.count == 0 && ai.chat.items.isEmpty)
        } header: {
            Text("Chats")
        } footer: {
            Text("Chats are kept on this device only – never in iCloud or in backups.")
        }
    }
}

/// A switch's title with one plain sentence under it.
private struct SettingLabel: View {
    let title: String
    let detail: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(detail)
                .font(.footnote)
                .foregroundStyle(Ink.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MemoryNoteRow: View {
    let note: GeorgeAI.MemoryNote

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: note.category.symbol)
                .foregroundStyle(Tone.accent)
                .frame(width: 22)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.note)
                    .foregroundStyle(Ink.primary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(Ink.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var caption: String {
        var text = note.category.title
        if let expires = note.expiresAt { text += " · until \(expires.formatted(date: .abbreviated, time: .omitted))" }
        return text
    }
}

/// "Add a Note": one sentence, a kind, and optionally an end date.
private struct MemoryNoteEditor: View {
    let save: (GeorgeAI.MemoryNote) -> Void
    @Environment(\.dismiss) private var dismiss

    @State private var text = ""
    @State private var category: GeorgeAI.MemoryNote.Category = .preference
    @State private var ends = false
    @State private var endDate = Calendar.current.date(byAdding: .day, value: 14, to: Date()) ?? Date()

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    TextField("e.g. My left knee doesn't like deep lunges", text: $text, axis: .vertical)
                        .lineLimit(2...4)
                } footer: {
                    Text("\(trimmed.count) of \(GeorgeAI.MemoryNote.maxLength)")
                        .monospacedDigit()
                }
                Section {
                    Picker("Kind", selection: $category) {
                        ForEach(GeorgeAI.MemoryNote.Category.allCases) { kind in
                            Label(kind.title, systemImage: kind.symbol).tag(kind)
                        }
                    }
                    Toggle("Only for a while", isOn: $ends)
                    if ends {
                        DatePicker("Until", selection: $endDate, in: Date()..., displayedComponents: .date)
                    }
                }
            }
            .navigationTitle("Add a Note")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        save(GeorgeAI.MemoryNote(note: trimmed, category: category, expiresAt: ends ? endDate : nil))
                        dismiss()
                    }
                    .disabled(trimmed.isEmpty || trimmed.count > GeorgeAI.MemoryNote.maxLength)
                }
            }
        }
        .macSheet(width: 460, height: 380)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
