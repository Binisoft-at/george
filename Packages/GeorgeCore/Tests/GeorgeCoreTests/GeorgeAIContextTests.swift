import XCTest
import BinisoftKitCore
@testable import GeorgeCore

/// What goes with the prompt: the routes' settings, the first message's context and the later
/// notes, the sharing switches, "What George remembers" and the saved chat.
final class GeorgeAIContextTests: XCTestCase {
    private let utc = TimeZone(identifier: "UTC")!
    private let now = Date(timeIntervalSince1970: 1_798_200_000) // 2026-12-25 12:00 UTC

    // MARK: Routes

    func testRouteSettings() {
        let table: [(GeorgeAI.Route, AIEffort, Int, AIThinkingDisplay)] = [
            (.chat, .medium, 16_000, .summarized), (.build, .high, 32_000, .summarized),
            (.weeklyReview, .high, 16_000, .summarized), (.postWorkout, .medium, 8_000, .omitted),
            (.tutorial, .medium, 8_000, .omitted), (.live, .low, 3_000, .omitted),
        ]
        for (route, effort, tokens, display) in table {
            let settings = route.settings(model: "model-a")
            XCTAssertEqual(settings.model, "model-a", route.rawValue)
            XCTAssertEqual(settings.system, GeorgeAI.system, route.rawValue)
            XCTAssertEqual(settings.effort, effort, route.rawValue)
            XCTAssertEqual(settings.maxTokens, tokens, route.rawValue)
            XCTAssertEqual(settings.thinkingDisplay, display, route.rawValue)
            XCTAssertEqual(settings.retry, route == .live ? GeorgeAI.noRetries : .standard, route.rawValue)
        }
        XCTAssertEqual(GeorgeAI.Route.live.deadline, 12)
        XCTAssertNil(GeorgeAI.Route.chat.deadline)
        XCTAssertEqual(GeorgeAI.Route.live.replyLimit, 140)
        XCTAssertEqual(GeorgeAI.Route.live.maxToolRounds, 2)
        let live = GeorgeAI.Route.live.settings(model: "model-a").retry
        XCTAssertEqual([live.serverRetries, live.connectionRetries, live.rateLimitRetries], [0, 0, 0])
        XCTAssertEqual(GeorgeAI.Route.allCases.map(\.mode), ["chat", "build", "weekly_review", "post_workout", "tutorial", "live"])
    }

    func testThinkHarderAndModelLimits() {
        let harder = GeorgeAI.Route.chat.settings(model: "model-a", thinkHarder: true)
        XCTAssertEqual(harder.effort, .xhigh)
        XCTAssertEqual(harder.maxTokens, AIAPI.chatMaxTokens)
        XCTAssertEqual(GeorgeAI.Route.live.settings(model: "model-a", thinkHarder: true).effort, .low, "never for live cues")
        let small = AIModelInfo(id: "model-b", displayName: "Model B", maxOutputTokens: 4_000, supportsAdaptiveThinking: false,
                                supportsEffort: false)
        let fitted = GeorgeAI.Route.build.settings(model: "model-b", info: small)
        XCTAssertEqual(fitted.maxTokens, 4_000)
        XCTAssertNil(fitted.thinkingDisplay)
        XCTAssertNil(fitted.effort)
    }

    // MARK: Sharing

    func testHealthDerivedOpensOnlyWithTheSwitch() {
        let value = GeorgeAI.HealthDerived(62)
        XCTAssertNil(value.value(.none))
        XCTAssertNil(value.value(GeorgeAI.Sharing(nina: true, thalia: true)))
        XCTAssertEqual(value.value(GeorgeAI.Sharing(healthValues: true)), 62)
        XCTAssertEqual(GeorgeAI.Sharing.none, GeorgeAI.Sharing())
        XCTAssertTrue(GeorgeAI.notSent.contains { $0.contains("Share Apple Health values") && $0.contains("Hera") })
        XCTAssertTrue(GeorgeAI.notSent.contains { $0.contains("Share Nina data") })
        XCTAssertTrue(GeorgeAI.notSent.contains { $0.contains("Share Thalia goals") })
        XCTAssertTrue(GeorgeAI.notSent.contains("Photos"))
        XCTAssertEqual(GeorgeAI.appName, "George")
        XCTAssertEqual(GeorgeAI.consentVersion, 1)
    }

    // MARK: Language

