import Foundation

/// A question of the student's own bank. Its answer (`key`) comes only when the server may show it.
public struct OwnQuestion: Decodable, Identifiable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Codable, Sendable {
        case choice = "single_best", several = "multiple_correct", trueFalse = "true_false", card = "flashcard", blanks = "cloze", short = "short_answer", sum = "calculation", statements = "multiple_tf", written = "structured", covered = "image_occlusion", compared = "image_comparison"
        /// Written in the app's editor. A covered picture has an editor of its own.
        public static let typed: [Kind] = [.choice, .several, .trueFalse, .card, .blanks, .short, .sum, .statements, .written, .compared]
    }
    public struct Option: Codable, Hashable, Identifiable, Sendable {
        public var id: String, text: String
        public init(id: String, text: String) { self.id = id; self.text = text }
    }
    /// A part of a written question. The points and the model answer belong to the key.
    public struct Part: Decodable, Equatable, Identifiable, Sendable {
        public let id: String, prompt: String, marks: Double, model: String?, points: [String]
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); prompt = c.get("prompt") ?? ""; marks = c.get("marks") ?? 0; model = c.get("model_answer"); points = c.list("points") }
        public init(id: String, prompt: String, marks: Double, model: String? = nil, points: [String] = []) { self.id = id; self.prompt = prompt; self.marks = marks; self.model = model; self.points = points }
    }
    public struct Sum: Decodable, Equatable, Sendable {
        public let answer: Double?, unit: String?, tolerance: Double, isPercent: Bool
        public init(from d: any Decoder) throws { let c = try d.plan(); answer = c.get("answer"); unit = c.get("unit"); tolerance = c.get("tolerance") ?? 0; isPercent = (c.get("tolerance_type") as String?) == "percent" }
        public init(answer: Double?, unit: String?, tolerance: Double = 0, isPercent: Bool = false) { self.answer = answer; self.unit = unit; self.tolerance = tolerance; self.isPercent = isPercent }
        /// Where a typed number still counts as right. nil: only the answer itself does.
        public var range: ClosedRange<Double>? {
            guard let answer, tolerance > 0 else { return nil }
            let room = isPercent ? abs(answer) * tolerance / 100 : tolerance; return (answer - room)...(answer + room)
        }
    }
    public struct Paper: Codable, Hashable, Sendable {
        public var label: String, year: Int
        public init(label: String, year: Int) { self.label = label; self.year = year }
    }
    /// Questions that share one story or one list of options.
    public struct Case: Decodable, Equatable, Sendable { public let title: String?, stem: String?; public init(from d: any Decoder) throws { let c = try d.plan(); title = c.get("title"); stem = c.get("stem") } }
    public struct Box: Decodable, Equatable, Identifiable, Sendable {
        /// Parts of the picture's width and height.
        public let id: String, isRound: Bool, x: Double, y: Double, w: Double, h: Double, label: String?
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); isRound = (c.get("shape") as String?) == "ellipse"; x = try c.must("x"); y = try c.must("y"); w = try c.must("w"); h = try c.must("h"); label = c.get("label") }
    }
    public struct Panel: Decodable, Equatable, Identifiable, Sendable { public let id: String, label: String?, image: ExamPicture?; public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); label = c.get("label"); image = c.get("image") } }
    public enum Media: Decodable, Equatable, Sendable {
        case covered(image: ExamPicture?, boxes: [Box], target: String?, hidesAll: Bool), compared([Panel], slides: Bool)
        public init(from d: any Decoder) throws {
            let c = try d.plan(), kind: String = try c.must("kind")
            switch kind {
            case "occlusion": self = .covered(image: c.get("image"), boxes: c.list("boxes"), target: c.get("target"), hidesAll: (c.get("mode") as String?) == "hide_all")
            case "comparison": self = .compared(c.list("images"), slides: (c.get("layout") as String?) == "slider")
            default: throw APIError.unreadable(status: 200)
            }
        }
    }

    public let id: String, type: String, variant: String?, version: Int, course: PlanCourse?, courseID: String?, topic: PlanTask.Topic?, status: String, isArchived: Bool, isInSet: Bool
    /// The picture with covered labels it belongs to.
    public let coveredSet: String?
    public let stem: String, options: [Option], parts: [Part], sum: Sum?, penalty: Double, minutes: Int?, story: Case?, caseID: String?
    public let picture: ExamPicture?, optionPictures: [String: ExamPicture]
    public var media: Media?, key: OwnKey, flaggedAt: String?
    public let difficulty: Int?, tags: [String], papers: [Paper], attempts: Int
    public var kind: Kind? { Kind(rawValue: type) }
    public var isRetired: Bool { status == "retired" }
    /// The server marks it. The others the student rates.
    public var isMarked: Bool { switch kind { case .choice, .several, .trueFalse, .sum, .statements: true; case .compared: variant == "which"; default: false } }
    /// A question of a set is changed together with its set, and pictures have an editor of their own: on the website.
    public var canEdit: Bool { kind.map { Kind.typed.contains($0) } == true && !isInSet }
    /// One line for lists: the blanks stand filled in.
    public var line: String {
        if kind == .covered, let m = key.model, !m.isEmpty { return m }
        guard kind == .blanks else { return stem }
        return OwnBlanks.pieces(stem).map { switch $0 { case .words(let w): w; case .blank(let a, _): "[\(a.isEmpty ? "…" : a)]" } }.joined()
    }
    public var marks: Double { parts.reduce(0) { $0 + $1.marks } }

    private struct Pictures: Decodable { let stem: ExamPicture?, options: [String: ExamPicture]; init(from d: any Decoder) throws { let c = try d.plan(); stem = c.get("stem"); options = c.map("options") } }
    private struct Marking: Decodable { let penalty: Double?, minutes: Int?; init(from d: any Decoder) throws { let c = try d.plan(); penalty = c.get("penalty"); minutes = c.get("time_minutes") } }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); type = try c.must("type"); stem = c.get("stem") ?? ""; variant = c.get("variant"); version = c.get("version") ?? 1
        course = c.get("course"); courseID = c.get("course_id") ?? course?.id; topic = c.get("topic"); status = c.get("status") ?? "active"; isArchived = (c.get("archived_at") as String?) != nil
        coveredSet = c.get("occlusion_set_id"); isInSet = coveredSet != nil || (c.get("case_set") as SetKind?)?.kind == "emq"
        let o: [Option] = c.list("options"); options = o.isEmpty && type == Kind.trueFalse.rawValue ? [Option(id: "true", text: "True"), Option(id: "false", text: "False")] : o; parts = c.list("parts"); sum = c.get("calculation"); story = c.get("case_set"); caseID = c.get("case_set_id")
        let m: Marking? = c.get("marking"), p: Pictures? = c.get("pictures")
        penalty = m?.penalty ?? 0; minutes = m?.minutes; picture = p?.stem; optionPictures = p?.options ?? [:]
        media = c.get("media"); key = try OwnKey(from: d); flaggedAt = c.get("flagged_at")
        difficulty = c.get("difficulty"); tags = c.list("tags"); papers = c.list("past_papers"); attempts = c.get("attempts_count") ?? 0
    }
    private struct SetKind: Decodable { let kind: String? }
    public mutating func learn(_ k: OwnKey) { key = k; if let m = k.media { media = m } }
}

