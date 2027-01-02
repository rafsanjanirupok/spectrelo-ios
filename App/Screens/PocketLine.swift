import SpectreloCore
import SwiftUI

/// Says when a page shows the copy on the phone, what waits for the internet, and what the account did with it. Nothing to say: nothing there.
struct PocketLine: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let p = model.pocket
        if p.isAway || p.waiting > 0 || p.twins > 0 || !p.refused.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                if p.isAway { Label("No internet. You see your own records as they are on this phone.", systemImage: "wifi.slash") }
                if p.waiting > 0 { Label("Waiting to be sent: \(p.waiting). It goes to your account when you are online.", systemImage: "arrow.up.circle") }
                if p.twins > 0 { Label("Something was changed here and on another device. Both versions are kept.", systemImage: "doc.on.doc") }
                if !p.refused.isEmpty { Label { Text("Your account did not take this: \(p.refused.joined(separator: ", "))") } icon: { Image(systemName: "exclamationmark.triangle") }.foregroundStyle(Color.wrong) }
                if p.twins > 0 || !p.refused.isEmpty { Button { model.pocketWasRead() } label: { Text("OK").type(.headline).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.foregroundStyle(Color.brand).accessibilityIdentifier("pocket-read") }
            }
            .type(.detail).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .contain).accessibilityIdentifier("pocket")
        }
    }
}
