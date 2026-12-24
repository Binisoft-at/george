#if os(iOS) || os(macOS)
import Foundation
import Observation
import BinisoftKitCore

/// Everything an app needs to use AI: the key (Keychain), the model list, the chosen model and
/// depth, the consent and the monthly token tally. Create one per app at launch and hand it to
/// Settings → AI (`AISettingsSection`) and to the chat screen.
///
/// - The key lives only in the Keychain (`AIKeychain`); this object knows only its hint.
/// - The chosen model is stored per app; the last choice made in any Binisoft app is the default
///   for apps where nothing was chosen yet (shared App Group defaults). Nothing is chosen
///   automatically: until the owner picks one, `readiness` is `.needsModel`.
/// - Consent is stored on this device with the app's `consentVersion`; raising the version
///   asks again. Without it, `makeConversation` refuses.
@MainActor
@Observable
public final class AIService {
    /// What's missing before a chat can start, in the order the owner fixes it.
    public enum Readiness: Sendable, Equatable {
        case ready
        case needsKey
        case needsConsent
        case needsModel
    }

    /// The result of checking the key against the API.
    public enum KeyStatus: Sendable, Equatable {
        /// Saved, not checked since launch.
        case unchecked
        case checking
        /// The API accepted it (the model list loaded).
        case valid
        case failed(AIError)
    }

    public let appName: String
    /// Raise it when the app starts sending something new; consent is asked again.
    public let consentVersion: Int

    public private(set) var hasKey = false
    /// `sk-ant-…xyz4`, nil without a key.
    public private(set) var keyHint: String?
    public private(set) var keyStatus: KeyStatus = .unchecked
    /// Where the key is stored (after saving in this session).
    public private(set) var keyLocation: AIKeychain.Location?
    /// Newest first, as the API lists them.
    public private(set) var models: [AIModelInfo] = []
    public private(set) var isLoadingModels = false
    public private(set) var modelsError: AIError?
    public private(set) var selectedModelID: String?
    public private(set) var effort: AIEffort = .standard
    public private(set) var consent: AIConsent?
    public private(set) var usage = AIUsage()

    private let defaults: UserDefaults
    private let sharedDefaults: UserDefaults?
    private let identifiers: AppIdentifiers
    private let transport: any AITransport
    private let usageFile: SnapshotFile<AIUsage>?
    /// Models that reject server-side fallbacks (remembered on this device).
    public let fallbackSupport: AIFallbackSupport

    private enum Keys {
        static let model = "binisoft.ai.model"
        static let effort = "binisoft.ai.effort"
        static let consent = "binisoft.ai.consent"
        static let models = "binisoft.ai.models"
        static let noFallbacks = "binisoft.ai.noFallbacks"
        /// In the shared App Group defaults: the model chosen last in any Binisoft app.
        static let sharedModel = "binisoft.ai.sharedModel"
    }

    /// - Parameters:
    ///   - appName: used for the usage file folder and texts ("Use AI in Nina?").
    ///   - consentVersion: the version of what the app sends (start with 1).
    public init(appName: String, consentVersion: Int = 1, defaults: UserDefaults = .standard,
                identifiers: AppIdentifiers = .main, transport: (any AITransport)? = nil) {
        self.appName = appName
        self.consentVersion = consentVersion
        self.defaults = defaults
        self.identifiers = identifiers
        sharedDefaults = identifiers.sharedAppGroup.flatMap { UserDefaults(suiteName: $0) }
        self.transport = transport ?? AIHTTPTransport()
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        usageFile = support.map { SnapshotFile<AIUsage>(folder: $0.appendingPathComponent(appName, isDirectory: true), name: "ai-usage.json") }
        let rejected = Set(defaults.stringArray(forKey: Keys.noFallbacks) ?? [])
        fallbackSupport = AIFallbackSupport(rejectedModels: rejected) { [defaults] models in
            defaults.set(models.sorted(), forKey: Keys.noFallbacks)
        }
        reload()
    }

    // MARK: State

    public var readiness: Readiness {
        if !hasKey { return .needsKey }
        if !hasConsent { return .needsConsent }
        if selectedModelID == nil { return .needsModel }
        return .ready
    }

    public var hasConsent: Bool { consent?.covers(version: consentVersion) == true }

