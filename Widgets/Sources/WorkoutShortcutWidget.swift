import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

// The configurable Workout widget: one template the owner picks, with its own Start. The extension
// has no store, so the choice comes from the templates the app writes into the widget snapshot
// (`WidgetSnapshot.templates`, refreshed when a template changes).

/// A workout the Workout widget can be set up with.
struct WidgetTemplateEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Workout"
    static let defaultQuery = WidgetTemplateQuery()

    var id: UUID
    var name: String
    var detail: String

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(detail)")
    }

    init(_ template: WidgetSnapshot.Template) {
        id = template.id
        name = template.name
        detail = template.detail
    }
}

/// The templates of the app's last snapshot, in its order (the active program's first).
struct WidgetTemplateQuery: EntityQuery {
    init() {}

    func entities(for identifiers: [UUID]) async throws -> [WidgetTemplateEntity] {
        let templates = Self.templates()
        return identifiers.compactMap { id in templates.first { $0.id == id }.map(WidgetTemplateEntity.init) }
    }

    func suggestedEntities() async throws -> [WidgetTemplateEntity] {
        Self.templates().map(WidgetTemplateEntity.init)
    }

    /// A new widget starts with the first one (the program's next in line), not an empty choice.
    func defaultResult() async -> WidgetTemplateEntity? {
        Self.templates().first.map(WidgetTemplateEntity.init)
    }

    private static func templates() -> [WidgetSnapshot.Template] {
        WidgetBridge.read()?.templates ?? []
    }
}

/// The Workout widget's one setting.
struct SelectWorkoutIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Choose Workout"
    static let description = IntentDescription("The workout this widget shows and starts.")
    /// Only a widget's setting: Shortcuts lists no extra action for it.
    static let isDiscoverable = false

    @Parameter(title: "Workout")
    var workout: WidgetTemplateEntity?

    init() {}
}

struct WorkoutShortcutEntry: TimelineEntry {
    let date: Date
    /// The chosen template as the snapshot has it now (renamed included); nil once it's deleted.
    let template: WidgetSnapshot.Template?
}

/// One entry per configuration: the app reloads the timelines whenever its templates change.
struct WorkoutShortcutProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> WorkoutShortcutEntry {
        WorkoutShortcutEntry(date: Date(), template: WidgetSnapshot.sampleTemplates().first)
    }

    func snapshot(for configuration: SelectWorkoutIntent, in context: Context) async -> WorkoutShortcutEntry {
        let entry = Self.entry(for: configuration)
        // The widget picker shows a workout, before one is chosen and before the app wrote any.
        if context.isPreview, entry.template == nil {
            return WorkoutShortcutEntry(date: entry.date, template: WidgetBridge.read()?.templates?.first ?? WidgetSnapshot.sampleTemplates().first)
        }
        return entry
    }

    func timeline(for configuration: SelectWorkoutIntent, in context: Context) async -> Timeline<WorkoutShortcutEntry> {
        Timeline(entries: [Self.entry(for: configuration)], policy: .never)
    }

    private static func entry(for configuration: SelectWorkoutIntent) -> WorkoutShortcutEntry {
        WorkoutShortcutEntry(date: Date(), template: WidgetBridge.read()?.template(id: configuration.workout?.id))
    }
}

/// Workout: one of the owner's templates with a one-tap Start (Home Screen), or a tap that opens it
/// (Lock Screen).
struct WorkoutShortcutWidget: Widget {
    static let kind = WidgetKinds.workout

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: Self.kind, intent: SelectWorkoutIntent.self, provider: WorkoutShortcutProvider()) { entry in
            WorkoutShortcutEntryView(entry: entry)
                .containerBackground(for: .widget) { WidgetStyle.ground }
        }
        .configurationDisplayName("Workout")
        .description("One of your workouts with a one-tap Start.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

/// Hands the family to the shared view (Shared/WidgetViews), which the app's gallery draws too.
struct WorkoutShortcutEntryView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WorkoutShortcutEntry

    var body: some View {
        WorkoutShortcutView(template: entry.template, family: family)
    }
}

// MARK: - Previews

#Preview("Workout", as: .systemSmall) {
    WorkoutShortcutWidget()
} timeline: {
    WorkoutShortcutEntry(date: .now, template: WidgetSnapshot.sampleTemplates()[0])
    WorkoutShortcutEntry(date: .now, template: WidgetSnapshot.sampleTemplates()[2])
    WorkoutShortcutEntry(date: .now, template: nil)
}

#Preview("Workout", as: .accessoryCircular) {
    WorkoutShortcutWidget()
} timeline: {
    WorkoutShortcutEntry(date: .now, template: WidgetSnapshot.sampleTemplates()[0])
    WorkoutShortcutEntry(date: .now, template: nil)
}

#Preview("Workout", as: .accessoryRectangular) {
    WorkoutShortcutWidget()
} timeline: {
    WorkoutShortcutEntry(date: .now, template: WidgetSnapshot.sampleTemplates()[0])
    WorkoutShortcutEntry(date: .now, template: nil)
}
