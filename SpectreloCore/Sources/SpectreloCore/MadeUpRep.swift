import Foundation

/// A made-up class the student started themselves: they are its class rep, and everything a class rep does works on the phone.
struct MadeUpOwnClass {
    typealias JSON = [String: any Sendable]
    var details: JSON
    var code: String
    var people = [("me", "rep"), ("p3", "member"), ("p4", "member"), ("p5", "member")]
    var notices: [JSON] = []
    var readers: [String: [String]] = [:]
    var nudged: Set<String> = []
    var polls: [JSON] = []
    var slots: [JSON] = []
    var changes: [JSON] = []
    var sheets: [JSON] = []
    var files: [JSON] = []
    var reports: [JSON] = []
    var lists: [JSON] = []
    /// A course the student teaches: the lessons its files can belong to, and who waits for access.
    var isCourse = false
    var lessons: [JSON] = []
    var waits: Set<String> = []
    var live: [JSON] = []
    var exams: [JSON] = []
    /// The finished tries of one exam, by its id.
    var papers: [String: [JSON]] = [:]
}

extension MadeUpClasses {
    func ownRoom(_ id: String) -> JSON? {
        guard let c = own[id] else { return nil }
        let more: JSON = ["id": id, "type": "class", "university": NSNull(), "my_role": c.people.first { $0.0 == "me" }?.1 ?? "member", "member_count": c.people.count, "join_code": c.code, "talk": true, "attendance": true, "groups": true,
                          "questions_on": true, "member_uploads": false, "pending_files": c.files.count { $0["status"] as? String == "pending" }, "open_reports": c.reports.count]
        guard c.isCourse else { return more.merging(c.details) { $1 } }
        let paid = !((c.details["price"] ?? NSNull()) is NSNull)
        let taught: JSON = ["type": "course", "attendance": false, "groups": false, "access_state": "runs", "has_access": true, "helps": false, "tutor_name": name("me"), "listed": false, "video_downloads": false, "lesson_sections": [] as [JSON],
                            "price": NSNull(), "waiting_count": paid ? c.waits.count as any Sendable : NSNull(), "exams": ["open": 0, "to_mark": c.papers.values.joined().count { $0["status"] as? String == "submitted" }] as JSON, "lessons": ["total": c.lessons.count, "done": 0] as JSON]
        return more.merging(taught) { $1 }.merging(c.details) { $1 }
    }
    private func price(_ body: [String: Any]) -> any Sendable {
        guard let m = body["price_minor"] as? Int, let c = body["price_currency"] as? String else { return NSNull() }
        return ["minor": m, "currency": c] as JSON
    }
    /// The course that stands there for a made-up tutor.
    func teach() {
        var c = MadeUpOwnClass(details: ["name": w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"), "description": w("Six short lessons on waves, with an exam at the end.", "তরঙ্গ নিয়ে ছয়টি ছোট লেসন, শেষে একটি পরীক্ষা।", "ستة دروس قصيرة عن الموجات، وفي آخرها اختبار."),
                                         "price": ["minor": 150_000, "currency": "BDT"] as JSON, "questions_on": true], code: "TEACH234")
        c.isCourse = true; c.people = [("me", "rep"), ("p3", "member"), ("p4", "assistant"), ("p5", "member"), ("p2", "member")]; c.waits = ["p5", "p2"]
        c.lessons = [["id": "tl1", "title": w("What a wave is", "তরঙ্গ কী", "ما الموجة"), "video_kind": "none", "published_at": ago(60)] as JSON, ["id": "tl2", "title": w("Length and speed", "দৈর্ঘ্য ও গতি", "الطول والسرعة"), "video_kind": "none", "published_at": NSNull()] as JSON]
        teachMore(&c)
        own["t1"] = c; rooms.append("t1")
    }
    func start(_ body: [String: Any]) throws -> (Data, Int) {
        guard let n = body["name"] as? String, n.count >= 2 else { return try no(422, "validation", "") }
        count += 1
        let id = "own\(count)"
        if body["type"] as? String == "course" {
            var c = MadeUpOwnClass(details: ["name": n, "term_label": or(words(body, "term_label")), "price": price(body), "questions_on": body["price_minor"] == nil], code: "NEWC2345"); c.isCourse = true; c.people = [("me", "rep")]
            own[id] = c; rooms.append(id); return try say(ownRoom(id)!, 201)
        }
        var c = MadeUpOwnClass(details: ["name": n, "department": or(words(body, "department")), "term_label": or(words(body, "term_label"))], code: "NEW23456")
        c.files = [["id": "f3", "status": "pending", "mine": false, "title": w("Short text on heat", "তাপ নিয়ে ছোট লেখা", "نص قصير عن الحرارة"), "label": NSNull(), "name": "heat.rtf", "mime": "application/rtf", "size": 1_200, "uploader": name("p4"), "created_at": ago(3), "kind": "file"]]
        c.reports = [["id": "r1", "type": "question", "title": w("Why does the rope come back to the same place?", "দড়িটি কেন আগের জায়গায় ফিরে আসে?", "لماذا يعود الحبل إلى المكان نفسه؟"), "body": "", "file_id": NSNull(), "question_id": "q1", "author": name("p3"), "count": 2, "reasons": ["other"], "created_at": ago(5)]]
        own[id] = c; rooms.append(id)
        return try say(ownRoom(id)!, 201)
    }
    private func words(_ b: [String: Any], _ k: String) -> String? { (b[k] as? String).flatMap { $0.isEmpty ? nil : $0 } }

