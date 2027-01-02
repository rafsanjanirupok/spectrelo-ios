import SpectreloCore
import SwiftUI

extension View {
    /// Opens a book over everything, out of its cover.
    /// `besideTimer`: read from the study timer's screen, whose minutes already count.
    func reader(_ book: Binding<Book?>, in space: Namespace.ID, besideTimer: Bool = false) -> some View { modifier(ReaderCover(book: book, space: space, besideTimer: besideTimer)) }
}
private struct ReaderCover: ViewModifier {
    @Binding var book: Book?
    let space: Namespace.ID, besideTimer: Bool
    @Environment(\.colorScheme) private var scheme
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $book) { b in ReaderView(book: b, isNight: scheme == .dark).environment(\.isBesideTimer, besideTimer).navigationTransition(.zoom(sourceID: b.id, in: space)).interactiveDismissDisabled() }
    }
}

/// How pages look, for every book on this phone.
enum PageLook: String, CaseIterable { case auto, light, sepia, dark
    var name: LocalizedStringResource { switch self { case .auto: "Like the app"; case .light: "Normal"; case .sepia: "Sepia"; case .dark: "Dark page" } }
    func tone(isNight: Bool, theme: Theme) -> BookPages.Tone {
        switch self { case .light: .light; case .sepia: .sepia; case .dark: .dark; case .auto: isNight ? .dark : [.paper, .desert].contains(theme) ? .sepia : .light }
    }
}

/// The book is the screen: its paper reaches every edge, and the bars float over it and go away.
struct ReaderView: View {
    let book: Book, isNight: Bool
    @Environment(AppModel.self) private var model
    @State private var reader: ReaderModel?
    var body: some View {
        ZStack { if book.ebook?.isAnimated == true { SlidesView(book: book, isNight: isNight) } else if book.own?.kind == .epub { WordBookView(book: book, isNight: isNight) } else if let reader { ReaderPages(reader: reader, isNight: isNight) } else { Color.paper.ignoresSafeArea() } }
            .task {
                if book.ebook?.isAnimated == true || book.own?.kind == .epub { return }
                if reader == nil { reader = ReaderModel(book: book, app: model) }
                await reader?.open()
            }
            .onChange(of: model.kept.books[book.id] == nil) { _, gone in if gone { Task { await reader?.lost() } } }
            .environment(\.locale, model.language.locale).environment(\.layoutDirection, model.language.isRightToLeft ? .rightToLeft : .leftToRight)
            .environment(\.calendar, .gregorianHere).tint(.brand)
    }
}

private struct ReaderPages: View {
    enum Panel: String, Identifiable { case list, search, explain; var id: String { rawValue } }
    let reader: ReaderModel, isNight: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var still
    @AppStorage("reader-look") private var look = PageLook.auto
    @AppStorage("reader-runs") private var runs = false
    @State private var isBare = false
    @State private var panel: Panel?
    @State private var showsLook = false
    @State private var tellsKeep = false
    @State private var asksForPage = false
    @State private var typed = ""
    @State private var drag: Double?
    @State private var shop = false
    @State private var settling = Settling()
    @State private var doing: Doing?
    private struct Doing: Identifiable { let work: MarkWork, picked: PickedWords; var id: String { work.id } }

    private var tone: BookPages.Tone { look.tone(isNight: isNight, theme: model.theme) }
    private var paper: Color { Color(uiColor: UIColor(hex: tone.paper)) }
    private var isReady: Bool { if case .ready = reader.state { true } else { false } }

