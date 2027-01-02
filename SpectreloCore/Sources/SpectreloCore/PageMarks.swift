import CoreGraphics
import Foundation
import PDFKit

/// A page the student bookmarked, or words or a piece of a page they marked, in a file of their own.
public struct FileMark: Decodable, Identifiable, Equatable, Sendable {
    public enum Colour: String, CaseIterable, Sendable { case yellow, green, blue, pink }
    public let id: String, kind: String, page: Int?, version: String?, quote: String?, places: [CGRect], note: String?, doubt: String?, isOld: Bool, oldVersion: Int?, cfi: String?
    public var colour: Colour
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); kind = r.may("kind") ?? "highlight"; page = r.may("page"); version = r.may("source_version_id")
        quote = r.words("quote"); note = r.may("note_id"); doubt = r.may("doubt_id"); isOld = r.flag("on_previous_version"); oldVersion = r.may("version"); cfi = r.may("cfi")
        colour = r.may("colour", String.self).flatMap(Colour.init) ?? .yellow
        places = (r.may("rects", [[Double]].self) ?? []).filter { $0.count == 4 }.map { CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
    }
    public var isBookmark: Bool { kind == "bookmark" }
}

/// What is marked now: its words, and where they stand on the page, 0 to 1 from the top left.
public struct PickedWords: Equatable, Sendable {
    public static let mostPlaces = 120, mostWords = 5000
    /// 0: a place in a book without page numbers, named by `cfi`.
    public let page: Int, words: String, places: [CGRect], cfi: String?
    public init(cfi: String, words: String) { page = 0; self.cfi = cfi; places = []; self.words = String(Self.tidy(words).prefix(Self.mostWords)) }
    /// How a place is sent: a book without page numbers has none.
    var sentPage: any Sendable { page > 0 ? page : NSNull() as any Sendable }
    public init(page: Int, words: String, places: [CGRect]) {
        cfi = nil
        self.page = page; self.words = String(Self.tidy(words).prefix(Self.mostWords))
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        self.places = Array(places.map { $0.intersection(whole) }.filter { !$0.isNull && $0.width > 0.001 && $0.height > 0.001 }.prefix(Self.mostPlaces))
    }
    static func tidy(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    var rects: [[Double]] { places.map { p in [p.minX, p.minY, p.width, p.height].map { (Double($0) * 10_000).rounded() / 10_000 } } }

    /// What is looked up: a few words, without the signs around them.
    public var term: String {
        let few = words.trimmingCharacters(in: .punctuationCharacters.union(.symbols).union(.whitespaces)).split(separator: " ").prefix(6)
        return String(few.joined(separator: " ").prefix(80))
    }
    /// The words worth looking up one by one, the longest first.
    public var singles: [String] {
        var seen: Set<String> = []
        let all = words.split { $0.isWhitespace || $0.isPunctuation || $0.isSymbol }.map(String.init).filter { $0.count >= 3 && $0.contains(where: \.isLetter) && seen.insert($0.lowercased()).inserted }
        return all.count > 1 ? Array(all.enumerated().sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }.map(\.element).prefix(8)) : []
    }
}

/// Finds the words under a finger. Apple's reader does the work, on a queue of its own.
public final class PageWords: @unchecked Sendable {
    private let document: PDFDocument, queue = DispatchQueue(label: "page-words", qos: .userInitiated)
    public init?(_ data: Data, password: String = "") { guard let d = PDFDocument(data: data), !d.isLocked || d.unlock(withPassword: password) else { return nil }; document = d }

    /// From one point of a page to another, whole words only; nil where there are none.
    public func words(on page: Int, from: CGPoint, to: CGPoint) async -> PickedWords? {
        await withCheckedContinuation { c in queue.async { c.resume(returning: self.find(page, from, to)) } }
    }
    private func find(_ n: Int, _ from: CGPoint, _ to: CGPoint) -> PickedWords? {
        guard let p = document.page(at: n - 1) else { return nil }
        let sheet = Sheet(p), a = sheet.point(from), b = sheet.point(to)
        func range(_ s: PDFSelection?) -> NSRange? {
            guard let s, s.numberOfTextRanges(on: p) > 0 else { return nil }
            let all = (0..<s.numberOfTextRanges(on: p)).map { s.range(at: $0, on: p) }.filter { $0.length > 0 && $0.location != NSNotFound }
            return all.first.map { all.dropFirst().reduce($0, NSUnionRange) }
        }
        let ends = [p.selectionForWord(at: a), p.selectionForWord(at: b), p.selection(from: a, to: b)].compactMap(range)
        guard let first = ends.first, let s = p.selection(for: ends.dropFirst().reduce(first, NSUnionRange)) else { return nil }
        let found = PickedWords(page: n, words: s.string ?? "", places: s.selectionsByLine().map { sheet.place($0.bounds(for: p)) })
        return found.words.isEmpty || found.places.isEmpty ? nil : found
    }

