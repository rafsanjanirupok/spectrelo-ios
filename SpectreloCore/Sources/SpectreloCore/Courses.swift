import Foundation

/// A teacher's course the student is in.
public struct Course: Decodable, Identifiable, Hashable, Sendable {
    public struct Section: Decodable, Hashable, Sendable { public let id: String, title: String }
    public struct Count: Decodable, Hashable, Sendable { public let total: Int, done: Int; public init(total: Int, done: Int) { self.total = total; self.done = done } }
    /// Why its lessons are closed to this student, when they are.
    public enum Lock: Hashable, Sendable { case waiting, ended, comesWith(String) }

    public let id: String, title: String, subject: String?, about: String?, tutor: String?
    public let isOpen: Bool, lock: Lock?, until: Date?, sections: [Section], hasTalk: Bool
    /// Its questions and answers are on; or they were switched off and what was asked can still be read.
    public let asksQuestions: Bool, keepsQuestions: Bool
    /// Its tutor lets students keep files and videos outside the app.
    public let maySave: Bool
    /// The batch it belongs to, when it is the home of one.
    public let batch: String?
    /// It has a price: whoever leaves waits for the tutor again.
    public let isPaid: Bool
    /// The student runs or helps to run it: their own progress says nothing then.
    public let runs: Bool
    /// The student is its tutor now, on the server's word; or an assistant of the tutor.
    public let teaches: Bool, helps: Bool
    public var lessons: Count?

    private enum Key: String, CodingKey { case id, name, department, description, tutor_name, has_access, access_state, access_until, comes_with, my_role, talk, lessons, lesson_sections, questions_on, questions_kept, video_downloads, batch, price, helps }
    private struct Giver: Decodable { let title: String }
    private struct Home: Decodable { let id: String }
    private struct Something: Decodable { init(from d: any Decoder) throws {} }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func words(_ k: Key) throws -> String? { try c.decodeIfPresent(String.self, forKey: k).flatMap { $0.isEmpty ? nil : $0 } }
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .name)
        subject = try words(.department); about = try words(.description); tutor = try words(.tutor_name)
        isOpen = try c.decodeIfPresent(Bool.self, forKey: .has_access) ?? false
        lock = isOpen ? nil : try c.decodeIfPresent(Giver.self, forKey: .comes_with).map { .comesWith($0.title) } ?? (words(.access_state) == "ended" ? .ended : .waiting)
        until = try words(.access_until).flatMap(serverDate); sections = try c.decodeIfPresent([Section].self, forKey: .lesson_sections) ?? []
        runs = try words(.my_role).map { $0 != "member" } ?? false; teaches = try words(.access_state) == "runs"; helps = (try? c.decodeIfPresent(Bool.self, forKey: .helps)) ?? false
        func says(_ k: Key, _ usual: Bool) throws -> Bool { try c.decodeIfPresent(Bool.self, forKey: k) ?? usual }
        let talks = try says(.talk, true), asks = try says(.questions_on, true)
        hasTalk = talks; asksQuestions = talks && asks; keepsQuestions = try talks && !asks && says(.questions_kept, false); maySave = try runs || says(.video_downloads, false)
        batch = (try? c.decodeIfPresent(Home.self, forKey: .batch))?.id; isPaid = (try? c.decodeIfPresent(Something.self, forKey: .price)) != nil
        lessons = try c.decodeIfPresent(Count.self, forKey: .lessons)
    }
}

