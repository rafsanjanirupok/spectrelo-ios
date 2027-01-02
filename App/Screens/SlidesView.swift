import SpectreloCore
import SwiftUI

/// An animated book: the slide has the screen between two bars, or all of it. The slide itself is drawn in `SlideFrame`.
struct SlidesView: View {
    let book: Book, isNight: Bool
    @Environment(AppModel.self) private var model
    @State private var slides: SlidesModel?
    var body: some View {
        ZStack { if let slides { SlidesScreen(slides: slides, isNight: isNight) } else { Color.paper.ignoresSafeArea() } }
            .task {
                if slides == nil { slides = SlidesModel(book: book, app: model) }
                await slides?.begin()
            }
    }
}

private struct SlidesScreen: View {
    @Bindable var slides: SlidesModel
    let isNight: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @Environment(\.isSceneCaptured) private var isWatched
    @AppStorage("slides-dark") private var night: Bool?
    @AppStorage("slides-line") private var line = true
    @State private var isFull = false
    @State private var showsList = false
    @State private var showsLook = false
    @State private var asks = false
    @State private var typed = ""
    @State private var shop = false
    @State private var pinched: Double?

    private var isDark: Bool { night ?? isNight }
    private var isReady: Bool { if case .ready = slides.state { true } else { false } }
    /// The colour around a slide, the same as inside the frame.
    private var ground: Color { Color(uiColor: UIColor(hex: isDark ? 0x101014 : 0xE9E9EF)) }

    var body: some View {
        GeometryReader { box in
            let isFlat = box.size.width > box.size.height && box.size.height < 500
            VStack(spacing: 0) {
                if !isFull || !isReady { top }
                stage
                if !isFull, isReady { bottom }
            }
            .onChange(of: isFlat, initial: true) { withAnimation(Motion.quick) { isFull = isFlat } } // held sideways, the slide gets all the room
        }
        .background { (isReady ? ground : Color.paper).ignoresSafeArea() }
        .statusBarHidden(isFull && isReady).persistentSystemOverlays(isFull ? .hidden : .automatic)
        .sheet(isPresented: $showsList) { list.presentationDetents([.medium, .large]).presentationDragIndicator(.visible).tint(.brand).follows(dark: isDark) }
        .onChange(of: shop) { if shop { model.getIt(slides.book.id, or: slides.book.ebook?.comesWith); dismiss() } }
        .alert(Text("Go to slide"), isPresented: $asks) {
            TextField(text: $typed) { Text(slides.page, format: .number) }.keyboardType(.numberPad)
            Button("Go") { let n = typed.compactMap(\.wholeNumberValue).reduce(0) { min($0 * 10 + $1, 99_999) }; if n > 0 { slides.jump(to: n) } }
            Button("Cancel", role: .cancel) {}
        }
        .onChange(of: isDark, initial: true) { slides.isDark = isDark }
        .onChange(of: line, initial: true) { slides.line = line }
        .onChange(of: phase) { if phase != .active { slides.close() } }
        .onDisappear { slides.close() }
        .follows(dark: isDark)
    }

    // MARK: The slide

