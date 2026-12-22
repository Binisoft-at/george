#if os(iOS)
import GeorgeCore
import SwiftUI
import WidgetKit

/// Every widget size and Live Activity state on one board, drawn by the widgets' own views
/// (Shared/WidgetViews) with the neutral sample data – for checking them without a Home Screen. Only
/// the demo screen "widgets" opens it (`-Demo -DemoScreen widgets`); CI shoots it in light and dark.
/// The board fits the screen; "Fit to Screen" off shows it at full size to scroll.
struct WidgetGalleryView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var systemScheme
    @State private var fits = true
    @State private var appearance: Appearance = .system
    @State private var boardSize: CGSize = .zero
    /// One clock for the whole board: "today" and the countdowns agree.
    @State private var now = Date()

    enum Appearance: String, CaseIterable, Identifiable {
        case system = "System"
        case light = "Light"
        case dark = "Dark"

        var id: String { rawValue }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { proxy in
                let scale = fitScale(in: proxy.size)
                ScrollView([.vertical, .horizontal]) {
                    board
                        .fixedSize()
                        .onGeometryChange(for: CGSize.self) { $0.size } action: { boardSize = $0 }
                        .scaleEffect(scale, anchor: .topLeading)
                        .frame(width: boardSize.width * scale, height: boardSize.height * scale, alignment: .topLeading)
                }
                .scrollDisabled(fits)
            }
            .background(Ground.page)
            .navigationTitle("Widgets")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
                ToolbarItem(placement: .topBarLeading) {
                    Menu {
                        Picker("Appearance", selection: $appearance) {
                            ForEach(Appearance.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Toggle("Fit to Screen", isOn: $fits)
                    } label: {
                        Label("Options", systemImage: "ellipsis.circle")
                    }
                }
            }
        }
    }

    /// Small enough for the whole board to show at once (never larger than 100 %).
    private func fitScale(in available: CGSize) -> CGFloat {
        guard fits, boardSize.width > 0, boardSize.height > 0 else { return 1 }
        return min(1, available.width / boardSize.width, available.height / boardSize.height)
    }

    private var scheme: ColorScheme {
        switch appearance {
        case .system: return systemScheme
        case .light: return .light
        case .dark: return .dark
        }
    }

    // MARK: Board

    /// Two columns of about the same height, so the board fits an iPhone screen at about 40 %.
    private var board: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 14) {
                GallerySection("Up Next · medium – idle, today, done today, live") {
                    ForEach(WidgetSnapshot.Sample.allCases, id: \.self) { sample in
                        HomeTile(.systemMedium) {
                            NextWorkoutView(snapshot: snapshot(sample), date: now, family: .systemMedium)
                        }
                    }
                }
                GallerySection("This Week · large") {
                    HomeTile(.systemLarge) {
                        ThisWeekView(snapshot: snapshot(.today), date: now, family: .systemLarge)
                    }
                }
                GallerySection("This Week · medium, Workout · deleted") {
                    HomeTile(.systemMedium) {
                        ThisWeekView(snapshot: snapshot(.idle), date: now, family: .systemMedium)
                    }
                    HomeTile(.systemSmall) {
                        WorkoutShortcutView(template: nil, family: .systemSmall)
                    }
                }
                GallerySection("This Week · small, Workout · small") {
                    HStack(alignment: .top, spacing: 10) {
                        HomeTile(.systemSmall) {
                            ThisWeekView(snapshot: snapshot(.doneToday), date: now, family: .systemSmall)
                        }
                        HomeTile(.systemSmall) {
                            WorkoutShortcutView(template: templates.first, family: .systemSmall)
                        }
                    }
                }
            }
            VStack(alignment: .leading, spacing: 14) {
                GallerySection("Live Activity – working, resting, hold, paused, all done, saved") {
                    ForEach(Array(liveStates.enumerated()), id: \.offset) { _, state in
                        LiveTile {
                            WorkoutLockScreenView(attributes: .preview, state: state, isStale: false)
                        }
                    }
                }
                GallerySection("Up Next · small – today, live") {
                    HStack(alignment: .top, spacing: 10) {
                        HomeTile(.systemSmall) {
                            NextWorkoutView(snapshot: snapshot(.today), date: now, family: .systemSmall)
                        }
                        HomeTile(.systemSmall) {
                            NextWorkoutView(snapshot: snapshot(.live), date: now, family: .systemSmall)
                        }
                    }
                }
                GallerySection("Lock Screen") {
                    lockScreen
                }
            }
        }
        .padding(16)
        .background(Ground.page)
        .environment(\.colorScheme, scheme)
        // Their buttons are App Intents and links: here they only show.
        .allowsHitTesting(false)
    }

    /// The Lock Screen's families as they stand on a dark wallpaper.
    private var lockScreen: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                LockTile(.accessoryRectangular) {
                    NextWorkoutView(snapshot: snapshot(.today), date: now, family: .accessoryRectangular)
                }
                LockTile(.accessoryRectangular) {
                    NextWorkoutView(snapshot: snapshot(.live), date: now, family: .accessoryRectangular)
                }
            }
            HStack(spacing: 10) {
                LockTile(.accessoryRectangular) {
                    ThisWeekView(snapshot: snapshot(.today), date: now, family: .accessoryRectangular)
                }
                LockTile(.accessoryRectangular) {
                    WorkoutShortcutView(template: templates.first, family: .accessoryRectangular)
                }
            }
            HStack(spacing: 10) {
                LockTile(.accessoryCircular) {
                    ThisWeekView(snapshot: snapshot(.today), date: now, family: .accessoryCircular)
                }
                LockTile(.accessoryCircular) {
                    WorkoutShortcutView(template: templates.first, family: .accessoryCircular)
                }
                LockTile(.accessoryCircular) {
                    WorkoutShortcutView(template: nil, family: .accessoryCircular)
                }
            }
            LockTile(.accessoryInline) {
                NextWorkoutView(snapshot: snapshot(.today), date: now, family: .accessoryInline)
            }
            LockTile(.accessoryInline) {
                ThisWeekView(snapshot: snapshot(.today), date: now, family: .accessoryInline)
            }
        }
        .padding(12)
        .frame(width: 364, alignment: .leading)
        .foregroundStyle(.white)
        .background(.black, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .environment(\.colorScheme, .dark)
    }

    // MARK: Samples

    private func snapshot(_ sample: WidgetSnapshot.Sample) -> WidgetSnapshot {
        WidgetSnapshot.sample(sample, now: now)
    }

    private var templates: [WidgetSnapshot.Template] {
        WidgetSnapshot.sampleTemplates(now: now)
    }

    private var liveStates: [WorkoutActivityAttributes.ContentState] {
        [.working, .resting, .holding, .paused, .allDone, .saved]
    }

    /// The point sizes of a 6.1-inch iPhone's widgets.
    static func size(of family: WidgetFamily) -> CGSize {
        switch family {
        case .systemSmall: return CGSize(width: 170, height: 170)
        case .systemMedium: return CGSize(width: 364, height: 170)
        case .systemLarge: return CGSize(width: 364, height: 382)
        case .accessoryRectangular: return CGSize(width: 160, height: 72)
        case .accessoryCircular: return CGSize(width: 72, height: 72)
        case .accessoryInline: return CGSize(width: 330, height: 22)
        default: return CGSize(width: 170, height: 170)
        }
    }
}

