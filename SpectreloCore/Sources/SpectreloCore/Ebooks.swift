import Foundation

/// An ebook as the server describes it to this student. The server alone decides what it opens as.
public struct Ebook: Decodable, Identifiable, Hashable, Sendable {
    /// full: the whole book; preview: only its first pages, a file of their own; locked: its title and cover.
    public enum Access: String, Sendable { case full, preview, locked }

    public let id: String, title: String, author: String?, subject: String?, about: String?, folder: String?
    public let access: Access, isAnimated: Bool, bytes: Int, version: String, cover: String?
    /// The pages of the free part and of the whole book, where the server knows them.
    public let previewPages: Int?, totalPages: Int?
    public let canDownload: Bool, isPrivate: Bool
    /// The batch or course that gives this book to its members.
    public let comesWith: String?
    /// The chapter it was set to, or "list:" and the paper it belongs to.
    public let chapter: String?
    /// The whole book may be kept for reading without internet, and until when (nil: no end). Only the server says so.
    public let mayKeep: Bool, accessUntil: Date?
    /// It is theirs through an order, a bundle, a batch or a gift. Only a label: `access` decides what opens. nil: an older server.
    public let isPurchased: Bool?
    /// The student's own name and email stand pale over the pages. nil: the server says nothing about it.
    public internal(set) var watermark: Bool?
    /// Where this student stopped, and how many pages their file has. Nothing before the first reading.
    public var page: Int?, pages: Int?, readAt: Date?

    private enum Key: String, CodingKey {
        case id, title, author, subject, description, folder_id, access, locked, format, bytes, version, cover, preview_pages, total_pages, can_download, comes_with, chapter_key, page, pages, read_at, may_keep, access_until, watermark, yours
        case `private`
    }
    private struct Giver: Decodable { let title: String }

    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func words(_ k: Key) throws -> String? { try c.decodeIfPresent(String.self, forKey: k).flatMap { $0.isEmpty ? nil : $0 } }
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
        author = try words(.author); subject = try words(.subject); about = try words(.description); folder = try words(.folder_id)
        // A word this app does not know is never more than a lock.
        let locked = try c.decodeIfPresent(Bool.self, forKey: .locked) ?? true
        access = try words(.access).map { Access(rawValue: $0) ?? .locked } ?? (locked ? .locked : .full)
        isAnimated = try words(.format).map { $0 != "pdf" } ?? false
        bytes = try c.decodeIfPresent(Int.self, forKey: .bytes) ?? 0; version = try words(.version) ?? ""; cover = try words(.cover)
        previewPages = try c.decodeIfPresent(Int.self, forKey: .preview_pages); totalPages = try c.decodeIfPresent(Int.self, forKey: .total_pages)
        canDownload = try c.decodeIfPresent(Bool.self, forKey: .can_download) ?? false; isPrivate = try c.decodeIfPresent(Bool.self, forKey: .private) ?? false
        comesWith = try c.decodeIfPresent(Giver.self, forKey: .comes_with)?.title; chapter = try words(.chapter_key)
        // An end that cannot be read is no permission.
        let until = try words(.access_until), end = until.flatMap(serverDate), may = try c.decodeIfPresent(Bool.self, forKey: .may_keep) ?? false
        mayKeep = may && (until == nil || end != nil); accessUntil = mayKeep ? end : nil
        watermark = try c.decodeIfPresent(Bool.self, forKey: .watermark); isPurchased = try c.decodeIfPresent(Bool.self, forKey: .yours)
        page = try c.decodeIfPresent(Int.self, forKey: .page); pages = try c.decodeIfPresent(Int.self, forKey: .pages)
        readAt = try words(.read_at).flatMap(serverDate)
    }

    /// How much is read, once the length is known.
    public var part: Double? { if let page, let n = pages ?? totalPages, n > 0 { min(1, Double(page) / Double(n)) } else { nil } }
}

/// The server's moments, with or without parts of a second.
func serverDate(_ s: String) -> Date? { (try? Date(s, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted))) ?? (try? Date(s, strategy: .iso8601)) }

public struct Shelf: Decodable, Equatable, Sendable {
    public struct Folder: Decodable, Identifiable, Hashable, Sendable { public let id: String, parent_id: String?, name: String }
    public var folders: [Folder], ebooks: [Ebook]
    public init(folders: [Folder] = [], ebooks: [Ebook] = []) { self.folders = folders; self.ebooks = ebooks }

