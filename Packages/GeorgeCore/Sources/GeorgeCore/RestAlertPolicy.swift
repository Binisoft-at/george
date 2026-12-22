import Foundation

/// How the iPhone's rest-over alert comes. While the watch records the workout on the wrist it taps
/// the end of the rest itself, so the phone's alert comes quietly (passive, no sound, no spoken
/// "Go!"). With headphones on, the phone's voice is what reaches the ears, so it stays active – and
/// so it does whenever the watch may not be there: stopped, or not heard from for a while.
public enum RestAlertPolicy {
    public enum Style: Equatable, Sendable {
        /// Sound, banner and the spoken "Go!".
        case active
        /// Quiet: the watch's tap says it.
        case passive
    }

    /// A watch heard from longer ago than this may be off the wrist or out of range.
    public static let watchHeardWithin: TimeInterval = 90

    /// - `watchRecording`: the watch records this workout.
    /// - `watchStopped`: its recording stopped (ended or failed) while the workout runs on.
    /// - `watchHeardAgo`: since its last message; nil when it never sent one.
    public static func style(watchRecording: Bool, watchStopped: Bool, watchHeardAgo: TimeInterval?, headphonesConnected: Bool) -> Style {
        guard watchRecording, !watchStopped, let heard = watchHeardAgo, heard <= watchHeardWithin, !headphonesConnected else {
            return .active
        }
        return .passive
    }
}
