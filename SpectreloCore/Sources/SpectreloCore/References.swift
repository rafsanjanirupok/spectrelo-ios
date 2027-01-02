import Foundation

/// Who wrote something: a person with family and given names, or one name for an organisation.
public struct CitedPerson: Hashable, Sendable, Decodable {
    public var family = "", given = "", literal = ""
    public init(family: String = "", given: String = "", literal: String = "") { self.family = family; self.given = given; self.literal = literal }
    public init(from d: any Decoder) throws { let c = try d.plan(); family = c.get("family") ?? ""; given = c.get("given") ?? ""; literal = c.get("literal") ?? "" }
    var isNamed: Bool { !(literal + family + given).tidy.isEmpty }
    var body: [String: any Sendable]? { !literal.tidy.isEmpty ? ["literal": literal.tidy] : !isNamed ? nil : family.tidy.isEmpty ? ["literal": given.tidy] : given.tidy.isEmpty ? ["family": family.tidy] : ["family": family.tidy, "given": given.tidy] }
}

/// What a citation is made of. An empty line means that nothing is known.
public struct CitedWork: Equatable, Sendable, Decodable {
    public enum Kind: String, CaseIterable, Sendable { case article = "journal_article", book, chapter, website, guideline, lecture, other }
    public static let shortestAbstract = 200
    public var kind = Kind.article, title = "", authors: [CitedPerson] = [], editors: [CitedPerson] = []
    public var container = "", containerShort = "", volume = "", issue = "", pages = "", publisher = "", place = "", edition = ""
    public var doi = "", pmid = "", isbn = "", url = "", accessed = "", notes = "", abstract = "", origin = "manual"
    public var year: Int?, month: Int?, day: Int?, tags: [String] = []
    public init() {}
    public init(from d: any Decoder) throws {
        let c = try d.plan(); func w(_ k: PlanKey) -> String { c.get(k) ?? "" }
        kind = Kind(rawValue: w("type")) ?? .other; title = w("title"); authors = c.list("authors"); editors = c.list("editors"); container = w("container_title"); containerShort = w("container_short")
        volume = w("volume"); issue = w("issue"); pages = w("pages"); publisher = w("publisher"); place = w("publisher_place"); edition = w("edition"); doi = w("doi"); pmid = w("pmid"); isbn = w("isbn")
        url = w("url"); accessed = String(w("accessed_on").prefix(10)); notes = w("notes"); abstract = w("abstract"); origin = c.get("origin") ?? "manual"; year = c.get("year"); month = c.get("month"); day = c.get("day"); tags = c.list("tags")
    }
    public var isReady: Bool { !title.tidy.isEmpty && (year.map { (1000...2100).contains($0) } ?? true) }
    var body: [String: any Sendable] {
        func w(_ s: String) -> any Sendable { let t = s.trimmingCharacters(in: .whitespacesAndNewlines); return orNull(t.isEmpty ? nil : t) }
        var b: [String: any Sendable] = ["type": kind.rawValue, "title": title.tidy, "authors": authors.compactMap(\.body), "editors": editors.compactMap(\.body), "origin": origin, "tags": Array(tags.prefix(20))]
        b["container_title"] = w(container); b["container_short"] = w(containerShort); b["volume"] = w(volume); b["issue"] = w(issue); b["pages"] = w(pages); b["publisher"] = w(publisher); b["publisher_place"] = w(place)
        b["edition"] = w(edition); b["doi"] = w(doi); b["pmid"] = w(pmid); b["isbn"] = w(isbn); b["url"] = w(url); b["accessed_on"] = w(accessed); b["notes"] = w(notes); b["abstract"] = w(abstract)
        b["year"] = orNull(year); b["month"] = orNull(month); b["day"] = orNull(month == nil ? nil : day)
        return b
    }
    /// One the student has already: the same DOI, the same PubMed number, or the same title and year.
    public func twin(in all: [Reference]) -> Reference? {
        func bare(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
        let t = bare(title)
        return all.first { r in
            let o = r.work
            return (!doi.isEmpty && doi.lowercased() == o.doi.lowercased()) || (!pmid.isEmpty && pmid == o.pmid) || (!t.isEmpty && t == bare(o.title) && year == o.year)
        }
    }
}

public struct Reference: Decodable, Identifiable, Equatable, Sendable {
    /// The student's own thing a reference belongs to.
    public enum Target: String, CaseIterable, Sendable { case sources, notes, questions, doubts, topics, courses }
    public struct Linked: Decodable, Identifiable, Equatable, Sendable {
        public let target: Target, thing: String, name: String, course: PlanCourse?
        public var id: String { "\(target.rawValue) \(thing)" }
        public init(from d: any Decoder) throws {
            let c = try d.plan(); guard let t = Target(rawValue: try c.must("type")) else { throw CocoaError(.coderInvalidValue) }
            target = t; thing = try c.must("id"); name = c.get("label") ?? ""; course = c.get("course")
        }
    }
    /// What the abstract says, in three lines; nil: the abstract does not say.
    public struct Summary: Decodable, Equatable, Sendable {
        public let aim: String?, method: String?, finding: String?
        public init(from d: any Decoder) throws { let c = try d.plan(); aim = c.get("aim"); method = c.get("method"); finding = c.get("finding") }
        var body: [String: any Sendable] { ["aim": orNull(aim), "method": orNull(method), "finding": orNull(finding)] }
    }
    private struct Link: Decodable { let type: String }
    public let id: String, work: CitedWork, isAway: Bool, links: Int, linked: [Linked], summary: Summary?
    public init(from d: any Decoder) throws {
        let c = try d.plan(), l: [Link] = c.list("links"), away: String? = c.get("archived_at")
        id = try c.must("id"); work = try CitedWork(from: d); isAway = away != nil; links = l.count; linked = c.list("linked"); summary = c.get("ai_summary")
    }
}
/// What was found under a DOI or a PubMed number, and the same one if the student has it.
public struct FoundWork: Decodable, Sendable {
    private struct Meta: Decodable { let existing_id: String? }
    public let work: CitedWork, existing: String?
    public init(from d: any Decoder) throws { let c = try d.plan(), m: Meta? = c.get("meta"); work = try c.must("data"); existing = m?.existing_id }
}

extension API {
    public func references(token: String) async throws -> [Reference] { try await read(Wrapped<PlanRows<Reference>>.self, request("GET", "references", token: token, query: ["include_archived": "1"])).data.rows }
    public func awayReferences(token: String) async throws -> [AwayThing] { try await read(Wrapped<ReadableList<AwayThing>>.self, request("GET", "references", token: token, query: ["include_archived": "1"])).data.all.filter(\.isAway) }
    /// The ones that belong to one thing, or to a subject and all that is in it.
    public func references(of t: Reference.Target, _ id: String, token: String) async throws -> [Reference] {
        try await read(Wrapped<PlanRows<Reference>>.self, request("GET", "references", token: token, query: t == .courses ? ["course_id": id] : ["linked_type": t.rawValue, "linked_id": id])).data.rows
    }
    public func reference(_ id: String, token: String) async throws -> Reference { try await read(Wrapped<Reference>.self, request("GET", "references/\(id)", token: token)).data }
    public func save(work: CitedWork, id: String?, token: String) async throws -> Reference { try await plan(id == nil ? "POST" : "PATCH", id.map { "references/\($0)" } ?? "references", work.body, as: Reference.self, token: token) }
    public func bring(works: [CitedWork], token: String) async throws { try await plan("POST", "references/bulk", ["references": works.map(\.body)], token: token) }
    /// Only the number is sent.
    public func findWork(_ number: String, token: String) async throws -> FoundWork { try await read(FoundWork.self, slow(request("POST", "references/lookup", token: token, body: ["identifier": number]))) }
    public func linkable(_ t: Reference.Target, search: String, token: String) async throws -> [Reference.Linked] {
        try await read(Wrapped<PlanRows<Reference.Linked>>.self, request("GET", "references/linkable", token: token, query: ["type": t.rawValue, "q": search.tidy.isEmpty ? nil : String(search.tidy.prefix(100))])).data.rows
    }
    public func link(_ id: String, to t: Reference.Target, _ thing: String, isOn: Bool, token: String) async throws { try await plan(isOn ? "POST" : "DELETE", "references/\(id)/links", ["type": t.rawValue, "id": thing], token: token) }
    public func summary(of id: String, token: String) async throws -> Reference.Summary { try await read(Wrapped<Reference.Summary>.self, slow(request("POST", "references/\(id)/summary", token: token))).data }
    /// nil takes it away.
    public func keep(summary: Reference.Summary?, of id: String, token: String) async throws { try await plan(summary == nil ? "DELETE" : "PUT", "references/\(id)/summary", summary?.body, token: token) }
}

extension StringProtocol {
    /// One line without needless gaps.
    var tidy: String { String(self).split(whereSeparator: \.isWhitespace).joined(separator: " ") }
}
extension String {
    fileprivate var stopped: String { last.map { ".?!".contains($0) } == true ? self : self + "." }
    func dashed(_ dash: String) -> String { replacing(/\s*[-–—]+\s*/, with: dash) }
}

// MARK: Citations

public enum CitationStyle: String, CaseIterable, Sendable { case apa, vancouver }

/// A citation in one of the two styles. Its words are always English, as the styles want them; titles stay as they were written.
public struct CitedLine: Equatable, Sendable {
    public struct Part: Equatable, Sendable { public var words: String; public let isItalic: Bool }
    public private(set) var parts: [Part] = []
    public var plain: String { parts.map(\.words).joined() }
    public init(_ w: CitedWork, _ s: CitationStyle) { if s == .apa { apa(w) } else { add(Self.vancouver(w)) } }
    private mutating func add(_ s: String, _ italic: Bool = false) {
        guard !s.isEmpty else { return }
        if let l = parts.indices.last, parts[l].isItalic == italic { parts[l].words += s } else { parts.append(Part(words: s, isItalic: italic)) }
    }
    /// A list of them: APA goes by name, Vancouver keeps the order and counts.
    public static func list(_ all: [CitedWork], _ s: CitationStyle) -> [String] {
        if s == .vancouver { return all.enumerated().map { "\($0 + 1). " + CitedLine($1, s).plain } }
        func key(_ w: CitedWork) -> String { let a = apaAuthors(w.authors); return (a.isEmpty ? w.title.tidy : a).lowercased() }
        let en = Locale(identifier: "en")
        return all.sorted { a, b in let c = key(a).compare(key(b), locale: en); return c == .orderedSame ? (a.year ?? 0) < (b.year ?? 0) : c == .orderedAscending }.map { CitedLine($0, s).plain }
    }

