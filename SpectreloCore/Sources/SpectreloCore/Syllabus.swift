import Foundation

/// A course's own syllabus file and the topics found in it. Nothing of it is in the course until the student adds it.
public struct CourseSyllabus: Decodable, Equatable, Sendable {
    public struct File: Decodable, Equatable, Sendable {
        public let id: String, title: String, version: Int, isLocked: Bool, isBroken: Bool, isWorking: Bool
        public init(from d: any Decoder) throws {
            let r = try RowReader(d)
            id = try r.must("id"); title = try r.must("title"); version = r.may("version") ?? 0
            isLocked = r.words("failure_code") == "password_protected"; isBroken = r.words("status") == "failed"; isWorking = r.words("status") == "processing"
        }
    }
    /// A page without usable words. `isGarbled`: it has some, but its letters come out wrong.
    public struct Problem: Decodable, Equatable, Sendable {
        public let page: Int, isGarbled: Bool
        public init(from d: any Decoder) throws { let r = try RowReader(d); page = try r.must("page"); isGarbled = r.words("reason") == "garbled" }
    }
    public struct Topic: Decodable, Equatable, Sendable {
        public let name: String, page: Int?
        /// The words stand on the page as an entry of their own. Otherwise the student looks first.
        public let isSure: Bool
        /// Already in the course.
        public let isThere: Bool
        public init(from d: any Decoder) throws { let r = try RowReader(d); name = try r.must("name"); page = r.may("page"); isSure = r.flag("sure"); isThere = r.flag("exists") }
    }
    public struct Unit: Decodable, Equatable, Sendable {
        /// Nil: topics that stand without one.
        public let name: String?
        public let page: Int?, isSure: Bool, isThere: Bool, topics: [Topic]
        public init(from d: any Decoder) throws { let r = try RowReader(d); name = r.words("name"); page = r.may("page"); isSure = r.flag("sure"); isThere = r.flag("exists"); topics = r.list("topics") }
        /// Ids are the words as found: they stay the same while more pages are read.
        public var key: String { "u:\(name ?? "")" }
        public func key(of t: Topic) -> String { "t:\(name ?? ""):\(t.name)" }
    }
    public struct Part: Decodable, Equatable, Sendable { public let name: String, page: Int?; public init(from d: any Decoder) throws { let r = try RowReader(d); name = try r.must("name"); page = r.may("page") } }
    public struct Reading: Decodable, Equatable, Sendable {
        public let read: Int, isFinished: Bool
        /// Whether AI found any of it. Our own code reads first.
        public let hasAI: Bool
        /// What AI said and the page does not.
        public let leftOut: Int
        /// Parts put aside, such as "Assessment".
        public let skipped: [Part], units: [Unit]
        public init(from d: any Decoder) throws { let r = try RowReader(d); read = r.may("read") ?? 0; isFinished = r.flag("finished"); hasAI = r.flag("ai"); leftOut = r.may("left_out") ?? 0; skipped = r.list("skipped"); units = r.list("units") }
        public var found: Int { units.reduce(0) { $0 + max(1, $1.topics.count) } }
        public var hasDoubts: Bool { units.contains { !$0.isSure || $0.topics.contains { !$0.isSure } } }
        /// In words, to be sent along when something is wrong with it.
        public var words: String { units.flatMap { u in [u.name].compactMap { $0 } + u.topics.map { "- \($0.name)" } }.joined(separator: "\n") }
    }
    public let file: File, pages: Int, readable: Int, problems: [Problem]
    /// AI requests the rest of the file still needs, and how many this student has for it today.
    public let needs: Int, today: Int
    public let reading: Reading?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        file = try r.must("source"); pages = r.may("pages") ?? 0; readable = r.may("readable") ?? 0; problems = r.list("problems")
        needs = r.may("requests_left") ?? 0; today = r.may("requests_today") ?? needs; reading = r.may("reading")
    }
    /// Without asking, AI goes on only when little is left.
    public var readsAlone: Bool { needs > 0 && needs <= 3 && reading?.hasAI != true }
    public enum Unread: Equatable, Sendable { case locked, failed, scan, garbled, pages([Int]) }
    /// What of the file could not be read, and why. The last three can be read on the phone.
    public var unread: Unread? {
        if problems.isEmpty, readable > 0 { return nil }
        if file.isLocked { return .locked }
        if file.isBroken || pages == 0 || readable == 0 && problems.isEmpty { return .failed }
        if readable == 0 { return problems.contains(where: \.isGarbled) ? .garbled : .scan }
        return .pages(problems.map(\.page))
    }
}

