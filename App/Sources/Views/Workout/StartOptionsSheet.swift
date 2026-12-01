import SwiftUI
import GeorgeCore

/// Start options for a plan template: the week, the alternatives offered that week, tempo as zone 2,
/// one part only and a reason. Opened from Start, by itself when the default week needs a choice
/// (behind, review days), and from a planned session (`session`), which it makes again instead of
/// starting a new one. A placeholder until the planning screens fill it in.
struct StartOptionsSheet: View {
    let template: WorkoutTemplate
    let session: WorkoutSession?
    @Environment(\.dismiss) private var dismiss

    init(template: WorkoutTemplate, session: WorkoutSession? = nil) {
        self.template = template
        self.session = session
    }

    var body: some View {
        NavigationStack {
            ContentUnavailableView("Start Options", systemImage: "calendar", description: Text(template.name))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
    }
}
