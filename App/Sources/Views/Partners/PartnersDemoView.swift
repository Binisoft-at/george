import SwiftUI
import GeorgeCore

/// The partner screens for `-Demo -DemoScreen partners|circle|invite|profile` (made-up circle from
/// `PartnerStore(…, demo: true)`).
struct PartnersDemoView: View {
    let screen: String

    static let screens = ["partners", "circle", "invite", "profile"]

    var body: some View {
        NavigationStack {
            switch screen {
            case "circle": CircleDetailView(circleID: PartnerStore.demoCircleID)
            case "invite": InviteSheet(circleID: PartnerStore.demoCircleID)
            case "profile": ProfileEditorView()
            default: PartnersView()
            }
        }
    }
}
