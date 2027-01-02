import Foundation

// What an approved tutor does with a course of their own: starting it, its price and description, who may open it, and its resources.

/// What only whoever runs a course is told of it.
public struct TaughtCourse: Hashable, Sendable {
    /// None: the course is free.
    public let price: Money?
    /// Anyone signed in finds a free course under All courses and can join without a code.
    public let isListed: Bool
    /// Students may keep the videos.
    public let letsSave: Bool
    /// People who joined a paid course and wait for access; sittings that wait to be marked.
    public let waiting: Int, toMark: Int
    private struct Price: Decodable { let minor: Int, currency: String }
    private struct Exams: Decodable { let to_mark: Int? }
    init(_ r: RowReader) {
        price = r.may("price", Price.self).map { Money($0.minor, $0.currency) }; isListed = r.flag("listed"); letsSave = r.flag("video_downloads")
        waiting = r.may("waiting_count") ?? 0; toMark = r.may("exams", Exams.self)?.to_mark ?? 0
    }
}
extension ClassRoom {
    /// Whoever runs it, and a course's assistant.
    public var mayPost: Bool { isRep || helps }
    /// Everyone in it but the one who runs it.
    public var students: Int { max(0, (people ?? 1) - 1) }
}
/// A course the team took down: students cannot open it, and it still counts towards the limit.
public struct TakenDownCourse: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, name: String
    public init(from d: any Decoder) throws { let r = try RowReader(d); id = try r.must("id"); name = try r.must("name") }
}

/// What a tutor asks for a course, as it is typed.
public struct PriceDraft: Equatable, Sendable {
    public static let currencies = ["BDT", "USD", "EUR", "GBP", "SAR", "AED", "INR"]
    static let range = 100...100_000_000
    public var isPaid = false
    public var amount = ""
    public var currency = "BDT"
    public init() {}
    public init(_ m: Money?) { if let m { isPaid = true; amount = Self.words(m.minor); currency = m.currency } }
    public var minor: Int? { Self.minor(from: amount) }
    public var isReady: Bool { !isPaid || minor != nil }
    public var money: Money? { isPaid ? minor.map { Money($0, currency) } : nil }

    /// Bangla and Arabic digits count too, a comma or a dot stands before the decimals, and thousands may be grouped as prices
    /// are shown here ("1,500.00", "10,00,000"). Whole numbers only: an amount is never rounded.
    public static func minor(from typed: String) -> Int? {
        let t = String(typed.trimmingCharacters(in: .whitespacesAndNewlines).map { c -> Character in
            if c == "٫" { return "." }; if c == "٬" { return "," }
            return c.isASCII ? c : c.wholeNumberValue.flatMap { (0...9).contains($0) ? Character(String($0)) : nil } ?? c
        })
        let whole: Substring, part: Substring?
        if let m = t.wholeMatch(of: /([0-9]{1,3}(?:,[0-9]{3})+|[0-9]{1,2}(?:,[0-9]{2})+,[0-9]{3})(?:\.([0-9]{1,2}))?/) { whole = m.1; part = m.2 }
        else if let m = t.wholeMatch(of: /([0-9]{1,7})(?:[.,]([0-9]{1,2}))?/) { whole = m.1; part = m.2 } else { return nil }
        guard let units = Int(whole.filter { $0 != "," }), let cents = Int(String(part ?? "").padding(toLength: 2, withPad: "0", startingAt: 0)), units <= range.upperBound / 100 else { return nil }
        let minor = units * 100 + cents
        return range.contains(minor) ? minor : nil
    }
    static func words(_ minor: Int) -> String { let c = minor % 100; return c == 0 ? String(minor / 100) : "\(minor / 100)." + (c < 10 ? "0\(c)" : "\(c)") }
}
/// A course being started.
public struct CourseDraft: Equatable, Sendable {
    public var name = ""
    public var term = ""
    public var price = PriceDraft()
    public init() {}
    public var isReady: Bool { name.trimmingCharacters(in: .whitespacesAndNewlines).count >= 2 && price.isReady }
    var sent: [String: any Sendable] {
        var b: [String: any Sendable] = ["type": "course", "name": name.trimmingCharacters(in: .whitespacesAndNewlines)]
        let t = term.trimmingCharacters(in: .whitespacesAndNewlines); if !t.isEmpty { b["term_label"] = t }
        if let m = price.money { b["price_minor"] = m.minor; b["price_currency"] = m.currency }
        return b
    }
}
/// The price and what the course is about. Only what was changed is sent, so an old page never brings an old price back.
public struct CourseAbout: Equatable, Sendable {
    public var about = ""
    public var price = PriceDraft()
    public init() {}
    public init(_ r: ClassRoom) { about = r.about ?? ""; price = PriceDraft(r.taught?.price) }
    public var isReady: Bool { price.isReady }
    /// What the change does to the people in the course, for the question before it.
    public enum Turn: Sendable { case toPaid, toFree }
    public func turn(from old: CourseAbout) -> Turn? { price.isPaid == old.price.isPaid ? nil : price.isPaid ? .toPaid : .toFree }
    func sent(from old: CourseAbout) -> [String: any Sendable] {
        var b: [String: any Sendable] = [:]
        if about != old.about { b["description"] = about }
        if price.money != old.price.money { b["price_minor"] = orNull(price.money?.minor); b["price_currency"] = orNull(price.money?.currency) }
        return b
    }
}
/// What a tutor switches on and off for the whole course.
public enum CourseSwitch: String, Hashable, Sendable { case questions = "questions_on", saving = "video_downloads", listed }

