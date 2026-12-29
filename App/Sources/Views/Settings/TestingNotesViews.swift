import SwiftUI
import PhotosUI
import UniformTypeIdentifiers
import BinisoftKit
import GeorgeCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// Testing notes (docs/TESTING_NOTES.md): the list with the export, and one note being written. The
// same views on iPhone, iPad (from the testing button or Settings) and the Mac (its Testing Notes
// window). They read `TestingNotesStore.shared` only, so they need no environment.

/// All notes, the unsent ones first, with Send as File and Copy as Text.
struct TestingNotesView: View {
    /// Settings shows the button's switch at the top (iPhone and iPad).
    var showsButtonSwitch = false
    /// Mac: the Testing Notes window opens the Help menu's new note (Settings → Testing Notes doesn't).
    var receivesMenuNotes = false

    private var store: TestingNotesStore { .shared }
    @State private var editing: EditedNote?
    @State private var shareURL: URL?
    @State private var shareIDs: [UUID] = []
    @State private var copied = false
    @State private var exportFailed = false
    @State private var confirmDeleteSent = false
    #if os(macOS)
    @State private var exportDocument: ZipDocument?
    #endif

    var body: some View {
        GroundedForm {
            #if os(iOS)
            if showsButtonSwitch {
                Section {
                    Toggle(isOn: Binding(get: { store.buttonIsOn }, set: { store.setButton(on: $0) })) {
                        Label("Testing Button", systemImage: "ladybug")
                    }
                    .disabled(!store.buildResolved)
                    if store.buttonIsOn && store.hiddenForNow {
                        // Hide for Now: on, but out of sight until George comes back to the front.
                        LabeledContent("Hidden for now") {
                            Button("Show Again") { store.hiddenForNow = false }
                        }
                    }
                } footer: {
                    Text("A small button on every screen: tap it for a note with a screenshot, hold it for more, drag it to the other edge.")
                }
            }
            #endif

            if store.notes.isEmpty {
                Section {
                    ContentUnavailableView {
                        Label("No Testing Notes", systemImage: "ladybug")
                    } description: {
                        Text(emptyText)
                    }
                    .listRowBackground(Color.clear)
                }
            } else {
                sendSection
                let unsent = store.notes.filter { !$0.isSent }.reversed()
                if !unsent.isEmpty {
                    Section("To Send") {
                        ForEach(Array(unsent)) { note in row(note) }
                    }
                }
                let sent = store.sent.reversed()
                if !sent.isEmpty {
                    Section {
                        ForEach(Array(sent)) { note in row(note) }
                    } header: {
                        Text("Sent")
                    } footer: {
                        Button("Delete Sent Notes…", role: .destructive) { confirmDeleteSent = true }
                            .font(.footnote)
                            .padding(.top, Space.xs)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .navigationTitle("Testing Notes")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button {
                    editing = EditedNote(note: store.draft(screenshot: nil), isNew: true)
                } label: {
                    Label("New Note", systemImage: "square.and.pencil")
                }
            }
        }
        .safeAreaInset(edge: .bottom) { undoBar }
        #if os(iOS)
        .background(ShareFileSheet(url: $shareURL) { finished in
            if finished { store.markSent(shareIDs) }
            store.removeExportFiles()
        })
        #endif
        .sheet(item: $editing) { edited in
            TestingNoteSheet(note: edited.note, isNew: edited.isNew) { editing = nil }
        }
        .confirmationDialog("Delete the sent notes and their screenshots?", isPresented: $confirmDeleteSent, titleVisibility: .visible) {
            Button("Delete \(store.sent.count == 1 ? "1 Note" : "\(store.sent.count) Notes")", role: .destructive) { store.deleteSent() }
        }
        .alert("The zip couldn't be made", isPresented: $exportFailed) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("Try Copy as Text, or write to the chat what happened.")
        }
        #if os(macOS)
        .fileExporter(isPresented: Binding(get: { exportDocument != nil }, set: { if !$0 { exportDocument = nil } }),
                      document: exportDocument, contentType: .zip, defaultFilename: exportDocument?.fileName) { result in
            if case .success = result { store.markSent(shareIDs) }
            exportDocument = nil
        }
        .onAppear(perform: openPendingDraft)
        .onChange(of: store.pendingDraft?.id) { openPendingDraft() }
        .onChange(of: editing?.id) {
            // A note was closed: the one waiting from the Help menu opens once that sheet is gone.
            guard editing == nil, store.pendingDraft != nil else { return }
            Task {
                try? await Task.sleep(for: .milliseconds(400))
                openPendingDraft()
            }
        }
        #endif
        .onDisappear { store.dropUndo() }
    }

    private var emptyText: String {
        #if os(macOS)
        return "Help → New Testing Note… (⌃⌘T) writes down what you notice, with a screenshot of the window. Send them all from here when you're done."
        #else
        if !store.buttonIsOn {
            return "Switch on the Testing Button for notes with a screenshot of the screen you're on – or write one with New Note. Send them all from here when you're done."
        }
        return "Tap the ladybug button for a note with a screenshot of the screen you're on – or hold it for more. Send them all from here when you're done."
        #endif
    }

    // MARK: Send

    @ViewBuilder
    private var sendSection: some View {
        let unsent = store.unsent
        Section {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(unsent.isEmpty ? "Everything is sent" : (unsent.count == 1 ? "1 note to send" : "\(unsent.count) notes to send"))
                    .font(.headline)
                    .foregroundStyle(Ink.primary)
                let pictures = unsent.reduce(0) { $0 + $1.images.count }
                if !unsent.isEmpty {
                    Text(pictures == 0 ? "No screenshots" : (pictures == 1 ? "1 screenshot" : "\(pictures) screenshots"))
                        .font(.subheadline)
                        .foregroundStyle(Ink.secondary)
                }
                // Side by side while both labels fit, else one above the other.
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xs) { sendButton(all: unsent.isEmpty); copyButton(all: unsent.isEmpty) }
                    VStack(spacing: Space.xs) { sendButton(all: unsent.isEmpty); copyButton(all: unsent.isEmpty) }
                }
            }
            .padding(.vertical, Space.xxs)
            let copiedUnsent = unsent.filter { store.copiedIDs.contains($0.id) }
            if !copiedUnsent.isEmpty {
                // Copy as Text can't know whether the words were pasted: one tap once they were.
                Button(copiedUnsent.count == 1 ? "Pasted? Mark the Copied Note as Sent" : "Pasted? Mark the \(copiedUnsent.count) Copied as Sent") {
                    store.markSent(copiedUnsent.map(\.id))
                }
            } else if !unsent.isEmpty {
                Button("Mark All as Sent") { store.markSent(unsent.map(\.id)) }
            }
        } footer: {
            Text(sendFooter)
        }
    }

    private var sendFooter: String {
        #if os(macOS)
        let file = "Send as File saves one zip with NOTES.md and the screenshots, to attach to a message or drag into a chat."
        #else
        let file = "Send as File makes one zip with NOTES.md and the screenshots – save it to Files and attach it to a chat, or send it by Mail or Messages."
        #endif
        return file + " Copy as Text is the words alone, to paste. Screenshots show what was on the screen, Health values too – look at them before you send. Notes stay on this device until you send them."
    }

    private func sendButton(all: Bool) -> some View {
        Button {
            export(includeSent: all)
        } label: {
            // Sized by the longer title, so the pair doesn't jump between side by side and stacked.
            ZStack {
                Label("Send All Again", systemImage: "square.and.arrow.up").hidden().accessibilityHidden(true)
                Label(all ? "Send All Again" : "Send as File", systemImage: "square.and.arrow.up")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle(shape: .rounded, prominent: true))
    }

    private func copyButton(all: Bool) -> some View {
        Button {
            copyText(includeSent: all)
        } label: {
            ZStack {
                Label("Copy as Text", systemImage: "doc.on.doc").hidden().accessibilityHidden(true)
                Label(copied ? "Copied" : "Copy as Text", systemImage: copied ? "checkmark" : "doc.on.doc")
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle(shape: .rounded))
    }

    private func export(includeSent: Bool) {
        guard let package = store.package(includeSent: includeSent) else { return }
        shareIDs = package.notes.map(\.id)
        do {
            #if os(iOS)
            shareURL = try store.zipFile(for: package)
            #else
            exportDocument = ZipDocument(data: try store.zipData(for: package), fileName: package.fileName)
            #endif
        } catch {
            AppLog.error("Testing notes zip: \(error.localizedDescription)", category: "testing")
            exportFailed = true
        }
    }

    private func copyText(includeSent: Bool) {
        guard let package = store.package(includeSent: includeSent) else { return }
        #if os(iOS)
        UIPasteboard.general.string = package.text
        #else
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(package.text, forType: .string)
        #endif
        store.noteCopied(package.notes.map(\.id))
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(2))
            copied = false
        }
    }

    // MARK: Rows

    private func row(_ note: TestingNote) -> some View {
        Button {
            editing = EditedNote(note: note, isNew: false)
        } label: {
            TestingNoteRow(note: note)
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button(role: .destructive) { store.delete(note) } label: { Label("Delete", systemImage: "trash") }
        }
        .contextMenu {
            Button(role: .destructive) { store.delete(note) } label: { Label("Delete", systemImage: "trash") }
        }
    }

    @ViewBuilder
    private var undoBar: some View {
        if store.recentlyDeleted != nil {
            HStack {
                Text("Note deleted")
                    .foregroundStyle(Ink.primary)
                Spacer()
                Button("Undo") { store.undoDelete() }
                    .fontWeight(.semibold)
            }
            .padding(.horizontal, Space.m)
            .padding(.vertical, Space.s)
            .background(.regularMaterial, in: Capsule())
            .padding(.horizontal, Space.m)
            .padding(.bottom, Space.xs)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    #if os(macOS)
    /// Help → New Testing Note…: the draft with the window's screenshot opens here – in the Testing
    /// Notes window only, and once no other note is open (it waits until that one is closed).
    private func openPendingDraft() {
        guard receivesMenuNotes, editing == nil, let draft = store.takePendingDraft() else { return }
        editing = EditedNote(note: draft, isNew: true)
    }
    #endif
}

private struct EditedNote: Identifiable {
    let note: TestingNote
    let isNew: Bool
    var id: UUID { note.id }
}

/// One note in the list: its kind, the first lines, where and when, the first screenshot.
private struct TestingNoteRow: View {
    let note: TestingNote

    var body: some View {
        HStack(alignment: .top, spacing: Space.s) {
            Image(systemName: note.kind.symbol)
                .font(.body)
                .foregroundStyle(Ink.secondary)
                .frame(width: 24)
                .accessibilityLabel(note.kind.title)
            VStack(alignment: .leading, spacing: 2) {
                Text(note.text.isEmpty ? "Screenshot" : note.text)
                    .foregroundStyle(Ink.primary)
                    .lineLimit(3)
                Text(meta)
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: Space.xs)
            if let first = note.images.first {
                TestingThumbnail(name: first, side: 44)
                    .overlay(alignment: .bottomTrailing) {
                        if note.images.count > 1 {
                            Text("\(note.images.count)")
                                .font(.caption2.bold())
                                .padding(.horizontal, 4)
                                .background(.regularMaterial, in: Capsule())
                                .offset(x: 4, y: 4)
                        }
                    }
            }
        }
        .contentShape(Rectangle())
        .opacity(note.isSent ? 0.7 : 1)
        .accessibilityElement(children: .combine)
    }

    private var meta: String {
        var parts: [String] = []
        if let place = note.place, !place.isEmpty { parts.append(place) }
        parts.append(note.createdAt.formatted(date: .abbreviated, time: .shortened))
        if let sent = note.exportedAt { parts.append("sent \(sent.formatted(date: .abbreviated, time: .omitted))") }
        return parts.joined(separator: " · ")
    }
}

/// A stored picture, square-cropped.
struct TestingThumbnail: View {
    let name: String
    var side: CGFloat = 72

    var body: some View {
        Group {
            if let image = Self.image(name) {
                image.resizable().scaledToFill()
            } else {
                Ground.raised.overlay(Image(systemName: "photo").foregroundStyle(Ink.tertiary))
            }
        }
        .frame(width: side, height: side)
        .clipShape(RoundedRectangle(cornerRadius: side > 60 ? 12 : 8, style: .continuous))
        .accessibilityLabel("Screenshot")
    }

    static func image(_ name: String) -> Image? {
        guard let data = TestingNotesStore.shared.imageData(name) else { return nil }
        #if os(iOS)
        return UIImage(data: data).map(Image.init(uiImage:))
        #else
        return NSImage(data: data).map(Image.init(nsImage:))
        #endif
    }
}

// MARK: - One note

/// Writing or changing a note: the kind, the words (dictation works), where it was, the screenshots
/// (remove one, add more from Photos). Saved with Save; Cancel throws away a new note and its screenshot.
struct TestingNoteSheet: View {
    let isNew: Bool
    let onClose: () -> Void

    private let original: TestingNote
    @State private var note: TestingNote
    @State private var picks: [PhotosPickerItem] = []
    @State private var session = TestingEditSession()
    @State private var viewing: String?
    #if os(macOS)
    @State private var choosingFiles = false
    #endif
    @FocusState private var textFocused: Bool

    private var store: TestingNotesStore { .shared }

    init(note: TestingNote, isNew: Bool, onClose: @escaping () -> Void) {
        self.isNew = isNew
        self.onClose = onClose
        original = note
        _note = State(initialValue: note)
    }

    private var changed: Bool { note != original }

    var body: some View {
        NavigationStack {
            GroundedForm {
                Section {
                    Picker("Kind", selection: $note.kind) {
                        ForEach(TestingNote.Kind.allCases, id: \.self) { kind in
                            Text(kind.title).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    TextField(prompt, text: $note.text, axis: .vertical)
                        .lineLimit(4...12)
                        .focused($textFocused)
                }

                Section {
                    if !note.images.isEmpty {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: Space.s) {
                                ForEach(note.images, id: \.self) { name in
                                    Button { viewing = name } label: { TestingThumbnail(name: name, side: 96) }
                                        .buttonStyle(.plain)
                                        .overlay(alignment: .topTrailing) {
                                            Button {
                                                note.images.removeAll { $0 == name }
                                            } label: {
                                                Image(systemName: "xmark.circle.fill")
                                                    .symbolRenderingMode(.palette)
                                                    .foregroundStyle(.white, .black.opacity(0.6))
                                                    .font(.title3)
                                            }
                                            .buttonStyle(.plain)
                                            .offset(x: 6, y: -6)
                                            .accessibilityLabel("Remove Screenshot")
                                        }
                                }
                            }
                            .padding(.vertical, Space.xs)
                            .padding(.trailing, Space.xs)
                        }
                    }
                    PhotosPicker(selection: $picks, maxSelectionCount: 6, matching: .images) {
                        Label("Add from Photos", systemImage: "photo.on.rectangle")
                    }
                    #if os(macOS)
                    Button {
                        choosingFiles = true
                    } label: {
                        Label("Add Picture Files…", systemImage: "folder")
                    }
                    #endif
                } header: {
                    HStack(spacing: Space.xs) {
                        Text(note.images.count == 1 ? "1 Screenshot" : "\(note.images.count) Screenshots")
                        if session.loading > 0 {
                            ProgressView()
                                .controlSize(.small)
                                .accessibilityLabel("Adding pictures")
                        }
                    }
                }

                Section {
                    TextField("Where in the app", text: Binding(get: { note.place ?? "" }, set: { note.place = $0.isEmpty ? nil : $0 }))
                } header: {
                    Text("Where")
                } footer: {
                    Text(contextLine)
                }
            }
            .formStyle(.grouped)
            .navigationTitle(isNew ? "New Testing Note" : "Testing Note")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { close(saving: false) }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { close(saving: true) }
                        .disabled(!note.hasContent || (!isNew && !changed) || session.loading > 0)
                }
            }
            .onChange(of: picks) { addPicks() }
            #if os(macOS)
            .fileImporter(isPresented: $choosingFiles, allowedContentTypes: [.image], allowsMultipleSelection: true) { result in
                guard case .success(let urls) = result else { return }
                for url in urls {
                    let scoped = url.startAccessingSecurityScopedResource()
                    defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                    if let data = try? Data(contentsOf: url), let name = store.storeImage(data) {
                        session.created.insert(name)
                        store.hold([name], for: session.id)
                        note.images.append(name)
                    }
                }
            }
            #endif
            .sheet(item: Binding(get: { viewing.map(ViewedPicture.init) }, set: { viewing = $0?.name })) { picture in
                TestingPictureView(name: picture.name)
            }
        }
        .interactiveDismissDisabled(changed || session.loading > 0)
        .tint(Tone.accent)
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
        .onAppear {
            store.hold(Set(original.images), for: session.id)
            if isNew { textFocused = true }
        }
        .onDisappear {
            // Swiped away without changes (or its window closed): like Cancel.
            if !session.finished { finish(saving: false) }
        }
    }

    private var prompt: String {
        switch note.kind {
        case .bug: return "What happened – and what did you expect?"
        case .idea: return "What would make it better?"
        case .note: return "What do you want to say?"
        }
    }

    private var contextLine: String {
        let c = note.context
        return ([c.appVersion] + [c.platform, c.device, c.system, c.appearance, c.textSize.map { "Text \($0)" }].compactMap { $0 })
            .joined(separator: " · ")
    }

    /// Photos load one after the other; Save waits for them. Once the note is closed, nothing more is
    /// stored.
    private func addPicks() {
        let items = picks
        guard !items.isEmpty else { return }
        picks = []
        let session = session
        let store = store
        session.loading += 1
        session.tasks.append(Task { @MainActor in
            defer { session.loading -= 1 }
            for item in items {
                let data = try? await item.loadTransferable(type: Data.self)
                guard !session.finished, !Task.isCancelled else { return }
                if let data, let name = store.storeImage(data) {
                    session.created.insert(name)
                    store.hold([name], for: session.id)
                    note.images.append(name)
                }
            }
        })
    }

    private func close(saving: Bool) {
        finish(saving: saving)
        onClose()
    }

    /// Saves or not; then deletes every picture of this edit that no note keeps – the new note's
    /// screenshot after Cancel, a picture removed with ✕, one added and removed again.
    private func finish(saving: Bool) {
        guard !session.finished else { return }
        session.finished = true
        session.tasks.forEach { $0.cancel() }
        if saving { store.save(note, original: original) }
        store.release(session.id)
        store.purge(session.created.union(original.images).union(note.images))
    }
}

