#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKitCore

/// Settings → AI: the key, the model, the depth, the consent switch and this month's usage.
///
///     Form {
///         AISettingsSection(service: ai, appName: "Nina", sent: AISharing.sent, notSent: AISharing.notSent)
///     }
///
/// The app adds its own rows (e.g. "Send Apple Health values") with `extraRows`.
public struct AISettingsSection<ExtraRows: View>: View {
    private let service: AIService
    private let appName: String
    private let sent: [String]
    private let notSent: [String]
    private let extraRows: ExtraRows

    @State private var askConsent = false
    @State private var confirmRemove = false

    public init(service: AIService, appName: String, sent: [String], notSent: [String],
                @ViewBuilder extraRows: () -> ExtraRows) {
        self.service = service
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
        self.extraRows = extraRows()
    }

    public var body: some View {
        keySection
        if service.hasKey {
            choicesSection
            AIUsageSection(service: service)
        }
    }

    // MARK: Key

    @ViewBuilder
    private var keySection: some View {
        Section {
            if service.hasKey {
                LabeledContent("API key") {
                    Text(service.keyHint ?? "")
                        .monospaced()
                        .accessibilityLabel(Self.spokenHint(service.keyHint))
                }
                keyStatusRow
                Button("Check Key") {
                    Task { await service.validateKey() }
                }
                .disabled(service.keyStatus == .checking)
                Button("Remove Key", role: .destructive) {
                    confirmRemove = true
                }
                .confirmationDialog("Remove the API key?", isPresented: $confirmRemove, titleVisibility: .visible) {
                    Button("Remove Key", role: .destructive) { service.removeKey() }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("AI stops working in all Binisoft apps on all your devices until you paste a key again. The key itself stays valid in the Claude Console.")
                }
            } else {
                AIKeyField(service: service)
                Link(destination: AIConsoleLinks.apiKeys) {
                    Label("Create a key in the Claude Console", systemImage: "arrow.up.right.square")
                }
            }
        } header: {
            // The page is usually titled "AI" already.
            Text("Anthropic API Key")
        } footer: {
            Text(service.hasKey
                 ? "The key is stored in your iCloud Keychain and shared by all Binisoft apps. Anthropic bills your Claude Console account for what you use."
                 : "AI answers come from Claude, by Anthropic, and are billed to your own Claude Console account. Create an API key there and paste it here – once, for all Binisoft apps.")
        }
        .kitRowSurface()
    }

