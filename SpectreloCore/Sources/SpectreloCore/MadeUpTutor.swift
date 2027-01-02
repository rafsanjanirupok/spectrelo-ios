import Foundation

/// The live classes and exams of the made-up course one teaches, answered as the server does. No real question.
extension MadeUpClasses {
    typealias Rows = [String: any Sendable]

    func teachMore(_ c: inout MadeUpOwnClass) {
        c.live = [lesson("lv1", w("Questions about waves", "তরঙ্গ নিয়ে প্রশ্ন", "أسئلة عن الموجات"), in: 26, room: true), lesson("lv2", w("One more example", "আরও একটি উদাহরণ", "مثال آخر"), in: -50, room: false)]
        let options: [Rows] = [["id": "a", "text": w("The distance between two crests", "দুটি চূড়ার দূরত্ব", "المسافة بين قمتين")], ["id": "b", "text": w("The height of a crest", "একটি চূড়ার উচ্চতা", "ارتفاع القمة")]]
        let first: Rows = ["key": "k1", "type": "single_best", "stem": w("What is the length of a wave?", "তরঙ্গের দৈর্ঘ্য কী?", "ما طول الموجة؟"), "options": options, "marks": 1.0, "correct_option_ids": ["a"], "from": "mine1"]
        let second: Rows = ["key": "k2", "type": "short_answer", "stem": w("Why does a rope come back to its place after a wave?", "তরঙ্গ চলে গেলে দড়ি কেন আগের জায়গায় ফেরে?", "لماذا يعود الحبل إلى مكانه بعد مرور الموجة؟"), "options": [] as [Rows], "marks": 4.0,
                            "model_answer": w("The wave carries energy, not the rope itself.", "তরঙ্গ শক্তি বয়ে নেয়, দড়িকে নয়।", "تنقل الموجة الطاقة لا الحبل نفسه."), "from": "mine2"]
        c.exams = [exam("te1", w("Waves, first test", "তরঙ্গ, প্রথম পরীক্ষা", "الموجات، الاختبار الأول"), [first, second], out: true), exam("te2", w("Length and speed", "দৈর্ঘ্য ও গতি", "الطول والسرعة"), [first], out: false)]
        let answers: Rows = ["k1": ["selected": ["a"]] as Rows, "k2": ["text": w("Because only the energy moves on.", "কারণ শুধু শক্তি এগিয়ে যায়।", "لأن الطاقة وحدها تنتقل.")] as Rows]
        c.papers["te1"] = [paper("tp1", "p3", answers, score: 1, isMarked: false), paper("tp2", "p4", ["k1": ["selected": ["b"]] as Rows], score: 0, isMarked: true)]
    }
    private func lesson(_ id: String, _ title: String, in hours: Double, room: Bool) -> Rows {
        ["id": id, "title": title, "note": NSNull(), "starts_at": ago(-hours), "ends_at": ago(-hours - 1), "duration_minutes": 60, "provider": room ? "room" : "link", "meeting_url": room ? NSNull() : "https://meet.example.org/waves", "recording": NSNull(), "recording_draft": NSNull(), "cancelled_at": NSNull()]
    }
    private func exam(_ id: String, _ title: String, _ questions: [Rows], out: Bool) -> Rows {
        ["id": id, "title": title, "instructions": NSNull(), "opens_at": NSNull(), "closes_at": NSNull(), "time_limit_minutes": 20, "photo_minutes": 0, "max_attempts": 1, "leaderboard": false, "questions": questions, "published_at": or(out ? ago(30) : nil), "withdrawn_at": NSNull()]
    }
    private func paper(_ id: String, _ who: String, _ answers: Rows, score: Double, isMarked: Bool) -> Rows {
        let marks: Rows = ["k1": ["result": score > 0 ? "correct" : "incorrect", "score": score] as Rows, "k2": ["result": NSNull(), "score": or(isMarked ? 0.0 : nil)] as Rows]
        return ["id": id, "number": 1, "status": isMarked ? "marked" : "submitted", "student": name(who), "former_member": false, "best": true, "submitted_at": ago(4), "auto_submitted": false, "answers": answers, "marks": marks, "comments": [:] as Rows, "photos": [:] as Rows]
    }

    // MARK: Live classes

