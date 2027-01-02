import Foundation

/// A list in which a thing this app cannot read is left out, instead of emptying the page.
struct ReadableList<T: Decodable>: Decodable {
    let all: [T]
    private struct Anything: Decodable { init(from d: any Decoder) throws {} }
    init(from d: any Decoder) throws {
        var c = try d.unkeyedContainer(), all: [T] = []
        while !c.isAtEnd { if (try? c.decodeNil()) == true { continue }; if let t = try? c.decode(T.self) { all.append(t) } else if (try? c.decode(Anything.self)) == nil { break } }
        self.all = all
    }
}
extension KeyedDecodingContainer {
    /// What is missing, empty or of another kind counts as not there.
    func soft<T: Decodable>(_ k: Key, _ type: T.Type = T.self) -> T? { (try? decodeIfPresent(T.self, forKey: k)) ?? nil }
    func softList<T: Decodable>(_ k: Key, _ type: T.Type = T.self) -> [T] { soft(k, ReadableList<T>.self)?.all ?? [] }
    func softWords(_ k: Key) -> String? { soft(k, String.self).flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 } }
}

/// One word of the dictionary, as a row of a list or with all the server knows of it.
public struct DictionaryEntry: Decodable, Identifiable, Hashable, Sendable {
    public enum Trust: Hashable, Sendable { case reviewed, checkedByAI, contributor, draft }
    public struct Translation: Decodable, Hashable, Sendable {
        public let language: String, term: String, synonyms: [String]
        /// Written for students, and the reference's own words.
        public let simple: String?, reference: String?, example: String?, kind: String, isCheckedByAI: Bool, reviewer: String?
        public var hasDefinition: Bool { simple != nil || reference != nil }
        private enum Key: String, CodingKey { case language, term, synonyms, definition, student_definition, example, kind, review_source, reviewer }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            language = try c.decode(String.self, forKey: .language); term = try c.decode(String.self, forKey: .term); synonyms = c.softList(.synonyms, String.self).filter { !$0.isEmpty }
            simple = c.softWords(.student_definition); reference = c.softWords(.definition); example = c.softWords(.example)
            kind = c.softWords(.kind) ?? "machine_draft"; isCheckedByAI = c.softWords(.review_source) == "ai"; reviewer = c.softWords(.reviewer)
        }
    }
    public struct Source: Decodable, Hashable, Sendable {
        public let title: String, url: String?
        private enum Key: String, CodingKey { case title, url }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); title = try c.decode(String.self, forKey: .title); url = c.softWords(.url) }
    }
    public struct Picture: Decodable, Hashable, Sendable {
        public let url: String, credit: String, licence: String, source: String?, width: Int?, height: Int?
        private enum Key: String, CodingKey { case url, credit, licence, source_url, width, height }
        /// Never shown without the name of who made it and the licence.
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            guard let u = c.softWords(.url), let who = c.softWords(.credit), let l = c.softWords(.licence) else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "no credit")) }
            url = u; credit = who; licence = l; source = c.softWords(.source_url); width = c.soft(.width); height = c.soft(.height)
        }
    }
    public struct Related: Decodable, Identifiable, Hashable, Sendable {
        public let id: String, term: String, headwords: [String: String]
        private enum Key: String, CodingKey { case slug, term, headwords }
        /// PHP writes an empty map as a list.
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .slug); term = try c.decode(String.self, forKey: .term); headwords = c.soft(.headwords) ?? [:] }
        public func term(in language: String) -> String { headwords[language] ?? term }
    }
    public struct Match: Decodable, Hashable, Sendable { public let text: String, language: String }
    /// Why a word is offered: from the student's own glossary, a chapter, what they read, or a course.
    public struct Because: Decodable, Hashable, Sendable { public let type: String, label: String }

    public let id: String, term: String, category: String, partOfSpeech: String?, ipa: String?, translations: [Translation], match: Match?, because: Because?
    public var isSaved: Bool
    public let mesh: String?, licence: String?, sources: [Source], picture: Picture?, reviewer: String?, checked: Date?, related: [Related]
    private let isReviewed: Bool, isCheckedByAI: Bool

    private enum Key: String, CodingKey { case slug, term, category, part_of_speech, pronunciation_ipa, translations, matched, because, is_favourite, mesh_id, licence, source_refs, picture, reviewer, last_reviewed_at, related, review_status, review_source }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        id = try c.decode(String.self, forKey: .slug); term = try c.decode(String.self, forKey: .term); category = c.softWords(.category) ?? "general"
        partOfSpeech = c.softWords(.part_of_speech); ipa = c.softWords(.pronunciation_ipa); translations = c.softList(.translations); match = c.soft(.matched); because = c.soft(.because)
        isSaved = c.soft(.is_favourite) ?? false; mesh = c.softWords(.mesh_id); licence = c.softWords(.licence); sources = c.softList(.source_refs); picture = c.soft(.picture)
        reviewer = c.softWords(.reviewer); checked = c.softWords(.last_reviewed_at).flatMap(serverDate); related = c.softList(.related)
        isReviewed = c.softWords(.review_status) == "reviewed"; isCheckedByAI = c.softWords(.review_source) == "ai"
    }

    /// The word in one language. Without a definition there, the English one stands in and says so.
    public struct Shown: Equatable, Sendable {
        /// The language of the definition, and of the word itself.
        public let language: String, wordLanguage: String, word: String, synonyms: [String], meaning: String?, reference: String?, example: String?
        public let isStandIn: Bool
    }
    public func shown(in language: String) -> Shown {
        let own = translations.first { $0.language == language }, english = translations.first { $0.language == "en" }
        let t = own?.hasDefinition == true ? own : english?.hasDefinition == true ? english : translations.first(where: \.hasDefinition) ?? own ?? english, word = own ?? english ?? translations.first
        return Shown(language: t?.language ?? language, wordLanguage: word?.language ?? "en", word: word?.term ?? term, synonyms: own.map(\.synonyms).flatMap { $0.isEmpty ? nil : $0 } ?? english?.synonyms ?? [],
                     meaning: t?.simple ?? t?.reference, reference: t?.simple == nil ? nil : t?.reference, example: t?.example, isStandIn: t?.hasDefinition == true && t?.language != language)
    }
    /// The languages besides the one that is shown.
    public func others(than shown: Shown) -> [Translation] { translations.filter { $0.language != shown.language && ($0.hasDefinition || $0.language != shown.wordLanguage) } }
    public func trust(of t: Translation) -> Trust {
        if t.isCheckedByAI { return .checkedByAI }
        return switch t.kind { case "reviewed": isReviewed ? .reviewed : .draft; case "user": .contributor; default: .draft }
    }
    /// What may be said of the definition that is shown.
    public func trust(in language: String) -> Trust {
        let s = shown(in: language)
        return translations.first { $0.language == s.language }.map(trust) ?? (isCheckedByAI ? .checkedByAI : isReviewed ? .reviewed : .draft)
    }
}