public struct Lesson: Decodable, Identifiable, Hashable, Sendable {
    public enum Video: Hashable, Sendable {
        case none
        /// The course's own: read in pieces with the sign-in.
        case own(bytes: Int)
        /// A film on another machine, played by the app.
        case link(URL)
        /// YouTube, Vimeo or Google Drive: only in their own player.
        case theirs(Host, URL)
        /// Something this app does not know.
        case unknown
    }
    public enum Host: String, Hashable, Sendable, CaseIterable { case youtube = "https://www.youtube-nocookie.com/embed/", vimeo = "https://player.vimeo.com/video/", drive = "https://drive.google.com/file/d/"
        public var name: String { switch self { case .youtube: "YouTube"; case .vimeo: "Vimeo"; case .drive: "Google Drive" } }
    }
    public struct File: Decodable, Identifiable, Hashable, Sendable {
        public let id: String, title: String, mime: String, size: Int, note: String?
        /// A page somewhere else. Only an address whose machine is the one the server named.
        public let link: URL?, host: String?, isLink: Bool
        private enum Key: String, CodingKey { case id, title, name, mime, size, kind, url, host, note }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            id = try c.decode(String.self, forKey: .id); mime = try c.decodeIfPresent(String.self, forKey: .mime) ?? ""; size = try c.decodeIfPresent(Int.self, forKey: .size) ?? 0
            title = try c.decodeIfPresent(String.self, forKey: .title).flatMap { $0.isEmpty ? nil : $0 } ?? c.decodeIfPresent(String.self, forKey: .name) ?? ""
            note = try c.decodeIfPresent(String.self, forKey: .note).flatMap { $0.isEmpty ? nil : $0 }; isLink = try c.decodeIfPresent(String.self, forKey: .kind) == "link"
            let h = try c.decodeIfPresent(String.self, forKey: .host), u = try c.decodeIfPresent(String.self, forKey: .url).flatMap(URL.init(string:))
            host = h; link = u.flatMap { ["https", "http"].contains($0.scheme?.lowercased()) && $0.host()?.lowercased() == h?.lowercased() ? $0 : nil }
        }
    }

    public let id: String, title: String, video: Video, section: String?, picture: String?, seconds: Int?, isDraft: Bool, files: Int
    public var isDone: Bool, resumeAt: Double, percent: Int?
    /// The student's own name and email stand small over the video.
    public let watermark: Bool
    /// Only on a lesson that was opened.
    public let body: String?, resources: [File]

    private enum Key: String, CodingKey { case id, title, published_at, video_kind, video_url, video_embed, video_size, duration_seconds, section_id, thumbnail_url, done, resume_at, percent, file_count, link_count, body, files, watermark }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        watermark = try c.decodeIfPresent(Bool.self, forKey: .watermark) ?? false
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
        isDraft = try c.decodeIfPresent(String.self, forKey: .published_at) == nil
        let address = try c.decodeIfPresent(String.self, forKey: .video_url), embed = try c.decodeIfPresent(String.self, forKey: .video_embed)
        video = switch try c.decodeIfPresent(String.self, forKey: .video_kind) ?? "none" {
        case "none": .none
        case "upload": .own(bytes: try c.decodeIfPresent(Int.self, forKey: .video_size) ?? 0)
        case "file": address.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? .link($0) : nil } ?? .unknown
        case "embed": Self.theirs(embed)
        default: .unknown
        }
        section = try c.decodeIfPresent(String.self, forKey: .section_id); picture = try c.decodeIfPresent(String.self, forKey: .thumbnail_url)
        seconds = try c.decodeIfPresent(Int.self, forKey: .duration_seconds)
        files = try (c.decodeIfPresent(Int.self, forKey: .file_count) ?? 0) + (c.decodeIfPresent(Int.self, forKey: .link_count) ?? 0)
        isDone = try c.decodeIfPresent(Bool.self, forKey: .done) ?? false; resumeAt = try c.decodeIfPresent(Double.self, forKey: .resume_at) ?? 0
        percent = try c.decodeIfPresent(Double.self, forKey: .percent).map { min(100, max(0, Int($0.rounded()))) }
        body = try c.decodeIfPresent(String.self, forKey: .body).flatMap { $0.isEmpty ? nil : $0 }; resources = try c.decodeIfPresent([File].self, forKey: .files) ?? []
    }
    /// Only the three players the server names, and only at their own addresses.
    static func theirs(_ s: String?) -> Video {
        guard let s, let host = Host.allCases.first(where: { s.hasPrefix($0.rawValue) }), s.count > host.rawValue.count, let u = URL(string: s) else { return .unknown }
        return .theirs(host, u)
    }
}

/// Lessons under their headings, in the course's order. Those without a heading come first; a heading with nothing under it is left out.
public func lessonsBySection(_ all: [Lesson], _ sections: [Course.Section]) -> [(section: Course.Section?, lessons: [Lesson])] {
    let known = Set(sections.map(\.id))
    return ([(nil, all.filter { !known.contains($0.section ?? "") })] + sections.map { s in (s, all.filter { $0.section == s.id }) }).filter { !$0.1.isEmpty }
}

