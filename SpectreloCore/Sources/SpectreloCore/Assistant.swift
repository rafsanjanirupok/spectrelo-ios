import Foundation

extension AIChoice {
    /// Why AI can or cannot answer now, by the website's own rule.
    public enum Standing: Equatable, Sendable { case ready, off, paused, notConnected, idle }
    public var standing: Standing {
        if available, enabled, consent?.given == true { return .ready }
        if paused == true { return .paused }
        if !available { return .notConnected }
        return enabled && byDefault == true ? .idle : .off
    }
    /// Requests left today; nil when the student's own key answers, which is not counted.
    public var left: Int? { usage.flatMap { $0.own == true ? nil : max(0, $0.limit - $0.used) } }
}

/// Where an answer is looked for.
public enum AskIn: Equatable, Hashable, Sendable {
    case all, subject(String), file(String), recording(String)
    var type: String { switch self { case .all: "all"; case .subject: "course"; case .file: "source"; case .recording: "audio" } }
    var id: String? { switch self { case .all: nil; case .subject(let i), .file(let i), .recording(let i): i } }
    init?(type: String?, id: String?) {
        switch (type, id) { case ("all", _): self = .all; case ("course", let i?): self = .subject(i); case ("source", let i?): self = .file(i); case ("audio", let i?): self = .recording(i); default: return nil }
    }
}

/// One place an answer comes from: a page of a file, or a moment of a recording.
public struct Citation: Decodable, Equatable, Sendable, Identifiable {
    public enum Place: Equatable, Sendable { case page(file: String, Int, section: String?), moment(recording: String, second: Int) }
    /// `older`: from an earlier copy of the file; `changed`: the words said there were corrected since.
    public enum State: String, Sendable { case ok, older = "old_version", gone = "deleted", changed }
    public let n: Int, title: String, place: Place, snippet: String?, state: State, isUnchecked: Bool
    public var id: Int { n }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Word.self)
        n = try c.decode(Int.self, forKey: "n"); title = c.word("source_title") ?? ""; snippet = c.word("snippet")
        state = c.word("status").flatMap(State.init) ?? .ok
        if c.word("kind") == "audio" {
            place = .moment(recording: c.word("audio_item_id") ?? "", second: (c.number("start_ms") ?? 0) / 1000); isUnchecked = false
        } else {
            place = .page(file: c.word("source_id") ?? "", c.number("page") ?? 1, section: c.word("section")); isUnchecked = c.word("origin") == "ocr" && (try? c.decode(Bool.self, forKey: "reviewed")) != true
        }
    }
}

/// An answer that says where each sentence comes from.
public struct CitedAnswer: Decodable, Equatable, Sendable {
    public struct Claim: Decodable, Equatable, Sendable {
        /// Restates a page, or was put together from it. Older answers do not say.
        public enum Basis: String, Sendable { case source, inference }
        public let text: String, cites: [Int], basis: Basis?
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Word.self); text = try c.decode(String.self, forKey: "text"); cites = (try? c.decode([Int].self, forKey: "cites")) ?? []; basis = c.word("basis").flatMap(Basis.init) }
    }
    public let claims: [Claim], citations: [Citation], gaps: String?
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Word.self)
        claims = ((try? c.decodeIfPresent([Lenient<Claim>].self, forKey: "claims")).flatMap { $0 } ?? []).compactMap(\.value)
        citations = ((try? c.decodeIfPresent([Lenient<Citation>].self, forKey: "citations")).flatMap { $0 } ?? []).compactMap(\.value); gaps = c.word("gaps")
    }
}

public struct AskMessage: Decodable, Equatable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case question, answer, missing = "not_found", general }
    public enum Missing: String, Sendable { case nothing = "no_match", notAnswered = "not_in_passages", notReadable = "nothing_indexed" }
    public let id: String, kind: Kind, text: String?, missing: Missing?, answer: CitedAnswer, answers: String?, askedIn: AskIn?
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Word.self)
        id = try c.decode(String.self, forKey: "id"); kind = Kind(rawValue: c.word("kind") ?? "") ?? (c.word("role") == "user" ? .question : .general)
        text = c.word("text"); missing = kind == .missing ? Missing(rawValue: c.word("reason") ?? "") ?? .nothing : nil
        answer = try CitedAnswer(from: d); answers = c.word("reply_to_id"); askedIn = (try? c.decode(ScopeRow.self, forKey: "scope")).flatMap { AskIn(type: $0.type, id: $0.id) }
    }
}
struct ScopeRow: Decodable { let type: String?, id: String?, label: String? }

