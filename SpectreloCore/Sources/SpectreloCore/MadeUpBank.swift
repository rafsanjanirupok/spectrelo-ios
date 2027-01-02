import Foundation

/// The made-up exam bank of a made-up batch: every kind of question the real one has, written for this app only.
extension MadeUpExams {
    struct InBank: Sendable { var group: Int?, passage: [String: String]?, statements: [String]?, parts: [(label: String, marks: Int?, question: String, answer: String)] = [], note: String? }
    /// `set`: a ready set, or nil for a fresh exam over these chapters.
    struct BankSat: Sendable { let set: String?, chapters: [String], isWritten: Bool; var marks: [String: [Double?]] = [:], checks: [String: [String?]] = [:], isFree = false, paper: String? = nil
        var toTeacher = false, photosUntil: Date? = nil, sentAt: Date? = nil, markedAt: Date? = nil, comments: [String: String] = [:], pages: [(id: String, client: String, question: String, data: Data)] = [] }

    private static let papers = [("phy1", "Physics 1st Paper", "পদার্থবিজ্ঞান ১ম পত্র"), ("ict", "ICT", "তথ্য ও যোগাযোগ প্রযুক্তি")]
    static let bankChapters: [(id: String, paper: String, number: Int, en: String, bn: String)] = freeChapters + [
        ("b1", "phy1", 1, "Vectors", "ভেক্টর"), ("b2", "phy1", 2, "Motion in a line", "সরলরেখায় গতি"), ("b3", "ict", 5, "Programming", "প্রোগ্রামিং"),
    ]
    private static let sets: [(id: String, chapter: String, isWritten: Bool, number: Int, minutes: Int, items: [String])] = [
        ("s1", "b1", false, 1, 4, ["bq1", "bq2", "bq3", "bq4"]), ("s2", "b1", true, 1, 40, ["bc1", "bc2"]), ("s3", "b2", false, 1, 1, ["bq5"]), ("s4", "b3", false, 1, 2, ["bq6", "bq7"]),
    ]
    static func m(_ id: String, _ c: String, _ stem: String, _ options: [String], _ answer: Int, _ why: String, _ more: InBank = InBank(), figure: Bool = false) -> Item {
        Item(id: id, chapter: c, stem: ["en": stem, "bn": stem], options: options.map { ["en": $0, "bn": $0] }, answer: answer, why: ["en": why, "bn": why], source: nil, figure: figure, bank: more)
    }
    // The bank's questions are in Bangla in every language of the app.
    private static let walk = "একজন ছাত্র বাড়ি থেকে $3\\,\\mathrm{km}$ পূর্বে, তারপর $4\\,\\mathrm{km}$ উত্তরে হেঁটে স্কুলে যায়।"
    static let bankItems: [Item] = freeItems + [
        m("bq1", "b1", "$\\vec A=\\hat i+2\\hat j$ হলে $|\\vec A|$ কত?", ["$\\sqrt3$", "$\\sqrt5$", "$3$", "$5$"], 1, "$$|\\vec A|=\\sqrt{1^2+2^2}=\\sqrt5$$"),
        m("bq2", "b1", "দুটি ভেক্টরের ক্ষেত্রে,", ["i ও ii", "i ও iii", "ii ও iii", "i, ii ও iii"], 0, "**i ও ii ঠিক।** ডট গুণফল একটি সংখ্যা, তাই iii ভুল।", InBank(statements: ["যোগের ক্রম বদলানো যায়", "সমান হলে মান ও দিক দুটিই সমান", "ডট গুণফল একটি ভেক্টর"])),
        m("bq3", "b1", "স্কুল বাড়ি থেকে সোজা কত দূরে?", ["$1\\,\\mathrm{km}$", "$5\\,\\mathrm{km}$", "$7\\,\\mathrm{km}$", "$12\\,\\mathrm{km}$"], 1, "$\\sqrt{3^2+4^2}=5$", InBank(group: 1, passage: ["bn": walk])),
        m("bq4", "b1", "পূর্ব দিকের সঙ্গে সরণের কোণ $\\theta$ হলে $\\tan\\theta$ কত?", ["$\\dfrac34$", "$\\dfrac43$", "$\\dfrac35$", "$\\dfrac45$"], 1, "$\\tan\\theta=\\dfrac{4}{3}$", InBank(group: 1, passage: ["bn": walk])),
        m("bq5", "b2", "লেখচিত্রে $4\\,\\mathrm s$-এ বস্তুটি কত দূর যায়?", ["$20\\,\\mathrm m$", "$40\\,\\mathrm m$", "$60\\,\\mathrm m$", "$80\\,\\mathrm m$"], 1, "ত্রিভুজের ক্ষেত্রফল: $\\frac12\\times4\\times20=40$", figure: true),
        m("bq6", "b3", "নিচের প্রোগ্রামটি কী দেখাবে?\n```c\nint a = 5;\nprintf(\"%d\", a * 2 + 1);\n```", ["`5`", "`10`", "`11`", "`a * 2 + 1`"], 2, "আগে গুণ: $5\\times2=10$, তারপর $+1$।"),
        m("bq7", "b3", "HTML-এ অনুচ্ছেদ শুরু হয় কোন ট্যাগে?", ["`<p>`", "`<br>`", "`<table>`", "`<a>`"], 0, "`<p>` মানে paragraph।"),
        m("bc1", "b1", walk, [], 0, "", InBank(parts: [("ক", 1, "সরণ কী?", "নির্দিষ্ট দিকে অবস্থানের পরিবর্তনই সরণ।"), ("খ", 2, "দূরত্ব ও সরণ আলাদা কেন?", "দূরত্ব পুরো পথের দৈর্ঘ্য, এর দিক নেই। সরণ শুরু থেকে শেষের সোজা দূরত্ব, এর দিক আছে।"),
            ("গ", 3, "ছাত্রটির সরণের মান বের করো।", "$$s=\\sqrt{3^2+4^2}=5\\,\\mathrm{km}$$"), ("ঘ", 4, "সোজা পথে গেলে কত সময় বাঁচবে? বেগ $5\\,\\mathrm{km\\,h^{-1}}$।", "হাঁটা পথ $7\\,\\mathrm{km}$, সোজা পথ $5\\,\\mathrm{km}$।\nসময় বাঁচে $\\dfrac{7-5}{5}=0.4$ ঘণ্টা।")])),
        m("bc2", "b1", "$\\vec P=2\\hat i-\\hat j$ এবং $\\vec Q=\\hat i+2\\hat j$।", [], 0, "", InBank(parts: [("ক", 1, "একক ভেক্টর কী?", "যে ভেক্টরের মান $1$।"), ("খ", 2, "$\\vec P+\\vec Q$ বের করো।", "$3\\hat i+\\hat j$"), ("গ", 3, "$|\\vec P|$ ও $|\\vec Q|$ বের করো।", "দুটিই $\\sqrt5$।"), ("ঘ", 4, "দেখাও যে ভেক্টর দুটি পরস্পর লম্ব।", "$\\vec P\\cdot\\vec Q=2-2=0$, তাই লম্ব।")])),
    ]
    static func pastOfBank(_ now: Date) -> Sat {
        Sat(id: "bpast0", chapter: "b1", retry: nil, items: ["bq1", "bq2", "bq3", "bq4"], started: now - 2 * 86400 - 200, deadline: now - 2 * 86400 + 40, done: now - 2 * 86400, answers: ["bq1": 1, "bq2": 3, "bq3": 1], bank: BankSat(set: "s1", chapters: ["b1"], isWritten: false))
    }

