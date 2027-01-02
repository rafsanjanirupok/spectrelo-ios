import Foundation

/// Something deleted that can still be brought back.
public struct Deleted: Decodable, Equatable, Sendable, Identifiable {
    /// The website's kinds, in its order. One this app does not know is still shown.
    public static let kinds = ["courses", "topics", "lectures", "objectives", "questions", "notes", "doubts", "glossary", "sources", "resources", "references", "worksheets", "milestones", "case-sets", "viva-sessions", "audio", "exam-plans", "tasks", "assessments", "terms", "reflections"]
    public let kind: String, item: String, title: String?, at: Date?, goneAt: Date?
    public var id: String { kind + "/" + item }
    private enum CodingKeys: String, CodingKey { case type, id, label, deleted_at, purge_after }
    private struct Key: Decodable { let text: String; init(from d: any Decoder) throws { let c = try d.singleValueContainer(); if let n = try? c.decode(Int.self) { text = String(n) } else { text = try c.decode(String.self) } } }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        kind = try c.decode(String.self, forKey: .type); item = try c.decode(Key.self, forKey: .id).text
        title = (try? c.decodeIfPresent(String.self, forKey: .label)).flatMap { $0 }.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
        at = (try? c.decode(String.self, forKey: .deleted_at)).flatMap(serverDate); goneAt = (try? c.decode(String.self, forKey: .purge_after)).flatMap(serverDate)
    }
    public static func groups(_ all: [Deleted]) -> [(kind: String, items: [Deleted])] {
        let more = Set(all.map(\.kind)).subtracting(kinds).sorted()
        return (kinds + more).map { k in (k, all.filter { $0.kind == k }) }.filter { !$0.1.isEmpty }
    }
}

/// A copy of everything the student made, as the server prepares it.
public struct DataCopy: Decodable, Equatable, Sendable {
    public enum State: String, Sendable { case ready, preparing, failed }
    public struct Part: Decodable, Equatable, Sendable, Identifiable { public let part: Int, bytes: Int, url: URL; public var id: Int { part } }
    public let state: State, parts: [Part], total: Int, bytes: Int, records: Int, files: Int, until: Date?
    private enum CodingKeys: String, CodingKey { case status, parts, parts_total, bytes, counts, available_until }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        state = State(rawValue: (try? c.decode(String.self, forKey: .status)) ?? "") ?? .ready
        parts = (try? c.decode([Part].self, forKey: .parts)) ?? []; total = (try? c.decode(Int.self, forKey: .parts_total)) ?? max(1, parts.count); bytes = (try? c.decode(Int.self, forKey: .bytes)) ?? 0
        let n = (try? c.decode([String: Int].self, forKey: .counts)) ?? [:]
        files = n["files"] ?? 0; records = n.filter { $0.key != "files" }.values.reduce(0, +)
        until = (try? c.decode(String.self, forKey: .available_until)).flatMap(serverDate)
    }
}

/// What a student told us, and how far we are with it.
public struct Told: Decodable, Equatable, Sendable, Identifiable {
    public enum About: String, CaseIterable, Sendable { case bug, idea, content, account, other; public var needsWords: Bool { self != .idea } }
    public enum State: String, Sendable { case received, in_review, fixed, closed }
    public static let longest = 5000
    public let id: String, about: About, words: String?, state: State, version: String?, at: Date?
    private enum CodingKeys: String, CodingKey { case id, category, message, status, fixed_in_version, created_at }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); about = About(rawValue: (try? c.decode(String.self, forKey: .category)) ?? "") ?? .other
        words = (try? c.decodeIfPresent(String.self, forKey: .message)).flatMap { $0 }; state = State(rawValue: (try? c.decode(String.self, forKey: .status)) ?? "") ?? .received
        version = (try? c.decodeIfPresent(String.self, forKey: .fixed_in_version)).flatMap { $0 }; at = (try? c.decode(String.self, forKey: .created_at)).flatMap(serverDate)
    }
    public static func canSend(_ about: About?, _ words: String) -> Bool { about.map { !$0.needsWords || !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false }
}

extension API {
    public func trash(token: String) async throws -> [Deleted] { try await many(request("GET", "trash", token: token)) }
    public func bringBack(_ d: Deleted, token: String) async throws { _ = try await send(request("POST", "\(d.kind)/\(d.item)/restore", token: token)) }