    init(answer: Data) throws { self = try JSONDecoder().decode(Wrapped<Shelf>.self, from: answer).data }

    /// The folders from the top down to this one.
    public func path(to id: String?) -> [Folder] {
        var path: [Folder] = [], next = id
        while let f = folders.first(where: { $0.id == next }), !path.contains(f) { path.insert(f, at: 0); next = f.parent_id }
        return path
    }
    public func folders(in id: String?) -> [Folder] { folders.filter { $0.parent_id == id }.sorted { Self.before($0.name, $1.name) } }
    public func ebooks(in id: String?) -> [Ebook] { ebooks.filter { $0.folder == id }.sorted { Self.before($0.title, $1.title) } }
    /// Every book in a folder and in the folders inside it.
    public func all(under id: String) -> [Ebook] { ebooks.filter { path(to: $0.folder).contains { $0.id == id } } }
    /// The same folders with only some of the books: what is theirs, or what is saved on this phone.
    public func only(_ ids: Set<String>) -> Shelf { Shelf(folders: folders, ebooks: ebooks.filter { ids.contains($0.id) }) }
    /// How many books are in each folder and the folders inside it. A folder without one is not named.
    public var counts: [String: Int] { sums { _ in 1 } }
    /// The same for anything that adds up, such as the space saved books take.
    public func sums(_ of: (Ebook) -> Int) -> [String: Int] {
        let above = Dictionary(folders.map { ($0.id, path(to: $0.id).map(\.id)) }) { a, _ in a }
        return ebooks.reduce(into: [:]) { all, e in let n = of(e); for f in e.folder.flatMap({ above[$0] }) ?? [] { all[f, default: 0] += n } }
    }
    /// What stands on no folder's page: in no folder, or in one that is gone.
    public var loose: [Ebook] { let known = Set(folders.map(\.id)); return ebooks.filter { e in e.folder.map { !known.contains($0) } ?? true }.sorted { Self.before($0.title, $1.title) } }
    /// Every book that is theirs, whatever folder it is in. nil: the server does not say, and then no such choice is shown.
    public var purchased: [Ebook]? { ebooks.contains { $0.isPurchased != nil } ? ebooks.filter { $0.isPurchased == true }.sorted { Self.before($0.title, $1.title) } : nil }
    /// What was opened last, newest first. A book that is locked now is not offered to go on with.
    public var reading: [Ebook] { ebooks.filter { $0.readAt != nil && $0.access != .locked }.sorted { $0.readAt! > $1.readAt! } }
    /// Every word typed is in the title, the author or the subject.
    public func search(_ words: String) -> [Ebook] {
        let parts = words.split(whereSeparator: \.isWhitespace)
        return parts.isEmpty ? [] : ebooks.filter { e in parts.allSatisfy { "\(e.title) \(e.author ?? "") \(e.subject ?? "")".localizedStandardContains($0) } }.sorted { Self.before($0.title, $1.title) }
    }
    /// "Chapter 2" stands before "Chapter 10".
    static func before(_ a: String, _ b: String) -> Bool { a.localizedStandardCompare(b) == .orderedAscending }
}

/// One book, opened.
public struct OpenEbook: Decodable, Equatable, Sendable {
    public struct Chapter: Decodable, Hashable, Sendable { public let page: Int, title: String, level: Int? }
    public var ebook: Ebook, chapters: [Chapter], bookmarks: [Int]
    /// Its words can be searched. A preview is only for reading.
    public let isSearchable: Bool
    /// Its slides, when it is an animated book.
    public let slides: SlideBook?
    private enum Key: String, CodingKey { case chapters, bookmarks, text, animated }
    public init(from d: any Decoder) throws {
        ebook = try Ebook(from: d)
        let c = try d.container(keyedBy: Key.self)
        chapters = try c.decodeIfPresent([Chapter].self, forKey: .chapters) ?? []; bookmarks = try c.decodeIfPresent([Int].self, forKey: .bookmarks) ?? []
        slides = try c.decodeIfPresent(SlideBook.self, forKey: .animated)
        isSearchable = try ["all", "some"].contains(c.decodeIfPresent(String.self, forKey: .text) ?? "")
    }
    public init(answer: Data) throws { self = try JSONDecoder().decode(Wrapped<OpenEbook>.self, from: answer).data }
    /// The chapter a page belongs to.
    public func chapter(at page: Int) -> Chapter? { chapters.filter { $0.page <= page }.max { $0.page < $1.page } }
}