/// A caption over a group of tiles.
private struct GallerySection<Content: View>: View {
    let title: String
    let content: Content

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.secondary)
            content
        }
    }
}

/// A Home Screen widget: its size, the system's content margins, continuous corners and the plain
/// ground the widgets set as their container background.
private struct HomeTile<Content: View>: View {
    let family: WidgetFamily
    let content: Content

    init(_ family: WidgetFamily, @ViewBuilder content: () -> Content) {
        self.family = family
        self.content = content()
    }

    var body: some View {
        let size = WidgetGalleryView.size(of: family)
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        content
            .padding(16)
            .frame(width: size.width, height: size.height)
            .background(WidgetPalette.ground, in: shape)
            .clipShape(shape)
    }
}

/// A Lock Screen widget: no background of its own; a faint outline shows its bounds.
private struct LockTile<Content: View>: View {
    let family: WidgetFamily
    let content: Content

    init(_ family: WidgetFamily, @ViewBuilder content: () -> Content) {
        self.family = family
        self.content = content()
    }

    var body: some View {
        let size = WidgetGalleryView.size(of: family)
        content
            .frame(width: size.width, height: size.height, alignment: family == .accessoryCircular ? .center : .leading)
            .overlay {
                RoundedRectangle(cornerRadius: family == .accessoryCircular ? size.width / 2 : 12, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.15), lineWidth: 1)
            }
    }
}

/// The Live Activity's Lock Screen card at its size.
private struct LiveTile<Content: View>: View {
    let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        content
            .frame(width: 364, height: 160)
            .background(WidgetPalette.ground, in: shape)
            .clipShape(shape)
    }
}

#Preview("Widget gallery") {
    WidgetGalleryView()
}
#endif