    /// nil: none was prepared in the last day. With `links`, only fresh addresses are asked for, and nothing is prepared meanwhile.
    public func dataCopy(links: Bool = false, token: String) async throws -> DataCopy? {
        struct Answer: Decodable { let data: DataCopy? }
        return try await read(Answer.self, request("GET", "account/export", token: token, query: ["links": links ? "1" : nil])).data
    }
    /// The first part is written while we wait.
    public func prepareDataCopy(token: String) async throws -> DataCopy { var r = try request("POST", "account/export", token: token); r.timeoutInterval = 300; return try await read(Wrapped<DataCopy>.self, r).data }
    /// Only our own server's address is followed.
    public func isOurs(_ u: URL) -> Bool { u.scheme == base.scheme && u.host() == base.host() && u.port == base.port }

    public func told(token: String) async throws -> [Told] { try await many(request("GET", "feedback", token: token)) }
    /// `device` is there only when the student chose to add it.
    public func tell(_ about: Told.About, _ words: String, replyTo mail: String, device: [String: String]?, token: String) async throws {
        func filled(_ s: String) -> String? { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return t.isEmpty ? nil : t }
        _ = try await send(request("POST", "feedback", token: token, body: ["category": about.rawValue, "message": orNull(filled(words)), "reply_email": orNull(filled(mail)), "device_info": orNull(device)]))
    }
}

/// These pages without an account: made-up things that live on the phone and answer as the server does.
public actor MadeUpCare {
    private let language: String
    private var gone: [[String: any Sendable]], told: [[String: any Sendable]] = [], copy = 0
    public init(language: String) {
        self.language = language; let w: (String, String, String) -> String = { language == "bn" ? $1 : language == "ar" ? $2 : $0 }, day = 86_400.0
        func d(_ t: String, _ id: String, _ label: String?, _ days: Double) -> [String: any Sendable] { ["type": t, "id": id, "label": orNull(label), "deleted_at": Date.now.addingTimeInterval(-days * day).formatted(.iso8601), "purge_after": Date.now.addingTimeInterval((30 - days) * day).formatted(.iso8601)] }
        gone = [d("notes", "t1", w("The rope goes up and down", "দড়ি ওপরে-নিচে নড়ে", "الحبل يصعد ويهبط"), 2), d("tasks", "t2", w("Read two pages again", "আবার দুই পাতা পড়া", "قراءة صفحتين مجددًا"), 5), d("questions", "t3", nil, 21)]
    }
    public nonisolated func api() -> API { API(base: URL(string: "https://made.up/api/v1")!, transport: { try await self.answer($0) }) }
    private func say(_ v: any Sendable, _ code: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), code) }
    private func answer(_ r: URLRequest) throws -> (Data, Int) {
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch (r.httpMethod ?? "GET", p.first, p.count) {
        case ("GET", "trash", _): return try say(gone)
        case ("POST", _, 3) where p[2] == "restore": gone.removeAll { $0["id"] as? String == p[1] }; return try say([String: String]())
        case ("GET", "account", _): if copy == 1, r.url?.query() == nil { copy = 2 }; return try say(copy == 0 ? NSNull() : made())
        case ("POST", "account", _): copy = 1; return try say(made(), 201)
        case ("GET", "feedback", _): return try say(told)
        case ("POST", "feedback", _):
            told.insert(["id": "f\(told.count + 1)", "category": body["category"] as? String ?? "other", "message": orNull(body["message"] as? String), "status": "received", "created_at": Date.now.formatted(.iso8601)], at: 0)
            return try say(told[0], 201)
        default: return (Data(), 404)
        }
    }
    private func made() -> [String: any Sendable] {
        let parts: [[String: any Sendable]] = (1...copy).map { ["part": $0, "bytes": 2_400_000 / $0, "url": "https://made.up/api/v1/exports/e/\($0)"] }
        return ["id": "e", "status": copy < 2 ? "preparing" : "ready", "parts": parts, "parts_total": 2, "bytes": 2_400_000, "counts": ["notes": 31, "questions": 48, "files": 6], "available_until": Date.now.addingTimeInterval(82_800).formatted(.iso8601)]
    }
}
