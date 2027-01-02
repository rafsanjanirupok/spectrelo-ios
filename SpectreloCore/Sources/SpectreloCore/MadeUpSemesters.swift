import Foundation

/// What the made-up server knows about semesters, the whole of the marks, and the student's level.
struct MadeUpMarks {
    /// year: school or college; semester: university.
    var flow = "semester"
    var target: Double? = 4.5
    var degree: Double? = 160
    var letters: [[String: any Sendable]] = []
    var keptOut = 0
    var enrollment: [String: any Sendable] = [:]
}

extension MadeUpLearning {
    /// Subjects that were put away before such ones counted: the one question is asked. For tests and pictures.
    public func leaveOut(_ n: Int) { marks.keptOut = n; for i in (tables["courses"] ?? []).indices where tables["courses"]![i]["archived_at"] is String { tables["courses"]![i]["gpa_excluded"] = n > 0 } }

    func studies(_ method: String, _ body: [String: Any]) throws -> (Data, Int) {
        if method == "PUT" { for (k, v) in body { marks.enrollment[k] = v as? String ?? (v as? Int).map { $0 as any Sendable } ?? NSNull() }; if let t = body["study_type"] as? String { marks.flow = ["school", "college"].contains(t) ? "year" : ["university", "other"].contains(t) ? "semester" : "plain" } }
        let isYear = marks.flow == "year"
        var e: JSON = ["study_type": isYear ? "school" : "university", "country_code": "BD", "programme": isYear ? NSNull() : w("Physics", "পদার্থবিজ্ঞান", "الفيزياء") as any Sendable, "year": isYear ? 9 : 2, "term_label": NSNull(), "institution": NSNull(), "custom_institution_name": NSNull(), "field": NSNull(), "study_field": isYear ? NSNull() : "engineering" as any Sendable]
        e.merge(marks.enrollment) { $1 }
        if e["field"] is String { e["study_field"] = e["field"] }
        let type = e["study_type"] as? String ?? "other", front: [String]? = ["school": ["school"], "college": ["hsc"], "admission": ["admission"], "university": ["university"], "professional": ["professional"]][type]
        e["levels"] = ["front": front.map { $0 as any Sendable } ?? NSNull(), "behind": type == "college" || front == nil ? [String]() : ["hsc_planner", "free_bank"], "flow": marks.flow] as JSON
        let isMedical = type == "university" && e["study_field"] as? String == "medical"
        let first: (exams: [String], classes: [String], left: [String]) = isYear ? (["quiz", "homework", "exam", "board_exam"], ["period", "coaching", "self_study"], ["class_test", "homework", "term", "assignment", "other"])
            : isMedical ? (["exam", "viva", "practical"], ["lecture", "ward", "tutorial", "lab"], ["item", "card", "term", "prof", "ward"]) : (["exam", "quiz", "lab_report", "assignment"], ["lecture", "lab", "tutorial"], ["quiz", "midterm", "final", "lab"])
        e["study_profile"] = ["assessment_types": first.exams, "timetable_kinds": first.classes, "clearance_chips": first.left, "default_kind": first.classes[0], "terms": isMedical ? "block" as any Sendable : NSNull()] as JSON
        return try say(e)
    }

    /// Is something made for the HSC in front for this student?
    var isHscInFront: Bool { ["college", "admission", "self", "other"].contains(marks.enrollment["study_type"] as? String ?? (marks.flow == "year" ? "school" : "university")) }

    func term(_ r: JSON) -> JSON {
        var r = r
        for k in ["starts_on", "ends_on", "gpa", "credits", "archived_at", "current_at"] where r[k] == nil { r[k] = NSNull() }
        r["courses_count"] = (tables["courses"] ?? []).count { $0["term_id"] as? String == r["id"] as? String }
        r["is_current"] = r["id"] as? String == currentTerm; return r
    }
    /// The open one that was chosen last, unless all of its subjects were put away by hand since.
    private var currentTerm: String? {
        (tables["terms"] ?? []).filter { t in
            guard !(t["archived_at"] is String) else { return false }
            let own = (tables["courses"] ?? []).filter { $0["term_id"] as? String == t["id"] as? String }
            return own.isEmpty || own.contains { !($0["archived_at"] is String) }
        }.max { ($0["current_at"] as? String ?? "") < ($1["current_at"] as? String ?? "") }?["id"] as? String
    }
    private func stamp() -> String { made += 1; return now().formatted(.iso8601) + "-\(String(format: "%05d", made))" }

