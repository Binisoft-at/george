import Foundation
import Testing
@testable import BinisoftKitCore

@Suite("AI models, usage, key and errors")
struct AISupportTests {
    // MARK: Models

    static let pageOne = """
    {"data":[
      {"type":"model","id":"model-b","display_name":"Model B","created_at":"2026-09-01T00:00:00Z","max_input_tokens":1000000,"max_tokens":128000,
       "capabilities":{"thinking":{"supported":true,"types":{"adaptive":{"supported":true},"enabled":{"supported":false}}},
                       "effort":{"supported":true,"low":{"supported":true},"medium":{"supported":true},"high":{"supported":true},"xhigh":{"supported":true},"max":{"supported":true}},
                       "image_input":{"supported":true},"something_new":{"weird":[1,2]}}},
      {"type":"model","id":"model-a","display_name":"Model A","created_at":"2026-11-15T10:00:00.123Z","capabilities":null}
    ],"has_more":true,"first_id":"model-b","last_id":"model-a"}
    """

    static let pageTwo = """
    {"data":[
      {"id":"model-c","display_name":"Model C","created_at":"2025-01-01T00:00:00Z","max_tokens":8192,
       "capabilities":{"thinking":{"types":{"adaptive":{"supported":false}}},"effort":{"supported":false}}},
      {"id":"model-a","display_name":"Duplicate"},
      {"display_name":"No id"}
    ],"has_more":false,"first_id":"model-c","last_id":"model-a"}
    """

    @Test func modelListIsPagedAndLenient() async throws {
        let transport = FakeTransport(plain: [
            AIHTTPResponse(status: 200, body: Data(Self.pageOne.utf8)),
            AIHTTPResponse(status: 200, body: Data(Self.pageTwo.utf8)),
        ])
        let models = try await AIModelsAPI.fetchAll(transport: transport, apiKey: "sk-ant-key")
        #expect(models.map(\.id) == ["model-a", "model-b", "model-c"])
        #expect(models[0].displayName == "Model A")
        #expect(models[0].supportsAdaptiveThinking == nil)
        #expect(models[0].supports(.xhigh) == nil)
        let b = models[1]
        #expect(b.maxInputTokens == 1_000_000)
        #expect(b.maxOutputTokens == 128_000)
        #expect(b.supportsAdaptiveThinking == true)
        #expect(b.supportedEfforts == AIEffort.allCases)
        #expect(models[2].supportsAdaptiveThinking == false)
        #expect(models[2].supports(.high) == false)

        let urls = transport.requests.map(\.url.absoluteString)
        #expect(urls == ["https://api.anthropic.com/v1/models?limit=100", "https://api.anthropic.com/v1/models?limit=100&after_id=model-a"])
        #expect(transport.requests.allSatisfy { $0.method == "GET" && $0.headers["x-api-key"] == "sk-ant-key" && $0.headers["anthropic-version"] == "2026-10-21" })
    }

