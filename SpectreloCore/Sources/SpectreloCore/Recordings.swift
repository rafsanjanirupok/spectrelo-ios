import Foundation

/// A lecture recorded or brought in by the student: the sound, its text line by line, and notes at a moment.
public struct Recording: Decodable, Identifiable, Equatable, Sendable {
    public static let mostBytes = 200 << 20, mostTitle = 200, mostNote = 5000, mostLine = 2000, speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2]
    public static let languages = ["en", "bn", "ar"]
    public struct Line: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, start: Double, end: Double, text: String, first: String?, sureness: Double?
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); start = c.get("start") ?? 0; end = c.get("end") ?? 0; text = c.get("text") ?? ""; first = c.get("original_text"); sureness = c.get("confidence") }
        /// Worth listening to again.
        public var isUnsure: Bool { first == nil && (sureness ?? 1) < 0.5 }
    }
    public struct Note: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, at: Double, words: String
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); at = c.get("at") ?? 0; words = c.get("body") ?? "" }
    }
    /// Text being made by a company, in pieces: it goes on where it stopped.
    public struct Job: Decodable, Equatable, Sendable {
        public enum Way: String, Sendable { case whole, server, device }
        public let way: Way, language: String?, done: Int, all: Int, seconds: Int, company: String?
        public init(from d: any Decoder) throws { let c = try d.plan(); way = c.get("mode").flatMap(Way.init) ?? .server; language = c.get("language"); done = c.get("chunks_done") ?? 0; all = max(1, c.get("chunks_total") ?? 1); seconds = c.get("chunk_seconds") ?? 600; company = c.get("confirmed_provider") }
    }
    private struct Named: Decodable { let id: String, name: String }
    private struct Text: Decodable { let method: String?, language: String?, company: String?, lines: Int; init(from d: any Decoder) throws { let c = try d.plan(); method = c.get("method"); language = c.get("language"); company = c.get("provider_label"); lines = c.get("segments_count") ?? 0 } }
    public enum Origin: Equatable, Sendable { case company(String), phone, file }
    public let id: String, title: String, isOwn: Bool, type: String, bytes: Int, seconds: Double?, position: Double
    public let course: String?, courseName: String?, textBy: Origin?, language: String?, lineCount: Int, noteCount: Int, isAsked: Bool, isAway: Bool, made: Date?
    public var job: Job?, lines: [Line], notes: [Note]
    public init(from d: any Decoder) throws {
        let c = try d.plan(), t: Text? = c.get("transcript"), s: Named? = c.get("course")
        id = try c.must("id"); title = c.get("title") ?? ""; isOwn = c.get("origin") == "recording"; type = c.get("mime") ?? ""; bytes = c.get("bytes") ?? 0; seconds = c.get("duration_seconds"); position = c.get("position_seconds") ?? 0
        course = s?.id ?? c.get("course_id"); courseName = s?.name
        textBy = switch t?.method { case "cloud": .company(t?.company ?? ""); case "device": .phone; case "import": .file; default: nil }
        language = t?.language; lineCount = t?.lines ?? 0; noteCount = c.get("notes_count") ?? 0; isAsked = c.get("in_assistant") ?? false
        isAway = (c.get("archived_at") as String?) != nil; made = (c.get("created_at") as String?).flatMap(serverDate)
        job = c.get("transcript_job"); lines = c.list("segments"); notes = c.list("notes")
    }
    /// How much of it was heard, 0 to 1.
    public var heard: Double { guard let s = seconds, s > 0 else { return 0 }; return min(1, position / s) }
    /// Where to go on: the kept place, or the beginning when it was heard to the end.
    public var goesOn: Double { guard let s = seconds else { return position }; return position > s - 5 ? 0 : position }
    public var ending: String { ["audio/mpeg": "mp3", "audio/mp4": "m4a", "audio/aac": "aac", "audio/ogg": "ogg", "audio/wav": "wav", "audio/webm": "webm", "audio/flac": "flac"][type] ?? "m4a" }
    /// The line heard at a moment; it stays through a silence. nil before the first.
    public static func line(at t: Double, in lines: [Line]) -> Int? {
        var lo = 0, hi = lines.count - 1, found: Int?
        while lo <= hi { let mid = (lo + hi) / 2; if lines[mid].start <= t + 0.05 { found = mid; lo = mid + 1 } else { hi = mid - 1 } }
        return found
    }
    /// The lines with every word, whatever accents or vowel signs they carry.
    public static func find(_ words: String, in lines: [Line]) -> [Int] {
        func plain(_ s: String) -> String { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).filter { $0 != "\u{0640}" } }
        let w = plain(words).split(whereSeparator: \.isWhitespace); guard !w.isEmpty else { return [] }
        return lines.indices.filter { i in let t = plain(lines[i].text); return w.allSatisfy { t.contains($0) } }
    }
    public static func clock(_ s: Double) -> String { let n = Int(max(0, s)), h = n / 3600, rest = String(format: "%02d:%02d", n / 60 % 60, n % 60); return h > 0 ? "\(h):\(rest)" : String(format: "%d:%02d", n / 60, n % 60) }
    public static func copy(_ lines: [Line]) -> String { lines.map { "[\(clock($0.start))] \($0.text)" }.joined(separator: "\n") }
}

