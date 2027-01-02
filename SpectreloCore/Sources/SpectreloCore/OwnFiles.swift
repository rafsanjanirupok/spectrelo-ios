import Foundation

/// A PDF, an EPUB or a book's address the student added on their own. Only they see it.
public struct OwnFile: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case pdf, epub, link, other }
    public enum State: Equatable, Sendable { case ready, working, locked, protected, broken, failed }
    public struct Subject: Decodable, Equatable, Sendable { public let id: String, name: String }
    public let id: String, kind: Kind, course: Subject?, chapter: Subject?, link: URL?, state: State
    public var title: String
    /// The file as it is now: a newer one gets a new id and number.
    public let version: Int, versionID: String?, bytes: Int, hasText: Bool
    /// A PDF whose pages are mostly pictures, as far as the server knows: their words can be read on the phone.
    public let isScan: Bool
    public var pages: Int?, page: Int?, progress: Double, readAt: Date?
    /// The place in an EPUB, in the words the website uses for it.
    public var cfi: String?

    enum Keys: String, CodingKey { case id, title, kind, course, topic, current, position; case free = "catalog_source_id", link = "origin_url", version = "current_version" }
    private struct Current: Decodable {
        let id: String, bytes: Int?, pages: Int?, status: String?, failure: String?, text: Bool?, more: More?
        struct More: Decodable { let text: Int?, read: Read?, sections: Int?; struct Read: Decodable { let pages: Int? }; enum CodingKeys: String, CodingKey { case sections; case text = "text_pages", read = "ocr" }
            init(from d: any Decoder) throws { let c = try? d.container(keyedBy: CodingKeys.self); text = try? c?.decode(Int.self, forKey: .text); read = try? c?.decode(Read.self, forKey: .read); sections = try? c?.decode(Int.self, forKey: .sections) } // an empty one comes as a list
        }
        enum CodingKeys: String, CodingKey { case id, bytes, status; case pages = "page_count", failure = "failure_code", text = "has_text_layer", more = "metadata" }
    }
    private struct Position: Decodable { let version: String?, page: Int?, cfi: String?, progress: Double?, at: String?; enum CodingKeys: String, CodingKey { case page, cfi, progress; case version = "source_version_id", at = "updated_at" } }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Keys.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
        kind = switch try c.decode(String.self, forKey: .kind) { case "pdf": .pdf; case "epub": .epub; case "link": .link; default: .other }
        course = try? c.decode(Subject.self, forKey: .course); chapter = try? c.decode(Subject.self, forKey: .topic); version = (try? c.decode(Int.self, forKey: .version)) ?? 0
        link = (try? c.decode(String.self, forKey: .link)).flatMap { URL(string: $0) }.flatMap { ["http", "https"].contains($0.scheme?.lowercased()) ? $0 : nil }
        let now = try? c.decode(Current.self, forKey: .current), at = try? c.decode(Position.self, forKey: .position)
        versionID = now?.id; bytes = now?.bytes ?? 0; pages = now?.pages ?? (kind == .epub ? now?.more?.sections : nil); // an EPUB counts its sections
         hasText = now?.text == true || (now?.more?.text ?? 0) > 0 || (now?.more?.read?.pages ?? 0) > 0
        let free = (try? c.decodeIfPresent(String.self, forKey: .free)) ?? nil, printed: Bool
        if let t = now?.more?.text, let n = now?.pages, n > 0 { printed = t > 0 && Double(t) >= Double(n) * 0.8 } else { printed = now?.text == true }
        isScan = kind == .pdf && free == nil && now?.status == "ready" && (now?.failure == nil || now?.failure == "password_protected") && !printed
        state = switch (now?.status, now?.failure) {
        case ("processing", _): .working
        case (_, "password_protected"): .locked
        case (_, "drm_protected"): .protected
        case (_, "corrupt"), (_, "unsupported"): .broken
        case ("ready", nil): .ready
        default: .failed
        }
        // The place in an older file says nothing about this one.
        let same = at?.version == nil || at?.version == now?.id
        page = same ? at?.page : nil; cfi = same ? at?.cfi : nil; progress = same ? at?.progress ?? 0 : 0; readAt = at?.at.flatMap(serverDate)
    }
    /// The app opens PDFs. A locked one asks for its password.
    public var opensPages: Bool { kind == .pdf && (state == .ready || state == .locked) && versionID != nil && bytes > 0 }
    /// An EPUB has words that flow, and a reader of its own.
    public var opensWords: Bool { kind == .epub && state == .ready && versionID != nil && bytes > 0 }
    public var opens: Bool { opensPages || opensWords }
}