public struct AskTalk: Decodable, Equatable, Sendable, Identifiable {
    public let id: String, title: String, askedIn: AskIn?, label: String?, at: Date?
    public var messages: [AskMessage]
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Word.self), s = try? c.decode(ScopeRow.self, forKey: "scope")
        id = try c.decode(String.self, forKey: "id"); title = c.word("title") ?? ""; askedIn = s.flatMap { AskIn(type: $0.type, id: $0.id) }; label = s?.label; at = c.word("updated_at").flatMap(serverDate)
        messages = ((try? c.decodeIfPresent([Lenient<AskMessage>].self, forKey: "messages")).flatMap { $0 } ?? []).compactMap(\.value)
    }
    /// The general explanation given after "not found", by the message it belongs to.
    public func general(for m: AskMessage) -> AskMessage? { guard m.kind == .missing, let q = m.answers else { return nil }; return messages.first { $0.kind == .general && $0.answers == q } }
}

/// A file of the student's that can be asked about, or the reason why it cannot.
public struct AskFile: Decodable, Equatable, Sendable, Identifiable {
    public let id: String, title: String, subject: String?, isReadable: Bool, isWorking: Bool
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Word.self); id = try c.decode(String.self, forKey: "id"); title = c.word("title") ?? ""; subject = c.word("course_id"); isReadable = (try? c.decode(Bool.self, forKey: "searchable")) ?? false; isWorking = c.word("reason") == "processing" }
}

/// "Explain simply" and "Why was I wrong?": an answer from the student's own pages, or why there is none.
public struct PageExplanation: Decodable, Equatable, Sendable {
    public enum Missing: String, Sendable { case notInPages = "not_in_passages", noPages = "no_sources", otherLanguage = "wrong_language" }
    public let id: String?, missing: Missing?, answer: CitedAnswer, wasSaved: Bool, hint: String?
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Word.self), found = (try? c.decode(Bool.self, forKey: "found")) ?? false
        id = c.word("id"); missing = found ? nil : Missing(rawValue: c.word("reason") ?? "") ?? .notInPages; answer = try CitedAnswer(from: d)
        wasSaved = (try? c.decode(Bool.self, forKey: "cached")) ?? false; hint = c.word("mnemonic")
    }
}

/// Something of the student's own that was found.
public struct OwnHit: Equatable, Sendable, Identifiable {
    /// Only what the app has a page for.
    public enum Kind: String, CaseIterable, Sendable { case subject = "courses", chapter = "topics", note = "notes", doubt = "doubts", question = "questions", file = "sources"
        case aim = "objectives", term = "glossary", link = "resources", reference = "references", recording = "audio", worksheet = "worksheets", hurdle = "milestones", questionSet = "case_sets", oral = "viva", picture = "images"
        /// A class the student is in, and a course they are not in yet (their own ones the app finds by itself).
        case group = "classes", course = "site_courses"
        /// What is inside the banks this student may open, the ready chapter lists, and the ready question sets.
        case bankChapter = "bank_chapters", chapterList = "chapter_lists", readySet = "question_sets"
        /// Not the student's own things, but the app's.
        public var isSite: Bool { switch self { case .bankChapter, .chapterList, .readySet: true; default: false } }
    }
    public let kind: Kind, item: String, title: String, line: String?, subject: String?, subjectName: String?, page: Int?
    /// In a recording: the second these words are said at.
    public var at: Double? = nil
    /// Where it is, for what has an address of its own.
    public var place: SitePlace? = nil
    /// For another level than the student's own: which. Empty for theirs.
    public var others: [StudyStage] = []
    /// Found by its name. False: only inside a text or a description.
    public var isNamed = true
    public var id: String { kind.rawValue + "/" + item }
}

