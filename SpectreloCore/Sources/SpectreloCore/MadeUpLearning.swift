import Foundation

/// A made-up student's words, results, subjects and comparison, answered as the server does. Nothing leaves the phone.
public actor MadeUpLearning {
    typealias JSON = [String: any Sendable]
    let tongue: String, language: Int, isEmpty: Bool, compares: Bool, now: @Sendable () -> Date
    var favourites: Set<String> = ["refraction"], asked: [String] = []
    /// Links to pictures made before this moment have run out: tests move it.
    var linksFrom = 0
    private let isFreeOpen: Bool
    /// Subjects whose syllabus AI has read to its end.
    var readByAI: Set<String> = []

    public init(language: String, isEmpty: Bool = false, compares: Bool = true, flow: String = "semester", free: Bool = false, now: @escaping @Sendable () -> Date = { .now }) {
        tongue = language; self.language = ["en", "bn", "ar"].firstIndex(of: language) ?? 0; self.isEmpty = isEmpty; self.compares = compares; isFreeOpen = free; self.now = now
        if isEmpty { favourites = [] }
        marks.flow = flow; if flow == "year" { marks.target = nil; marks.degree = nil }
    }
    public nonisolated func api(language: String) -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { [self] in try await answer($0) }) }

    func w(_ t: String...) -> String { t[language] }
    func say(_ v: any Sendable, _ status: Int = 200, meta: JSON? = nil) throws -> (Data, Int) { var a: JSON = ["data": v]; a["meta"] = meta; return (try JSONSerialization.data(withJSONObject: a), status) }
    func no(_ status: Int, _ code: String, _ words: String? = nil) throws -> (Data, Int) { var a: JSON = ["code": code]; a["detail"] = words; return (try JSONSerialization.data(withJSONObject: a), status) }
    func expireLinks() { linksFrom += 1 }

    func answer(_ r: URLRequest) async throws -> (Data, Int) {
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let q = Dictionary((URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        let body = (r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:])
        asked.append("\(method) \(p.joined(separator: "/"))")
        switch p.first {
        case "focus":
            if method == "PATCH" { if let i = focus.firstIndex(where: { $0["id"] as? String == p.last }) { focus[i]["started_at"] = body["started_at"] as? String; focus[i]["ended_at"] = body["ended_at"] as? String; focus[i]["edited"] = true }; return try say([:] as JSON) }
            return try say(focus)
        case "dictionary": return try dictionary(method, Array(p.dropFirst()), q)
        case "performance": return try results(p.last ?? "", q)
        case "comparison": return try say(["enabled": compares, "cohort": compares ? ["size_band": "10-24", "percentile": ["state": isEmpty ? "not_enough" : "ok", "reason": isEmpty ? "your_answers" as any Sendable : NSNull(), "value": isEmpty ? NSNull() : 70 as any Sendable, "window_days": 30, "min_participants": 5] as JSON] as JSON as any Sendable : NSNull(), "limits": ["min_participants": 5, "min_answers": 5, "window_days": 30] as JSON] as JSON)
        case "courses", "topics", "notes", "doubts", "assessments", "grades", "reflections", "glossary", "resources", "milestones", "questions", "terms", "lectures", "objectives": return try subjects(method, p, q, body)
        case "syllabi": return try ready(method, body)
        case "enrollment": return try studies(method, body)
        case "doors":
            func door(_ id: String, _ to: String, _ title: String, _ hint: String, _ words: String, _ levels: [String], isFront: Bool) -> JSON { ["id": id, "to": to, "title": title, "hint": hint, "words": words, "levels": levels, "front": isFront] }
            let hsc = ["hsc", "admission"]
            var all = [door("hsc_planner", "/plan/hsc", w("HSC study planner", "HSC পড়ার পরিকল্পনা", "مخطط دراسة HSC"), w("A day-by-day plan for the HSC chapters", "HSC-র অধ্যায়গুলোর দিনে দিনে পরিকল্পনা", "خطة يومًا بيوم لفصول HSC"), "hsc plan planner routine প্ল্যান خطة", ["hsc"], isFront: isHscInFront)]
            if isFreeOpen { all.append(door("free_bank", "/practice/free-bank", w("Open question bank", "উন্মুক্ত প্রশ্নব্যাংক", "بنك أسئلة مفتوح"), w("Made-up questions, to look at the pages.", "পাতাগুলো দেখার জন্য বানানো প্রশ্ন।", "أسئلة مصطنعة لمعاينة الصفحات."), "free bank hsc mcq cq ফ্রি مجاني", hsc, isFront: isHscInFront)) }
            all.append(door("chapter_lists", "/study?lists=all", w("Ready chapter lists", "তৈরি অধ্যায়ের তালিকা", "قوائم فصول جاهزة"), w("Add a subject with all its chapters at once", "সব অধ্যায়সহ একটি বিষয় একবারে যোগ করুন", "أضف مادة بكل فصولها دفعة واحدة"), "syllabus list সিলেবাস منهج", [], isFront: true))
            all.append(door("question_sets", "/practice/first-questions", w("Ready question sets", "তৈরি প্রশ্নের সেট", "مجموعات أسئلة جاهزة"), w("Checked questions to add to your subject", "যাচাই করা প্রশ্ন, আপনার বিষয়ে যোগ করুন", "أسئلة مراجعة تضيفها إلى مادتك"), "first questions প্রথম أولى", [], isFront: true))
            return try say(all.filter { $0["front"] as? Bool == true } + all.filter { $0["front"] as? Bool != true })
        case "ai":
            for c in body["courses"] as? [[String: Any]] ?? [] {
                var course = c["existing_course_id"] as? String ?? ""
                if course.isEmpty { made += 1; course = "courses-\(made)"; tables["courses", default: []].append(["id": course, "name": c["name"] as? String ?? "", "colour": "blue"]) }
                for n in c["topics"] as? [String] ?? [] { made += 1; tables["topics", default: []].append(["id": "topics-\(made)", "course_id": course, "name": n]) }
            }
            return try say([:] as JSON, 201)
        default: return try no(404, "not_found")
        }
    }
    /// Made-up chapter lists to start with.
    private func ready(_ method: String, _ body: [String: Any]) throws -> (Data, Int) {
        let lists: [(id: String, name: String, chapters: [String])] = isEmpty ? [] : [("y1", w("Chemistry", "রসায়ন", "الكيمياء"), [w("Bonding", "রাসায়নিক বন্ধন", "الروابط"), w("Reaction rate", "বিক্রিয়ার হার", "سرعة التفاعل"), w("Acids and bases", "অম্ল ও ক্ষার", "الأحماض والقواعد")]), ("y2", w("Biology", "জীববিজ্ঞান", "الأحياء"), [w("Cells", "কোষ", "الخلايا"), w("Plants", "উদ্ভিদ", "النباتات")])]
        func missing(_ l: (id: String, name: String, chapters: [String]), in course: String?) -> [String] { let have = Set((tables["topics"] ?? []).filter { course != nil && $0["course_id"] as? String == course }.compactMap { $0["name"] as? String }); return l.chapters.filter { !have.contains($0) } }
        func mine(_ name: String) -> String? { (tables["courses"] ?? []).first { $0["name"] as? String == name }?["id"] as? String }
        guard method == "POST" else {
            return try say(lists.map { l in ["id": l.id, "space": NSNull(), "programme": w("Made-up programme", "বানানো প্রোগ্রাম", "برنامج مُختلق"), "course_name": l.name, "items": l.chapters.map { ["name": $0, "size": NSNull()] as JSON }, "is_mine": false, "check": NSNull(), "front": l.id == "y1" || isHscInFront, "levels": l.id == "y1" ? [String]() : ["hsc"], "my_course_id": mine(l.name) ?? NSNull() as any Sendable, "to_add": missing(l, in: mine(l.name)).count] as JSON })
        }
        let ids = body["ids"] as? [String] ?? []
        return try say(lists.filter { ids.contains($0.id) }.map { l -> JSON in
            let course = body["course_id"] as? String ?? mine(l.name) ?? "course-\(l.id)"
            if !(tables["courses"] ?? []).contains(where: { $0["id"] as? String == course }) { tables["courses", default: []].append(["id": course, "name": l.name, "colour": "green"]) }
            let new = missing(l, in: course); for n in new { made += 1; tables["topics", default: []].append(["id": "topics-\(made)", "course_id": course, "name": n]) }
            return ["course_id": course, "course_name": l.name, "added": new.count]
        }, 201)
    }

    // MARK: Own subjects

    /// Everything the student wrote, as rows of the server, by its table. What is deleted waits in `trash`.
    lazy var focus: [JSON] = isEmpty ? [] : [
        ["id": "f1", "started_at": "2026-12-29T14:00:00Z", "ended_at": "2026-12-29T14:40:00Z", "active_seconds": 2400, "edited": false, "course": ["name": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء")] as JSON],
        ["id": "f2", "started_at": "2026-12-28T15:00:00Z", "ended_at": "2026-12-28T19:00:00Z", "active_seconds": 14400, "edited": false, "course": NSNull()],
    ]
    lazy var tables: [String: [JSON]] = marks.flow == "year" ? atSchool(rows) : rows
    /// School goes by class and year, and knows no credits.
    private func atSchool(_ t: [String: [JSON]]) -> [String: [JSON]] {
        var t = t
        t["courses"] = t["courses"]?.map { c in var c = c; c["credits"] = NSNull(); return c }
        t["terms"] = t["terms"]?.enumerated().map { i, r in var r = r; r["name"] = i == 0 ? w("Class 8", "অষ্টম শ্রেণি", "الصف 8") : w("Class 9", "নবম শ্রেণি", "الصف 9"); return r }
        return t
    }
    private lazy var rows: [String: [JSON]] = isEmpty ? [:] : [
        "lectures": [["id": "l1", "course_id": "o1", "topic_id": "t1", "title": w("What a wave is", "তরঙ্গ কী", "ما الموجة"), "instructor": w("Made-up teacher", "বানানো শিক্ষক", "معلّم مُختلق"), "date": "2026-12-20", "coverage": "covered_in_class", "coverage_on": "2026-12-20", "notes_count": 1, "doubts_count": 1, "questions_count": 3, "sources": [["id": "own1", "title": w("Slides about waves", "তরঙ্গের স্লাইড", "شرائح الموجات"), "progress": 0.4, "completed": false] as JSON]]],
        "objectives": [["id": "ob1", "course_id": "o1", "topic_id": "t1", "text": w("Explain why a wave moves energy, but no water.", "তরঙ্গ কেন শক্তি বয়ে নেয়, পানি নয়, তা বোঝাতে পারা।", "أشرح لماذا تنقل الموجة الطاقة لا الماء."), "questions": [["id": "oq1"] as JSON, ["id": "oq2"] as JSON], "lecture": ["id": "l1", "title": w("What a wave is", "তরঙ্গ কী", "ما الموجة")] as JSON]],
        "terms": [["id": "s0", "name": w("Semester 1", "সেমিস্টার ১", "الفصل 1"), "starts_on": "2026-01-10", "ends_on": "2026-06-20", "current_at": "2026-01-10T10:00:00Z", "archived_at": "2026-06-25T10:00:00Z"], ["id": "s1", "name": w("Semester 2", "সেমিস্টার ২", "الفصل 2"), "starts_on": "2026-07-10", "ends_on": "2027-02-20", "current_at": "2026-07-10T10:00:00Z", "archived_at": NSNull()]],
        "glossary": [["id": "w1", "term": w("Amplitude", "বিস্তার", "السعة"), "definition": w("How far a wave moves from rest.", "সাম্যাবস্থান থেকে তরঙ্গ কত দূর সরে।", "مدى ابتعاد الموجة عن السكون."), "language": tongue, "course_id": "o1"]],
        "resources": [["id": "k1", "title": w("Wave simulation", "তরঙ্গ সিমুলেশন", "محاكاة الموجات"), "url": "https://example.org/waves", "kind": "external_tool", "description": w("Change the speed and look.", "গতি বদলে দেখুন।", "غيّر السرعة وانظر."), "opened_count": 3, "course_id": "o1"]],
        "milestones": [["id": "h1", "course_id": "o1", "kind": w("Lab report", "ল্যাব রিপোর্ট", "تقرير مختبر"), "title": w("Waves in water", "পানিতে তরঙ্গ", "الموجات في الماء"), "due_date": "2027-01-20", "status": "pending"], ["id": "h2", "course_id": "o1", "parent_id": "h1", "kind": w("Homework", "বাড়ির কাজ", "واجب منزلي"), "title": w("Draw the graph", "গ্রাফ আঁকা", "ارسم المخطط"), "status": "cleared", "cleared_at": "2026-12-28"],
            ["id": "h3", "course_id": "o2", "kind": "experiment", "title": w("Speed of sound in air", "বাতাসে শব্দের বেগ", "سرعة الصوت في الهواء"), "status": "pending"]],
        "reflections": [["id": "r1", "text": w("One page today is one page less tomorrow.", "আজ এক পৃষ্ঠা মানে কাল এক পৃষ্ঠা কম।", "صفحة اليوم تعني صفحة أقل غدًا."), "kind": "motivation", "pinned": true, "pinned_at": "2026-12-20T10:00:00.000000Z", "created_at": "2026-12-20T10:00:00.000000Z"], ["id": "r2", "text": w("I learn best before breakfast.", "সকালের নাশতার আগে আমি সবচেয়ে ভালো শিখি।", "أتعلم أفضل قبل الفطور."), "kind": "reflection", "pinned": false, "created_at": "2026-12-21T10:00:00.000000Z"]],
        "courses": [["id": "o1", "term_id": "s1", "name": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "code": "PHY", "colour": "blue", "credits": 4.0, "final_grade": 4.5], ["has_lab": true, "id": "o2", "term_id": "s1", "name": w("Chemistry", "রসায়ন", "الكيمياء"), "code": NSNull(), "colour": "orange", "credits": 3.0, "final_grade": 4.0], ["id": "o3", "term_id": "s1", "name": w("Higher maths", "উচ্চতর গণিত", "الرياضيات العليا"), "code": NSNull(), "colour": "violet", "credits": NSNull(), "final_grade": NSNull()],
                    ["id": "o8", "term_id": "s0", "name": w("Measuring and units", "পরিমাপ ও একক", "القياس والوحدات"), "code": NSNull(), "colour": "green", "credits": 3.0, "final_grade": 5.0, "archived_at": "2026-06-25T10:00:00Z"], ["id": "o9", "term_id": "s0", "name": w("Matter and heat", "পদার্থ ও তাপ", "المادة والحرارة"), "code": NSNull(), "colour": "pink", "credits": 3.0, "final_grade": 4.0, "archived_at": "2026-06-25T10:00:00Z"]],
        "topics": [["id": "t1", "course_id": "o1", "name": w("Waves", "তরঙ্গ", "الموجات")], ["id": "t2", "course_id": "o1", "name": w("Motion", "গতি", "الحركة")], ["id": "t3", "course_id": "o2", "name": w("Bonding", "রাসায়নিক বন্ধন", "الروابط")]],
        "notes": [["id": "n1", "course_id": "o1", "topic_id": "t1", "title": w("What moves in a wave", "তরঙ্গে কী নড়ে", "ما الذي يتحرك في الموجة"), "body": w("The rope goes up and down.\nOnly the shape travels along.", "দড়ি ওপর-নিচ করে।\nশুধু আকৃতিটা এগিয়ে যায়।", "الحبل يصعد ويهبط.\nالشكل وحده ينتقل."), "updated_at": "2026-12-27T10:00:00.000000Z"],
                  ["id": "n2", "course_id": "o1", "topic_id": NSNull(), "title": NSNull(), "body": w("Units first, then numbers.", "আগে একক, তারপর সংখ্যা।", "الوحدات أولًا ثم الأرقام."), "updated_at": "2026-12-20T10:00:00.000000Z"]],
        "doubts": [["id": "d1", "course_id": "o1", "topic_id": "t1", "question_text": w("Why does sound need air?", "শব্দের জন্য বাতাস লাগে কেন?", "لماذا يحتاج الصوت إلى الهواء؟"), "my_explanation": w("Maybe something has to swing.", "হয়তো কিছু একটা দুলতে হয়।", "ربما يجب أن يهتز شيء ما."), "priority": "high", "status": "open", "next_action": w("Ask in class", "ক্লাসে জিজ্ঞেস করব", "أسأل في الصف"), "person_to_ask": NSNull(), "resolution": NSNull(), "confidence": 2],
                   ["id": "d2", "course_id": "o1", "topic_id": NSNull(), "question_text": w("Is light a wave?", "আলো কি তরঙ্গ?", "هل الضوء موجة؟"), "my_explanation": NSNull(), "priority": "low", "status": "resolved", "next_action": NSNull(), "person_to_ask": NSNull(), "resolution": w("It shows both faces.", "দুই রূপই দেখায়।", "يُظهر الوجهين."), "confidence": NSNull()]],
        "assessments": [["id": "a1", "course_id": "o1", "name": w("First test", "প্রথম পরীক্ষা", "الاختبار الأول"), "type": "exam", "date": day(24), "weight": 30.0, "grade_value": 24.0, "grade_max": 30.0, "grade_note": NSNull()], ["id": "a2", "course_id": "o1", "name": w("Lab work", "ল্যাবের কাজ", "عمل المختبر"), "type": "practical", "date": day(9), "weight": 20.0, "grade_value": 18.0, "grade_max": 20.0, "grade_note": NSNull()]]]
    var trash: [String: [JSON]] = [:], scale = 5, made = 0
    var marks = MadeUpMarks()
    static let sorts = ["topics", "notes", "doubts", "assessments"]

    private func whole(_ table: String, _ r: JSON) -> JSON {
        var r = r
        func count(_ t: String, _ fits: (JSON) -> Bool = { _ in true }) -> Int { (tables[t] ?? []).count { $0["course_id"] as? String == r["id"] as? String && $0["is_unit"] as? Bool != true && fits($0) } }
        if table == "courses" { r["topics_count"] = count("topics"); r["notes_count"] = count("notes"); r["open_doubts_count"] = count("doubts") { $0["status"] as? String != "resolved" }; r["questions_count"] = 0 }
        else if table != "topics" { r["topic"] = (tables["topics"] ?? []).first { $0["id"] as? String == r["topic_id"] as? String }.map { ["id": $0["id"]!, "name": $0["name"]!] as JSON as any Sendable } ?? NSNull() }
        return r
    }
    private func has(_ words: String?, in r: JSON) -> Bool { guard let words else { return true }; return ["title", "body"].contains { (r[$0] as? String)?.localizedStandardContains(words) == true } }
    private func subjects(_ method: String, _ p: [String], _ q: [String: String], _ body: [String: Any]) throws -> (Data, Int) {
        if p[0] == "grades" { return try grades(method, p, body) }
        if p[0] == "terms", let a = try semesters(method, p, q, body) { return a }
        if p.count >= 3, p[0] == "doubts", p[2] == "ask-books" {
            guard method == "POST", let i = tables["doubts"]?.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try say([:] as JSON) }
            tables["doubts"]?[i]["status"] = "resolved"
            tables["doubts"]?[i]["resolution"] = body["resolution"] as? String ?? ""
            return try say(tables["doubts"]![i])
        }
        if method == "PUT", p.count == 3, p[2] == "mnemonic" { return try say([:] as JSON) }
        if p.count >= 3, p[0] == "courses", p[2] == "syllabus" { return try syllabus(method, p, body) }
        if method == "POST", p.count == 4, p[3] == "bulk" {
            for n in body["names"] as? [String] ?? [] where !n.trimmingCharacters(in: .whitespaces).isEmpty { made += 1; tables["topics", default: []].append(["id": "topics-\(made)", "course_id": p[1], "name": n]) }
            return try say([JSON](), 201)
        }
        if p.count == 3, p[0] == "courses", p[2] == "impact" { func n(_ t: String) -> Int { (tables[t] ?? []).count { $0["course_id"] as? String == p[1] } }; return try say(["topics": n("topics"), "questions": 0, "attempts": 0, "notes": n("notes"), "doubts": n("doubts")] as JSON) }
        if p.count == 3, p[0] == "topics", p[2] == "rounds" {
            guard let i = tables["topics"]?.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
            let r = body["rounds"] as? Int ?? 0; tables["topics"]![i]["study_rounds"] = r; tables["topics"]![i]["study_round_on"] = r > 0 ? day(0) : NSNull() as any Sendable; return try say(["id": p[1], "study_rounds": r] as JSON)
        }
        if method == "PUT", p.count == 3, p[2] == "coverage" {
            guard let i = tables[p[0]]?.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
            let c = body["coverage"] as? String, marked = c != nil && c != "not_started"
            tables[p[0]]![i]["coverage"] = c.map { $0 as any Sendable } ?? NSNull(); tables[p[0]]![i]["coverage_on"] = marked ? day(0) as any Sendable : NSNull(); return try say(["id": p[1]] as JSON)
        }
        if p == ["milestones", "overview"] {
            return try say((tables["courses"] ?? []).compactMap { c -> JSON? in
                let mine = (tables["milestones"] ?? []).filter { $0["course_id"] as? String == c["id"] as? String }; guard !mine.isEmpty else { return nil }
                func n(_ s: String) -> Int { mine.count { ($0["status"] as? String ?? "pending") == s } }
                let next = mine.filter { $0["status"] as? String != "cleared" && $0["due_date"] is String }.map { ["id": $0["id"]!, "title": $0["title"]!, "due_date": $0["due_date"]!] as JSON }
                return ["course": ["id": c["id"]!, "name": c["name"]!] as JSON, "pending": n("pending"), "retake": n("retake"), "cleared": n("cleared"), "next": next]
            })
        }
        if p.count == 3, p[0] == "resources", p[2] == "open" { if let i = tables["resources"]?.firstIndex(where: { $0["id"] as? String == p[1] }) { tables["resources"]![i]["opened_count"] = (tables["resources"]![i]["opened_count"] as? Int ?? 0) + 1 }; return try say([:] as JSON) }
        let table = p.count == 3 && p[2] == "topics" ? "topics" : p[0], id = p.count > 1 && table == p[0] ? p[1] : nil, all = tables[table] ?? []
        let fields = body.compactMapValues { v -> (any Sendable)? in switch v { case let v as String: v; case let v as NSNumber: CFGetTypeID(v) == CFBooleanGetTypeID() ? v.boolValue as any Sendable : v.doubleValue; case is NSNull: NSNull(); default: nil } }
        switch (method, id, p.count > 2 && id != nil ? p[2] : nil) {
        case ("GET", nil, _): let course = p.count == 3 ? p[1] : q["course_id"]; return try say(all.filter { (course == nil || $0["course_id"] as? String == course) && (q["include_archived"] == "1" || !($0["archived_at"] is String)) && (table != "topics" || q["include_units"] == "1" || $0["is_unit"] as? Bool != true) && has(q["q"], in: $0) }.map { whole(table, $0) })
        case ("POST", nil, _):
            // Known by the id it came with: a repeat is answered with what is already there.
            if let i = body["id"] as? String, let there = all.first(where: { $0["id"] as? String == i }) { return try say(whole(table, there)) }
            made += 1; var r: JSON = ["id": "\(table)-\(made)", "updated_at": now().formatted(.iso8601)]; if p.count == 3 { r["course_id"] = p[1] }
            r.merge(fields) { $1 }; tables[table, default: []].insert(r, at: table == "courses" || table == "topics" ? all.count : 0); return try say(r, 201)
        case ("PATCH", let i?, _):
            guard let n = all.firstIndex(where: { $0["id"] as? String == i }) else { return try no(404, "not_found") }
            if body["status"] as? String == "resolved", (body["resolution"] as? String ?? "").isEmpty { return try no(422, "validation") }
            if table == "courses", let g = body["final_grade"] as? Double, let s = body["scale"] as? Int, s != scale || g > Double(scale) { return try no(422, "scale_changed") }
            if let ids = body["question_ids"] as? [String] { tables[table]![n]["questions"] = ids.map { ["id": $0, "type": "single_best"] as JSON } }
            tables[table]![n].merge(fields) { $1 }; return try say(whole(table, tables[table]![n]))
        case ("DELETE", let i?, _):
            guard let n = all.firstIndex(where: { $0["id"] as? String == i }) else { return try no(404, "not_found") }
            trash[table, default: []].append(tables[table]!.remove(at: n)); return (Data(), 204)
        case ("POST", let i?, "archive"), ("POST", let i?, "unarchive"):
            guard let n = all.firstIndex(where: { $0["id"] as? String == i }) else { return try no(404, "not_found") }
            tables[table]![n]["archived_at"] = p[2] == "archive" ? "2026-12-31T10:00:00Z" as any Sendable : NSNull(); return try say(["id": i] as JSON)
        case ("POST", let i?, "restore"):
            guard let n = trash[table]?.firstIndex(where: { $0["id"] as? String == i }) else { return try no(404, "not_found") }
            tables[table, default: []].append(trash[table]!.remove(at: n)); return try say(["id": i] as JSON)
        default: return try no(404, "not_found")
        }
    }

    // MARK: Results

    static let zone = "Asia/Dhaka"
    func day(_ back: Int) -> String { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: Self.zone)!; let p = c.dateComponents([.year, .month, .day], from: c.date(byAdding: .day, value: -back, to: now())!); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    /// A calm rhythm that is always the same: some days off, longer days now and then.
    private func studied(_ back: Int) -> (minutes: Int, answers: Int) { if isEmpty { return (0, 0) }; let n = (back * 7 + back / 5) % 11; return n < 3 && back > 3 ? (0, 0) : ([12, 25, 40, 65, 20, 90, 35, 50][(back * 3) % 8], [0, 4, 6, 8, 5][back % 5]) }
    private func tries(_ right: Int, _ partly: Int, _ wrong: Int) -> JSON { let n = right + partly + wrong; return ["n": n, "correct": right, "partial": partly, "incorrect": wrong, "value": n >= 5 ? (Double(right) + Double(partly) / 2) / Double(n) as any Sendable : NSNull(), "state": n == 0 ? "none" : n < 5 ? "insufficient" : "ok"] }
    private func results(_ what: String, _ q: [String: String]) throws -> (Data, Int) {
        if what == "activity" {
            var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: Self.zone)!
            let weeks = Int(q["weeks"] ?? "") ?? 26, sinceMonday = (c.component(.weekday, from: now()) + 5) % 7, count = (weeks - 1) * 7 + sinceMonday + 1
            let days = (0..<count).reversed().map { b -> JSON in let s = studied(b); return ["date": day(b), "minutes": s.minutes, "answers": s.answers, "active": s.minutes + s.answers > 0] }
            let active = (0..<count).filter { studied($0).minutes > 0 }
            return try say(["from": day(count - 1), "to": day(0), "timezone": Self.zone, "week_start_day": 1, "days": days, "totals": ["active_days": active.count, "minutes": active.reduce(0) { $0 + studied($1).minutes }, "answers": active.reduce(0) { $0 + studied($1).answers }] as JSON,
                            "streak": ["current": isEmpty ? 0 : 6, "rest_days": isEmpty ? 0 : 1, "today_active": !isEmpty, "pending": false, "at_risk": false, "last_active": isEmpty ? NSNull() : day(0) as any Sendable] as JSON] as JSON)
        }
        if what == "times" { return try say(times()) }
        if what == "attempts" {
            let own = q["metric"] == "self_rated_recall", ways = own ? ["good", "again", "hard", "easy"] : ["correct", "incorrect", "partial", "correct"]
            let asked = [w("What is the distance between two crests called?", "দুটি চূড়ার মাঝের দূরত্বকে কী বলে?", "ماذا تسمى المسافة بين قمتين؟"), w("Which wave needs a medium?", "কোন তরঙ্গের মাধ্যম লাগে?", "أي موجة تحتاج إلى وسط؟"), w("How long does one vibration take?", "একটি কম্পনে কত সময় লাগে?", "كم تستغرق الاهتزازة الواحدة؟")]
            var rows: [JSON] = []
            for n in 0..<(isEmpty ? 0 : 12) {
                let question: JSON = ["id": "q\(n)", "type": "single", "stem": asked[n % 3], "course": ["id": "o1", "term_id": "s1", "name": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "colour": "blue"] as JSON]
                rows.append(["id": "a\(n)", "result": ways[n % 4], "local_date": day(n / 3), "kind": n % 5 == 4 ? "repeat" : "practice", "grading": own ? "self" : "auto", "revealed_before_answer": n == 6, "regraded_from": n == 7 ? "incorrect" as any Sendable : NSNull(), "question": question])
            }
            return try say(rows)
        }
        guard what == "overview" else { return try no(404, "not_found") }
        let long = Int(q["days"] ?? "") ?? 30, only = q["course_id"]
        let names: [(id: String, name: String, colour: String, t: (Int, Int, Int))] = isEmpty ? [] : [("o1", w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "blue", (26, 4, 8)), ("o2", w("Chemistry", "রসায়ন", "الكيمياء"), "orange", (11, 0, 9)), ("o3", w("Higher maths", "উচ্চতর গণিত", "الرياضيات العليا"), "violet", (2, 0, 1))]
        let shown = names.filter { only == nil || $0.id == only }, sum = shown.reduce((0, 0, 0)) { ($0.0 + $1.t.0, $0.1 + $1.t.1, $0.2 + $1.t.2) }
        func chapter(_ id: String, _ name: String, _ course: String) -> JSON { ["id": id, "name": name, "course_id": course] }
        let chapters = [("o1", chapter("t1", w("Waves", "তরঙ্গ", "الموجات"), "o1"), (14, 2, 1)), ("o1", chapter("t2", w("Motion", "গতি", "الحركة"), "o1"), (12, 2, 7)), ("o2", chapter("t3", w("Bonding", "রাসায়নিক বন্ধন", "الروابط"), "o2"), (3, 0, 7)), ("o2", chapter("t4", w("Gases", "গ্যাস", "الغازات"), "o2"), (8, 0, 2)), ("o3", chapter("t5", w("Circles", "বৃত্ত", "الدوائر"), "o3"), (2, 0, 1))].filter { !isEmpty && (only == nil || $0.0 == only) }
        let daily = (0..<long).reversed().map { b -> JSON in let s = studied(b), f = s.answers * 3 / 4; return ["date": day(b), "answers": s.answers, "fresh": f, "fresh_correct": b < 8 ? f - f / 4 : f - f / 3 - (f > 3 ? 1 : 0)] }
        var a: JSON = ["window": ["days": long, "from": day(long - 1), "to": day(0), "timezone": Self.zone] as JSON, "min_sample": 5, "fresh_accuracy": tries(sum.0, sum.1, sum.2), "fresh_accuracy_7": isEmpty ? tries(0, 0, 0) : tries(12, 1, 2), "self_rated_recall": ["value": isEmpty ? NSNull() : 0.75 as any Sendable, "n": isEmpty ? 0 : 12, "recalled": 9, "state": isEmpty ? "none" : "ok"] as JSON]
        a["delayed_recall"] = tries(isEmpty ? 0 : 7, 0, isEmpty ? 0 : 3).merging(["delay_hours": 24]) { $1 }; a["review"] = ["due": isEmpty ? 0 : 8] as JSON; a["recurring_mistakes"] = isEmpty ? 0 : 3
        a["weak_topics"] = ["weak": chapters.filter { $0.2.0 * 2 < $0.2.0 + $0.2.2 }.map { ["topic": $0.1, "n": $0.2.0 + $0.2.2, "correct": $0.2.0, "accuracy": 0.3, "lower_bound": 0.11] as JSON }, "too_few": chapters.filter { $0.2.0 + $0.2.2 < 5 }.map { ["topic": $0.1, "n": 3, "correct": 2, "accuracy": NSNull(), "lower_bound": NSNull()] as JSON }, "threshold": 0.6] as JSON
        a["study_time"] = ["minutes": isEmpty ? 0 : 640, "sessions": 18, "edited": 1, "reading_minutes": isEmpty ? 0 : 210, "reading_sessions": 9] as JSON; a["totals"] = ["answers": isEmpty ? 0 : 96, "questions": isEmpty ? 0 : 74, "active_days": isEmpty ? 0 : 19, "revealed": isEmpty ? 0 : 4] as JSON
        a["coverage"] = ["practised": chapters.count, "marked": 0, "read": 0, "covered": chapters.count, "total": chapters.count * 2] as JSON; a["open_doubts"] = ["total": isEmpty ? 0 : 2, "high": 1, "medium": 1, "low": 0] as JSON
        a["by_course"] = shown.map { c -> JSON in ["course": ["id": c.id, "name": c.name, "colour": c.colour, "code": NSNull()] as JSON, "fresh_accuracy": tries(c.t.0, c.t.1, c.t.2), "self_rated_recall": ["value": NSNull(), "n": 0, "recalled": 0, "state": "none"] as JSON, "other_answers": ["repeats": 3, "flashcards": 2, "revealed": 1, "mock": 0, "total": 6] as JSON, "coverage": ["practised": 2, "marked": 0, "read": 0, "covered": 2, "total": 4] as JSON] }
        a["by_topic"] = only == nil ? NSNull() : chapters.map { ["topic": $0.1, "fresh_accuracy": tries($0.2.0, $0.2.1, $0.2.2)] as JSON } as any Sendable; a["daily"] = daily
        return try say(a)
    }

    // MARK: Dictionary

    struct Entry { let slug: String, category: String, ipa: String?, kind: String, words: [String: (term: String, simple: String, also: [String])], related: [String]; var picture = false }
    static let entries = [
        Entry(slug: "refraction", category: "physics", ipa: "rɪˈfrækʃən", kind: "ai", words: [
            "en": ("Refraction", "The bending of light when it passes from one material into another.", ["Bending of light"]), "bn": ("প্রতিসরণ", "এক মাধ্যম থেকে অন্য মাধ্যমে যাওয়ার সময় আলোর বেঁকে যাওয়া।", ["আলোর প্রতিসরণ"]), "ar": ("الانكسار", "انحناء الضوء عندما ينتقل من مادة إلى أخرى.", ["انكسار الضوء"])], related: ["wavelength"], picture: true),
        Entry(slug: "wavelength", category: "physics", ipa: "ˈweɪvleŋθ", kind: "reviewed", words: [
            "en": ("Wavelength", "The distance from one top of a wave to the next.", []), "bn": ("তরঙ্গদৈর্ঘ্য", "ঢেউয়ের এক চূড়া থেকে পরের চূড়ার দূরত্ব।", []), "ar": ("الطول الموجي", "المسافة بين قمة موجة والقمة التي تليها.", [])], related: ["refraction", "amplitude"]),
        Entry(slug: "amplitude", category: "physics", ipa: "ˈæmplɪtjuːd", kind: "machine_draft", words: ["en": ("Amplitude", "How far a wave moves from its middle.", []), "bn": ("বিস্তার", "", [])], related: ["wavelength"]),
        Entry(slug: "equilibrium", category: "chemistry", ipa: nil, kind: "reviewed", words: [
            "en": ("Equilibrium", "A state in which opposing changes balance.", ["Balance"]), "bn": ("সাম্যাবস্থা", "এমন অবস্থা, যখন বিপরীত দুটি পরিবর্তন সমান তালে চলে।", []), "ar": ("الاتزان", "حالة تتعادل فيها التغيرات المتعاكسة.", [])], related: []),
        Entry(slug: "tangent", category: "mathematics", ipa: "ˈtændʒənt", kind: "ai", words: [
            "en": ("Tangent", "A line that touches a curve at one point.", []), "bn": ("স্পর্শক", "যে রেখা একটি বক্ররেখাকে একটি বিন্দুতে ছোঁয়।", []), "ar": ("المماس", "خط يلمس منحنى في نقطة واحدة.", [])], related: []),
        Entry(slug: "mitosis", category: "biology", ipa: "maɪˈtəʊsɪs", kind: "user", words: [
            "en": ("Mitosis", "One cell becomes two cells that are alike.", ["Cell division"]), "bn": ("মাইটোসিস", "একটি কোষ থেকে একই রকম দুটি কোষ হওয়া।", ["সমবিভাজন"]), "ar": ("الانقسام المتساوي", "خلية واحدة تصبح خليتين متشابهتين.", [])], related: [])]

    private func row(_ e: Entry, matched: String? = nil, whole: Bool = false) -> JSON {
        let link = "/api/v1/dictionary/\(e.slug)/picture?from=\(linksFrom)&signature=made+up%2Fsign"
        var j: JSON = ["slug": e.slug, "term": e.words["en"]!.term, "initial": String(e.words["en"]!.term.prefix(1)), "category": e.category, "illustration": NSNull(), "part_of_speech": "noun", "pronunciation_ipa": e.ipa.map { $0 as any Sendable } ?? NSNull(),
                       "review_status": e.kind == "reviewed" ? "reviewed" : "draft", "is_favourite": favourites.contains(e.slug)]
        j["translations"] = ["en", "bn", "ar"].compactMap { l -> JSON? in
            guard let t = e.words[l] else { return nil }
            var a: JSON = ["language": l, "term": t.term, "synonyms": t.also, "definition": NSNull(), "student_definition": t.simple.isEmpty ? NSNull() : t.simple as any Sendable, "kind": e.kind == "ai" ? "machine_draft" : e.kind, "review_source": e.kind == "ai" ? "ai" as any Sendable : NSNull()]
            if whole { a["reviewer"] = NSNull(); a["example"] = e.slug == "refraction" ? ["en": "A straw in a glass of water looks bent.", "bn": "পানির গ্লাসে রাখা নল বাঁকা দেখায়।", "ar": "تبدو القشة في كأس الماء منحنية."][l]! as any Sendable : NSNull() }
            return a
        }
        if let matched { j["matched"] = ["text": matched, "language": e.words.first { $0.value.term == matched || $0.value.also.contains(matched) }?.key ?? "en"] as JSON } else { j["matched"] = NSNull() }
        if whole {
            j["audio_url"] = NSNull(); j["mesh_id"] = NSNull(); j["licence"] = "CC BY 4.0"; j["source_refs"] = [["title": w("A made-up reference book", "একটি নমুনা রেফারেন্স বই", "كتاب مرجعي تجريبي"), "url": NSNull()] as JSON]
            j["reviewer"] = e.kind == "reviewed" ? w("Nila Sen", "নীলা সেন", "نيلا سين") as any Sendable : NSNull(); j["review_source"] = e.kind == "ai" ? "ai" as any Sendable : NSNull(); j["last_reviewed_at"] = "2026-12-01T10:00:00.000000Z"
            j["picture"] = e.picture ? ["url": link, "expires_at": now().addingTimeInterval(600).formatted(.iso8601), "width": 640, "height": 360, "credit": w("Drawn by the app", "অ্যাপের আঁকা", "رسمه التطبيق"), "licence": "CC BY 4.0", "source_url": NSNull()] as JSON as any Sendable : NSNull()
            j["related"] = e.related.compactMap { s in Self.entries.first { $0.slug == s } }.map { x -> JSON in ["slug": x.slug, "term": x.words["en"]!.term, "headwords": x.words.mapValues(\.term)] }
        }
        return j
    }
    private func dictionary(_ method: String, _ p: [String], _ q: [String: String]) throws -> (Data, Int) {
        let all = isEmpty ? [] : Self.entries
        switch (method, p.first, p.dropFirst().first) {
        case ("GET", "plain", _):
            let word = (q["word"] ?? "").lowercased(), old = word == "wherefore"
            if word == "waves", !isEmpty { return try say(["first": "study", "study": ["slug": "refraction", "term": "refraction"] as JSON, "plain": [JSON]()] as JSON) }
            if word == "tangent", !isEmpty { return try say(["first": "study", "study": ["slug": "tangent", "term": "Tangent"] as JSON, "plain": [["word": word, "pos": "n", "old": false, "senses": [["text": "A sudden change of subject.", "obsolete": false] as JSON, ["text": "A second sense.", "obsolete": false] as JSON]] as JSON]] as JSON) }
            guard ["table", "wherefore", "balance"].contains(word) else { return try say(["first": NSNull(), "study": NSNull(), "plain": [JSON]()] as JSON) }
            let sense: [JSON] = [["text": old ? "For what reason; why." : word == "balance" ? "A tool for weighing." : "A piece of furniture with a flat top and legs.", "obsolete": old]]
            return try say(["first": "plain", "study": NSNull(), "plain": [["word": word, "pos": old ? "adverb" : "noun", "old": old, "senses": sense] as JSON]] as JSON)
        case ("GET", nil, _):
            let words = (q["q"] ?? "").lowercased()
            let hits: [(Entry, String?)] = all.compactMap { e in
                if q["favourites"] == "1", !favourites.contains(e.slug) { return nil }; if let c = q["category"], c != e.category { return nil }; if let l = q["letter"], !e.words["en"]!.term.hasPrefix(l) { return nil }
                guard !words.isEmpty else { return (e, nil) }
                return e.words.values.flatMap { [$0.term] + $0.also }.sorted().first { $0.lowercased().contains(words) }.map { (e, $0 == e.words[tongue]?.term ? nil : $0) }
            }
            return try say((q["sort"] == "az" ? hits.sorted { $0.0.slug < $1.0.slug } : hits).map { row($0.0, matched: $0.1) }, meta: ["page": 1, "per_page": 30, "has_more": false, "personalised": true])
        case ("GET", "for-you", _): return try say(all.prefix(2).map { e in row(e).merging(["because": ["type": "topic", "label": w("Waves", "তরঙ্গ", "الموجات")] as JSON]) { $1 } })
        case ("GET", "categories", _):
            let groups = Dictionary(grouping: all, by: \.category).map { ["category": $0.key, "count": $0.value.count] as JSON }.sorted { ($0["category"] as! String) < ($1["category"] as! String) }
            let letters = Dictionary(grouping: all) { String($0.words["en"]!.term.prefix(1)) }.mapValues(\.count)
            return try say(groups, meta: ["total": all.count, "letters": letters.isEmpty ? [Int]() as any Sendable : letters])
        case (_, let slug?, let what):
            guard let e = all.first(where: { $0.slug == slug }) else { return try no(404, "not_found") }
            if what == "picture" { return q["from"] == String(linksFrom) ? (MadeUpFilm.picture(1.4, hue: 0), 200) : try no(403, "invalid_signature") }
            if what == "favourite" { if method == "POST" { favourites.insert(slug) } else { favourites.remove(slug) }; return try say(["slug": slug, "is_favourite": favourites.contains(slug)] as JSON) }
            return try say(row(e, whole: true))
        default: return try no(404, "not_found")
        }
    }
}