    /// The consent saved in `defaults` covers `version`. Thread-safe: a running conversation asks
    /// before every request, so turning "Send data to Anthropic" off stops it at once.
    nonisolated static func storedConsent(in defaults: UserDefaults, covers version: Int) -> Bool {
        guard let data = defaults.data(forKey: Keys.consent),
              let consent = try? JSONDecoder().decode(AIConsent.self, from: data) else { return false }
        return consent.covers(version: version)
    }

    public var selectedModel: AIModelInfo? {
        guard let selectedModelID else { return nil }
        return models.first { $0.id == selectedModelID }
    }

    /// The name to show for a model id (the id itself when the list doesn't know it).
    public func displayName(for modelID: String) -> String {
        models.first { $0.id == modelID }?.displayName ?? modelID
    }

    /// Reads everything again (call when the app becomes active: another Binisoft app may have
    /// added or removed the key).
    public func reload() {
        let key = AIKeychain.read(identifiers: identifiers)
        let hadKey = hasKey
        hasKey = key != nil
        keyHint = key.map(AIKey.hint(for:))
        if hasKey != hadKey { keyStatus = .unchecked }
        if let data = defaults.data(forKey: Keys.models), let cached = try? JSONDecoder().decode([AIModelInfo].self, from: data) {
            models = cached
        }
        selectedModelID = defaults.string(forKey: Keys.model) ?? sharedDefaults?.string(forKey: Keys.sharedModel)
        effort = defaults.string(forKey: Keys.effort).flatMap(AIEffort.init(rawValue:)) ?? .standard
        consent = defaults.data(forKey: Keys.consent).flatMap { try? JSONDecoder().decode(AIConsent.self, from: $0) }
        usage = usageFile?.read() ?? AIUsage()
    }

    // MARK: Key

    /// Checks a pasted key with the API (the model list) and saves it in the Keychain.
    ///
    /// Returns `.valid` when the API accepted it. Offline (or while Anthropic is busy), the key is
    /// saved unchecked (`.unchecked`) and checked later. Throws `AIKeyFormatError` (not a key),
    /// `AIError` (the API refused it: wrong key, no permission …) or `AIKeychain.SaveError`.
    @discardableResult
    public func saveKey(_ pasted: String) async throws -> KeyStatus {
        let key = AIKey.normalized(pasted)
        if let problem = AIKey.problem(with: key) { throw AIKeyFormatError(message: problem) }
        let previous = keyStatus
        keyStatus = .checking
        var list: [AIModelInfo]?
        do {
            list = try await AIModelsAPI.fetchAll(transport: transport, apiKey: key)
        } catch let error as AIError where error == .offline || error.isTransient {
            AppLog.notice("AI key saved without a check (\(error.logDescription))", category: "ai")
        } catch let error as AIError {
            keyStatus = previous == .checking ? .unchecked : previous
            AppLog.warning("AI key check failed: \(error.logDescription)", category: "ai")
            throw error
        } catch {
            keyStatus = previous == .checking ? .unchecked : previous
            throw AIError.transport(detail: String(describing: type(of: error)))
        }
        do {
            keyLocation = try AIKeychain.save(key, identifiers: identifiers)
        } catch {
            keyStatus = previous == .checking ? .unchecked : previous
            throw error
        }
        hasKey = true
        keyHint = AIKey.hint(for: key)
        if let list {
            store(models: list)
            modelsError = nil
            keyStatus = .valid
        } else {
            keyStatus = .unchecked
        }
        return keyStatus
    }

    /// Checks the saved key again (and refreshes the model list).
    public func validateKey() async {
        guard let key = AIKeychain.read(identifiers: identifiers) else {
            hasKey = false
            keyHint = nil
            keyStatus = .unchecked
            return
        }
        keyStatus = .checking
        do {
            store(models: try await AIModelsAPI.fetchAll(transport: transport, apiKey: key))
            keyStatus = .valid
            modelsError = nil
        } catch let error as AIError {
            keyStatus = .failed(error)
            modelsError = error
        } catch {
            keyStatus = .failed(.transport(detail: String(describing: type(of: error))))
        }
    }

    /// Loads the model list (needs a key). Keeps the cached list when it fails.
    public func refreshModels() async {
        guard let key = AIKeychain.read(identifiers: identifiers) else { return }
        guard !isLoadingModels else { return }
        isLoadingModels = true
        defer { isLoadingModels = false }
        do {
            store(models: try await AIModelsAPI.fetchAll(transport: transport, apiKey: key))
            modelsError = nil
            keyStatus = .valid
        } catch let error as AIError {
            modelsError = error
            if error == .invalidKey { keyStatus = .failed(error) }
            AppLog.warning("AI model list: \(error.logDescription)", category: "ai")
        } catch {
            modelsError = .transport(detail: String(describing: type(of: error)))
        }
    }