/// What the student ticked and reworded before anything is added.
public struct SyllabusDraft: Equatable, Sendable {
    public typealias Unit = CourseSyllabus.Unit
    public typealias Topic = CourseSyllabus.Topic
    public var ticks: [String: Bool] = [:], names: [String: String] = [:]
    public init() {}
    /// Ticked from the start: everything certain that the course does not have. A unit in doubt leaves its topics unticked.
    public func has(_ t: Topic, in u: Unit) -> Bool { !t.isThere && (ticks[u.key(of: t)] ?? (t.isSure && u.isSure)) }
    /// A unit without topics is itself something to study.
    public func has(_ u: Unit) -> Bool { !u.isThere && u.name != nil && (ticks[u.key] ?? u.isSure) }
    public enum Ticked: Sendable { case none, some, all }
    public func ticked(_ u: Unit) -> Ticked {
        if u.topics.isEmpty { return has(u) ? .all : .none }
        let open = u.topics.filter { !$0.isThere }, n = open.count { has($0, in: u) }
        return n == 0 ? .none : n == open.count ? .all : .some
    }
    public func name(_ key: String, _ found: String) -> String { let n = names[key]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""; return n.isEmpty ? found : n }
    public mutating func tick(_ units: [Unit], _ on: Bool) { for u in units { if u.topics.isEmpty { ticks[u.key] = on }; for t in u.topics { ticks[u.key(of: t)] = on } } }

    public struct Chosen: Equatable, Sendable { public let name: String?, topics: [String] }
    public func chosen(of units: [Unit]) -> [Chosen] {
        units.compactMap { u in
            let n = u.name.map { name(u.key, $0) }
            if u.topics.isEmpty { return has(u) ? Chosen(name: n, topics: []) : nil }
            let t = u.topics.filter { has($0, in: u) }.map { name(u.key(of: $0), $0.name) }
            return t.isEmpty ? nil : Chosen(name: n, topics: t)
        }
    }
    public static func count(_ c: [Chosen]) -> Int { c.reduce(0) { $0 + max(1, $1.topics.count) } }
}

public struct AddedTopics: Decodable, Equatable, Sendable {
    public let units: Int, topics: Int, skipped: Int, ids: [String]
    public init(from d: any Decoder) throws { let r = try RowReader(d); units = r.may("units") ?? 0; topics = r.may("topics") ?? 0; skipped = r.may("skipped") ?? 0; ids = r.may("ids") ?? [] }
}

extension API {
    /// Nil: this course has none.
    public func syllabus(of course: String, token: String) async throws -> CourseSyllabus? {
        struct Row: Decodable { let data: CourseSyllabus? }
        return try await (read(Row.self, request("GET", "courses/\(course)/syllabus", token: token))).data
    }
    /// One part of what our own code could not sort goes to AI. Asked again until it is finished.
    public func readSyllabus(of course: String, token: String) async throws -> CourseSyllabus { try await one(request("POST", "courses/\(course)/syllabus/read", token: token)) }
    public func add(_ c: [SyllabusDraft.Chosen], to course: String, token: String) async throws -> AddedTopics {
        try await one(request("POST", "courses/\(course)/syllabus/topics", token: token, body: ["units": c.map { ["name": orNull($0.name), "topics": $0.topics.map { String($0.prefix(160)) }] as [String: any Sendable] }]))
    }
    /// Just-added ones go to the trash. A unit that holds other topics stays.
    public func undo(topics ids: [String], in course: String, token: String) async throws { _ = try await send(request("POST", "courses/\(course)/syllabus/undo", token: token, body: ["ids": ids])) }
    /// With the units they stand under: for the list of the subject itself. Everywhere else a unit is no chapter.
    public func chaptersAndUnits(of course: String, token: String) async throws -> [SubjectChapter] { try await read(Wrapped<ReadableList<SubjectChapter>>.self, request("GET", "courses/\(course)/topics", token: token, query: ["include_units": "1"])).data.all }
}

/// A unit with its chapters, or a run of chapters without one.
public struct ChapterGroup: Identifiable, Equatable, Sendable {
    public let unit: SubjectChapter?
    public var chapters: [SubjectChapter]
    public var id: String { unit?.id ?? "no-unit-\(chapters.first?.id ?? "")" }
}
extension Array where Element == SubjectChapter {
    /// What is studied: a unit is only a heading.
    public var studied: [SubjectChapter] { filter { !$0.isUnit } }
    /// In two levels, in the list's own order. A chapter whose unit was put away or deleted stands on its own, so it never disappears.
    public var groups: [ChapterGroup] {
        var all: [ChapterGroup] = [], place: [String: Int] = [:]
        // A chapter may come before its unit in the list: the units are known first.
        let units = Set(filter(\.isUnit).map(\.id)), inside = Dictionary(grouping: filter { !$0.isUnit && units.contains($0.unit ?? "") }, by: { $0.unit ?? "" })
        for c in self {
            if c.isUnit { if place[c.id] == nil { place[c.id] = all.count; all.append(ChapterGroup(unit: c, chapters: inside[c.id] ?? [])) } }
            else if units.contains(c.unit ?? "") { continue }
            else if let last = all.last, last.unit == nil { all[all.count - 1].chapters.append(c) }
            else { all.append(ChapterGroup(unit: nil, chapters: [c])) }
        }
        return all
    }
}

// MARK: Made up