    func bankChapter(_ id: String) -> JSON {
        let c = Self.bankChapters.first { $0.id == id }!, p = (Self.papers + Self.freeSubjects).first { $0.0 == c.paper }!
        return ["id": c.id, "number": c.number, "title": c.bn, "title_en": c.en, "subject": c.paper, "subject_title": p.2, "subject_title_en": p.1]
    }
    private func ownMarks(_ s: Sat) -> Double? {
        let all = s.items.flatMap { q in item(q).bank!.parts.indices.filter { item(q).bank!.parts[$0].marks != nil }.map { i in s.bank!.marks[q].flatMap { $0.indices.contains(i) ? $0[i] : nil } } }
        return all.isEmpty || all.contains { $0 == nil } ? nil : all.reduce(0) { $0 + ($1 ?? 0) }
    }
    func rowOfBank(_ s: Sat) -> JSON {
        let b = s.bank!, set = Self.sets.first { $0.id == b.set }, total = b.isWritten ? s.items.flatMap { item($0).bank!.parts }.reduce(0) { $0 + ($1.marks ?? 0) } : s.items.count
        var r: JSON = ["id": s.id, "kind": b.isWritten ? "cq" : "mcq", "bank": b.isFree ? "free" : "hsc", "marking": b.isWritten ? (b.toTeacher ? "teacher" : "own") as any Sendable : NSNull(), "status": s.done == nil ? "running" : "submitted", "title": set.map { "\(Self.bankChapters.first { $0.id == s.chapter }!.bn) \(b.isWritten ? "CQ" : "MCQ") সেট \($0.number)" as any Sendable } ?? NSNull(),
                       "set_id": b.set.map { $0 as any Sendable } ?? NSNull(), "chapters": b.chapters.map(bankChapter), "question_count": s.items.count, "total": total, "started_at": stamp(s.started), "deadline_at": stamp(s.deadline)]
        if let d = s.done {
            let points = b.isWritten ? ownMarks(s) : Double(score(s))
            r["submitted_at"] = stamp(d); r["auto_submitted"] = s.isAutomatic; r["score"] = points.map { $0 as any Sendable } ?? NSNull(); r["percentage"] = points.map { Int((100 * $0 / Double(total)).rounded()) as any Sendable } ?? NSNull()
            r["own_marks"] = b.isWritten && !b.toTeacher; r["marked_at"] = b.markedAt.map { stamp($0) as any Sendable } ?? NSNull()
            if b.toTeacher { r["photos_until"] = b.sentAt == nil ? b.photosUntil.map { stamp($0) as any Sendable } ?? NSNull() : NSNull(); r["sent_at"] = b.sentAt.map { stamp($0) as any Sendable } ?? NSNull() } else { r["nothing_sent"] = b.photosUntil != nil }
            r["seconds_taken"] = max(0, Int(d.timeIntervalSince(s.started)))
        } else { r["paused_at"] = s.paused.map { stamp($0) as any Sendable } ?? NSNull() }
        if b.isFree { r.merge(freeRow(s)) { _, new in new } }
        return r
    }
    func questionOfBank(_ q: Item, open: Bool, _ s: Sat?) -> JSON {
        let b = q.bank!
        var r: JSON = ["id": q.id, "kind": b.parts.isEmpty ? "mcq" : "cq", "stem": words(q.stem), "bookmarked": saved.contains(q.id), "figure": q.figure ? "F01" as any Sendable : NSNull(),
                       "figures": q.figure ? ["F01": ["id": "f1", "url": "/api/v1/exam-bank/figure-files/f1/\(q.id)", "alt": NSNull(), "updated_at": stamp(now()), "width": 800, "height": 440] as JSON] as JSON : [any Sendable]() as any Sendable]
        if open, let n = b.note { r["note"] = n }
        if open { r["sources"] = q.id == "bq1" ? ["DB'25"] : [String]() }
        if b.parts.isEmpty {
            r["stimulus"] = b.passage.map { ["text": $0["bn"]!, "figure": NSNull()] as JSON as any Sendable } ?? NSNull(); r["statements"] = b.statements.map { $0 as any Sendable } ?? NSNull(); r["options"] = q.options.map(words)
            if open { r["answer"] = q.answer; r["solution"] = words(q.why) }
        } else {
            let own = s?.bank?.marks[q.id]
            r["parts"] = b.parts.enumerated().map { i, p -> JSON in
                var j: JSON = ["label": p.label, "marks": p.marks.map { $0 as any Sendable } ?? NSNull(), "question": p.question]
                if open, p.marks == nil { j["check"] = s?.bank?.checks[q.id].flatMap { $0.indices.contains(i) ? $0[i] : nil }.map { $0 as any Sendable } ?? NSNull() }
                if open { j["answer"] = p.answer; j["own"] = (own?.indices.contains(i) == true ? own?[i] : nil).map { $0 as any Sendable } ?? NSNull() }
                return j
            }
        }
        return r
    }
    func wholeOfBank(_ s: Sat) -> JSON {
        var r = rowOfBank(s); r["seconds"] = times(s); r["server_now"] = stamp(now()); r["answers"] = s.answers.isEmpty ? [any Sendable]() as any Sendable : s.answers
        if s.bank!.toTeacher, s.done != nil {
            r["photos"] = s.bank!.pages.isEmpty ? [any Sendable]() as any Sendable : Dictionary(grouping: s.bank!.pages, by: \.question).mapValues { $0.map { page($0, of: s.id) } as any Sendable }
            r["comments"] = s.bank!.comments.isEmpty ? [any Sendable]() as any Sendable : s.bank!.comments
        }
        let isOpen = s.done != nil && (!s.bank!.toTeacher || s.bank!.markedAt != nil)
        r["questions"] = s.items.map { id -> JSON in
            let i = item(id); var q = questionOfBank(i, open: isOpen, s); q["group"] = i.bank?.group.map { $0 as any Sendable } ?? NSNull()
            if s.done != nil, !s.bank!.isWritten { q["correct"] = s.answers[id] == i.answer }
            return q
        }
        return r
    }

