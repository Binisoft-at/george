import Foundation
import BinisoftKitCore

// Demo chats for screenshots and the tour (`-Demo`): made-up questions and answers, no key and no
// network. The cards go through the real proposal and review code, so the demo shows exactly what a
// real answer would.

extension GeorgeAI {
    /// The demo workout as propose_workout's input: about 36 minutes of sets and rests, so the 45 the
    /// demo chat asks for leave room for a warm-up.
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
                        exercise("fedb:Barbell_Bench_Press_-_Medium_Grip", "Barbell Bench Press - Medium Grip", sets: 4, reps: "6-8", rest: 180, rir: "1-2", muscles: ["chest"]),
                        exercise("fedb:Bent_Over_Barbell_Row", "Bent Over Barbell Row", sets: 4, reps: "8-10", rest: 150, rir: "1-2", muscles: ["middle back"]),
                    ])),
                ]),
                .object([
                    AIJSON.Member("section", "Accessories"), AIJSON.Member("group_style", "superset"), AIJSON.Member("rounds", .null),
                    AIJSON.Member("rest_after_round_s", .number(90)),
                    AIJSON.Member("exercises", .array([
                        exercise("fedb:Dumbbell_Shoulder_Press", "Dumbbell Shoulder Press", sets: 4, reps: "10-12", rest: 0, rir: "2",
                                 muscles: ["shoulders"]),
                        exercise("fedb:Wide-Grip_Lat_Pulldown", "Wide-Grip Lat Pulldown", sets: 4, reps: "10-12", rest: 0, rir: "2", muscles: ["lats"]),
                    ])),
                ]),
            ])),
        ])
    }

    /// The demo review as publish_review's input – the finish screen's (`-DemoScreen finish-review`). The
    /// demo's last workout is the sample program's FULL day (samples/gym-strength-block.csv): every set
    /// done, the same as last time. Each lift goes by the name the workout shows.
    public static var demoReviewInput: AIJSON {
        .object([
            AIJSON.Member("headline", "Steady full-body day – every set done"),
            AIJSON.Member("wins", .array(["Every planned set done.", "Deadlift: the same weight as last time for all 3 × 5."])),
            AIJSON.Member("watch_outs", .array(["Pullups stayed at last time's reps – keep the full hang at the bottom."])),
            AIJSON.Member("next_time", .array([
                .object([AIJSON.Member("exercise", "Deadlift"),
                         AIJSON.Member("exercise_id", "fedb:Barbell_Deadlift"),
                         AIJSON.Member("change", "2.5 kg more for 3 × 5.")]),
            ])),
            AIJSON.Member("recovery_note", "Sleep well tonight – heavy deadlifts take a day to recover from."),
        ])
    }

    /// The demo chat (`-DemoScreen coach`): a question, George's answer and the workout card waiting for
    /// Add – AI proposes, the person confirms (made-up numbers). The review is the finish screen's.
    public static func demoChat(now: Date = Date()) -> Chat {
        var chat = Chat(route: .chat, createdAt: now.addingTimeInterval(-60), model: "demo")
        chat.addUser("Build me a 45-minute upper body workout for Mondays and Thursdays.", at: now.addingTimeInterval(-60))
        chat.addAssistant("""
            Here's an upper day for Mondays and Thursdays: about 36 minutes of sets and rests, so a short \
            warm-up still fits in your 45. The bench press and the row first, then a superset so the \
            accessories don't take long. Tap Add to keep it as a template.
            """, at: now.addingTimeInterval(-50))
        if let proposal = proposeWorkout(demoWorkoutInput, id: chat.nextProposalID, toolUseID: "demo-tool-1").proposal {
            chat.addProposal(proposal, at: now.addingTimeInterval(-49))
        }
        return chat
    }

    /// A canned answer per route, for demo screens without a key.
    public static func demoAnswer(for route: Route) -> String {
        switch route {
        case .live: return "Stay at 60 kg for this first set, like last time – if all 8 reps move well, go up a little on set 2."
        case .postWorkout: return "Good session: every planned set done. Next time, 2.5 kg more on the deadlift."
        case .weeklyReview: return "3 of 4 workout days this week, chest and back right on your usual sets. Next week: add the missing leg day."
        case .tutorial: return "Here's how to do a Romanian deadlift – tap Add to keep it with the exercise."
        case .build: return "Here's an upper day of about 36 minutes, with room for a warm-up in your 45 – tap Add to keep it as a template."
        case .chat: return "Your bench went from 55 to 60 kg for 8 in six weeks – about 1 kg a week. Keep the 6–8 range for now."
        }
    }
}