extension OwnFile: Hashable { public func hash(into h: inout Hasher) { h.combine(id) } }

/// One thing the app cannot read never empties the list.
struct Lenient<T: Decodable>: Decodable { let value: T?; init(from d: any Decoder) throws { value = try? T(from: d) } }

/// What a new file belongs to.
public struct FilePlace: Equatable, Sendable {
    public var course: String?, chapter: String?, lecture: String?
    /// The file becomes the syllabus of its course.
    public var isSyllabus = false
    public init(course: String? = nil, chapter: String? = nil, lecture: String? = nil, isSyllabus: Bool = false) { self.isSyllabus = isSyllabus; self.course = course; self.chapter = chapter; self.lecture = lecture }
    var fields: [(String, String)] { [("course_id", course), ("topic_id", chapter), ("lecture_id", lecture), ("syllabus", isSyllabus ? "1" : nil)].compactMap { n, v in v.map { (n, $0) } } }
}

extension API {
    public func ownFiles(token: String) async throws -> [OwnFile] { try await read(Wrapped<[Lenient<OwnFile>]>.self, request("GET", "sources", token: token)).data.compactMap(\.value) }
    /// Asked for piece by piece; each time the server sends the reader on to a short-lived address, without the sign-in.
    public func pieces(of f: OwnFile, token: String) throws -> Pieces { Pieces(try request("GET", "sources/\(f.id)/versions/\(f.version)/file", token: token), length: f.bytes, transport: transport) }
    public func add(_ file: UploadForm.File, title: String?, place: FilePlace = FilePlace(), token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> OwnFile {
        let data = try await upload(UploadForm(fields: (title.map { [("title", String($0.prefix(255)))] } ?? []) + place.fields, files: [file]), to: "sources", token: token, progress: progress)
        do { return try JSONDecoder().decode(Wrapped<OwnFile>.self, from: data).data } catch { throw APIError.unreadable(status: 201) }
    }
    /// A newer version of a file that is there: its marks stay with the old one until they are moved.
    public func renew(_ f: OwnFile, with file: UploadForm.File, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> OwnFile {
        let data = try await upload(UploadForm(fields: [], files: [file]), to: "sources/\(f.id)/versions", token: token, progress: progress)
        do { return try JSONDecoder().decode(Wrapped<OwnFile>.self, from: data).data } catch { throw APIError.unreadable(status: 201) }
    }
    /// Its name, and the subject and chapter it stands under.
    public func change(file id: String, title: String, course: String?, chapter: String?, token: String) async throws { _ = try await send(request("PATCH", "sources/\(id)", token: token, body: ["title": title, "course_id": course ?? NSNull() as any Sendable, "topic_id": chapter ?? NSNull() as any Sendable])) }
    /// A book that stands somewhere on the internet: only its address is kept.
    public func addLink(_ title: String, _ address: String, course: String?, token: String) async throws { _ = try await send(request("POST", "sources/link", token: token, body: ["title": title, "url": address, "course_id": course ?? NSNull() as any Sendable])) }
    public func awayFiles(token: String) async throws -> [AwayThing] { try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", "sources", token: token, query: ["include_archived": "1"])).data.all.filter(\.isAway) }
    public func put(file id: String, away: Bool, token: String) async throws { _ = try await send(request("POST", "sources/\(id)/\(away ? "archive" : "unarchive")", token: token)) }
    /// To the trash, and back out of it.
    public func trash(file id: String, token: String) async throws { _ = try await send(request("DELETE", "sources/\(id)", token: token)) }
    public func restore(file id: String, token: String) async throws { _ = try await send(request("POST", "sources/\(id)/restore", token: token)) }
    public func keepPlace(file: OwnFile, page: Int, of pages: Int, token: String) async throws {
        guard let v = file.versionID else { return }
        _ = try await send(request("PUT", "sources/\(file.id)/position", token: token, body: ["source_version_id": v, "page": page, "progress": min(1, Double(page) / Double(max(1, pages)))]))
    }
    public func search(_ f: OwnFile, for words: String, token: String) async throws -> BookHits { try await read(BookHits.self, request("GET", "sources/\(f.id)/search", token: token, query: ["q": String(words.prefix(100))])) }
}