    private func page(_ p: (id: String, client: String, question: String, data: Data), of exam: String) -> JSON { ["id": p.id, "client_id": p.client, "width": 900, "height": 1200, "removed": false, "url": "/api/v1/exam-bank/exams/\(exam)/photos/\(p.id)"] }
    /// The photos of a written set for a teacher, and sending it. nil: not one of these.
    func photos(_ i: Int, _ method: String, _ what: [String], _ said: [String: Any], _ body: Data) throws -> (Data, Int)? {
        guard let b = sat[i].bank else { return nil }
        let takes = b.toTeacher && b.sentAt == nil && b.photosUntil.map { $0 + 30 > now() } == true
        switch (method, what.first, what.count) {
        case ("POST", "answers", 3):
            guard takes else { return try no(409, "attempt_closed") }
            guard let f = UploadForm.made(body) else { return try no(422, "validation") }
            if let old = b.pages.first(where: { $0.client == f.client }) { return try say(page(old, of: sat[i].id)) }
            let new = (id: "bp\(sat[i].id)-\(b.pages.count)-\(f.client.prefix(4))", client: f.client, question: what[1], data: f.file); sat[i].bank!.pages.append(new); return try say(page(new, of: sat[i].id), 201)
        case ("PUT", "answers", 3):
            guard takes else { return try no(409, "attempt_closed") }
            let ids = said["ids"] as? [String] ?? [], have = b.pages.filter { $0.question == what[1] }; guard Set(ids) == Set(have.map(\.id)) else { return try no(409, "photos_changed") }
            sat[i].bank!.pages = b.pages.filter { $0.question != what[1] } + ids.compactMap { id in have.first { $0.id == id } }; return (Data(), 204)
        case ("GET", "photos", 2): return b.pages.first { $0.id == what[1] }.map { ($0.data, 200) } ?? (Data(), 404)
        case ("DELETE", "photos", 2): guard takes else { return try no(409, "attempt_closed") }; sat[i].bank!.pages.removeAll { $0.id == what[1] }; return (Data(), 204)
        case ("POST", "send", 1):
            if b.toTeacher, b.sentAt == nil, let until = b.photosUntil, said["timed"] as? Bool != true || until <= now() { if b.pages.isEmpty { sat[i].bank!.toTeacher = false } else { sat[i].bank!.sentAt = now() } }
            return try say(wholeOfBank(sat[i]))
        default: return nil
        }
    }
    /// The teacher gives the marks: for pictures and tests.
    public func teacherMarks(_ exam: String, _ comment: String) {
        guard let i = sat.firstIndex(where: { $0.id == exam }), sat[i].bank?.sentAt != nil else { return }
        for q in sat[i].items { sat[i].bank!.marks[q] = item(q).bank!.parts.map { Double($0.marks ?? 0) - (($0.marks ?? 0) > 2 ? 0.5 : 0) }; sat[i].bank!.comments[q] = comment }
        sat[i].bank!.markedAt = now()
    }