    private func lesson(_ id: String?, of c: MadeUpOwnClass) -> any Sendable { or(c.lessons.first { $0["id"] as? String == id }.map { ["id": $0["id"]!, "title": $0["title"]!] as JSON }) }

    /// A lesson as the course's own tutor reads it.
    static let part = 20_000
    private func present(_ l: JSON, _ c: MadeUpOwnClass, full: Bool) -> JSON {
        let id = l["id"] as? String, mine = c.files.filter { ($0["lesson"] as? JSON)?["id"] as? String == id }
        var row: JSON = ["video_url": NSNull(), "free_preview": false, "duration_seconds": NSNull(), "section_id": NSNull(), "thumbnail_url": NSNull(), "done": false, "resume_at": 0, "percent": NSNull(), "upload": NSNull(),
                         "file_count": mine.count { $0["kind"] as? String != "link" }, "link_count": mine.count { $0["kind"] as? String == "link" }]
        row.merge(l) { $1 }; if full { row["files"] = mine } else { row["body"] = nil }
        return row
    }
    private func lessons(_ c: inout MadeUpOwnClass, _ method: String, _ id: String, _ what: String, _ body: [String: Any]) throws -> (Data, Int) {
        let limits: JSON = ["total": c.lessons.count, "done": 0, "max_video_mb": 300, "course_video_mb": 2048, "used_video_bytes": 0]
        switch (method, id, what) {
        case ("GET", "", _): return try say(c.lessons.map { present($0, c, full: false) }, meta: limits)
        case ("PUT", "order", _):
            let ids = body["ids"] as? [String] ?? [], known = c.lessons.compactMap { $0["id"] as? String }
            guard ids.count == known.count, Set(ids) == Set(known) else { return try no(422, "order_mismatch") }
            c.lessons = ids.compactMap { i in c.lessons.first { $0["id"] as? String == i } }; return try say(c.lessons.map { present($0, c, full: false) }, meta: limits)
        case ("PUT", "sections", _):
            let all = (body["sections"] as? [[String: Any]] ?? []).enumerated().map { i, s in ["id": s["id"] as? String ?? "sec\(count)-\(i)", "title": s["title"] as? String ?? ""] as JSON }
            c.details["lesson_sections"] = all; let known = all.compactMap { $0["id"] as? String }
            for i in c.lessons.indices where !known.contains(c.lessons[i]["section_id"] as? String ?? "") { c.lessons[i]["section_id"] = NSNull() }
            return try say(all)
        case ("POST", "", _): c.lessons.append(["id": "nl\(count)", "video_kind": "none", "published_at": NSNull()])
        default: break
        }
        guard let i = id.isEmpty ? c.lessons.indices.last : c.lessons.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
        switch (method, what) {
        case ("GET", "finished"):
            return try say(c.people.filter { $0.0 != "me" && !c.waits.contains($0.0) }.enumerated().map { n, one in ["name": name(one.0), "done": n == 0, "percent": NSNull()] as JSON })
        case ("DELETE", ""): c.lessons.remove(at: i); c.files.removeAll { ($0["lesson"] as? JSON)?["id"] as? String == id }; return (Data(), 204)
        case ("POST", "video"):
            let old = c.lessons[i]["upload"] as? JSON, size = body["size"] as? Int ?? 0
            c.lessons[i]["upload"] = ["size": size, "received": old?["size"] as? Int == size ? old?["received"] as? Int ?? 0 : 0, "part_bytes": Self.part] as JSON
            return try say(c.lessons[i]["upload"]!)
        case ("PUT", "video"):
            guard let u = c.lessons[i]["upload"] as? JSON, let size = u["size"] as? Int, let has = u["received"] as? Int else { return try no(409, "no_upload") }
            guard body["offset"] as? Int == has else { return (try JSONSerialization.data(withJSONObject: ["code": "upload_offset", "received": has]), 409) }
            let now = has + (body["length"] as? Int ?? 0)
            guard now >= size else { c.lessons[i]["upload"] = ["size": size, "received": now, "part_bytes": Self.part] as JSON; return try say(c.lessons[i]["upload"]!) }
            c.lessons[i]["upload"] = NSNull(); c.lessons[i]["video_kind"] = "upload"; c.lessons[i]["video_url"] = NSNull()
            return try say(["size": NSNull(), "received": 0, "part_bytes": Self.part, "lesson": present(c.lessons[i], c, full: true)] as JSON)
        case ("POST", "thumbnail"), ("DELETE", "thumbnail"), ("GET", _): break
        default:
            for k in ["title", "body", "video_kind", "video_url", "section_id"] where body.keys.contains(k) { c.lessons[i][k] = or(body[k] as? String) }
            if let n = body["duration_seconds"] { c.lessons[i]["duration_seconds"] = or(n as? Int) }
            if let p = body["free_preview"] as? Bool { c.lessons[i]["free_preview"] = p }
            if let a = c.lessons[i]["video_url"] as? String, c.lessons[i]["video_kind"] as? String == "embed" { c.lessons[i]["video_embed"] = "https://www.youtube-nocookie.com/embed/" + (a.split(separator: "/").last ?? "") }
            if body["published"] as? Bool == true, c.lessons[i]["published_at"] is NSNull { c.lessons[i]["published_at"] = ago(0) }
        }
        return try say(present(c.lessons[i], c, full: true), id.isEmpty ? 201 : 200)
    }