public struct Talk: Decodable, Equatable, Sendable {
    public struct Comment: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, body: String, author: String?, isMine: Bool, mayRemove: Bool, at: Date?
        public var likes: Int, isLiked: Bool
        private enum Key: String, CodingKey { case id, body, author, mine, may_remove, likes, liked, created_at }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            id = try c.decode(String.self, forKey: .id); body = try c.decode(String.self, forKey: .body); author = try c.decodeIfPresent(String.self, forKey: .author)
            isMine = try c.decodeIfPresent(Bool.self, forKey: .mine) ?? false; mayRemove = try c.decodeIfPresent(Bool.self, forKey: .may_remove) ?? false
            likes = try c.decodeIfPresent(Int.self, forKey: .likes) ?? 0; isLiked = try c.decodeIfPresent(Bool.self, forKey: .liked) ?? false
            at = try c.decodeIfPresent(String.self, forKey: .created_at).flatMap(serverDate)
        }
    }
    public var comments: [Comment], likes: Int, isLiked: Bool, total: Int
    private struct Meta: Decodable { let likes: Int, liked: Bool, total: Int }
    private enum Key: String, CodingKey { case data, meta }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), m = try c.decode(Meta.self, forKey: .meta)
        comments = try c.decode([Comment].self, forKey: .data); likes = m.likes; isLiked = m.liked; total = m.total
    }
}
public struct Likes: Decodable, Equatable, Sendable { public let likes: Int, liked: Bool; public init(likes: Int, liked: Bool) { self.likes = likes; self.liked = liked } }
public enum ReportReason: String, CaseIterable, Sendable { case spam, abuse, wrong, other }

/// A lesson's file, opened: what kind it is, and an address for ten minutes.
public struct OpenFile: Decodable, Equatable, Sendable {
    public let id: String, title: String, kind: String, size: Int, name: String, mime: String; let url: String
    /// Only where saving is allowed.
    let saves: String?
    public var maySave: Bool { saves != nil }
    private enum Key: String, CodingKey { case id, title, kind, size, name, mime, url, download_url }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); kind = try c.decode(String.self, forKey: .kind); size = try c.decodeIfPresent(Int.self, forKey: .size) ?? 0
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? title; mime = try c.decodeIfPresent(String.self, forKey: .mime) ?? ""; url = try c.decode(String.self, forKey: .url); saves = try c.decodeIfPresent(String.self, forKey: .download_url)
    }
    /// A name a file can have on this phone: never a path.
    public var fileName: String { let n = name.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ")); return n.isEmpty ? "file" : String(n.suffix(120)) }
}

// MARK: What was watched

/// Tells the server what was really played. It counts one report as one unbroken stretch, so every jump ends a stretch, and
/// a report that did not arrive waits its turn: sent late and in order it still counts.
public struct WatchLog: Equatable, Sendable {
    public struct Stretch: Equatable, Sendable { public let position: Double, duration: Double, played: Double }
    public private(set) var waiting: [Stretch] = []
    private var last: Double?, played = 0.0, duration = 0.0, said: Double?
    public init() {}

    /// The player is at `t`. Called about twice a second while it plays, and once after a jump.
    public mutating func at(_ t: Double, of d: Double, rate: Double = 1) {
        guard t.isFinite, d.isFinite, d >= 1 else { return }
        if let last {
            let step = t - last
            if step >= 0, step < 2 * max(1, rate) { played += step } else { cut() }
        } else { said = t }
        duration = d; last = t
        if played >= 110 { cut() } // one report covers two minutes at most
    }
    /// Ends the stretch: every 15 seconds, at a pause and on leaving. Nothing new, nothing said.
    public mutating func cut() {
        guard let last, duration >= 1, played > 0 || said != last else { return }
        waiting.append(Stretch(position: min(last, duration), duration: duration, played: min(120, played)))
        if waiting.count > 60 { waiting.removeFirst() }
        played = 0; said = last
    }
    public mutating func sent(_ s: Stretch) { if waiting.first == s { waiting.removeFirst() } }
}
public struct Watched: Decodable, Equatable, Sendable { public let done: Bool, position: Double, percent: Double? }

extension API {
    private func at(_ course: String, _ lesson: String) -> String { "spaces/\(course)/lessons/\(lesson)" }
    /// Classes come in the same answer and are left out here.
    public func courses(token: String) async throws -> [Course] {
        struct Row: Decodable { let course: Course?
            init(from d: any Decoder) throws { struct Kind: Decodable { let type: String }; course = try Kind(from: d).type == "course" ? Course(from: d) : nil }
        }
        return try await read(Wrapped<[Row]>.self, request("GET", "spaces", token: token)).data.compactMap(\.course)
    }
    /// Drafts are seen only by whoever runs the course, and that work is not in the app.
    public func lessons(of course: String, token: String) async throws -> [Lesson] { try await read(Wrapped<[Lesson]>.self, request("GET", "spaces/\(course)/lessons", token: token)).data.filter { !$0.isDraft } }
    public func lesson(_ id: String, of course: String, token: String) async throws -> Lesson { try await read(Wrapped<Lesson>.self, request("GET", at(course, id), token: token)).data }
    public func setDone(_ on: Bool, _ id: String, of course: String, token: String) async throws -> Lesson { try await read(Wrapped<Lesson>.self, request(on ? "POST" : "DELETE", at(course, id) + "/done", token: token)).data }
    public func watched(_ s: WatchLog.Stretch, _ id: String, of course: String, token: String) async throws -> Watched {
        try await read(Wrapped<Watched>.self, request("POST", at(course, id) + "/progress", token: token, body: ["position": s.position, "duration": s.duration, "played": s.played])).data
    }