    private var stage: some View {
        ZStack {
            if let f = slides.frame {
                FrameView(web: f.web).id(ObjectIdentifier(f)).opacity(isReady ? 1 : 0).accessibilityIdentifier("slide")
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { g in let from = pinched ?? slides.size; pinched = from; slides.size = (min(max(from * g.magnification, SlidesModel.sizes.lowerBound), SlidesModel.sizes.upperBound) * 20).rounded() / 20 }
                        .onEnded { _ in pinched = nil })
            }
            if isReady {
                if slides.watermark == true, !slides.isSample { OwnMark() }
            }
            switch slides.state {
            case .opening: ProgressView().accessibilityLabel(Text("Opening the book"))
            case .stopped(let words): stopped(words) { Task { await slides.again() } }
            case .ready:
                switch slides.wait {
                case .none: EmptyView()
                case .loading: Late { ProgressView().controlSize(.large).padding(Space.l).glassEffect(.regular, in: .circle) }.accessibilityLabel(Text("Opening the chapter"))
                case .slow:
                    HStack(spacing: Space.m) { ProgressView(); Text("Many chapters were opened in a short time. This one opens by itself in less than a minute.").type(.detail).foregroundStyle(Color.ink) }
                        .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).padding(Space.page).frame(maxWidth: 420)
                case .stopped(_, _, let words): stopped(words) { slides.tryAgain() }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
                }
            }
            if let e = slides.end { over(e) }
            // Nobody watches along: a recording or a shared screen shows this in place of the book.
            if isWatched { VStack(spacing: Space.m) { Image(systemName: "eye.slash").font(.title).accessibilityHidden(true); Text("The slides are hidden while the screen is recorded or shared.").type(.body) }.foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).clipped()
        .overlay(alignment: .topTrailing) { if isFull, isReady { icon("arrow.down.right.and.arrow.up.left", "Leave full screen", "leave-full") { withAnimation(Motion.quick) { isFull = false } }.glassEffect(.regular.interactive(), in: .circle).buttonStyle(.plain).foregroundStyle(Color.ink).padding(Space.s) } }
        .overlay(alignment: .bottom) {
            if let b = slides.back, slides.end == nil {
                Button { slides.goBack() } label: { Text("Back to slide \(b)").type(.detail, digits: true).padding(.horizontal, Space.l).frame(minHeight: Size.tap).contentShape(.capsule) }
                    .buttonStyle(.plain).foregroundStyle(Color.ink).glassEffect(.regular.interactive(), in: .capsule).padding(.bottom, Space.s).accessibilityIdentifier("back-to-slide")
            }
        }
    }
    private func stopped(_ words: LocalizedStringResource, _ again: @escaping () -> Void) -> some View {
        VStack(spacing: Space.l) {
            Text(words).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            Button(action: again) { Text("Try again") }.buttonStyle(MainButton()).accessibilityIdentifier("again")
        }
        .frame(maxWidth: 360).padding(Space.page)
    }
    private func over(_ e: SlidesModel.End) -> some View {
        VStack(spacing: Space.m) {
            BookCover(book: slides.book, width: 88)
            Text(e == .sample ? "This is the end of the sample" : "You have reached the end of the book").type(.heading).foregroundStyle(Color.ink)
            (e == .sample ? Text("You have seen the first \(slides.open) slides. The whole book has \(slides.count) slides.") : Text("Open the contents to see any part again.")).type(.body).foregroundStyle(Color.muted)
            if e == .sample { Button { shop = true } label: { Text("Get it") }.buttonStyle(MainButton()) }
            Button { withAnimation(Motion.quick) { slides.end = nil } } label: { Text("Stay here").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("stay")
        }
        .multilineTextAlignment(.center).padding(Space.xl).background(Color.card, in: .rect(cornerRadius: Size.panel)).frame(maxWidth: 400).padding(Space.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(ground.opacity(0.85)).accessibilityElement(children: .contain).accessibilityIdentifier("slides-end")
    }

    // MARK: Bars

    private var top: some View {
        HStack(spacing: Space.s) {
            Button { dismiss() } label: { Image(systemName: "chevron.backward").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Close")).accessibilityIdentifier("close-book")
            VStack(alignment: .leading, spacing: 0) {
                Text(slides.book.title).type(.headline).lineLimit(1)
                if isReady { Group { if slides.isSample { Text("Sample: the first \(slides.open) of \(slides.count) slides") } else if let c = slides.chapter { Text(verbatim: c) } }.type(.caption).foregroundStyle(Color.muted).lineLimit(1) }
            }
            .padding(.horizontal, Space.s).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
            if isReady {
                HStack(spacing: 0) {
                    icon("circle.lefthalf.filled", "How slides look", "look") { showsLook = true }.popover(isPresented: $showsLook) { look.follows(dark: isDark) }
                    icon("arrow.up.left.and.arrow.down.right", "Full screen", "full") { withAnimation(Motion.quick) { isFull = true } }
                }
                .glassEffect(.regular.interactive(), in: .capsule)
            }
        }
        .foregroundStyle(Color.ink).buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, Space.page).padding(.bottom, Space.s)
    }
    private var bottom: some View {
        VStack(spacing: Space.s) {
            if let b = slides.slides { Parts(book: b, page: slides.page) }
            controls
        }
        .frame(maxWidth: 640).padding(.horizontal, Space.page).padding(.vertical, Space.s)
    }
    private var controls: some View {
        HStack(spacing: Space.xs) {
            icon("list.bullet", "Contents", "list") { showsList = true }
            Spacer(minLength: 0)
            // A book's slides do not turn round with the app's language.
            HStack(spacing: Space.xs) {
                icon("chevron.left", "Back", "step-back") { slides.step(-1) }
                Button { typed = ""; asks = true } label: { Text("\(slides.page) / \(slides.count)").type(.detail, digits: true).padding(.horizontal, Space.s).frame(minWidth: 84, minHeight: Size.tap).contentShape(.rect) }
                    .accessibilityLabel(Text("Go to slide")).accessibilityValue(Text("Slide \(slides.page) of \(slides.count)")).accessibilityIdentifier("slide-number")
                icon("chevron.right", "Next", "step-on") { slides.step(1) }.disabled(slides.end != nil)
            }
            .environment(\.layoutDirection, .leftToRight)
            Spacer(minLength: 0)
            icon(line ? "captions.bubble.fill" : "captions.bubble", "Sentence under the slide", "line") { line.toggle() }.accessibilityAddTraits(line ? .isSelected : [])
        }
        .foregroundStyle(Color.ink).buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .padding(.horizontal, Space.s).frame(minHeight: 56).glassEffect(.regular, in: .capsule)
    }
    private func icon(_ symbol: String, _ name: LocalizedStringResource, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: symbol).font(.body.weight(.medium)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text(name)).accessibilityIdentifier(id)
    }
    private var look: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Around the slide").type(.headline).foregroundStyle(Color.ink)
            Picker(selection: Binding { isDark } set: { night = $0 }) { Text("Light").tag(false); Text("Dark").tag(true) } label: { Text("Around the slide") }.pickerStyle(.segmented)
            Text("Text size").type(.headline).foregroundStyle(Color.ink)
            HStack(spacing: Space.m) {
                Image(systemName: "textformat.size.smaller").accessibilityHidden(true)
                Slider(value: $slides.size, in: SlidesModel.sizes, step: 0.25).accessibilityLabel(Text("Text size"))
                Image(systemName: "textformat.size.larger").accessibilityHidden(true)
            }
            .foregroundStyle(Color.muted)
        }
        .padding(Space.l).frame(width: 300).presentationCompactAdaptation(.popover).tint(.brand)
    }
    private var list: some View {
        NavigationStack {
            ContentsList(entries: slides.contents, page: slides.page, isShut: { slides.slides?.isOpen($0) != true }, go: { slides.jump(to: $0); showsList = false }, get: { showsList = false; shop = true })
                .background(Color.paper).navigationTitle(Text(slides.book.title)).navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { showsList = false } } }
        }
    }
}