/// Which made-up subject has which made-up file as its syllabus. The files and the subjects answer from two places.
public enum MadeUpSyllabi {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var all: [String: (file: String, title: String)] = ["o2": ("own-syl", "")]
    static subscript(course course: String) -> (file: String, title: String)? { get { lock.withLock { all[course] } } set { lock.withLock { all[course] = newValue } } }
    static func drop(file: String) -> [String] { lock.withLock { let c = all.filter { $0.value.file == file }.map(\.key); for k in c { all[k] = nil }; return c } }
}

extension MadeUpLearning {
    /// A made-up file of three pages: our own code finds two units, AI one more, and the last page is a picture.
    func syllabus(_ method: String, _ p: [String], _ body: [String: Any]) throws -> (Data, Int) {
        let course = p[1], step = p.count > 3 ? p[3] : ""
        guard let there = MadeUpSyllabi[course: course] else { return method == "GET" ? try say(NSNull()) : try no(404, "not_found") }
        let mine = (tables["topics"] ?? []).filter { $0["course_id"] as? String == course }.compactMap { ($0["name"] as? String)?.lowercased() }
        func t(_ page: Int, _ name: String, sure: Bool = true) -> JSON { ["name": name, "page": page, "sure": sure, "exists": mine.contains(name.lowercased())] }
        func u(_ page: Int, _ name: String, _ topics: [JSON]) -> JSON { ["name": name, "page": page, "sure": true, "exists": mine.contains(name.lowercased()), "topics": topics] }
        switch (method, step) {
        case ("POST", "read"): readByAI.insert(course)
        case ("POST", "topics"):
            var ids: [String] = [], units = 0, added = 0, skipped = 0
            for c in body["units"] as? [[String: Any]] ?? [] {
                let names = c["topics"] as? [String] ?? []
                var unit: String?
                func put(_ name: String, isUnit: Bool) { made += 1; let id = "topics-\(made)"; ids.append(id); tables["topics", default: []].append(["id": id, "course_id": course, "name": name, "is_unit": isUnit, "parent_topic_id": orNull(isUnit ? nil : unit)]); if isUnit { unit = id } }
                if let n = c["name"] as? String {
                    if names.isEmpty { put(n, isUnit: false); added += 1; continue }
                    if let old = tables["topics"]?.first(where: { $0["is_unit"] as? Bool == true && $0["name"] as? String == n && $0["course_id"] as? String == course }) { unit = old["id"] as? String } else { put(n, isUnit: true); units += 1 }
                }
                for n in names { if mine.contains(n.lowercased()) { skipped += 1 } else { put(n, isUnit: false); added += 1 } }
            }
            return try say(["units": units, "topics": added, "skipped": skipped, "ids": ids] as JSON)
        case ("POST", "undo"): let ids = body["ids"] as? [String] ?? []; tables["topics"]?.removeAll { ids.contains($0["id"] as? String ?? "") }; return try say(["removed": ids.count] as JSON)
        default: break
        }
        let isRead = readByAI.contains(course)
        var found = [
            u(1, w("Unit 1: Atoms and bonds", "ইউনিট ১: পরমাণু ও বন্ধন", "الوحدة 1: الذرات والروابط"), [t(1, w("Inside an atom", "পরমাণুর ভেতরে", "داخل الذرة")), t(1, w("Bonding", "রাসায়নিক বন্ধন", "الروابط")), t(1, w("Metals and salts", "ধাতু ও লবণ", "الفلزات والأملاح"))]),
            u(1, w("Unit 2: Reactions", "ইউনিট ২: বিক্রিয়া", "الوحدة 2: التفاعلات"), [t(1, w("Fast and slow reactions", "দ্রুত ও ধীর বিক্রিয়া", "التفاعلات السريعة والبطيئة")), t(2, w("Heat given and taken", "তাপ দেওয়া ও নেওয়া", "الحرارة المنطلقة والممتصة"), sure: false)]),
        ]
        if isRead { found.append(u(2, w("Unit 3: In the lab", "ইউনিট ৩: ল্যাবে", "الوحدة 3: في المختبر"), [t(2, w("Measuring safely", "নিরাপদে মাপা", "القياس بأمان")), t(2, w("Finding an unknown salt", "অজানা লবণ শনাক্ত করা", "تحديد ملح مجهول"))])) }
        let reading: JSON = ["read": isRead ? 2 : 1, "finished": isRead, "ai": isRead, "left_out": isRead ? 1 : 0, "skipped": [["name": w("Assessment", "মূল্যায়ন", "التقييم"), "page": 2] as JSON], "units": found]
        let source: JSON = ["id": there.file, "title": there.title.isEmpty ? w("Chemistry syllabus", "রসায়নের সিলেবাস", "منهج الكيمياء") : there.title, "kind": "pdf", "version": 1, "status": "ready", "failure_code": NSNull(), "bytes": 9000, "page_count": 3, "added_at": "2026-12-28T10:00:00Z"]
        return try say(["source": source, "pages": 3, "readable": 2, "problems": [["page": 3, "reason": "no_text"] as JSON], "requests_left": isRead ? 0 : 1, "requests_today": 5, "reading": reading] as JSON)
    }
}
