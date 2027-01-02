import Foundation

/// The levels of study a place may be made for.
public enum StudyStage: String, CaseIterable, Hashable, Sendable { case school, hsc, admission, university, professional }

/// A place that is for some levels only, or that no menu names, as the server sends it: only while this student may open it.
/// The level only orders; `isFront` is false for another level's.
public struct LevelDoor: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, to: String, title: String, hint: String
    /// What people type for it, in three languages.
    private let words: String
    public let levels: [StudyStage], isFront: Bool
    public init(id: String, to: String, title: String, hint: String, words: String = "", levels: [StudyStage], isFront: Bool) { self.id = id; self.to = to; self.title = title; self.hint = hint; self.words = words; self.levels = levels; self.isFront = isFront }
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); to = try r.must("to"); title = try r.must("title"); hint = r.words("hint") ?? ""; words = r.words("words") ?? ""
        levels = StudyStage.read(r.may("levels")); isFront = r.may("front") ?? true
    }
    /// Every typed word begins some word of it.
    public func matches(_ typed: String) -> Bool {
        func split(_ s: String) -> [String] { s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).split { !$0.isLetter && !$0.isNumber }.map(String.init) }
        let mine = split("\(title) \(hint) \(words)"), asked = split(typed)
        return !asked.isEmpty && asked.allSatisfy { a in mine.contains { $0.hasPrefix(a) } }
    }
}
extension StudyStage {
    /// A level of a later server is passed over.
    static func read(_ all: [String]?) -> [StudyStage] { (all ?? []).compactMap(StudyStage.init) }
}

/// An address of the website that this app opens at the very spot.
public enum SitePlace: Hashable, Sendable {
    case freeBank(bank: String?, subject: String?), examBank(bank: String?, subject: String?), bankChapter(String), hscPlanner, chapterLists(String?), questionSets
    public init?(_ to: String) {
        guard let u = URLComponents(string: to) else { return nil }
        func asked(_ k: String) -> String? { u.queryItems?.first { $0.name == k }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        switch u.path {
        case "/practice/free-bank": self = .freeBank(bank: asked("bank"), subject: asked("paper"))
        case "/exam-bank": self = .examBank(bank: asked("bank"), subject: asked("paper"))
        case "/plan/hsc": self = .hscPlanner
        case "/practice/first-questions": self = .questionSets
        case "/study": guard let l = asked("lists") else { return nil }; self = .chapterLists(l == "all" ? nil : l)
        default:
            let parts = u.path.split(separator: "/"); guard parts.count == 3, parts[0] == "exam-bank", parts[1] == "chapters" else { return nil }
            self = .bankChapter(String(parts[2]))
        }
    }
}

extension API {
    public func doors(token: String) async throws -> [LevelDoor] { try await many(request("GET", "doors", token: token)) }
}
