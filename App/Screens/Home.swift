import SpectreloCore
import SwiftUI

extension HomeSection {
    /// The website's names. Today's own titles use the same ones, so a part is found again under the name it has there.
    var name: LocalizedStringResource {
        switch self {
        case .motivation: "Daily motivation"; case .glance: "At a glance"; case .today: "Today's list"; case .next: "Next step"; case .announcements: "Notices"
        case .classes: "My classes"; case .reading: "Continue reading"; case .courses: "Your courses"; case .start: "Get started"
        }
    }
}

/// Which parts of Today to see, and in which order. One order for the app and the website.
struct HomePage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale

    var body: some View {
        let layout = model.home, isUsual = model.saved?.user.home == nil
        SettingsList(title: "Edit home") {
            Section {
                ForEach(layout.order, id: \.self) { s in
                    Toggle(isOn: Binding { !layout.hidden.contains(s) } set: { model.arrange(model.home.showing(s, $0)) }) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(s.name).type(.body).foregroundStyle(Color.ink)
                            if s == .motivation, model.motivation == .off { Text("Turned off in Appearance").type(.caption).foregroundStyle(Color.muted) }
                        }
                    }
                    .frame(minHeight: Size.tap).accessibilityIdentifier("part-\(s.rawValue)")
                    .accessibilityActions {
                        let i = layout.order.firstIndex(of: s) ?? 0
                        if i > 0 { Button("Move up") { move(s, to: i - 1) } }
                        if i < layout.order.count - 1 { Button("Move down") { move(s, to: i + 1) } }
                    }
                }
                .onMove { from, to in if let i = from.first { move(layout.order[i], to: to > i ? to - 1 : to) } }
            } header: {
                // Above the list it changes, so the change is seen.
                Button { withAnimation(Motion.settle) { model.arrange(nil) } } label: { Text("Back to the usual order").type(.headline).foregroundStyle(isUsual ? Color.muted : Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                    .buttonStyle(.borderless).disabled(isUsual).accessibilityIdentifier("usual-order")
            } footer: { Text("Drag to change the order. The switch shows or hides a part. It is the same on the website.").type(.caption).foregroundStyle(Color.muted) }
        }
        .environment(\.editMode, .constant(.active)) // the handles are always there
        .sensoryFeedback(.impact(weight: .medium), trigger: layout.order)
        .sensoryFeedback(.selection, trigger: layout.hidden)
    }

    private func move(_ s: HomeSection, to place: Int) {
        model.arrange(model.home.moving(s, to: place))
        var name = s.name, said: LocalizedStringResource = "Place \(place + 1) of \(model.home.order.count)"
        name.locale = locale; said.locale = locale
        AccessibilityNotification.Announcement([String(localized: name), String(localized: said)].joined(separator: ", ")).post()
    }
}

/// From the end of Today: half the screen, so the page is seen changing behind it.
struct HomeSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            HomePage().toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationContentInteraction(.scrolls).presentationDragIndicator(.visible)
    }
}
