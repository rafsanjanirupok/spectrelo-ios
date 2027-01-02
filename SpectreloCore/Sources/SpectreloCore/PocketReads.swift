import Foundation

// The answers the server would give, made from the copy on the phone. The orders and the rules are the website's.

extension Pocket {
    private func all(_ type: String) -> [[String: Any]] { (rows[type] ?? [:]).values.map(\.data) }
    private static func isActive(_ r: [String: Any]) -> Bool { !(r["archived_at"] is String) }
    private static func text(_ r: [String: Any], _ k: String) -> String { r[k] as? String ?? "" }
    private func ref(course id: Any?) -> Any { guard let id = id as? String, let c = rows["courses"]?[id]?.data else { return NSNull() }; return ["id": id, "name": c["name"] ?? "", "colour": c["colour"] ?? NSNull()] as [String: Any] }
    private func ref(topic id: Any?) -> Any { guard let id = id as? String, let t = rows["topics"]?[id]?.data else { return NSNull() }; return ["id": id, "name": t["name"] ?? "", "chapter_key": t["chapter_key"] ?? NSNull()] as [String: Any] }

    func present(_ type: String, _ row: [String: Any]) -> [String: Any] {
        var r = row; r["course"] = ref(course: row["course_id"]); r["topic"] = ref(topic: row["topic_id"])
        if type == "doubts" { r["questions"] = (row["question_ids"] as? [String] ?? []).compactMap { id in rows["questions"]?[id].map { ["id": id, "type": $0.data["type"] ?? ""] as [String: Any] } } }
        return r
    }

