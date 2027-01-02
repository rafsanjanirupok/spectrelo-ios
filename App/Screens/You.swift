import SpectreloCore
import SwiftUI

/// The round picture at the top of every tab.
struct YouButton: ToolbarContent {
    @Environment(AppModel.self) private var model
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Button { model.showsYou = true } label: { Portrait(account: model.saved, size: 40).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                .buttonStyle(.plain).accessibilityLabel(Text("You and settings")).accessibilityIdentifier("you")
        }
        .sharedBackgroundVisibility(.hidden)
    }
}

struct Portrait: View {
    let account: SavedAccount?, size: CGFloat
    var body: some View {
        AsyncImage(url: account?.picture, transaction: Transaction(animation: .easeOut(duration: 0.2))) { phase in
            if let image = phase.image { image.resizable().scaledToFill() } else { letters }
        }
        .frame(width: size, height: size).clipShape(.circle)
    }
    private var letters: some View {
        ZStack {
            Color.field
            if let account { Text(verbatim: account.user.initials).font(Font(TypeStyle.font(size * 0.4, "SemiBold") as CTFont)) } else { Image(systemName: "person.fill").font(.system(size: size * 0.45)) }
        }
        .foregroundStyle(.white)
    }
}

struct YouView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var open
    @State private var path: [SettingsPage] = []
    @State private var asksToLeave = false
    @State private var asked = ""

    /// Every page of the settings with more words it answers to.
    private struct Found: Identifiable { let title: LocalizedStringResource, more: LocalizedStringResource, symbol: String, light: Subject, page: SettingsPage; var id: String { page.rawValue } }
    private var found: [Found] {
        var all = [
            Found(title: "Appearance", more: "theme colour dark light text size", symbol: "paintpalette.fill", light: .bangla, page: .appearance),
            Found(title: "Help and about", more: "contact question problem privacy policy terms version", symbol: "questionmark.circle.fill", light: .physics, page: .help),
        ]
        if model.saved != nil {
            all += [
                Found(title: "Account", more: "name email picture password", symbol: "person.fill", light: .ict, page: .account),
                Found(title: "Your studies", more: "level group class year university faculty", symbol: "graduationcap.fill", light: .physics, page: .studies),
                Found(title: "Goal and week", more: "daily goal minutes first day time zone", symbol: "target", light: .maths, page: .study),
                Found(title: "Edit home", more: "today order hide show", symbol: "square.grid.2x2.fill", light: .ict, page: .home),
                Found(title: "Notifications", more: "bell email quiet hours ring", symbol: "bell.fill", light: .chemistry, page: .notifications),
                Found(title: "Privacy and data", more: "measuring permission data", symbol: "hand.raised.fill", light: .english, page: .privacy),
                Found(title: "AI", more: "assistant explain requests", symbol: "sparkles", light: .biology, page: .ai),
                Found(title: "Devices", more: "sign out phones computers", symbol: "iphone", light: .maths, page: .devices),
                Found(title: "People I have hidden", more: "block classmates", symbol: "eye.slash.fill", light: .ict, page: .hidden),
                Found(title: "Trash", more: "deleted bring back", symbol: "trash.fill", light: .chemistry, page: .trash),
                Found(title: "A copy of my data", more: "download export", symbol: "square.and.arrow.down.fill", light: .maths, page: .copy),
                Found(title: "Books on this phone", more: "offline saved space", symbol: "arrow.down", light: .physics, page: .saved),
                Found(title: "Delete account", more: "remove close leave", symbol: "person.crop.circle.badge.minus", light: .chemistry, page: .delete),
            ]
        }
        let words = asked.split(whereSeparator: \.isWhitespace), locale = model.language.locale
        return all.filter { f in
            let text = [f.title, f.more].map { r in var r = r; r.locale = locale; return String(localized: r) }.joined(separator: " ")
            return words.allSatisfy { text.localizedStandardContains(String($0)) }
        }
    }

    var body: some View {
        @Bindable var model = model
        NavigationStack(path: $path) {
            SettingsList(title: "Settings") {
                if !asked.trimmingCharacters(in: .whitespaces).isEmpty {
                    Section { let hits = found; if hits.isEmpty { Text("No setting has these words.").type(.body).foregroundStyle(Color.muted) } else { ForEach(hits) { row($0.title, $0.symbol, $0.light, $0.page) } } }
                } else { sections }
            }
            .searchable(text: $asked, prompt: Text("Find a setting"))
            .navigationDestination(for: SettingsPage.self) { SettingsPageView(page: $0) }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .environment(\.locale, model.language.locale)
        .environment(\.layoutDirection, model.language.isRightToLeft ? .rightToLeft : .leftToRight)
        .environment(\.calendar, .gregorianHere).tint(.brand)
        .preferredColorScheme(model.theme.scheme)
        .onAppear { if let p = model.opensSettings { model.opensSettings = nil; path = [p] } else if path.isEmpty, let p = UserDefaults.standard.string(forKey: "screen").flatMap(SettingsPage.init) { path = [p] } }
    }

    static let version = "\(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") ?? "") (\(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") ?? ""))"

    private var face: some View {
        HStack(spacing: Space.l) {
            Portrait(account: model.saved, size: 60)
            VStack(alignment: .leading, spacing: 0) {
                if let user = model.saved?.user {
                    Text(verbatim: user.displayName).type(.heading).foregroundStyle(Color.ink)
                    Text(verbatim: user.email).type(.detail).foregroundStyle(Color.muted)
                } else {
                    Text("Looking around").type(.heading).foregroundStyle(Color.ink)
                    Text("Sign in to see your own things").type(.detail).foregroundStyle(Color.muted)
                }
            }
        }
        .padding(.vertical, Space.xs)
    }

    @ViewBuilder private var sections: some View {
        @Bindable var model = model
                Section {
                    if model.saved == nil { face } else { NavigationLink(value: SettingsPage.account) { face }.accessibilityIdentifier("account") }
                }
                if model.saved != nil {
                    Section {
                        row("Your studies", "graduationcap.fill", .physics, .studies)
                        row("Goal and week", "target", .maths, .study, value: model.saved?.user.dailyGoal.map { Text("\($0) min") })
                        row("Edit home", "square.grid.2x2.fill", .ict, .home)
                        row("Notifications", "bell.fill", .chemistry, .notifications)
                        if !model.kept.books.isEmpty || model.shelf.books.contains(where: { $0.ebook?.mayKeep == true }) { row("Books on this phone", "arrow.down", .physics, .saved, value: model.kept.books.isEmpty ? nil : Text(Int64(model.kept.size), format: .byteCount(style: .file))) }
                    }
                }
                Section {
                    Button { model.openLearning() } label: { HStack { SettingsIcon(title: "My learning", symbol: "graduationcap.fill", light: .maths); Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) } }.accessibilityIdentifier("open-learning")
                    door("My classes", "person.3.fill", .biology, "classes") { ClassesPage() }
                    door("My subjects", "books.vertical.fill", .maths, "subjects") { SubjectsPage() }
                    door("My analysis", "chart.bar.fill", .physics, "progress") { ResultsPage() }
                    door("Dictionary", "character.book.closed.fill", .english, "words") { DictionaryPage() }
                    if model.saved != nil { door("Assistant", "sparkles", .biology, "ask") { AssistantPage() } }
                    if model.shop.isSignedIn { door("My purchases", "bag.fill", .bangla, "orders") { OrdersPage() } }
                    if model.saved != nil { door("Compare", "chart.line.uptrend.xyaxis", .chemistry, "compare") { ComparePage() } }
                }
                Section {
                    row("Appearance", "paintpalette.fill", .bangla, .appearance, value: Text(model.theme.name))
                    Picker(selection: $model.language) { ForEach(AppLanguage.allCases) { Text(verbatim: $0.ownName).tag($0) } } label: { SettingsIcon(title: "Language", symbol: "globe", light: .ict) }.accessibilityIdentifier("language")
                    if let u = model.saved?.user, let all = u.currencies, all.count > 1 {
                        Picker(selection: Binding { u.currency ?? "BDT" } set: { model.changeCurrency($0) }) { ForEach(all, id: \.self) { c in Text(verbatim: model.language.locale.localizedString(forCurrencyCode: c) ?? c).tag(c) } } label: { SettingsIcon(title: "Prices shown in", symbol: "banknote.fill", light: .maths) }.accessibilityIdentifier("currency")
                    }
                }
                Section {
                    if model.saved != nil {
                        row("Privacy and data", "hand.raised.fill", .english, .privacy)
                        row("AI", "sparkles", .biology, .ai)
                        row("People I have hidden", "eye.slash.fill", .ict, .hidden)
                        row("Trash", "trash.fill", .chemistry, .trash)
                        row("A copy of my data", "square.and.arrow.down.fill", .maths, .copy)
                    } else { ForEach([LegalText.Kind.privacy, .terms]) { k in NavigationLink { LegalView(kind: k) } label: { SettingsIcon(title: k.name, symbol: k == .privacy ? "hand.raised.fill" : "doc.text.fill", light: .english) } } }
                    row("Help and about", "questionmark.circle.fill", .physics, .help)
                }
                Section {
                    if model.saved != nil {
                        Button(role: .destructive) { asksToLeave = true } label: { Group { if model.isLeaving { ProgressView() } else { Text("Sign out").type(.headline) } }.frame(maxWidth: .infinity) }.disabled(model.isLeaving).accessibilityIdentifier("sign-out")
                            .confirmationDialog("Sign out of this phone?", isPresented: $asksToLeave, titleVisibility: .visible) { Button("Sign out", role: .destructive) { Task { await model.signOut() } } } message: { if model.pocket.waiting > 0 { Text("Not sent to your account yet: \(model.pocket.waiting). Go online first, or it is lost.") } }
                    } else {
                        Button { Task { await model.signOut() } } label: { Text("Sign in").type(.headline).frame(maxWidth: .infinity) }
                    }
                } footer: { Text(verbatim: "Spectrelo \(Self.version)").type(.caption).foregroundStyle(Color.muted).frame(maxWidth: .infinity).padding(.top, Space.s) }
                if Pace.isTrial { Section {} footer: { Text(verbatim: Pace.shared.line).type(.caption, digits: true).foregroundStyle(Color.muted).environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("pace-line") } }
    }
    private func door(_ title: LocalizedStringResource, _ symbol: String, _ light: Subject, _ id: String, @ViewBuilder _ page: @escaping () -> some View) -> some View {
        NavigationLink { page() } label: { SettingsIcon(title: title, symbol: symbol, light: light) }.accessibilityIdentifier("open-\(id)")
    }
    private func row(_ title: LocalizedStringResource, _ symbol: String, _ light: Subject, _ page: SettingsPage, value: Text? = nil) -> some View {
        NavigationLink(value: page) { HStack { SettingsIcon(title: title, symbol: symbol, light: light); Spacer(minLength: Space.s); value?.type(.body, digits: true).foregroundStyle(Color.muted) } }.accessibilityIdentifier(page.rawValue)
    }
}

/// A row's sign, in one of the prism's colours.
struct SettingsIcon: View {
    let title: LocalizedStringResource, symbol: String, light: Subject
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: 30, height: 30).background(light.light, in: .rect(cornerRadius: 8)).accessibilityHidden(true)
            Text(title).type(.body).foregroundStyle(Color.ink)
        }
    }
}
