import Foundation

/// Where a student is in each book, kept on the phone until the account has it. A place kept here while the internet was
/// away is not lost, and a bookmark set here never wipes out one set on another device meanwhile.
public struct ReadingPlaces: Codable, Equatable, Sendable {
    public struct Place: Codable, Equatable, Sendable {
        public var page: Int, pages: Int?, at: Date
        /// The account does not have this place yet.
        public var waits = true
        public var added: Set<Int> = [], removed: Set<Int> = []
        public var needsSending: Bool { waits || !added.isEmpty || !removed.isEmpty }
    }
    public private(set) var all: [String: Place] = [:]
    public init() {}

    /// A preview has a place of its own, as on the server.
    private static func key(_ e: Ebook) -> String { e.access == .preview ? e.id + "/preview" : e.id }
    public subscript(_ e: Ebook) -> Place? { all[Self.key(e)] }

    /// Where to open: this phone's place when it is newer than the account's, inside the file.
    public func start(_ e: Ebook, pages: Int? = nil) -> Int {
        var page = e.page ?? 1
        if let here = self[e], e.readAt.map({ here.at > $0 }) ?? true { page = here.page }
        return max(1, min(page, pages ?? .max))
    }
    /// The account's bookmarks with what was changed here on top.
    public func bookmarks(_ book: OpenEbook) -> [Int] {
        let p = self[book.ebook]
        return Set(book.bookmarks).union(p?.added ?? []).subtracting(p?.removed ?? []).sorted()
    }

    public mutating func turned(_ e: Ebook, to page: Int, of pages: Int?, at now: Date) {
        var p = self[e] ?? Place(page: page, pages: pages, at: now)
        (p.page, p.pages, p.at, p.waits) = (page, pages ?? p.pages, now, true); all[Self.key(e)] = p
    }
    public mutating func mark(_ e: Ebook, _ page: Int, _ on: Bool) {
        var p = self[e] ?? Place(page: e.page ?? 1, pages: e.pages, at: e.readAt ?? .distantPast, waits: false) // a bookmark does not move the place
        if on { p.removed.remove(page); p.added.insert(page) } else { p.added.remove(page); p.removed.insert(page) }
        all[Self.key(e)] = p
    }
    /// The account has taken `sent`; what was changed while it was on its way still waits.
    public mutating func sent(_ e: Ebook, _ sent: Place) {
        guard var p = self[e] else { return }
        if p.page == sent.page, p.at == sent.at { p.waits = false }
        p.added.subtract(sent.added); p.removed.subtract(sent.removed); all[Self.key(e)] = p
    }
}

/// Pages that hold the words, with a little of the text around the first one.
public struct BookHits: Decodable, Equatable, Sendable {
    public struct Hit: Decodable, Identifiable, Equatable, Sendable { public let page: Int, snippet: Snippet; public var id: Int { page } }
    public let data: [Hit], total: Int, truncated: Bool
}
/// A book with these words in it: the first page that has them, and how many do.
public struct BookWithWords: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, title: String, pages: Int, page: Int, snippet: Snippet
    public init(id: String, title: String, pages: Int, page: Int, snippet: Snippet) { self.id = id; self.title = title; self.pages = pages; self.page = page; self.snippet = snippet }
}
extension API {
    /// In every ebook the student has whole.
    public func books(with words: String, token: String) async throws -> [BookWithWords] { try await read(Wrapped<ReadableList<BookWithWords>>.self, request("GET", "ebooks/search", token: token, query: ["q": String(words.prefix(100))])).data.all }
}
/// Before the match, the match, after it.
public struct Snippet: Decodable, Equatable, Sendable {
    public let before: String, match: String, after: String
    /// Words of a page with nothing marked in them.
    public init(quote: String) { before = quote; match = ""; after = "" }
    init(before: String, match: String, after: some StringProtocol) { self.before = before; self.match = match; self.after = String(after) }
    public init(from d: any Decoder) throws {
        let c = try d.singleValueContainer()
        guard let parts = try? c.decode([String].self), parts.count == 3 else { before = (try? c.decode(String.self)) ?? ""; match = ""; after = ""; return }
        // A vowel sign or a joined consonant belongs to the letter before it: cut apart, it is drawn alone on a dotted circle.
        let u = Array(parts[2].unicodeScalars); var n = 0
        while !parts[1].isEmpty, n < u.count {
            if u[n].value == 0x09CD, n + 1 < u.count, u[n + 1].properties.isAlphabetic { n += 2 } else if [.nonspacingMark, .spacingMark, .enclosingMark].contains(u[n].properties.generalCategory) { n += 1 } else { break }
        }
        func text(_ s: ArraySlice<Unicode.Scalar>) -> String { var v = String.UnicodeScalarView(); v.append(contentsOf: s); return String(v) }
        before = parts[0]; match = parts[1] + text(u[..<n]); after = text(u[n...])
    }
}

extension API {
    /// The server knows Bangla as it is drawn in a PDF, so it does the searching. It wants two letters at least.
    public func search(_ e: Ebook, for words: String, token: String) async throws -> BookHits {
        try await read(BookHits.self, request("GET", "ebooks/\(e.id)/search", token: token, query: ["q": String(words.prefix(100))]))
    }
    /// Sends what waits for one book. The server takes a whole list of bookmarks and always a page, so its newest are asked
    /// for first when bookmarks changed, or when this place is old: read on another device since, that place stays.
    public func send(_ p: ReadingPlaces.Place, for e: Ebook, token: String, now: Date = .now) async throws {
        var page = p.page, pages = p.pages, marks: [Int]?
        let hasMarks = !p.added.isEmpty || !p.removed.isEmpty
        if hasMarks || now.timeIntervalSince(p.at) > 60 {
            let newest = try await ebook(e.id, token: token)
            if !p.waits || newest.ebook.readAt.map({ $0 > p.at }) ?? false {
                guard hasMarks else { return }
                page = newest.ebook.page ?? page; pages = newest.ebook.pages ?? pages
            }
            if hasMarks { marks = Set(newest.bookmarks).union(p.added).subtracting(p.removed).sorted() }
        }
        try await keepPlace(e.id, page: page, pages: pages, bookmarks: marks, token: token)
    }
}
