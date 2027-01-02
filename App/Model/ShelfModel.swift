import SpectreloCore
import SwiftUI

/// The student's books, as last seen until the server answers. Covers are kept until sign-out.
@Observable
final class ShelfModel {
    private(set) var books: [Book] = []
    private(set) var reading: [Book] = []
    private(set) var isLoaded = false
    /// Why the shelf could not be brought up to date.
    private(set) var trouble: SignInTrouble?
    private(set) var shown: Shelf?
    /// A book to show there, asked for on another tab.
    var opens: Book?
    /// A folder to open, asked for on another page; empty: the shelf itself.
    var opensFolder: String?
    /// How many books are in each folder and the folders inside it.
    private(set) var counts: [String: Int] = [:]
    @ObservationIgnored private var isLoading = false
    @ObservationIgnored private let covers: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 150; return c }()
    private static let folder = URL.cachesDirectory.appending(path: "covers")
    /// The covers of saved books: the system never clears these, so they are there without internet too.
    private static let held = URL.applicationSupportDirectory.appending(path: "covers")
    /// Keeps the cover of each of these books, and lets go of every other.
    func hold(_ all: [Ebook], _ ask: (Ebook) async throws -> Data) async {
        let with = all.filter { $0.cover != nil }, known = Set(with.map(Self.name))
        for f in (try? FileManager.default.contentsOfDirectory(atPath: Self.held.path)) ?? [] where !known.contains(f) { try? FileManager.default.removeItem(at: Self.held.appending(path: f)) }
        for e in with {
            let name = Self.name(e), file = Self.held.appending(path: name)
            if FileManager.default.fileExists(atPath: file.path) { continue }
            var data = await Self.kept(Self.folder.appending(path: name)); if data == nil { data = try? await ask(e) }
            guard isLoaded else { return } // signed out meanwhile
            if let data { await Self.keep(data, file) }
        }
    }

    func show(_ s: Shelf) {
        isLoaded = true
        guard s != shown else { return } // the same answer again moves nothing
        shown = s; books = s.ebooks.map(Book.init).sorted { $0.sortTitle.localizedStandardCompare($1.sortTitle) == .orderedAscending }; reading = s.reading.map(Book.init); purchased = s.purchased
        counts = s.counts
    }
    /// Worked out once for each answer, not at every drawing. nil: the server does not say what is theirs.
    private(set) var purchased: [Ebook]?
    /// The books of a batch, in the batch's order. One that is not on the shelf is left out. Before there is a shelf: made-up ones, for a guest and the pictures.
    func books(ids: [String]) -> [Ebook] {
        let by = Dictionary((shown ?? .madeUp).ebooks.map { ($0.id, $0) }) { a, _ in a }
        return ids.compactMap { by[$0] }
    }
    /// The shelf with only these books on it.
    func part(_ books: BookPart, kept: KeptModel) -> Shelf? {
        switch books { case .all: shown; case .purchased: shown.map { $0.only(Set((purchased ?? []).map(\.id))) }; case .kept: shown.map { $0.only(Set(kept.books.keys)) } }
    }
    func path(to id: String) -> [Shelf.Folder] { shown?.path(to: id) ?? [] }
    /// The folders right inside this one (nil: the top) that hold a book.
    func folders(in id: String?) -> [Shelf.Folder] { shown?.folders(in: id).filter { counts[$0.id] != nil } ?? [] }
    /// Books right inside a folder; all of them, with the folders inside it, when words are searched.
    /// `only`: some of the books, in the same folders and the same order.
    func books(in id: String, matching words: String, only: Set<String>? = nil) -> [Book] {
        let books = only.map { ids in self.books.filter { ids.contains($0.id) } } ?? self.books
        guard let shown, !words.trimmingCharacters(in: .whitespaces).isEmpty else { return books.filter { $0.ebook?.folder == id } }
        let under = Set(shown.all(under: id).map(\.id)), hits = Set(shown.search(words).map(\.id))
        return books.filter { under.contains($0.id) && hits.contains($0.id) }
    }
    /// Read on this phone just now: the shelf shows it at once.
    func turned(_ id: String, to page: Int, of count: Int) {
        guard let i = books.firstIndex(where: { $0.id == id }) else { return }
        books[i].page = page; if count > 0 { books[i].pages = count }
        reading.removeAll { $0.id == id }; reading.insert(books[i], at: 0)
    }
    func load(_ ask: () async throws -> Shelf, isStill: () -> Bool) async {
        guard !isLoading else { return }
        isLoading = true; defer { isLoading = false }
        do { let s = try await ask(); if isStill() { show(s); trouble = nil } } catch { if isStill() { trouble = SignInTrouble(error, google: false) } }
    }
    func clear() {
        shown = nil; counts = [:]; books = []; reading = []; purchased = nil; isLoaded = false; trouble = nil; covers.removeAllObjects()
        for f in [Self.folder, Self.held] { try? FileManager.default.removeItem(at: f) }
    }

    func ready(_ e: Ebook) -> UIImage? { covers.object(forKey: Self.name(e) as NSString) }
    func cover(_ e: Ebook, _ ask: () async throws -> Data) async -> UIImage? {
        guard e.cover != nil else { return nil }
        if let i = ready(e) { return i }
        let name = Self.name(e), file = Self.folder.appending(path: name)
        var data = await Self.kept(file); if data == nil { data = await Self.kept(Self.held.appending(path: name)) }
        if data == nil {
            data = try? await ask()
            guard isLoaded, !Task.isCancelled else { return nil } // signed out meanwhile
            if let data { await Self.keep(data, file) }
        }
        guard let data, let i = await UIImage(data: data)?.byPreparingThumbnail(ofSize: Self.size(data)) else { return nil }
        covers.setObject(i, forKey: name as NSString); return i
    }
    private static func name(_ e: Ebook) -> String { (e.id + "-" + (e.cover ?? "")).filter { $0.isLetter || $0.isNumber || $0 == "-" } }
    /// As wide as the largest place it stands in needs (190 points), never larger than it came.
    private static func size(_ d: Data) -> CGSize { let s = UIImage(data: d)?.size ?? CGSize(width: 1, height: 1), k = min(1, 570 / max(s.width, 1)); return CGSize(width: s.width * k, height: s.height * k) }
    @concurrent private static func kept(_ file: URL) async -> Data? { try? Data(contentsOf: file) }
    @concurrent private static func keep(_ d: Data, _ file: URL) async {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true); try? d.write(to: file, options: .atomic)
    }
}

/// Which books a page of the shelf shows. The folders and their order are the same for all three.
enum BookPart: Hashable { case all, purchased, kept }

extension Book { var sortTitle: String { ebook?.title ?? id } }
