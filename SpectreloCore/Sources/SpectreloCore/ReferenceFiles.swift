import Foundation

/// Files of other reference programs (RIS and BibTeX), read and written on the phone. What cannot be read is counted, never guessed.
public struct ReferenceFile: Equatable, Sendable {
    public static let most = 500, mostBytes = 5 * 1024 * 1024
    public private(set) var works: [CitedWork] = [], skipped = 0
    /// nil: neither of the two kinds.
    public init?(_ text: String) {
        let t = text.replacing("\u{FEFF}", with: "")
        let lines = t.split(whereSeparator: \.isNewline)
        if lines.contains(where: { $0.trimmingPrefix(while: \.isWhitespace).prefixMatch(of: /TY {2}?-/) != nil }) { ris(lines.map(String.init)) }
        else if t.contains(/@[A-Za-z]+\s*[{(]/) { bibtex(t) } else { return nil }
    }

    /// "Family, Given", "Family AB", "Given Family", or an organisation.
    static func person(_ raw: String, ris: Bool, isBraced: Bool = false) -> CitedPerson {
        let s = raw.tidy
        if isBraced { return CitedPerson(literal: s) }
        if let comma = s.firstIndex(of: ",") { return CitedPerson(family: String(s[..<comma]).tidy, given: s[s.index(after: comma)...].replacing(",", with: " ").tidy) }
        let p = s.split(separator: " ").map(String.init)
        guard let last = p.last, p.count > 1 else { return CitedPerson(literal: s) }
        if p.count == 2, last.count <= 3, last.allSatisfy(\.isUppercase) { return CitedPerson(family: p[0], given: last.map { "\($0)." }.joined(separator: " ")) }
        if ris { return CitedPerson(literal: s) }
        let small: Set<String> = ["van", "von", "der", "den", "de", "del", "da", "di", "du", "la", "le", "bin", "al", "el"]
        var i = p.count - 1; while i > 1, small.contains(p[i - 1].lowercased()) { i -= 1 }
        return CitedPerson(family: p[i...].joined(separator: " "), given: p[..<i].joined(separator: " "))
    }
    private static func number(_ s: String?) -> String { (s ?? "").replacing(/(?i)^https?:\/\/(dx\.)?doi\.org\//, with: "") }
    private static func doi(_ s: String?) -> String { let d = number(s); return d.prefixMatch(of: /10\.\d{4,9}\//) == nil ? "" : d.lowercased() }
    private static func web(_ s: String?) -> String { s.flatMap { $0.wholeMatch(of: /https?:\/\/\S+/) == nil ? nil : $0 } ?? "" }
    private static func isbn(_ s: String?) -> String { s.flatMap { $0.wholeMatch(of: /[0-9Xx\- ]{10,17}/) == nil ? nil : $0 } ?? "" }

    // MARK: RIS

    private static let risKinds: [String: CitedWork.Kind] = ["JOUR": .article, "JFULL": .article, "EJOUR": .article, "MGZN": .article, "ABST": .article, "INPR": .article, "BOOK": .book, "EBOOK": .book, "EDBOOK": .book, "CHAP": .chapter, "ECHAP": .chapter,
                                                             "ELEC": .website, "WEB": .website, "BLOG": .website, "RPRT": .guideline, "GOVDOC": .guideline, "STAND": .guideline, "SLIDE": .lecture, "LECT": .lecture]
    private static func date(_ s: String?) -> (year: Int?, month: Int?, day: Int?) {
        guard let m = (s ?? "").tidy.prefixMatch(of: /(\d{4})(?:[\/-](\d{1,2})?)?(?:[\/-](\d{1,2})?)?/) else { return (nil, nil, nil) }
        let month = m.2.flatMap { Int($0) }.flatMap { (1...12).contains($0) ? $0 : nil }
        return (Int(m.1), month, month == nil ? nil : m.3.flatMap { Int($0) })
    }
    private mutating func ris(_ lines: [String]) {
        var now: [String: [String]]?, last = ""
        func end(_ me: inout ReferenceFile) { if let f = now { if let w = Self.ris(f) { me.works.append(w) } else { me.skipped += 1 } }; now = nil }
        for line in lines {
            if let m = line.wholeMatch(of: /([A-Z][A-Z0-9]) {1,2}-(?: (.*))?/) {
                let tag = String(m.1)
                if tag == "TY" { end(&self); now = [:] }
                if tag == "ER" { end(&self); continue }
                guard now != nil else { continue }
                now![tag, default: []].append(String(m.2 ?? "").trimmingCharacters(in: .whitespaces)); last = tag
            } else if let n = now?[last]?.count, n > 0 { now![last]![n - 1] += " " + line.trimmingCharacters(in: .whitespaces) }
        }
        end(&self)
    }
    private static func ris(_ f: [String: [String]]) -> CitedWork? {
        func first(_ tags: String...) -> String { tags.lazy.compactMap { f[$0]?.first?.tidy }.first { !$0.isEmpty } ?? "" }
        func people(_ tags: String...) -> [CitedPerson] { tags.flatMap { f[$0] ?? [] }.filter { !$0.isEmpty }.map { person($0, ris: true) } }
        var w = CitedWork(); w.title = first("TI", "T1", "CT"); guard !w.title.isEmpty else { return nil }
        w.kind = risKinds[first("TY")] ?? .other; w.origin = "import"
        let isPaper = w.kind == .article, day = date(first("DA", "PY", "Y1")), seen = date(first("Y2")), from = first("SP"), to = first("EP")
        w.authors = people("AU", "A1"); w.editors = w.kind == .chapter || w.kind == .book ? people("A2", "ED") : people("ED")
        w.container = isPaper ? first("T2", "JF", "JO", "J1", "J2") : first("T2", "BT", "T3"); w.containerShort = isPaper ? first("J2", "JA", "J1") : ""
        w.year = day.year ?? date(first("PY", "Y1")).year; if day.year != nil { w.month = day.month; w.day = day.day }
        w.volume = first("VL"); w.issue = first("IS"); w.pages = !from.isEmpty && !to.isEmpty ? "\(from)-\(to)" : from; w.publisher = first("PB"); w.place = first("CY", "PP"); w.edition = first("ET")
        w.doi = doi(first("DO", "M3")); w.pmid = first("AN").wholeMatch(of: /(?i)(?:PMID:?\s*)?(\d{1,9})/).map { String($0.1) } ?? ""; w.isbn = isbn(first("SN")); w.url = web(first("UR", "L2"))
        if let y = seen.year, let m = seen.month, let d = seen.day { w.accessed = "\(y)-\(two(m))-\(two(d))" }
        w.notes = first("N1"); w.abstract = first("AB", "N2"); w.tags = Array((f["KW"] ?? []).map { String($0.tidy.prefix(40)) }.filter { !$0.isEmpty }.prefix(20))
        return w
    }
    private static func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    public static func ris(_ all: [CitedWork]) -> String {
        let kinds: [CitedWork.Kind: String] = [.article: "JOUR", .book: "BOOK", .chapter: "CHAP", .website: "ELEC", .guideline: "RPRT"]
        var out: [String] = []
        func tag(_ t: String, _ v: String) { if !v.tidy.isEmpty { out.append("\(t)  - \(v.tidy)") } }
        func name(_ p: CitedPerson) -> String { p.literal.tidy.isEmpty ? [p.family.tidy, p.given.tidy].filter { !$0.isEmpty }.joined(separator: ", ") : p.literal }
        for w in all {
            tag("TY", kinds[w.kind] ?? "GEN"); w.authors.forEach { tag("AU", name($0)) }; w.editors.forEach { tag("A2", name($0)) }
            tag("TI", w.title); tag("T2", w.container); if w.kind == .article { tag("J2", w.containerShort) }
            if let y = w.year { tag("PY", "\(y)"); tag("DA", "\(y)/\(w.month.map(two) ?? "")/\(w.month == nil ? "" : w.day.map(two) ?? "")/") }
            let ends = w.pages.dashed("-").split(separator: "-", maxSplits: 1).map(String.init)
            tag("VL", w.volume); tag("IS", w.issue); tag("SP", ends.first ?? ""); tag("EP", ends.count > 1 ? ends[1] : ""); tag("ET", w.edition); tag("PB", w.publisher); tag("CY", w.place); tag("SN", w.isbn); tag("DO", w.doi)
            if !w.pmid.isEmpty { tag("AN", "PMID: \(w.pmid)") }
            tag("UR", w.url); tag("Y2", w.accessed.replacing("-", with: "/")); w.tags.forEach { tag("KW", $0) }; tag("N1", w.notes); out += ["ER  - ", ""]
        }
        return out.joined(separator: "\r\n")
    }

    // MARK: BibTeX

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    private static let bibKinds: [String: CitedWork.Kind] = ["article": .article, "book": .book, "booklet": .book, "inbook": .chapter, "incollection": .chapter, "inproceedings": .chapter, "conference": .chapter,
                                                             "online": .website, "electronic": .website, "www": .website, "techreport": .guideline, "report": .guideline, "manual": .guideline]
    /// Accents, escaped signs, dashes and braces of LaTeX as plain words.
    static func plain(_ s: String) -> String {
        let marks: [Character: String] = ["'": "\u{301}", "`": "\u{300}", "\"": "\u{308}", "^": "\u{302}", "~": "\u{303}", "c": "\u{327}", "v": "\u{30C}"]
        let letters = ["ss": "ß", "o": "ø", "O": "Ø", "ae": "æ", "AE": "Æ", "aa": "å", "AA": "Å", "l": "ł", "L": "Ł"]
        var t = s.replacing(/\\(['`"^~]|[cv](?=[\s{]))\s*\{?\\?([A-Za-z])\}?/) { m in (String(m.2) + (marks[m.1.first!] ?? "")).precomposedStringWithCanonicalMapping }
        t = t.replacing(/\\(ss|ae|AE|aa|AA|o|O|l|L)\b\s*(\{\})?/) { m in letters[String(m.1)] ?? "" }
        t = t.replacing("\\textbackslash{}", with: "\u{1}").replacing("\\textasciitilde{}", with: "\u{2}").replacing("\\textasciicircum{}", with: "^")
        t = t.replacing("---", with: "—").replacing(/\\textendash(\{\})?|--/, with: "–").replacing(/\\([&%$#_])/) { m in String(m.1) }
        t = t.replacing(/\\(?:emph|textit|textbf|textsc|mathrm|text)\s*\{([^{}]*)\}/) { m in String(m.1) }
        return t.replacing(/[{}]/, with: "").replacing("~", with: " ").replacing("\u{1}", with: "\\").replacing("\u{2}", with: "~").tidy
    }
    private mutating func bibtex(_ text: String) {
        let s = Array(text); var i = 0, macros = Dictionary(uniqueKeysWithValues: Self.months.enumerated().map { ($1, "\($0 + 1)") })
        func gap() { while i < s.count, s[i].isWhitespace { i += 1 } }
        func word(_ ok: (Character) -> Bool) -> String { let a = i; while i < s.count, ok(s[i]) { i += 1 }; return String(s[a..<i]) }
        func block(_ open: Character, _ close: Character) -> String? {
            let a = i; var depth = 0
            while i < s.count {
                if s[i] == "\\" { i += 2; continue }
                if s[i] == open { depth += 1 } else if s[i] == close { depth -= 1; if depth == 0 { i += 1; return String(s[(a + 1)..<(i - 1)]) } }
                i += 1
            }
            return nil
        }
        func value() -> String? {
            var out = ""
            while true {
                gap(); guard i < s.count else { return nil }
                if s[i] == "{" { guard let v = block("{", "}") else { return nil }; out += v }
                else if s[i] == "\"" {
                    i += 1; let a = i; var depth = 0
                    while i < s.count, !(s[i] == "\"" && depth == 0) { if s[i] == "\\" { i += 1 } else if s[i] == "{" { depth += 1 } else if s[i] == "}" { depth -= 1 }; i += 1 }
                    guard i < s.count else { return nil }; out += String(s[a..<i]); i += 1
                } else { let w = word { $0.isLetter || $0.isNumber || "_:.+-".contains($0) }; guard !w.isEmpty else { return nil }; out += macros[w.lowercased()] ?? w }
                gap(); if i < s.count, s[i] == "#" { i += 1 } else { return out }
            }
        }
        while let at = s[min(i, s.count)...].firstIndex(of: "@") {
            i = at + 1; let kind = word(\.isLetter).lowercased(); gap()
            guard !kind.isEmpty, i < s.count, s[i] == "{" || s[i] == "(" else { continue }
            let open = s[i], close: Character = open == "{" ? "}" : ")"
            if kind == "comment" || kind == "preamble" { _ = block(open, close); continue }
            i += 1; gap(); if kind != "string" { _ = word { $0 != "," && $0 != close && !$0.isWhitespace } }
            var fields: [String: String] = [:], isWhole = false
            while i < s.count {
                gap(); guard i < s.count else { break }
                if s[i] == close { i += 1; isWhole = true; break }
                if s[i] == "," { i += 1; continue }
                let name = word { $0.isLetter || $0.isNumber || "_:.-".contains($0) }.lowercased(); gap()
                guard !name.isEmpty, i < s.count, s[i] == "=" else { break }
                i += 1; guard let v = value() else { break }; fields[name] = v
            }
            if kind == "string" { macros.merge(fields) { $1 }; continue }
            if isWhole, let w = Self.bib(kind, fields) { works.append(w) } else { skipped += 1 }
        }
    }
    /// "A and B and {C and D}" at its outer "and".
    private static func people(_ s: String?) -> [CitedPerson] {
        var out: [String] = [], now: [Substring] = [], depth = 0
        for w in (s ?? "").split(whereSeparator: \.isWhitespace) {
            if depth == 0, w.lowercased() == "and" { out.append(now.joined(separator: " ")); now = [] } else { now.append(w); depth += w.count { $0 == "{" } - w.count { $0 == "}" } }
        }
        out.append(now.joined(separator: " "))
        return out.filter { !$0.isEmpty }.map { person(plain($0), ris: false, isBraced: $0.wholeMatch(of: /\{.*\}/) != nil && $0.prefixMatch(of: /\{[^{}]*\},/) == nil) }
    }
    private static func bib(_ kind: String, _ f: [String: String]) -> CitedWork? {
        func get(_ names: String...) -> String { names.lazy.compactMap { f[$0].map(plain) }.first { !$0.isEmpty } ?? "" }
        var w = CitedWork(); w.title = get("title"); guard !w.title.isEmpty else { return nil }
        w.kind = bibKinds[kind] ?? .other; w.url = web(get("url")); w.origin = "import"
        if kind == "misc", !w.url.isEmpty, get("journal", "publisher").isEmpty { w.kind = .website }
        let day = date(get("date")), m = get("month"), short = months.firstIndex(of: String(m.prefix(3)).lowercased()).map { $0 + 1 }
        w.authors = people(f["author"]); w.editors = people(f["editor"]); w.container = get("journal", "journaltitle", "booktitle", "organization", "howpublished", "series")
        w.containerShort = w.kind == .article ? get("shortjournal", "journal-abbrev", "journalabbrev") : ""; w.year = get("year").firstMatch(of: /\d{4}/).flatMap { Int($0.0) } ?? day.year
        w.month = (Int(m) ?? short).flatMap { (1...12).contains($0) ? $0 : nil } ?? day.month; w.day = day.day
        w.volume = get("volume"); w.issue = get("number", "issue"); w.pages = get("pages").dashed("-"); w.publisher = get("publisher", "institution", "school"); w.place = get("address", "location"); w.edition = get("edition")
        w.doi = doi(get("doi")); w.pmid = get("pmid").wholeMatch(of: /\d{1,9}/).map { String($0.0) } ?? ""; w.isbn = isbn(get("isbn")); w.accessed = get("urldate").wholeMatch(of: /\d{4}-\d{2}-\d{2}/).map { String($0.0) } ?? ""
        w.notes = get("note", "annote"); w.abstract = get("abstract"); w.tags = Array(get("keywords").split { $0 == "," || $0 == ";" }.map { String(String($0).tidy.prefix(40)) }.filter { !$0.isEmpty }.prefix(20))
        return w
    }
    public static func bibtex(_ all: [CitedWork]) -> String {
        let kinds: [CitedWork.Kind: String] = [.article: "article", .book: "book", .chapter: "incollection", .website: "online", .guideline: "techreport"]
        func safe(_ s: String) -> String { s.tidy.replacing(/[{}]/, with: "").replacing("\\", with: "\u{1}").replacing(/[&%$#_]/) { m in "\\\(m.0)" }.replacing("\u{1}", with: "\\textbackslash{}").replacing("~", with: "\\textasciitilde{}").replacing("^", with: "\\textasciicircum{}") }
        func names(_ p: [CitedPerson]) -> String { p.filter(\.isNamed).map { $0.literal.tidy.isEmpty ? [safe($0.family), safe($0.given)].filter { !$0.isEmpty }.joined(separator: ", ") : "{\(safe($0.literal))}" }.joined(separator: " and ") }
        var used: Set<String> = []
        return all.map { w in
            let p = w.authors.first, who = (p.map { $0.family.tidy.isEmpty ? $0.literal : $0.family } ?? "").tidy.split(separator: " ").first.map(String.init) ?? "anon", long = w.title.tidy.split(separator: " ").first { $0.count > 3 }.map(String.init) ?? "ref"
            let base = (who + (w.year.map { "\($0)" } ?? "") + long).folding(options: .diacriticInsensitive, locale: nil).lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            var key = base.isEmpty ? "ref" : base, n = 1; while !used.insert(key).inserted { n += 1; key = "\(base)x\(n)" }
            var f: [(String, String)] = [("author", names(w.authors)), ("editor", names(w.editors)), ("title", "{\(safe(w.title))}")]
            let home = safe(w.container)
            switch w.kind {
            case .article: f += [("journal", home), ("shortjournal", safe(w.containerShort))]; case .chapter: f.append(("booktitle", home)); case .website: f.append(("organization", home))
            case .guideline: f.append(("institution", w.publisher.isEmpty ? home : safe(w.publisher))); default: f.append(("howpublished", home))
            }
            f += [("year", w.year.map { "\($0)" } ?? ""), ("month", w.month.map { months[($0 - 1) % 12] } ?? ""), ("volume", safe(w.volume)), ("number", safe(w.issue)), ("pages", w.pages.tidy.dashed("--")), ("edition", safe(w.edition))]
            if w.kind != .guideline { f.append(("publisher", safe(w.publisher))) }
            f += [("address", safe(w.place)), ("isbn", safe(w.isbn)), ("doi", w.doi), ("pmid", w.pmid), ("url", w.url), ("urldate", w.accessed), ("keywords", safe(w.tags.joined(separator: ", "))), ("note", safe(w.notes))]
            let lines = f.filter { !$0.1.isEmpty }.map { $0.0 == "month" ? "  month = \($0.1)" : "  \($0.0) = {\($0.1)}" }
            return "@\(kinds[w.kind] ?? "misc"){\(key),\n\(lines.joined(separator: ",\n"))\n}\n"
        }
        .joined(separator: "\n")
    }
}