    private func shown(_ l: Rows) -> Rows {
        var row = l
        let starts = (l["starts_at"] as? String).flatMap(serverDate) ?? now(), minutes = l["duration_minutes"] as? Int ?? 60, ends = starts + Double(minutes) * 60, opens = starts - 600, t = now()
        row["ends_at"] = ends.ISO8601Format(); row["join_opens_at"] = opens.ISO8601Format()
        row["status"] = !(l["cancelled_at"] is NSNull) ? "cancelled" : t >= ends ? "ended" : t >= starts ? "live" : t >= opens ? "open" : "scheduled"
        row["meeting_host"] = or((l["meeting_url"] as? String).flatMap(URL.init(string:))?.host())
        return row
    }
    func live(_ c: inout MadeUpOwnClass, _ method: String, _ id: String, _ what: String, _ body: [String: Any]) throws -> (Data, Int) {
        if method == "GET" { return try say(c.live.map { shown($0) }) }
        if id.isEmpty { count += 1; c.live.append(["id": "lv-\(count)", "note": NSNull(), "provider": "room", "meeting_url": NSNull(), "recording": NSNull(), "recording_draft": NSNull(), "cancelled_at": NSNull()]) }
        guard let i = id.isEmpty ? c.live.indices.last : c.live.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
        switch what {
        case "join":
            return try say(["kind": "link", "url": or(c.live[i]["meeting_url"]), "host": NSNull()] as Rows)
        case "cancel": c.live[i]["cancelled_at"] = ago(0)
        case "recording":
            guard shown(c.live[i])["status"] as? String == "ended" else { return try no(409, "not_ended") }
            let l = c.lessons.first { $0["id"] as? String == body["lesson_id"] as? String }, film: Rows? = l.map { ["lesson_id": $0["id"]!, "title": $0["title"]!] }, isOut = !((l?["published_at"] ?? NSNull()) is NSNull)
            c.live[i]["recording"] = or(isOut ? film : nil); c.live[i]["recording_draft"] = or(isOut ? nil : film)
        default:
            for k in ["title", "note", "starts_at", "provider", "meeting_url"] where body.keys.contains(k) { c.live[i][k] = or(body[k] as? String) }
            if let n = body["duration_minutes"] as? Int { c.live[i]["duration_minutes"] = n }
            if body["provider"] as? String == "room" { c.live[i]["meeting_url"] = NSNull() }
        }
        return try say(shown(c.live[i]), id.isEmpty ? 201 : 200)
    }

    // MARK: Exams