    /// nil: what the other tables do as well.
    func semesters(_ method: String, _ p: [String], _ q: [String: String], _ body: [String: Any]) throws -> (Data, Int)? {
        func at(_ id: String) -> Int? { tables["terms"]?.firstIndex { $0["id"] as? String == id } }
        func take(_ i: Int) {
            for k in ["name", "starts_on", "ends_on"] where body[k] != nil { tables["terms"]![i][k] = body[k] as? String ?? NSNull() }
            for k in ["gpa", "credits"] where body[k] != nil { tables["terms"]![i][k] = (body[k] as? NSNumber)?.doubleValue ?? NSNull() }
            if body["current"] as? Bool == true { tables["terms"]![i]["current_at"] = stamp() }
        }
        switch (method, p.count, p.last) {
        case ("GET", 1, _):
            let all = (tables["terms"] ?? []).filter { q["include_archived"] == "1" || !($0["archived_at"] is String) }.map(term)
            return try say(all.filter { $0["is_current"] as? Bool == true } + all.filter { $0["is_current"] as? Bool != true }.sorted { ($0["current_at"] as? String ?? "") > ($1["current_at"] as? String ?? "") })
        case ("POST", 1, _):
            let old = body["finished"] as? Bool == true; if old, body["gpa"] is NSNull || body["gpa"] == nil { return try no(422, "validation") }
            let id = "terms-\(made + 1)"; tables["terms", default: []].append(["id": id, "current_at": stamp(), "archived_at": old ? "2026-06-30T10:00:00Z" as any Sendable : NSNull()]); take(at(id)!)
            if body["take_loose"] as? Bool == true { for i in (tables["courses"] ?? []).indices where !(tables["courses"]![i]["term_id"] is String) && !(tables["courses"]![i]["archived_at"] is String) { tables["courses"]![i]["term_id"] = id } }
            return try say(term(tables["terms"]![at(id)!]), 201)
        case ("PATCH", 2, _): guard let i = at(p[1]) else { return try no(404, "not_found") }; take(i); return try say(term(tables["terms"]![i]))
        case ("POST", 3, "finish"):
            guard let i = at(p[1]) else { return try no(404, "not_found") }
            if let s = body["scale"] as? Int, s != scale { return try no(422, "scale_changed") }
            for c in body["courses"] as? [[String: Any]] ?? [] { if let n = tables["courses"]?.firstIndex(where: { $0["id"] as? String == c["id"] as? String }) { for (k, v) in c where k != "id" { tables["courses"]![n][k] = k == "gpa_excluded" ? v as? Bool ?? false : (v as? NSNumber)?.doubleValue ?? NSNull() as any Sendable } } }
            take(i); let day = "2026-12-31T10:00:00Z"
            if !(tables["terms"]![i]["archived_at"] is String) {
                tables["terms"]![i]["archived_at"] = day
                for n in tables["courses"]!.indices where tables["courses"]![n]["term_id"] as? String == p[1] && !(tables["courses"]![n]["archived_at"] is String) { tables["courses"]![n]["archived_at"] = day }
            }
            return try say(term(tables["terms"]![i]))
        case ("POST", 3, "reopen"):
            guard let i = at(p[1]) else { return try no(404, "not_found") }
            tables["terms"]![i]["archived_at"] = NSNull(); tables["terms"]![i]["current_at"] = stamp()
            for n in (tables["courses"] ?? []).indices where tables["courses"]![n]["term_id"] as? String == p[1] { tables["courses"]![n]["archived_at"] = NSNull() }
            return try say(term(tables["terms"]![i]))
        default: return nil
        }
    }

    // MARK: Marks and GPA

