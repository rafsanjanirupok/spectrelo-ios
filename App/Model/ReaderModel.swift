import SpectreloCore
import SwiftUI

/// One open book: its pages, the place in it, its bookmarks and what is searched.
@Observable
final class ReaderModel {
    enum State { case opening, ready, stopped(LocalizedStringResource), locked(wasWrong: Bool) }
    struct Hits { var words = "", list: [BookHits.Hit] = [], total = 0, isAsking = false, trouble: SignInTrouble? }

    let book: Book
    private(set) var state = State.opening
    private(set) var count = 0
    /// Height for a width of one, the first page's: every page gets that room, so nothing moves when a page arrives.
    private(set) var shape: CGFloat = 1.414
    private(set) var page = 1
    /// The cell on the screen: a page, or the card after the last page of a preview.
    private(set) var cell = 1
    private(set) var back: Int?
    private(set) var bookmarks: [Int] = []
    private(set) var contents: [BookPages.Entry] = []
    private(set) var isSearchable = false
    private(set) var hits = Hits()
    /// What was found on the page one came to from the search.
    private(set) var found: (page: Int, snippet: Snippet)?
    private(set) var store: PageStore?
    /// Words and pieces of pages marked in a file of the student's own.
    private(set) var lights: [FileMark] = []
    /// A finger on the page marks now, and does not turn it.
    private(set) var isMarking = false
    /// A piece of the page instead of its words: a picture, a formula, a scan.
    var byArea = false
    private(set) var picked: PickedWords?
    /// The mark that was tapped: it can change its colour or go.
    private(set) var chosen: FileMark?
    private(set) var isFindingWords = false
    private(set) var markTrouble: LocalizedStringResource?
    @ObservationIgnored private var file: OwnFile?
    @ObservationIgnored private var pieces: Pieces?
    @ObservationIgnored private var words: PageWords?
    @ObservationIgnored private var hasNoWords = false
    @ObservationIgnored private var wanted: Drag?
    @ObservationIgnored private var finding: Task<Void, Never>?
    private struct Drag { let page: Int, from: CGPoint, to: CGPoint }
    @ObservationIgnored private let app: AppModel
    private(set) var ebook: Ebook?
    /// Its pages come from this phone.
    private(set) var isKept = false

    init(book: Book, app: AppModel) { self.book = book; self.app = app; ebook = book.ebook }

    var isPreview: Bool { book.access == .preview }
    var cells: Int { count + (isPreview ? 1 : 0) }
    var whole: Int { book.ebook?.totalPages ?? count }
    var isMarked: Bool { bookmarks.contains(page) }
    var chapter: BookPages.Entry? { contents.last { $0.page <= page } }

    /// Typed by the student for a file of their own. It stays only while the file is open.
    @ObservationIgnored private var password = ""
    func unlock(_ typed: String) async { password = typed; await open() }

    func open(again: Bool = true) async {
        guard store == nil else { return }
        state = .opening
        do {
            let pieces: Pieces, start: Int
            var server: [OpenEbook.Chapter] = []
            if let e = book.ebook, !app.isDemo {
                let o = try await app.open(e)
                guard o.ebook.access != .locked, !o.ebook.isAnimated else { throw BookPages.Trouble.file(.refused) }
                let here = app.kept.read(o.ebook.id)?.1; isKept = here != nil
                ebook = o.ebook; pieces = try here ?? app.pieces(of: o.ebook); server = o.chapters; isSearchable = o.isSearchable
                bookmarks = app.places.bookmarks(o); start = app.places.start(o.ebook)
            } else if let p = book.paper { pieces = try await app.courses.ask { try $0.pieces(of: p.file, course: p.course, token: $1) }; start = 1
            } else if let f = book.own {
                if app.kept.state(book.id) == .asksForInternet { await app.files.load(); if app.kept.state(book.id) == .asksForInternet { throw KeptTrouble.asksForInternet } }
                let here = app.kept.file(book.id); isKept = here != nil
                let o = try await app.files.open(f); pieces = here ?? o.pieces; start = o.file.page ?? 1; bookmarks = o.marks; lights = o.lights; file = o.file; self.pieces = o.pieces; isSearchable = o.file.hasText
            } else if let e = book.ebook, UserDefaults.standard.bool(forKey: "offline") { // the pictures' phone without internet
                guard let (o, here) = app.kept.read(e.id) else { throw APIError.offline }
                ebook = o.ebook; pieces = here; start = 1; bookmarks = o.bookmarks; isKept = true
            } else { // made up, for samples and pictures
                let title = String(localized: book.title), n = max(8, min(book.pages, 120))
                pieces = Pieces(data: await Self.madeUp(title, n)); start = max(1, book.page); bookmarks = [2, 5]; isSearchable = !isPreview
            }
            let pages = BookPages(pieces), n = try await pages.open(password: password), size = try await pages.size(of: 1)
            guard !Task.isCancelled else { return }
            count = n; shape = max(0.3, min(4, size.height / size.width)); page = max(1, min(start, n)); cell = page
            store = PageStore(pages); state = .ready
            if let p = book.at { jump(to: p, found: book.quote.map(Snippet.init(quote:))) } // the page one was reading stays one tap away
            contents = server.isEmpty ? (try? await pages.contents()) ?? [] : server.map { .init(title: $0.title, page: $0.page, depth: 0) }
        } catch BookPages.Trouble.file(.changed) where again { // another file since the shelf was read: begin again, once
            await open(again: false)
        } catch BookPages.Trouble.locked where book.own != nil { state = .locked(wasWrong: !password.isEmpty)
        } catch is CancellationError {
        } catch { state = .stopped(Self.words(error)) }
    }
    @concurrent private static func madeUp(_ title: String, _ pages: Int) async -> Data { MadeUpBook.pdf(title: title, pages: pages) }