    var body: some View {
        ZStack {
            paper.ignoresSafeArea()
            switch reader.state {
            case .opening: ProgressView().accessibilityLabel(Text("Opening the book"))
            case .stopped(let words):
                VStack(spacing: Space.l) {
                    Text(words).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                    Button { Task { await reader.open() } } label: { Text("Try again") }.buttonStyle(MainButton()).accessibilityIdentifier("again")
                }
                .frame(maxWidth: 360).padding(Space.page)
            case .locked(let wasWrong): PasswordPart(wasWrong: wasWrong) { p in await reader.unlock(p) }
            case .ready: if let store = reader.store { pages(store); if isWatermarked { OwnMark().ignoresSafeArea() } }
            }
            bars
        }
        .statusBarHidden(isBare).persistentSystemOverlays(isBare ? .hidden : .automatic)
        .sheet(item: $panel) { p in
            Group { switch p { case .list: ReaderLists(reader: reader, tone: tone, get: { panel = nil; shop = true }); case .search: ReaderSearch(reader: reader, get: { panel = nil; shop = true }); case .explain: if let f = reader.book.own { ExplainSheet(file: f, page: reader.page) } } }
                .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).tint(.brand).follows(dark: tone == .dark)
        }
        .sheet(item: $doing) { d in
            if let f = reader.book.own { MarkSheet(work: d.work, reader: reader, file: f, picked: d.picked).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).follows(dark: tone == .dark) }
        }
        .onChange(of: shop) { if shop { model.getIt(reader.book.id, or: reader.book.ebook?.comesWith); dismiss() } }
        .alert(Text("Go to page"), isPresented: $asksForPage) {
            TextField(text: $typed) { Text(reader.page, format: .number) }.keyboardType(.numberPad)
            Button("Go") { let n = typed.compactMap(\.wholeNumberValue).reduce(0) { min($0 * 10 + $1, 99_999) }; if n > 0 { reader.jump(to: n) } }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: phase) { if phase != .active { reader.close() } }
        .onDisappear { reader.close() }
        .countsReading(reader.book, isReady: isReady, place: reader.cell)
        .sensoryFeedback(.selection, trigger: reader.bookmarks)
        .follows(dark: tone == .dark)
    }

    // MARK: Pages

    /// A page the scroll view reports by itself while it is laid out (opened, turned, another view) is not the student's.
    private final class Settling {
        var layout = "", until = Date.distantPast, isTouched = false
        func laidOut(_ now: String) { if now != layout { layout = now; until = .now + 0.8 } }
    }
    private func cell(_ layout: String) -> Binding<Int?> {
        Binding { reader.cell } set: { new in
            settling.laidOut(layout)
            guard let new, new != reader.cell, settling.isTouched || Date.now > settling.until else { return }
            reader.arrived(at: new); if !isBare, drag == nil { withAnimation(Motion.quick) { isBare = true } }
        }
    }
    private func tapped(_ x: CGFloat) {
        guard x < 0.2 || x > 0.8 else { withAnimation(Motion.quick) { isBare.toggle() }; return }
        withAnimation(still ? nil : Motion.quick) { reader.turn(x < 0.2 ? -1 : 1); isBare = true }
    }

    private func pages(_ store: PageStore) -> some View {
        GeometryReader { box in
            let isFlat = box.size.width > box.size.height && box.size.height < 500, isRunning = (runs || isFlat) && !reader.isMarking, layout = [box.size.width, box.size.height, isRunning ? 1 : 0].description // marking needs a page by itself
            Group {
                if isRunning { // one page under the other, as wide as the screen
                    let wide = min(box.size.width, 900)
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(1...max(1, reader.cells), id: \.self) { n in
                                if n > reader.count { EndOfPreview(reader: reader) { shop = true }.frame(width: wide).padding(.vertical, Space.xxl) }
                                else { PagePicture(store: store, page: n, shape: reader.shape, width: wide, tone: tone, paint: reader.paint(on: n)).overlay(alignment: .bottom) { Color.track.frame(height: 1) }.onTapGesture { withAnimation(Motion.quick) { isBare.toggle() } } }
                            }
                        }
                        .scrollTargetLayout().frame(maxWidth: .infinity).padding(.vertical, isFlat ? 0 : 100)
                    }
                    .scrollPosition(id: cell(layout), anchor: .center).modifier(Paced(page: "Reader, continuous"))
                } else {
                    ScrollView(.horizontal) {
                        LazyHStack(spacing: 0) {
                            ForEach(1...max(1, reader.cells), id: \.self) { n in
                                Group {
                                    if n > reader.count { EndOfPreview(reader: reader) { shop = true }.padding(Space.page) }
                                    else { OnePage(store: store, page: n, shape: reader.shape, room: box.size, tone: tone, tapped: tapped, reader: reader) }
                                }
                                .frame(width: box.size.width, height: box.size.height)
                            }
                        }
                        .scrollTargetLayout()
                    }
                    .scrollTargetBehavior(.paging).scrollDisabled(reader.isMarking).scrollPosition(id: cell(layout)).modifier(Paced(page: "Reader"))
                }
            }
            .scrollIndicators(.hidden)
            .onScrollPhaseChange { _, now in settling.isTouched = now.isScrolling && now != .animating }
            .onChange(of: layout, initial: true) { settling.laidOut(layout) }
        }
        .ignoresSafeArea()
        .environment(\.layoutDirection, .leftToRight) // a book's pages do not turn round with the app's language
        .accessibilityIdentifier("pages")
    }

    // MARK: Bars

    private var bars: some View {
        VStack(spacing: Space.s) {
            HStack(spacing: Space.s) {
                Button { dismiss() } label: { Image(systemName: "chevron.backward").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                    .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Close")).accessibilityIdentifier("close-book")
                VStack(alignment: .leading, spacing: 0) {
                    Text(reader.book.title).type(.headline).lineLimit(1)
                    if isReady { Group { if reader.isPreview { Text("Preview") } else if let c = reader.chapter { Text(verbatim: c.title) } }.type(.caption).foregroundStyle(Color.muted).lineLimit(1) }
                }
                .padding(.horizontal, Space.l).frame(minHeight: Size.tap).glassEffect(.regular, in: .capsule) // text may run under it
                .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
                if isReady {
                    HStack(spacing: 0) {
                        if reader.book.own?.hasText == true { icon("sparkles", "Explain simply", "explain") { panel = .explain } }
                        if let e = keepable {
                            icon(model.kept.books[e.id] != nil ? "checkmark.circle.fill" : "arrow.down.circle", model.kept.books[e.id] != nil ? "Also opens without internet" : "Save for reading without internet", "keep-here") { withAnimation(Motion.quick) { tellsKeep = true }; if model.kept.books[e.id] == nil { model.keep(e) } }
                                .foregroundStyle(model.kept.books[e.id] != nil ? Color.right : Color.brand)
                        }
                        icon("magnifyingglass", "Search in this book", "find") { panel = .search }
                        icon("circle.lefthalf.filled", "Page colours", "look") { showsLook = true }.popover(isPresented: $showsLook) { lookPanel.follows(dark: tone == .dark) }
                        if reader.book.paper == nil { icon(reader.isMarked ? "bookmark.fill" : "bookmark", reader.isMarked ? "Remove bookmark" : "Bookmark this page", "mark") { reader.mark(reader.page) }
                            .foregroundStyle(reader.isMarked ? Color.brand : Color.ink).disabled(reader.cell > reader.count) }
                    }
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
            }
            ReaderClock()
            if tellsKeep, let e = keepable {
                KeepWord(ebook: e).task(id: model.kept.books[e.id] != nil) { if model.kept.books[e.id] != nil { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(Motion.quick) { tellsKeep = false } } } }
            }
            if let f = reader.found { // the picture of a page has no words to mark, so the words found stand here
                Text(f.snippet.marked)
                    .type(.detail).lineLimit(3).padding(.horizontal, Space.l).padding(.vertical, Space.s).glassEffect(.regular, in: .rect(cornerRadius: 20)).accessibilityIdentifier("found")
            }
            Spacer()
            if isReady { if reader.isMarking { MarkBar(reader: reader) { w in if let p = reader.picked { doing = Doing(work: w, picked: p) } } } else { bottom } }
        }
        .foregroundStyle(Color.ink).buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, Space.page).padding(.bottom, Space.s)
        .opacity(isAway ? 0 : 1).allowsHitTesting(!isAway).accessibilityHidden(isAway)
        .overlay(alignment: .bottom) { if isBare, isReady, reader.cell <= reader.count { Text(reader.page, format: .number).type(.caption, digits: true).foregroundStyle(Color.muted).padding(.bottom, Space.xs).accessibilityHidden(true) } }
    }

    /// The book, where it may be kept for reading without internet. The server's newest word counts.
    private var keepable: Ebook? { (reader.ebook ?? reader.book.ebook).flatMap { $0.mayKeep && $0.access == .full && !$0.isAnimated ? $0 : nil } }
    /// Only where the server says so, and never on a sample.
    private var isWatermarked: Bool { reader.ebook?.watermark == true && !reader.isPreview }
    /// The bars are out of the way; not while marking, whose tools stand there.
    private var isAway: Bool { isBare && isReady && !reader.isMarking }

    private func icon(_ symbol: String, _ name: LocalizedStringResource, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.body.weight(.medium)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text(name)).accessibilityIdentifier(id)
    }

    private var bottom: some View {
        VStack(spacing: Space.s) {
            if let d = drag, let store = reader.store {
                let p = Int(d.rounded())
                VStack(spacing: Space.xs) {
                    PagePicture(store: store, page: p, shape: reader.shape, width: 116, tone: tone, wait: 120).clipShape(.rect(cornerRadius: 8))
                    Text("Page \(p)").type(.caption, digits: true)
                }
                .padding(Space.s).glassEffect(.regular, in: .rect(cornerRadius: 16)).transition(.opacity)
            } else if let b = reader.back {
                Button { reader.goBack() } label: { Text("Back to page \(b)").type(.detail, digits: true).padding(.horizontal, Space.l).frame(minHeight: Size.tap).contentShape(.capsule) }
                    .glassEffect(.regular.interactive(), in: .capsule).accessibilityIdentifier("back-to-page")
            }
            HStack(spacing: Space.xs) {
                icon("list.bullet", "Contents, pages and bookmarks", "list") { panel = .list }
                if reader.count > 1 {
                    Slider(value: Binding { drag ?? Double(reader.page) } set: { drag = $0 }, in: 1...Double(reader.count)) { on in
                        if !on, let d = drag { drag = nil; let p = Int(d.rounded()); if p != reader.page { reader.jump(to: p) } }
                    }
                    .accessibilityLabel(Text("Go to page")).accessibilityValue(Text("Page \(reader.page) of \(reader.count)"))
                    .accessibilityAdjustableAction { reader.turn($0 == .increment ? 1 : -1) }
                } else { Spacer() }
                if reader.canMark { icon("highlighter", "Mark words", "pen") { withAnimation(Motion.quick) { reader.marking(true) } }.disabled(reader.cell > reader.count) }
                Button { typed = ""; asksForPage = true } label: {
                    Text("\(drag.map { Int($0.rounded()) } ?? reader.page) / \(reader.count)").type(.detail, digits: true).padding(.horizontal, Space.s).frame(minWidth: 68, minHeight: Size.tap).contentShape(.rect)
                }
                .accessibilityLabel(Text("Go to page")).accessibilityValue(Text("Page \(reader.page) of \(reader.count)")).accessibilityIdentifier("page-number")
            }
            .environment(\.layoutDirection, .leftToRight)
            .padding(.horizontal, Space.s).frame(minHeight: 56).glassEffect(.regular, in: .capsule).frame(maxWidth: 640)
        }
    }

    private var lookPanel: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Page colours").type(.headline).foregroundStyle(Color.ink)
            HStack(spacing: Space.s) {
                ForEach(PageLook.allCases, id: \.self) { l in
                    Button { look = l } label: {
                        VStack(spacing: Space.xs) {
                            swatch(l).frame(height: 52).clipShape(.rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(l == look ? Color.brand : Color.track, lineWidth: l == look ? 3 : 1) }
                            Text(l.name).type(.caption).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.8)
                        }
                        .frame(maxWidth: .infinity, alignment: .top).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityAddTraits(l == look ? .isSelected : []).accessibilityIdentifier("look-\(l.rawValue)")
                }
            }
            Text("Page view").type(.headline).foregroundStyle(Color.ink)
            Picker(selection: $runs) { Text("Single page").tag(false); Text("Continuous").tag(true) } label: { Text("Page view") }.pickerStyle(.segmented)
        }
        .padding(Space.l).frame(width: 330).presentationCompactAdaptation(.popover).tint(.brand)
    }
    private func swatch(_ l: PageLook) -> some View {
        func of(_ t: BookPages.Tone) -> Color { Color(uiColor: UIColor(hex: t.paper)) }
        return ZStack { switch l { case .auto: LinearGradient(stops: [.init(color: of(.light), location: 0.5), .init(color: of(.dark), location: 0.5)], startPoint: .topLeading, endPoint: .bottomTrailing); case .light: of(.light); case .sepia: of(.sepia); case .dark: of(.dark) } }
    }
}

