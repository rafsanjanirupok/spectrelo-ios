import SpectreloCore
import SwiftUI

/// One open animated book: its slides, the place in it, and what it says of itself. Everything stays in memory and goes with it.
@Observable
final class SlidesModel {
    enum State { case opening, ready, stopped(LocalizedStringResource) }
    /// The chapter on its way: `slow` while the server asks to wait.
    enum Wait: Equatable { case none, loading, slow, stopped(page: Int, last: Bool, words: LocalizedStringResource) }
    enum End { case sample, book }
    static let sizes = 1.0...2.5

    let book: Book
    private(set) var state = State.opening
    private(set) var wait = Wait.none
    private(set) var page = 1
    private(set) var count = 0
    private(set) var back: Int?
    private(set) var contents: [BookPages.Entry] = []
    private(set) var slides: SlideBook?
    private(set) var frame: SlideFrame?
    var end: End?
    /// The letters' size, the sentence under the slide, and the space around it.
    var size = 1.0 { didSet { if size != oldValue { frame?.say(.zoom(size)) } } }
    var line = true { didSet { frame?.say(.line(line)) } }
    var isDark = false { didSet { frame?.say(.dark(isDark)) } }

    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var ebook: Ebook?
    @ObservationIgnored private var shared: SlideFrame.Shared?
    @ObservationIgnored private var kept: [Int: Task<Slides, any Error>] = [:]
    /// The chapter in the frame, and the last turn asked for: an answer that comes too late is let go.
    @ObservationIgnored private var shown: SlideBook.Chapter?
    @ObservationIgnored private var turn = 0
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var watch: Task<Void, Never>?
    @ObservationIgnored private var losses = 0
    @ObservationIgnored private var changes = 0
    @ObservationIgnored private var from: Int?

    init(book: Book, app: AppModel) { self.book = book; self.app = app; ebook = book.ebook }

    /// nil: the server says nothing about it.
    var watermark: Bool? { app.isDemo && UserDefaults.standard.bool(forKey: "mark") ? true : ebook?.watermark }
    var isSample: Bool { ebook?.access == .preview }
    /// How many slides the sample has.
    var open: Int { slides?.chapters.reduce(0) { $0 + $1.open } ?? 0 }
    var chapter: String? { slides?.place(page)?.chapter.title }

    // MARK: Opening

    func begin() async {
        guard case .opening = state, slides == nil else { return }
        await load()
    }
    func again() async { state = .opening; await load() }

    private func load() async {
        do {
            if app.isDemo {
                let b = MadeUpSlides.book(open: isSample ? book.ebook?.previewPages : nil)
                slides = b; page = max(1, book.page); contents = MadeUpSlides.contents.map { .init(title: $0.title, page: $0.page, depth: $0.level) }
            } else if let e = book.ebook {
                let o = try await app.open(e)
                guard o.ebook.access != .locked else { throw APIError.refused(status: 403, nil) }
                guard let s = o.slides, s.count > 0 else { throw BookPages.Trouble.unreadable } // a kind of book this app does not know yet
                ebook = o.ebook; slides = s; page = app.places.start(o.ebook)
                contents = o.chapters.map { .init(title: $0.title, page: $0.page, depth: $0.level ?? 0) }
            }
            guard let slides else { return }
            count = slides.count; page = min(page, count); if !slides.isOpen(page) { page = 1 }
            // In a sample the server's list ends with it: what comes after is named by its chapter, with a lock.
            if !app.isDemo { contents += slides.chapters.filter { $0.open == 0 }.map { .init(title: $0.title, page: $0.first, depth: 0) } }
            if let c = slides.place(page)?.chapter { _ = chapter(c.number) } // on its way while the program is
            shared = try await parts(slides)
            try await put()
        } catch is CancellationError {
        } catch APIError.refused(409, _) where changes < 2 { changes += 1; kept = [:]; await load() // another version since: begin again
        } catch { state = .stopped(ReaderModel.words(error)) }
    }
    private func parts(_ b: SlideBook) async throws -> SlideFrame.Shared {
        let all = try await withThrowingTaskGroup(of: (String, Data).self) { group in
            for p in b.programs + b.styles + b.fonts {
                group.addTask { [self] in (p.name, try await part(p)) }
            }
            var all: [String: Data] = [:]
            for try await (name, data) in group { all[name] = data }
            return all
        }
        func text(_ p: SlideBook.Part) -> String { String(decoding: all[p.name] ?? Data(), as: UTF8.self) }
        return .init(styles: b.styles.map(text), programs: b.programs.map(text), fonts: Dictionary(uniqueKeysWithValues: b.fonts.map { ($0.name, all[$0.name] ?? Data()) }))
    }
    private func part(_ p: SlideBook.Part) async throws -> Data {
        guard !app.isDemo, let ebook else { return MadeUpSlides.part(p.name) }
        return try await app.call { api, token in try await api.part(p, of: ebook, token: token) }
    }

