import Foundation

// Which effort George passes on for a workout (Thalia's exchange, Hera's `session_effort`). A workout stores 0 when
// it wasn't rated, but two ways of saving store a number nobody chose:
//
// - "Log Activity" saves the kind's default (`WorkoutKind.defaultEffort`) when the slider wasn't touched. A logged
//   activity has no template and no sets, so a stored effort equal to the default is taken as not rated. Someone
//   who really picked the default there isn't reported – the safer mistake: no effort is better than a made-up one.
// - The finish sheet starts at a suggestion (the default or the sets' reps-in-reserve) that the person sees and
//   saves with Finish: that counts as rated.
//
// (Starting the next workout straight from a running one also stores the default unasked; that can't be told apart
// from a rating without a model change, so it is passed on.)

extension ThaliaExport {
    /// The effort to report (1–10), or 0 for "not rated".
    public static func reportedEffort(stored: Int, kind: WorkoutKind, setCount: Int, hasTemplate: Bool) -> Int {
        guard (1...10).contains(stored) else { return 0 }
        let isLoggedActivity = setCount == 0 && !hasTemplate
        if isLoggedActivity && stored == kind.defaultEffort { return 0 }
        return stored
    }

    /// The energy before a workout to report (1–5), or 0 when it wasn't asked (0) or was skipped (-1).
    public static func reportedEnergyBefore(_ stored: Int) -> Int {
        (1...5).contains(stored) ? stored : 0
    }
}
