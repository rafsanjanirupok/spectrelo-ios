import CryptoKit
import Foundation
import Network

/// The student's own records on the phone, so that studying goes on without internet: subjects, notes, doubts, tasks, marks,
/// words, links, references and their own questions. The same copy, and the same rules, as the website keeps on a device.
///
/// It stands between the app and the network. With internet every request goes to the server as before. Without it, what can be
/// answered from the copy is, and what is changed waits here and is sent, in order, when the internet is back. Nothing bought
/// (books, batches, exams) is ever in it: the server's feed holds only what the student made.
public actor Pocket {
    public static let shared = Pocket(.applicationSupportDirectory.appending(path: "pocket"))

    /// What the student is told about it.
    public struct News: Equatable, Sendable {
        /// Changes and answers that wait for the internet.
        public var waiting = 0
        /// The last thing was answered from the phone.
        public var isAway = false
        /// Kept beside the server's version, because both were changed.
        public var twins = 0
        /// The server did not take these: their names.
        public var refused: [String] = []
        public init() {}
    }

    struct Row { var version: Int, data: [String: Any] }
    struct Change: Codable { let id: String, type: String, record: String; var isDeletion: Bool, data: Data?, base: Int?, wasSent = false; let name: String }
    struct Parcel: Codable { enum Kind: String, Codable { case session, attempt }; let kind: Kind, key: String; var body: Data }

    static let writable: Set<String> = ["notes", "doubts", "tasks", "assessments", "objectives", "glossary", "resources", "references"]
    /// The server takes the phone's own id for these: asked again after a lost answer, nothing stands there twice.
    static let ownIDs: Set<String> = ["notes", "doubts", "tasks"]

    private let root: URL
    private let clock: @Sendable () -> Date, isThere: @Sendable () -> Bool
    /// Whose copy it is comes first: a request made at the same moment waits for it.
    private nonisolated let door = Door()
    private var owner: String?
    var rows: [String: [String: Row]] = [:]
    private var cursor: String?
    private var pulledAt = Date.distantPast
    private var changes: [Change] = []
    private var parcels: [Parcel] = []
    var sessions: [String: [String: Any]] = [:]
    private var news = News()
    private var listener: (@Sendable (News) -> Void)?
    private var sending: Task<Void, any Error>?

    public init(_ root: URL, now: @escaping @Sendable () -> Date = { .now }, isThere: (@Sendable () -> Bool)? = nil) { self.root = root; clock = now; self.isThere = isThere ?? { Connection.shared.isThere } }

    // MARK: Whose it is

    /// Said without waiting; what is asked after it finds it done.
    public nonisolated func open(for id: String?) { door.then { await self.enter(id) } }
    /// Signing out takes the copy off the phone.
    public nonisolated func close() { door.then { await self.forget() } }
    /// Another student, or nobody: the copy in memory is put down. Files stay under the student's own name until they sign out.
    func enter(_ id: String?) {
        guard id != owner else { return }
        sending?.cancel(); sending = nil
        owner = id; rows = [:]; cursor = nil; pulledAt = .distantPast; changes = []; parcels = []; sessions = [:]; thrown = [:]; news = News()
        if id != nil { load() }
        news.waiting = changes.count + parcels.count; tell()
    }
    func forget() { if let f = folder { try? FileManager.default.removeItem(at: f) }; enter(nil) }
    public func listen(_ l: @escaping @Sendable (News) -> Void) { listener = l; l(news) }
    /// The student has read what was said.
    public func heard() { news.twins = 0; news.refused = []; tell() }
    public var waiting: Int { changes.count + parcels.count }
    private func tell() { listener?(news) }
    private func away(_ on: Bool) { if news.isAway != on { news.isAway = on; tell() } }

    // MARK: Between the app and the network

    public nonisolated func over(_ network: @escaping Transport) -> Transport {
        { r in
            guard let w = Way(r) else { return try await network(r) }
            await self.door.wait()
            guard await self.owner != nil else { return try await network(r) }
            // What waits goes first, or the server would answer with what was before it.
            if await self.waiting > 0 { do { try await self.push(network, like: r) } catch APIError.offline { return try await self.alone(w, r) } catch {} }
            do {
                let (d, s) = try await network(r)
                if (502...504).contains(s), let a = await self.answer(w) { return a }
                await self.took(w, d, s); return (d, s)
            } catch APIError.offline { return try await self.alone(w, r) }
        }
    }
    private func alone(_ w: Way, _ r: URLRequest) throws -> (Data, Int) {
        guard let a = answer(w) else { throw APIError.offline }
        away(true); return a
    }

    /// What the server says now is what the phone knows from here on.
    private func took(_ w: Way, _ d: Data, _ status: Int) {
        away(false)
        guard (200..<300).contains(status) else { return }
        switch (w.method, w.path.count) {
        case ("DELETE", 2) where Self.writable.contains(w.path[0]): rows[w.path[0]]?[w.path[1]] = nil; save(w.path[0])
        case ("POST", 1), ("PATCH", 2), ("PUT", 2):
            guard Self.writable.contains(w.path[0]), let new = Self.object(d)?["data"] as? [String: Any], let id = new["id"] as? String else { return }
            put(w.path[0], id, new)
        case ("GET", 2) where w.path[0] == "practice-sessions" && w.path[1] != "available":
            guard let s = Self.object(d)?["data"] as? [String: Any], s["finished_at"] is NSNull || s["finished_at"] == nil else { sessions[w.path[1]] = nil; saveSessions(); return }
            sessions[w.path[1]] = s; saveSessions()
        default: break
        }
    }
    private func put(_ type: String, _ id: String, _ new: [String: Any]) {
        var data = rows[type]?[id]?.data ?? [:]
        for (k, v) in new where !["course", "topic", "questions", "linked"].contains(k) { data[k] = v }
        if type == "doubts", let q = new["questions"] as? [[String: Any]] { data["question_ids"] = q.compactMap { $0["id"] } }
        rows[type, default: [:]][id] = Row(version: new["version"] as? Int ?? rows[type]?[id]?.version ?? 1, data: data); save(type)
    }

    // MARK: Bringing the copy up to date

    /// Every change since last time. Cheap when nothing changed. `force`: also when it was just done.
    public func refresh(_ api: API, token: String, force: Bool = false) async throws {
        await door.wait()
        guard owner != nil else { return }
        let network = api.transport, me = owner
        let like = try api.request("GET", "sync", token: token)
        if waiting > 0 { try await push(network, like: like) }
        guard force || clock().timeIntervalSince(pulledAt) > 120 else { return }
        var touched: Set<String> = []
        for _ in 0..<200 {
            let (d, s) = try await network(api.request("GET", "sync", token: token, query: ["since": cursor, "limit": "500"]))
            guard owner == me, waiting == 0 else { break } // changed meanwhile: the next time brings it
            guard s == 200, let page = Self.object(d), let all = page["changes"] as? [[String: Any]] else { if s == 422 { cursor = nil }; throw APIError.unreadable(status: s) }
            if page["reset"] as? Bool == true { rows = [:]; touched.formUnion(Self.types) }
            for c in all { if let t = apply(c) { touched.insert(t) } }
            cursor = page["next_cursor"] as? String
            guard page["has_more"] as? Bool == true else { pulledAt = clock(); break }
        }
        for t in touched { save(t) }
        saveState(); away(false)
    }
    static let types = ["terms", "courses", "topics", "questions", "notes", "doubts", "tasks", "assessments", "objectives", "glossary", "resources", "sources", "references"]
    @discardableResult private func apply(_ c: [String: Any]?) -> String? {
        guard let c, let type = c["type"] as? String, Self.types.contains(type), let id = c["id"] as? String else { return nil }
        if c["op"] as? String == "delete" { rows[type]?[id] = nil } else if let d = c["data"] as? [String: Any] { rows[type, default: [:]][id] = Row(version: c["version"] as? Int ?? 1, data: d) }
        return type
    }

    // MARK: Sending what waits

    /// One at a time: whoever asks while it runs waits for the same end.
    private func push(_ network: @escaping Transport, like r: URLRequest) async throws {
        if let sending { return try await sending.value }
        let t = Task { try await self.work(network, r) }; sending = t
        defer { sending = nil }
        try await t.value
    }
    private func work(_ network: Transport, _ like: URLRequest) async throws {
        let me = owner
        func ask(_ path: String, _ body: [String: Any]) async throws -> (Data, Int) {
            guard let u = like.url, let v = u.absoluteString.range(of: "/api/v1/"), let to = URL(string: u.absoluteString[..<v.upperBound] + path) else { throw APIError.offline }
            var r = like; r.url = to; r.httpMethod = "POST"; r.setValue("application/json", forHTTPHeaderField: "Content-Type"); r.setValue(nil, forHTTPHeaderField: "Range")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
            let (d, s) = try await network(r)
            guard owner == me else { throw CancellationError() }
            if s == 401 || s == 419 || s == 426 || s == 429 || s >= 500 { throw APIError.refused(status: s, nil) } // later, nothing is thrown away
            return (d, s)
        }
        while !changes.isEmpty {
            // Two changes of one thing never go together: the second needs the version the first one makes.
            var seen: Set<String> = []; let batch = Array(changes.prefix(50).prefix { seen.insert($0.type + "/" + $0.record).inserted })
            let new = Set(batch.filter { !$0.wasSent }.map(\.id)), hadWay = isThere()
            for i in batch.indices { changes[i].wasSent = true }; saveState()
            let (d, s): (Data, Int)
            do { (d, s) = try await ask("sync", ["mutations": batch.map { ["mutation_id": $0.id, "type": $0.type, "id": $0.record, "op": $0.isDeletion ? "delete" : "upsert", "data": $0.data.flatMap(Self.object) as Any? ?? NSNull(), "base_version": $0.base as Any? ?? NSNull()] as [String: Any] }]) }
            catch APIError.offline where !hadWay && !isThere() { // no way out before and after: it never left, so later words may still join it
                for i in changes.indices where new.contains(changes[i].id) { changes[i].wasSent = false }
                saveState(); throw APIError.offline
            }
            guard s == 200, let results = Self.object(d)?["results"] as? [[String: Any]] else { throw APIError.unreadable(status: s) }
            let said = Dictionary(results.compactMap { r in (r["mutation_id"] as? String).map { ($0, r) } }) { a, _ in a }
            guard batch.contains(where: { said[$0.id] != nil }) else { throw APIError.unreadable(status: s) }
            var touched: Set<String> = []
            for c in batch {
                guard let r = said[c.id] else { continue }
                changes.removeAll { $0.id == c.id }; touched.insert(c.type)
                let server = r["server"] as? [String: Any], isOther = changes.contains { $0.type == c.type && $0.record == c.record }
                switch r["status"] as? String {
                case "applied", "conflict":
                    if !isOther { apply(server) }
                    apply(r["copy"] as? [String: Any])
                    if let v = server?["version"] as? Int { for i in changes.indices where changes[i].type == c.type && changes[i].record == c.record { changes[i].base = v } }
                    if r["status"] as? String == "conflict" { news.twins += 1 }
                default:
                    if !isOther { if server != nil { apply(server) } else if c.base == nil { rows[c.type]?[c.record] = nil } }
                    if !c.isDeletion { news.refused.append(c.name) }
                }
            }
            for t in touched { save(t) }
            settle()
        }
        while let first = parcels.first {
            let several = first.kind == .attempt ? Array(parcels.prefix { $0.kind == .attempt }.prefix(50)) : [first]
            let bodies = several.compactMap { Self.object($0.body) }
            let (_, s) = try await first.kind == .attempt ? ask("attempts", ["attempts": bodies]) : ask("practice-sessions", bodies.first ?? [:])
            if (200..<300).contains(s) || several.count == 1 { let gone = Set(several.map { $0.kind.rawValue + $0.key }); parcels.removeAll { gone.contains($0.kind.rawValue + $0.key) }; if first.kind == .session { sessions[first.key]?["is_local"] = nil } }
            else { // one the server cannot take must not hold back the others
                for p in several { let (_, one) = try await ask("attempts", ["attempts": [Self.object(p.body) ?? [:]]]); _ = one; parcels.removeAll { $0.kind == p.kind && $0.key == p.key }; settle() }
            }
            saveSessions(); settle()
        }
    }
    private func settle() { saveState(); news.waiting = waiting; tell() }

    // MARK: What is changed without internet

    func answer(_ w: Way) -> (Data, Int)? {
        guard cursor != nil else { return nil } // never filled: an empty list would not be true
        if w.path[0] == "practice-sessions" || w.path[0] == "attempts" { return practice(w) }
        if w.method == "GET" { return read(w).flatMap { Self.said($0) } }
        guard let type = w.path.first, Self.writable.contains(type) else { return nil }
        switch (w.method, w.path.count) {
        case ("POST", 1):
            let id = w.body["id"] as? String
            // Without an id of its own a lost answer could make two of it: only when the phone surely has no internet.
            guard id != nil && Self.ownIDs.contains(type) || !isThere() else { return nil }
            return write(type, id ?? UUID().uuidString.lowercased(), w.body, isNew: true)
        case ("PATCH", 2), ("PUT", 2):
            // Ticks have a waiting list of their own, which the day counts with.
            if type == "tasks", Set(w.body.keys) == ["done"] { return nil }
            return rows[type]?[w.path[1]] == nil ? nil : write(type, w.path[1], w.body, isNew: false)
        case ("DELETE", 2):
            let id = w.path[1], old = rows[type]?[id]; guard let old else { return nil }
            let isUnknown = changes.contains { $0.type == type && $0.record == id && $0.base == nil && !$0.wasSent }
            changes.removeAll { $0.type == type && $0.record == id && !$0.wasSent }
            if !isUnknown { changes.append(.init(id: UUID().uuidString.lowercased(), type: type, record: id, isDeletion: true, data: nil, base: old.version, name: Self.name(old.data))) }
            thrown[type + id] = old; rows[type]?[id] = nil; save(type); settle(); return (Data(), 204)
        case ("POST", 3) where w.path[2] == "restore":
            let id = w.path[1]; guard let old = thrown.removeValue(forKey: type + id) else { return nil }
            let was = changes.count; changes.removeAll { $0.type == type && $0.record == id && $0.isDeletion && !$0.wasSent }
            rows[type, default: [:]][id] = old; save(type)
            if changes.count == was { return write(type, id, old.data.filter { !["id", "created_at", "updated_at", "version"].contains($0.key) }, isNew: true) }
            settle(); return Self.said(present(type, old.data))
        default: return nil
        }
    }
    /// Thrown away in this sitting, for the way back.
    private var thrown: [String: Row] = [:]

    private func write(_ type: String, _ id: String, _ given: [String: Any], isNew: Bool) -> (Data, Int)? {
        var sent = given; sent["id"] = nil
        let now = clock().formatted(.iso8601), old = rows[type]?[id]
        var data = old?.data ?? (Self.first[type] ?? [:]).merging(["created_at": now]) { $1 }
        for (k, v) in sent where k != "done" { data[k] = v }
        if type == "tasks", let done = sent["done"] as? Bool { data["done_at"] = done ? data["done_at"] as? String ?? now : NSNull() }
        if type == "doubts", let s = sent["status"] as? String, s != old?.data["status"] as? String { data["resolved_at"] = s == "resolved" ? now : NSNull() }
        data["id"] = id; data["updated_at"] = now
        rows[type, default: [:]][id] = Row(version: old?.version ?? 0, data: data); save(type)
        // Several changes of one thing are one, unless the first is on its way.
        if let i = changes.lastIndex(where: { $0.type == type && $0.record == id }), !changes[i].wasSent, !changes[i].isDeletion {
            changes[i].data = Self.bytes((changes[i].data.flatMap(Self.object) ?? [:]).merging(sent) { $1 })
        } else {
            let v = old.map(\.version) ?? 0
            changes.append(.init(id: UUID().uuidString.lowercased(), type: type, record: id, isDeletion: false, data: Self.bytes(sent), base: v == 0 ? nil : v, name: Self.name(data)))
        }
        settle(); return Self.said(present(type, data), isNew ? 201 : 200)
    }
    private nonisolated(unsafe) static let first: [String: [String: Any]] = [
        "notes": ["title": NSNull(), "body": "", "course_id": NSNull(), "topic_id": NSNull(), "archived_at": NSNull()],
        "doubts": ["status": "open", "priority": "medium", "my_explanation": NSNull(), "confidence": NSNull(), "next_action": NSNull(), "person_to_ask": NSNull(), "resolution": NSNull(), "resolved_at": NSNull(), "course_id": NSNull(), "topic_id": NSNull(), "question_ids": [String](), "archived_at": NSNull()],
        "tasks": ["notes": NSNull(), "course_id": NSNull(), "topic_id": NSNull(), "estimate_minutes": NSNull(), "due_date": NSNull(), "due_time": NSNull(), "priority": "medium", "done_at": NSNull(), "archived_at": NSNull()],
    ]
    private static func name(_ d: [String: Any]) -> String {
        for k in ["title", "name", "term", "question_text", "text", "body"] { if let s = d[k] as? String, !s.isEmpty { return String(s.prefix(60)) } }
        return "?"
    }
    func keep(_ p: Parcel) { if let i = parcels.firstIndex(where: { $0.kind == p.kind && $0.key == p.key }) { parcels[i] = p } else { parcels.append(p) }; settle() }
    func parcel(_ k: Parcel.Kind, _ key: String) -> [String: Any]? { parcels.first { $0.kind == k && $0.key == key }.flatMap { Self.object($0.body) } }
    func drop(session id: String) { parcels.removeAll { $0.kind == .session && $0.key == id || $0.kind == .attempt && Self.object($0.body)?["practice_session_id"] as? String == id }; sessions[id] = nil; saveSessions(); settle() }
    var now: Date { clock() }

    // MARK: Files

    private var folder: URL? { owner.map { root.appending(path: SHA256.hash(data: Data($0.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()) } }
    private struct Kept: Codable { var cursor: String?, pulled: Date, changes: [Change], parcels: [Parcel] }
    private func write(_ d: Data?, _ name: String) {
        guard let d, var f = folder else { return }
        if !FileManager.default.fileExists(atPath: f.path) { try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true); var v = URLResourceValues(); v.isExcludedFromBackup = true; try? f.setResourceValues(v) }
        try? d.write(to: f.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
    private func save(_ type: String) { write(Self.bytes((rows[type] ?? [:]).mapValues { ["v": $0.version, "d": $0.data] as [String: Any] }), type + ".json") }
    private func saveState() { write(try? JSONEncoder().encode(Kept(cursor: cursor, pulled: pulledAt, changes: changes, parcels: parcels)), "state") }
    /// The last few are enough to go on with.
    func saveSessions() {
        if sessions.count > 12 { let old = sessions.filter { $0.value["is_local"] == nil }.sorted { ($0.value["started_at"] as? String ?? "") < ($1.value["started_at"] as? String ?? "") }.prefix(sessions.count - 12); for (k, _) in old { sessions[k] = nil } }
        write(Self.bytes(sessions), "sessions.json")
    }
    private func load() {
        guard let f = folder else { return }
        if let d = try? Data(contentsOf: f.appending(path: "state")), let k = try? JSONDecoder().decode(Kept.self, from: d) { cursor = k.cursor; pulledAt = k.pulled; changes = k.changes; parcels = k.parcels }
        for t in Self.types {
            guard let d = try? Data(contentsOf: f.appending(path: t + ".json")), let all = Self.object(d) else { continue }
            rows[t] = all.compactMapValues { v in (v as? [String: Any]).flatMap { x in (x["d"] as? [String: Any]).map { Row(version: x["v"] as? Int ?? 1, data: $0) } } }
        }
        if let d = try? Data(contentsOf: f.appending(path: "sessions.json")), let all = Self.object(d) { sessions = all.compactMapValues { $0 as? [String: Any] } }
    }
    static func object(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
    static func bytes(_ o: Any) -> Data? { JSONSerialization.isValidJSONObject(o) ? try? JSONSerialization.data(withJSONObject: o) : nil }
    static func said(_ v: Any, _ status: Int = 200) -> (Data, Int)? { bytes(["data": v]).map { ($0, status) } }
}

/// A request to the student's own records, taken apart.
struct Way: Sendable {
    let method: String, path: [String], query: [String: String]
    private let raw: Data?
    var body: [String: Any] { raw.flatMap(Pocket.object) ?? [:] }
    private static let doors: Set<String> = Pocket.writable.union(["terms", "courses", "topics", "questions", "sources", "practice-sessions", "attempts"])
    init?(_ r: URLRequest) {
        guard let u = r.url, let v = u.path().range(of: "/api/v1/") else { return nil }
        path = u.path()[v.upperBound...].split(separator: "/").map(String.init); method = r.httpMethod ?? "GET"
        guard let f = path.first, Self.doors.contains(f) else { return nil }
        query = Dictionary((URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }; raw = r.httpBody
    }
}

/// Opening and closing one after the other.
private final class Door: @unchecked Sendable {
    private let lock = NSLock()
    private var last: Task<Void, Never>?
    func then(_ work: @escaping @Sendable () async -> Void) { lock.withLock { let before = last; last = Task { await before?.value; await work() } } }
    func wait() async { await lock.withLock { last }?.value }
}

/// Whether the phone has any way to the internet at all.
final class Connection: @unchecked Sendable {
    static let shared = Connection()
    private let monitor = NWPathMonitor(), lock = NSLock()
    private var there = true
    private init() { monitor.pathUpdateHandler = { [weak self] p in self?.set(p.status == .satisfied) }; monitor.start(queue: .global(qos: .utility)) }
    private func set(_ on: Bool) { lock.withLock { there = on } }
    var isThere: Bool { lock.withLock { there } }
}