    /// Between a page's own measure and the picture of it: cut to its box, and turned when the page is turned.
    struct Sheet {
        let box: CGRect, turn: Int
        init(box: CGRect, turn: Int) { self.box = box; self.turn = ((turn % 360) + 360) % 360 }
        init(_ p: PDFPage) { self.init(box: p.bounds(for: .cropBox), turn: p.rotation) }
        private func seen(_ p: CGPoint) -> CGPoint {
            let u = (p.x - box.minX) / box.width, v = (p.y - box.minY) / box.height
            return switch turn { case 90: CGPoint(x: v, y: u); case 180: CGPoint(x: 1 - u, y: v); case 270: CGPoint(x: 1 - v, y: 1 - u); default: CGPoint(x: u, y: 1 - v) }
        }
        func point(_ s: CGPoint) -> CGPoint {
            let (u, v): (CGFloat, CGFloat) = switch turn { case 90: (s.y, s.x); case 180: (1 - s.x, s.y); case 270: (1 - s.y, 1 - s.x); default: (s.x, 1 - s.y) }
            return CGPoint(x: box.minX + u * box.width, y: box.minY + v * box.height)
        }
        func place(_ r: CGRect) -> CGRect {
            let a = seen(CGPoint(x: r.minX, y: r.minY)), b = seen(CGPoint(x: r.maxX, y: r.maxY))
            return CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y))
        }
    }
}

extension Pieces {
    /// Beyond this the whole file is not taken into memory to find its words.
    public static let mostWhole = 150 << 20
    /// The whole file, a stretch at a time.
    public func whole() async throws -> Data {
        var all = Data(capacity: length)
        while all.count < length {
            try Task.checkCancellation()
            let next = try await bytes(all.count, 4 * Self.size); guard !next.isEmpty else { throw Trouble.busy }
            all += next
        }
        return all
    }
}

/// A sentence whose words become the gaps of a card.
public struct GapSentence: Equatable, Sendable {
    public static let most = 1500
    public let words: [String]
    public var hidden: Set<Int> = []
    public init(_ sentence: String) { words = PickedWords.tidy(sentence).prefix(Self.most).split(separator: " ").map(String.init) }

    /// Neighbours become one gap; the signs around it stay outside.
    private var gaps: [(range: ClosedRange<Int>, before: String, answer: String, after: String)] {
        var runs: [ClosedRange<Int>] = []
        for i in hidden.sorted() where words.indices.contains(i) { if let l = runs.last, l.upperBound == i - 1 { runs[runs.count - 1] = l.lowerBound...i } else { runs.append(i...i) } }
        return runs.compactMap { r in
            let text = words[r].joined(separator: " ")
            func isWord(_ c: Character) -> Bool { c.isLetter || c.isNumber }
            guard let a = text.firstIndex(where: isWord), let b = text.lastIndex(where: isWord) else { return nil }
            return (r, String(text[..<a]), String(text[a...b]), String(text[text.index(after: b)...]))
        }
    }
    public var count: Int { gaps.count }
    /// As the server keeps it: {{c1::answer}}.
    public var stem: String {
        var out: [String] = [], at = 0
        for (n, g) in gaps.enumerated() { out += words[at..<g.range.lowerBound]; out.append(g.before + "{{c\(n + 1)::" + g.answer + "}}" + g.after); at = g.range.upperBound + 1 }
        return (out + words[at...]).joined(separator: " ")
    }
    /// Hides the words that were suggested. How many were found in the sentence.
    @discardableResult public mutating func hide(_ suggested: [String]) -> Int {
        let all = words.joined(separator: " "); var starts: [Int] = [], at = 0, new = 0
        for w in words { starts.append(at); at += w.count + 1 }
        for s in suggested where !s.isEmpty {
            guard let r = all.range(of: s) else { continue }
            let from = all.distance(from: all.startIndex, to: r.lowerBound), to = all.distance(from: all.startIndex, to: r.upperBound); new += 1
            for i in words.indices where starts[i] < to && starts[i] + words[i].count > from { hidden.insert(i) }
        }
        return new
    }
}

