import SpectreloCore
import SwiftUI
import WebKit

/// An EPUB: its words flow to the size one likes. The bars stand still here, so that they never lie over a line.
struct WordBookView: View {
    let book: Book, isNight: Bool
    @Environment(AppModel.self) private var model
    @State private var reader: WordBook?
    var body: some View {
        ZStack { if let reader { WordPages(reader: reader, isNight: isNight) } else { Color.paper.ignoresSafeArea() } }
            .onAppear { if reader == nil { reader = WordBook(book: book, app: model) } }
    }
}

private struct FlowPage: UIViewRepresentable {
    let web: WKWebView
    func makeUIView(context: Context) -> WKWebView { web }
    func updateUIView(_ v: WKWebView, context: Context) {}
}

private struct WordPages: View {
    enum Panel: String, Identifiable { case list, search; var id: String { rawValue } }
    private struct Doing: Identifiable { let work: MarkWork, picked: PickedWords; var id: String { work.id } }
    @Bindable var reader: WordBook
    let isNight: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @AppStorage("reader-look") private var look = PageLook.auto
    @AppStorage("words-size") private var size = 100
    @AppStorage("words-line") private var line = 1.6
    @State private var panel: Panel?
    @State private var showsLook = false
    @State private var doing: Doing?
    @State private var drag: Double?
    @State private var aloud: String?
    private static let lines = [1.4, 1.6, 1.8, 2]

    private var tone: BookPages.Tone { look.tone(isNight: isNight, theme: model.theme) }
    private var now: WordBook.Look { .init(size: size, line: line, tone: tone) }
    private var isReady: Bool { if case .ready = reader.state { true } else { false } }