    /// nil: not something only a class rep does, so it is answered as in every class.
    func rep(_ p: [String], _ method: String, _ body: [String: Any]) throws -> (Data, Int)? {
        let room = p[1], id = p.count > 3 ? p[3] : "", what = p.count > 4 ? p[4] : "", gone = (Data(), 204)
        guard var c = own[room] else { return nil }
        defer { if own[room] != nil { own[room] = c } }
        guard p.count > 2 else {
            if method == "DELETE" { own[room] = nil; rooms.removeAll { $0 == room }; return gone }
            if method == "PATCH" { for k in ["name", "department", "term_label", "member_uploads"] { if let v = body[k] as? String { c.details[k] = v } else if let v = body[k] as? Bool { c.details[k] = v } else if body[k] is NSNull { c.details[k] = NSNull() } }; if let u = body["university_name"] as? String { c.details["university"] = u }; own[room] = c }
            if method == "PATCH", c.isCourse {
                for k in ["description", "listed", "video_downloads", "questions_on"] { if let v = body[k] as? Bool { c.details[k] = v } else if let v = body[k] as? String { c.details[k] = or(v.isEmpty ? nil : v) } }
                if body.keys.contains("price_minor") { c.details["price"] = price(body) }; own[room] = c
            }
            return try say(ownRoom(room)!)
        }
        switch (method, p[2], what) {
        case ("PUT", "members", "access"): c.waits.remove(id); return try say(["id": id, "has_access": true] as JSON)
        case ("DELETE", "members", "access"): c.waits.insert(id); return try say(["id": id, "has_access": false] as JSON)
        case ("GET", "members", _) where c.isCourse:
            return try say(c.people.map { i, role in ["id": i, "display_name": name(i), "role": role, "joined_at": ago(50), "is_me": i == "me", "hidden_id": or(hiddenID(i)), "has_access": !c.waits.contains(i), "runs": i == "me"] as JSON })
        case (_, "lessons", _): return try lessons(&c, method, id, what, body)
        case (_, "live", _) where c.isCourse: return try live(&c, method, id, what, body)
        case (_, "exams", _) where c.isCourse: return try exams(&c, method, id, what, p.count > 5 ? p[5] : "", body)
        case ("GET", "students", _):
            return try say(c.people.filter { $0.0 != "me" && !c.waits.contains($0.0) }.enumerated().map { i, one in ["name": name(one.0), "lessons_done": i == 0 ? 1 : 0, "exams_done": 0, "last_active": or(i == 0 ? ago(5) : nil)] as JSON },
                           meta: ["lessons": c.lessons.count { !($0["published_at"] is NSNull) }])
        case ("POST", "links", _), ("PATCH", "files", _):
            count += 1
            let old = c.files.first { $0["id"] as? String == id }, isLink = p[2] == "links" || old?["kind"] as? String == "link", url = body["url"] as? String ?? ""
            if isLink, URL(string: url)?.host() == nil { return try no(422, "link_url", w("Use a full web address that starts with https://", "https:// দিয়ে শুরু হওয়া পুরো ওয়েব ঠিকানা দিন", "استخدم عنوان ويب كاملًا يبدأ بـ https://")) }
            var f: JSON = old ?? ["id": "ln\(count)", "status": "approved", "mine": true, "label": NSNull(), "mime": "text/uri-list", "size": 0, "uploader": name("me"), "created_at": ago(0), "kind": "link"]
            f["title"] = body["title"] as? String ?? ""; f["lesson"] = lesson(body["lesson_id"] as? String, of: c)
            if isLink { f["url"] = url; f["host"] = or(URL(string: url)?.host()); f["name"] = f["host"]; f["note"] = or(body["note"] as? String) }
            if let i = c.files.firstIndex(where: { $0["id"] as? String == id }) { c.files[i] = f } else { c.files.insert(f, at: 0) }
            return try say(f, old == nil ? 201 : 200)
        case ("POST", "code", _): c.code = "NEWER\(count % 900 + 100)"; own[room] = c; return try say(ownRoom(room)!)
        case ("DELETE", "membership", _): return try no(422, "last_rep", w("Hand the class to someone first", "আগে ক্লাসের দায়িত্ব অন্য কাউকে দিন", "سلّم الصف إلى شخص آخر أولًا"))
        case ("GET", "members", _): return try say(c.people.map { i, role in ["id": i, "display_name": name(i), "role": role, "joined_at": ago(2), "is_me": i == "me", "hidden_id": or(hiddenID(i))] as JSON })
        case ("PATCH", "members", _): if let i = c.people.firstIndex(where: { $0.0 == id }) { c.people[i].1 = body["role"] as? String ?? "member" }; return try say(["id": id, "role": body["role"] as? String ?? ""] as JSON)
        case ("DELETE", "members", _): c.people.removeAll { $0.0 == id }; return gone

        case ("GET", "notices", "receipts"):
            let read = c.readers[id] ?? []
            return try say(c.people.filter { $0.0 != "me" }.map { i, _ in ["id": i, "display_name": name(i), "read_at": or(read.contains(i) ? ago(0.2) : nil), "acknowledged_at": NSNull()] as JSON })
        case ("GET", "notices", _): guard !id.isEmpty else { return try say(c.notices) }; return try c.notices.first { $0["id"] as? String == id }.map { try say($0) } ?? no(404, "not_found")
        case ("POST", "notices", "nudge"):
            guard !c.nudged.contains(id) else { return try no(429, "nudge_too_soon", w("You already reminded the class about this notice", "এই নোটিশের কথা আপনি আগেই মনে করিয়ে দিয়েছেন", "سبق أن ذكّرت الصف بهذا الإشعار")) }
            c.nudged.insert(id); return try say(["unread": c.people.count - 1 - (c.readers[id]?.count ?? 0), "alerted": 1] as JSON)
        case ("POST", "notices", ""), ("PATCH", "notices", _):
            count += 1
            let nid = id.isEmpty ? "on\(count)" : id, old = c.notices.first { $0["id"] as? String == nid }, text = body["body"] as? String ?? ""
            if old == nil { c.readers[nid] = ["p3"] }
            var n: JSON = ["id": nid, "body": text, "excerpt": String(text.prefix(140)), "author": name("me"), "mine": true, "read": true, "acknowledged": false, "audience": c.people.count - 1, "read_count": 1, "ack_count": 0, "created_at": ago(0)]
            for k in ["title", "category", "level", "deadline_at"] { n[k] = or(body[k] as? String) }
            n["ack_required"] = body["ack_required"] as? Bool ?? false
            if let old { n["created_at"] = or(old["created_at"]); n["edited_at"] = ago(0); let before: JSON = ["title": or(old["title"]), "body": or(old["body"]), "replaced_at": ago(0)]; n["versions"] = [before] }
            c.notices.removeAll { $0["id"] as? String == nid }; c.notices.insert(n, at: 0); return try say(n, old == nil ? 201 : 200)
        case ("DELETE", "notices", _): c.notices.removeAll { $0["id"] as? String == id }; return gone

        case ("GET", "polls", _): return try say(c.polls)
        case ("POST", "polls", ""):
            count += 1
            let options = (body["options"] as? [String] ?? []).enumerated().map { i, o in ["id": "op\(count)-\(i)", "label": o, "votes": i == 0 ? 1 : 0] as JSON }
            let q: JSON = ["id": "op\(count)", "question": body["question"] as? String ?? "", "author": name("me"), "mine": true, "can_manage": true, "closed": false, "closes_at": or(body["closes_at"] as? String), "created_at": ago(0), "options": options, "total": 1, "my_option_id": NSNull()]
            c.polls.insert(q, at: 0); return try say(q, 201)
        case ("POST", "polls", "close"), ("POST", "polls", "vote"):
            guard let i = c.polls.firstIndex(where: { $0["id"] as? String == id }) else { return try no(404, "not_found") }
            if what == "close" { c.polls[i]["closed"] = true } else if let o = body["option_id"] as? String {
                let old = c.polls[i]["my_option_id"] as? String
                c.polls[i]["options"] = (c.polls[i]["options"] as? [JSON] ?? []).map { x -> JSON in var x = x; let k = x["id"] as? String; x["votes"] = (x["votes"] as? Int ?? 0) + (k == o ? 1 : 0) - (k == old ? 1 : 0); return x }
                if old == nil { c.polls[i]["total"] = (c.polls[i]["total"] as? Int ?? 0) + 1 }
                c.polls[i]["my_option_id"] = o
            }
            return try say(c.polls[i])
        case ("DELETE", "polls", _): c.polls.removeAll { $0["id"] as? String == id }; return gone

        case ("GET", "routine", _): return try say(["slots": c.slots, "occurrences": week(c)] as JSON)
        case (_, "routine", _):
            let slot = p.count > 4 ? p[4] : ""
            if id == "slots" {
                if method == "DELETE" { c.slots.removeAll { $0["id"] as? String == slot }; c.changes.removeAll { $0["slot_id"] as? String == slot }; return gone }
                count += 1
                var s: JSON = ["id": slot.isEmpty ? "sl\(count)" : slot]
                for k in ["starts_at", "ends_at", "title", "teacher", "room", "link", "note"] { s[k] = or(body[k] as? String) }
                s["weekday"] = body["weekday"] as? Int ?? 1
                c.slots.removeAll { $0["id"] as? String == slot }; c.slots.append(s); return try say(s, slot.isEmpty ? 201 : 200)
            }
            if method == "DELETE" { c.changes.removeAll { $0["id"] as? String == slot }; return gone }
            count += 1
            var x: JSON = ["id": "ch\(count)"]
            for k in ["kind", "slot_id", "date", "new_date", "starts_at", "ends_at", "title", "room", "note"] { x[k] = or(body[k] as? String) }
            c.changes.removeAll { $0["slot_id"] as? String != nil && $0["slot_id"] as? String == x["slot_id"] as? String && $0["date"] as? String == x["date"] as? String }
            c.changes.append(x); return try say(["id": "ch\(count)"] as JSON, 201)

        case ("GET", "attendance", "") where id == "export":
            return (Data(("\u{FEFF}Name," + c.sheets.map { "\($0["date"] as? String ?? "") \($0["title"] as? String ?? "")" }.joined(separator: ",") + "\n" + c.people.map { name($0.0) }.joined(separator: "\n")).utf8), 200)
        case ("GET", "attendance", _):
            guard id.isEmpty else { return try c.sheets.first { $0["id"] as? String == id }.map { try say($0) } ?? no(404, "not_found") }
            var mine: [JSON] = []
            for s in c.sheets {
                guard let marks = s["marks"] as? [JSON], let m = marks.first(where: { $0["member_id"] as? String == "me" }) else { continue }
                var row = s; row["marks"] = nil; row["counts"] = nil; row["status"] = or(m["status"]); mine.append(row)
            }
            let marks = mine.compactMap { $0["status"] as? String }, came = marks.count { $0 == "present" || $0 == "late" }, counted = marks.count { $0 != "excused" }
            var counts: [String: Int] = [:]; for m in marks { counts[m, default: 0] += 1 }
            let percent: Double? = counted > 0 ? (Double(came) / Double(counted) * 1000).rounded() / 10 : nil
            let own: JSON = ["counts": counts, "attended": came, "counted": counted, "percent": or(percent), "rows": mine]
            return try say(["mine": own, "sheets": c.sheets, "more": false] as JSON)
        case ("POST", "attendance", _), ("PUT", "attendance", _):
            let title = body["title"] as? String ?? "", day = body["date"] as? String ?? "", starts = body["starts_at"] as? String
            if c.sheets.contains(where: { $0["id"] as? String != id && $0["title"] as? String == title && $0["date"] as? String == day && $0["starts_at"] as? String == starts }) { return try no(422, "sheet_exists", w("Attendance was already taken for this class", "এই ক্লাসের উপস্থিতি আগেই নেওয়া হয়েছে", "سبق تسجيل الحضور لهذه المحاضرة")) }
            count += 1
            let marks = (body["marks"] as? [[String: Any]] ?? []).map { ["member_id": $0["member_id"] as? String ?? "", "status": $0["status"] as? String ?? ""] as JSON }
            var counts: [String: Int] = [:]; for m in marks { counts[m["status"] as? String ?? "", default: 0] += 1 }
            let s: JSON = ["id": id.isEmpty ? "sh\(count)" : id, "date": day, "title": title, "starts_at": or(starts), "marks": marks, "counts": counts]
            c.sheets.removeAll { $0["id"] as? String == id }; c.sheets.insert(s, at: 0); return try say(s, id.isEmpty ? 201 : 200)
        case ("DELETE", "attendance", _): c.sheets.removeAll { $0["id"] as? String == id }; return gone

        case ("GET", "files", ""): return try say(c.files)
        case ("POST", "files", ""):
            count += 1
            let f: JSON = ["id": "f3", "status": "approved", "mine": true, "title": body["title"] as? String ?? w("A shared file", "একটি শেয়ার করা ফাইল", "ملف مشترك"), "label": or(words(body, "label")), "name": "file", "mime": "application/pdf", "size": 48_000, "uploader": name("me"), "created_at": ago(0), "kind": "file"]
            c.files.insert(f.merging(["id": "up\(count)", "lesson": lesson(body["lesson_id"] as? String, of: c)]) { $1 }, at: 0); return try say(c.files[0], 201)
        case ("POST", "files", "approve"): if let i = c.files.firstIndex(where: { $0["id"] as? String == id }) { c.files[i]["status"] = "approved" }; return try say([:] as JSON)
        case ("DELETE", "files", _): c.files.removeAll { $0["id"] as? String == id }; return gone
        case ("GET", "reports", _): return try say(c.reports)
        case ("POST", "reports", _): c.reports.removeAll { $0["id"] as? String == id }; return gone
        case ("GET", "syllabi", _): return try say(c.lists)
        case ("POST", "syllabi", ""):
            count += 1
            c.lists.insert(["id": "li\(count)", "course_name": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "items": [["name": w("Waves", "তরঙ্গ", "الموجات")] as JSON], "shared_by": name("me"), "is_mine": true, "can_remove": true, "check": NSNull(), "my_course_id": "o1", "to_add": 0], at: 0); return try say(c.lists[0], 201)
        case (_, "syllabi", "check"):
            if let i = c.lists.firstIndex(where: { $0["id"] as? String == id }) { c.lists[i]["check"] = method == "PUT" ? ["name": name("me"), "role": "rep", "at": ago(0)] as JSON : NSNull() }; return try say([:] as JSON)
        case ("DELETE", "syllabi", _): c.lists.removeAll { $0["id"] as? String == id }; return gone
        default: return nil
        }
    }