    @Test func modelListErrorsAreFriendly() async throws {
        let transport = FakeTransport(plain: [AIHTTPResponse(status: 401, body: Data(#"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#.utf8))])
        await #expect(throws: AIError.invalidKey) {
            try await AIModelsAPI.fetchAll(transport: transport, apiKey: "sk-ant-wrong")
        }
        let broken = FakeTransport(plain: [AIHTTPResponse(status: 200, body: Data("<html>".utf8))])
        await #expect(throws: AIError.self) {
            try await AIModelsAPI.fetchAll(transport: broken, apiKey: "sk-ant-key")
        }
    }

    @Test func settingsAdaptToTheModel() {
        let settings = AIConversationSettings(model: "model-c", system: [], effort: .xhigh)
        #expect(settings.adapted(to: nil) == settings)
        let plain = AIModelInfo(id: "model-c", displayName: "C", maxOutputTokens: 8192, supportsAdaptiveThinking: false, supportsEffort: false)
        let adapted = settings.adapted(to: plain)
        #expect(adapted.thinkingDisplay == nil)
        #expect(adapted.effort == nil)
        #expect(adapted.maxTokens == 8192)
        let noXHigh = AIModelInfo(id: "m", displayName: "M", supportsEffort: true, supportedEfforts: [.low, .medium, .high, .max])
        #expect(settings.adapted(to: noXHigh).effort == .high)
        let unknown = AIModelInfo(id: "m", displayName: "M")
        #expect(settings.adapted(to: unknown) == settings)
    }

    @Test func requestLeavesOutWhatTheModelLacks() {
        let request = AIRequest(model: "model-c", system: ["S"], messages: [.user("Hi")], thinkingDisplay: nil, effort: nil,
                                stream: false, cacheSystemPrompt: false, automaticCaching: false)
        #expect(request.body.jsonString == #"{"model":"model-c","max_tokens":32000,"system":[{"type":"text","text":"S"}],"messages":[{"role":"user","content":[{"type":"text","text":"Hi"}]}]}"#)
        #expect(request.betaHeader == nil)
        #expect(request.httpRequest(apiKey: "k").headers["accept"] == nil)
        let tools = AIRequest(model: "m", messages: [], tools: [AIToolSpec(name: "t", description: "d", inputSchema: ["type": "object"])], stream: false)
        #expect(tools.body["tools"]?[0]?["eager_input_streaming"] == nil)
    }

    // MARK: Usage

    @Test func usageIsTalliedPerMonthAndModel() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Vienna")!
        let december = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 9)))
        let november = try #require(calendar.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23)))
        var usage = AIUsage()
        usage.record(AITokenCount(input: 100, output: 50, cacheWrite: 1000, cacheRead: 0), model: "model-a", at: december, calendar: calendar)
        usage.record(AITokenCount(input: 20, output: 70, cacheWrite: 0, cacheRead: 1000), model: "model-a", at: december, calendar: calendar)
        usage.record(AITokenCount(input: 5000, output: 10), model: "model-b", at: december, calendar: calendar)
        usage.record(AITokenCount(input: 1, output: 1), model: "model-a", at: november, calendar: calendar)

        let lines = usage.lines(forMonthOf: december, calendar: calendar)
        #expect(lines.map(\.model) == ["model-b", "model-a"])
        let a = try #require(lines.last?.tally)
        #expect(a.requests == 2)
        #expect(a.tokens == AITokenCount(input: 120, output: 120, cacheWrite: 1000, cacheRead: 1000))
        #expect(abs(a.cacheReadShare - 1000.0 / 2120.0) < 0.0001)
        let total = usage.total(forMonthOf: december, calendar: calendar)
        #expect(total.requests == 3)
        #expect(total.tokens.total == 120 + 120 + 1000 + 1000 + 5010)
        #expect(usage.total(forMonthOf: november, calendar: calendar).requests == 1)
        #expect(AIUsage.monthKey(for: december, calendar: calendar) == "2026-12")

        let data = try JSONEncoder().encode(usage)
        #expect(try JSONDecoder().decode(AIUsage.self, from: data) == usage)
    }

    @Test func oldMonthsAreDropped() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        var usage = AIUsage()
        for offset in 0..<30 {
            let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 1 + offset, day: 1)))
            usage.record(AITokenCount(input: 1), model: "model-a", at: date, calendar: calendar)
        }
        #expect(usage.months.count == AIUsage.keptMonths)
        #expect(usage.months.keys.sorted().first == "2024-07")
    }

    // MARK: Key

    @Test func keysAreCleanedAndChecked() {
        let key = "sk-ant-api03-" + String(repeating: "a", count: 40) + "xYz4"
        #expect(AIKey.normalized("  \"\(key)\"\n") == key)
        #expect(AIKey.normalized("\u{201C}\(key)\u{201D}") == key)
        #expect(AIKey.problem(with: key) == nil)
        #expect(AIKey.problem(with: "") != nil)
        #expect(AIKey.problem(with: "sk-proj-abcdefghijklmnopqrstuvwxyz0123456789") != nil)
        #expect(AIKey.problem(with: "sk-ant-admin01-" + String(repeating: "b", count: 40))?.contains("Admin") == true)
        #expect(AIKey.problem(with: "sk-ant-short") != nil)
        #expect(AIKey.problem(with: "sk-ant-api03-" + String(repeating: "c", count: 30) + "ä") != nil)
        #expect(AIKey.hint(for: key) == "sk-ant-…xYz4")
        #expect(!AIKey.hint(for: key).contains("api03"))
    }

    @Test func keysAreRedactedFromText() {
        let key = "sk-ant-api03-SECRETSECRETSECRET-abc_9876"
        let text = "Request with \(key) failed; other sk-ant-zz12."
        let redacted = AIKey.redacted(text)
        #expect(!redacted.contains("SECRET"))
        #expect(redacted == "Request with sk-ant-…9876 failed; other sk-ant-…zz12.")
        #expect(AIKey.redacted("nothing here") == "nothing here")
        #expect(!AIError.transport(detail: "header x-api-key: \(key)").logDescription.contains("SECRET"))
    }

    @Test func consentHasAVersion() throws {
        let consent = AIConsent(version: 2, date: Date(timeIntervalSince1970: 0))
        #expect(consent.covers(version: 1))
        #expect(consent.covers(version: 2))
        #expect(!consent.covers(version: 3))
        let data = try JSONEncoder().encode(consent)
        #expect(try JSONDecoder().decode(AIConsent.self, from: data) == consent)
    }

    @Test func todayLineIsFixedEnglish() throws {
        let vienna = try #require(TimeZone(identifier: "Europe/Vienna"))
        let date = Date(timeIntervalSince1970: 1_798_528_440) // 2026-12-29 07:14 UTC
        #expect(AIPromptContext.now(date, timeZone: vienna) == "Today is Tuesday, 29 December 2026, 08:14 (Europe/Vienna, UTC+01:00).")
        let newYork = try #require(TimeZone(identifier: "America/New_York"))
        #expect(AIPromptContext.now(date, timeZone: newYork).hasSuffix("(America/New_York, UTC-05:00)."))
    }

    @Test func sharedKeychainGroupComesFromInfoPlist() {
        let signed = AppIdentifiers(info: [AppIdentifiers.sharedKeychainGroupKey: "ABCDE12345.at.binisoft.shared"])
        #expect(signed.sharedKeychainGroup == "ABCDE12345.at.binisoft.shared")
        #expect(AppIdentifiers(info: [AppIdentifiers.sharedKeychainGroupKey: ".at.binisoft.shared"]).sharedKeychainGroup == nil)
        #expect(AppIdentifiers(info: [AppIdentifiers.sharedKeychainGroupKey: "$(SHARED_KEYCHAIN_GROUP)"]).sharedKeychainGroup == nil)
        #expect(AppIdentifiers(info: [:]).sharedKeychainGroup == nil)
    }

    @Test func consoleLinksAreOnThePlatform() {
        for url in [AIConsoleLinks.apiKeys, AIConsoleLinks.usage, AIConsoleLinks.billing, AIConsoleLinks.spendLimits, AIConsoleLinks.cost] {
            #expect(url.host == "platform.claude.com")
        }
    }

    // MARK: Errors

    static func error(_ status: Int, _ body: String, headers: [String: String] = [:]) -> AIError {
        AIError.from(AIAPIErrorBody(status: status, body: Data(body.utf8)), retryAfter: AIError.retryAfter(from: headers))
    }

    @Test func statusCodesBecomeFriendlyErrors() {
        #expect(Self.error(401, #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#) == .invalidKey)
        #expect(Self.error(402, #"{"type":"error","error":{"type":"billing_error","message":"…"}}"#) == .noCredit)
        #expect(Self.error(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"Your credit balance is too low to access the Anthropic API."}}"#) == .noCredit)
        #expect(Self.error(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"prompt is too long: 1000001 tokens > 1000000 maximum"}}"#) == .contextTooLong)
        #expect(Self.error(403, #"{"type":"error","error":{"type":"permission_error","message":"…"}}"#) == .permissionDenied)
        #expect(Self.error(404, #"{"type":"error","error":{"type":"not_found_error","message":"model: model-x"}}"#) == .badModel)
        #expect(Self.error(413, "") == .requestTooLarge)
        #expect(Self.error(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"…"}}"#, headers: ["retry-after": "12"]) == .rateLimited(retryAfter: 12))
        #expect(Self.error(429, #"{"type":"error","error":{"type":"rate_limit_error","message":"…","details":{"error_code":"enforced_spend_limit_reached"}}}"#) == .spendLimitReached)
        #expect(Self.error(529, #"{"type":"error","error":{"type":"overloaded_error","message":"Overloaded"}}"#) == .overloaded)
        #expect(Self.error(500, #"{"type":"error","error":{"type":"api_error","message":"Internal"}}"#) == .server(status: 500))
        #expect(Self.error(504, "<html>gateway</html>") == .server(status: 504))
        #expect(Self.error(400, #"{"type":"error","error":{"type":"invalid_request_error","message":"fallbacks: not permitted"}}"#)
                == .badRequest(detail: "invalid_request_error · fallbacks: not permitted"))
        #expect(AIAPIErrorBody(status: 400, body: Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"Unknown parameter: fallbacks"}}"#.utf8)).rejectsFallbacks)
        #expect(!AIAPIErrorBody(status: 400, body: Data(#"{"type":"error","error":{"type":"invalid_request_error","message":"max_tokens too large"}}"#.utf8)).rejectsFallbacks)
    }

    @Test func retryAfterReadsSecondsAndDates() throws {
        #expect(AIError.retryAfter(from: ["retry-after": "7"]) == 7)
        #expect(AIError.retryAfter(from: ["retry-after": "0.5"]) == 0.5)
        #expect(AIError.retryAfter(from: [:]) == nil)
        #expect(AIError.retryAfter(from: ["retry-after": "soon"]) == nil)
        let now = Date(timeIntervalSince1970: 1_798_000_000)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        let header = formatter.string(from: now.addingTimeInterval(30))
        let wait = try #require(AIError.retryAfter(from: ["retry-after": header], now: now))
        #expect(abs(wait - 30) < 1)
    }

    @Test func everyErrorHasPlainWords() {
        let all: [AIError] = [.noKey, .noModel, .noConsent, .invalidKey, .noCredit, .spendLimitReached, .permissionDenied,
                              .rateLimited(retryAfter: 20), .rateLimited(retryAfter: nil), .overloaded, .server(status: 500), .badModel,
                              .requestTooLarge, .contextTooLong, .refused, .badRequest(detail: #"{"type":"error"}"#), .offline, .connectionLost,
                              .timedOut, .badResponse(detail: "x"), .busy, .transport(detail: "y")]
        for error in all {
            #expect(!error.title.isEmpty)
            #expect(!error.message.isEmpty)
            #expect(!error.message.contains("{"))
            #expect(!error.message.contains("HTTP"))
        }
        #expect(AIError.rateLimited(retryAfter: 20).message.contains("20 seconds"))
        #expect(AIError.invalidKey.action == .openSettings)
        #expect(AIError.badModel.action == .chooseModel)
        #expect(AIError.noCredit.action == .openConsole)
        #expect(AIError.contextTooLong.action == .newChat)
        #expect(AIError.offline.action == .retry)
        #expect(AIError.overloaded.isTransient)
        #expect(AITurnEnding.refused.error == .refused)
        #expect(AITurnEnding.contextFull.error == .contextTooLong)
        #expect(AITurnEnding.failed(.offline).error == .offline)
        #expect(AITurnEnding.completed.error == nil && AITurnEnding.cutOff.error == nil)
        #expect(!AIError.invalidKey.isTransient)
    }
}