/// For a file that has a password. It is not kept.
struct PasswordPart: View {
    let wasWrong: Bool, open: (String) async -> Void
    @State private var typed = ""
    @FocusState private var types: Bool
    var body: some View {
        VStack(spacing: Space.l) {
            Image(systemName: "lock.fill").font(.title).foregroundStyle(Color.muted).accessibilityHidden(true)
            Text("This file has a password").type(.heading).foregroundStyle(Color.ink)
            SecureField(text: $typed) { Text("Password of the file") }.type(.body).foregroundStyle(Color.ink).textContentType(.oneTimeCode).focused($types).submitLabel(.go).onSubmit { go() }
                .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("file-password")
            if wasWrong { Text("This password does not open it.").type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("password-wrong") }
            Button(action: go) { Text("Open") }.buttonStyle(MainButton()).disabled(typed.isEmpty).accessibilityIdentifier("password-open")
            Text("The app does not keep the password.").type(.detail).foregroundStyle(Color.muted)
        }
        .multilineTextAlignment(.center).frame(maxWidth: 360).padding(Space.page).onAppear { types = true }
    }
    private func go() { let p = typed; guard !p.isEmpty else { return }; typed = ""; Task { await open(p) } }
}

/// A page by itself on the screen, with the ones beside it made ready.
private struct OnePage: View {
    let store: PageStore, page: Int, shape: CGFloat, room: CGSize, tone: BookPages.Tone, tapped: (CGFloat) -> Void
    var reader: ReaderModel?
    @Environment(\.displayScale) private var scale
    var body: some View {
        let width = Int(min(room.width, room.height / shape) * scale)
        PageLoader(store: store, page: page, width: width, tone: tone) { image in
            PageZoom(image: image, shape: shape, tapped: tapped, sharp: { w, part in await store.part(page, w, part, tone) }, paint: reader?.paint(on: page) ?? [], marking: marking)
                .accessibilityElement().accessibilityLabel(Text("Page \(page)")).accessibilityAddTraits(.isImage)
        }
    }
    private var marking: PageMarking? {
        guard let reader, reader.canMark else { return nil }
        return PageMarking(isOn: reader.isMarking, dragged: { reader.drag(on: page, from: $0, to: $1) }, touched: { reader.touched($0, on: page) })
    }
}

