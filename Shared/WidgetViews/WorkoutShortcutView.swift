#if os(iOS)
import AppIntents
import GeorgeCore
import SwiftUI
import WidgetKit

/// The Workout widget: one chosen template and its one-tap Start. On the Lock Screen a tap opens the
/// template in George. A template that was deleted (or none chosen yet) asks to choose one.
struct WorkoutShortcutView: View {
    /// The chosen template as the latest snapshot has it; nil when it's gone or none is chosen.
    let template: WidgetSnapshot.Template?
    let family: WidgetFamily

    var body: some View {
        content
            .widgetURL(template.map { AppLink.template($0.id).url } ?? AppLink.today.url)
    }

    @ViewBuilder
    private var content: some View {
        switch family {
        case .accessoryCircular: circular
        case .accessoryRectangular: rectangular
        default: small
        }
    }

    // MARK: Home Screen

    private var small: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let template {
                WidgetKindBadge(symbol: template.symbol, size: 32, tintHex: template.tintHex, family: family)
                Spacer(minLength: 2)
                Text(template.name)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text(template.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 4)
                Button(intent: StartTemplateByIDIntent(templateID: template.id)) {
                    StartLabel()
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .tint(WidgetStyle.accent)
                .accessibilityLabel("Start \(template.name)")
            } else {
                WidgetKindBadge(symbol: "figure.strengthtraining.traditional", size: 32, family: family)
                Spacer(minLength: 2)
                Text(Self.choose)
                    .font(.title3.bold())
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Text("Touch and hold, then Edit Widget")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
                Spacer(minLength: 0)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: Lock Screen

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: template?.symbol ?? "plus")
                .font(.system(size: 22, weight: .semibold))
                .widgetAccentable()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(template.map { "Open \($0.name)" } ?? Self.choose)
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label("WORKOUT", systemImage: template?.symbol ?? "figure.strengthtraining.traditional")
                .font(.caption.weight(.bold))
                .lineLimit(1)
                .widgetAccentable()
            Text(template?.name ?? Self.choose)
                .font(.headline)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text(template?.detail ?? "Edit the widget to pick one")
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    static let choose = "Choose a workout"
}
#endif