/// A link being added, or a resource being changed. A file keeps its file: only its name and place change.
public struct ResourceDraft: Equatable, Sendable {
    public var title = ""
    public var link = ""
    public var note = ""
    /// None: it is for the whole course.
    public var lesson: String?
    public let isLink: Bool
    public init() { isLink = true }
    public init(_ f: ClassFile) { title = f.file.title; link = f.file.link?.absoluteString ?? ""; note = f.file.note ?? ""; lesson = f.lesson?.id; isLink = f.file.isLink }
    /// "https://" is put in front when it was left out; anything else that is not a safe address is refused by the server.
    public var address: String { let l = link.trimmingCharacters(in: .whitespacesAndNewlines); return l.isEmpty || l.contains("://") ? l : "https://" + l }
    public var isReady: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && (!isLink || address.lowercased().hasPrefix("https://") && address.count > 10) }
    var sent: [String: any Sendable] {
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        var b: [String: any Sendable] = ["title": title.trimmingCharacters(in: .whitespacesAndNewlines), "lesson_id": orNull(lesson)]
        if isLink { b["url"] = address; b["note"] = orNull(n.isEmpty ? nil : n) }
        return b
    }
}

extension API {
    /// The courses this person runs now, with what only they are told.
    public func taughtCourses(token: String) async throws -> [ClassRoom] { try await (many(request("GET", "spaces", token: token)) as [ClassRoom]).filter { $0.taught != nil } }
    public func takenDown(token: String) async throws -> [TakenDownCourse] { try await many(request("GET", "tutor/taken-down", token: token)) }
    public func start(course d: CourseDraft, token: String) async throws -> ClassRoom { try await one(request("POST", "spaces", token: token, body: d.sent)) }
    public func change(course id: String, from old: CourseAbout, to new: CourseAbout, token: String) async throws -> ClassRoom { try await one(request("PATCH", "spaces/\(id)", token: token, body: new.sent(from: old))) }
    public func turn(_ s: CourseSwitch, _ on: Bool, course id: String, token: String) async throws -> ClassRoom { try await one(request("PATCH", "spaces/\(id)", token: token, body: [s.rawValue: on])) }
    /// Opens a paid course to someone in it, or closes it to them again. What they did stays.
    public func set(access on: Bool, person: String, in course: String, token: String) async throws { _ = try await send(request(on ? "PUT" : "DELETE", "spaces/\(course)/members/\(person)/access", token: token)) }
    public func set(assistant on: Bool, person: String, in course: String, token: String) async throws { _ = try await send(request("PATCH", "spaces/\(course)/members/\(person)", token: token, body: ["role": on ? "assistant" : "member"])) }
    public func add(link d: ResourceDraft, in course: String, token: String) async throws -> ClassFile { try await one(request("POST", "spaces/\(course)/links", token: token, body: d.sent)) }
    public func change(resource id: String, to d: ResourceDraft, in course: String, token: String) async throws -> ClassFile { try await one(request("PATCH", "spaces/\(course)/files/\(id)", token: token, body: d.sent)) }
}