    /// `path` without "exam-bank" in front.
    func bank(_ method: String, _ path: [String], _ query: [String: String], _ body: [String: Any]) throws -> (Data, Int) {
        let mine = sat.filter { $0.bank?.isFree == false }, running = mine.first { $0.done == nil }
        func best(_ of: (Sat) -> Bool) -> any Sendable { mine.filter { $0.done != nil && of($0) }.compactMap { rowOfBank($0)["percentage"] as? Int }.max().map { $0 as any Sendable } ?? NSNull() }
        func page(_ rows: [JSON]) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": rows, "meta": ["page": 1, "has_more": false] as JSON]), 200) }
        switch (method, path.first, path.count) {
        case ("GET", nil, _):
            func counts(_ chapters: [String]) -> JSON {
                let q = Self.bankItems.filter { chapters.contains($0.chapter) }, s = Self.sets.filter { chapters.contains($0.chapter) }
                return ["mcq": q.count { $0.bank!.parts.isEmpty }, "cq": q.count { !$0.bank!.parts.isEmpty }, "mcq_sets": s.count { !$0.isWritten }, "cq_sets": s.count(where: \.isWritten)]
            }
            let subjects = Self.papers.map { p -> JSON in
                let c = Self.bankChapters.filter { $0.paper == p.0 }
                return ["key": p.0, "title": p.2, "title_en": p.1, "counts": counts(c.map(\.id)), "chapters": c.map { c -> JSON in counts([c.id]).merging(["id": c.id, "number": c.number, "title": c.bn, "title_en": c.en, "best": best { $0.bank!.chapters == [c.id] && !$0.bank!.isWritten }] as JSON) { a, _ in a } }]
            }
            return try say(["server_now": stamp(now()), "comes_with": NSNull(), "running": running.map { rowOfBank($0) as any Sendable } ?? NSNull(), "adding": mine.first { $0.done != nil && $0.bank!.toTeacher && $0.bank!.sentAt == nil }.map { rowOfBank($0) as any Sendable } ?? NSNull(), "banks": [["id": "bank1", "title": "HSC 27", "kind": "hsc", "counts": counts(Self.bankChapters.map(\.id)), "subjects": subjects] as JSON]] as JSON)
        case ("GET", "chapters", 2):
            guard Self.bankChapters.contains(where: { $0.id == path[1] }) else { return try no(404, "not_found") }
            return try say(["bank": ["id": "bank1", "title": "HSC 27", "kind": "hsc"], "teacher": ["sets": 1, "days": 7, "minutes": 15, "next_at": mine.filter { $0.bank!.toTeacher }.map { $0.bank!.sentAt ?? $0.done ?? $0.started }.max().map { stamp($0 + 7 * 86400) as any Sendable } ?? NSNull()] as JSON, "chapter": bankChapter(path[1]), "sets": Self.sets.filter { $0.chapter == path[1] }.map { s -> JSON in
                let done = mine.filter { $0.bank!.set == s.id && $0.done != nil }
                return ["id": s.id, "kind": s.isWritten ? "cq" : "mcq", "title": "সেট \(s.number)", "number": s.number, "questions": s.items.count, "minutes": s.minutes, "teacher": false, "to_teacher": s.isWritten, "taken": done.count, "best": best { $0.bank!.set == s.id }, "last_id": done.last.map { $0.id as any Sendable } ?? NSNull()]
            }] as JSON)
        case ("POST", "exams", 1):
            if let running { return try no(409, "attempt_running", ["attempt_id": running.id]) }
            let set = Self.sets.first { $0.id == body["set_id"] as? String }, chapters = set.map { [$0.chapter] } ?? body["chapter_ids"] as? [String] ?? []
            let items = set?.items ?? Self.bankItems.filter { chapters.contains($0.chapter) && $0.bank!.parts.isEmpty }.map(\.id)
            guard !items.isEmpty else { return try no(422, "nothing_to_ask") }
            sat.append(Sat(id: "b\(sat.count)", chapter: chapters[0], retry: nil, items: items, started: now(), deadline: now() + Double((set?.minutes ?? items.count) * 60), bank: BankSat(set: set?.id, chapters: chapters, isWritten: set?.isWritten ?? false)))
            if set?.isWritten == true, body["marking"] as? String == "teacher" { sat[sat.count - 1].bank!.toTeacher = true }
            return try say(wholeOfBank(sat[sat.count - 1]), 201)
        case ("GET", "exams", 1): return try page(mine.filter { $0.done != nil && $0.bank!.isWritten == (query["kind"] == "cq") }.sorted { $0.done! > $1.done! }.map(rowOfBank))
        case ("GET", "bookmarks", 1):
            let met = Set(mine.filter { $0.done != nil }.flatMap(\.items))
            return try page(Self.bankItems.filter { q in saved.contains(q.id) && !Self.freeItems.contains { $0.id == q.id } }.reversed().map { q in questionOfBank(q, open: met.contains(q.id), nil).merging(["chapter": bankChapter(q.chapter), "bank": "hsc", "bookmarked_at": stamp(now())]) { a, _ in a } })
        case (_, "questions", 3):
            if path[2] == "bookmark" { if method == "PUT" { saved.insert(path[1]) } else { saved.remove(path[1]) } }
            return try say([:] as JSON)
        default: return try no(404, "not_found")
        }
    }
}

extension UploadForm {
    /// What a made-up server reads out of a sent photo.
    static func made(_ body: Data) -> (client: String, file: Data)? {
        let head = String(decoding: body.prefix(400), as: UTF8.self); guard let client = head.firstMatch(of: /name="client_id"\r\n\r\n(.*)\r\n/).map({ String($0.1) }) else { return nil }
        let file = body.range(of: Data("image/jpeg\r\n\r\n".utf8)).map { body[$0.upperBound...] } ?? Data()
        return (client, file.range(of: Data("\r\n--spectrelo-".utf8)).map { Data(file[..<$0.lowerBound]) } ?? Data(file))
    }
}