    private static let months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static func month(_ m: Int?) -> String? { m.flatMap { months.indices.contains($0 - 1) ? months[$0 - 1] : nil } }
    /// "Fernando P." is F and P, "Jean-Paul" is J-P, "FP" is F and P.
    static func initials(_ given: String) -> [String] {
        given.tidy.split(separator: " ").flatMap { t -> [String] in
            let bare = t.replacing(".", with: "")
            if bare.isEmpty { return [] }
            if bare.contains("-") { return [bare.split(separator: "-").compactMap { $0.first?.uppercased() }.joined(separator: "-")] }
            if (2...3).contains(bare.count), bare.allSatisfy(\.isUppercase) { return bare.map { String($0) } }
            return [bare.prefix(1).uppercased()]
        }
    }
    private static func apaInitials(_ g: String) -> String { initials(g).map { $0.split(separator: "-").map { "\($0)." }.joined(separator: "-") }.joined(separator: " ") }
    static func apaAuthors(_ all: [CitedPerson]) -> String {
        let n = all.filter(\.isNamed).map { p -> String in
            if !p.literal.tidy.isEmpty { return p.literal.tidy }
            if p.family.tidy.isEmpty { return p.given.tidy }
            let i = apaInitials(p.given); return i.isEmpty ? p.family.tidy : "\(p.family.tidy), \(i)"
        }
        guard let last = n.last, n.count > 1 else { return n.first ?? "" }
        return n.count > 20 ? n.prefix(19).joined(separator: ", ") + ", . . . " + last : n.dropLast().joined(separator: ", ") + ", & " + last
    }
    private static func apaEditors(_ all: [CitedPerson]) -> String {
        let n = all.filter(\.isNamed).map { p in !p.literal.tidy.isEmpty ? p.literal.tidy : [apaInitials(p.given), p.family.tidy].filter { !$0.isEmpty }.joined(separator: " ") }
        guard let last = n.last else { return "" }
        let names = n.count == 1 ? last : n.count == 2 ? "\(n[0]) & \(last)" : n.dropLast().joined(separator: ", ") + ", & " + last
        return names + (n.count == 1 ? " (Ed.)" : " (Eds.)")
    }
    static func vancouverAuthors(_ all: [CitedPerson]) -> String {
        let n = all.filter(\.isNamed).map { p -> String in
            if !p.literal.tidy.isEmpty { return p.literal.tidy }
            if p.family.tidy.isEmpty { return p.given.tidy }
            return [p.family.tidy, initials(p.given).joined().replacing("-", with: "")].filter { !$0.isEmpty }.joined(separator: " ")
        }
        return n.count > 6 ? n.prefix(6).joined(separator: ", ") + ", et al" : n.joined(separator: ", ")
    }
    /// "7" is "7th ed."; a first edition is not said.
    static func edition(_ s: String) -> String {
        let e = s.tidy.replacing(/(?i)\s*\b(edition|ed\.?)$/, with: "")
        if e.isEmpty || e == "1" || e.lowercased() == "1st" { return "" }
        guard let n = Int(e) else { return e + " ed." }
        let end = (11...13).contains(n % 100) ? "th" : n % 10 == 1 ? "st" : n % 10 == 2 ? "nd" : n % 10 == 3 ? "rd" : "th"
        return "\(n)\(end) ed."
    }
    /// 2603-2615 is written 2603-15.
    static func shortPages(_ p: String) -> String {
        let t = p.tidy.dashed("-"), ends = t.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard ends.count == 2, ends[0].count == ends[1].count, ends.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return t }
        let same = min(zip(ends[0], ends[1]).prefix { $0 == $1 }.count, ends[0].count - 1)
        return "\(ends[0])-\(ends[1].dropFirst(same))"
    }
    private static func day(_ s: String) -> (Int, Int, Int)? { let p = s.prefix(10).split(separator: "-").compactMap { Int($0) }; return p.count == 3 && (1...12).contains(p[1]) ? (p[0], p[1], p[2]) : nil }

