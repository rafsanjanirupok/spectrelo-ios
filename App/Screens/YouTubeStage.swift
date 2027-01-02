import SpectreloCore
import SwiftUI

/// The film's web view, in the place that holds it now: the page, or the whole screen.
private struct FilmWindow: UIViewRepresentable {
    let film: YouTubeFilm, holds: Bool
    func makeUIView(context: Context) -> UIView { let v = UIView(); v.backgroundColor = .black; v.isUserInteractionEnabled = false; v.clipsToBounds = true; return v }
    func updateUIView(_ v: UIView, context: Context) {
        guard holds, film.web.superview !== v else { return }
        film.web.frame = v.bounds; film.web.autoresizingMask = [.flexibleWidth, .flexibleHeight]; v.addSubview(film.web)
    }
}

/// A YouTube lesson with our controls, on the page and over the whole screen.
struct YouTubeStage<Card: View>: View {
    @Bindable var film: YouTubeFilm
    let picture: UIImage?
    var mark: FilmMark?
    /// The next lesson, at the end.
    @ViewBuilder let card: Card
    @Environment(\.scenePhase) private var phase
    var body: some View {
        FilmFace(film: film, picture: picture, isWhole: false, mark: mark) { card }
            .fullScreenCover(isPresented: $film.isFull) {
                ZStack { Color.black.ignoresSafeArea(); FilmFace(film: film, picture: picture, isWhole: true, mark: mark) { card } }
                    .statusBarHidden().persistentSystemOverlays(.hidden).task { try? await Task.sleep(for: .milliseconds(450)); if film.isFull { Turning.film(true) } }.onDisappear { Turning.film(false) }
            }
            .onChange(of: phase) { if phase == .background { film.pause() } }
            .onChange(of: film.isOver) { if film.isOver, film.isFull { film.isFull = false } } // what comes next is chosen on the page
    }
}

/// The picture, our cover and our controls. Always from left to right, as the film itself.
private struct FilmFace<Card: View>: View {
    let film: YouTubeFilm, picture: UIImage?, isWhole: Bool, mark: FilmMark?
    @ViewBuilder let card: Card
    @State private var shows = true
    @State private var touched = 0
    @State private var drag: Double?
    @State private var skipped: (side: Int, count: Int) = (0, 0)
    @State private var note: Text?
    private static var speeds: [Double] { [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2] }
    private var isUp: Bool { shows || !film.isPlaying || drag != nil || UIAccessibility.isVoiceOverRunning }

    var body: some View {
        ZStack {
            Color.black
            FilmWindow(film: film, holds: isWhole == film.isFull).accessibilityHidden(true)
            if !film.isSeen { cover.transition(.opacity) }
            mark
            touch
            ripple
            if film.isWaiting, !film.hasFailed { ProgressView().controlSize(.large).tint(.white).accessibilityLabel(Text("Loading")) }
            else if !film.isPlaying { big }
            VStack(spacing: 0) {
                if let note { note.type(.detail, digits: true).padding(.horizontal, Space.m).padding(.vertical, Space.xs).background(.black.opacity(0.7), in: .capsule).padding(.top, Space.m).transition(.opacity) }
                Spacer(minLength: 0)
                controls.opacity(isUp ? 1 : 0).allowsHitTesting(isUp).accessibilityHidden(!isUp)
            }
            if film.hasFailed { failed }
            if film.isOver { card }
        }
        .foregroundStyle(.white).aspectRatio(16 / 9, contentMode: .fit).clipped()
        .animation(.easeOut(duration: 0.25), value: isUp).animation(.easeOut(duration: 0.2), value: film.isSeen)
        .environment(\.layoutDirection, .leftToRight).dynamicTypeSize(...DynamicTypeSize.xLarge)
        .accessibilityElement(children: .contain).accessibilityLabel(Text("Video: \(film.title)")).accessibilityIdentifier("youtube")
        // Three seconds without a touch and the controls step aside, while it plays.
        .task(id: [touched, film.isPlaying ? 1 : 0]) { shows = true; try? await Task.sleep(for: .seconds(3)); if !Task.isCancelled, film.isPlaying { shows = false } }
        .onChange(of: film.resumed, initial: true) { if let s = film.resumed { film.saidResumed(); say(Text("Resumed at \(Text(clock: Int(s)))")) } }
    }
    private func say(_ t: Text) { withAnimation { note = t }; Task { try? await Task.sleep(for: .seconds(2.5)); withAnimation { note = nil } } }

    @ViewBuilder private var cover: some View {
        if let picture { Color.black.overlay { Image(uiImage: picture).resizable().scaledToFill() }.clipped().accessibilityHidden(true) } else { Color.black }
    }

    // MARK: Touch