    /// nil: this cannot be answered truthfully without the server.
    func read(_ w: Way) -> Any? {
        let type = w.path[0]
        var q = w.query.filter { !$0.value.isEmpty }
        func take(_ k: String) -> String? { q.removeValue(forKey: k) }
        if w.path.count == 2 {
            guard q.isEmpty, let r = rows[type]?[w.path[1]]?.data else { return nil }
            return type == "courses" ? course(r) : present(type, r)
        }
        if type == "courses", w.path.count == 3, w.path[2] == "topics" {
            // A unit is a heading: only the subject's own list asks for it.
            let units = take("include_units") == "1", away = take("include_archived") == "1"
            guard q.isEmpty, rows["courses"]?[w.path[1]] != nil else { return nil }
            return topics(of: w.path[1]).filter { (away || Self.isActive($0)) && (units || $0["is_unit"] as? Bool != true) }
        }
        guard w.path.count == 1 else { return nil }
        let withAway = take("include_archived") == "1", course = take("course_id"), topic = take("topic_id"), words = take("q")?.trimmingCharacters(in: .whitespaces).lowercased()
        var l = all(type).filter { r in (withAway || Self.isActive(r)) && (course == nil || r["course_id"] as? String == course) && (topic == nil || r["topic_id"] as? String == topic) }
        func holds(_ keys: String...) { if let words, !words.isEmpty { l = l.filter { r in keys.contains { Self.text(r, $0).lowercased().contains(words) } } } }
        func order(_ by: ([String: Any]) -> [String], isDown: Bool = false) { l.sort { a, b in let x = by(a), y = by(b); return isDown ? y.lexicographicallyPrecedes(x) : x.lexicographicallyPrecedes(y) } }
        func rank(_ list: [String], _ v: String) -> String { String(list.firstIndex(of: v) ?? list.count) }
        switch type {
        case "courses": l = l.map { self.counted($0) }; l.sort { ($0["position"] as? Int ?? 0, Self.text($0, "name")) < ($1["position"] as? Int ?? 0, Self.text($1, "name")) }; return q.isEmpty ? l : nil
        case "terms": return q.isEmpty ? terms(l) : nil
        case "notes": holds("title", "body"); order({ [Self.text($0, "updated_at")] }, isDown: true)
        case "doubts":
            holds("question_text")
            if let s = take("status"), s != "all" { l = l.filter { (Self.text($0, "status") == "resolved") == (s == "resolved") } }
            order({ [Self.text($0, "updated_at")] }, isDown: true)
            l = l.enumerated().sorted { a, b in let x = rank(["reopened", "open", "resolved"], Self.text(a.element, "status")) + rank(["high", "medium", "low"], Self.text(a.element, "priority")), y = rank(["reopened", "open", "resolved"], Self.text(b.element, "status")) + rank(["high", "medium", "low"], Self.text(b.element, "priority")); return (x, a.offset) < (y, b.offset) }.map(\.element)
        case "questions":
            let s = take("status") ?? "active"; if s != "all" { l = l.filter { Self.text($0, "status") == s } }
            holds("stem"); order({ [Self.text($0, "created_at")] }, isDown: true)
        case "tasks":
            let from = take("from"), to = take("to"), s = take("status")
            l = l.filter { r in guard let d = r["due_date"] as? String else { return true }; let day = String(d.prefix(10)); return (from ?? "") <= day && day <= (to ?? "9999") }
            if s == "open" { l = l.filter { !($0["done_at"] is String) } }
            // Open tasks of a subject that was put away step back; they stay on the past day they were meant for.
            l = l.filter { r in r["done_at"] is String || (from != nil && (r["due_date"] as? String).map { $0.prefix(10) < day } == true) || !isLeftBehind(r) }
            order { r in [r["done_at"] is String ? "1" : "0", r["due_date"] is String ? "0" : "1", Self.text(r, "due_date"), Self.text(r, "due_time"), rank(["high", "medium", "low"], Self.text(r, "priority"))] }
        case "assessments":
            let from = take("from"), to = take("to"); l = l.filter { r in let d = String(Self.text(r, "date").prefix(10)); return (from ?? "") <= d && d <= (to ?? "9999") }
            if from != nil { l = l.filter { r in !(r["grade_value"] is NSNull || r["grade_value"] == nil) || Self.text(r, "date").prefix(10) < day || !isLeftBehind(r) } }
            order { [Self.text($0, "date"), Self.text($0, "time")] }
        case "sources": holds("title"); order({ [Self.text($0, "updated_at")] }, isDown: true)
        case "glossary": holds("term"); order { [Self.text($0, "term").lowercased()] }
        case "resources": order({ [Self.text($0, "created_at")] }, isDown: true)
        case "references": if course != nil { return nil }; order({ [Self.text($0, "created_at")] }, isDown: true) // a subject's references are those linked to it
        case "objectives": l.sort { ($0["position"] as? Int ?? 0) < ($1["position"] as? Int ?? 0) }
        default: return nil
        }
        return q.isEmpty ? l.map { present(type, $0) } : nil
    }
    /// It belongs to a subject that was put away, by hand or with its semester.
    private func isLeftBehind(_ r: [String: Any]) -> Bool { (r["course_id"] as? String).flatMap { rows["courses"]?[$0]?.data }.map { !Self.isActive($0) } ?? false }
    private var day: String { let p = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: now); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }
    /// In the server's order and by its rule for the current one: open, chosen last, and not one whose subjects were all put away since.
    private func terms(_ l: [[String: Any]]) -> [[String: Any]] {
        let courses = all("courses")
        func isUsed(_ t: [String: Any]) -> Bool {
            let own = courses.filter { $0["term_id"] as? String == t["id"] as? String }
            if own.contains(where: Self.isActive) { return true }
            return !own.contains { c in guard let chosen = serverDate(Self.text(t, "current_at")) else { return true }; return serverDate(Self.text(c, "archived_at")).map { $0 > chosen } ?? true }
        }
        let keys = ["archived_at", "current_at", "created_at"]
        let sorted = l.sorted { a, b in
            if Self.isActive(a) != Self.isActive(b) { return Self.isActive(a) }
            for k in keys where Self.text(a, k) != Self.text(b, k) { return Self.text(a, k) > Self.text(b, k) }
            return false
        }
        let now = sorted.firstIndex { Self.isActive($0) && isUsed($0) }
        var out = sorted.enumerated().map { i, t in var t = t; t["is_current"] = i == now; return t }
        if let now, now > 0 { out.insert(out.remove(at: now), at: 0) }
        return out
    }
    private func topics(of course: String) -> [[String: Any]] { all("topics").filter { $0["course_id"] as? String == course }.sorted { ($0["position"] as? Int ?? 0, Self.text($0, "id")) < ($1["position"] as? Int ?? 0, Self.text($1, "id")) } }
    private func counted(_ c: [String: Any]) -> [String: Any] {
        let id = c["id"] as? String
        func count(_ t: String, _ keep: ([String: Any]) -> Bool = { _ in true }) -> Int { all(t).count { $0["course_id"] as? String == id && Self.isActive($0) && keep($0) } }
        var r = c
        r["topics_count"] = count("topics") { $0["is_unit"] as? Bool != true }; r["notes_count"] = count("notes"); r["questions_count"] = count("questions") { Self.text($0, "status") == "active" }; r["open_doubts_count"] = count("doubts") { Self.text($0, "status") != "resolved" }
        return r
    }
    private func course(_ c: [String: Any]) -> [String: Any] {
        var r = counted(c); r["topics"] = topics(of: Self.text(c, "id")).filter { $0["is_unit"] as? Bool != true }; r["term"] = (c["term_id"] as? String).flatMap { rows["terms"]?[$0]?.data } ?? NSNull(); return r
    }

    // MARK: Practising

    /// Answers are marked here only to show what was right: each is sent with its own id, and the server's mark is the one that counts.
    func practice(_ w: Way) -> (Data, Int)? {
        switch (w.method, w.path.count) {
        case ("GET", 2) where w.path[1] == "available":
            var b: [String: Any] = [:]
            for (k, v) in w.query { if let cut = k.firstIndex(of: "[") { let n = String(k[..<cut]); b[n] = (b[n] as? [Any] ?? []) + [n == "difficulty" ? (Int(v) ?? 0) as Any : v as Any] } else { b[k] = v } }
            return pool(b).flatMap { Self.said(["count": $0.count]) }
        case ("GET", 1): // the last ones, with what was done without internet
            var l: [[String: Any]] = []
            for s in sessions.values.sorted(by: { Self.text($0, "started_at") > Self.text($1, "started_at") }) {
                let q = s["questions"] as? [[String: Any]] ?? []
                var row = s.filter { ["id", "mode", "started_at", "finished_at"].contains($0.key) }
                row["course"] = ref(course: s["course_id"]); row["question_ids"] = q.compactMap { $0["id"] as? String }; row["attempts_count"] = q.count { $0["attempt"] is [String: Any] }
                l.append(row)
            }
            return l.isEmpty ? nil : Self.said(l)
        case ("GET", 2): return sessions[w.path[1]].flatMap { Self.said($0) }
        case ("POST", 1) where w.path[0] == "practice-sessions": return begin(w.body)
        case ("POST", 1): return (w.body["attempts"] as? [[String: Any]]).flatMap(answered)
        case ("POST", 3) where w.path[2] == "finish":
            guard var s = sessions[w.path[1]] else { return nil }
            let at = now.formatted(.iso8601); s["finished_at"] = at; sessions[w.path[1]] = s; saveSessions()
            send(session: w.path[1]) { $0["finished_at"] = at }; return Self.said([:] as [String: Any])
        case ("POST", 3) where w.path[2] == "discard":
            guard sessions[w.path[1]]?["is_local"] != nil else { return nil }
            drop(session: w.path[1]); return Self.said([:] as [String: Any])
        case ("POST", 4) where w.path[2] == "reveal":
            guard let s = sessions[w.path[1]], let q = rows["questions"]?[w.path[3]]?.data else { return nil }
            if Self.isMarked(q) { sessions[w.path[1]] = Self.change(s, w.path[3]) { $0["revealed"] = true }; saveSessions(); send(session: w.path[1]) { b in b["revealed"] = Array(Set((b["revealed"] as? [String] ?? []) + [w.path[3]])) } }
            return Self.said(q)
        default: return nil
        }
    }
    private func send(session id: String, _ change: (inout [String: Any]) -> Void) {
        var b = parcel(.session, id) ?? ["id": id]; change(&b); if let d = Self.bytes(b) { keep(Parcel(kind: .session, key: id, body: d)) }
    }
    private static func change(_ s: [String: Any], _ question: String, _ how: (inout [String: Any]) -> Void) -> [String: Any] {
        var s = s; s["questions"] = (s["questions"] as? [[String: Any]] ?? []).map { q in guard q["id"] as? String == question else { return q }; var q = q; how(&q); return q }; return s
    }
    /// The questions a session may take. "Not answered yet" and "missed" need the server's memory: without it they mean all.
    private func pool(_ b: [String: Any]) -> [[String: Any]]? {
        func tidy(_ s: String) -> String { s.replacing(#/[\s,]+/#) { _ in " " }.trimmingCharacters(in: .whitespaces).lowercased() }
        func isOn(_ v: Any?) -> Bool { v as? Bool == true || v as? String == "1" }
        let known: Set<String> = ["count", "focus", "course_id", "topic_ids", "types", "tags", "difficulty", "past_paper", "past_year", "flagged", "question_ids", "shuffle_options"]
        guard Set(b.keys).isSubset(of: known) else { return nil }
        let course = b["course_id"] as? String, topics = b["topic_ids"] as? [String] ?? [], types = b["types"] as? [String] ?? [], tags = Set((b["tags"] as? [String] ?? []).map(tidy)), hard = b["difficulty"] as? [Int] ?? [], only = b["question_ids"] as? [String] ?? [], year = b["past_year"] as? Int ?? (b["past_year"] as? String).flatMap(Int.init)
        return all("questions").filter { q in
            guard Self.text(q, "status") == "active", Self.isActive(q), let c = q["course_id"] as? String, let mine = rows["courses"]?[c]?.data, Self.isActive(mine) else { return false }
            if let course, c != course { return false }
            if !topics.isEmpty, !topics.contains(Self.text(q, "topic_id")) { return false }
            if !types.isEmpty, !types.contains(Self.text(q, "type")) { return false }
            if !only.isEmpty, !only.contains(Self.text(q, "id")) { return false }
            if !tags.isEmpty, tags.isDisjoint(with: (q["tags"] as? [String] ?? []).map(tidy)) { return false }
            if !hard.isEmpty, !hard.contains(q["difficulty"] as? Int ?? 0) { return false }
            if isOn(b["flagged"]), !(q["flagged_at"] is String) { return false }
            let papers = q["past_papers"] as? [[String: Any]] ?? []
            if let year { return papers.contains { $0["year"] as? Int == year } }
            return !isOn(b["past_paper"]) || !papers.isEmpty
        }
    }
    private func begin(_ b: [String: Any]) -> (Data, Int)? {
        guard let all = pool(b), !all.isEmpty else { return nil }
        let picked = Array(all.shuffled().prefix(max(1, min(50, b["count"] as? Int ?? 10)))), id = UUID().uuidString.lowercased(), at = now.formatted(.iso8601)
        let s: [String: Any] = ["id": id, "mode": "practice", "course_id": b["course_id"] ?? NSNull(), "started_at": at, "finished_at": NSNull(), "is_local": true, "questions": picked.map(Self.withoutKey)]
        sessions[id] = s; saveSessions()
        send(session: id) { p in p["course_id"] = b["course_id"] ?? NSNull(); p["topic_ids"] = b["topic_ids"] ?? [String](); p["types"] = b["types"] ?? [String](); p["focus"] = b["focus"] ?? "all"; p["question_ids"] = picked.compactMap { $0["id"] as? String }; p["revealed"] = [String](); p["started_at"] = at }
        return Self.said(s, 201)
    }
    private func answered(_ all: [[String: Any]]) -> (Data, Int)? {
        var out: [[String: Any]] = []
        for a in all {
            guard let id = a["id"] as? String, let qid = a["question_id"] as? String, let sid = a["practice_session_id"] as? String, let q = rows["questions"]?[qid]?.data, let r = a["response"] as? [String: Any], let s = sessions[sid] else { return nil }
            let shown = (s["questions"] as? [[String: Any]] ?? []).first { $0["id"] as? String == qid }, isMarked = Self.isMarked(q)
            let before = sessions.values.contains { ($0["questions"] as? [[String: Any]] ?? []).contains { $0["id"] as? String == qid && $0["attempt"] is [String: Any] } }
            let attempt: [String: Any] = ["id": id, "question_id": qid, "kind": before ? "repeat" : "fresh", "grading": isMarked ? "objective" : "self", "result": Self.mark(q, r), "response": r, "revealed_before_answer": isMarked && shown?["revealed"] as? Bool == true, "answered_at": a["answered_at"] ?? NSNull()]
            sessions[sid] = Self.change(s, qid) { x in x["attempt"] = attempt; for k in Self.key + ["calculation", "media", "parts"] { if let v = q[k] { x[k] = v } } }
            if let d = Self.bytes(a) { keep(Parcel(kind: .attempt, key: id, body: d)) }
            out.append(["id": id, "status": "applied", "attempt": attempt, "feedback": q])
        }
        saveSessions()
        return Self.bytes(["results": out]).map { ($0, 200) }
    }

    private static let key = ["correct_option_ids", "model_answer", "explanation", "mnemonic"]
    static func isMarked(_ q: [String: Any]) -> Bool { let t = text(q, "type"); return ["single_best", "multiple_correct", "true_false", "calculation", "multiple_tf"].contains(t) || t == "image_comparison" && q["variant"] as? String == "which" }
    /// The student gets the question without its answer, as from the server.
    static func withoutKey(_ q: [String: Any]) -> [String: Any] {
        var r = q; for k in key { r[k] = nil }
        let type = text(q, "type")
        if type == "cloze" {
            r["stem"] = text(q, "stem").replacing(#/\{\{c([0-9]{1,3})::([\s\S]*?)\}\}/#) { m -> String in
                let hint = m.output.2.firstRange(of: "::").map { m.output.2[$0.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                return "{{c\(m.output.1)::" + (hint.isEmpty ? "" : "::" + hint) + "}}"
            }
        }
        if var m = q["media"] as? [String: Any] {
            if m["kind"] as? String == "occlusion" { m["boxes"] = (m["boxes"] as? [[String: Any]] ?? []).map { var b = $0; b["label"] = nil; return b } }
            else if q["variant"] as? String == "which" { m["images"] = (m["images"] as? [[String: Any]] ?? []).map { var i = $0; i["label"] = NSNull(); return i } }
            r["media"] = m
        }
        if let p = q["parts"] as? [[String: Any]] { r["parts"] = p.map { $0.filter { ["id", "prompt", "marks"].contains($0.key) } } }
        if var c = q["calculation"] as? [String: Any] { c["answer"] = nil; r["calculation"] = c }
        let isSet = (q["case_set"] as? [String: Any])?["kind"] as? String == "emq"
        if !["true_false", "image_comparison", "multiple_tf"].contains(type), !isSet, let o = q["options"] as? [Any] { r["options"] = o.shuffled() }
        r["attempt"] = NSNull(); r["revealed"] = false
        return r
    }
    /// The same marking as the server's.
    static func mark(_ q: [String: Any], _ r: [String: Any]) -> String {
        guard isMarked(q) else { let v = r["rating"] as? String ?? ""; return ["hard", "good", "easy"].contains(v) ? v : "again" }
        let given = r["selected"] as? [String] ?? [], right = Set(q["correct_option_ids"] as? [String] ?? [])
        switch text(q, "type") {
        case "calculation":
            guard let c = q["calculation"] as? [String: Any], let answer = c["answer"] as? Double, let raw = given.first else { return "incorrect" }
            let unit = c["unit"] as? String, spare = max(0, c["tolerance"] as? Double ?? 0), room = c["tolerance_type"] as? String == "percent" ? abs(answer) * spare / 100 : spare
            var all = [OwnNumber.read(raw, unit: unit)].compactMap(\.self)
            if OwnNumber.isUnclear(raw, unit: unit), let first = all.first { all.append((first * 1000).rounded()) } // "1,500" may be meant as fifteen hundred
            return all.contains { abs($0 - answer) <= room + 1e-9 * max(1, abs(answer)) } ? "correct" : "incorrect"
        case "multiple_tf":
            let ids = (q["options"] as? [[String: Any]] ?? []).compactMap { $0["id"] as? String }; var ok = 0, no = 0
            for id in ids { if given.contains(id + ":t") { if right.contains(id) { ok += 1 } else { no += 1 } } else if given.contains(id + ":f") { if right.contains(id) { no += 1 } else { ok += 1 } } }
            return !ids.isEmpty && ok == ids.count ? "correct" : ok > no ? "partial" : "incorrect"
        default:
            let picked = Set(given), wrong = picked.subtracting(right), hits = picked.intersection(right)
            if wrong.isEmpty, !picked.isEmpty, hits.count == right.count { return "correct" }
            return text(q, "type") == "multiple_correct" && wrong.isEmpty && !hits.isEmpty ? "partial" : "incorrect"
        }
    }
}
