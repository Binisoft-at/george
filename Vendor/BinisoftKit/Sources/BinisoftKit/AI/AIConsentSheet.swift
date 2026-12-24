#if os(iOS) || os(macOS)
import SwiftUI
import BinisoftKitCore

/// Asks before anything is sent to the AI (App Review 5.1.2(i)): what is sent, to whom, what is
/// never sent, and that it can be turned off any time. The app supplies the lists.
///
///     .sheet(isPresented: $askConsent) {
///         AIConsentSheet(appName: "Nina",
///                        sent: ["Your diary: meals, foods, amounts and notes", …],
///                        notSent: ["Photos", "Apple Health values (unless you turn that on)"]) {
///             ai.giveConsent()
///         }
///     }
public struct AIConsentSheet: View {
    private let appName: String
    private let sent: [String]
    private let notSent: [String]
    private let onAgree: () -> Void
    private let onDecline: () -> Void

    @Environment(\.dismiss) private var dismiss

    public init(appName: String, sent: [String], notSent: [String],
                onDecline: @escaping () -> Void = {}, onAgree: @escaping () -> Void) {
        self.appName = appName
        self.sent = sent
        self.notSent = notSent
        self.onAgree = onAgree
        self.onDecline = onDecline
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: "sparkles")
                            .font(.largeTitle)
                            .foregroundStyle(Brand.accent)
                            .accessibilityHidden(true)
                        Text("Use AI in \(appName)?")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("To answer your questions, \(appName) sends what the assistant needs to **Anthropic**, the company behind Claude, using your own API key. Anthropic uses it to answer you.")
                            .font(.body)
                    }

                    BulletGroup(title: "What is sent", symbol: "arrow.up.circle.fill", items: sent, tint: Brand.accent)
                    BulletGroup(title: "Never sent", symbol: "xmark.circle.fill", items: notSent, tint: .secondary)

                    VStack(alignment: .leading, spacing: 8) {
                        Label("Nothing is sent before you agree.", systemImage: "hand.raised.fill")
                        Label("Turn it off any time in Settings → AI.", systemImage: "switch.2")
                        Label("Suggestions from the AI change nothing until you confirm them.", systemImage: "checkmark.shield.fill")
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    Link("Anthropic's privacy policy", destination: URL(string: "https://www.anthropic.com/legal/privacy")!)
                        .font(.subheadline)
                }
                .padding(20)
                .frame(maxWidth: 560, alignment: .leading)
                .frame(maxWidth: .infinity)
            }
            .kitPageSurface()
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 10) {
                    Button {
                        onAgree()
                        dismiss()
                    } label: {
                        Text("Agree")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryActionStyle()
                    .controlSize(.large)

                    Button("Not Now") {
                        onDecline()
                        dismiss()
                    }
                    .controlSize(.large)
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(.bar)
            }
            .navigationTitle("AI")
            .inlineNavigationTitle()
        }
        .sheetFrame(minWidth: 480, minHeight: 600)
        .interactiveDismissDisabled()
    }
}

private struct BulletGroup: View {
    let title: String
    let symbol: String
    let items: [String]
    let tint: Color

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text(title)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                ForEach(items, id: \.self) { item in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Image(systemName: symbol)
                            .foregroundStyle(tint)
                            .accessibilityHidden(true)
                        Text(item)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card()
        }
    }
}
#endif
