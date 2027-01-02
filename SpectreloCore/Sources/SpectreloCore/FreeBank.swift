import Foundation

/// The free question bank, open to every signed-in student. Its name and the line under it come from the server, which also closes
/// it: without banks nothing of it is shown. An exam that has begun is one of the exam bank's like any other.
public struct FreeBank: Decodable, Identifiable, Equatable, Sendable {
    public struct Counts: Decodable, Equatable, Sendable { public let mcq: Int, cq: Int, papers: Int? }
    /// "bn" or "en": two banks with different questions, never mixed in one exam.
    public let id: String, language: String, counts: Counts, papers: [ExamBank.Paper]
    private enum CodingKeys: String, CodingKey { case id, language, counts, papers = "subjects" }
    /// The subjects in the server's order, each with its one or two papers.
    public struct Group: Identifiable, Equatable, Sendable { public var id: Subject { subject }; public let subject: Subject; public fileprivate(set) var papers: [ExamBank.Paper] }
    public var subjects: [Group] {
        papers.reduce(into: []) { all, p in if let i = all.firstIndex(where: { $0.subject == p.subject }) { all[i].papers.append(p) } else { all.append(Group(subject: p.subject, papers: [p])) } }
    }
    /// What an exam over these chapters can offer: some usual sizes, and all there is.
    public static func sizes(isWritten: Bool, there: Int, most: Int) -> [Int] {
        let max = min(there, most); return max < 1 ? [] : (isWritten ? [1, 2, 3, 5, 10] : [10, 25, 50, 100]).filter { $0 < max } + [max]
    }
    /// A quarter of an hour's habit: 25 MCQ, or one written question. The nearest that is there.
    public static func usual(isWritten: Bool, of sizes: [Int]) -> Int { let w = isWritten ? 1 : 25; return sizes.contains(w) ? w : sizes.last ?? 0 }
}

/// A paper of the free bank as it was held. The name carries its year.
public struct PaperLabel: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, subject: String, paper: Int?, number: Int, year: Int?, name: String?
}
public struct FreePaper: Decodable, Identifiable, Equatable, Sendable {
    public struct Half: Decodable, Equatable, Sendable {
        public let questions: Int, hidden: Int, minutes: Int, taken: Int, best: Double?, last: String?
        private enum CodingKeys: String, CodingKey { case questions, hidden, minutes, taken, best, last = "last_id" }
    }
    public let label: PaperLabel, isFull: Bool, mcq: Half?, cq: Half?
    public var id: String { label.id }
    private enum Key: String, CodingKey { case size, mcq, cq }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        label = try PaperLabel(from: d); isFull = try c.decode(String.self, forKey: .size) == "full"; mcq = try c.decodeIfPresent(Half.self, forKey: .mcq); cq = try c.decodeIfPresent(Half.self, forKey: .cq)
    }
}
public struct OwnChecks: Decodable, Equatable, Sendable { public let right: Int, partly: Int, wrong: Int; public init(right: Int, partly: Int, wrong: Int) { self.right = right; self.partly = partly; self.wrong = wrong } }

extension Subject {
    /// The free bank's short names.
    public init(free s: String) { self = switch s { case "phy": .physics; case "chem": .chemistry; case "math": .maths; case "bio": .biology; default: Subject(written: s) } }
    public var free: String { switch self { case .physics: "phy"; case .chemistry: "chem"; case .maths: "math"; case .biology: "bio"; default: rawValue } }
}

public struct FreeOverview: Equatable, Sendable {
    let name: [String: String], about: [String: String]
    public let banks: [FreeBank], running: Exam?, clock: ExamClock?, startWith: String?, mostMCQ: Int, mostCQ: Int
    public var isOpen: Bool { !banks.isEmpty }
    public func name(_ language: String) -> String { name[language] ?? name["en"] ?? "" }
    public func about(_ language: String) -> String { about[language] ?? about["en"] ?? "" }
}

extension API {
    public func freeBank(token: String) async throws -> FreeOverview {
        struct Most: Decodable { let mcq: Int, cq: Int }
        struct Raw: Decodable { let server_now: String, name: [String: String], about: [String: String]?, running: Exam?, most: Most?, start_with: String?, banks: [FreeBank] }
        let raw = try await read(Wrapped<Raw>.self, request("GET", "free-bank", token: token)).data
        return FreeOverview(name: raw.name, about: raw.about ?? [:], banks: raw.banks, running: raw.running, clock: raw.running.map { ExamClock(deadline: $0.deadline, now: serverDate(raw.server_now) ?? .now, pausedAt: $0.pausedAt) },
                            startWith: raw.start_with, mostMCQ: raw.most?.mcq ?? 100, mostCQ: raw.most?.cq ?? 10)
    }
    public func freePapers(of bank: String, _ subject: Subject, token: String) async throws -> [FreePaper] { try await read(Wrapped<[FreePaper]>.self, request("GET", "free-bank/\(bank)/papers", token: token, query: ["subject": subject.free])).data }
    public func startFree(_ c: BankChoice, token: String) async throws -> Started {
        var body: [String: any Sendable] = ["kind": c.isWritten ? "cq" : "mcq"]
        if let p = c.paper { body["paper_id"] = p.id } else { body["chapter_ids"] = c.chapters; body["count"] = c.count }
        return try await begin(request("POST", "free-bank/exams", token: token, body: body))
    }
}
