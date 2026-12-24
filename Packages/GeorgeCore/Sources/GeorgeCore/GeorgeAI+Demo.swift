import Foundation
import BinisoftKitCore

// Demo chats for screenshots and the tour (`-Demo`): made-up questions and answers, no key and no
// network. The cards go through the real proposal and review code, so the demo shows exactly what a
// real answer would.

extension GeorgeAI {
    /// The demo workout as propose_workout's input.
    public static var demoWorkoutInput: AIJSON {
        func exercise(_ id: String, _ name: String, sets: Int, reps: String, rest: Int, rir: String, muscles: [String]) -> AIJSON {
            .object([
                AIJSON.Member("exercise_id", .string(id)), AIJSON.Member("name", .string(name)), AIJSON.Member("sets", .number(Double(sets))),
                AIJSON.Member("reps", .string(reps)), AIJSON.Member("weight_kg", .null), AIJSON.Member("duration_s", .null),
                AIJSON.Member("rest_s", .number(Double(rest))), AIJSON.Member("rir", .string(rir)), AIJSON.Member("per_side", false),
                AIJSON.Member("set_type", "working"), AIJSON.Member("muscles", .array(muscles.map { .string($0) })),
                AIJSON.Member("notes", .null),
            ])
        }
        return .object([
            AIJSON.Member("title", "Upper A"),
            AIJSON.Member("purpose", "Push and pull, 45 minutes"),
            AIJSON.Member("workout_type", "gym"),
            AIJSON.Member("save_as", "new_template"),
            AIJSON.Member("replaces_workout_key", .null),
            AIJSON.Member("program", .null),
            AIJSON.Member("schedule", "Mon;Thu"),
            AIJSON.Member("notes", .null),
            AIJSON.Member("blocks", .array([
                .object([
                    AIJSON.Member("section", "Main"), AIJSON.Member("group_style", .null), AIJSON.Member("rounds", .null),
                    AIJSON.Member("rest_after_round_s", .null),
                    AIJSON.Member("exercises", .array([
                        exercise("fedb:Barbell_Bench_Press_-_Medium_Grip", "Barbell Bench Press - Medium Grip", sets: 3, reps: "6-8", rest: 150, rir: "1-2", muscles: ["chest"]),
                        exercise("fedb:Bent_Over_Barbell_Row", "Bent Over Barbell Row", sets: 3, reps: "8-10", rest: 120, rir: "1-2", muscles: ["middle back"]),
                    ])),
                ]),
                .object([
                    AIJSON.Member("section", "Accessories"), AIJSON.Member("group_style", "superset"), AIJSON.Member("rounds", .null),
                    AIJSON.Member("rest_after_round_s", .number(90)),
                    AIJSON.Member("exercises", .array([
                        exercise("fedb:Dumbbell_Shoulder_Press", "Dumbbell Shoulder Press", sets: 3, reps: "10-12", rest: 0, rir: "2",
                                 muscles: ["shoulders"]),
                        exercise("fedb:Wide-Grip_Lat_Pulldown", "Wide-Grip Lat Pulldown", sets: 3, reps: "10-12", rest: 0, rir: "2", muscles: ["lats"]),
                    ])),
                ]),
            ])),
        ])
    }

    /// The demo review as publish_review's input.
    public static var demoReviewInput: AIJSON {
        .object([
            AIJSON.Member("headline", "Solid upper day – the bench is moving"),
            AIJSON.Member("wins", .array(["Bench Press: 3 × 8 at 60 kg, one rep more than last week.", "Every set inside the planned RIR."])),
            AIJSON.Member("watch_outs", .array(["Rows got shorter in the last set – keep the pause at the top."])),
            AIJSON.Member("next_time", .array([
                .object([AIJSON.Member("exercise", "Barbell Bench Press - Medium Grip"),
                         AIJSON.Member("exercise_id", "fedb:Barbell_Bench_Press_-_Medium_Grip"),
                         AIJSON.Member("change", "62.5 kg for 3 × 6–8.")]),
            ])),
            AIJSON.Member("recovery_note", "Two easy days before the next upper session."),
        ])
    }

    /// A demo chat: a question, an answer, a workout card and a review card (made-up numbers).
    public static func demoChat(now: Date = Date()) -> Chat {
        var chat = Chat(route: .build, createdAt: now.addingTimeInterval(-600), model: "demo")
        chat.addUser("Build me a 45-minute upper body workout for Mondays and Thursdays.", at: now.addingTimeInterval(-600))
        chat.addAssistant("""
            Here's an upper day that fits 45 minutes: two heavy lifts first, then a superset so the \
            accessories don't take long. Your bench went up by a rep last week, so it stays in the 6–8 range.
            """, at: now.addingTimeInterval(-590))
        if let proposal = proposeWorkout(demoWorkoutInput, id: chat.nextProposalID, toolUseID: "demo-tool-1").proposal {
            chat.addProposal(proposal, at: now.addingTimeInterval(-589))
        }
        chat.decide("p-1", .addedAsTemplate("Upper A"), at: now.addingTimeInterval(-500))
        chat.pendingNotes = []
        chat.addUser("I just did it. How did it go?", at: now.addingTimeInterval(-60))
        if let review = publishReview(demoReviewInput).review { chat.addReview(review, at: now.addingTimeInterval(-50)) }
        chat.addAssistant("Nice work – next time, start the bench at 62.5 kg.", at: now.addingTimeInterval(-49))
        return chat
    }

    /// A canned answer per route, for demo screens without a key.
    public static func demoAnswer(for route: Route) -> String {
        switch route {
        case .live: return "Strong set. Keep 80 kg and rest the full 2 minutes – aim for 8 next."
        case .postWorkout: return "Good session: every set inside your planned effort. Next time, 62.5 kg on the bench."
        case .weeklyReview: return "3 of 4 workout days this week, chest and back right on your usual sets. Next week: add the missing leg day."
        case .tutorial: return "Here's how to do a Romanian deadlift – tap Add to keep it with the exercise."
        case .build: return "Here's an upper day that fits 45 minutes – tap Add to keep it as a template."
        case .chat: return "Your bench went from 55 to 60 kg for 8 in six weeks – about 1 kg a week. Keep the 6–8 range for now."
        }
    }
}