    /// A new frame with the book in it. It says `ready` when a slide can be shown.
    private func put() async throws {
        guard let shared else { return }
        let f = SlideFrame()
        f.heard = { [weak self, weak f] in if let self, self.frame === f { self.heard($0) } }
        f.lost = { [weak self, weak f] in if let self, self.frame === f { self.lost() } }
        frame = f; shown = nil
        watch?.cancel(); watch = Task { [weak self] in
            try? await Task.sleep(for: .seconds(20))
            if !Task.isCancelled, let self, self.shown == nil, case .opening = self.state { self.state = .stopped("This book cannot be shown.") }
        }
        try await f.begin(shared, title: String(localized: book.title))
    }
    /// The system took the frame's memory, mostly while the app was away. The same slide comes back; a book that always does it stops.
    private func lost() {
        losses += 1; shown = nil
        guard losses <= 3 else { state = .stopped("This book cannot be shown."); return }
        state = .opening
        Task { do { try await put() } catch is CancellationError {} catch { state = .stopped(ReaderModel.words(error)) } }
    }

    // MARK: What the book says

    private func heard(_ n: SlideNews) {
        switch n {
        case .ready:
            state = .ready
            frame?.say(.dark(isDark)); if size != 1 { frame?.say(.zoom(size)) }; if !line { frame?.say(.line(false)) }
            go(to: page, all: false)
        case .unsafe: state = .stopped("This book cannot be shown.")
        case .done(let quiz, let best): app.scored(book.id, quiz, best)
        case .slide(let n):
            guard let c = shown, let slides else { return }
            page = c.first + n - 1; if back == page { back = nil }
            if let from, from != page { back = from }
            from = nil
            if let ebook { app.turned(ebook, to: page, of: count) }
            // The next chapter comes while the last slides of this one are read.
            if n >= c.slides - 4, let next = slides.chapters.first(where: { $0.number == c.number + 1 }), next.open > 0 { _ = chapter(next.number) }
        case .edge(let way):
            guard let slides, let c = shown, let i = slides.chapters.firstIndex(of: c) else { return }
            if way > 0, c.open < c.slides { end = .sample } // the sample ends inside this chapter
            else if slides.chapters.indices.contains(i + way) {
                let next = slides.chapters[i + way]; go(to: way > 0 ? next.first : next.first + next.slides - 1, last: way < 0, all: way < 0)
            } else if way > 0 { end = .book }
        }
    }

    // MARK: Turning

    func step(_ by: Int) {
        if end != nil { if by < 0 { end = nil }; return }
        frame?.say(.step(by))
    }
    /// Far away, with a way back.
    func jump(to p: Int) {
        let p = max(1, min(p, count)); guard p != page else { return }
        if slides?.isOpen(p) == true { from = page }
        go(to: p)
    }
    func goBack() { if let b = back { back = nil; go(to: b) } }
    func tryAgain() { if case .stopped(let p, let last, _) = wait { go(to: p, last: last, all: true) } }

    private func go(to p: Int, last: Bool = false, all: Bool = true) {
        guard let slides, let at = slides.place(p) else { return }
        guard at.isOpen || last && at.chapter.open > 0 else { end = .sample; return }
        end = nil
        turn += 1; let mine = turn
        if at.chapter == shown, !last { wait = .none; frame?.say(.go(at.slide)); return }
        wait = .loading; going?.cancel()
        going = Task {
            do {
                let c = try await chapter(at.chapter.number).value
                guard mine == turn, let frame else { return }
                shown = at.chapter
                for n in kept.keys where abs(n - at.chapter.number) > 2 { kept[n] = nil } // a chapter can be 10 MB
                try await frame.show(c, at: last ? nil : at.slide, all: all, scores: app.scores[book.id])
                if mine == turn { wait = .none }
            } catch is CancellationError {
            } catch {
                guard mine == turn else { return }
                if case APIError.refused(409, _) = error, changes < 2 { changes += 1; kept = [:]; self.slides = nil; page = p; state = .opening; await load(); return }
                wait = .stopped(page: p, last: last, words: ReaderModel.words(error))
            }
        }
    }

    /// A chapter, fetched once. The server opens only so many a minute: over that it says how long to wait, and the book waits.
    private func chapter(_ n: Int) -> Task<Slides, any Error> {
        if let t = kept[n] { return t }
        let t = Task { [weak self] () throws -> Slides in
            for go in 0... {
                guard let self else { throw CancellationError() }
                do { return try await self.fetch(n) }
                catch APIError.refused(429, let p) where go < 3 {
                    if self.wait == .loading { self.wait = .slow }
                    try await Task.sleep(for: .seconds(max(1, min(p?.retryAfter ?? 20, 60))))
                }
                catch APIError.offline where go < 1 { try await Task.sleep(for: .seconds(1)) }
            }
            throw CancellationError()
        }
        kept[n] = t
        Task { [weak self] in if case .failure = await t.result { self?.kept[n] = nil } } // asked for again next time
        return t
    }
    private func fetch(_ n: Int) async throws -> Slides {
        guard !app.isDemo, let ebook else { return MadeUpSlides.chapter(n, open: isSample ? book.ebook?.previewPages : nil) }
        return try await app.call { api, token in try await api.slides(of: ebook, chapter: n, token: token) }
    }

    func close() { if let ebook { app.sendPlace(ebook, after: .zero) } }
}