public struct DictionaryList: Decodable, Sendable {
    public let words: [DictionaryEntry], next: Int?
    private struct Meta: Decodable { let page: Int?, has_more: Bool? }
    private enum Key: String, CodingKey { case data, meta }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), m: Meta? = c.soft(.meta)
        words = try c.decode(ReadableList<DictionaryEntry>.self, forKey: .data).all; next = m?.has_more == true ? (m?.page ?? 1) + 1 : nil
    }
}
public struct DictionaryShelves: Decodable, Equatable, Sendable {
    public struct Group: Decodable, Identifiable, Equatable, Sendable { public let category: String, count: Int; public var id: String { category } }
    public let groups: [Group], letters: [String: Int]
    private struct Meta: Decodable { let letters: [String: Int]?; private enum Key: String, CodingKey { case letters }; init(from d: any Decoder) throws { letters = try d.container(keyedBy: Key.self).soft(.letters) } }
    private enum Key: String, CodingKey { case data, meta }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); groups = try c.decode(ReadableList<Group>.self, forKey: .data).all; letters = c.soft(.meta, Meta.self)?.letters ?? [:] }
}
public struct DictionaryQuery: Hashable, Sendable {
    public var words = "", category: String?, letter: String?, isSaved = false, isAlphabetical = false
    public init(words: String = "", category: String? = nil, letter: String? = nil, isSaved: Bool = false, isAlphabetical: Bool = false) { self.words = words; self.category = category; self.letter = letter; self.isSaved = isSaved; self.isAlphabetical = isAlphabetical }
    /// As the server takes it: no more than a hundred letters.
    var asked: String? { let w = words.trimmingCharacters(in: .whitespacesAndNewlines); return w.isEmpty ? nil : String(w.prefix(100)) }
    public var isPlain: Bool { asked == nil && category == nil && letter == nil && !isSaved }
}

extension API {
    /// A flashcard of this word among the student's own questions.
    public func flashcard(of word: String, course: String, language: String, token: String) async throws { _ = try await send(request("POST", "dictionary/\(word)/flashcard", token: token, body: ["course_id": course, "language": language])) }
    private struct Saved: Decodable { let is_favourite: Bool }
    private func at(word: String) -> String { "dictionary/" + word.replacing("/", with: "") }
    public func dictionary(_ q: DictionaryQuery, page: Int = 1, token: String) async throws -> DictionaryList {
        // First letters are English ones only: the server asks for the language with them.
        try await read(DictionaryList.self, request("GET", "dictionary", token: token, query: ["q": q.asked, "lang": language, "category": q.category, "letter": language == "en" ? q.letter : nil, "favourites": q.isSaved ? "1" : nil, "sort": q.isAlphabetical ? "az" : "for_you", "page": String(page), "per_page": "30"]))
    }
    public func wordsForMe(token: String) async throws -> [DictionaryEntry] { try await read(DictionaryList.self, request("GET", "dictionary/for-you", token: token, query: ["lang": language])).words }
    public func dictionaryShelves(token: String) async throws -> DictionaryShelves { try await read(DictionaryShelves.self, request("GET", "dictionary/categories", token: token)) }
    public func word(_ id: String, token: String) async throws -> DictionaryEntry { try await read(Wrapped<DictionaryEntry>.self, request("GET", at(word: id), token: token)).data }
    public func save(word id: String, _ on: Bool, token: String) async throws -> Bool { try await read(Wrapped<Saved>.self, request(on ? "POST" : "DELETE", at(word: id) + "/favourite", token: token)).data.is_favourite }
    /// The link runs out after a while: a refusal is answered with the word asked for again, once.
    public func picture(of e: DictionaryEntry, token: String) async throws -> Data {
        func bytes(_ p: DictionaryEntry.Picture) async throws -> Data { var r = try open(p.url); r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization"); return try await send(r) }
        guard let p = e.picture else { throw APIError.unreadable(status: 0) }
        do { return try await bytes(p) } catch APIError.refused(403, _) { guard let new = try await word(e.id, token: token).picture else { throw APIError.unreadable(status: 0) }; return try await bytes(new) }
    }
}
