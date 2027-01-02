import Foundation

/// An animated book: slides drawn by a program of its own, fetched chapter by chapter. A "page" of it is a slide, counted
/// through the whole book. Nothing of it is ever kept on the phone (docs/specs/animated-books.md).
public struct SlideBook: Decodable, Equatable, Sendable {
    /// first: its first slide in the whole book. open: how many of its slides this student gets.
    public struct Chapter: Decodable, Hashable, Sendable { public let number: Int, title: String, first: Int, slides: Int, open: Int }
    public struct Part: Decodable, Hashable, Sendable { public let name: String, bytes: Int }
    /// Always the whole list, also in a sample.
    public let chapters: [Chapter]
    /// In the order they are loaded.
    public let programs: [Part], styles: [Part], fonts: [Part]

    public var count: Int { chapters.reduce(0) { $0 + $1.slides } }
    /// The chapter a slide is in, which slide of it, and whether this student gets it.
    public func place(_ page: Int) -> (chapter: Chapter, slide: Int, isOpen: Bool)? {
        guard let c = chapters.last(where: { $0.first <= page }) ?? chapters.first else { return nil }
        let n = min(c.slides, max(1, page - c.first + 1))
        return (c, n, n <= c.open)
    }
    public func isOpen(_ page: Int) -> Bool { place(page)?.isOpen ?? false }
}

/// One chapter as this student gets it: its style, and only the slides that are open.
public struct Slides: Decodable, Equatable, Sendable {
    public let css: String, s: [String]
    public init(css: String, s: [String]) { self.css = css; self.s = s }
}

/// The few things a book's frame can say. Its program is not ours, so nothing else is believed.
public enum SlideNews: Equatable, Sendable {
    case ready, slide(Int), edge(Int), done(quiz: String, best: Double), unsafe

    public init?(_ said: Any, slides: Int) {
        guard let m = said as? [String: Any], let kind = m["is"] as? String else { return nil }
        switch kind {
        case "ready": self = .ready
        case "unsafe": self = .unsafe
        case "slide":
            guard let d = m["slide"] as? Double, let n = Int(exactly: d), n >= 1, n <= slides else { return nil }
            self = .slide(n)
        case "edge":
            guard let d = m["way"] as? Double, abs(d) == 1 else { return nil }
            self = .edge(Int(d))
        case "done":
            guard let q = m["quiz"] as? String, (1...64).contains(q.utf8.count), q.utf8.allSatisfy({ (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 95 || $0 == 45 }),
                  let b = m["best"] as? Double, b.isFinite, abs(b) < 1e6 else { return nil }
            self = .done(quiz: q, best: b)
        default: return nil
        }
    }
}

/// The best result of each quiz inside a book, on this phone only.
public struct QuizScores: Codable, Equatable, Sendable {
    public private(set) var books: [String: [String: Double]] = [:]
    public init() {}
    public subscript(_ book: String) -> [String: Double] { books[book] ?? [:] }
    public mutating func done(_ book: String, _ quiz: String, _ best: Double) {
        var all = self[book]
        guard all[quiz] != nil || all.count < 500 else { return } // no book has so many: a program gone wrong
        all[quiz] = max(best, all[quiz] ?? best); books[book] = all
    }
}

extension API {
    public func slides(of e: Ebook, chapter n: Int, token: String) async throws -> Slides {
        try await read(Wrapped<Slides>.self, request("GET", "ebooks/\(e.id)/chapters/\(n)", token: token, query: ["v": e.version])).data
    }
    /// A program, style or font of the book.
    public func part(_ p: SlideBook.Part, of e: Ebook, token: String) async throws -> Data {
        try await send(request("GET", "ebooks/\(e.id)/parts/\(p.name)", token: token, query: ["v": e.version]))
    }
}
