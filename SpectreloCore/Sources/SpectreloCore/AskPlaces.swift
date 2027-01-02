import Foundation

/// "Ask AI": the student says what they look for, and the server names the place. Its own search answers first; AI only when the student asks for it.
public struct AskAnswer: Decodable, Equatable, Sendable {
    public enum Helper: String, Sendable { case notNeeded = "not_needed", notAsked = "not_asked", used, off, usedUp = "used_up", unavailable }
    public enum Button: String, Sendable { case available, usedUp = "used_up", off }
    /// A book, a course or the like, with what Search knows of it.
    public struct Hit: Decodable, Hashable, Sendable {
        public let id: String?, isOwned: Bool?, product: String?, folder: String?, kind: String?, isIn: Bool?, hasPreview: Bool
        private enum Key: String, CodingKey { case id, owned, product_id, folder_id, kind, `in`, preview }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = c.softWords(.id); isOwned = c.soft(.owned); product = c.softWords(.product_id); folder = c.softWords(.folder_id); kind = c.softWords(.kind); isIn = c.soft(.in); hasPreview = c.soft(.preview) ?? false }
    }
    public struct Place: Decodable, Hashable, Sendable, Identifiable {
        public enum Target: Hashable, Sendable { case page(String), thing(group: String, Hit?) }
        public let id: String, title: String, steps: String?, target: Target
        /// For another level than the student's own: which. Empty for theirs.
        public let others: [StudyStage]
        private enum Key: String, CodingKey { case kind, id, to, title, steps, group, hit, levels, front }
        private struct Marked: Decodable { let levels: [String]?, front: Bool? }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title); steps = c.softWords(.steps)
            let of: Marked? = c.soft(.front) == false ? Marked(levels: c.soft(.levels), front: false) : c.soft(.hit)
            others = of?.front == false ? StudyStage.read(of?.levels) : []
            if let to = c.softWords(.to) { target = .page(to) } else if let g = c.softWords(.group) { target = .thing(group: g, c.soft(.hit)) } else { throw DecodingError.dataCorruptedError(forKey: .to, in: c, debugDescription: "leads nowhere") }
        }
        /// The place of the website's page without what follows the question mark.
        public var path: String? { if case .page(let to) = target { to.split(separator: "?", omittingEmptySubsequences: false).first.map(String.init) } else { nil } }
    }
    public let words: String?, asksBack: Bool, isUnsure: Bool, places: [Place], helper: Helper, button: Button
    private enum Key: String, CodingKey { case answer, ask_back, maybe, places, ai, ai_button }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        words = c.softWords(.answer); asksBack = c.soft(.ask_back) ?? false; isUnsure = c.soft(.maybe) ?? false; places = c.softList(.places)
        helper = c.softWords(.ai).flatMap(Helper.init) ?? .notNeeded; button = c.softWords(.ai_button).flatMap(Button.init) ?? .off
    }
    /// Why this is our own search alone. Nil: nothing to explain.
    public var excuse: Helper? { switch helper { case .off, .usedUp, .unavailable: helper; default: nil } }

    public static let most = 300
    public static func asked(_ words: String) -> String? { let w = String(words.trimmingCharacters(in: .whitespacesAndNewlines).prefix(most)); return w.count >= 2 ? w : nil }
}
extension API {
    /// The words travel in the body, never in the address. `ai`: only on the student's own tap.
    public func askPlace(_ words: String, ai: Bool, token: String) async throws -> AskAnswer {
        try await read(Wrapped<AskAnswer>.self, request("POST", "ai/ask", token: token, body: ["q": words, "language": language, "ai": ai])).data
    }
}
