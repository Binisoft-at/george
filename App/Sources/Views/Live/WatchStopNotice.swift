import SwiftUI
import GeorgeCore

/// "Apple Watch stopped recording – George saves the rest from iPhone": the watch's recording ended
/// while the workout goes on (ended there, a late Discard, or watchOS). Live mode covers toasts, so
/// it shows in the notice slot above the coach bar (`LiveNoticeSlot`) until closed or the watch
/// records again. With the watch app installed, the recording can start there again from here.
struct WatchStopNotice: View {
    @Environment(LiveWorkoutController.self) private var live

    var body: some View {
        if let text = live.watchStopNotice {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 10) {
                    Image(systemName: "applewatch.slash")
                        .foregroundStyle(Tone.warning)
                    Text(text)
                        .font(.subheadline.weight(.medium))
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    closeButton
                }
                if live.canRecordOnWatch {
                    // Plain and secondary: the coach bar below keeps the one primary.
                    Button {
                        withAnimation(.snappy) { live.restartWatchRecording() }
                    } label: {
                        Label("Record on Apple Watch", systemImage: "applewatch")
                    }
                    .buttonStyle(.georgeSecondary)
                    .padding(.bottom, 10)
                    .accessibilityHint("Starts the workout recording on the watch again")
                }
            }
            .padding(.leading, 14)
            .padding(.trailing, 2)
            .padding(.vertical, 2)
            .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var closeButton: some View {
        Button {
            withAnimation(.snappy) { live.dismissWatchStopNotice() }
        } label: {
            Image(systemName: "xmark")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(Ink.secondary)
                // A small mark, a full 44-pt target.
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Close")
    }
}