    static func words(_ error: any Error) -> LocalizedStringResource {
        switch error {
        case BookPages.Trouble.file(.offline), APIError.offline: "No internet. Check the connection and try again."
        case BookPages.Trouble.file(.refused), APIError.refused(403, _), APIError.refused(404, _): "This book is not open to you now."
        case BookPages.Trouble.unreadable: "This book cannot be shown."
        case KeptTrouble.asksForInternet: "You read this book without internet for a long time. Go online once, and it opens again."
        case KeptTrouble.ended: "Your time with this book has ended."
        default: "That did not work. Try again."
        }
    }

    /// The copy here was deleted while it was read: the account says what is open now.
    func lost() async { guard isKept, store != nil else { return }; isKept = false; store = nil; await open() }

    /// The student turned to a cell.
    func arrived(at c: Int) {
        guard case .ready = state, c != cell, (1...max(1, cells)).contains(c) else { return }
        if isKept, let id = ebook?.id, app.kept.state(id) != .opens { return } // `lost` follows
        cell = c; if let f = found, f.page != c { found = nil }
        if picked != nil { forgetPicked() }
        guard c <= count, c != page else { return }
        page = c; if back == c { back = nil }
        if let ebook { app.turned(ebook, to: c, of: count) } else if let f = book.own { app.files.turned(f.id, to: c, of: count) }
    }
    func turn(_ by: Int) { arrived(at: cell + by) }
    /// Far away, with a way back.
    func jump(to p: Int, found snippet: Snippet? = nil) {
        let p = max(1, min(p, count)), from = page
        arrived(at: p); if p != from { back = from }
        found = snippet.map { (p, $0) }
    }
    func goBack() { if let b = back { arrived(at: b); back = nil } }

    func mark(_ p: Int) {
        let on = !bookmarks.contains(p)
        bookmarks = on ? (bookmarks + [p]).sorted() : bookmarks.filter { $0 != p }
        if let ebook { app.mark(ebook, p, on); app.kept.mark(ebook.id, bookmarks) } else if let f = book.own { app.files.mark(f.id, p, on) }
    }

    // MARK: Marking

    var canMark: Bool { file != nil }
    func lights(on p: Int) -> [FileMark] { lights.filter { $0.page == p && !$0.isOld } }

    func marking(_ on: Bool) { isMarking = on && canMark; forgetPicked(); markTrouble = nil }
    func forgetPicked() { wanted = nil; picked = nil; chosen = nil }