private struct PagePicture: View {
    let store: PageStore, page: Int, shape: CGFloat, width: CGFloat, tone: BookPages.Tone
    var wait = 0
    var paint: [PagePaint] = []
    @Environment(\.displayScale) private var scale
    var body: some View {
        PageLoader(store: store, page: page, width: Int(width * scale), tone: tone, wait: wait) { image in
            Color(uiColor: UIColor(hex: tone.paper)).overlay { if let image { Image(uiImage: image).resizable().scaledToFit().overlay { marks } } }.contentShape(.rect)
                .accessibilityElement().accessibilityLabel(Text("Page \(page)")).accessibilityAddTraits(.isImage)
        }
        .frame(width: width, height: width * shape)
    }
    @ViewBuilder private var marks: some View {
        if !paint.isEmpty {
            Canvas { c, size in
                for p in paint { c.fill(Path(CGRect(x: p.place.minX * size.width, y: p.place.minY * size.height, width: p.place.width * size.width, height: p.place.height * size.height)), with: .color(Color(uiColor: p.colour))) }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Asks for a page's picture and says so when it does not come. The old picture stays while a new colour is drawn.
private struct PageLoader<Page: View>: View {
    struct Want: Equatable { let page: Int, width: Int, tone: BookPages.Tone, go: Int }
    let store: PageStore, page: Int, width: Int, tone: BookPages.Tone
    /// Milliseconds before asking, for pages that fly past under a finger.
    var wait = 0
    @ViewBuilder let content: (UIImage?) -> Page
    @State private var image: UIImage?
    @State private var shown = 0
    @State private var trouble: LocalizedStringResource?
    @State private var waits = false
    @State private var go = 0
    var body: some View {
        let now = store.ready(page, width, tone) ?? (shown == page ? image : nil)
        content(now)
            .overlay {
                if now == nil, let trouble {
                    VStack(spacing: Space.m) {
                        Text(trouble).type(.detail).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                        Button { go += 1 } label: { Text("Try again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                    }
                    .padding(Space.l)
                } else if now == nil, waits { ProgressView() }
            }
            .task(id: Want(page: page, width: width, tone: tone, go: go)) {
                guard width > 0 else { return }
                trouble = nil; waits = false
                if wait > 0, store.ready(page, width, tone) == nil { try? await Task.sleep(for: .milliseconds(wait)); if Task.isCancelled { return } }
                let slow = Task { try? await Task.sleep(for: .milliseconds(350)); if !Task.isCancelled { waits = true } }
                defer { slow.cancel() }
                do { let i = try await store.picture(page, width, tone); if !Task.isCancelled { image = i; shown = page } }
                catch is CancellationError {} catch { trouble = ReaderModel.words(error) }
            }
    }
}

private struct EndOfPreview: View {
    let reader: ReaderModel, get: () -> Void
    var body: some View {
        VStack(spacing: Space.m) {
            BookCover(book: reader.book, width: 96)
            Text("This is the end of the preview").type(.heading).foregroundStyle(Color.ink)
            Text("You have seen the first \(reader.count) pages. The whole book has \(reader.whole) pages.").type(.body).foregroundStyle(Color.muted)
            Button(action: get) { Text("Get it") }.buttonStyle(MainButton())
        }
        .multilineTextAlignment(.center).padding(Space.xl).background(Color.card, in: .rect(cornerRadius: Size.panel)).frame(maxWidth: 400).accessibilityIdentifier("preview-end")
    }
}

// MARK: Contents, pages and bookmarks

private struct ReaderLists: View {
    enum Part: String, CaseIterable { case contents, pages, marks, lights
        var name: LocalizedStringResource { switch self { case .contents: "Contents"; case .pages: "Pages"; case .marks: "Bookmarks"; case .lights: "Highlights" } }
    }
    let reader: ReaderModel, tone: BookPages.Tone, get: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var part = Part.contents
    @State private var before: [Int]?

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Above the list, not over it: on iOS 27 a tap on it also reached the page lying under it.
                Picker(selection: $part) { ForEach(Part.allCases.filter { $0 != .lights || reader.canMark }, id: \.self) { Text($0.name).tag($0) } } label: { Text("Contents, pages and bookmarks") }
                    .pickerStyle(.segmented).padding(.horizontal, Space.page).padding(.vertical, Space.s)
                Group {
                    switch part {
                    case .contents: ContentsList(entries: reader.contents, page: reader.page, isShut: { $0 > reader.count }, go: go, get: get)
                    case .pages: thumbs
                    case .marks: marks
                    case .lights: MarksList(reader: reader) { m in if let p = m.page { go(p) } }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(Color.paper)
            .navigationTitle(Text(reader.book.title)).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .onAppear { before = reader.bookmarks }
    }
    private func go(_ p: Int) { reader.jump(to: p); dismiss() }

    private var thumbs: some View {
        ScrollViewReader { scroll in
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: Space.m)], spacing: Space.l) {
                    ForEach(1...max(1, reader.count), id: \.self) { n in
                        Button { go(n) } label: {
                            VStack(spacing: Space.xs) {
                                if let store = reader.store {
                                    PagePicture(store: store, page: n, shape: reader.shape, width: 96, tone: tone, wait: 80).clipShape(.rect(cornerRadius: 8))
                                        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(n == reader.page ? Color.brand : Color.track, lineWidth: n == reader.page ? 3 : 1) }
                                        .overlay(alignment: .topTrailing) { if reader.bookmarks.contains(n) { Image(systemName: "bookmark.fill").foregroundStyle(Color.brand).padding(.trailing, Space.s) } }
                                }
                                Text(n, format: .number).type(.caption, digits: true).foregroundStyle(Color.ink)
                            }
                        }
                        .buttonStyle(PressStyle()).id(n)
                    }
                }
                .padding(Space.page)
            }
            .onAppear { scroll.scrollTo(reader.page, anchor: .center) }
        }
    }
    /// One taken away stays in its row until the list is closed: a slip is put right with the same button.
    @ViewBuilder private var marks: some View {
        let all = Set(before ?? []).union(reader.bookmarks).sorted()
        if all.isEmpty {
            Text("No bookmarks yet. Tap the bookmark at the top to keep a page.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            List(all, id: \.self) { n in
                let isOn = reader.bookmarks.contains(n)
                HStack(spacing: Space.m) {
                    Button { go(n) } label: {
                        HStack(spacing: Space.m) {
                            if let store = reader.store { PagePicture(store: store, page: n, shape: reader.shape, width: 38, tone: tone).clipShape(.rect(cornerRadius: 4)) }
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Page \(n)").type(.headline, digits: true).foregroundStyle(Color.ink)
                                if let c = reader.contents.last(where: { $0.page <= n }) { Text(verbatim: c.title).type(.detail).foregroundStyle(Color.muted).lineLimit(1) }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .contentShape(.rect)
                    }
                    Button { reader.mark(n) } label: { Image(systemName: isOn ? "bookmark.fill" : "bookmark").foregroundStyle(isOn ? Color.brand : Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .accessibilityLabel(isOn ? Text("Remove bookmark") : Text("Bookmark this page"))
                }
                .buttonStyle(.plain).opacity(isOn ? 1 : 0.6).listRowBackground(Color.card)
            }
            .scrollContentBackground(.hidden)
        }
    }
}

/// A book's contents. What is not open to the student yet has a lock and leads to the shop.
struct ContentsList: View {
    let entries: [BookPages.Entry], page: Int, isShut: (Int) -> Bool, go: (Int) -> Void, get: () -> Void
    private var here: Int? { entries.lastIndex { $0.page <= page } }
    var body: some View {
        if entries.isEmpty {
            Text("This book has no contents list. Pages shows every page.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollViewReader { scroll in
                List {
                    ForEach(entries.indices, id: \.self) { i in
                        let c = entries[i], isShut = isShut(c.page)
                        Button { if isShut { get() } else { go(c.page) } } label: {
                            HStack(spacing: Space.m) {
                                Text(verbatim: c.title).type(c.depth == 0 ? .headline : .body).foregroundStyle(Color.ink).padding(.leading, CGFloat(min(c.depth, 3)) * Space.l).frame(maxWidth: .infinity, alignment: .leading)
                                if isShut { Image(systemName: "lock.fill").foregroundStyle(Color.muted).accessibilityLabel(Text("Locked")) } else { Text(c.page, format: .number).type(.detail, digits: true).foregroundStyle(Color.muted) }
                            }
                            .frame(minHeight: Size.tap).contentShape(.rect)
                        }
                        .listRowBackground(i == here ? Color.brand.opacity(0.14) : Color.card).accessibilityAddTraits(i == here ? .isSelected : []).id(i)
                    }
                }
                .scrollContentBackground(.hidden)
                .onAppear { if let here { scroll.scrollTo(here, anchor: .center) } }
            }
        }
    }
}

// MARK: Search

extension Snippet {
    var marked: AttributedString {
        var m = AttributedString(match); m.foregroundColor = .brand; m.underlineStyle = .single
        return AttributedString(before) + m + AttributedString(after)
    }
}

private struct ReaderSearch: View {
    let reader: ReaderModel, get: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var isTyping = true
    var body: some View {
        NavigationStack {
            Group {
                if reader.isPreview {
                    VStack(spacing: Space.m) {
                        Image(systemName: "lock.fill").font(.title).foregroundStyle(Color.muted).accessibilityHidden(true)
                        Text("Get this book to search inside it").type(.heading).foregroundStyle(Color.ink)
                        Button(action: get) { Text("Get it") }.buttonStyle(MainButton())
                    }
                    .multilineTextAlignment(.center).padding(Space.xl)
                } else if !reader.isSearchable { say(reader.book.own?.isScan == true ? "These pages are pictures. In My files, open the menu of this file and choose Make searchable." : "This book cannot be searched.") } else { results.searchable(text: $text, isPresented: $isTyping, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search words in this book")) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
            .navigationTitle(Text("Search in this book")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .onAppear { text = reader.hits.words } // the last search is still there
        .task(id: text) { await reader.search(text) }
    }
    private func say(_ words: LocalizedStringResource) -> some View { Text(words).type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(Space.xl) }

    @ViewBuilder private var results: some View {
        let h = reader.hits
        if text.trimmingCharacters(in: .whitespaces).count < 2 { say("Type at least 2 characters.") }
        else if let t = h.trouble { TroubleText(trouble: t).padding(Space.xl) }
        else if h.isAsking, h.list.isEmpty { ProgressView() }
        else if h.list.isEmpty { ContentUnavailableView.search(text: h.words) }
        else {
            List {
                Section {
                    ForEach(h.list) { hit in
                        Button { reader.jump(to: hit.page, found: hit.snippet); dismiss() } label: {
                            VStack(alignment: .leading, spacing: 0) {
                                Text("Page \(hit.page)").type(.headline, digits: true).foregroundStyle(Color.ink)
                                Text(hit.snippet.marked).type(.detail).foregroundStyle(Color.muted).lineLimit(3)
                            }
                            .frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect)
                        }
                        .listRowBackground(Color.card)
                    }
                } header: { Text("\(h.total) pages").type(.caption) }
            }
            .scrollContentBackground(.hidden)
        }
    }
}