    func testReplyLanguage() {
        XCTAssertEqual(GeorgeAI.ReplyLanguage.english.resolved(lastMessage: "Wie war meine Woche?"), "English")
        XCTAssertEqual(GeorgeAI.ReplyLanguage.german.resolved(), "German")
        XCTAssertEqual(GeorgeAI.ReplyLanguage.automatic.resolved(lastMessage: "Wie war meine Woche?", preferredLanguages: ["en-US"]), "German")
        XCTAssertEqual(GeorgeAI.ReplyLanguage.automatic.resolved(lastMessage: "How was my week?", preferredLanguages: ["de-AT"]), "English")
        XCTAssertEqual(GeorgeAI.ReplyLanguage.automatic.resolved(lastMessage: "👍", preferredLanguages: ["de-AT"]), "German")
        XCTAssertEqual(GeorgeAI.ReplyLanguage.automatic.resolved(lastMessage: nil, preferredLanguages: ["fr-FR"]), "English")
    }

    // MARK: The brief

    private func point(acute: Double, usual: Double, _ status: LoadStatus) -> LoadPoint {
        var point = LoadPoint(day: now, acute: acute, chronic: usual, status: status)
        point.acuteSets = acute
        point.usualSets = usual
        return point
    }

    func testStatusLinesMatchTheSmartTrainerBrief() {
        let lines = GeorgeAI.statusLines(energy: .checkIn(4), whole: point(acute: 42, usual: 38, .productive), muscles: [
            (.chest, point(acute: 12, usual: 10, .productive)),
            (.biceps, point(acute: 0.2, usual: 0.3, .detraining)),
            (.lats, point(acute: 7.5, usual: 9.25, .maintaining)),
        ])
        XCTAssertEqual(lines[0], "Energy today: 4 of 5 (check-in)")
        XCTAssertEqual(lines[1], "Whole body: 42 sets in 7 days (usual week 38) – productive")
        XCTAssertTrue(lines.contains("Chest: 12 hard sets in 7 days (usual week 10) – productive"))
        XCTAssertTrue(lines.contains("Lats: 7.5 hard sets in 7 days (usual week 9.5) – maintaining"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("Biceps") }, "less than half a set both ways")
        XCTAssertEqual(GeorgeAI.EnergyToday.live(.calm).line, "Energy today: low energy (set in the workout)")
        XCTAssertEqual(GeorgeAI.EnergyToday.unknown.line, "Energy today: no check-in")
    }

    func testProgramLine() {
        let program = GeorgeAI.ProgramBrief(name: "Spring Block", key: "spring", week: 3, weekCount: 8, weekKind: .deload, workouts: [
            .init(name: "Full Body A", key: "A", scheduleDays: [2, 5], exerciseCount: 6, minutes: 55),
            .init(name: "Full Body B", exerciseCount: 1),
        ], nextWorkout: "Full Body B")
        XCTAssertEqual(program.line, "Active program: Spring Block (program_key spring), week 3 of 8 (deload). Workouts: Full Body A "
            + "(workout_key A, Mon;Thu, 6 exercises, about 55 min); Full Body B (1 exercise). Next: Full Body B.")
    }

