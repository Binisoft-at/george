import SwiftUI
import CoreImage
import CoreImage.CIFilterBuiltins
import BinisoftKit
import GeorgeCore
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

/// Invites one person to a circle this user made: a one-time link to send (Messages, Mail …) and
/// the same link as a QR code to scan with the camera when you're together.
struct InviteSheet: View {
    @Environment(PartnerStore.self) private var partners
    @Environment(\.dismiss) private var dismiss
    let circleID: UUID

    @State private var link: URL?
    @State private var failed = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: Space.xxs) {
                    Text("Invite a partner")
                        .font(.heroTitle)
                        .foregroundStyle(Ink.primary)
                    Text("Each link works for one person. Make a new one for the next friend.")
                        .font(.meta)
                        .foregroundStyle(Ink.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let link {
                    VStack(spacing: Space.m) {
                        QRCodeImage(text: link.absoluteString)
                            .frame(width: 220, height: 220)
                            .padding(Space.s)
                            .background(Color.white, in: RoundedRectangle(cornerRadius: Radius.small, style: .continuous))
                            .accessibilityLabel("QR code of the invite link")
                        Text("Together? Let them scan this with their camera.")
                            .font(.footnote)
                            .foregroundStyle(Ink.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(Space.m)
                    .surface(Radius.card)

                    ShareLink(item: link, subject: Text("Join my circle in George"),
                              message: Text("Train with me in George – this link adds you to my circle.")) {
                        Label("Send Invite Link", systemImage: "square.and.arrow.up")
                            .font(.headline)
                            .onAccentLabel()
                            .frame(maxWidth: .infinity)
                    }
                    .primaryActionStyle()

                    Button {
                        copy(link)
                    } label: {
                        Label(copied ? "Copied" : "Copy Link", systemImage: copied ? "checkmark" : "doc.on.doc")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.georgeSecondary(.rounded))
                } else if failed {
                    MessageView(title: "No link yet", systemImage: "link.badge.plus",
                                message: partners.problem ?? "George couldn't make an invite link. Try again in a moment.",
                                actionTitle: "Try Again") { Task { await load() } }
                } else {
                    HStack(spacing: Space.s) {
                        ProgressView()
                        Text("Making a link…")
                            .foregroundStyle(Ink.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 220)
                }

                Label("Partners see your George training – never anything from Apple Health. You choose what in What Partners See.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .foregroundStyle(Ink.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding()
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .background(Ground.page)
        .navigationTitle("Invite")
        .inlineTitle()
        .toolbar {
            ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
        }
        .task { await load() }
        .macSheet(width: 480, height: 640)
    }

    private func load() async {
        failed = false
        link = await partners.inviteLink(for: circleID)
        failed = link == nil
    }

    private func copy(_ url: URL) {
        #if os(iOS)
        UIPasteboard.general.url = url
        #elseif os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        #endif
        Haptics.success()
        withAnimation(.snappy) { copied = true }
    }
}

/// A QR code of `text`, sharp at any size (Core Image's generator, scaled without smoothing).
struct QRCodeImage: View {
    let text: String
    /// Made once per link, not on every redraw of the sheet.
    @State private var image: CGImage?

    /// One Core Image context for every code (Apple: don't make many).
    private static let context = CIContext(options: nil)

    var body: some View {
        Group {
            if let image {
                Image(decorative: image, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
            } else {
                Image(systemName: "qrcode")
                    .resizable()
                    .aspectRatio(1, contentMode: .fit)
                    .foregroundStyle(Ink.tertiary)
            }
        }
        .task(id: text) { image = Self.make(text) }
    }

    static func make(_ text: String) -> CGImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        return context.createCGImage(scaled, from: scaled.extent)
    }
}