    private mutating func apa(_ w: CitedWork) {
        let authors = Self.apaAuthors(w.authors), title = w.title.tidy, home = w.container.tidy, publisher = w.publisher.tidy
        var date = w.year.map { "\($0)" } ?? "n.d."
        if w.kind == .website || w.kind == .lecture, w.year != nil, let m = Self.month(w.month) { date += ", \(m)" + (w.day.map { " \($0)" } ?? "") }
        func isAuthor(_ n: String) -> Bool { w.authors.count == 1 && !n.isEmpty && w.authors[0].literal.tidy.lowercased() == n.lowercased() }
        func details(pages: Bool) -> String {
            let p = w.pages.tidy, word = p.contains(/[-–—]/) ? "pp. " : "p. "
            var all: [String] = [Self.edition(w.edition)]; if pages, !p.isEmpty { all.append(word + p.dashed("–")) }
            all.removeAll(where: \.isEmpty)
            return all.isEmpty ? "" : " (\(all.joined(separator: ", ")))"
        }
        func name() {
            if w.kind == .article || w.kind == .chapter { add(title.stopped); return }
            let more = w.kind == .lecture ? " [Lecture]" : w.kind == .website ? "" : details(pages: false)
            add(title, true); add(more); if !more.isEmpty || title.stopped != title { add(".") }
        }
        if authors.isEmpty { name(); add(" (\(date)).") } else { add("\(authors.stopped) (\(date)). "); name() }
        switch w.kind {
        case .article:
            if !home.isEmpty {
                add(" "); add(home, true)
                if !w.volume.tidy.isEmpty { add(", "); add(w.volume.tidy, true) }
                if !w.issue.tidy.isEmpty { add("(\(w.issue.tidy))") }
                if !w.pages.tidy.isEmpty { add(", " + w.pages.tidy.dashed("–")) }
                add(".")
            }
        case .chapter:
            let e = Self.apaEditors(w.editors)
            add(" In " + (e.isEmpty ? "" : e + ", ")); add(home, true); add(details(pages: true) + "."); if !publisher.isEmpty { add(" " + publisher.stopped) }
        default:
            let site = w.kind == .website ? home : "", by = !publisher.isEmpty ? publisher : w.kind == .website ? "" : home
            if !site.isEmpty, !isAuthor(site) { add(" " + site.stopped) }
            if !by.isEmpty, !isAuthor(by), by != site { add(" " + by.stopped) }
        }
        if !w.doi.tidy.isEmpty { add(" https://doi.org/" + w.doi.tidy) } else if !w.url.tidy.isEmpty {
            if w.year == nil, let a = Self.day(w.accessed), let m = Self.month(a.1) { add(" Retrieved \(m) \(a.2), \(a.0), from \(w.url.tidy)") } else { add(" " + w.url.tidy) }
        }
    }