    func testFirstContext() {
        let record = PersonalRecord(exerciseKey: "fedb:Goblet_Squat", exerciseName: "Goblet Squat", metric: .weight, value: 24,
                                    date: now.addingTimeInterval(-86_400))
        let memory = [
            GeorgeAI.MemoryNote(id: "m1", note: "Left knee: no deep lunges.", category: .injury, createdAt: now.addingTimeInterval(-9_000)),
            GeorgeAI.MemoryNote(id: "m2", note: "Away all week.", category: .schedule, createdAt: now.addingTimeInterval(-90_000),
                                expiresAt: now.addingTimeInterval(-10)),
        ]
        let brief = GeorgeAI.Brief(
            route: .chat, replyLanguage: "German", unit: .kg,
            profile: TrainingProfile(age: 40, experience: .intermediate, goal: .strength),
            status: ["Energy today: 4 of 5 (check-in)"], program: nil, weekGoal: (goal: 3, done: 1),
            lastWorkout: "2026-12-24: Upper A, 52 min, 18 sets", records: [record], memory: memory,
            sections: [.init(title: "Fitness score", body: "{\"score\":61}"), .init(title: "Nutrition (Nina)", body: "{\"kcal\":2100}", source: .nina),
                       .init(title: "Thalia goals", body: "{\"goals\":1}", source: .thalia)],
            healthSections: [GeorgeAI.HealthDerived(.init(title: "Hera", body: "{\"recovery\":70}"))]
        )
        let context = GeorgeAI.context(brief, now: "Today is Friday, 2026-12-25, 12:00 (UTC).", sharing: .none, at: now, timeZone: utc)
        XCTAssertTrue(context.hasPrefix("<context>\nMode: chat\nReply language: German\nUnits: kg\nToday is Friday"), context)
        XCTAssertTrue(context.hasSuffix("</context>"))
        XCTAssertTrue(context.contains("- Training profile: goal strength, experience intermediate, age 40"))
        XCTAssertTrue(context.contains("- Energy today: 4 of 5 (check-in)"))
        XCTAssertTrue(context.contains("- Active program: none"))
        XCTAssertTrue(context.contains("- Week goal: 3 workout days, 1 so far"))
        XCTAssertTrue(context.contains("- Last workout: 2026-12-24: Upper A, 52 min, 18 sets"))
        XCTAssertTrue(context.contains("- Recent records (confirmed by George): Goblet Squat 24 kg (2026-12-24)"))
        XCTAssertTrue(context.contains("What George remembers\n- Injury or pain: Left knee: no deep lunges."))
        XCTAssertFalse(context.contains("Away all week"), "expired")
        XCTAssertTrue(context.contains("Fitness score\n{\"score\":61}"))
        XCTAssertFalse(context.contains("kcal"), "Nina needs its switch")
        XCTAssertFalse(context.contains("Thalia goals"), "Thalia needs its switch")
        XCTAssertFalse(context.contains("recovery"), "Health needs its switch")

        let shared = GeorgeAI.context(brief, now: "Today is …", sharing: GeorgeAI.Sharing(healthValues: true, nina: true, thalia: true),
                                      at: now, timeZone: utc)
        XCTAssertTrue(shared.contains("Nutrition (Nina)\n{\"kcal\":2100}"))
        XCTAssertTrue(shared.contains("Thalia goals\n{\"goals\":1}"))
        XCTAssertTrue(shared.contains("Hera (Apple Health, shared by the person)\n{\"recovery\":70}"))

        var pounds = brief
        pounds.unit = .lb
        XCTAssertTrue(GeorgeAI.context(pounds, now: "x", sharing: .none, at: now).contains("Units: kg in tools; the person sees lb"))
    }

    func testLaterMessages() {
        XCTAssertNil(GeorgeAI.sinceLastMessage([]))
        XCTAssertNil(GeorgeAI.sinceLastMessage([" ", ";"]))
        XCTAssertEqual(GeorgeAI.sinceLastMessage(["you logged Upper A (52 min, 18 sets).", "energy check-in 4 of 5"]),
                       "Since your last message: you logged Upper A (52 min, 18 sets); energy check-in 4 of 5.")
        let blocks = GeorgeAI.laterContext(now: "Today is …", since: ["energy check-in 2 of 5"], notes: ["p-1: discarded."])
        XCTAssertEqual(blocks, ["<context>\nToday is …\nSince your last message: energy check-in 2 of 5.\n</context>",
                                "<app_note>p-1: discarded.</app_note>"])
        XCTAssertEqual(GeorgeAI.laterContext(now: "Today is …"), ["<context>\nToday is …\n</context>"])

        let session = SessionRecord(id: UUID(), date: now, title: "Upper A", kind: .gym, durationSeconds: 3_120, isCompleted: true,
                                    content: WorkoutContent(blocks: [WorkoutBlock(items: [
                                        WorkoutItem(name: "Row", sets: [WorkoutSet(reps: 8, weight: 60, isDone: true),
                                                                       WorkoutSet(kind: .warmup, reps: 8, weight: 30, isDone: true)]),
                                    ])]))
        XCTAssertEqual(GeorgeAI.loggedEvent(session), "you logged Upper A (52 min, 1 set)")
    }

    // MARK: What George remembers