    private struct Link: Decodable { let url: String, download_url: String? }
    /// The link is signed, so it is used exactly as it came; it runs out after ten minutes, long before a lesson ends.
    private func signed(_ link: String, _ token: String) throws -> URLRequest { var r = try open(link); r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); return r }
    public func video(of id: String, bytes: Int, course: String, token: String) async throws -> Pieces {
        let new: @Sendable () async throws -> URLRequest = { try await signed(read(Wrapped<Link>.self, request("GET", at(course, id) + "/video", token: token)).data.url, token) }
        return Pieces(try await new(), length: bytes, transport: transport, fresh: new)
    }
    public func open(file: String, of course: String, token: String) async throws -> OpenFile { try await read(Wrapped<OpenFile>.self, request("GET", "spaces/\(course)/files/\(file)/open", token: token)).data }
    public func pieces(of f: OpenFile, course: String, token: String) throws -> Pieces {
        Pieces(try signed(f.url, token), length: f.size, transport: transport) { try await signed(open(file: f.id, of: course, token: token).url, token) }
    }
    public func bytes(of f: OpenFile, token: String) async throws -> Data { try await send(signed(f.url, token)) }
    /// A copy to keep, put into a folder of its own for the system's share sheet. The server says no when saving is off.
    public func copy(of f: OpenFile, token: String) async throws -> URL {
        guard let link = f.saves else { throw APIError.refused(status: 403, nil) } // never from the address it is read at
        return try await keep(signed(link, token), as: f.fileName)
    }
    /// A lesson's own film to keep, only while the tutor allows it.
    public func copy(ofLesson l: Lesson, course: String, token: String) async throws -> URL {
        guard let link = try await read(Wrapped<Link>.self, request("GET", at(course, l.id) + "/video", token: token)).data.download_url else { throw APIError.refused(status: 403, nil) }
        return try await keep(signed(link, token), as: String(l.title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(100)) + ".mp4")
    }
    private func keep(_ r: URLRequest, as name: String) async throws -> URL {
        try? FileManager.default.removeItem(at: FileManager.default.temporaryDirectory.appending(path: "copies")) // the one before was handed on
        let folder = FileManager.default.temporaryDirectory.appending(path: "copies/\(UUID().uuidString)"), file = folder.appending(path: name)
        let from = try await downloader(r); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try FileManager.default.moveItem(at: from, to: file); return file
    }
    /// The whole book as a PDF, only where its seller allows it.
    public func copy(of e: Ebook, token: String) async throws -> URL {
        try await keep(request("GET", "ebooks/\(e.id)/download", token: token), as: String(e.title.replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: CharacterSet(charactersIn: ". ")).prefix(100)) + ".pdf")
    }
    public func picture(of l: Lesson, token: String) async throws -> Data { try await send(signed(l.picture ?? "", token)) }

    public func talk(_ id: String, of course: String, token: String) async throws -> Talk { try await read(Talk.self, request("GET", at(course, id) + "/comments", token: token)) }
    public func say(_ words: String, _ id: String, of course: String, token: String) async throws -> Talk.Comment { try await read(Wrapped<Talk.Comment>.self, request("POST", at(course, id) + "/comments", token: token, body: ["body": words])).data }
    public func unsay(_ comment: String, _ id: String, of course: String, token: String) async throws { _ = try await send(request("DELETE", at(course, id) + "/comments/\(comment)", token: token)) }
    /// The lesson itself, or one comment under it.
    public func like(_ on: Bool, comment: String? = nil, _ id: String, of course: String, token: String) async throws -> Likes {
        try await read(Wrapped<Likes>.self, request(on ? "PUT" : "DELETE", at(course, id) + (comment.map { "/comments/\($0)" } ?? "") + "/like", token: token)).data
    }
    public func report(comment: String, _ why: ReportReason, note: String?, _ id: String, of course: String, token: String) async throws {
        var body: [String: any Sendable] = ["reason": why.rawValue]; if let note, !note.isEmpty { body["note"] = note }
        _ = try await send(request("POST", at(course, id) + "/comments/\(comment)/report", token: token, body: body))
    }
}