extension AwayThing { public init(_ r: Recording) { self.init(id: r.id, name: r.title, isAway: r.isAway) } }

/// A line the phone heard, before it is kept.
public struct HeardLine: Equatable, Sendable {
    public let start: Double, end: Double, text: String, sureness: Double?
    public init(start: Double, end: Double, text: String, sureness: Double?) { self.start = start; self.end = end; self.text = text; self.sureness = sureness }
    /// In order, without empty ones and without the same words twice at once.
    public static func tidy(_ all: [HeardLine]) -> [HeardLine] {
        var out: [HeardLine] = []
        for l in all.sorted(by: { $0.start < $1.start }) {
            let t = l.text.split(whereSeparator: \.isWhitespace).joined(separator: " "), s = max(0, l.start)
            if t.isEmpty { continue }
            if let last = out.last, last.text.lowercased() == t.lowercased(), s - last.end < 2 { continue }
            out.append(.init(start: s, end: max(s, l.end), text: String(t.prefix(Recording.mostLine)), sureness: l.sureness.map { min(1, max(0, $0)) }))
        }
        return out
    }
    var body: [String: any Sendable] { ["start": start, "end": end, "text": text, "confidence": orNull(sureness)] }
}

/// What the companies can do for this student today, asked before anything is sent.
public struct TextMakers: Decodable, Equatable, Sendable {
    public struct Company: Decodable, Identifiable, Equatable, Sendable {
        public enum Learns: String, Sendable { case no, yes, unlessRefused = "unless_opted_out", depends }
        public let id: String, name: String, learns: Learns, terms: URL?
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("key"); name = c.get("label") ?? id; learns = c.get("trains_on_data").flatMap(Learns.init) ?? .depends; terms = (c.get("terms_url") as String?).flatMap(URL.init) }
    }
    private struct Cloud: Decodable { let ready: Bool, why: String?, companies: [Company], used: Int, most: Int; init(from d: any Decoder) throws { let c = try d.plan(); ready = c.get("ready") ?? false; why = c.get("detail"); companies = c.list("providers"); used = c.get("seconds_today") ?? 0; most = c.get("seconds_cap") ?? 0 } }
    /// Why it cannot be done now, in the server's words; nil: it can.
    public let isReady: Bool, why: String?, companies: [Company], used: Int, most: Int
    public init(from d: any Decoder) throws { let a: Cloud = try d.plan().must("cloud"); isReady = a.ready; why = a.why; companies = a.companies; used = a.used; most = a.most }
}

/// Sound as a plain file: 16 bits, one channel.
public enum Wave {
    public static func file(_ samples: Data, rate: Int) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); put(UInt32(36 + samples.count)); d.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: "data".utf8); put(UInt32(samples.count)); d.append(samples); return d
    }
}