    private func round(_ n: Double) -> Double { (n * 100).rounded() / 100 }
    func book() -> JSON {
        func null(_ v: Double?) -> any Sendable { v.map { $0 as any Sendable } ?? NSNull() }
        let courses = tables["courses"] ?? [], terms = tables["terms"] ?? []
        func marked(_ c: JSON, lab: Bool) -> JSON {
            let m = (tables["assessments"] ?? []).filter { a in a["course_id"] as? String == c["id"] as? String && a["grade_value"] is Double && a["weight"] is Double && (c["has_lab"] as? Bool != true || ["practical", "lab_report"].contains(a["type"] as? String ?? "") == lab) }
            let weight = m.reduce(0.0) { $0 + ($1["weight"] as! Double) }, points = m.reduce(0.0) { $0 + ($1["weight"] as! Double) * ($1["grade_value"] as! Double) / max(1, $1["grade_max"] as? Double ?? 1) }
            return ["count": m.count, "counted": m.count, "percent": null(weight > 0 ? points / weight * 100 : nil), "weight": null(weight > 0 ? weight : nil), "points": null(weight > 0 ? points : nil)]
        }
        func row(_ c: JSON) -> JSON {
            let t = terms.first { $0["id"] as? String == c["term_id"] as? String }, lab = c["has_lab"] as? Bool == true
            return ["id": c["id"]!, "name": c["name"]!, "colour": c["colour"] ?? NSNull(), "credits": c["credits"] ?? NSNull(), "final_grade": c["final_grade"] ?? NSNull(), "gpa_excluded": c["gpa_excluded"] as? Bool ?? false, "archived": c["archived_at"] is String,
                    "term": t.map { ["id": $0["id"]!, "name": $0["name"]!] as JSON as any Sendable } ?? NSNull(), "marked": marked(c, lab: false), "has_lab": lab, "lab_credits": c["lab_credits"] ?? NSNull(), "lab_grade": c["lab_grade"] ?? NSNull(), "lab_marked": lab ? marked(c, lab: true) as any Sendable : NSNull()]
        }
        func sum(_ cs: [JSON]) -> (credits: Double, points: Double) {
            cs.filter { $0["gpa_excluded"] as? Bool != true }.reduce((0, 0)) { s, c in
                var s = s
                for (a, b) in [("credits", "final_grade")] + (c["has_lab"] as? Bool == true ? [("lab_credits", "lab_grade")] : []) { if let n = c[a] as? Double, let g = c[b] as? Double { s.0 += n; s.1 += n * g } }
                return s
            }
        }
        let known = Set(terms.compactMap { $0["id"] as? String }), active = courses.filter { !($0["archived_at"] is String) }
        var rows: [JSON] = [], years: [JSON] = [], credits = 0.0, points = 0.0
        for t in terms.reversed() + [[:]] {
            let id = t["id"] as? String, own = courses.filter { c in id == nil ? (c["term_id"] as? String).map { !known.contains($0) } ?? true : c["term_id"] as? String == id }
            let typed = t["gpa"] as? Double, s = typed.flatMap { g in (t["credits"] as? Double).map { ($0, $0 * g) } } ?? sum(own)
            let grades = own.filter { $0["gpa_excluded"] as? Bool != true }.compactMap { $0["final_grade"] as? Double }
            if id == nil || t["archived_at"] is String, typed != nil || (!grades.isEmpty && id != nil) { years.append(["id": t["id"] ?? NSNull(), "name": t["name"] ?? NSNull(), "gpa": typed ?? round(grades.reduce(0, +) / Double(grades.count)), "subjects": typed == nil ? grades.count as any Sendable : NSNull()]) }
            guard s.0 > 0 else { continue }; credits += s.0; points += s.1
            rows.append(["id": t["id"] ?? NSNull(), "name": t["name"] ?? NSNull(), "gpa": round(s.1 / s.0), "credits": s.0, "points": s.1, "finished": t["archived_at"] is String, "typed": typed != nil])
        }
        let plain = active.filter { $0["gpa_excluded"] as? Bool != true }.compactMap { $0["final_grade"] as? Double }
        let isPlain = marks.flow == "year" && !courses.contains { $0["credits"] is Double }
        let bySubject: any Sendable = isPlain ? ["gpa": null(plain.isEmpty ? nil : round(plain.reduce(0, +) / Double(plain.count))), "subjects": plain.count, "years": years] as JSON : NSNull()
        return ["scale": scale, "gpa": null(credits > 0 ? round(points / credits) : nil), "credits": credits, "points": points, "terms": rows, "courses": active.map(row), "archived_courses": courses.filter { $0["archived_at"] is String }.map(row),
                "target": ["gpa": null(isPlain ? nil : marks.target), "degree_credits": null(isPlain ? nil : marks.degree)] as JSON, "letters": marks.letters, "by_subject": bySubject, "kept_out": marks.keptOut]
    }
    func grades(_ method: String, _ p: [String], _ body: [String: Any]) throws -> (Data, Int) {
        guard method == "PUT" else { return try say(book()) }
        func number(_ k: String) -> Double? { (body[k] as? NSNumber)?.doubleValue }
        if p.count == 2, ["target", "letters"].contains(p[1]), let s = body["scale"] as? Int, s != scale { return try no(422, "scale_changed") }
        switch p.count == 2 ? p[1] : "scale" {
        case "target": marks.target = number("target_gpa"); marks.degree = number("degree_credits")
        case "letters": marks.letters = (body["letters"] as? [[String: Any]] ?? []).map { ["letter": $0["letter"] as? String ?? "", "points": ($0["points"] as? NSNumber)?.doubleValue ?? 0] }
        case "archived": let yes = body["count"] as? Bool == true; if yes { leaveOut(0) }; marks.keptOut = 0
        default:
            let new = body["scale"] as? Int ?? scale
            func isAbove(_ v: Any?) -> Bool { (v as? Double ?? 0) > Double(new) }
            let above = (tables["courses"] ?? []).count { isAbove($0["final_grade"]) } + (tables["terms"] ?? []).count { isAbove($0["gpa"]) } + (isAbove(marks.target) ? 1 : 0) + marks.letters.count { isAbove($0["points"]) }
            if above > body["clear"] as? Int ?? 0 { return (try JSONSerialization.data(withJSONObject: ["code": "confirm_required", "clears": above, "detail": w("Final grades above the new scale, which would be cleared: \(above)", "নতুন স্কেলের চেয়ে বেশি গ্রেড, যা মুছে যাবে: \(above)", "درجات أعلى من المقياس الجديد وستُمسح: \(above)")] as JSON), 422) }
            scale = new
            tables["courses"] = tables["courses"]?.map { c in var c = c; if isAbove(c["final_grade"]) { c["final_grade"] = NSNull() }; return c }
            tables["terms"] = tables["terms"]?.map { c in var c = c; if isAbove(c["gpa"]) { c["gpa"] = NSNull(); c["credits"] = NSNull() }; return c }
            if isAbove(marks.target) { marks.target = nil }; marks.letters.removeAll { isAbove($0["points"]) }
        }
        return try say(book())
    }
}
