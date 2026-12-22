#if os(iOS)
import SwiftUI

/// Every widget and Live Activity state side by side, in light and dark, for checking them without
/// a Home Screen. A placeholder until the app can draw the widget views itself.
struct WidgetGalleryView: View {
    var body: some View {
        NavigationStack {
            ContentUnavailableView("Widget gallery", systemImage: "square.grid.2x2")
                .navigationTitle("Widgets")
        }
    }
}
#endif