    /// Removes the key from the Keychain – in every Binisoft app on every device.
    public func removeKey() {
        AIKeychain.delete()
        hasKey = false
        keyHint = nil
        keyStatus = .unchecked
        keyLocation = nil
    }

    private func store(models list: [AIModelInfo]) {
        models = list
        if let data = try? JSONEncoder().encode(list) { defaults.set(data, forKey: Keys.models) }
        AppLog.info("AI: \(list.count) models available", category: "ai")
    }

    // MARK: Choices

    public func selectModel(_ id: String?) {
        selectedModelID = id
        defaults.set(id, forKey: Keys.model)
        if let id { sharedDefaults?.set(id, forKey: Keys.sharedModel) }
    }

    public func setEffort(_ effort: AIEffort) {
        self.effort = effort
        defaults.set(effort.rawValue, forKey: Keys.effort)
    }

    public func giveConsent() {
        let consent = AIConsent(version: consentVersion)
        self.consent = consent
        if let data = try? JSONEncoder().encode(consent) { defaults.set(data, forKey: Keys.consent) }
        AppLog.notice("AI: consent given (version \(consentVersion))", category: "ai")
    }

    public func withdrawConsent() {
        consent = nil
        defaults.removeObject(forKey: Keys.consent)
        AppLog.notice("AI: consent withdrawn", category: "ai")
    }

    /// Reacts to an error from a chat: a rejected key is shown in Settings, a model that's gone is
    /// unselected and the list reloaded.
    public func handle(_ error: AIError) {
        switch error {
        case .invalidKey:
            keyStatus = .failed(error)
        case .badModel:
            if let id = selectedModelID { AppLog.notice("AI: model \(id) not available – choose another", category: "ai") }
            selectModel(nil)
            sharedDefaults?.removeObject(forKey: Keys.sharedModel)
            Task { await refreshModels() }
        default:
            break
        }
    }

    // MARK: Usage

    public func record(_ tokens: AITokenCount, model: String) {
        usage.record(tokens, model: model)
        do {
            try usageFile?.write(usage)
        } catch {
            AppLog.warning("AI usage couldn't be saved: \(error.localizedDescription)", category: "ai")
        }
    }

    // MARK: Conversations

    /// The settings a new conversation would use now (fitted to the chosen model).
    public func conversationSettings(system: [String]) throws -> AIConversationSettings {
        switch readiness {
        case .needsKey: throw AIError.noKey
        case .needsConsent: throw AIError.noConsent
        case .needsModel: throw AIError.noModel
        case .ready: break
        }
        let settings = AIConversationSettings(model: selectedModelID ?? "", system: system, effort: effort)
        return settings.adapted(to: selectedModel)
    }

    /// A new conversation with the chosen model and depth. Throws `.noKey`, `.noConsent` or
    /// `.noModel` when something is missing (show `AISetupView` instead).
    ///
    /// - Parameters:
    ///   - system: byte-stable system prompt blocks (no dates – use `AIPromptContext.now()` in the
    ///     user turn).
    ///   - toolbox: the app's tools; keep their order fixed.
    ///   - history: a saved transcript to continue.
    public func makeConversation(system: [String], toolbox: (any AIToolbox)? = nil,
                                 history: [AIMessage] = []) throws -> AIConversation {
        let settings = try conversationSettings(system: system)
        let identifiers = identifiers
        let defaults = defaults
        let consentVersion = consentVersion
        return AIConversation(
            settings: settings,
            toolbox: toolbox,
            transport: transport,
            history: history,
            fallbackSupport: fallbackSupport,
            apiKey: { AIKeychain.read(identifiers: identifiers) },
            permission: {
                AIService.storedConsent(in: defaults, covers: consentVersion) ? nil : AIError.noConsent
            },
            onUsage: { [weak self] model, tokens in
                Task { @MainActor in self?.record(tokens, model: model) }
            }
        )
    }
}
/// A pasted text that can't be an API key (says why, in plain words).
public struct AIKeyFormatError: Error, Sendable, Equatable {
    public let message: String
}
#endif