/// What one open editor stored: the pictures it added and the Photos loads still running.
@MainActor
@Observable
final class TestingEditSession {
    let id = UUID()
    var loading = 0
    @ObservationIgnored var finished = false
    @ObservationIgnored var created: Set<String> = []
    @ObservationIgnored var tasks: [Task<Void, Never>] = []
}

private struct ViewedPicture: Identifiable {
    let name: String
    var id: String { name }
}

/// A screenshot at full size.
private struct TestingPictureView: View {
    let name: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let image = TestingThumbnail.image(name) {
                    ScrollView([.horizontal, .vertical]) {
                        image.resizable().scaledToFit()
                            .containerRelativeFrame([.horizontal, .vertical])
                    }
                } else {
                    ContentUnavailableView("Screenshot missing", systemImage: "photo")
                }
            }
            .navigationTitle("Screenshot")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 520, minHeight: 640)
        #endif
    }
}

// MARK: - Export helpers

#if os(iOS)
/// The share sheet for a file: "Save to Files", Mail, Messages, AirDrop … Calls `completed` when it
/// closes – with true when the file went somewhere.
struct ShareFileSheet: UIViewControllerRepresentable {
    @Binding var url: URL?
    var completed: (Bool) -> Void

    func makeUIViewController(context: Context) -> UIViewController {
        let host = UIViewController()
        host.view.isUserInteractionEnabled = false
        return host
    }

    func updateUIViewController(_ host: UIViewController, context: Context) {
        guard let url, host.presentedViewController == nil else { return }
        let binding = $url
        let done = completed
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        // iPad: a popover in the middle of the list, without an arrow.
        activity.popoverPresentationController?.sourceView = host.view
        activity.popoverPresentationController?.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 0, height: 0)
        activity.popoverPresentationController?.permittedArrowDirections = []
        activity.completionWithItemsHandler = { _, finished, _, _ in
            done(finished)
            binding.wrappedValue = nil
        }
        DispatchQueue.main.async {
            guard host.presentedViewController == nil, host.view.window != nil else {
                binding.wrappedValue = nil
                return
            }
            host.present(activity, animated: true)
        }
    }
}
#endif

#if os(macOS)
/// The zip for the file exporter.
struct ZipDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.zip] }
    let data: Data
    let fileName: String

    init(data: Data, fileName: String) {
        self.data = data
        self.fileName = fileName
    }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
        fileName = configuration.file.filename ?? "George-Testing.zip"
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
#endif