extension Shelf {
    /// Made up, for pictures and tests: every way a book can stand on the shelf.
    public static let madeUp: Shelf = {
        func book(_ id: String, _ title: String, _ subject: String, _ access: String, _ more: String = "", folder: String? = nil) -> String { #"{"id":"\#(id)","title":"\#(title)","subject":"\#(subject)","access":"\#(access)","format":"pdf","author":"Spectrelo","folder_id":\#(folder.map { "\"\($0)\"" } ?? "null"),"bytes":9,"version":"1"\#(more)}"# }
        let books = [
            book("u1", "Waves, a made-up book", "Physics", "full", #","may_keep":true,"total_pages":96,"page":41,"pages":96,"read_at":"2026-12-28T10:00:00Z""#),
            book("u2", "A made-up book with a very long title that does not fit on two lines of its cover", "Physics", "full", #","total_pages":310"#),
            book("u3", "Light, a made-up sample", "Physics", "preview", #","preview_pages":5,"total_pages":104,"page":2,"pages":5,"read_at":"2026-12-27T10:00:00Z""#),
            book("u4", "Heat, made up", "Physics", "locked", #","total_pages":88,"comes_with":{"id":"b","title":"A made-up batch"}"#),
            book("u5", "রাসায়নিক বন্ধন (নমুনা)", "রসায়ন", "full", #","total_pages":92"#),
            book("u7", "Moving waves, an animated book", "Physics", "full", #","total_pages":7,"page":2,"pages":7,"read_at":"2026-12-26T10:00:00Z""#).replacingOccurrences(of: #""format":"pdf""#, with: #""format":"animated""#),
            book("u8", "Moving waves, an animated sample", "Physics", "preview", #","preview_pages":3,"total_pages":7"#).replacingOccurrences(of: #""format":"pdf""#, with: #""format":"animated""#),
            book("u6", "كتاب تجريبي", "Economics", "locked"),
        ] + (1...48).map { book("p\($0)", "Practice paper \($0), made up", $0 % 2 == 0 ? "Physics" : "Chemistry", "full", $0 == 3 ? #","page":4,"pages":12"# : $0 <= 2 ? #","may_keep":true,"total_pages":12"# : #","total_pages":12"#, folder: $0 <= 30 ? "f2" : "f3") }
        let folders = #"{"id":"f1","parent_id":null,"name":"Made-up revision batch"},{"id":"f2","parent_id":"f1","name":"Physics papers"},{"id":"f3","parent_id":"f1","name":"Chemistry papers"},{"id":"f4","parent_id":null,"name":"Nothing in it yet"}"#
        let told = books.enumerated().map { n, b in String(b.dropLast()) + #","yours":\#(["u1", "u5", "u7"].contains { b.contains(#""id":"\#($0)""#) } || (8...11).contains(n))}"# }
        return try! Shelf(answer: Data(#"{"data":{"folders":[\#(folders)],"ebooks":[\#(told.joined(separator: ","))]}}"#.utf8))
    }()
}

extension API {
    func shelfAnswer(token: String) async throws -> Data { try await send(request("GET", "ebooks", token: token)) }
    public func shelf(token: String) async throws -> Shelf { try await Shelf(answer: shelfAnswer(token: token)) }
    public func ebook(_ id: String, token: String) async throws -> OpenEbook { do { return try await OpenEbook(answer: ebookAnswer(id, token: token)) } catch is DecodingError { throw APIError.unreadable(status: 200) } }
    public func ebookAnswer(_ id: String, token: String) async throws -> Data { try await send(request("GET", "ebooks/\(id)", token: token)) }
    public func cover(_ e: Ebook, token: String) async throws -> Data { try await send(request("GET", "ebooks/\(e.id)/cover", token: token, query: ["v": e.cover])) }
    /// The place, and the bookmarks only when they changed: without them the server keeps its own.
    public func keepPlace(_ id: String, page: Int, pages: Int?, bookmarks: [Int]? = nil, token: String) async throws {
        var body: [String: any Sendable] = ["page": page]
        if let pages { body["pages"] = pages }
        if let bookmarks { body["bookmarks"] = Array(Set(bookmarks)).sorted() }
        _ = try await send(request("PUT", "ebooks/\(id)/progress", token: token, body: body))
    }
    /// A book's file, asked for in pieces of the version the student began with.
    public func pieces(of e: Ebook, token: String) throws -> Pieces { Pieces(try request("GET", "ebooks/\(e.id)/file", token: token, query: ["v": e.version]), length: e.bytes, transport: transport) }
}