    var body: some View {
        ZStack {
            Color(uiColor: UIColor(hex: tone.paper)).ignoresSafeArea()
            VStack(spacing: Space.s) {
                top
                ReaderClock()
                ZStack {
                    FlowPage(web: reader.web).opacity(isReady ? 1 : 0).accessibilityHidden(!isReady).accessibilityIdentifier("words")
                    switch reader.state {
                    case .opening: ProgressView().accessibilityLabel(Text("Opening the book"))
                    case .stopped(let words):
                        VStack(spacing: Space.l) {
                            Text(words).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                            Button { Task { await reader.open(now) } } label: { Text("Try again") }.buttonStyle(MainButton()).accessibilityIdentifier("again")
                        }
                        .frame(maxWidth: 360).padding(Space.page)
                    case .ready: EmptyView()
                    }
                }
                .frame(maxWidth: 760, maxHeight: .infinity)
                bottom.opacity(isReady ? 1 : 0).disabled(!isReady)
            }
            .overlay(alignment: .bottom) { if reader.picked != nil { MarkBar(reader: reader) { w in if let p = reader.picked { doing = Doing(work: w, picked: p) } }.padding(.horizontal, Space.page).padding(.bottom, Space.s).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .animation(Motion.quick, value: reader.picked == nil)
        }
        .foregroundStyle(Color.ink).buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .task { await reader.open(now) }
        .onChange(of: now) { _, n in reader.change(n) }
        .sheet(item: $panel) { p in
            Group { switch p { case .list: WordLists(reader: reader); case .search: WordSearch(reader: reader) } }.presentationDetents([.medium, .large]).presentationDragIndicator(.visible).tint(.brand).follows(dark: tone == .dark)
        }
        .sheet(item: $doing) { d in if let f = reader.book.own { MarkSheet(work: d.work, reader: reader, file: f, picked: d.picked).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).follows(dark: tone == .dark) } }
        .confirmationDialog(Text("Leaves the app: \(Text(verbatim: reader.leaves?.host() ?? ""))"), isPresented: Binding { reader.leaves != nil } set: { if !$0 { reader.leaves = nil } }, titleVisibility: .visible, presenting: reader.leaves) { u in Button("Open") { openURL(u) } }
        .onChange(of: phase) { if phase != .active { reader.close() } }
        .onDisappear { reader.close(); if let aloud, ReadsAloud.shared.now == aloud { ReadsAloud.shared.stop() } }
        .sensoryFeedback(.selection, trigger: reader.isMarked)
        .countsReading(reader.book, isReady: isReady, place: reader.part)
        .follows(dark: tone == .dark)
    }

    private func icon(_ symbol: String, _ name: LocalizedStringResource, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.body.weight(.medium)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text(name)).accessibilityIdentifier(id)
    }
    private var top: some View {
        HStack(spacing: Space.s) {
            Button { dismiss() } label: { Image(systemName: "chevron.backward").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Close")).accessibilityIdentifier("close-book")
            VStack(alignment: .leading, spacing: 0) {
                Text(reader.book.title).type(.headline).lineLimit(1)
                if let c = reader.chapter { Text(verbatim: c.title).type(.caption).foregroundStyle(Color.muted).lineLimit(1) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            if isReady {
                HStack(spacing: 0) {
                    icon("magnifyingglass", "Search in this book", "find") { panel = .search }
                    icon("textformat.size", "Letters and colours", "look") { showsLook = true }.popover(isPresented: $showsLook) { lookPanel.follows(dark: tone == .dark) }
                    icon(reader.isMarked ? "bookmark.fill" : "bookmark", reader.isMarked ? "Remove bookmark" : "Bookmark this page", "mark") { Task { await reader.bookmark() } }.foregroundStyle(reader.isMarked ? Color.brand : Color.ink)
                }
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .padding(.horizontal, Space.page)
    }
    private var bottom: some View {
        VStack(spacing: Space.xs) {
            if let t = reader.markTrouble, reader.picked == nil { Text(t).type(.detail).foregroundStyle(Color.wrong) }
            if reader.back != nil { Button { reader.goBack() } label: { Text("Back to where you were").type(.detail).padding(.horizontal, Space.l).frame(minHeight: Size.tap).contentShape(.capsule) }.glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("back-to-page") }
            HStack(spacing: 0) {
                icon("list.bullet", "Contents and bookmarks", "list") { panel = .list }
                icon("chevron.backward", "Previous page", "page-back") { reader.turn(-1) }.disabled(reader.isFirst).opacity(reader.isFirst ? 0.35 : 1)
                if reader.isMeasured {
                    Slider(value: Binding { drag ?? reader.part } set: { drag = $0 }, in: 0...1) { on in if !on, let d = drag { drag = nil; reader.go(part: d) } }
                        .accessibilityLabel(Text("How much you have read")).accessibilityValue(Text(reader.part, format: .percent.precision(.fractionLength(0))))
                } else { ProgressLine(part: reader.part).padding(.horizontal, Space.s) }
                Text(drag ?? reader.part, format: .percent.precision(.fractionLength(0))).type(.detail, digits: true).frame(minWidth: 48).accessibilityIdentifier("part-read")
                icon("chevron.forward", "Next page", "page-next") { reader.turn(1) }.disabled(reader.isLast).opacity(reader.isLast ? 0.35 : 1)
            }
            .padding(.horizontal, Space.s).frame(minHeight: 56).glassEffect(.regular, in: .capsule).frame(maxWidth: 640)
        }
        .padding(.horizontal, Space.page).padding(.bottom, Space.s)
    }
    private var lookPanel: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("Size of the letters").type(.headline).foregroundStyle(Color.ink); Spacer()
                icon("minus", "Smaller letters", "letters-less") { size = max(70, size - 10) }.disabled(size <= 70)
                Text(Double(size) / 100, format: .percent.precision(.fractionLength(0))).type(.detail, digits: true).foregroundStyle(Color.ink).frame(minWidth: 48)
                icon("plus", "Larger letters", "letters-more") { size = min(200, size + 10) }.disabled(size >= 200)
            }
            Text("Space between the lines").type(.headline).foregroundStyle(Color.ink)
            Picker(selection: $line) { ForEach(Self.lines, id: \.self) { Text($0, format: .number.precision(.fractionLength(1))).tag($0) } } label: { Text("Space between the lines") }.pickerStyle(.segmented)
            Text("Page colours").type(.headline).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) { ForEach(PageLook.allCases, id: \.self) { l in Choice(text: Text(l.name), isOn: l == look) { look = l }.accessibilityIdentifier("look-\(l.rawValue)") } }
            Button { Task { let w = await reader.words(); if !w.isEmpty { aloud = w; ReadsAloud.shared.toggle(w) } } } label: {
                let on = aloud != nil && ReadsAloud.shared.now == aloud
                Label { Text(on ? "Stop" : "Read this chapter aloud") } icon: { Image(systemName: on ? "stop.fill" : "speaker.wave.2") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect)
            }
            .accessibilityIdentifier("chapter-aloud")
        }
        .padding(Space.l).frame(width: 330).presentationCompactAdaptation(.popover).tint(.brand)
    }
}

/// The chapters, the kept places and the marked words.
private struct WordLists: View {
    enum Part: String, CaseIterable { case contents, marks, lights
        var name: LocalizedStringResource { switch self { case .contents: "Contents"; case .marks: "Bookmarks"; case .lights: "Highlights" } }
    }
    let reader: WordBook
    @Environment(\.dismiss) private var dismiss
    @State private var part = Part.contents
    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker(selection: $part) { ForEach(Part.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Contents and bookmarks") }
                    .pickerStyle(.segmented).padding(.horizontal, Space.page).padding(.vertical, Space.s)
                Group {
                    switch part {
                    case .contents: if reader.contents.isEmpty { say("This book has no list of contents.") } else { chapters }
                    case .marks: if reader.bookmarks.isEmpty { say("No bookmarks yet. Tap the bookmark at the top to keep a page.") } else { marks }
                    case .lights: MarksList(reader: reader) { m in if let c = m.cfi { go(c) } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.paper)
            .navigationTitle(Text(reader.book.title)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
    }
    private func say(_ w: LocalizedStringResource) -> some View { Text(w).type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(Space.xl) }
    private func go(_ place: String) { reader.go(place); dismiss() }
    private var chapters: some View {
        let now = reader.chapter?.id
        return List(reader.contents) { e in
            Button { go(e.href) } label: {
                Text(verbatim: e.title).type(e.depth == 0 ? .headline : .body).foregroundStyle(e.id == now ? Color.brand : Color.ink).padding(.leading, CGFloat(e.depth) * Space.l).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).listRowBackground(Color.card).accessibilityAddTraits(e.id == now ? .isSelected : []).accessibilityIdentifier("chapter-\(e.id)")
        }
        .scrollContentBackground(.hidden)
    }
    private var marks: some View {
        List(Array(reader.bookmarks.enumerated()), id: \.element.id) { i, m in
            Button { if let c = m.cfi { go(c) } } label: { Label { Text("Bookmark \(i + 1)") } icon: { Image(systemName: "bookmark.fill").foregroundStyle(Color.brand) }.type(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect) }
                .buttonStyle(.plain).listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden)
    }
}

/// Looks through the book on the phone: nothing is sent anywhere.
private struct WordSearch: View {
    let reader: WordBook
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isTyping = true
    var body: some View {
        NavigationStack {
            results.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
                .searchable(text: $text, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search in this book"))
                .navigationTitle(Text("Search in this book")).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .task(id: text) { await reader.search(text) }
    }
    @ViewBuilder private var results: some View {
        if text.trimmingCharacters(in: .whitespaces).count < 2 { Text("Type at least 2 characters.").type(.body).foregroundStyle(Color.muted) }
        else if reader.isSearching || reader.hits == nil { ProgressView() }
        else if let h = reader.hits, h.isEmpty { ContentUnavailableView.search(text: text) }
        else {
            List(reader.hits ?? []) { h in
                Button { reader.go(h); dismiss() } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        if let t = reader.title(of: h.section) { Text(verbatim: t).type(.caption).foregroundStyle(Color.muted).lineLimit(1) }
                        Text(marked(h.words)).type(.body).foregroundStyle(Color.ink).lineLimit(3)
                    }
                    .frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain).listRowBackground(Color.card).accessibilityIdentifier("word-hit-\(h.id)")
            }
            .scrollContentBackground(.hidden)
        }
    }
    private func marked(_ words: String) -> AttributedString {
        var a = AttributedString(words)
        if let r = a.range(of: text.trimmingCharacters(in: .whitespaces), options: .caseInsensitive) { a[r].foregroundColor = .brand; a[r].inlinePresentationIntent = .stronglyEmphasized }
        return a
    }
}