public enum Reading {
    /// The longest piece the server explains.
    public static let longest = 600
    /// A page in pieces one can tap: whole sentences, word for word, none too long. Line ends inside a sentence are only layout.
    public static func pieces(_ page: String, around size: Int = 260) -> [String] {
        let words = page.split(whereSeparator: \.isWhitespace), ends: Set<Character> = [".", "?", "!", "।", "؟", "۔"]
        var out: [String] = [], now = ""
        func close() { if now.count >= 3 { out.append(now) }; now = "" }
        for w in words {
            if now.count + w.count + 1 > longest { close() }
            now += (now.isEmpty ? "" : " ") + String(w.prefix(longest))
            if now.count >= size, let l = now.last, ends.contains(l) { close() }
        }
        close(); return out
    }
}

/// A key by its name, for rows of which anything may be missing.
struct Word: CodingKey, ExpressibleByStringLiteral {
    let stringValue: String; var intValue: Int? { nil }
    init(stringValue s: String) { stringValue = s }
    init?(intValue: Int) { nil }
    init(stringLiteral s: String) { stringValue = s }
}
extension KeyedDecodingContainer where Key == Word {
    /// An empty word is no word.
    func word(_ k: Word) -> String? { (try? decodeIfPresent(String.self, forKey: k)).flatMap { $0 }.flatMap { $0.isEmpty ? nil : $0 } }
    func number(_ k: Word) -> Int? { (try? decodeIfPresent(Int.self, forKey: k)).flatMap { $0 } }
}

extension API {
    /// A model may think for a while.
    func slow(_ r: URLRequest) -> URLRequest { var r = r; r.timeoutInterval = 120; return r }

    public func askFiles(token: String) async throws -> [AskFile] { try await many(request("GET", "ai/assistant/sources", token: token)) }
    public func askTalks(token: String) async throws -> [AskTalk] { try await many(request("GET", "ai/conversations", token: token)) }
    public func askTalk(_ id: String, token: String) async throws -> AskTalk { try await read(Wrapped<AskTalk>.self, request("GET", "ai/conversations/\(id)", token: token)).data }
    /// The talk without its earlier messages, and the two new ones: the question and what came back.
    public func ask(_ question: String, in place: AskIn, talk: String?, token: String) async throws -> (talk: AskTalk, new: [AskMessage]) {
        struct Answer: Decodable { let data: AskTalk, messages: [AskMessage] }
        let a = try await read(Answer.self, slow(request("POST", talk.map { "ai/conversations/\($0)/messages" } ?? "ai/conversations", token: token, body: ["question": question, "scope_type": place.type, "scope_id": orNull(place.id)])))
        return (a.data, a.messages)
    }
    /// Without the student's pages, and it says so. Asked twice, the server gives the same one back.
    public func askGenerally(after message: String, talk: String, token: String) async throws -> AskMessage {
        struct Answer: Decodable { let message: AskMessage }
        return try await read(Answer.self, slow(request("POST", "ai/conversations/\(talk)/messages/\(message)/general", token: token))).message
    }
    /// nil: every talk.
    public func forget(talk: String?, token: String) async throws { _ = try await send(request("DELETE", talk.map { "ai/conversations/\($0)" } ?? "ai/conversations", token: token)) }

    /// The words of one page of the student's own file, as the server reads them. No AI has a part in this.
    public func words(file: String, page: Int, token: String) async throws -> String {
        struct Answer: Decodable { let items: [Item]; struct Item: Decodable { let pages: [Page] }; struct Page: Decodable { let text: String } }
        let one: [String: any Sendable] = ["source_id": file, "page_from": page, "page_to": page]
        return try await read(Wrapped<Answer>.self, request("POST", "tools/packet/preview", token: token, body: ["items": [one]])).data.items.first?.pages.first?.text ?? ""
    }
    private func passage(_ file: String, _ page: Int, _ words: String, _ language: String) -> [String: any Sendable] { ["source_id": file, "page": page > 0 ? page : NSNull() as any Sendable, "quote": words, "language": language] }
    /// Whether this was explained before: then it costs nothing.
    public func isExplained(_ words: String, file: String, page: Int, language: String, token: String) async throws -> Bool {
        struct Answer: Decodable { let cached: Bool }
        return try await read(Wrapped<Answer>.self, request("POST", "ai/explain-passage/peek", token: token, body: passage(file, page, words, language))).data.cached
    }
    public func explain(_ words: String, file: String, page: Int, language: String, token: String) async throws -> PageExplanation {
        try await read(Wrapped<PageExplanation>.self, slow(request("POST", "ai/explain-passage", token: token, body: passage(file, page, words, language)))).data
    }
    /// Whether pages of the student's explain it at all, and whether that was done before.
    public func whyWrongCosts(_ attempt: String, token: String) async throws -> (hasPages: Bool, wasSaved: Bool) {
        struct Answer: Decodable { let has_sources: Bool, cached: Bool }
        let a = try await read(Wrapped<Answer>.self, request("GET", "ai/why-wrong/\(attempt)", token: token)).data; return (a.has_sources, a.cached)
    }
    public func whyWrong(_ attempt: String, token: String) async throws -> PageExplanation { try await read(Wrapped<PageExplanation>.self, slow(request("POST", "ai/why-wrong/\(attempt)", token: token))).data }