    func testMemoryNotesParseAndExpire() throws {
        let note = try GeorgeAI.MemoryNote.parse(from: ["note": "  Trip: hotel gym only. ", "category": "equipment", "expires_days": 7],
                                                 now: now, id: "m1").get()
        XCTAssertEqual(note.note, "Trip: hotel gym only.")
        XCTAssertEqual(note.category, .equipment)
        XCTAssertEqual(note.expiresAt, now.addingTimeInterval(7 * 86_400))
        XCTAssertTrue(note.isActive(at: now.addingTimeInterval(6 * 86_400)))
        XCTAssertFalse(note.isActive(at: now.addingTimeInterval(7 * 86_400)))
        XCTAssertThrowsError(try GeorgeAI.MemoryNote.parse(from: ["note": "x", "category": "mood"]).get())
        XCTAssertThrowsError(try GeorgeAI.MemoryNote.parse(from: ["note": .string(String(repeating: "a", count: 201)), "category": "goal"]).get())
        XCTAssertEqual(GeorgeAI.MemoryNote.Category.allCases.map(\.rawValue), ["injury", "preference", "equipment", "schedule", "goal", "other"])
    }

    func testMemoryNotesInSettings() {
        var extras = SettingsExtras()
        XCTAssertEqual(extras.aiMemoryNotes, [])
        let knee = GeorgeAI.MemoryNote(id: "m1", note: "Left knee: no deep lunges.", category: .injury, createdAt: now)
        let trip = GeorgeAI.MemoryNote(id: "m2", note: "Trip: hotel gym only.", category: .equipment, createdAt: now.addingTimeInterval(60),
                                       expiresAt: now.addingTimeInterval(3_600))
        extras.addMemoryNote(knee)
        extras.addMemoryNote(trip)
        // The same words again replace the note and keep its id.
        extras.addMemoryNote(GeorgeAI.MemoryNote(id: "m3", note: "left knee: no deep lunges", category: .injury, createdAt: now.addingTimeInterval(120)))
        XCTAssertEqual(extras.aiMemoryNotes.map(\.id), ["m2", "m1"])
        XCTAssertEqual(extras.aiMemoryNotes.last?.note, "left knee: no deep lunges")

        // It survives the synced JSON.
        let reread = SettingsExtras(data: extras.encoded())
        XCTAssertEqual(reread.aiMemoryNotes, extras.aiMemoryNotes)

        XCTAssertEqual(extras.activeMemoryNotes(at: now.addingTimeInterval(7_200)).map(\.id), ["m1"])
        XCTAssertEqual(extras.removeExpiredMemoryNotes(now: now.addingTimeInterval(7_200)).map(\.id), ["m2"])
        XCTAssertEqual(extras.aiMemoryNotes.map(\.id), ["m1"])
        var edited = extras.aiMemoryNotes[0]
        edited.note = "Left knee: no jumps."
        XCTAssertTrue(extras.updateMemoryNote(edited))
        XCTAssertEqual(extras.aiMemoryNotes[0].note, "Left knee: no jumps.")
        XCTAssertEqual(extras.removeMemoryNote(id: "m1")?.id, "m1")
        XCTAssertNil(extras.removeMemoryNote(id: "m1"))
        XCTAssertNil(extras[SettingsExtras.Key.aiMemory], "no empty list left behind")
    }

    func testMemoryKeepsTheNewestNotes() {
        var notes: [GeorgeAI.MemoryNote] = []
        for index in 0..<45 {
            notes = GeorgeAI.adding(GeorgeAI.MemoryNote(id: "m\(index)", note: "Note \(index)", category: .other,
                                                        createdAt: now.addingTimeInterval(Double(index))), to: notes)
        }
        XCTAssertEqual(notes.count, GeorgeAI.MemoryNote.maxNotes)
        XCTAssertEqual(notes.first?.id, "m5")
        XCTAssertEqual(notes.last?.id, "m44")
    }