    /// The weekly hours on real days, with what was changed: worked out as the server does.
    private func week(_ c: MadeUpOwnClass) -> [JSON] {
        let today = DayClock(zone).date(now())
        var out: [JSON] = []
        for n in 0..<14 {
            let day = PlanDate.adding(n, to: today)
            for s in c.slots where s["weekday"] as? Int == PlanDate.weekday(day) {
                let sid = s["id"] as? String ?? "", x = c.changes.first { $0["slot_id"] as? String == sid && $0["date"] as? String == day }, kind = x?["kind"] as? String
                var h = s; h["key"] = "\(sid)|\(day)"; h["slot_id"] = sid; h["change_id"] = or(x?["id"]); h["date"] = day; h["status"] = "normal"
                if kind == "cancelled" { h["status"] = "cancelled" }
                if let note = x?["note"] { h["note"] = note }
                if kind == "moved" { h["status"] = "moved_away"; let to: JSON = ["date": or(x?["new_date"]), "starts_at": or(x?["starts_at"])]; h["moved_to"] = to }
                out.append(h)
            }
            for x in c.changes {
                let xid = x["id"] as? String ?? "", kind = x["kind"] as? String
                if kind == "extra", x["date"] as? String == day { var h = x; h["key"] = "x" + xid; h["slot_id"] = NSNull(); h["change_id"] = xid; h["status"] = "extra"; out.append(h) }
                if kind == "moved", x["new_date"] as? String == day, let s = c.slots.first(where: { $0["id"] as? String == x["slot_id"] as? String }) {
                    var h = s; h["key"] = xid + "|here"; h["slot_id"] = or(x["slot_id"]); h["change_id"] = xid; h["date"] = day; h["starts_at"] = or(x["starts_at"]); h["ends_at"] = or(x["ends_at"]); h["status"] = "moved_here"
                    let from: JSON = ["date": or(x["date"]), "starts_at": or(s["starts_at"])]; h["moved_from"] = from; out.append(h)
                }
            }
        }
        return out
    }
}