/// What belongs to the answer. It comes with a question that was answered, shown or is looked at in the bank.
public struct OwnKey: Decodable, Equatable, Sendable {
    public let right: [String]?, model: String?, explanation: String?, mnemonic: String?, sum: OwnQuestion.Sum?, parts: [OwnQuestion.Part]?, media: OwnQuestion.Media?, picture: ExamPicture?
    private struct Pictures: Decodable { let explanation: ExamPicture?; init(from d: any Decoder) throws { explanation = try d.plan().get("explanation") } }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        right = c.get("correct_option_ids"); model = c.get("model_answer"); explanation = c.get("explanation"); mnemonic = c.get("mnemonic"); sum = c.get("calculation"); media = c.get("media")
        let p: [OwnQuestion.Part] = c.list("parts"); parts = p.contains { !$0.points.isEmpty } ? p : nil
        picture = (c.get("pictures") as Pictures?)?.explanation
    }
}

/// A sentence with blanks: `{{c1::answer}}` or `{{c1::answer::hint}}`. All blanks of a card open together.
public enum OwnBlanks {
    public enum Piece: Equatable, Sendable { case words(String), blank(answer: String, hint: String?) }
    public enum Fault: Sendable { case noBlank, empty, unbalanced, tooMany }
    public static let most = 20
    public static func pieces(_ stem: String) -> [Piece] {
        var all: [Piece] = [], last = stem.startIndex
        for m in stem.matches(of: #/\{\{c[0-9]{1,3}::([\s\S]*?)\}\}/#) {
            if m.range.lowerBound > last { all.append(.words(String(stem[last..<m.range.lowerBound]))) }
            let inside = String(m.output.1), cut = inside.range(of: "::")
            let answer = cut.map { String(inside[..<$0.lowerBound]) } ?? inside, hint = cut.map { String(inside[$0.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            all.append(.blank(answer: answer.trimmingCharacters(in: .whitespacesAndNewlines), hint: hint.isEmpty ? nil : hint))
            last = m.range.upperBound
        }
        if last < stem.endIndex { all.append(.words(String(stem[last...]))) }
        return all
    }
    /// The first thing that is wrong with it; the server looks again.
    public static func fault(_ stem: String) -> Fault? {
        var answers: [String] = [], rest = ""
        for p in pieces(stem) { switch p { case .words(let w): rest += w; case .blank(let a, _): answers.append(a) } }
        if answers.isEmpty { return .noBlank }
        if answers.count > most { return .tooMany }
        if answers.contains(where: \.isEmpty) { return .empty }
        return answers.contains { $0.contains("{{") } || rest.contains("{{") || rest.contains("}}") ? .unbalanced : nil
    }
}

/// A number as people type it: any digits, a comma or a point, and the unit after it. Read as the server reads it.
public enum OwnNumber {
    private static func clean(_ raw: String, _ unit: String?) -> String? {
        guard raw.count <= 60 else { return nil }
        var s = ""
        for c in raw where !c.isWhitespace && !"\u{200E}\u{200F}\u{061C}".contains(c) {
            if let n = c.wholeNumberValue, (0...9).contains(n) { s += String(n) } else { switch c { case "٫": s += "."; case "،": s += ","; case "٬": break; case "−", "–": s += "-"; default: s.append(c) } }
        }
        let u = (unit ?? "").filter { !$0.isWhitespace }
        if !u.isEmpty, s.count > u.count, s.suffix(u.count).lowercased() == u.lowercased() { s = String(s.dropLast(u.count)) }
        return s.wholeMatch(of: #/[+\-]?[0-9.,]+/#) == nil ? nil : s
    }
    /// "1,500" is 1.5 for some and 1500 for others.
    public static func isUnclear(_ raw: String, unit: String? = nil) -> Bool { clean(raw, unit)?.wholeMatch(of: #/[+\-]?[1-9][0-9]{0,2},[0-9]{3}/#) != nil }
    public static func read(_ raw: String, unit: String? = nil) -> Double? {
        guard var s = clean(raw, unit) else { return nil }
        let comma = s.lastIndex(of: ","), dot = s.lastIndex(of: ".")
        if let comma, let dot {
            s = comma > dot ? s.replacingOccurrences(of: ".", with: "").replacingOccurrences(of: ",", with: ".") : s.replacingOccurrences(of: ",", with: "")
        } else if comma != nil { s = s.replacingOccurrences(of: ",", with: s.filter { $0 == "," }.count == 1 ? "." : "") } else if s.filter({ $0 == "." }).count > 1 { s = s.replacingOccurrences(of: ".", with: "") }
        return s.wholeMatch(of: #/[+\-]?([0-9]+\.?[0-9]*|\.[0-9]+)/#) == nil ? nil : Double(s)
    }
}

// MARK: Writing one

/// A question as it is being written. It stays on the phone until the server has it.
public struct OwnQuestionDraft: Codable, Equatable, Sendable {
    public struct PartDraft: Codable, Equatable, Sendable {
        /// The points stand one on each line.
        public var prompt = "", marks = "2", model = "", points = ""
        public init() {}
        var lines: [String] { points.split(whereSeparator: \.isNewline).map { $0.replacing(#/^\s*(?:[-*•]|[0-9]+[.)])\s*/#) { _ in "" }.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } }
    }
    public enum Fault: Equatable, Sendable {
        case noCourse, noWords, noPictures, fewOptions, noRight, noAnswer, blanks(OwnBlanks.Fault), notANumber, unclearNumber, badTolerance, badMarks, noPrompt, noPoints, badMinutes
        /// Nothing is written there yet: the button waits, without a word of blame.
        public var isQuiet: Bool { let q: [Fault] = [.noCourse, .noWords, .noAnswer, .noPrompt]; return q.contains(self) }
    }
    public static let letters = ["a", "b", "c", "d", "e", "f", "g", "h"], penalties = [0, 0.25, 0.5, 1], mostParts = 8, mostTags = 20, mostPapers = 10
    public var id: String? = nil
    public var course: String? = nil
    public var topic: String? = nil
    public var kind = OwnQuestion.Kind.choice
    public var stem = ""
    public var options = ["a", "b", "c", "d"].map { OwnQuestion.Option(id: $0, text: "") }
    public var right: [String] = []
    public var model = ""
    public var explanation = ""
    public var mnemonic = ""
    public var difficulty: Int? = nil
    public var tags: [String] = []
    public var papers: [OwnQuestion.Paper] = []
    public var penalty = 0.0
    public var answer = ""
    public var unit = ""
    public var tolerance = ""
    public var isPercent = false
    public var parts = [PartDraft()]
    public var minutes = ""
    /// The old answer was wrong: what was answered before is marked again.
    public var corrects = false
    var caseID: String? = nil
    /// By place. Optional: a draft an older app left behind has none.
    var pictures: [String: ExamPicture]? = nil
    /// Two pictures beside each other: what is asked about them, how they lie. Optional for the same reason.
    public struct Pair: Codable, Equatable, Sendable {
        public var differs = false, slides = false, labels = ["", ""]
        public init() {}
    }
    var pair: Pair? = nil
    public var compared: Pair { get { pair ?? Pair() } set { pair = newValue } }
    public enum PicturePlace: Hashable, Sendable {
        case question, explanation, option(String), side(Int)
        public var key: String { switch self { case .question: "stem"; case .explanation: "explanation"; case .option(let id): "option-" + id; case .side(let n): "side-\(n)" } }
    }
    public func picture(at p: PicturePlace) -> ExamPicture? { pictures?[p.key] }
    public mutating func put(_ new: ExamPicture?, at p: PicturePlace) { var all = pictures ?? [:]; all[p.key] = new; pictures = all.isEmpty ? nil : all }
    public init(course: String?, topic: String? = nil, kind: OwnQuestion.Kind = .choice) { self.course = course; self.topic = topic; self.kind = kind }
    public init(_ q: OwnQuestion) {
        id = q.id; course = q.courseID; topic = q.topic?.id; kind = q.kind ?? .choice; stem = q.kind == .blanks ? q.key.model ?? q.stem : q.stem; caseID = q.caseID
        if !q.options.isEmpty, q.kind != .trueFalse { options = q.options }
        right = q.key.right ?? []; model = q.key.model ?? ""; explanation = q.key.explanation ?? ""; mnemonic = q.key.mnemonic ?? ""; difficulty = q.difficulty; tags = q.tags; papers = q.papers; penalty = q.penalty
        if let s = q.key.sum ?? q.sum { answer = Self.words(s.answer); unit = s.unit ?? ""; tolerance = s.tolerance == 0 ? "" : Self.words(s.tolerance); isPercent = s.isPercent }
        put(q.picture, at: .question); put(q.key.picture, at: .explanation)
        for (o, x) in q.optionPictures { put(x, at: .option(o)) }
        if case .compared(let all, let slides) = q.media {
            var c = Pair(); c.differs = q.variant == "differ"; c.slides = slides
            for (i, x) in all.prefix(2).enumerated() { put(x.image, at: .side(i)); c.labels[i] = x.label ?? "" }
            pair = c
        }
        let p = q.key.parts ?? q.parts
        if !p.isEmpty { parts = p.map { x in var d = PartDraft(); d.prompt = x.prompt; d.marks = Self.words(x.marks); d.model = x.model ?? ""; d.points = x.points.joined(separator: "\n"); return d } }
        minutes = q.minutes.map { String($0) } ?? ""
    }
    private static func words(_ n: Double?) -> String { n.map { $0 == $0.rounded() && abs($0) < 1e15 ? String(Int($0)) : String($0) } ?? "" }
    private static func trim(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines) }
    public var place: String { id ?? "new" }
    public var cleanStem: String { Self.trim(stem) }
    public var hasOptions: Bool { [.choice, .several, .statements].contains(kind) }
    private var filled: [OwnQuestion.Option] { options.filter { !Self.trim($0.text).isEmpty } }
    private var rightFilled: [String] { let ids = Set(filled.map(\.id)); return right.filter { ids.contains($0) } }
    private static func whole(_ s: String, _ range: ClosedRange<Int>) -> Int? { OwnNumber.read(s).flatMap { Int(exactly: $0) }.flatMap { range.contains($0) ? $0 : nil } }

    public mutating func setKind(_ k: OwnQuestion.Kind) {
        guard k != kind else { return }
        if k == .trueFalse { right = ["true"] } else if kind == .trueFalse { right = [] }
        if k == .choice { right = Array(right.prefix(1)) }
        if k == .compared { right = [] }
        kind = k
    }
    public mutating func mark(_ option: String) {
        if [.choice, .trueFalse, .compared].contains(kind) { right = [option] } else if let i = right.firstIndex(of: option) { right.remove(at: i) } else { right.append(option) }
    }
    public mutating func addBlank() {
        let n = OwnBlanks.pieces(stem).count { if case .blank = $0 { return true }; return false } + 1
        stem += (stem.isEmpty || stem.hasSuffix(" ") ? "" : " ") + "{{c\(n)::…}}"
    }
    public mutating func addOption() { let used = Set(options.map(\.id)); if options.count < 8, let l = Self.letters.first(where: { !used.contains($0) }) { options.append(.init(id: l, text: "")) } }
    public mutating func removeOption(_ id: String) { options.removeAll { $0.id == id }; right.removeAll { $0 == id }; put(nil, at: .option(id)) }

    public var fault: Fault? {
        if course == nil { return .noCourse }
        if cleanStem.isEmpty { return .noWords }
        switch kind {
        case .choice, .several:
            if filled.count < 2 { return .fewOptions }
            if rightFilled.isEmpty { return .noRight }
        case .statements: if filled.count < 2 { return .fewOptions }
        case .trueFalse: if right.isEmpty { return .noRight }
        case .card, .short: if Self.trim(model).isEmpty { return .noAnswer }
        case .blanks: if let f = OwnBlanks.fault(stem) { return .blanks(f) }
        case .sum:
            if Self.trim(answer).isEmpty { return .noAnswer }
            if OwnNumber.isUnclear(answer) || OwnNumber.isUnclear(tolerance) { return .unclearNumber }
            if OwnNumber.read(answer) == nil { return .notANumber }
            if !Self.trim(tolerance).isEmpty, OwnNumber.read(tolerance).map({ $0 >= 0 }) != true { return .badTolerance }
        case .written:
            for p in parts {
                if Self.trim(p.prompt).isEmpty { return .noPrompt }
                if Self.whole(p.marks, 1...50) == nil { return .badMarks }
                if !(1...12).contains(p.lines.count) { return .noPoints }
            }
            if !Self.trim(minutes).isEmpty, Self.whole(minutes, 1...180) == nil { return .badMinutes }
        case .compared:
            if picture(at: .side(0)) == nil || picture(at: .side(1)) == nil { return .noPictures }
            if compared.differs ? Self.trim(model).isEmpty : right.isEmpty { return .noRight }
        case .covered: return .noAnswer
        }
        return nil
    }
    /// The answer itself was changed, not only the words around it.
    public func changesKey(of q: OwnQuestion) -> Bool {
        let old = OwnQuestionDraft(q)
        switch kind {
        case .choice, .several, .trueFalse, .statements: return Set(rightFilled + (kind == .trueFalse ? right : [])) != Set(old.rightFilled + (kind == .trueFalse ? old.right : []))
        case .compared: return !compared.differs && right != old.right
        case .sum: return answer != old.answer || tolerance != old.tolerance || isPercent != old.isPercent
        default: return false
        }
    }
    var body: [String: any Sendable] {
        func words(_ s: String) -> any Sendable { let t = Self.trim(s); return t.isEmpty ? NSNull() : t }
        var b: [String: any Sendable] = ["type": kind.rawValue, "course_id": orNull(course), "topic_id": orNull(topic), "stem": cleanStem, "explanation": words(explanation), "mnemonic": words(mnemonic), "difficulty": orNull(difficulty), "tags": tags]
        let asked: [[String: any Sendable]] = papers.map { ["label": $0.label, "year": $0.year] }
        b["past_papers"] = asked
        if let caseID { b["case_set_id"] = caseID }
        var beside: [String: any Sendable] = [:]
        if hasOptions { for o in filled { if let x = picture(at: .option(o.id)) { beside[o.id] = x.id } } }
        let shown: [String: any Sendable] = ["stem": orNull(picture(at: .question)?.id), "explanation": orNull(picture(at: .explanation)?.id), "options": beside]
        if kind != .compared { b["pictures"] = shown }
        if hasOptions { let o: [[String: any Sendable]] = filled.map { ["id": $0.id, "text": Self.trim($0.text)] }; b["options"] = o; b["correct_option_ids"] = rightFilled }
        switch kind {
        case .statements: let m: [String: any Sendable] = ["penalty": penalty]; b["marking"] = m
        case .trueFalse: b["correct_option_ids"] = right
        case .card, .short: b["model_answer"] = Self.trim(model)
        case .compared:
            let c = compared, sides: [[String: any Sendable]] = (0..<2).map { ["image_id": orNull(picture(at: .side($0))?.id), "label": words(c.labels[$0])] }
            b["variant"] = c.differs ? "differ" : "which"; b["layout"] = c.slides ? "slider" : "side"; b["images"] = sides
            if c.differs { b["model_answer"] = Self.trim(model) } else { b["correct_option_ids"] = right }
        case .sum:
            let s: [String: any Sendable] = ["answer": OwnNumber.read(answer) ?? 0, "unit": words(unit), "tolerance": OwnNumber.read(tolerance) ?? 0, "tolerance_type": isPercent ? "percent" : "absolute"]; b["calculation"] = s
        case .written:
            let all: [[String: any Sendable]] = parts.map { ["prompt": Self.trim($0.prompt), "marks": Self.whole($0.marks, 1...50) ?? 0, "model_answer": words($0.model), "points": $0.lines] }
            let m: [String: any Sendable] = ["time_minutes": orNull(Self.whole(minutes, 1...180))]; b["parts"] = all; b["marking"] = m
        default: break
        }
        if id != nil, corrects { b["key_correction"] = true }
        return b
    }
}

/// What the list of the bank shows.
public struct OwnQuestionFilter: Hashable, Sendable {
    public enum Status: String, CaseIterable, Sendable { case active, retired, all }
    public var course: String? = nil
    public var topic: String? = nil
    public var kind: OwnQuestion.Kind? = nil
    public var status = Status.active
    public var onlyFlagged = false
    public var words = ""
    public init(course: String? = nil, topic: String? = nil, status: Status = .active) { self.course = course; self.topic = topic; self.status = status }
    public var isEmpty: Bool { course == nil && topic == nil && kind == nil && status == .active && !onlyFlagged && words.isEmpty }
    var query: [String: String?] {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return ["course_id": course, "topic_id": course == nil ? nil : topic, "status": status.rawValue, "flagged": onlyFlagged ? "1" : nil, "q": w.isEmpty ? nil : String(w.prefix(100))]
    }
    /// The server knows no choice of kind here.
    public func shows(_ q: OwnQuestion) -> Bool { kind == nil || q.kind == kind }
}

/// Checked questions somebody else wrote, to copy into the own bank.
public struct StarterPack: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, title: String, course: String?, about: String?, source: String?, licence: String?, questions: Int, isAdded: Bool, courseID: String?
    public let isFront: Bool, levels: [StudyStage]
    public init(from d: any Decoder) throws {
        let c = try d.plan(); isFront = c.get("front") ?? true; levels = StudyStage.read(c.get("levels")); id = try c.must("id"); title = try c.must("title"); course = c.get("course_name"); about = c.get("description"); source = c.get("attribution"); licence = c.get("licence")
        questions = c.get("questions") ?? 0; isAdded = c.get("added") ?? false; courseID = c.get("course_id")
    }
}

extension API {
    public enum QuestionStep: String, Sendable { case retire, reinstate, archive, unarchive }
    public func ownQuestions(_ f: OwnQuestionFilter, token: String) async throws -> [OwnQuestion] { try await read(Wrapped<PlanRows<OwnQuestion>>.self, request("GET", "questions", token: token, query: f.query)).data.rows }
    public func ownQuestion(_ id: String, token: String) async throws -> OwnQuestion { try await read(Wrapped<OwnQuestion>.self, request("GET", "questions/\(id)", token: token)).data }
    public func saveQuestion(_ d: OwnQuestionDraft, token: String) async throws -> OwnQuestion { try await plan(d.id == nil ? "POST" : "PUT", d.id.map { "questions/\($0)" } ?? "questions", d.body, as: OwnQuestion.self, token: token) }
    /// The student's own pictures, newest first.
    public func ownPictures(token: String) async throws -> [OwnPicture] { try await read(Wrapped<PlanRows<OwnPicture>>.self, request("GET", "images", token: token)).data.rows }
    public func addPicture(_ jpeg: Data, credit: String, licence: String, alt: String, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> OwnPicture {
        let form = UploadForm(fields: [("credit", credit), ("licence", licence)] + (alt.isEmpty ? [] : [("alt", alt)]), files: [.init(field: "file", name: "picture.jpg", type: "image/jpeg", source: .data(jpeg))])
        return try JSONDecoder().decode(Wrapped<OwnPicture>.self, from: await upload(form, to: "images", token: token, progress: progress)).data
    }
    public func uses(ofPicture id: String, token: String) async throws -> [OwnPicture.Use] { try await read(Wrapped<PlanRows<OwnPicture.Use>>.self, request("GET", "images/\(id)/questions", token: token)).data.rows }
    public func changePicture(_ id: String, credit: String, licence: String, alt: String, token: String) async throws { _ = try await send(request("PATCH", "images/\(id)", token: token, body: ["credit": credit, "licence": licence, "alt": orNull(alt.isEmpty ? nil : alt)])) }
    /// Refused while a question uses it.
    public func deletePicture(_ id: String, token: String) async throws { _ = try await send(request("DELETE", "images/\(id)", token: token)) }
    public func deleteQuestion(_ id: String, token: String) async throws { try await plan("DELETE", "questions/\(id)", token: token) }
    public func restoreQuestion(_ id: String, token: String) async throws { try await plan("POST", "questions/\(id)/restore", token: token) }
    public func stepQuestion(_ id: String, _ s: QuestionStep, token: String) async throws { try await plan("POST", "questions/\(id)/\(s.rawValue)", token: token) }
    public func ownTags(token: String) async throws -> [String] {
        struct Tag: Decodable { let tag: String }; struct All: Decodable { let tags: [Tag] }
        return try await read(Wrapped<All>.self, request("GET", "questions/tags", token: token)).data.tags.map(\.tag)
    }
    /// The years in which the student's own questions were asked in an exam.
    public func paperYears(course: String?, token: String) async throws -> [PaperYear] {
        struct All: Decodable { let years: [PaperYear] }
        return try await read(Wrapped<All>.self, request("GET", "questions/past-papers", token: token, query: ["course_id": course])).data.years
    }
    public func starterPacks(token: String) async throws -> [StarterPack] { try await read(Wrapped<PlanRows<StarterPack>>.self, request("GET", "starter-packs", token: token)).data.rows }
    public func addStarterPack(_ id: String, to course: String, token: String) async throws { try await plan("POST", "starter-packs/\(id)/add", ["course_id": course], token: token) }
}

public struct PaperYear: Decodable, Hashable, Sendable { public let year: Int, questions: Int }

/// A picture the student added to the own questions, with where it comes from.
public struct OwnPicture: Decodable, Identifiable, Equatable, Sendable {
    public enum Licence: String, CaseIterable, Sendable { case own, notes, by, bySA, free, allowed, other }
    /// A question that shows the picture; one in the bin keeps it too.
    public struct Use: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, stem: String, course: String?, isAway: Bool, isBinned: Bool
        private struct Course: Decodable { let name: String }
        public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); stem = c.get("stem") ?? ""; course = (c.get("course") as Course?)?.name; isAway = c.get("archived") ?? false; isBinned = c.get("trashed") ?? false }
    }
    public let picture: ExamPicture, credit: String, licence: String, uses: Int, bytes: Int
    public var id: String { picture.id }
    public init(from d: any Decoder) throws { picture = try ExamPicture(from: d); let c = try d.plan(); credit = c.get("credit") ?? ""; licence = c.get("licence") ?? ""; uses = c.get("in_use_count") ?? 0; bytes = c.get("bytes") ?? 0 }
}