    /// `answer` goes along only when the student chose to add it.
    public func report(ai feature: AIReport.Feature, _ id: String, _ why: AIReport.Why, note: String, answer: String?, token: String) async throws {
        let n = note.trimmingCharacters(in: .whitespacesAndNewlines)
        _ = try await send(request("POST", "ai/reports", token: token, body: ["feature": feature.rawValue, "item_id": id, "reason": why.rawValue, "note": orNull(n.isEmpty ? nil : String(n.prefix(AIReport.longest))), "include_answer": answer != nil, "answer": orNull(answer.map { String($0.prefix(6000)) })]))
    }

    /// The student's own things with these words in them, in the website's order.
    public func own(with words: String, token: String) async throws -> [OwnHit] {
        struct Row: Decodable { let id: String, title: String, subtitle: String?, course: Course?, page: Int?, at: Double?, isIn: Bool?, to: String?, kind: String?, others: [StudyStage], isNamed: Bool
            struct Course: Decodable { let id: String, name: String }
            init(from d: any Decoder) throws { let c = try d.container(keyedBy: Word.self); id = try c.decode(String.self, forKey: "id"); title = c.word("title") ?? ""; subtitle = c.word("subtitle"); isIn = try? c.decode(Bool.self, forKey: "in"); to = c.word("to"); kind = c.word("kind"); isNamed = (try? c.decode(Bool.self, forKey: "named")) != false; others = (try? c.decode(Bool.self, forKey: "front")) == false ? StudyStage.read(try? c.decode([String].self, forKey: "levels")) : []; course = try? c.decode(Course.self, forKey: "course"); page = c.number("page"); at = try? c.decode(Double.self, forKey: "at") }
        }
        // Nothing found arrives as an empty list, not as an empty map.
        struct Groups: Decodable { let rows: [String: [Row]]; init(from d: any Decoder) throws {
            guard let c = try? d.container(keyedBy: Word.self) else { rows = [:]; return }
            rows = Dictionary(uniqueKeysWithValues: OwnHit.Kind.allCases.compactMap { k in (try? c.decode([Lenient<Row>].self, forKey: Word(stringValue: k.rawValue))).map { (k.rawValue, $0.compactMap(\.value)) } })
        } }
        let g = try await read(Wrapped<Groups>.self, request("GET", "search", token: token, query: ["q": String(words.prefix(100))])).data
        return OwnHit.Kind.allCases.flatMap { k in (g.rows[k.rawValue] ?? []).filter { r in switch k { case .course: r.isIn == false; case .readySet: r.kind != "practice_set"; case .bankChapter, .chapterList: r.to.flatMap(SitePlace.init) != nil; default: true } }.map { r in // the chapters of the engineering exams are found by the app itself
            OwnHit(kind: k, item: r.id, title: r.title, line: r.subtitle, subject: k == .subject ? r.id : r.course?.id, subjectName: k == .subject ? r.title : r.course?.name, page: r.page, at: r.at, place: k == .readySet ? .questionSets : r.to.flatMap(SitePlace.init), others: r.others, isNamed: r.isNamed)
        } }
    }
}

public enum AIReport {
    public enum Feature: String, Sendable { case assistant, explanation, analysis, dictionary, planner, other }
    public enum Why: String, CaseIterable, Sendable { case wrong, unsafe, notInMyPages = "not_in_sources", other }
    public static let longest = 280
}