/// What became of the marks of an older version of a file.
public struct MarksMoved: Decodable, Equatable, Sendable {
    public let moved: Int, left: Int
    public init(from d: any Decoder) throws { let r = try RowReader(d); moved = try r.must("moved"); left = (r.may("unmatched") ?? 0) + (r.may("ambiguous") ?? 0) }
}

extension API {
    /// Every mark in a file, bookmarks and those of older versions too.
    public func marks(in file: OwnFile, token: String) async throws -> [FileMark] { try await read(Wrapped<[Lenient<FileMark>]>.self, request("GET", "sources/\(file.id)/annotations", token: token)).data.compactMap(\.value) }
    public func mark(_ page: Int, in file: OwnFile, token: String) async throws -> FileMark {
        try await read(Wrapped<FileMark>.self, request("POST", "sources/\(file.id)/annotations", token: token, body: ["source_version_id": file.versionID ?? "", "kind": "bookmark", "page": page])).data
    }
    public func highlight(_ p: PickedWords, _ colour: FileMark.Colour, note: String? = nil, doubt: String? = nil, in file: OwnFile, token: String) async throws -> FileMark {
        var b: [String: any Sendable] = ["source_version_id": file.versionID ?? "", "kind": "highlight", "page": p.sentPage, "colour": colour.rawValue]
        if let c = p.cfi { b["cfi"] = c } else { b["rects"] = p.rects }
        if !p.words.isEmpty { b["quote"] = p.words }
        if let note { b["note_id"] = note }; if let doubt { b["doubt_id"] = doubt }
        return try await read(Wrapped<FileMark>.self, request("POST", "sources/\(file.id)/annotations", token: token, body: b)).data
    }
    public func recolour(mark id: String, _ colour: FileMark.Colour, token: String) async throws { _ = try await send(request("PATCH", "annotations/\(id)", token: token, body: ["colour": colour.rawValue])) }
    public func unmark(_ id: String, token: String) async throws { do { _ = try await send(request("DELETE", "annotations/\(id)", token: token)) } catch APIError.refused(404, _) {} }
    /// The marks of an older version go to the same words in this one.
    public func moveMarks(in file: OwnFile, token: String) async throws -> MarksMoved { try await read(Wrapped<MarksMoved>.self, request("POST", "sources/\(file.id)/reanchor", token: token)).data }

    /// A note about a place in a file. Its own id makes sending it twice harmless.
    public func note(_ words: String, id: String, about p: PickedWords, in file: OwnFile, token: String) async throws {
        _ = try await send(request("POST", "notes", token: token, body: place(id, p, file).merging(["title": String(file.title.prefix(160)), "body": words]) { $1 }))
    }
    public func doubt(_ words: String, id: String, about p: PickedWords, in file: OwnFile, token: String) async throws {
        _ = try await send(request("POST", "doubts", token: token, body: place(id, p, file).merging(["question_text": words]) { $1 }))
    }
    private func place(_ id: String, _ p: PickedWords, _ f: OwnFile) -> [String: any Sendable] {
        ["id": id, "source_version_id": f.versionID ?? "", "page": p.sentPage, "quote": p.words, "course_id": f.course?.id ?? NSNull() as any Sendable]
    }
    /// A card with gaps, tied to the page it came from.
    public func gapCard(_ g: GapSentence, course: String, chapter: String?, file: String, page: Int, token: String) async throws {
        _ = try await send(request("POST", "questions", token: token, body: ["type": "cloze", "course_id": course, "topic_id": chapter ?? NSNull() as any Sendable, "stem": g.stem, "source_id": file, "source_page": page > 0 ? page : NSNull() as any Sendable]))
    }
    /// AI proposes what to hide; the student decides.
    public func gaps(for sentence: String, token: String) async throws -> [String] {
        struct Found: Decodable { let blanks: [String] }
        return try await read(Wrapped<Found>.self, request("POST", "ai/cloze-blanks", token: token, body: ["text": sentence])).data.blanks
    }
}