extension API {
    public func recordings(token: String) async throws -> [Recording] { try await read(Wrapped<PlanRows<Recording>>.self, request("GET", "audio", token: token, query: ["include_archived": "1"])).data.rows }
    public func recording(_ id: String, token: String) async throws -> Recording { try await read(Wrapped<Recording>.self, request("GET", "audio/\(id)", token: token)).data }
    public func add(recording f: UploadForm.File, title: String, course: String?, seconds: Double?, isOwn: Bool, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> Recording {
        var fields = [("title", title), ("origin", isOwn ? "recording" : "upload")]
        if let course { fields.append(("course_id", course)) }
        if let seconds, seconds > 0, seconds < 86_400 { fields.append(("duration_seconds", String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), seconds))) }
        return try JSONDecoder().decode(Wrapped<Recording>.self, from: await upload(.init(fields: fields, files: [f]), to: "audio", token: token, progress: progress)).data
    }
    public func change(recording id: String, title: String, course: String?, token: String) async throws { try await plan("PATCH", "audio/\(id)", ["title": title, "course_id": orNull(course)], token: token) }
    public func ask(recording id: String, _ isOn: Bool, token: String) async throws { try await plan("PATCH", "audio/\(id)", ["in_assistant": isOn], token: token) }
    /// Where it can be heard for the next ten minutes, without a sign-in.
    public func sound(of id: String, token: String) async throws -> URL {
        struct Link: Decodable { let url: String }
        let l = try await read(Wrapped<Link>.self, request("GET", "audio/\(id)/stream", token: token)).data
        guard let u = URL(string: l.url, relativeTo: base)?.absoluteURL else { throw APIError.unreadable(status: 200) }
        return u
    }
    public func fetchSound(_ url: URL) async throws -> URL { var r = URLRequest(url: url); speaks(&r); return try await downloader(r) }
    public func heard(recording id: String, at: Double, of seconds: Double?, token: String) async throws {
        try await plan("PUT", "audio/\(id)/position", ["position_seconds": (max(0, at) * 100).rounded() / 100, "duration_seconds": orNull(seconds.map { ($0 * 100).rounded() / 100 }), "at": Date.now.formatted(.iso8601)], token: token)
    }
    public func note(on id: String, at: Double, _ words: String, token: String) async throws -> Recording.Note { try await read(Wrapped<Recording.Note>.self, request("POST", "audio/\(id)/notes", token: token, body: ["at_seconds": at, "body": words])).data }
    public func change(soundNote id: String, _ words: String, token: String) async throws { try await plan("PATCH", "audio-notes/\(id)", ["body": words], token: token) }
    public func delete(soundNote id: String, token: String) async throws { try await plan("DELETE", "audio-notes/\(id)", token: token) }
    /// nil brings back what the machine heard.
    public func correct(line id: String, _ words: String?, token: String) async throws -> Recording.Line { try await read(Wrapped<Recording.Line>.self, request("PATCH", "audio-segments/\(id)", token: token, body: words.map { ["text": $0] } ?? ["revert": true])).data }
    public func subtitles(of id: String, _ format: String, token: String) async throws -> Data { try await send(request("GET", "audio/\(id)/subtitles", token: token, query: ["format": format])) }
    public func give(subtitles text: String, to id: String, token: String) async throws -> Recording { try await read(Wrapped<Recording>.self, request("POST", "audio/\(id)/subtitles", token: token, body: ["text": text, "language": NSNull()])).data }
    public func keep(lines: [HeardLine], of id: String, language: String, token: String) async throws -> Recording {
        try await read(Wrapped<Recording>.self, slow(request("PUT", "audio/\(id)/transcript", token: token, body: ["method": "device", "language": language, "model": "Apple", "segments": lines.map(\.body)]))).data
    }
    public func deleteText(of id: String, token: String) async throws -> Recording { try await read(Wrapped<Recording>.self, request("DELETE", "audio/\(id)/transcript", token: token)).data }

    public func textMakers(token: String) async throws -> TextMakers { try await read(Wrapped<TextMakers>.self, request("GET", "audio/transcription-options", token: token)).data }
    private struct Begun: Decodable { let job: Recording.Job }
    /// Only after the student said yes to this company.
    public func makeText(of id: String, by company: String, language: String?, afresh: Bool, token: String) async throws -> Recording.Job {
        try await read(Wrapped<Begun>.self, request("POST", "audio/\(id)/transcription", token: token, body: ["confirm_upload": true, "provider": company, "language": orNull(language), "restart": afresh])).data.job
    }
    public struct Piece: Decodable, Sendable { public let job: Recording.Job?, item: Recording?, isDone: Bool; public init(from d: any Decoder) throws { let c = try d.plan(); job = c.get("job"); item = c.get("item"); isDone = c.get("done") ?? false } }
    /// One piece. `cut`: its sound, when the server cannot cut the file itself; `seconds`: how long the whole is.
    public func piece(_ n: Int, of id: String, cut: Data?, seconds: Double?, token: String) async throws -> Piece {
        let path = "audio/\(id)/transcription/chunks"
        guard let cut else { var r = try request("POST", path, token: token, body: ["index": n]); r.timeoutInterval = 300; return try await read(Wrapped<Piece>.self, r).data }
        let f = UploadForm(fields: [("index", "\(n)")] + (seconds.map { [("total_seconds", String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), $0))] } ?? []), files: [.init(field: "chunk", name: "piece-\(n).wav", type: "audio/wav", source: .data(cut))])
        return try JSONDecoder().decode(Wrapped<Piece>.self, from: await upload(f, to: path, token: token) { _ in }).data
    }
    public func stopText(of id: String, token: String) async throws { try await plan("DELETE", "audio/\(id)/transcription", token: token) }
}
