import SpectreloCore
import SwiftUI

/// The timer that runs on the website or on another device: seen here, and it can be paused or ended here too.
struct ElsewherePart: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var there: FocusElsewhere?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        Group {
            if let t = there, model.study.clock == nil {
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack(spacing: Space.m) {
                        Image(systemName: "laptopcomputer.and.iphone").font(.title3).foregroundStyle(Color.brand).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Your study timer runs on another device").type(.headline).foregroundStyle(Color.ink)
                            if let c = t.course.flatMap({ id in model.day.subjects.first { $0.id == id } }) { Text(verbatim: c.name).type(.detail).foregroundStyle(Color.muted) }
                        }
                        Spacer(minLength: 0)
                        time(t).type(.headline, digits: true).foregroundStyle(Color.ink)
                    }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    HStack(spacing: Space.s) {
                        Button { press(t.isRunning ? .pause : .resume, t) } label: { Text(t.isRunning ? "Pause" : "Go on") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("there-pause")
                        Button { press(.stop, t) } label: { Text("I am done") }.buttonStyle(MainButton()).accessibilityIdentifier("there-stop")
                    }
                    .disabled(isBusy)
                }
                .card().accessibilityElement(children: .contain).accessibilityIdentifier("focus-there")
            }
        }
        .task(id: phase) { if phase == .active { await look() } }
    }
    @ViewBuilder private func time(_ t: FocusElsewhere) -> some View {
        if !t.isRunning { Text(Duration.seconds(t.left ?? t.studied), format: .time(pattern: .minuteSecond)) }
        else if let e = t.end { Text(timerInterval: Date.now...max(e, .now), countsDown: true) } else { Text(timerInterval: t.began...t.began.addingTimeInterval(12 * 3600), countsDown: false) }
    }
    private func look() async {
        guard model.saved != nil, let new = try? await LearningModel.shared.ask({ try await $0.focusElsewhere(token: $1) }) as FocusElsewhere? else { there = nil; return }
        withAnimation(Motion.quick) { there = new }
    }
    private func press(_ p: FocusElsewhere.Press, _ t: FocusElsewhere) {
        isBusy = true; trouble = nil
        Task { do { try await LearningModel.shared.ask { try await $0.press(p, focus: t.id, token: $1) }; await look(); if p == .stop { await model.day.load() } } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// What to read while the timer runs: the student's ebooks and own files.
struct BesidePicker: View {
    let pick: (Book) -> Void
    @Environment(AppModel.self) private var model
    @State private var words = ""
    var body: some View {
        let last = model.openBooks, seen = Set(last.map(\.id))
        let own = (model.files.all ?? []).filter(\.opens).map { Book($0) }, rest = (model.books.filter { $0.ebook?.access != .locked } + own).filter { !seen.contains($0.id) }
        let all = (last + rest).filter { words.isEmpty || title($0).localizedStandardContains(words) }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Read beside the timer").type(.title).foregroundStyle(Color.ink)
                Text("The timer goes on and stays in sight.").type(.detail).foregroundStyle(Color.muted)
                if last.count + rest.count > 6 { FindField(text: $words, name: "Search your books") }
                if all.isEmpty {
                    if model.files.all == nil, model.files.trouble == nil { ProgressView().frame(maxWidth: .infinity, minHeight: Size.row) } else { EmptyCard(symbol: "books.vertical", words: words.isEmpty ? "You have no books or files yet." : "Nothing found") }
                }
                LazyVStack(spacing: 0) {
                    ForEach(all) { b in
                        Button { pick(b) } label: {
                            HStack(spacing: Space.m) {
                                BookCover(book: b, width: 38)
                                Text(b.title).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("beside-\(b.id)")
                        if b.id != all.last?.id { RowLine(inset: 72) }
                    }
                }
                .rows()
            }
            .padding(Space.page)
        }
        .softEdges().background(Color.paper).tint(.brand).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .task { if model.files.all == nil { await model.files.load() } }
    }
    private func title(_ b: Book) -> String { var r = b.title; r.locale = model.language.locale; return String(localized: r) }
}
/// The small clock over a book while the study timer runs.
struct ReaderClock: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let clock = model.study.clock {
            Button { model.study.toggle() } label: {
                HStack(spacing: Space.s) { Image(systemName: clock.isRunning ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)); ClockText(clock: clock).fixedSize() }
                    .type(.detail, digits: true).padding(.horizontal, Space.l).frame(minHeight: Size.tap).contentShape(.capsule)
            }
            .glassEffect(.regular.interactive(), in: .capsule).frame(maxWidth: .infinity, alignment: .trailing).accessibilityLabel(clock.isRunning ? Text("Pause the study timer") : Text("Go on with the study timer")).accessibilityIdentifier("reader-clock")
        }
    }
}
