import Foundation

/// A made-up plan that answers as the server does. Nothing leaves the phone.
public actor MadeUpPlanner {
    typealias JSON = [String: any Sendable]
    let language: Int, zone: TimeZone, isEmpty: Bool, now: @Sendable () -> Date
    var tasks: [JSON] = [], exams: [JSON] = [], trash: [String: JSON] = [:], count = 0
    /// The weekly classes, and what is different on one day.
    private var weekly: [JSON]?, different: [String: (start: String?, end: String?)] = [:]
    /// The plans: what was asked for, and the tasks that belong to each.
    var week: [String: Double]?
    var plans: [JSON] = [], removed: [JSON] = [], pausedOn: String?, takesOffer = false
    /// Asked to be silent, or to lose the answer after the work was done: for the tests.
    var isOffline = false, losesAnswer = false
    func set(offline: Bool = false, loses: Bool = false) { isOffline = offline; losesAnswer = loses }

    public init(language: String, zone: TimeZone, isEmpty: Bool = false, now: @escaping @Sendable () -> Date = { .now }) {
        let l = ["en", "bn", "ar"].firstIndex(of: language) ?? 0, today = DayClock(zone).date(now())
        self.language = l; self.zone = zone; self.isEmpty = isEmpty; self.now = now
        guard !isEmpty else { return }
        func w(_ t: String...) -> String { t[l] }
        let names = Self.subjects(l)
        func task(_ id: String, _ title: String, _ course: String?, _ minutes: Int?, _ day: Int?, at: String? = nil, done: Bool = false, _ priority: String = "medium") -> JSON {
            ["id": id, "title": title, "notes": NSNull(), "course_id": orNull(course), "topic_id": NSNull(), "exam_plan_id": NSNull(), "study_item_id": NSNull(), "estimate_minutes": orNull(minutes), "due_date": orNull(day.map { PlanDate.adding($0, to: today) }), "due_time": orNull(at), "priority": priority, "done_at": orNull(done ? "2026-12-29T05:00:00.000000Z" : nil), "archived_at": NSNull(),
             "course": orNull(course.map { ["id": $0, "name": names[$0]!, "colour": "#2563eb"] as JSON }), "topic": NSNull(), "exam_plan": NSNull(), "study_item": NSNull()]
        }
        // Today's are the ones Today shows, under the same ids.
        let known = ["Physics": "k1", "Chemistry": "k2", "Maths": "k3", "Biology": "k4", "Bangla": "k5"], made = DayBook.madeUp(language: "en", now: now(), zone: zone), said = DayBook.madeUp(language: language, now: now(), zone: zone)
        tasks = zip(said.overdue + said.day.tasks, made.overdue + made.day.tasks).map { t, e in task(t.id, t.title, known[e.course?.name ?? ""], t.minutes, t.dueDate == today ? 0 : -1, done: t.isDone) }
        tasks += [
            task("p1", w("Waves, first questions", "তরঙ্গ, প্রথম প্রশ্নগুলো", "الموجات، الأسئلة الأولى"), "k1", 40, 1, at: "17:00:00", "high"), task("p2", w("Write the summary of the story", "গল্পের সারাংশ লেখা", "اكتب ملخص القصة"), "k5", 30, 1),
            task("p3", w("Reaction rate", "বিক্রিয়ার হার", "سرعة التفاعل"), "k2", 45, 2), task("p4", w("Circles, exercise 4", "বৃত্ত, অনুশীলনী ৪", "الدوائر، التمرين 4"), "k3", 50, 3), task("p5", w("Read the plant tissue notes", "উদ্ভিদ টিস্যুর নোট পড়া", "اقرأ ملاحظات أنسجة النبات"), "k4", 25, 5),
            task("p6", w("Find the old test papers", "পুরোনো প্রশ্নপত্র খোঁজা", "ابحث عن أوراق الاختبارات القديمة"), nil, nil, nil),
        ]
        func exam(_ id: String, _ name: String, _ type: String, _ course: String, _ day: Int, at: String? = nil, weight: Double? = nil) -> JSON {
            ["id": id, "name": name, "type": type, "date": PlanDate.adding(day, to: today), "time": orNull(at), "course_id": course, "course": ["id": course, "name": names[course]!, "colour": "#2563eb"] as JSON, "weight": orNull(weight), "topic_ids": NSNull(), "grade_value": NSNull(), "grade_max": NSNull(), "grade_note": NSNull(), "archived_at": NSNull()]
        }
        let e = PlanDate.adding(24, to: today)
        plans = [["id": "pl1", "name": w("Physics test", "পদার্থবিজ্ঞান পরীক্ষা", "اختبار الفيزياء"), "exam_date": e, "start_date": PlanDate.adding(-3, to: today), "kind": "exam", "courses": ["k1"], "topics": ["t1", "t2", "t3"], "hsc": NSNull()]]
        // Two sessions that slipped past, one done, the rest to come.
        for (n, d) in [-3, -2, -1, 1, 3, 5, 8, 11].enumerated() { let t = Self.topics(l)[n % 3]; tasks.append(Self.session("pt\(n)", t, 40, PlanDate.adding(d, to: today), plan: "pl1", until: e, done: n == 0, l)) }
        exams = [exam("e1", w("Chemistry class test", "রসায়ন ক্লাস টেস্ট", "اختبار الكيمياء الصفي"), "quiz", "k2", 2, at: "10:00:00", weight: 10), exam("e2", w("Lab report", "ল্যাব রিপোর্ট", "تقرير المختبر"), "lab_report", "k1", 6), exam("e3", w("Physics test", "পদার্থবিজ্ঞান পরীক্ষা", "اختبار الفيزياء"), "exam", "k1", 23, at: "09:30:00", weight: 30)]
    }
    static func subjects(_ l: Int) -> [String: String] { ["k1": ["Physics", "পদার্থবিজ্ঞান", "الفيزياء"][l], "k2": ["Chemistry", "রসায়ন", "الكيمياء"][l], "k3": ["Maths", "গণিত", "الرياضيات"][l], "k4": ["Biology", "জীববিজ্ঞান", "الأحياء"][l], "k5": ["Bangla", "বাংলা", "البنغالية"][l]] }
    /// Subject, id and name of every made-up topic.
    static func topics(_ l: Int) -> [(course: String, id: String, name: String)] {
        [("k1", "t1", ["Waves and sound", "তরঙ্গ ও শব্দ", "الموجات والصوت"][l]), ("k1", "t2", ["Light and lenses", "আলো ও লেন্স", "الضوء والعدسات"][l]), ("k1", "t3", ["Heat and gas", "তাপ ও গ্যাস", "الحرارة والغاز"][l]),
         ("k2", "t4", ["Reaction rate", "বিক্রিয়ার হার", "سرعة التفاعل"][l]), ("k2", "t5", ["Chemical bonding", "রাসায়নিক বন্ধন", "الروابط الكيميائية"][l]),
         ("k3", "t6", ["Circles", "বৃত্ত", "الدوائر"][l]), ("k3", "t7", ["Straight lines", "সরলরেখা", "الخطوط المستقيمة"][l]), ("k4", "t8", ["Cell division", "কোষ বিভাজন", "انقسام الخلية"][l])]
    }
    static func session(_ id: String, _ t: (course: String, id: String, name: String), _ minutes: Int, _ day: String, plan: String, until: String, done: Bool = false, _ l: Int) -> JSON {
        ["id": id, "title": ["Read: ", "পড়ুন: ", "اقرأ: "][l] + t.name, "notes": NSNull(), "course_id": t.course, "topic_id": t.id, "exam_plan_id": plan, "study_item_id": NSNull(), "estimate_minutes": minutes, "due_date": day, "due_time": NSNull(), "priority": "medium", "done_at": orNull(done ? "2026-12-29T05:00:00.000000Z" : nil), "archived_at": NSNull(),
         "course": ["id": t.course, "name": subjects(l)[t.course] ?? "", "colour": "#2563eb"] as JSON, "topic": ["id": t.id, "name": t.name, "chapter_key": NSNull()] as JSON, "exam_plan": ["id": plan, "exam_date": until] as JSON, "study_item": NSNull()]
    }
    /// Made-up chapters of the HSC: subject, course, key and name.
    static func chapters(_ l: Int) -> [(subject: String, course: String, key: String, name: String)] {
        [("physics", "k1", "h1", ["Motion in a line", "সরল পথে গতি", "الحركة في خط"][l]), ("physics", "k1", "h2", ["Work and energy", "কাজ ও শক্তি", "الشغل والطاقة"][l]), ("physics", "k1", "h3", ["Waves", "তরঙ্গ", "الموجات"][l]), ("chemistry", "k2", "h4", ["Bonds", "বন্ধন", "الروابط"][l]), ("chemistry", "k2", "h5", ["Reaction rate", "বিক্রিয়ার হার", "سرعة التفاعل"][l]), ("biology", "k4", "h6", ["The cell", "কোষ", "الخلية"][l]), ("biology", "k4", "h7", ["Plant tissue", "উদ্ভিদ টিস্যু", "أنسجة النبات"][l])]
    }
    public nonisolated func api(language: String) -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { [self] in try await answer($0) }) }

    func w(_ t: String...) -> String { t[language] }
    var today: String { DayClock(zone).date(now()) }
    func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), status) }
    func no(_ status: Int, _ code: String, _ title: String = "", _ more: JSON = [:]) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: (["code": code, "title": title] as JSON).merging(more) { $1 }), status) }

    func answer(_ r: URLRequest) async throws -> (Data, Int) {
        count += 1; if isOffline { throw APIError.offline }
        let a = try route(r); if losesAnswer { losesAnswer = false; throw APIError.offline }
        return a
    }
    private func route(_ r: URLRequest) throws -> (Data, Int) {
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let q = Dictionary((URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { $1 }
        let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch (method, p.first ?? "", p.count) {
        case ("GET", "tasks", 1): return try say(tasks.filter { t in guard q["status"] != "open" || t["done_at"] is NSNull else { return false }; guard let d = t["due_date"] as? String else { return true }; return d >= q["from"] ?? "" && d <= q["to"] ?? "9" })
        case ("GET", "assessments", 1): return try say(exams.filter { ($0["date"] as! String) >= q["from"] ?? "" && ($0["date"] as! String) <= q["to"] ?? "9" })
        case ("POST", "tasks", 1): if let known = tasks.first(where: { $0["id"] as? String == body["id"] as? String }) { return try say(known) }; tasks.append(filled(["done_at": NSNull(), "exam_plan": NSNull(), "study_item": NSNull()], body)); return try say(tasks.last!, 201)
        case ("POST", "assessments", 1): exams.append(filled(["id": "e\(count)n"], body)); return try say(exams.last!, 201)
        case ("PATCH", "tasks", 2): return try change(&tasks, p[1], body)
        case ("PATCH", "assessments", 2): return try change(&exams, p[1], body)
        case ("DELETE", "tasks", 2): return try drop(&tasks, p[1])
        case ("DELETE", "assessments", 2): return try drop(&exams, p[1])
        case ("POST", "tasks", 3) where p[2] == "archive": return try drop(&tasks, p[1])
        case ("POST", "assessments", 3) where p[2] == "archive": return try drop(&exams, p[1])
        case ("POST", "tasks", 3): if let t = trash.removeValue(forKey: p[1]) { tasks.append(t) }; return try say([:] as JSON)
        case ("POST", "assessments", 3): if let t = trash.removeValue(forKey: p[1]) { exams.append(t) }; return try say([:] as JSON)
        case ("POST", "reminders", 1): return try say(["id": "b\(count)"] as JSON, 201)
        case ("GET", "study-days", 1): return try say(studied(from: q["from"] ?? "", to: q["to"] ?? ""))
        case ("GET", "courses", 1): return try say(isEmpty ? [JSON]() : Self.subjects(language).sorted { $0.key < $1.key }.map { id, name in ["id": id, "name": name, "colour": "#2563eb", "term_id": "s1", "archived_at": NSNull(), "topics_count": Self.topics(language).count { $0.course == id }, "questions_count": id == "k4" ? 0 : 12, "open_doubts_count": 0, "notes_count": 0] as JSON })
        case ("GET", "courses", 2): return try say(["id": p[1], "name": Self.subjects(language)[p[1]] ?? "", "topics": Self.topics(language).filter { $0.course == p[1] }.map { ["id": $0.id, "name": $0.name, "chapter_key": NSNull()] as JSON }] as JSON)
        case ("GET", "spaces", 1): return try say(isEmpty ? [JSON]() : [["id": "k1", "type": "class", "name": w("Physics, first year", "পদার্থবিজ্ঞান, প্রথম বর্ষ", "الفيزياء، السنة الأولى")] as JSON])
        case ("GET", "spaces", 3) where p[2] == "routine":
            // The same hours as the class itself shows.
            func h(_ n: Int, _ s: String, _ e: String, _ title: String, _ room: String, _ state: String = "normal") -> JSON { ["key": "\(n)-\(s)", "space_id": "k1", "date": PlanDate.adding(n, to: today), "starts_at": s, "ends_at": e, "title": title, "room": room, "status": state] }
            let waves = w("Waves", "তরঙ্গ", "الموجات")
            return try say(["occurrences": [h(2, "10:00", "11:00", waves, "204", "moved_away"), h(3, "14:00", "15:00", waves, "110", "moved_here")].filter { ($0["date"] as! String) >= q["from"] ?? "" && ($0["date"] as! String) <= q["to"] ?? "9" }] as JSON)
        case ("GET", "notices", 2): return try say(isEmpty ? [JSON]() : [["id": "n1", "space_id": "k1", "space_name": w("Physics, first year", "পদার্থবিজ্ঞান, প্রথম বর্ষ", "الفيزياء، السنة الأولى"), "title": w("The lab report is due", "ল্যাব রিপোর্ট জমা দেওয়ার সময়", "موعد تسليم تقرير المختبر"), "deadline_at": now().addingTimeInterval(2 * 86400).formatted(.iso8601)] as JSON])
        case (_, "timetable", _): return try timetable(method, p, q, body)
        case ("GET", "today", 1): return try say(["date": today, "timezone": zone.identifier, "next_deadline": NSNull()] as JSON)
        case ("GET", "doubts", 1): return try say([JSON]())
        case ("GET", "review", 2): return try say(["due": isEmpty ? 0 : 8, "oldest_due_at": NSNull(), "next_due_at": NSNull(), "scheduled": 20] as JSON)
        case ("GET", "practice-sessions", 1): return try say(isEmpty ? [JSON]() : [["id": "ps1", "started_at": ISO8601DateFormatter().string(from: now().addingTimeInterval(-90000)), "finished_at": NSNull(), "attempts_count": 3, "question_ids": (1...10).map { "q\($0)" }, "course": ["id": "k2", "name": Self.subjects(language)["k2"]!] as JSON] as JSON])
        case ("GET", "practice-sessions", 2): return try say(["count": isEmpty ? 0 : 12] as JSON)
        case ("GET", "performance", 2): return try say(["window": ["days": 30] as JSON, "recurring_mistakes": 0, "weak_topics": ["weak": isEmpty ? [JSON]() : [["topic": ["id": "t4", "name": Self.topics(language)[3].name, "course_id": "k2"] as JSON, "n": 20, "correct": 9, "accuracy": 0.45, "lower_bound": 0.26] as JSON], "too_few": [JSON](), "threshold": 0.6] as JSON, "by_course": [JSON]()] as JSON)
        case ("GET", "exam-plans", 1): return try say(plans.map { p in
            let t = mine(p); return ["id": p["id"]!, "name": p["name"]!, "assessment_id": NSNull(), "course_id": NSNull(), "source": "rules", "exam_date": p["exam_date"]!, "course": NSNull(), "courses": (p["courses"] as! [String]).map(course), "kind": p["kind"]!, "hsc": !(p["hsc"] is NSNull), "study": NSNull(), "tasks": t.count, "done": t.count { !($0["done_at"] is NSNull) }, "upcoming": (p["exam_date"] as! String) > today] as JSON })
        case ("GET", "exam-plans", 2) where p[1] == "syllabus":
            let e = exams.first { $0["id"] as? String == q["assessment_id"] }, c = e.map { [$0["course_id"] as! String] } ?? q.filter { $0.key.hasPrefix("course_ids") }.sorted { $0.key < $1.key }.map(\.value)
            return try say(["exam": ["assessment_id": orNull(e?["id"]), "course_id": NSNull(), "course": NSNull(), "name": e?["name"] ?? "", "date": orNull(e?["date"]), "time": NSNull()] as JSON, "topics": Self.topics(language).filter { c.contains($0.course) }.enumerated().map { n, t in ["id": t.id, "name": t.name, "course_id": t.course, "accuracy": NSNull(), "measured_accuracy": orNull(n == 0 ? 0.55 : nil), "attempts": n == 0 ? 20 : 0, "covered": n == 0, "due_reviews": 0, "doubts_open": 0, "doubts_high": 0, "asked_count": 0] as JSON }, "default_hours": ["1": 2, "2": 2, "3": 2, "4": 2, "5": 0, "6": 3, "7": 3] as JSON, "today": today] as JSON)
        case ("POST", "exam-plans", 2) where p[1] == "preview": let d = draft(body); return try say(["plan": d.json, "exam": ["name": d.name] as JSON, "inputs": [:] as JSON, "exam_plan_id": NSNull()] as JSON)
        case ("POST", "exam-plans", 1):
            guard body["confirm"] as? Bool == true else { return try no(422, "confirm_required") }
            let d = draft(body), id = "pl\(count)"; guard !d.blocks.isEmpty else { return try no(422, "nothing_to_save", "Nothing to save") }
            plans.append(["id": id, "name": d.name, "exam_date": d.end, "start_date": today, "kind": body["assessment_id"] == nil && body["exam_date"] == nil ? "length" : "exam", "courses": Array(Set(d.blocks.map(\.topic.course))).sorted(), "topics": d.topics, "hsc": NSNull()])
            tasks += d.blocks.enumerated().map { n, b in Self.session("\(id)-\(n)", b.topic, b.minutes, b.day, plan: id, until: d.end, language) }; return try say(whole(plans.last!), 201)
        case ("GET", "me", 1): return try say(["study_hours": orNull(week), "daily_goal_minutes": 90] as JSON)
        case ("PATCH", "me", 1): week = (body["study_hours"] as? [String: Any])?.compactMapValues { ($0 as? NSNumber)?.doubleValue }; return try say([:] as JSON)
        case ("POST", "exam-plans", 2) where p[1] == "refine":
            var given = body
            if let id = body["exam_plan_id"] as? String, let plan = plans.first(where: { $0["id"] as? String == id }) { given = ["exam_date": plan["exam_date"] as! String, "topics": (plan["topics"] as! [String]).map { ["id": $0] }, "hours": ["1": 1.0]] }
            let d = draft(given)
            return try say(["plan": lookedOver(d.json), "exam": ["name": d.name] as JSON, "inputs": [:] as JSON, "ai": ["status": "refined", "days": 14] as JSON] as JSON)
        case ("POST", "exam-plans", 3) where p[1] == "goal": return try say(goalDays(until: body["end_date"] as? String ?? today))
        case ("POST", "exam-plans", 2) where p[1] == "goal":
            let id = "pl\(count)", end = body["end_date"] as? String ?? today
            plans.append(["id": id, "name": body["goal"] as? String ?? "", "exam_date": end, "start_date": today, "kind": "goal", "courses": ["k1"], "topics": ["t1", "t2"], "hsc": NSNull()])
            return try keepGoal(id, end, body)
        case ("POST", "exam-plans", 3) where p[2] == "adjust": return try say(goalDays(until: plans.first { $0["id"] as? String == p[1] }?["exam_date"] as? String ?? today).merging(["replace": ["delete": 2, "create": 3] as JSON]) { $1 })
        case ("POST", "exam-plans", 4) where p[2] == "adjust":
            tasks.removeAll { $0["exam_plan_id"] as? String == p[1] && $0["done_at"] is NSNull }
            return try keepGoal(p[1], plans.first { $0["id"] as? String == p[1] }?["exam_date"] as? String ?? today, body)
        case ("GET", "exam-plans", 2): return try plans.first { $0["id"] as? String == p[1] }.map { try say(whole($0)) } ?? no(404, "not_found")
        case ("PATCH", "exam-plans", 2): guard let i = plans.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }; plans[i]["name"] = body["name"] as? String ?? ""; return try say(whole(plans[i]))
        case ("DELETE", "exam-plans", 2):
            guard let i = plans.firstIndex(where: { $0["id"] as? String == p[1] }) else { if p[1] == "rp" { takesOffer = false; return (Data(), 204) }; return try no(404, "not_found") }
            var gone = plans.remove(at: i); gone["kept"] = tasks.filter { $0["exam_plan_id"] as? String == p[1] && $0["done_at"] is NSNull }; removed.append(gone); tasks.removeAll { $0["exam_plan_id"] as? String == p[1] && $0["done_at"] is NSNull }; return (Data(), 204)
        case ("POST", "exam-plans", 3):
            if p[2] == "restore" { if p[1] == "rp" { takesOffer = true }; if let i = removed.firstIndex(where: { $0["id"] as? String == p[1] }) { let r = removed.remove(at: i); tasks += r["kept"] as! [JSON]; plans.append(r) }; return try say([:] as JSON) }
            guard let plan = plans.first(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
            let late = tasks.indices.filter { tasks[$0]["exam_plan_id"] as? String == p[1] && tasks[$0]["done_at"] is NSNull && (tasks[$0]["due_date"] as! String) < today }
            if p[2] == "replan", body["confirm"] == nil { return try say(["plan": draft(["exam_date": plan["exam_date"] as! String, "topics": (plan["topics"] as! [String]).map { ["id": $0] }, "hours": ["1": 1.0]]).json, "exam": ["name": plan["name"]!] as JSON, "inputs": [:] as JSON, "exam_plan_id": p[1], "replace": ["delete": 5, "create": 7] as JSON] as JSON) }
            for (n, i) in late.enumerated() { tasks[i]["due_date"] = PlanDate.adding(n + 1, to: today) }
            return try say(whole(plan).merging(["moved": late.count]) { $1 })
        case ("GET", "hsc", 2):
            let all = isEmpty ? [] : Self.chapters(language)
            return try say(["subjects": ["physics", "chemistry", "biology"].compactMap { s in let c = all.filter { $0.subject == s }; return c.isEmpty ? nil : ["subject": s, "papers": [["id": "l-\(s)", "paper": 1, "course_name": s, "chapters": c.enumerated().map { n, c in ["key": c.key, "name": c.name, "size": 20, "number": n + 1, "topic_id": NSNull(), "exam_id": NSNull()] as JSON }] as JSON]] as JSON }] as JSON)
        case ("GET", "hsc", 4): return try say([JSON]())
        case ("POST", "hsc", 2), ("PUT", "hsc", 3):
            let old = method == "PUT" ? plans.firstIndex { $0["id"] as? String == p[2] } : nil
            if old == nil, let runs = plans.first(where: { !($0["hsc"] is NSNull) }) { return try no(409, "plan_exists", "You already have an HSC plan", ["plan_id": runs["id"]!]) }
            let keys = (body["chapters"] as? [[String: Any]])?.compactMap { $0["key"] as? String } ?? old.map { plans[$0]["topics"] as! [String] } ?? [], days = body["days"] as? Int ?? old.map { PlanDate.days(from: today, to: plans[$0]["exam_date"] as! String) } ?? 0, hours = body["hours"] as? Int ?? 5, per = body["per_week"] as? Int ?? 7
            guard HscInputs.studyDays(days, perWeek: per, start: today) * hours >= keys.count else { return try no(422, "not_enough_time", "There is not enough time for these chapters") }
            let id = old.map { plans[$0]["id"] as! String } ?? "hsc1", end = PlanDate.adding(days, to: today), ch = Self.chapters(language).filter { keys.contains($0.key) }
            let plan: JSON = ["id": id, "name": "HSC", "exam_date": end, "start_date": today, "kind": "length", "courses": Array(Set(ch.map(\.course))).sorted(), "topics": keys, "hsc": ["order": body["order"] as? String ?? "serial", "per_week": per, "hours": hours, "cycle_start": today, "subjects": Dictionary(ch.map { ($0.course, $0.subject) }) { $1 }] as JSON]
            if let old { plans[old] = plan; tasks.removeAll { $0["exam_plan_id"] as? String == id && $0["done_at"] is NSNull } } else { plans.append(plan) }
            for (n, k) in keys.enumerated() { if let c = ch.first(where: { $0.key == k }) { for part in 0..<2 where n * 2 + part < days { tasks.append(Self.session("\(id)-\(count)-\(n)-\(part)", (c.course, c.key, c.name), 60 * hours, PlanDate.adding(n * 2 + part, to: today), plan: id, until: end, language)) } } }
            return try say(whole(plan), 201)
        case ("GET", "tasks", 3) where p[2] == "open": return p[1] == "ri0b" ? try say(["to": "/classes/c1/lessons/l1"] as JSON) : try no(403, "plan_item_closed")
        case ("GET", "study-plans", 1), ("POST", "study-plans", 2): 
            let plans: [JSON] = takesOffer ? [readyCard] : []
            let offer: JSON = ["id": "o1", "name": w("Two weeks of revision", "দুই সপ্তাহের রিভিশন", "أسبوعان من المراجعة"), "note": w("A short read and a few questions each day.", "প্রতিদিন অল্প পড়া আর কয়েকটি প্রশ্ন।", "قراءة قصيرة وبعض الأسئلة كل يوم."), "days": 14]
            let offered: [JSON] = isEmpty || takesOffer ? [] : [offer], all: JSON = ["data": plans, "offered": offered]
            return (try JSONSerialization.data(withJSONObject: all), 200)
        case ("POST", "study-plans", 3) where p[1] == "offered": takesOffer = true; return try say(readyCard)
        case ("GET", "study-plans", 2): return try takesOffer ? say(readyPage) : no(404, "not_found")
        case ("POST", "study-plans", 3): pausedOn = p[2] == "pause" ? today : p[2] == "resume" ? nil : pausedOn; return try say(readyPage)
        default: return try no(404, "not_found")
        }
    }
    private func course(_ id: String) -> JSON { ["id": id, "name": Self.subjects(language)[id] ?? "", "colour": "#2563eb"] }
    private func mine(_ p: JSON) -> [JSON] { tasks.filter { $0["exam_plan_id"] as? String == p["id"] as? String } }
    /// A saved plan as the server shows it.
    private func whole(_ p: JSON) -> JSON {
        let t = mine(p), late = t.filter { $0["done_at"] is NSNull && ($0["due_date"] as! String) < today }.count, isHsc = !(p["hsc"] is NSNull)
        let known = Self.topics(language).map { ($0.course, $0.id, $0.name) } + Self.chapters(language).map { ($0.course, $0.key, $0.name) }, ids = p["topics"] as! [String]
        return ["id": p["id"]!, "name": p["name"]!, "assessment_id": NSNull(), "course_id": NSNull(), "timezone": zone.identifier, "source": "rules", "exam_date": p["exam_date"]!, "start_date": p["start_date"]!, "replanned_at": NSNull(), "created_at": NSNull(), "course": NSNull(), "courses": (p["courses"] as! [String]).map(course), "kind": p["kind"]!, "hsc": isHsc, "study": NSNull(),
                "inputs": ["topics": ids.map { ["id": $0, "weight": isHsc ? 2 : 1] as JSON }, "hsc": p["hsc"]!] as JSON,
                "summary": ["days": t.filter { !($0["done_at"] is String) }.map { x in ["date": x["due_date"]!, "review_day": false, "allocations": [["topic_id": x["topic_id"]!, "minutes": x["estimate_minutes"]!, "activity": "read", "reason": ["key": "not_covered", "params": [JSON]()] as JSON, "reason_text": NSNull(), "source": "rules", "task_id": x["id"]!] as JSON]] as JSON }] as JSON,
                "topics": ids.compactMap { id in known.first { $0.1 == id }.map { ["id": $0.1, "name": $0.2, "course_id": $0.0, "chapter_key": orNull(isHsc ? $0.1 : nil)] as JSON } },
                "tasks": t.map { ["id": $0["id"]!, "title": $0["title"]!, "course_id": $0["course_id"]!, "topic_id": $0["topic_id"]!, "estimate_minutes": $0["estimate_minutes"]!, "priority": "medium", "due_date": $0["due_date"]!, "done": !($0["done_at"] is NSNull)] as JSON },
                "progress": ["tasks": t.count, "done": t.count { !($0["done_at"] is NSNull) }, "missed": late, "minutes_done": 0, "minutes_planned": 0] as JSON, "today": today, "replan_suggested": late > 0, "catch_up": late > 0, "reviews_due": [JSON]()]
    }
    /// Three days as AI would write them. The mark must come back with them, as on the server.
    private func goalDays(until end: String) -> JSON {
        let all = Self.topics(language), why = w("Start with the easy part.", "সহজ অংশ দিয়ে শুরু।", "ابدأ بالجزء السهل."), ways = ["read", "practice", "mock"]
        let days = (0..<min(3, max(1, PlanDate.days(from: today, to: end)))).map { n in (PlanDate.adding(n, to: today), all[n % 2], ways[n]) }
        var given: [JSON] = [], shown: [JSON] = []
        for d in days {
            let one: JSON = ["topic": d.1.name, "ref": "T1", "activity": d.2, "minutes": 45, "reason": why]
            let block: JSON = ["topic_id": d.1.id, "topic": d.1.name, "minutes": 45, "activity": d.2, "reason": ["key": "goal", "params": [JSON]()] as JSON, "reason_text": why, "source": "ai"]
            given.append(["date": d.0, "sessions": [one]])
            shown.append(["date": d.0, "review_day": false, "allocations": [block]])
        }
        let topics: [JSON] = all.prefix(2).map { ["id": $0.id, "name": $0.name, "course_id": $0.course] as JSON }
        let totals: JSON = ["planned_minutes": 45 * days.count, "sessions": days.count, "days": days.count]
        let plan: JSON = ["start_date": today, "topics": topics, "totals": totals, "days": shown]
        return ["days": given, "token": String(repeating: "a", count: 64), "ai": ["requests": 1] as JSON, "plan": plan]
    }
    private func keepGoal(_ id: String, _ end: String, _ body: [String: Any]) throws -> (Data, Int) {
        guard body["confirm"] as? Bool == true, body["token"] as? String == String(repeating: "a", count: 64), let days = body["days"] as? [[String: Any]] else { return try no(422, "draft_stale", "This plan needs building again") }
        let all = Self.topics(language)
        for (n, d) in days.enumerated() { tasks.append(Self.session("\(id)-\(count)-\(n)", all[n % 2], 45, d["date"] as? String ?? today, plan: id, until: end, language)) }
        return try say(whole(plans.first { $0["id"] as? String == id }!), 201)
    }
    /// A plan as AI hands it back: other minutes, and a reason in words.
    private func lookedOver(_ d: JSON) -> JSON {
        let why = w("You answered less of this right, so it gets more time.", "এখানে কম উত্তর ঠিক হয়েছে, তাই সময় বেশি।", "إجاباتك الصحيحة هنا أقل، لذلك وقته أطول.")
        var out = d, days = d["days"] as? [JSON] ?? []
        let other: JSON = ["minutes": 75, "reason_text": why, "source": "ai"]
        for i in days.indices { days[i]["allocations"] = (days[i]["allocations"] as? [JSON] ?? []).map { $0.merging(other) { $1 } } }
        out["days"] = days
        return out
    }
    /// One topic a day in turn, on the days with hours. Enough to see and to try; the real sharing is the server's.
    private func draft(_ b: [String: Any]) -> (json: JSON, name: String, end: String, topics: [String], blocks: [(day: String, topic: (course: String, id: String, name: String), minutes: Int)]) {
        let e = exams.first { $0["id"] as? String == b["assessment_id"] as? String }, end = e?["date"] as? String ?? b["exam_date"] as? String ?? PlanDate.adding((b["weeks"] as? Int ?? 4) * 7, to: today)
        let ids = (b["topics"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }, topics = ids.compactMap { id in Self.topics(language).first { $0.id == id } }, hours = b["hours"] as? [String: Double] ?? [:], n = max(0, PlanDate.days(from: today, to: end))
        let days = topics.isEmpty ? [] : (0..<n).map { PlanDate.adding($0, to: today) }.filter { (hours[String(PlanDate.weekday($0))] ?? 0) > 0 }, blocks = days.enumerated().map { (day: $1, topic: topics[$0 % topics.count], minutes: 60) }, name = e?["name"] as? String ?? (b["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? w("My plan", "আমার পরিকল্পনা", "خطتي")
        let json: JSON = ["version": 1, "today": today, "start_date": today, "exam_date": end, "review_date": NSNull(), "days": blocks.map { b in ["date": b.day, "weekday": PlanDate.weekday(b.day), "hours_minutes": 120, "busy_minutes": 0, "capacity_minutes": 120, "review_day": false, "allocations": [["topic_id": b.topic.id, "minutes": b.minutes, "activity": "read", "reason": ["key": "not_covered", "params": [JSON]()] as JSON, "reason_text": NSNull(), "source": "rules"] as JSON], "total_minutes": b.minutes] as JSON },
                          "topics": topics.map { ["id": $0.id, "name": $0.name, "course_id": $0.course] as JSON }, "warnings": [String](), "totals": ["needed_minutes": blocks.count * 60, "available_minutes": blocks.count * 120, "planned_minutes": blocks.count * 60, "missing_minutes": 0, "days": n, "study_days": blocks.count, "tasks": blocks.count] as JSON, "shortfall": NSNull()]
        return (json, name, end, ids, blocks)
    }
    private var readyCard: JSON { ["id": "r1", "exam_plan_id": "rp", "name": w("Two weeks of revision", "দুই সপ্তাহের রিভিশন", "أسبوعان من المراجعة"), "batch": NSNull(), "day": 1, "days": 14, "start_on": today, "last_on": PlanDate.adding(13, to: today), "state": pausedOn == nil ? "running" : "paused", "paused_on": orNull(pausedOn), "done": 0, "total": 28, "today": 2, "notice": NSNull(), "stuck": NSNull()] }
    private func readyDay(_ d: Int) -> JSON {
        let note: JSON = ["task_id": "ri\(d)a", "title": Self.topics(language)[d].name, "note": NSNull(), "minutes": 30, "time": NSNull(), "done": false, "kind": "note", "open": false]
        let ten: JSON = ["task_id": "ri\(d)b", "title": w("Ten questions", "দশটি প্রশ্ন", "عشرة أسئلة"), "note": NSNull(), "minutes": 15, "time": NSNull(), "done": false, "kind": "lesson", "open": d == 0]
        return ["date": PlanDate.adding(d, to: today), "day": d + 1, "items": [note, ten]]
    }
    private var readyPage: JSON {
        let list: [JSON] = (0..<5).map { readyDay($0) }
        let more: JSON = ["note": NSNull(), "now": today, "before": 0, "can_start_over": false, "end": NSNull(), "list": list]
        return readyCard.merging(more) { $1 }
    }
    /// What was sent, laid over what was there, with the subject and the topic spelled out as the server does.
    private func filled(_ old: JSON, _ body: [String: Any]) -> JSON {
        var t = old
        for (k, v) in body { switch v { case let s as String: t[k] = s; case let n as NSNumber: t[k] = CFGetTypeID(n) == CFBooleanGetTypeID() ? n.boolValue as any Sendable : n.doubleValue == n.doubleValue.rounded() ? n.intValue as any Sendable : n.doubleValue as any Sendable; case let l as [String]: t[k] = l; default: t[k] = NSNull() } }
        if body["course_id"] != nil { t["course"] = orNull((t["course_id"] as? String).flatMap { id in Self.subjects(language)[id].map { ["id": id, "name": $0, "colour": "#2563eb"] as JSON } }) }
        if body["topic_id"] != nil { t["topic"] = orNull((t["topic_id"] as? String).flatMap { id in Self.topics(language).first { $0.id == id }.map { ["id": id, "name": $0.name, "chapter_key": NSNull()] as JSON } }) }
        if let done = body["done"] as? Bool { t["done_at"] = orNull(done ? "2026-12-29T05:00:00.000000Z" : nil); t["done"] = nil }
        return t
    }
    private func change(_ all: inout [JSON], _ id: String, _ body: [String: Any]) throws -> (Data, Int) {
        guard let i = all.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
        all[i] = filled(all[i], body); return try say(all[i])
    }
    /// The weekly classes, and what is different on one day.
    /// The same calm rhythm every month, up to today.
    private func studied(from: String, to: String) -> [JSON] {
        guard !isEmpty else { return [] }
        let names = Self.subjects(language).sorted { $0.key < $1.key }
        return (0...max(0, min(41, PlanDate.days(from: from, to: to)))).compactMap { i in
            let d = PlanDate.adding(i, to: from), n = Int(d.suffix(2)) ?? 0; guard d <= today, n % 4 != 0 else { return nil }
            let parts: [JSON] = names.prefix(n % 3 == 0 ? 2 : 1).enumerated().map { k, s in
                let t = Self.topics(language).first { $0.course == s.key }, answers = n % 2 == 0 ? 8 + n % 5 : 0
                return ["course": ["id": s.key, "name": s.value, "colour": "blue", "term_id": "s1"] as JSON, "minutes": 20 + n * 7 % 55 + k * 15, "answers": answers, "topics": answers > 0 && t != nil ? [["id": t!.id, "name": t!.name, "answers": answers] as JSON] : [JSON]()]
            }
            return ["date": d, "minutes": parts.reduce(0) { $0 + ($1["minutes"] as? Int ?? 0) }, "answers": parts.reduce(0) { $0 + ($1["answers"] as? Int ?? 0) }, "courses": parts]
        }
    }
    private func timetable(_ method: String, _ p: [String], _ q: [String: String], _ body: [String: Any]) throws -> (Data, Int) {
        if weekly == nil { weekly = isEmpty ? [] : [2, 4].map { ["id": "tt\($0)", "title": w("Physics class", "পদার্থবিজ্ঞান ক্লাস", "حصة الفيزياء"), "course_id": "k1", "kind": "lecture", "location": w("Room 12", "কক্ষ ১২", "القاعة 12"), "weekday": $0, "start_time": "10:00", "end_time": "11:00", "valid_from": "2026-09-01", "valid_until": NSNull(), "timezone": zone.identifier] as JSON } }
        let at = p.count > 1 ? weekly!.firstIndex { $0["id"] as? String == p[1] } : nil
        if p.count == 1, method == "GET" {
            let from = q["from"] ?? today, to = q["to"] ?? from, days = (0...max(0, PlanDate.days(from: from, to: to))).map { PlanDate.adding($0, to: from) }
            let hours = days.flatMap { d in weekly!.filter { ($0["weekday"] as? Int) == PlanDate.weekday(d) && ($0["valid_from"] as? String ?? "") <= d && ($0["valid_until"] as? String ?? "9") >= d && PlanDate.days(from: $0["valid_from"] as? String ?? d, to: d) / 7 % max(1, $0["every_weeks"] as? Int ?? 1) == 0 }.map { c -> JSON in
                let id = "\(c["id"] as? String ?? ""):\(d)", x = different[id]
                return ["key": id, "entry_id": c["id"]!, "title": c["title"]!, "kind": c["kind"] ?? "other", "group_name": c["group_name"] ?? NSNull(), "location": c["location"] ?? NSNull(), "date": d, "viewer_date": d, "viewer_start": x?.start ?? c["start_time"]!, "viewer_end": x?.end ?? c["end_time"]!, "cancelled": x != nil && x?.start == nil, "moved": x?.start != nil]
            } }
            return try say(["entries": weekly!, "occurrences": hours, "overlaps": [JSON](), "timezone": zone.identifier] as JSON)
        }
        if p.count > 1, p[1] == "feed" { let n = p.count > 2 ? "new" : "one"; return try say(["url": "https://example.org/\(n).ics", "webcal": "webcal://example.org/\(n).ics"] as JSON) }
        if p.count == 3, p[1] == "import" { return try say(["entries": [["title": "Maths", "kind": "lecture", "weekday": 1, "start_time": "08:00", "end_time": "09:00", "valid_from": today, "timezone": zone.identifier, "duplicate": false] as JSON], "tasks": [["title": "Book fair", "due_date": today] as JSON], "skipped": [["title": "x", "reason": "no_start"] as JSON]] as JSON) }
        if p.count == 2, p[1] == "import" {
            for e in body["entries"] as? [[String: Any]] ?? [] { weekly!.append(["id": "tt-\(count)", "title": e["title"] as? String ?? "", "kind": "lecture", "weekday": e["weekday"] as? Int ?? 1, "start_time": e["start_time"] as? String ?? "", "end_time": e["end_time"] as? String ?? "", "valid_from": today]) }
            return try say([:] as JSON, 201)
        }
        if p.count == 4, let at { let id = "\(weekly![at]["id"] as? String ?? ""):\(p[3])"; different[id] = method == "DELETE" ? nil : (body["start_time"] as? String, body["end_time"] as? String); return method == "DELETE" ? (Data(), 204) : try say([:] as JSON) }
        var c: JSON = at.map { weekly![$0] } ?? ["id": "tt-\(count)"]
        if method == "DELETE" { if let at { weekly!.remove(at: at) }; return (Data(), 204) }
        guard method == "POST" || at != nil else { return try no(404, "not_found") }
        for (k, v) in body { c[k] = if let v = v as? String { v } else if let v = v as? Int { v } else { NSNull() } }
        if let at { weekly![at] = c } else { weekly!.append(c) }
        return try say(c, at == nil ? 201 : 200)
    }
    private func drop(_ all: inout [JSON], _ id: String) throws -> (Data, Int) {
        guard let i = all.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
        trash[id] = all.remove(at: i); return (Data(), 204)
    }
}