    private func shown(_ e: Rows, _ papers: [Rows], full: Bool) -> Rows {
        var row = e
        let questions = e["questions"] as? [Rows] ?? [], isOut = !((e["published_at"] ?? NSNull()) is NSNull), isOver = !((e["withdrawn_at"] ?? NSNull()) is NSNull)
        let opens = (e["opens_at"] as? String).flatMap(serverDate), closes = (e["closes_at"] as? String).flatMap(serverDate), t = now()
        let status = !isOut ? "draft" : isOver ? "withdrawn" : opens.map { $0 > t } == true ? "scheduled" : closes.map { $0 <= t } == true ? "closed" : "open"
        row["space_id"] = "t1"; row["status"] = status; row["open"] = status == "open"; row["key_visible"] = isOver || status == "closed"
        row["has_written"] = questions.contains { $0["type"] as? String == "short_answer" }; row["question_count"] = questions.count; row["max_marks"] = questions.reduce(0.0) { $0 + ($1["marks"] as? Double ?? 0) }
        row["attempts_used"] = 0; row["attempts_left"] = 1; row["my_attempts"] = [] as [Rows]
        row["sat"] = !papers.isEmpty
        let counts: Rows = ["attempts": papers.count, "students": papers.count, "running": 0, "to_mark": papers.count { $0["status"] as? String == "submitted" }]; row["counts"] = counts
        if !full { row["questions"] = nil }
        return row
    }
    private func shown(_ p: Rows, of e: Rows, full: Bool) -> Rows {
        var row = p
        let questions = e["questions"] as? [Rows] ?? []
        let given: [Double] = (p["marks"] as? Rows ?? [:]).values.compactMap { ($0 as? Rows)?["score"] as? Double }
        row["score"] = given.reduce(0, +); row["max_marks"] = questions.reduce(0.0) { $0 + ($1["marks"] as? Double ?? 0) }
        row["provisional"] = p["status"] as? String == "submitted"
        if full { row["questions"] = questions; row["key_visible"] = true } else { for k in ["answers", "marks", "comments", "photos"] { row[k] = nil } }
        return row
    }
    func exams(_ c: inout MadeUpOwnClass, _ method: String, _ id: String, _ what: String, _ which: String, _ body: [String: Any]) throws -> (Data, Int) {
        if method == "GET", id.isEmpty { return try say(c.exams.map { shown($0, c.papers[$0["id"] as? String ?? ""] ?? [], full: false) }) }
        if id.isEmpty { count += 1; var e = exam("te-\(count)", body["title"] as? String ?? "", [], out: false); e["time_limit_minutes"] = NSNull(); c.exams.insert(e, at: 0) }
        guard let i = id.isEmpty ? 0 : c.exams.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
        let papers = c.papers[id] ?? []
        switch (method, what) {
        case ("GET", "results"):
            if which.isEmpty { return try say(papers.map { shown($0, of: c.exams[i], full: false) }, meta: ["max_marks": 5, "to_mark": papers.count { $0["status"] as? String == "submitted" }]) }
            guard let p = papers.first(where: { $0["id"] as? String == which }) else { return try no(404, "not_found") }
            return try say(shown(p, of: c.exams[i], full: true))
        case ("POST", "results"):
            guard let n = papers.firstIndex(where: { $0["id"] as? String == which }) else { return try no(404, "not_found") }
            var p = papers[n], marks = p["marks"] as? Rows ?? [:], comments = p["comments"] as? Rows ?? [:]
            for (k, v) in body["marks"] as? [String: [String: Any]] ?? [:] {
                if v.keys.contains("score") { let m: Rows = ["result": NSNull(), "score": or(v["score"] as? Double)]; marks[k] = m }
                if v.keys.contains("comment") { comments[k] = v["comment"] as? String }
            }
            p["marks"] = marks; p["comments"] = comments
            p["status"] = marks.values.contains { (($0 as? Rows)?["score"] ?? NSNull()) is NSNull } ? "submitted" : "marked"
            c.papers[id]![n] = p; return try say(shown(p, of: c.exams[i], full: true))
        case ("DELETE", _):
            guard papers.isEmpty else { return try no(409, "exam_has_attempts") }
            c.exams.remove(at: i); return (Data(), 204)
        case ("POST", "publish"):
            guard (c.exams[i]["questions"] as? [Rows] ?? []).isEmpty == false else { return try no(422, "no_questions") }
            c.exams[i]["published_at"] = ago(0)
        case ("POST", "withdraw"): c.exams[i]["withdrawn_at"] = ago(0)
        case ("POST", "questions"):
            var all = c.exams[i]["questions"] as? [Rows] ?? []
            for q in body["question_ids"] as? [String] ?? [] {
                count += 1
                let row: Rows = ["key": "k-\(count)", "type": "true_false", "stem": w("A sound needs something to travel through.", "শব্দের চলতে একটি মাধ্যম লাগে।", "يحتاج الصوت إلى وسط ينتقل فيه."), "options": [["id": "true", "text": "True"], ["id": "false", "text": "False"]] as [Rows], "marks": 1.0, "correct_option_ids": ["true"], "from": q]
                all.append(row)
            }
            c.exams[i]["questions"] = all
        case ("PATCH", _):
            for k in ["title", "instructions", "opens_at", "closes_at"] where body.keys.contains(k) { c.exams[i][k] = or(body[k] as? String) }
            for k in ["time_limit_minutes", "photo_minutes", "max_attempts"] where body.keys.contains(k) { c.exams[i][k] = or(body[k] as? Int) }
            if let on = body["leaderboard"] as? Bool { c.exams[i]["leaderboard"] = on }
            if let rows = body["questions"] as? [[String: Any]] {
                let old = c.exams[i]["questions"] as? [Rows] ?? []
                c.exams[i]["questions"] = rows.compactMap { r -> Rows? in guard var q = old.first(where: { $0["key"] as? String == r["key"] as? String }) else { return nil }; q["marks"] = r["marks"] as? Double ?? 1.0; return q }
            }
        default: break
        }
        return try say(shown(c.exams[i], papers, full: true), id.isEmpty ? 201 : 200)
    }
}