    /// One touch brings the controls, or plays and pauses when they stand there; two on a side go ten seconds back or on.
    private var touch: some View {
        GeometryReader { box in
            Color.clear.contentShape(.rect)
                .gesture(SpatialTapGesture(count: 2).onEnded { g in
                    let side = g.location.x < box.size.width / 3 ? -1 : g.location.x > box.size.width * 2 / 3 ? 1 : 0
                    if side == 0 { film.press() } else { skip(side); withAnimation(.easeOut(duration: 0.15)) { skipped = (side, skipped.count + 1) } }
                }.exclusively(before: TapGesture().onEnded { if isUp { film.press() }; touched += 1 }))
        }
        .accessibilityHidden(true)
    }
    @ViewBuilder private var ripple: some View {
        if skipped.side != 0 {
            HStack { if skipped.side > 0 { Spacer() }; Image(systemName: skipped.side < 0 ? "gobackward.10" : "goforward.10").font(.title.weight(.semibold)).padding(Space.xl).background(.black.opacity(0.4), in: .circle).padding(.horizontal, Space.l); if skipped.side < 0 { Spacer() } }
                .transition(.opacity).allowsHitTesting(false).accessibilityHidden(true)
                .task(id: skipped.count) { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { withAnimation { skipped.side = 0 } } }
        }
    }
    private func skip(_ side: Int) { film.jump(to: film.time + Double(side) * 10); touched += 1 }

    private var big: some View {
        Button { film.play(); touched += 1 } label: {
            Image(systemName: film.isOver ? "arrow.counterclockwise" : "play.fill").font(.title.weight(.semibold)).foregroundStyle(Color.onBrand).frame(width: 72, height: 72).background(Color.brand, in: .circle).contentShape(.circle)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(film.isOver ? Text("Play again") : Text("Play")).accessibilityIdentifier("film-play")
    }
    private var failed: some View {
        VStack(spacing: Space.m) {
            Text("This video could not load. Check your connection and try again.").type(.body).multilineTextAlignment(.center)
            if film.code > 0 { Text(film.code, format: .number).type(.caption, digits: true).foregroundStyle(.white.opacity(0.7)).accessibilityIdentifier("film-code") }
            Button { film.again() } label: { Text("Try again").type(.headline).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(.white.opacity(0.2), in: .capsule) }.buttonStyle(PressStyle())
        }
        .padding(Space.l).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black)
    }

    // MARK: The bar

    private var controls: some View {
        VStack(spacing: 0) {
            line
            HStack(spacing: 0) {
                sign(film.isPlaying ? "pause.fill" : "play.fill", film.isPlaying ? Text("Pause") : Text("Play"), "film-press") { film.press() }
                sign("gobackward.10", Text("Back 10 seconds"), "film-back") { skip(-1) }
                sign("goforward.10", Text("Forward 10 seconds"), "film-on") { skip(1) }
                Text("\(Text(clock: Int(drag ?? film.time))) / \(Text(clock: Int(film.length)))").type(.caption, digits: true).lineLimit(1).padding(.leading, Space.xs).accessibilityIdentifier("film-time")
                Spacer(minLength: 0)
                Menu {
                    Picker(selection: Binding { film.speed } set: { film.run(at: $0); touched += 1 }) { ForEach(Self.speeds, id: \.self) { s in Text(verbatim: s.formatted() + "×").tag(s) } } label: { Text("Playback speed") }
                } label: { Text(verbatim: film.speed.formatted() + "×").type(.headline, digits: true).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }
                    .accessibilityLabel(Text("Playback speed")).accessibilityIdentifier("film-speed")
                sign(film.isFull ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right", film.isFull ? Text("Leave full screen") : Text("Full screen"), "film-full") { film.isFull.toggle() }
            }
        }
        .padding(.horizontal, Space.s).padding(.top, Space.xl)
        .background { LinearGradient(colors: [.clear, .black.opacity(0.45), .black.opacity(0.85)], startPoint: .top, endPoint: .bottom).allowsHitTesting(false) }
    }
    private func sign(_ symbol: String, _ words: Text, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { act(); touched += 1 } label: { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityLabel(words).accessibilityIdentifier(id)
    }
    private var line: some View {
        GeometryReader { box in
            let wide = max(1, box.size.width), part = film.length > 0 ? min(1, max(0, (drag ?? film.time) / film.length)) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25)).frame(height: 4)
                Capsule().fill(.white.opacity(0.4)).frame(width: wide * film.loaded, height: 4)
                Capsule().fill(Color.brand).frame(width: wide * part, height: 4)
                Circle().fill(Color.brand).frame(width: drag == nil ? 14 : 22, height: drag == nil ? 14 : 22).position(x: wide * part, y: box.size.height / 2)
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { g in if film.length > 0 { drag = min(1, max(0, g.location.x / wide)) * film.length } }.onEnded { _ in if let drag { film.jump(to: drag) }; drag = nil; touched += 1 })
            .animation(Motion.quick, value: drag == nil)
        }
        .frame(height: 32)
        .accessibilityElement().accessibilityLabel(Text("Position in the video")).accessibilityValue(Text("\(Text(clock: Int(film.time))) of \(Text(clock: Int(film.length)))")).accessibilityIdentifier("film-line")
        .accessibilityAdjustableAction { d in if d == .increment { skip(1) } else if d == .decrement { skip(-1) } }
    }
}