    private static func vancouver(_ w: CitedWork) -> String {
        let authors = vancouverAuthors(w.authors), editors = vancouverAuthors(w.editors), editorWord = w.editors.count(where: \.isNamed) == 1 ? "editor" : "editors"
        let title = w.title.tidy, home = w.container.tidy, url = w.url.tidy, doi = w.doi.tidy, edition = edition(w.edition)
        var date = w.year.map { "\($0)" } ?? ""
        if w.year != nil, let m = month(w.month) { date += " \(m.prefix(3))"; if let d = w.day { date += " \(d)" } }
        let isOnline = !url.isEmpty && doi.isEmpty && [.website, .guideline, .other, .lecture].contains(w.kind)
        func printed(by p: String) -> String { let at = w.place.tidy, who = at.isEmpty ? p : p.isEmpty ? at : "\(at): \(p)"; return [who, date].filter { !$0.isEmpty }.joined(separator: "; ") }
        var all: [String] = []
        if !authors.isEmpty { all.append(authors.stopped) } else if !editors.isEmpty, w.kind != .chapter { all.append("\(editors), \(editorWord).") }
        let medium = w.kind == .lecture ? " [lecture]" : isOnline ? " [Internet]" : ""
        all.append(medium.isEmpty ? title.stopped : (title.hasSuffix(".") ? String(title.dropLast()) : title) + medium + ".")
        switch w.kind {
        case .article:
            let journal = w.containerShort.tidy.isEmpty ? home : w.containerShort.tidy; if !journal.isEmpty { all.append(journal.stopped) }
            var part = w.volume.tidy; if !w.issue.tidy.isEmpty { part += "(\(w.issue.tidy))" }; if !w.pages.tidy.isEmpty { part += ":" + shortPages(w.pages) }
            let tail = part.isEmpty ? date : "\(date);\(part)"
            if !tail.isEmpty { all.append(tail.stopped) }
        case .chapter:
            all.append("In: " + (editors.isEmpty ? "" : "\(editors), \(editorWord). ") + (home.isEmpty ? "" : home.stopped)); all.append(edition)
            let p = printed(by: w.publisher.tidy); if !p.isEmpty { all.append(p.stopped) }
            if !w.pages.tidy.isEmpty { all.append("p. " + w.pages.tidy.dashed("-").stopped) }
        default:
            all.append(edition)
            var p = printed(by: w.publisher.tidy.isEmpty ? home : w.publisher.tidy)
            if isOnline, let a = day(w.accessed), let m = month(a.1) { p += " [cited \(a.0) \(m.prefix(3)) \(a.2)]" }
            if !p.isEmpty { all.append(p + ".") }
        }
        if isOnline { all.append("Available from: " + url) }
        if !doi.isEmpty { all.append("doi:" + doi) }
        return all.joined(separator: " ").tidy
    }
}