/// One line for each chapter, as long as the chapter, filled as far as one is.
private struct Parts: View {
    let book: SlideBook, page: Int
    var body: some View {
        GeometryReader { box in
            let gap = Space.xs, room = max(0, box.size.width - gap * CGFloat(book.chapters.count - 1)), one = room / CGFloat(max(1, book.count))
            HStack(spacing: gap) {
                ForEach(book.chapters, id: \.number) { c in
                    Capsule().fill(Color.track).overlay(alignment: .leading) { Capsule().fill(Color.brand).frame(width: one * CGFloat(max(0, min(c.slides, page - c.first + 1)))) }.frame(width: one * CGFloat(c.slides))
                }
            }
        }
        .frame(height: 4).environment(\.layoutDirection, .leftToRight).accessibilityHidden(true)
    }
}

/// Shown only when a wait is long enough to be felt.
struct Late<Content: View>: View {
    @ViewBuilder let content: Content
    @State private var isLate = false
    var body: some View { ZStack { if isLate { content } }.task { try? await Task.sleep(for: .milliseconds(350)); isLate = !Task.isCancelled } }
}

private struct FrameView: UIViewRepresentable {
    let web: UIView
    func makeUIView(context: Context) -> UIView { web }
    func updateUIView(_ v: UIView, context: Context) {}
}