    @ViewBuilder
    private var keyStatusRow: some View {
        switch service.keyStatus {
        case .unchecked:
            EmptyView()
        case .checking:
            HStack(spacing: 8) {
                ProgressView()
                Text("Checking with Anthropic…").foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
        case .valid:
            Label("The key works", systemImage: "checkmark.circle.fill")
                .foregroundStyle(.green)
        case .failed(let error):
            VStack(alignment: .leading, spacing: 4) {
                Label(error.title, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                Text(error.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if error.action == .openConsole {
                    Link("Open Billing in the Claude Console", destination: AIConsoleLinks.billing)
                        .font(.footnote)
                }
            }
            .accessibilityElement(children: .combine)
            if error == .invalidKey {
                AIKeyField(service: service)
            }
        }
    }

    /// "Key ending in x y z 4" – spelled out for VoiceOver.
    static func spokenHint(_ hint: String?) -> String {
        guard let hint else { return "No key" }
        let tail = hint.suffix(4).map { String($0) }.joined(separator: " ")
        return "Key ending in \(tail)"
    }

    // MARK: Choices

    private var choicesSection: some View {
        Section {
            AIModelPicker(service: service)
            AIEffortPicker(service: service)
            Toggle("Send data to Anthropic", isOn: Binding(
                get: { service.hasConsent },
                set: { on in
                    if on { askConsent = true } else { service.withdrawConsent() }
                }
            ))
            .accessibilityHint("Shows what is sent before anything is turned on.")
            .sheet(isPresented: $askConsent) {
                AIConsentSheet(appName: appName, sent: sent, notSent: notSent) {
                    service.giveConsent()
                }
            }
            extraRows
        } header: {
            Text("Assistant")
        } footer: {
            Text(service.hasConsent
                 ? "Turn off \u{201C}Send data to Anthropic\u{201D} to stop all AI features in \(appName). Nothing is sent while it's off."
                 : "Nothing from \(appName) is sent until you turn on \u{201C}Send data to Anthropic\u{201D}.")
        }
        .kitRowSurface()
    }
}

public extension AISettingsSection where ExtraRows == EmptyView {
    init(service: AIService, appName: String, sent: [String], notSent: [String]) {
        self.init(service: service, appName: appName, sent: sent, notSent: notSent) { EmptyView() }
    }
}

// MARK: - Usage

/// Tokens used this month in this app, on this device, with a link to the exact costs.
public struct AIUsageSection: View {
    private let service: AIService

    public init(service: AIService) {
        self.service = service
    }

    public var body: some View {
        let lines = service.usage.lines()
        let total = service.usage.total()
        Section {
            if lines.isEmpty {
                Text("Nothing used yet this month.")
                    .foregroundStyle(.secondary)
            } else {
                LabeledContent("This month") {
                    Text("\(Self.tokens(total.tokens.total)) tokens · \(total.requests) \(total.requests == 1 ? "request" : "requests")")
                }
                .accessibilityElement(children: .combine)
                ForEach(lines) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(service.displayName(for: line.model))
                        Text(Self.detail(line.tally))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Link(destination: AIConsoleLinks.usage) {
                Label("Usage and costs in the Claude Console", systemImage: "arrow.up.right.square")
            }
            Link(destination: AIConsoleLinks.spendLimits) {
                Label("Set a monthly spend limit", systemImage: "gauge.with.dots.needle.33percent")
            }
        } header: {
            Text("Usage")
        } footer: {
            Text("Counted on this device for \(service.appName). The Claude Console shows the exact costs for all apps and devices.")
        }
        .kitRowSurface()
    }

    static func tokens(_ count: Int) -> String {
        count.formatted(.number.notation(.compactName))
    }

    static func detail(_ tally: AIUsage.Tally) -> String {
        let input = tokens(tally.tokens.totalInput)
        let output = tokens(tally.tokens.output)
        var text = "\(input) in · \(output) out"
        if tally.tokens.cacheRead > 0 {
            text += " · \(Int((tally.cacheReadShare * 100).rounded()))% from cache"
        }
        return text
    }
}

// MARK: - Setup in a chat

/// Shown in a chat screen while something is missing: the next step only (key → consent →
/// model), so the owner never has to leave the chat to get started.
public struct AISetupView: View {
    private let service: AIService
    private let appName: String
    private let sent: [String]
    private let notSent: [String]

    @State private var askConsent = false

    public init(service: AIService, appName: String, sent: [String], notSent: [String]) {
        self.service = service
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            switch service.readiness {
            case .needsKey:
                step(number: 1, title: "Add your Anthropic API key",
                     text: "Create a key in the Claude Console and paste it here. It's stored in your iCloud Keychain and works in all Binisoft apps.")
                AIKeyField(service: service)
                Link(destination: AIConsoleLinks.apiKeys) {
                    Label("Open the Claude Console", systemImage: "arrow.up.right.square")
                }
                .font(.subheadline)
            case .needsConsent:
                step(number: 2, title: "Allow sending data",
                     text: "\(appName) asks before anything is sent to Anthropic.")
                Button("Show What Is Sent") { askConsent = true }
                    .primaryActionStyle()
            case .needsModel:
                step(number: 3, title: "Choose a model",
                     text: "Newer models are listed first. You can change it any time in Settings → AI.")
                AIModelPicker(service: service, style: .list)
            case .ready:
                EmptyView()
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .sheet(isPresented: $askConsent) {
            AIConsentSheet(appName: appName, sent: sent, notSent: notSent) {
                service.giveConsent()
            }
        }
    }

    private func step(number: Int, title: String, text: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Step \(number) of 3")
                .font(.caption.weight(.semibold))
                .foregroundStyle(Brand.accent)
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            Text(text)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Errors in a chat

/// A calm error card for a chat turn that failed, with the one action that helps.
public struct AIErrorCard: View {
    private let error: AIError
    private let retry: (() -> Void)?
    private let openSettings: (() -> Void)?
    private let newChat: (() -> Void)?

    public init(_ error: AIError, retry: (() -> Void)? = nil, openSettings: (() -> Void)? = nil, newChat: (() -> Void)? = nil) {
        self.error = error
        self.retry = retry
        self.openSettings = openSettings
        self.newChat = newChat
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(error.title, systemImage: "exclamationmark.bubble.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            Text(error.message)
                .font(.subheadline)
                .fixedSize(horizontal: false, vertical: true)
            actionButton
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 14, cornerRadius: 18)
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder
    private var actionButton: some View {
        switch error.action {
        case .retry:
            if let retry { Button("Try Again", action: retry) }
        case .openSettings, .chooseModel:
            if let openSettings { Button("Open Settings → AI", action: openSettings) }
        case .openConsole:
            Link("Open the Claude Console", destination: error == .spendLimitReached ? AIConsoleLinks.spendLimits : AIConsoleLinks.billing)
        case .newChat:
            if let newChat { Button("Start a New Chat", action: newChat) }
        case .none:
            EmptyView()
        }
    }
}
#endif