    func testMemoryToolAnswers() throws {
        let notes = [GeorgeAI.MemoryNote(id: "m1", note: "Trains at home.", category: .equipment, createdAt: now,
                                         expiresAt: now.addingTimeInterval(86_400 * 3))]
        XCTAssertEqual(GeorgeAI.memoryResult(notes, at: now, timeZone: utc).jsonString,
                       #"{"notes":[{"id":"m1","category":"equipment","note":"Trains at home.","added":"2026-12-25","expires":"2026-12-28"}],"count":1}"#)
        XCTAssertNil(GeorgeAI.memorySection([], at: now))
        let duplicate = GeorgeAI.proposeMemoryNote(["note": "trains at home", "category": "equipment", "expires_days": .null],
                                                   id: "p-1", toolUseID: "t", now: now, remembered: notes)
        XCTAssertNil(duplicate.proposal)
        let fresh = GeorgeAI.proposeMemoryNote(["note": "Mondays and Thursdays work best.", "category": "schedule", "expires_days": .null],
                                               id: "p-1", toolUseID: "t", now: now, remembered: notes)
        XCTAssertEqual(fresh.proposal?.summary, "Schedule: Mondays and Thursdays work best.")
    }

    func testOtherAISettings() {
        var extras = SettingsExtras()
        XCTAssertEqual(extras.aiReplyLanguage, .automatic)
        extras.aiReplyLanguage = .german
        XCTAssertEqual(extras.string(SettingsExtras.Key.aiReplyLanguage), "german")
        extras.aiReplyLanguage = .automatic
        XCTAssertNil(extras[SettingsExtras.Key.aiReplyLanguage])
        XCTAssertEqual(extras.aiLiveCueTriggers, [])
        extras.aiLiveCueTriggers = [.offPlan, .lastSet]
        XCTAssertEqual(SettingsExtras(data: extras.encoded()).aiLiveCueTriggers, [.offPlan, .lastSet])
        extras.aiLiveCueTriggers = []
        XCTAssertNil(extras[SettingsExtras.Key.aiLiveCues])
        XCTAssertFalse(extras.aiPostWorkoutReview)
        extras.aiPostWorkoutReview = true
        XCTAssertTrue(SettingsExtras(data: extras.encoded()).aiPostWorkoutReview)
    }

    // MARK: The saved chat

    func testFingerprintFollowsThePromptAndTools() {
        let base = GeorgeAI.fingerprint(system: GeorgeAI.system, tools: GeorgeAI.toolSpecs)
        XCTAssertEqual(base, GeorgeAI.promptFingerprint)
        XCTAssertEqual(base.count, 16)
        var changed = GeorgeAI.system
        changed[1] += " "
        XCTAssertNotEqual(GeorgeAI.fingerprint(system: changed, tools: GeorgeAI.toolSpecs), base)
        var tools = GeorgeAI.toolSpecs
        tools[0].description += "!"
        XCTAssertNotEqual(GeorgeAI.fingerprint(system: GeorgeAI.system, tools: tools), base)
        XCTAssertNotEqual(GeorgeAI.fingerprint(system: GeorgeAI.system, tools: Array(GeorgeAI.toolSpecs.dropLast())), base)

        var chat = GeorgeAI.Chat(route: .chat)
        XCTAssertFalse(chat.isReadOnly())
        chat.fingerprint = "0000000000000000"
        XCTAssertTrue(chat.isReadOnly())
        XCTAssertTrue(chat.summary.isReadOnly)
    }

    func testChatItemsAndDecisions() throws {
        var chat = GeorgeAI.Chat(route: .build, createdAt: now)
        chat.addUser("Build me an upper body day\nfor Mondays.", at: now)
        XCTAssertEqual(chat.title, "Build me an upper body day")
        chat.addAssistant("  ", at: now)
        chat.addAssistant("Here it is.", thinking: "", at: now)
        let proposal = try XCTUnwrap(GeorgeAI.proposeWorkout(GeorgeAI.demoWorkoutInput, id: chat.nextProposalID, toolUseID: "t1").proposal)
        XCTAssertEqual(proposal.id, "p-1")
        chat.addProposal(proposal, at: now)
        XCTAssertEqual(chat.nextProposalID, "p-2")
        XCTAssertEqual(chat.items, [.user("Build me an upper body day\nfor Mondays."), .assistant("Here it is.", thinking: nil), .proposal("p-1")])
        XCTAssertEqual(chat.pendingProposals.count, 1)
        XCTAssertEqual(chat.decide("p-1", .addedAsTemplate("Upper A")), "p-1: added as template 'Upper A'.")
        XCTAssertNil(chat.decide("p-9", .discarded))
        XCTAssertEqual(chat.proposal("p-1")?.state, .added)
        XCTAssertEqual(chat.takePendingNotes(), ["<app_note>p-1: added as template 'Upper A'.</app_note>"])
        XCTAssertEqual(chat.takePendingNotes(), [])
        chat.addError("George couldn't reach the AI.")
        XCTAssertEqual(chat.summary.pendingCards, 0)
        let carry = chat.carryOver()
        XCTAssertTrue(carry.contains("“Build me an upper body day for Mondays.”"), carry)
        XCTAssertTrue(carry.contains("Your last answer began: Here it is."))
        XCTAssertTrue(carry.contains("p-1 Upper A (added)"))
        // Health sharing turned off since: George's last answer (it may name Health values) stays behind.
        let withoutAnswer = chat.carryOver(includesAnswer: false)
        XCTAssertFalse(withoutAnswer.contains("Your last answer began"), withoutAnswer)
        XCTAssertTrue(withoutAnswer.contains("“Build me an upper body day for Mondays.”"), withoutAnswer)
    }

    /// `sharedHealth` is optional: chats saved before it read as nil, and true survives a save.
    func testChatSharedHealthIsReadFromOlderFiles() throws {
        var chat = GeorgeAI.Chat(route: .chat, createdAt: now)
        chat.addUser("How was my week?", at: now)
        let encoder = JSONEncoder()
        let older = try encoder.encode(chat)
        XCTAssertFalse(String(decoding: older, as: UTF8.self).contains("sharedHealth"))
        XCTAssertNil(try JSONDecoder().decode(GeorgeAI.Chat.self, from: older).sharedHealth)
        chat.sharedHealth = true
        let saved = try JSONDecoder().decode(GeorgeAI.Chat.self, from: encoder.encode(chat))
        XCTAssertEqual(saved.sharedHealth, true)
        XCTAssertEqual(saved, chat)
    }

    func testChatTitles() {
        XCTAssertNil(GeorgeAI.Chat.title(from: " \n "))
        let long = GeorgeAI.Chat.title(from: String(repeating: "word ", count: 30))
        XCTAssertLessThanOrEqual(long?.count ?? 0, GeorgeAI.Chat.maxTitleLength)
        XCTAssertTrue(long?.hasSuffix("word…") == true)
        var chat = GeorgeAI.Chat(route: .weeklyReview)
        XCTAssertEqual(chat.summary.title, "Weekly Review")
        chat.addUser("")
        XCTAssertEqual(chat.title, "Weekly Review")
    }

    func testChatFileRoundTrips() throws {
        var chat = GeorgeAI.demoChat(now: now)
        if let review = GeorgeAI.publishReview(GeorgeAI.demoReviewInput).review { chat.addReview(review, at: now) }
        chat.messages = [.user("Hi"), AIMessage(role: .assistant, content: [AIBlock.text("Hello")])]
        let data = try GeorgeAI.encodeChat(chat)
        XCTAssertEqual(try GeorgeAI.encodeChat(try GeorgeAI.decodeChat(data)), data, "same bytes when unchanged")
        let read = try GeorgeAI.decodeChat(data)
        XCTAssertEqual(read, chat)
    }

    func testDemoChat() throws {
        let chat = GeorgeAI.demoChat(now: now)
        // The coach screen: a plain chat that ends on the card waiting for Add (the review is finish-review's).
        XCTAssertEqual(chat.route, .chat)
        XCTAssertEqual(chat.proposals.count, 1)
        XCTAssertEqual(chat.proposals.first?.state, .pending)
        XCTAssertEqual(chat.items.last, GeorgeAI.ChatItem.proposal("p-1"))
        XCTAssertFalse(chat.items.contains { if case .review = $0 { return true } else { return false } })
        // George's answer says the card's own minutes (the screenshot shows both).
        guard case .workout(let card)? = chat.proposals.first?.payload, let minutes = card.minutes else {
            return XCTFail("a workout card with minutes")
        }
        let said = chat.items.compactMap { item -> String? in
            if case .assistant(let text, _) = item { return text }
            return nil
        }.joined()
        XCTAssertTrue(said.contains("about \(minutes) minutes"), said)
        XCTAssertEqual(chat.pendingNotes, [])
        XCTAssertFalse(chat.isReadOnly())
        for route in GeorgeAI.Route.allCases {
            let answer = GeorgeAI.demoAnswer(for: route)
            XCTAssertFalse(answer.isEmpty)
            if route == .live { XCTAssertLessThanOrEqual(answer.count, GeorgeAI.liveReplyLimit) }
        }
        // The live demo's answer fits its screen: set 1 of the sample's Barbell Bench Press, 8 × 60 kg, nothing done.
        XCTAssertTrue(GeorgeAI.demoAnswer(for: .live).contains("60 kg"))
    }
}