    /// A finger moved over the page: places from 0 to 1, from the top left.
    func drag(on p: Int, from: CGPoint, to: CGPoint) {
        guard canMark else { return }
        if !isMarking { isMarking = true }
        chosen = nil
        if byArea {
            let r = CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(from.x - to.x), height: abs(from.y - to.y))
            picked = r.width > 0.01 && r.height > 0.005 ? PickedWords(page: p, words: "", places: [r]) : nil; return
        }
        wanted = Drag(page: p, from: from, to: to)
        if finding == nil { finding = Task { await find(); finding = nil } }
    }
    /// The last place of the finger counts; those in between are passed over.
    private func find() async {
        if words == nil, !hasNoWords, let pieces {
            guard pieces.length <= Pieces.mostWhole else { return noWords() }
            isFindingWords = true; defer { isFindingWords = false }
            do {
                let all = try await pieces.whole()
                words = await Self.words(in: all, password); if words == nil { noWords() }
            } catch { markTrouble = Self.words(error); return }
        }
        while let w = wanted, let words {
            wanted = nil
            let found = await words.words(on: w.page, from: w.from, to: w.to)
            guard isMarking, w.page == page, chosen == nil, !byArea else { continue }
            if let found { picked = found; markTrouble = nil }
        }
    }
    @concurrent private static func words(in data: Data, _ password: String) async -> PageWords? { PageWords(data, password: password) }
    private func noWords() { hasNoWords = true; byArea = true; markTrouble = "The words of this file cannot be marked. Mark an area instead." }

    /// A tap on the page: true when it was on a mark.
    func touched(_ at: CGPoint, on p: Int) -> Bool {
        guard let m = lights(on: p).last(where: { $0.places.contains { $0.insetBy(dx: -0.01, dy: -0.006).contains(at) } }) else { return false }
        isMarking = true; wanted = nil; markTrouble = nil; chosen = m
        picked = PickedWords(page: p, words: m.quote ?? "", places: m.places); return true
    }
    /// Marks what is picked, or gives the chosen mark another colour.
    func light(_ colour: FileMark.Colour, note: String? = nil, doubt: String? = nil) async -> Bool {
        guard let file, let picked else { return false }
        markTrouble = nil
        do {
            if let c = chosen, note == nil, doubt == nil {
                try await app.files.ask { try await $0.recolour(mark: c.id, colour, token: $1) }
                if let i = lights.firstIndex(where: { $0.id == c.id }) { lights[i].colour = colour }
            } else {
                let m = try await app.files.ask { try await $0.highlight(picked, colour, note: note, doubt: doubt, in: file, token: $1) }
                lights.append(m)
            }
            if self.picked == picked { forgetPicked() } // a newer choice stays
            return true
        } catch { markTrouble = Self.words(error); return false }
    }
    func unlight(_ m: FileMark) async -> Bool {
        do { try await app.files.ask { try await $0.unmark(m.id, token: $1) }; lights.removeAll { $0.id == m.id }; if chosen?.id == m.id { forgetPicked() }; return true } catch { markTrouble = Self.words(error); return false }
    }
    /// One that was taken away a moment ago.
    func relight(_ m: FileMark) async -> Bool {
        guard let file, let p = m.page else { return false }
        let words = PickedWords(page: p, words: m.quote ?? "", places: m.places)
        do { lights.append(try await app.files.ask { try await $0.highlight(words, m.colour, note: m.note, doubt: m.doubt, in: file, token: $1) }); return true } catch { markTrouble = Self.words(error); return false }
    }
    /// A note or a doubt about the picked words. The words stay marked, so the place is found again.
    func write(_ text: String, isDoubt: Bool, id: String) async throws {
        guard let file, let picked else { return }
        try await app.files.ask { api, token in
            if isDoubt { try await api.doubt(text, id: id, about: picked, in: file, token: token) } else { try await api.note(text, id: id, about: picked, in: file, token: token) }
        }
        _ = await light(isDoubt ? .pink : .yellow, note: isDoubt ? nil : id, doubt: isDoubt ? id : nil)
    }
    func moveOldLights() async -> MarksMoved? {
        guard let file else { return nil }
        do {
            let r = try await app.files.ask { try await $0.moveMarks(in: file, token: $1) }
            if let all = try? await app.files.ask({ try await $0.marks(in: file, token: $1) }) { lights = all.filter { !$0.isBookmark } }
            return r
        } catch { markTrouble = Self.words(error); return nil }
    }

    func search(_ text: String) async {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard words != hits.words || hits.trouble != nil else { return }
        guard words.count >= 2 else { hits = Hits(words: words); return }
        guard book.own != nil || ebook != nil && !app.isDemo else { let h = MadeUpBook.hits(for: words, pages: count); hits = Hits(words: words, list: h.data, total: h.total); return }
        hits.isAsking = true
        try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return }
        do {
            let h = if let f = book.own { try await app.files.ask { try await $0.search(f, for: words, token: $1) } } else { try await app.call { [ebook] api, token in try await api.search(ebook!, for: words, token: token) } }
            if !Task.isCancelled { hits = Hits(words: words, list: h.data, total: h.total) }
        } catch { if !Task.isCancelled { hits = Hits(words: words, trouble: SignInTrouble(error, google: false)) } }
    }
    func close() { if let ebook { app.sendPlace(ebook, after: .zero) } else if let f = book.own { app.files.send(f.id, after: .zero) } }
}

/// Pages as pictures, the last ones kept. The page asked for first is drawn first.
final class PageStore {
    let pages: BookPages
    private let kept: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.totalCostLimit = 140 << 20; return c }()
    /// No page is drawn wider as a whole; what is made larger gets a sharp piece of its own.
    static let widest = 1800

    init(_ pages: BookPages) { self.pages = pages }

    private func key(_ page: Int, _ width: Int, _ tone: BookPages.Tone) -> NSString { [String(page), String(width), tone.rawValue].joined(separator: "-") as NSString }
    func ready(_ page: Int, _ width: Int, _ tone: BookPages.Tone) -> UIImage? { kept.object(forKey: key(page, min(width, Self.widest), tone)) }
    func picture(_ page: Int, _ width: Int, _ tone: BookPages.Tone) async throws -> UIImage {
        let width = min(width, Self.widest)
        if let i = ready(page, width, tone) { return i }
        let c = try await pages.picture(page, width: width, tone: tone), i = UIImage(cgImage: c)
        kept.setObject(i, forKey: key(page, width, tone), cost: c.bytesPerRow * c.height); return i
    }
    func part(_ page: Int, _ width: Int, _ part: CGRect, _ tone: BookPages.Tone) async -> UIImage? { (try? await pages.picture(page, width: width, part: part, tone: tone)).map { UIImage(cgImage: $0) } }
}
