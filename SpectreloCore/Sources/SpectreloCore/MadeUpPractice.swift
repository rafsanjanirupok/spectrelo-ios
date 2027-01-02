import Foundation

/// A made-up student's questions, practice and mock exams, answered as the server does. Nothing leaves the phone.
public actor MadeUpPractice {
    typealias JSON = [String: any Sendable]
    struct Sat { var ids: [String], isReview = false, course: String?, topics: [String] = [], at: Date, attempts: [String: JSON] = [:], shown: Set<String> = [], isFinished = false, closed: String? = nil }
    let language: Int, isEmpty: Bool, now: @Sendable () -> Date
    var questions: [JSON] = [], trash: [JSON] = [], sats: [String: Sat] = [:], history: Set<String> = [], due: Set<String> = [], packs: [String: String] = [:], made = 0, asked: [String] = []
    var mocks: [String: Mock] = [:]
    /// For the tests: no internet, or one answer lost on its way back.
    var isOffline = false, loses = false

    public init(language: String, isEmpty: Bool = false, now: @escaping @Sendable () -> Date = { .now }) {
        let l = ["en", "bn", "ar"].firstIndex(of: language) ?? 0
        self.language = l; self.isEmpty = isEmpty; self.now = now
        guard !isEmpty else { return }
        let all = Self.bank(l), ids = all.map { $0["id"] as! String }
        questions = all; due = Set(ids.prefix(8)); history = Set(ids.prefix(5))
        var s = Sat(ids: Array(ids.prefix(10)), course: nil, at: now().addingTimeInterval(-90_000))
        for (id, right) in zip(ids, [true, false, true]) { s.attempts[id] = Self.attempt("old-\(id)", id, ["selected": [String]()] as JSON, result: right ? "correct" : "incorrect", isRated: false, kind: "fresh", shown: false) }
        sats["ps1"] = s
        var old = Sat(ids: ["oq10", "oq11", "oq12"], course: "k1", topics: ["t1"], at: now().addingTimeInterval(-200_000)); old.isFinished = true
        for id in old.ids { old.attempts[id] = Self.attempt("done-\(id)", id, ["selected": [String]()] as JSON, result: "correct", isRated: false, kind: "fresh", shown: false) }
        sats["ps0"] = old; mocks["mx1"] = Self.oldMock(now())
    }
    public nonisolated func api(language: String) -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { [self] in try await answer($0) }, uploader: { [self] r, file, tell in
        tell(1); let form = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        return try await r.url?.lastPathComponent == "images" ? add(picture: form) : r.url?.path().contains("/audio") == true ? add(sound: form) : deck(r, form)
    }) }
    private var decks: Set<String> = []
    private lazy var sounds = MadeUpSounds(language: language, isEmpty: isEmpty, now: stamp(now()))
    private func add(sound form: String) throws -> (Data, Int) { let t = form.components(separatedBy: "name=\"title\"\r\n\r\n").dropFirst().first?.components(separatedBy: "\r\n").first; return try say(sounds.add(t ?? "", now: stamp(now())), 201) }
    private lazy var images: [JSON] = [Self.image("im1", w("My own drawing", "আমার আঁকা", "رسم من عملي"))]
    /// Every picture is the same made-up graph.
    private static func image(_ id: String, _ credit: String) -> JSON { ["id": id, "url": "/api/v1/made-up/\(id)", "width": 800, "height": 440, "alt": NSNull(), "credit": credit, "licence": "Own work"] }
    private func add(picture form: String) throws -> (Data, Int) {
        if isOffline { throw APIError.offline }
        guard let credit = form.components(separatedBy: "name=\"credit\"\r\n\r\n").dropFirst().first?.components(separatedBy: "\r\n").first, form.contains("name=\"licence\"") else { return try no(422, "validation_failed") }
        images.insert(Self.image("im\(images.count + 1)", credit), at: 0); return try say(images[0], 201)
    }
    /// Works that do not exist, by people who do not exist.
    private lazy var works: [JSON] = {
        var paper = CitedWork(); paper.title = "How long a wave stays in the mind"; paper.authors = [CitedPerson(family: "Example", given: "Ada"), CitedPerson(family: "Sample", given: "Ben K.")]; paper.container = "Journal of Made-up Studies"; paper.containerShort = "J Made Up Stud"
        paper.year = 2024; paper.month = 3; paper.volume = "12"; paper.issue = "4"; paper.pages = "101-109"; paper.doi = "10.1000/made-up.1"; paper.tags = ["waves"]; paper.origin = "crossref"
        paper.abstract = "We asked whether drawing a wave helps students to remember it. Two made-up groups of forty students read the same page about waves; one of them also drew what it had read. A week later both groups answered ten questions. The group that drew remembered more of them than the group that only read."
        var book = CitedWork(); book.kind = .book; book.title = "A small book of light"; book.authors = [CitedPerson(family: "Placeholder", given: "Cora")]; book.publisher = "Example Press"; book.place = "Dhaka"; book.year = 2021; book.edition = "2"
        return [("ref1", paper), ("ref2", book)].map { id, w in var b = w.body; b["id"] = id; b["links"] = id == "ref1" ? [["type": "courses", "id": "k1"] as JSON] : [JSON](); return b }
    }()
    private func cited(_ method: String, _ p: [String], _ q: [String: String], _ body: JSON) throws -> (Data, Int) {
        let subjects = MadeUpPlanner.subjects(language), topics = MadeUpPlanner.topics(language)
        func things(_ t: String) -> [JSON] {
            switch t {
            case "courses": subjects.sorted { $0.key < $1.key }.map { ["type": t, "id": $0.key, "label": $0.value] }
            case "topics": topics.map { ["type": t, "id": $0.id, "label": $0.name] }
            case "questions": questions.prefix(8).map { ["type": t, "id": $0["id"] ?? "", "label": $0["stem"] ?? ""] }
            default: []
            }
        }
        func links(_ w: JSON) -> [JSON] { w["links"] as? [JSON] ?? [] }
        func whole(_ w: JSON) -> JSON { var w = w; w["linked"] = links(w).flatMap { l in things(l["type"] as? String ?? "").filter { $0["id"] as? String == l["id"] as? String } }; return w }
        func fresh(_ b: JSON) -> JSON { made += 1; var b = b; b["id"] = "ref-new\(made)"; b["links"] = [JSON](); return b }
        if p.last == "linkable" { let t = (q["q"] ?? "").lowercased(); return try say(things(q["type"] ?? "").filter { t.isEmpty || ($0["label"] as? String ?? "").lowercased().contains(t) }) }
        if p.last == "lookup" {
            guard let n = body["identifier"] as? String, n.contains("10.") else { return try no(422, "reference_identifier_invalid") }
            var w = CitedWork(); w.title = "What a made-up paper says about rain"; w.authors = [CitedPerson(family: "Nobody", given: "Dana")]; w.container = "Journal of Made-up Studies"; w.year = 2025; w.volume = "13"; w.pages = "7-15"; w.doi = "10.1000/made-up.2"; w.origin = "crossref"
            let there = works.first { $0["doi"] as? String == w.doi }?["id"]
            return (try JSONSerialization.data(withJSONObject: ["data": w.body, "meta": ["existing_id": orNull(there)] as JSON] as JSON), 200)
        }
        if p.last == "bulk" { let new = (body["references"] as? [any Sendable] ?? []).compactMap { $0 as? JSON }.map(fresh); works = new + works; return try say(new, 201) }
        if p.count == 1 {
            if method == "POST" { works.insert(fresh(body), at: 0); return try say(whole(works[0]), 201) }
            return try say(works.filter { w in
                if let t = q["linked_type"] { return links(w).contains { $0["type"] as? String == t && $0["id"] as? String == q["linked_id"] } }
                if let c = q["course_id"] { return links(w).contains { $0["id"] as? String == c } }
                return q["include_archived"] != nil || !(w["archived_at"] is String)
            })
        }
        if p.last == "restore", let g = goneWorks.firstIndex(where: { $0["id"] as? String == p[1] }) { works.insert(goneWorks.remove(at: g), at: 0); return try say(whole(works[0])) }
        guard let i = works.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
        switch (method, p.last ?? "") {
        case ("POST", "archive"): works[i]["archived_at"] = stamp(now()); case ("POST", "unarchive"): works[i]["archived_at"] = NSNull()
        case ("PUT", "summary"): works[i]["ai_summary"] = body; case ("DELETE", "summary"): works[i]["ai_summary"] = NSNull()
        case (_, "links"):
            let l: JSON = ["type": body["type"] ?? "", "id": body["id"] ?? ""], rest = links(works[i]).filter { $0["id"] as? String != l["id"] as? String }
            works[i]["links"] = method == "POST" ? rest + [l] : rest
        case ("DELETE", _): goneWorks.append(works.remove(at: i)); return (Data(), 204)
        case ("PATCH", _): works[i].merge(body) { $1 }
        default: break
        }
        return try say(whole(works[i]))
    }
    private var goneWorks: [JSON] = []

    /// One sheet with every kind of part, half filled in.
    private lazy var sheets: [JSON] = firstSheets()
    private func firstSheets() -> [JSON] {
        let ids = ["oq1", "oq2", "oq3", "oq7"].filter { question($0) != nil }, sum = questions.first { $0["type"] as? String == "calculation" }?["id"] as? String
        var parts: [JSON] = [["id": "b0", "type": "objectives"]] + (ids + [sum].compactMap { $0 }).enumerated().map { ["id": "b\($0 + 1)", "type": "question", "question_id": $1] }
        parts.append(["id": "b8", "type": "lines", "lines": 4, "label": w("Explain it in your own words", "নিজের ভাষায় বুঝিয়ে লিখুন", "اشرحه بكلماتك")]); parts.append(["id": "b9", "type": "image"])
        let course = question("oq1")?["course_id"] as? String, topic = question("oq1")?["topic_id"] as? String
        let given: JSON = ["b1": ["option_ids": ["a"]] as JSON]
        return [["id": "ws1", "title": w("Reactions, week 3", "বিক্রিয়া, সপ্তাহ ৩", "التفاعلات، الأسبوع 3"), "instructions": w("20 minutes, without your notes.", "২০ মিনিট, নোট ছাড়া।", "20 دقيقة من دون ملاحظاتك."), "course_id": orNull(course), "topic_id": orNull(topic), "blocks": parts, "answers": given, "version": 1, "updated_at": stamp(now().addingTimeInterval(-7200))]]
    }
    private var goneSheets: [JSON] = []
    /// As if another device had written this in between.
    func otherDevice(_ sheet: String, _ part: String, _ words: String) {
        guard let i = sheets.firstIndex(where: { $0["id"] as? String == sheet }) else { return }
        var a = sheets[i]["answers"] as? JSON ?? [:]; a[part] = ["text": words] as JSON; sheets[i]["answers"] = a; sheets[i]["version"] = (sheets[i]["version"] as? Int ?? 1) + 1
    }
    private func sheeted(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        func blocks(_ s: JSON) -> [JSON] { (s["blocks"] as? [any Sendable] ?? []).compactMap { $0 as? JSON } }
        func whole(_ s: JSON) -> JSON {
            var s = s; let all = blocks(s), names = MadeUpPlanner.subjects(language), topics = MadeUpPlanner.topics(language), isShown = s["revealed_at"] is String
            if let c = s["course_id"] as? String { s["course"] = ["id": c, "name": names[c] ?? ""] as JSON }
            if let t = s["topic_id"] as? String { s["topic"] = ["id": t, "name": topics.first { $0.id == t }?.name ?? ""] as JSON }
            let open = all.filter { ["question", "lines", "box"].contains($0["type"] as? String ?? "") }, answers = s["answers"] as? JSON ?? [:]
            s["questions_count"] = all.count { $0["type"] as? String == "question" }; s["answerable_count"] = open.count; s["answered_count"] = open.count { answers[$0["id"] as? String ?? ""] != nil }; s["revealed"] = isShown
            var asked: JSON = [:]
            for id in all.compactMap({ $0["question_id"] as? String }) { if let q = question(id) { asked[id] = isShown ? q : closed(q) } }
            s["questions"] = asked; s["image"] = orNull(images.first { $0["id"] as? String == s["image_id"] as? String })
            s["objectives"] = s["topic_id"] is String ? [["id": "g1", "text": w("Explain what makes a reaction faster", "কী কারণে বিক্রিয়া দ্রুত হয় তা ব্যাখ্যা করা", "شرح ما يسرّع التفاعل")] as JSON] : [JSON]()
            return s
        }
        if p.count == 1 {
            guard method == "POST" else { return try say(isEmpty ? [JSON]() : sheets.map { s -> JSON in var s = whole(s); s["questions"] = nil; return s }) }
            made += 1; var s = body; s["id"] = "ws-new\(made)"; s["version"] = 1; s["answers"] = [:] as JSON; s["updated_at"] = stamp(now()); sheets.insert(s, at: 0); return try say(whole(s), 201)
        }
        if p.last == "restore", let g = goneSheets.firstIndex(where: { $0["id"] as? String == p[1] }) { sheets.insert(goneSheets.remove(at: g), at: 0); return try say(whole(sheets[0])) }
        guard let i = sheets.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
        let version = sheets[i]["version"] as? Int ?? 1
        switch (method, p.last ?? "") {
        case ("GET", _): return try say(whole(sheets[i]))
        case ("PUT", "answers"):
            guard body["version"] as? Int == version else { return try no(409, "version_conflict") }
            sheets[i]["answers"] = body["answers"] as? JSON ?? [:]; sheets[i]["version"] = version + 1
            return try say(["answers": sheets[i]["answers"] ?? NSNull(), "version": version + 1] as JSON)
        case ("POST", "reveal"): sheets[i]["revealed_at"] = body["revealed"] as? Bool == true ? stamp(now()) : NSNull()
        case ("POST", "archive"): sheets[i]["archived_at"] = stamp(now())
        case ("POST", "unarchive"): sheets[i]["archived_at"] = NSNull()
        case ("DELETE", "image"): sheets[i]["image_id"] = NSNull(); return (Data(), 204)
        case ("DELETE", _): goneSheets.append(sheets.remove(at: i)); return (Data(), 204)
        case ("PATCH", _):
            sheets[i].merge(body) { $1 }
            let ids = Set(blocks(sheets[i]).compactMap { $0["id"] as? String }); sheets[i]["answers"] = (sheets[i]["answers"] as? JSON ?? [:]).filter { ids.contains($0.key) }
        default: return try no(404, "not_found")
        }
        sheets[i]["version"] = version + 1; return try say(whole(sheets[i]))
    }
    private var orals: [JSON] = [], goneOrals: [JSON] = []
    /// Questions asked aloud, and the runs that were kept.
    private func oral(_ method: String, _ p: [String], _ q: [String: String], _ body: JSON) throws -> (Data, Int) {
        func asked(_ x: JSON) -> JSON {
            let right = Set(x["correct_option_ids"] as? [String] ?? []), model = x["model_answer"] as? String, lines = model?.split(whereSeparator: \.isNewline).map(String.init) ?? []
            let options = (x["options"] as? [JSON] ?? []).filter { right.contains($0["id"] as? String ?? "") }.compactMap { $0["text"] as? String }
            var r: JSON = ["question_id": x["id"] ?? "", "question_version": x["version"] ?? 1, "type": x["type"] ?? "", "stem": x["stem"] ?? "", "model_answer": orNull(model)]
            r["correct_options"] = orNull(model == nil ? options : nil); r["explanation"] = x["explanation"] ?? NSNull(); r["key_points"] = orNull(lines.count > 1 ? lines : nil)
            r["topic"] = x["topic"] ?? NSNull(); r["own"] = (x["tags"] as? [String] ?? []).contains("viva"); return r
        }
        let texts: Set<String> = ["single_best", "multiple_correct", "true_false", "flashcard", "short_answer"]
        func fits(_ course: String?, _ topics: [String]) -> [JSON] { questions.filter { x in texts.contains(x["type"] as? String ?? "") && x["course_id"] as? String == course && (topics.isEmpty || topics.contains((x["topic"] as? JSON)?["id"] as? String ?? "")) } }
        if p.last == "pool" { let f = fits(q["course_id"], q.filter { $0.key.hasPrefix("topic_ids") }.map(\.value)); return try say(["available": f.count, "own": 0] as JSON) }
        if p.last == "start" {
            let f = fits(body["course_id"] as? String, body["topic_ids"] as? [String] ?? []); guard !f.isEmpty else { return try no(422, "viva_pool_empty") }
            return try say(["prompts": f.prefix(body["count"] as? Int ?? 5).map(asked), "requested": body["count"] ?? 5, "seconds": body["seconds"] ?? 90] as JSON)
        }
        if method == "POST", p.count == 3, let i = goneOrals.firstIndex(where: { $0["id"] as? String == p[1] }) { orals.insert(goneOrals.remove(at: i), at: 0); return try say([:] as JSON) }
        if method == "POST", let items = body["items"] as? [any Sendable] {
            made += 1; let rows = items.compactMap { $0 as? JSON }; func n(_ r: String?) -> Int { rows.count { $0["rating"] as? String == r } }
            let full = rows.map { r -> JSON in var r = r; let x = questions.first { $0["id"] as? String == r["question_id"] as? String }.map(asked); r["content"] = x ?? NSNull(); r["key_points"] = x?["key_points"] ?? NSNull(); r["prompt"] = x?["stem"] ?? ""; return r }
            let s: JSON = ["id": "oral\(made)", "title": MadeUpPlanner.subjects(language)[body["course_id"] as? String ?? ""] ?? "", "course": NSNull(), "settings": body["settings"] ?? NSNull(), "started_at": body["started_at"] ?? NSNull(), "counts": ["got": n("got"), "partly": n("partly"), "missed": n("missed"), "unrated": n(nil), "total": rows.count] as JSON, "items": full]
            orals.insert(s, at: 0); return try say(s, 201)
        }
        if p.count == 1 { return try say(orals.map { s -> JSON in var s = s; s["items"] = nil; return s }) }
        guard let i = orals.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
        if method == "DELETE" { goneOrals.append(orals.remove(at: i)); return (Data(), 204) }
        return try say(orals[i])
    }
    private var sets: [JSON] = [], goneSets: [JSON] = []
    private func grouped(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        func whole(_ s: JSON) -> JSON { var s = s; let mine = questions.filter { $0["case_set_id"] as? String == s["id"] as? String }; s["questions"] = mine; s["questions_count"] = mine.count; return s }
        if sets.isEmpty, goneSets.isEmpty, method == "GET" {
            sets = [["id": "set1", "kind": "case", "title": w("A swing", "একটি দোলনা", "أرجوحة"), "stem": w("A child sits on a swing. One full swing takes 2 seconds.", "একটি শিশু দোলনায় বসে আছে। একবার পুরো দুলতে ২ সেকেন্ড লাগে।", "طفل على أرجوحة. تستغرق الأرجحة الكاملة ثانيتين."), "options": NSNull(), "course_id": "k1", "course": ["id": "k1", "name": MadeUpPlanner.subjects(language)["k1"] ?? "", "colour": "blue"] as JSON] as JSON]
            for i in questions.indices.filter({ ["oq11", "oq12"].contains(questions[$0]["id"] as? String ?? "") }) { questions[i]["case_set_id"] = "set1"; questions[i]["case_set"] = sets[0] }
        }
        if method == "GET", p.count == 1 { return try say(sets.map { s -> JSON in var s = whole(s); s["questions"] = nil; return s }) }
        if p.count == 3, let i = goneSets.firstIndex(where: { $0["id"] as? String == p[1] }) {
            sets.insert(goneSets.remove(at: i), at: 0); questions += trash.filter { $0["case_set_id"] as? String == p[1] }; trash.removeAll { $0["case_set_id"] as? String == p[1] }; return try say([:] as JSON)
        }
        let at = p.count > 1 ? sets.firstIndex { $0["id"] as? String == p[1] } : nil
        if p.count > 1, at == nil { return try no(404, "not_found") }
        if method == "GET", let at { return try say(whole(sets[at])) }
        if method == "DELETE", let at { let id = p[1]; goneSets.append(sets.remove(at: at)); trash += questions.filter { $0["case_set_id"] as? String == id }; questions.removeAll { $0["case_set_id"] as? String == id }; return (Data(), 204) }
        guard let items = body["questions"] as? [any Sendable], items.count >= 2, let course = (at.map { sets[$0]["course_id"] } ?? body["course_id"]) as? String else { return try no(422, "validation_failed") }
        made += 1; let id = at.map { sets[$0]["id"] as? String ?? "" } ?? "set-new\(made)"
        let s: JSON = ["id": id, "kind": body["kind"] ?? "case", "title": body["title"] ?? "", "stem": body["stem"] ?? "", "options": body["options"] ?? NSNull(), "course_id": course, "course": ["id": course, "name": MadeUpPlanner.subjects(language)[course] ?? "", "colour": "blue"] as JSON]
        if let at { sets[at] = s } else { sets.insert(s, at: 0) }
        var kept: Set<String> = []
        for case var v as JSON in items {
            if let one = v["correct_option_id"] as? String { v["type"] = "single_best"; v["options"] = body["options"]; v["correct_option_ids"] = [one]; v["correct_option_id"] = nil }
            v["topic_id"] = body["topic_id"]
            var q: JSON
            if let old = v["id"] as? String, let i = questions.firstIndex(where: { $0["id"] as? String == old }) { q = questions.remove(at: i) } else { made += 1; q = Self.blank("q-new\(made)", course, language) }
            v["id"] = nil; fill(&q, v); q["case_set_id"] = id; q["case_set"] = s; questions.append(q); kept.insert(q["id"] as? String ?? "")
        }
        for i in questions.indices.reversed() where questions[i]["case_set_id"] as? String == id && !kept.contains(questions[i]["id"] as? String ?? "") {
            if body["kind"] as? String == "emq" { trash.append(questions.remove(at: i)) } else { questions[i]["case_set_id"] = nil; questions[i]["case_set"] = nil }
        }
        return try say(whole(s), at == nil ? 201 : 200)
    }
    /// Pictures with covered labels: one question for every cover.
    private func covered(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        func mine(_ id: String) -> [Int] { questions.indices.filter { questions[$0]["occlusion_set_id"] as? String == id } }
        func target(_ q: JSON) -> String { (q["media"] as? JSON)?["target"] as? String ?? "" }
        func whole(_ id: String) -> JSON {
            let all = mine(id).map { questions[$0] }, one = all.first { !($0["archived_at"] is String) } ?? all[0], m = one["media"] as? JSON ?? [:]
            return ["id": id, "course_id": one["course_id"] ?? NSNull(), "topic_id": (one["topic"] as? JSON)?["id"] ?? NSNull(), "mode": m["mode"] ?? "hide_one", "prompt": one["stem"] ?? "", "explanation": one["explanation"] ?? NSNull(), "tags": one["tags"] ?? [String](), "image": m["image"] ?? NSNull(), "boxes": m["boxes"] ?? [JSON]()]
        }
        let id = p.count > 1 ? p[1] : nil
        if let id, mine(id).isEmpty { return try no(404, "not_found") }
        if method == "GET", let id { return try say(whole(id)) }
        if method == "DELETE", let id { for i in mine(id).reversed() { trash.append(questions.remove(at: i)) }; return (Data(), 204) }
        let boxes = (body["boxes"] as? [any Sendable] ?? []).compactMap { $0 as? JSON }, course = (id.flatMap { mine($0).first }.map { questions[$0]["course_id"] } ?? body["course_id"]) as? String
        guard let course, !boxes.isEmpty, boxes.allSatisfy({ !($0["label"] as? String ?? "").isEmpty }), let image = images.first(where: { $0["id"] as? String == body["image_id"] as? String }) else { return try no(422, "validation_failed") }
        made += 1; let set = id ?? "cover-new\(made)"
        for b in boxes {
            let t = b["id"] as? String ?? ""; var q: JSON
            if let i = mine(set).first(where: { target(questions[$0]) == t }) { q = questions.remove(at: i) } else { made += 1; q = Self.blank("q-new\(made)", course, language) }
            q["type"] = "image_occlusion"; q["occlusion_set_id"] = set; q["options"] = NSNull(); q["correct_option_ids"] = NSNull(); q["stem"] = body["prompt"] ?? ""; q["model_answer"] = b["label"]; q["explanation"] = body["explanation"] ?? NSNull(); q["tags"] = body["tags"] ?? [String](); q["archived_at"] = NSNull()
            q["topic"] = (body["topic_id"] as? String).flatMap { t in MadeUpPlanner.topics(language).first { $0.id == t } }.map { ["id": $0.id, "name": $0.name] as JSON as any Sendable } ?? NSNull()
            q["media"] = ["kind": "occlusion", "mode": body["mode"] ?? "hide_one", "target": t, "image": image, "boxes": boxes] as JSON
            questions.append(q)
        }
        let kept = Set(boxes.compactMap { $0["id"] as? String }); for i in mine(set) where !kept.contains(target(questions[i])) { questions[i]["archived_at"] = stamp(now()) }
        return try say(whole(set), id == nil ? 201 : 200)
    }
    private func gallery(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        /// The ids of the pictures a question shows.
        func shown(_ q: JSON) -> Set<String> {
            let sides = ((q["media"] as? JSON)?["images"] as? [JSON] ?? []).compactMap { ($0["image"] as? JSON)?["id"] as? String }
            let under = ((q["media"] as? JSON)?["image"] as? JSON)?["id"] as? String, all = Set(sides + [under].compactMap { $0 })
            guard let v = q["pictures"] as? JSON else { return all }
            return all.union(([v["stem"], v["explanation"]] + (v["options"] as? JSON ?? [:]).values.map { $0 }).compactMap { ($0 as? JSON)?["id"] as? String })
        }
        func using(_ id: String) -> [JSON] { questions.filter { shown($0).contains(id) } + trash.filter { shown($0).contains(id) } }
        guard p.count > 1 else { return try say(images.map { i -> JSON in var i = i; i["in_use_count"] = using(i["id"] as? String ?? "").count; return i }) }
        guard let i = images.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
        if p.count > 2 { return try say(using(p[1]).map { q -> JSON in ["id": q["id"] ?? "", "type": q["type"] ?? "", "stem": q["stem"] ?? "", "course": q["course"] ?? NSNull(), "archived": q["archived_at"] is String, "trashed": trash.contains { $0["id"] as? String == q["id"] as? String }] }) }
        switch method {
        case "PATCH": for (k, v) in body { images[i][k] = v }
        case "DELETE":
            guard using(p[1]).isEmpty else { return try no(409, "image_in_use", w("This picture is used by questions.", "এই ছবি প্রশ্নে ব্যবহার করা হয়েছে।", "هذه الصورة مستخدمة في أسئلة.")) }
            images.remove(at: i); return (Data(), 204)
        default: break
        }
        return try say(images[i])
    }
    /// The bank keeps ids and answers with the pictures themselves.
    private func pictures(_ v: JSON) -> JSON {
        func find(_ id: Any?) -> any Sendable { orNull(images.first { $0["id"] as? String == id as? String }) }
        return ["stem": find(v["stem"]), "explanation": find(v["explanation"]), "options": (v["options"] as? JSON ?? [:]).mapValues { find($0) } as JSON]
    }
    /// Any file is the same made-up table: two new cards and one that is there already.
    private func deck(_ r: URLRequest, _ form: String) throws -> (Data, Int) {
        if isOffline { throw APIError.offline }
        func field(_ name: String) -> String? { form.components(separatedBy: "name=\"\(name)\"\r\n\r\n").dropFirst().first?.components(separatedBy: "\r\n").first }
        let cards = [(w("What is speed?", "দ্রুতি কী?", "ما السرعة؟"), w("Distance over time", "সময়ে অতিক্রান্ত দূরত্ব", "المسافة على الزمن")), (w("What is a force?", "বল কী?", "ما القوة؟"), w("A push or a pull", "ধাক্কা বা টান", "دفع أو سحب"))]
        guard let course = field("course_id") else { return try no(422, "validation_failed") }
        if r.url!.lastPathComponent == "preview" {
            let front = field("map_front").flatMap(Int.init), back = field("map_back").flatMap(Int.init), knows = front != nil
            let kinds: JSON = knows ? ["flashcard": 2] : [:], skipped: JSON = knows ? ["duplicate": 1] : [:]
            let sample: [JSON] = knows ? cards.map { ["type": "flashcard", "stem": $0.0, "answer": $0.1, "tags": [String]()] } : []
            var x: JSON = ["format": "csv", "rows": 3, "importable": knows ? 2 : 0, "by_type": kinds, "skipped": skipped, "media_skipped": 0, "warnings": [JSON](), "sample": sample, "has_cloze": false, "needs_mapping": !knows, "header": true]
            x["columns"] = [w("Question", "প্রশ্ন", "السؤال"), w("Answer", "উত্তর", "الإجابة")]; x["mapping"] = ["front": orNull(front), "back": orNull(back)] as JSON
            return try say(x)
        }
        guard let key = field("import_key") else { return try no(422, "validation_failed") }
        guard decks.insert(key).inserted else { return try say(["format": "csv", "created": 2, "replayed": true, "skipped": [:] as JSON] as JSON) }
        for c in cards { made += 1; var x = Self.blank("q-new\(made)", course, language); fill(&x, ["type": "flashcard", "stem": c.0, "model_answer": c.1]); questions.append(x) }
        if loses { loses = false; throw APIError.offline }
        return try say(["format": "csv", "created": 2, "replayed": false, "skipped": ["duplicate": 1] as JSON] as JSON, 201)
    }
    func set(offline: Bool = false, loses: Bool = false) { isOffline = offline; self.loses = loses }
    func w(_ t: String...) -> String { t[language] }
    func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v] as JSON), status) }
    func no(_ status: Int, _ code: String, _ words: String? = nil) throws -> (Data, Int) { var a: JSON = ["code": code]; if let words { a["detail"] = words }; return (try JSONSerialization.data(withJSONObject: a), status) }
    static func keep(_ v: Any) -> any Sendable {
        switch v {
        case let s as String: return s
        case let n as NSNumber: if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue }; let d = n.doubleValue; if d == d.rounded(), abs(d) < 1e15 { return Int(d) }; return d
        case let a as [Any]: return a.map { keep($0) } as [any Sendable]
        case let m as [String: Any]: return m.mapValues { keep($0) } as JSON
        default: return NSNull()
        }
    }

    func answer(_ r: URLRequest) async throws -> (Data, Int) {
        if isOffline { throw APIError.offline }
        let a = try route(r)
        if loses { loses = false; throw APIError.offline }
        return a
    }
    private func route(_ r: URLRequest) throws -> (Data, Int) {
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let q = Dictionary((URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") }) { a, _ in a }
        let given = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? [String: Any](), body = Self.keep(given) as? JSON ?? [:]
        asked.append("\(method) \(p.joined(separator: "/"))")
        switch p.first {
        case "courses": return try courses(p)
        case "practice-sessions": return try sessions(method, p, q, body)
        case "attempts": return try attempts(body)
        case "review", "mistakes": return try review(method, p, body)
        case "questions": return try bank(method, p, q, body)
        case "images": return try gallery(method, p, body)
        case "case-sets": return try grouped(method, p, body)
        case "occlusion-sets": return try covered(method, p, body)
        case "viva", "viva-sessions": return try oral(method, p, q, body)
        case "references": return try cited(method, p, q, body)
        case "worksheets": return try sheeted(method, p, body)
        case "audio-files": return (MadeUpSounds.sound, 200)
        case "audio", "audio-segments", "audio-notes":
            if p.last == "subtitles", method == "GET" { return (Data("1\n00:00:01,000 --> 00:00:09,000\nExample line\n".utf8), 200) }
            guard let a = sounds.answer(method, p, body, now: stamp(now())) else { return try no(404, "not_found") }
            guard let said = a.answer else { return (Data(), a.status) }
            return try say(said, a.status)
        case "tools":
            guard p.last == "preview" else { return body["tool"] is String ? try say(["id": "n-new"] as JSON, 201) : try no(422, "validation_failed") }
            let items = (body["items"] as? [any Sendable] ?? []).compactMap { $0 as? JSON }.map { x -> JSON in
                let text = MadeUpAssistant.pageWords(["en", "bn", "ar"][language]), from = x["page_from"] as? Int ?? 1, to = x["page_to"] as? Int ?? 2, id = x["source_id"] as? String ?? ""
                let pages = (from...max(from, to)).map { ["page": $0, "text": text, "chars": text.count] as JSON }, source: JSON = ["id": id, "title": w("My lecture notes", "আমার লেকচার নোট", "ملاحظات محاضراتي"), "licence": NSNull(), "version": 1]
                return ["source": source, "personal_use_only": true, "page_from": from, "page_to": max(from, to), "pages": pages, "chars": text.count * pages.count]
            }
            return try say(["items": items, "total_chars": items.reduce(0) { $0 + ($1["chars"] as? Int ?? 0) }, "over_warning": false, "truncated": false] as JSON)
        case "starter-packs": return try starters(method, p, body)
        case "mock-exams": return try mock(method, p, q, body)
        default: return try no(404, "not_found")
        }
    }

    private func courses(_ p: [String]) throws -> (Data, Int) {
        let names = MadeUpPlanner.subjects(language), topics = MadeUpPlanner.topics(language)
        if p.count > 1 { return try say(["id": p[1], "name": names[p[1]] ?? "", "topics": topics.filter { $0.course == p[1] }.map { ["id": $0.id, "name": $0.name] as JSON }] as JSON) }
        let rows: [JSON] = names.sorted { $0.key < $1.key }.map { id, name in ["id": id, "name": name, "colour": "blue", "archived_at": NSNull(), "topics_count": topics.count { $0.course == id }, "questions_count": questions.count { $0["course_id"] as? String == id }] }
        return try say(isEmpty ? [JSON]() : rows)
    }

    // MARK: Practice

    func question(_ id: String) -> JSON? { questions.first { $0["id"] as? String == id } }
    static let keys = ["correct_option_ids", "model_answer", "explanation", "mnemonic"]
    /// Without what gives the answer away.
    func closed(_ q: JSON) -> JSON {
        var q = q; for k in Self.keys { q[k] = nil }
        if q["type"] as? String == "cloze" { q["stem"] = (q["stem"] as! String).replacing(#/(\{\{c[0-9]+::)[^:}]+/#) { String($0.output.1) } }
        if var c = q["calculation"] as? JSON { c["answer"] = nil; q["calculation"] = c }
        if let parts = q["parts"] as? [any Sendable] { q["parts"] = parts.compactMap { $0 as? JSON }.map { x -> JSON in var x = x; x["points"] = nil; x["model_answer"] = nil; return x } }
        return q
    }
    static func attempt(_ id: String, _ question: String, _ response: JSON, result: String, isRated: Bool, kind: String, shown: Bool) -> JSON {
        ["id": id, "question_id": question, "question_version": 1, "kind": kind, "grading": isRated ? "self" : "objective", "result": result, "response": response, "revealed_before_answer": shown, "status": "valid"]
    }
    /// The mark of an answer the server can check; nil: the student rates it.
    func mark(_ q: JSON, _ response: JSON) -> String? {
        let picked = (response["selected"] as? [any Sendable] ?? []).compactMap { $0 as? String }, right = Set((q["correct_option_ids"] as? [any Sendable] ?? []).compactMap { $0 as? String })
        switch q["type"] as? String {
        case "single_best", "true_false": return Set(picked) == right ? "correct" : "incorrect"
        case "multiple_correct": let all = Set(picked); return all == right ? "correct" : all.isDisjoint(with: right) || !all.isSubset(of: right) ? "incorrect" : "partial"
        case "calculation":
            let c = q["calculation"] as? JSON ?? [:], n = OwnNumber.read(picked.first ?? "", unit: c["unit"] as? String), a = Self.number(c["answer"]) ?? 0
            return n.map { abs($0 - a) <= (Self.number(c["tolerance"]) ?? 0) + 1e-9 } == true ? "correct" : "incorrect"
        case "multiple_tf":
            let ids = (q["options"] as? [any Sendable] ?? []).compactMap { ($0 as? JSON)?["id"] as? String }, hits = ids.count { picked.contains($0 + (right.contains($0) ? ":t" : ":f")) }
            return hits == ids.count ? "correct" : hits > picked.count - hits ? "partial" : "incorrect"
        default: return nil
        }
    }
    static func number(_ v: (any Sendable)?) -> Double? { (v as? Double) ?? (v as? Int).map { Double($0) } }

    private func whole(_ id: String, _ s: Sat) -> JSON {
        let items = s.ids.compactMap { q in question(q).map { full -> JSON in
            var x = s.attempts[q] == nil ? closed(full) : full
            x["attempt"] = s.attempts[q].map { $0 as any Sendable } ?? NSNull(); x["revealed"] = s.shown.contains(q); return x
        } }
        return ["id": id, "mode": s.isReview ? "review" : "practice", "course_id": orNull(s.course), "started_at": stamp(s.at), "finished_at": orNull(s.isFinished ? stamp(now()) : nil), "closed": orNull(s.closed), "questions": items]
    }
    func stamp(_ d: Date) -> String { ISO8601DateFormatter().string(from: d) }
    private func row(_ id: String, _ s: Sat) -> JSON {
        let topic = s.topics.first.flatMap { t in MadeUpPlanner.topics(language).first { $0.id == t }?.name }
        let course: any Sendable = s.course.map { ["id": $0, "name": MadeUpPlanner.subjects(language)[$0] ?? "", "colour": "blue"] as JSON as any Sendable } ?? NSNull()
        return ["id": id, "mode": s.isReview ? "review" : "practice", "course_id": orNull(s.course), "course": course, "question_ids": s.ids, "attempts_count": s.attempts.count, "label": ["topic": orNull(topic), "topics": s.topics.count, "type": "mixed"] as JSON,
                "started_at": stamp(s.at), "finished_at": orNull(s.isFinished ? stamp(s.at.addingTimeInterval(600)) : nil), "last_activity_at": stamp(s.at), "closed": orNull(s.closed)]
    }
    /// What fits a set-up, from a query or a body.
    private func fitting(_ get: (String) -> String?, _ list: (String) -> [String]) -> [JSON] {
        let topics = list("topic_ids"), types = list("types"), tags = list("tags"), levels = list("difficulty"), missed = Set(sats.values.flatMap { $0.attempts.filter { $0.value["result"] as? String == "incorrect" }.keys })
        return questions.filter { q in
            let id = q["id"] as! String
            guard q["status"] as? String == "active", !(q["archived_at"] is String) else { return false }
            if let c = get("course_id"), q["course_id"] as? String != c { return false }
            if !topics.isEmpty, !topics.contains(q["topic_id"] as? String ?? "") { return false }
            if !types.isEmpty, !types.contains(q["type"] as! String) { return false }
            if !tags.isEmpty, Set(tags).isDisjoint(with: (q["tags"] as? [any Sendable] ?? []).compactMap { $0 as? String }) { return false }
            if !levels.isEmpty, !levels.contains((q["difficulty"] as? Int).map { String($0) } ?? "") { return false }
            if get("flagged") != nil, !(q["flagged_at"] is String) { return false }
            if get("past_paper") != nil, (q["past_papers"] as? [any Sendable] ?? []).isEmpty { return false }
            switch get("focus") { case "unanswered": return !history.contains(id); case "missed": return missed.contains(id); default: return true }
        }
    }
    private func start(_ ids: [String], isReview: Bool, course: String?, topics: [String] = []) -> String {
        made += 1; let id = "ps-new\(made)"; sats[id] = Sat(ids: ids, isReview: isReview, course: course, topics: topics, at: now()); return id
    }
    private func sessions(_ method: String, _ p: [String], _ q: [String: String], _ body: JSON) throws -> (Data, Int) {
        if p.count == 1, method == "GET" { return try say(sats.sorted { $0.value.at > $1.value.at }.map { row($0.key, $0.value) }) }
        if p.count == 1 {
            func words(_ v: (any Sendable)?) -> String? { (v as? String) ?? (v as? Int).map { String($0) } ?? (v as? Bool).map { $0 ? "1" : "0" } }
            let wanted = (body["question_ids"] as? [any Sendable] ?? []).compactMap { $0 as? String }
            let fits = wanted.isEmpty ? fitting({ words(body[$0]) }, { (body[$0] as? [any Sendable] ?? []).compactMap { words($0) } }).map { $0["id"] as! String } : wanted.filter { question($0) != nil }
            guard !fits.isEmpty else { return try no(422, "no_questions", w("No questions match.", "কোনো প্রশ্ন মিলছে না।", "لا توجد أسئلة مطابقة.")) }
            let id = start(Array(fits.prefix(body["count"] as? Int ?? 10)), isReview: false, course: body["course_id"] as? String, topics: (body["topic_ids"] as? [any Sendable] ?? []).compactMap { $0 as? String })
            return try say(whole(id, sats[id]!), 201)
        }
        if p[1] == "available" { return try say(["count": fitting({ q[$0] }, { n in q.filter { $0.key.hasPrefix(n + "[") }.map(\.value) }).count] as JSON) }
        guard var s = sats[p[1]] else { return try no(404, "not_found") }
        switch p.count > 2 ? p[2] : "" {
        case "reveal": guard p.count > 3, let q = question(p[3]) else { return try no(404, "not_found") }; s.shown.insert(p[3]); sats[p[1]] = s; return try say(q)
        case "finish": s.isFinished = true; sats[p[1]] = s; return try say(whole(p[1], s))
        case "discard": s.closed = "discarded"; sats[p[1]] = s; return try say(["id": p[1], "closed": "discarded"] as JSON)
        default: return try say(whole(p[1], s))
        }
    }
    private func attempts(_ body: JSON) throws -> (Data, Int) {
        let results = (body["attempts"] as? [any Sendable] ?? []).compactMap { $0 as? JSON }.map { a -> JSON in
            let id = a["id"] as? String ?? "", qid = a["question_id"] as? String ?? "", sid = a["practice_session_id"] as? String ?? "", response = a["response"] as? JSON ?? [:]
            guard let q = question(qid), q["status"] as? String == "active", var s = sats[sid] else { return ["id": id, "status": "rejected", "reason": "question_unavailable"] }
            var key: JSON = [:]; for k in Self.keys + ["calculation", "parts"] { key[k] = q[k] ?? NSNull() }
            if let old = s.attempts[qid], old["id"] as? String == id { return ["id": id, "status": "duplicate", "attempt": old, "feedback": key] }
            let result = mark(q, response), kind = s.isReview ? "review" : history.contains(qid) ? "repeat" : "fresh"
            let new = Self.attempt(id, qid, response, result: result ?? (response["rating"] as? String ?? "again"), isRated: result == nil, kind: kind, shown: result != nil && s.shown.contains(qid))
            s.attempts[qid] = new; sats[sid] = s; history.insert(qid); due.remove(qid)
            return ["id": id, "status": "applied", "attempt": new, "feedback": key]
        }
        return (try JSONSerialization.data(withJSONObject: ["results": results] as JSON), 200)
    }
    private func review(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        if p[0] == "mistakes" { return try say(questions.prefix(2).enumerated().map { i, q in ["misses": 3 - i, "last_missed_at": stamp(now().addingTimeInterval(-86_400)), "question": closed(q)] as JSON }) }
        if p.last == "leeches" { return try say(questions.dropFirst(3).prefix(1).map { ["lapses": 4, "repetitions": 9, "due_at": stamp(now()), "last_reviewed_at": stamp(now().addingTimeInterval(-86_400)), "question": $0] as JSON }) }
        if method == "POST" {
            guard !due.isEmpty else { return try no(422, "nothing_due") }
            let id = start(questions.compactMap { $0["id"] as? String }.filter { due.contains($0) }, isReview: true, course: nil); return try say(["id": id, "count": due.count] as JSON, 201)
        }
        return try say(["due": due.count, "oldest_due_at": orNull(due.isEmpty ? nil : stamp(now().addingTimeInterval(-180_000))), "next_due_at": orNull(isEmpty ? nil : stamp(now().addingTimeInterval(80_000))), "scheduled": isEmpty ? 0 : 20,
                        "today": ["date": "2026-12-29", "reviews_done": 4, "review_cap": isEmpty ? NSNull() as any Sendable : 20, "review_left": isEmpty ? NSNull() as any Sendable : 16, "new_done": 2, "new_cap": NSNull(), "new_left": NSNull()] as JSON,
                        "catch_up": NSNull(), "exam_pull": ["count": 0, "exam": NSNull()] as JSON, "leeches": isEmpty ? 0 : 1] as JSON)
    }

    // MARK: First questions

    private func starters(_ method: String, _ p: [String], _ body: JSON) throws -> (Data, Int) {
        let all: [(id: String, title: String, course: String, about: String)] = [
            ("sp1", w("Cells, first steps", "কোষ, প্রথম ধাপ", "الخلايا، الخطوات الأولى"), w("Biology", "জীববিজ্ঞান", "الأحياء"), w("Six short questions on the parts of a cell.", "কোষের অংশ নিয়ে ছয়টি ছোট প্রশ্ন।", "ستة أسئلة قصيرة عن أجزاء الخلية.")),
            ("sp2", w("Motion, first steps", "গতি, প্রথম ধাপ", "الحركة، الخطوات الأولى"), w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), w("Six short questions on speed and time.", "বেগ ও সময় নিয়ে ছয়টি ছোট প্রশ্ন।", "ستة أسئلة قصيرة عن السرعة والزمن."))]
        guard method == "POST", p.count == 3 else {
            return try say(all.map { ["id": $0.id, "title": $0.title, "course_name": $0.course, "description": $0.about, "attribution": w("A made-up open book", "একটি বানানো উন্মুক্ত বই", "كتاب مفتوح مختلق"), "licence": "CC BY 4.0", "questions": 6, "front": $0.id == "sp1", "levels": $0.id == "sp1" ? [String]() : ["hsc"], "added": packs[$0.id] != nil, "course_id": orNull(packs[$0.id])] as JSON })
        }
        guard let course = body["course_id"] as? String, all.contains(where: { $0.id == p[1] }) else { return try no(422, "validation_failed") }
        if packs[p[1]] == nil {
            packs[p[1]] = course
            for (i, q) in Self.bank(language).prefix(6).enumerated() { var q = q; q["id"] = "\(p[1])-\(i)"; q["course_id"] = course; q["topic_id"] = NSNull(); q["topic"] = NSNull(); q["course"] = ["id": course, "name": MadeUpPlanner.subjects(language)[course] ?? ""] as JSON; q["attempts_count"] = 0; questions.append(q) }
        }
        return try say(["added": 6, "pack_id": p[1], "course_id": course] as JSON)
    }

    // MARK: The bank

    private func bank(_ method: String, _ p: [String], _ q: [String: String], _ body: JSON) throws -> (Data, Int) {
        if p.count == 1, method == "GET" {
            let search = (q["q"] ?? "").lowercased(), status = q["status"] ?? "active"
            func fits(_ x: JSON) -> Bool {
                if status != "all", x["status"] as? String != status { return false }
                if q["include_archived"] == nil, x["archived_at"] is String { return false }
                if let c = q["course_id"], x["course_id"] as? String != c { return false }
                if let t = q["topic_id"], x["topic_id"] as? String != t { return false }
                if q["flagged"] != nil, !(x["flagged_at"] is String) { return false }
                return search.isEmpty || (x["stem"] as? String ?? "").lowercased().contains(search)
            }
            return try say(Array(questions.reversed()).filter { fits($0) })
        }
        if p.count == 1 {
            guard let stem = body["stem"] as? String, !stem.isEmpty, let course = body["course_id"] as? String else { return try no(422, "validation_failed", w("The question needs words and a subject.", "প্রশ্নে লেখা ও বিষয় লাগবে।", "يحتاج السؤال إلى نص ومادة.")) }
            made += 1; var x = Self.blank("q-new\(made)", course, language); fill(&x, body); questions.append(x); return try say(x, 201)
        }
        if p[1] == "export" { return try say(["filename": "made-up.csv", "mime": "text/csv", "content": "front,back\n", "exported": questions.count, "skipped": ["images": 1, "cases": 0] as JSON] as JSON) }
        switch p[1] {
        case "tags": return try say(["tags": [["tag": w("important", "গুরুত্বপূর্ণ", "مهم"), "questions": 2] as JSON]] as JSON)
        case "past-papers": return try say(["years": [["year": 2024, "questions": 1] as JSON]] as JSON)
        default: break
        }
        if p.count == 3, p[2] == "restore" { if let i = trash.firstIndex(where: { $0["id"] as? String == p[1] }) { questions.append(trash.remove(at: i)) }; return try say([:] as JSON) }
        guard let i = questions.firstIndex(where: { $0["id"] as? String == p[1] }) else { return try no(404, "not_found") }
        if p.count == 3 {
            switch (method, p[2]) {
            case ("POST", "flag"): questions[i]["flagged_at"] = stamp(now()); return try say(["id": p[1], "flagged_at": stamp(now())] as JSON)
            case ("DELETE", "flag"): questions[i]["flagged_at"] = NSNull(); return try say(["id": p[1], "flagged_at": NSNull()] as JSON)
            case ("POST", "retire"): questions[i]["status"] = "retired"
            case ("POST", "reinstate"): questions[i]["status"] = "active"
            case ("POST", "archive"): questions[i]["archived_at"] = stamp(now())
            case ("POST", "unarchive"): questions[i]["archived_at"] = NSNull()
            default: return try no(404, "not_found")
            }
            return try say(questions[i])
        }
        if method == "DELETE" { trash.append(questions.remove(at: i)); return (Data(), 204) }
        if method == "PUT" { fill(&questions[i], body); questions[i]["version"] = (questions[i]["version"] as? Int ?? 1) + 1 }
        return try say(questions[i])
    }
    private func fill(_ x: inout JSON, _ body: JSON) {
        for (k, v) in body where k != "course_id" && k != "key_correction" { x[k] = k == "pictures" ? pictures(v as? JSON ?? [:]) : v }
        if body["type"] as? String == "image_comparison", let sides = body["images"] as? [any Sendable] {
            let all = zip(["a", "b"], sides.compactMap { $0 as? JSON }).map { id, v -> JSON in ["id": id, "label": v["label"] ?? NSNull(), "image": orNull(images.first { $0["id"] as? String == v["image_id"] as? String })] }
            x["images"] = nil; x["media"] = ["kind": "comparison", "layout": body["layout"] ?? "side", "images": all] as JSON
            if body["variant"] as? String == "which" { x["options"] = [["id": "a", "text": "A"], ["id": "b", "text": "B"]] as [JSON] }
        }
        if let t = body["topic_id"] as? String { x["topic"] = MadeUpPlanner.topics(language).first { $0.id == t }.map { ["id": $0.id, "name": $0.name] as JSON as any Sendable } ?? NSNull() } else { x["topic"] = NSNull() }
        if let parts = body["parts"] as? [any Sendable] { x["parts"] = parts.enumerated().map { i, v -> JSON in var v = v as? JSON ?? [:]; v["id"] = String("abcdefgh".dropFirst(i).prefix(1)); return v } }
    }

    // MARK: The made-up questions

    static func blank(_ id: String, _ course: String, _ l: Int) -> JSON {
        ["id": id, "type": "single_best", "course_id": course, "topic_id": NSNull(), "course": ["id": course, "name": MadeUpPlanner.subjects(l)[course] ?? "", "colour": "blue"] as JSON, "topic": NSNull(), "status": "active", "provenance": "own", "past_papers": [JSON](), "flagged_at": NSNull(), "archived_at": NSNull(),
         "version": 1, "stem": "", "options": NSNull(), "correct_option_ids": NSNull(), "model_answer": NSNull(), "explanation": NSNull(), "mnemonic": NSNull(), "difficulty": NSNull(), "tags": [String](), "attempts_count": 0]
    }
    static func bank(_ l: Int) -> [JSON] {
        func t(_ s: String...) -> String { s[l] }
        func one(_ id: String, _ type: String, _ topic: String, _ stem: String, _ more: JSON = [:]) -> JSON {
            let found = MadeUpPlanner.topics(l).first { $0.id == topic }!
            var q = blank(id, found.course, l); q["type"] = type; q["topic_id"] = topic; q["topic"] = ["id": topic, "name": found.name] as JSON; q["stem"] = stem
            return q.merging(more) { $1 }
        }
        func options(_ all: [String]) -> [JSON] { zip(["a", "b", "c", "d", "e"], all).map { ["id": $0, "text": $1] } }
        var all: [JSON] = []
        all.append(one("oq1", "single_best", "t4", t("What makes most reactions faster?", "বেশির ভাগ বিক্রিয়া কিসে দ্রুত হয়?", "ما الذي يجعل معظم التفاعلات أسرع؟"), ["options": options([t("A higher temperature", "বেশি তাপমাত্রা", "حرارة أعلى"), t("Less surface", "কম পৃষ্ঠতল", "سطح أقل"), t("More dilution", "বেশি পাতলা দ্রবণ", "تخفيف أكثر")]), "correct_option_ids": ["a"], "explanation": t("Warmer particles meet more often and harder.", "উষ্ণ কণা বেশি বার ও বেশি জোরে ধাক্কা খায়।", "الجسيمات الأدفأ تتصادم أكثر وبقوة أكبر."), "difficulty": 2, "tags": [t("important", "গুরুত্বপূর্ণ", "مهم")], "flagged_at": "2026-12-20T08:00:00Z"]))
        all.append(one("oq2", "multiple_correct", "t4", t("What does a catalyst do? Choose all that are right.", "অনুঘটক কী করে? সব সঠিক উত্তর বাছুন।", "ماذا يفعل العامل الحفاز؟ اختر كل ما هو صحيح."), ["options": options([t("Speeds the reaction up", "বিক্রিয়া দ্রুত করে", "يسرّع التفاعل"), t("Is used up", "শেষ হয়ে যায়", "يُستهلك"), t("Lowers the energy needed", "দরকারি শক্তি কমায়", "يخفض الطاقة اللازمة")]), "correct_option_ids": ["a", "c"], "explanation": t("It gives the reaction an easier path and is there again at the end.", "এটি সহজ পথ দেয়, আর শেষে আগের মতোই থাকে।", "يوفر مسارًا أسهل ويبقى كما هو في النهاية.")]))
        all.append(one("oq3", "true_false", "t5", t("In a covalent bond atoms share electrons.", "সমযোজী বন্ধনে পরমাণু ইলেকট্রন ভাগ করে।", "في الرابطة التساهمية تتشارك الذرات الإلكترونات."), ["options": [["id": "true", "text": "True"] as JSON, ["id": "false", "text": "False"] as JSON], "correct_option_ids": ["true"]]))
        all.append(one("oq4", "flashcard", "t5", t("What holds sodium and chlorine together in salt?", "লবণে সোডিয়াম ও ক্লোরিন কিসে আটকে থাকে?", "ما الذي يربط الصوديوم والكلور في الملح؟"), ["model_answer": t("The pull between opposite charges.", "বিপরীত আধানের টান।", "التجاذب بين الشحنات المتضادة."), "attempts_count": 9]))
        all.append(one("oq5", "calculation", "t1", t("A wave has a frequency of 5 Hz and a length of 2 m. How fast is it?", "একটি তরঙ্গের কম্পাঙ্ক ৫ Hz ও দৈর্ঘ্য ২ m। এর বেগ কত?", "موجة ترددها 5 Hz وطولها 2 m. ما سرعتها؟"), ["calculation": ["answer": 10, "unit": "m/s", "tolerance": 0.1, "tolerance_type": "absolute"] as JSON, "explanation": t("Speed is frequency times length: 5 × 2 = 10.", "বেগ হলো কম্পাঙ্ক গুণ দৈর্ঘ্য: ৫ × ২ = ১০।", "السرعة هي التردد مضروبًا في الطول: 5 × 2 = 10."), "past_papers": [["label": t("Final exam", "ফাইনাল পরীক্ষা", "الامتحان النهائي"), "year": 2024] as JSON]]))
        all.append(one("oq6", "cloze", "t1", t("Sound travels {{c1::faster}} in water than in {{c2::air::a gas}}.", "শব্দ {{c2::বাতাসের::একটি গ্যাস}} চেয়ে পানিতে {{c1::দ্রুত}} চলে।", "ينتقل الصوت في الماء {{c1::أسرع}} منه في {{c2::الهواء::غاز}}."), ["model_answer": t("Sound travels {{c1::faster}} in water than in {{c2::air::a gas}}.", "শব্দ {{c2::বাতাসের::একটি গ্যাস}} চেয়ে পানিতে {{c1::দ্রুত}} চলে।", "ينتقل الصوت في الماء {{c1::أسرع}} منه في {{c2::الهواء::غاز}}.")]))
        all.append(one("oq7", "multiple_tf", "t2", t("Which is true of a convex lens?", "উত্তল লেন্সের ক্ষেত্রে কোনটি সত্য?", "ما الصحيح عن العدسة المحدبة؟"), ["options": options([t("It brings light together", "আলোকে একত্র করে", "تجمع الضوء"), t("It is thinner in the middle", "মাঝখানে পাতলা", "أرق في الوسط"), t("It can make things look larger", "জিনিস বড় দেখাতে পারে", "يمكنها تكبير الأشياء")]), "correct_option_ids": ["a", "c"], "marking": ["penalty": 0.25] as JSON]))
        all.append(one("oq8", "short_answer", "t2", t("Why does a straw look bent in a glass of water?", "পানির গ্লাসে নল বাঁকা দেখায় কেন?", "لماذا تبدو القشة منحنية في كوب ماء؟"), ["model_answer": t("Light changes direction when it goes from water into air.", "পানি থেকে বাতাসে যাওয়ার সময় আলো দিক বদলায়।", "يغير الضوء اتجاهه عند خروجه من الماء إلى الهواء.")]))
        let whyModel = t("The particles move faster and hit the wall harder and more often.", "কণাগুলো দ্রুত চলে, দেয়ালে বেশি জোরে ও বেশি বার ধাক্কা দেয়।", "تتحرك الجسيمات أسرع وتصطدم بالجدار بقوة أكبر ومرات أكثر.")
        let whyPoints = [t("Particles move faster", "কণা দ্রুত চলে", "تتحرك الجسيمات أسرع"), t("They hit harder", "বেশি জোরে ধাক্কা দেয়", "تصطدم بقوة أكبر"), t("They hit more often", "বেশি বার ধাক্কা দেয়", "تصطدم مرات أكثر")]
        let first: JSON = ["id": "a", "prompt": t("What happens to the pressure?", "চাপের কী হয়?", "ماذا يحدث للضغط؟"), "marks": 1, "model_answer": NSNull(), "points": [t("It rises", "বাড়ে", "يرتفع")]]
        let second: JSON = ["id": "b", "prompt": t("Explain why.", "কারণ ব্যাখ্যা করুন।", "اشرح السبب."), "marks": 3, "model_answer": whyModel, "points": whyPoints]
        all.append(one("oq9", "structured", "t3", t("A sealed bottle of air is left in the sun.", "বাতাস ভরা একটি বন্ধ বোতল রোদে রাখা হলো।", "تُركت زجاجة هواء مغلقة في الشمس."), ["marking": ["time_minutes": 8] as JSON, "parts": [first, second]]))
        all.append(one("oq10", "single_best", "t6", t("How long is the diameter of a circle with radius 3 cm?", "৩ cm ব্যাসার্ধের বৃত্তের ব্যাস কত?", "كم قطر دائرة نصف قطرها 3 cm؟"), ["options": options(["3 cm", "6 cm", "9 cm"]), "correct_option_ids": ["b"], "difficulty": 1]))
        all.append(one("oq11", "single_best", "t7", t("What is the slope of the line y = 2x + 1?", "y = 2x + 1 রেখার ঢাল কত?", "ما ميل المستقيم y = 2x + 1؟"), ["options": options(["1", "2", "−2"]), "correct_option_ids": ["b"]]))
        all.append(one("oq12", "single_best", "t1", t("What is the highest point of a wave called?", "তরঙ্গের সবচেয়ে উঁচু বিন্দুকে কী বলে?", "ماذا تسمى أعلى نقطة في الموجة؟"), ["options": options([t("Crest", "তরঙ্গশীর্ষ", "القمة"), t("Trough", "তরঙ্গপাদ", "القاع"), t("Middle", "মধ্যবিন্দু", "الوسط")]), "correct_option_ids": ["a"]]))
        let more: [(String, String, String, [String], String)] = [
            ("oq13", "t1", t("What is frequency counted in?", "কম্পাঙ্ক কোন এককে গোনা হয়?", "بأي وحدة يقاس التردد؟"), [t("Hertz", "হার্টজ", "هرتز"), t("Metre", "মিটার", "متر"), t("Second", "সেকেন্ড", "ثانية")], "a"),
            ("oq14", "t2", t("What does a flat mirror do with light?", "সমতল দর্পণ আলোকে কী করে?", "ماذا تفعل المرآة المستوية بالضوء؟"), [t("Swallows it", "শুষে নেয়", "تمتصه"), t("Sends it back", "ফিরিয়ে দেয়", "تعكسه"), t("Bends it into a circle", "বৃত্তে বাঁকায়", "تثنيه في دائرة")], "b"),
            ("oq15", "t6", t("How many degrees has a full circle?", "পূর্ণ বৃত্তে কত ডিগ্রি?", "كم درجة في الدائرة الكاملة؟"), ["180", "270", "360"], "c"),
            ("oq16", "t7", t("Where does y = 3x − 6 meet the x axis?", "y = 3x − 6 রেখা x অক্ষকে কোথায় ছেদ করে?", "أين يقطع y = 3x − 6 محور x؟"), ["x = 2", "x = 3", "x = 6"], "a")]
        for m in more { all.append(one(m.0, "single_best", m.1, m.2, ["options": options(m.3), "correct_option_ids": [m.4]])) }
        return all
    }
}

// MARK: Mock exams

extension MadeUpPractice {
    struct Mock {
        var id: String, title: String, ids: [String], minutes: Int, paper: JSON? = nil, course: String? = nil, status = "draft", started: Date? = nil, handedIn: Date? = nil, byClock = false
        var given: [String: JSON] = [:], log: [(from: Date, to: Date?)] = []
    }
    static func oldMock(_ now: Date) -> Mock {
        var m = Mock(id: "mx1", title: "Mock 1", ids: ["oq1", "oq2", "oq3", "oq5", "oq7", "oq10", "oq11", "oq12", "oq13", "oq14"], minutes: 20)
        m.status = "submitted"; m.started = now.addingTimeInterval(-90_000); m.handedIn = now.addingTimeInterval(-89_100)
        func put(_ id: String, _ picked: [String], _ seconds: Int, _ sure: String) { m.given[id] = ["selected": picked, "flagged": id == "oq5", "seconds": seconds, "confidence": sure] }
        put("oq1", ["a"], 40, "sure"); put("oq2", ["a"], 70, "unsure"); put("oq3", ["false"], 6, "sure"); put("oq5", ["2.5"], 95, "unsure"); put("oq10", ["b"], 30, "sure"); put("oq11", ["b"], 45, "guess"); put("oq12", ["a"], 25, "sure"); put("oq13", ["a"], 30, "sure")
        return m
    }
    private func sections(_ m: Mock) -> [JSON] { (m.paper?["sections"] as? [any Sendable] ?? []).compactMap { $0 as? JSON } }
    private func size(_ s: JSON) -> Int { (s["counts"] as? JSON ?? [:]).values.reduce(0) { $0 + ($1 as? Int ?? 0) } }
    private func whole(_ v: (any Sendable)?) -> Int { v as? Int ?? 0 }
    private func parts(_ m: Mock) -> [[String]] { var at = 0; return sections(m).map { s in let n = size(s); defer { at += n }; return Array(m.ids.dropFirst(at).prefix(n)) } }
    /// Where a paper is: its part, whether it rests, and when that ends. nil: it is over.
    private func place(_ m: inout Mock) -> (part: Int, rests: Bool, ends: Date)? {
        let all = sections(m), t = now()
        while true {
            let i = m.log.count - 1; guard i >= 0, i < all.count else { return nil }
            let end = m.log[i].from.addingTimeInterval(Double(whole(all[i]["minutes"]) * 60))
            if m.log[i].to == nil { if t <= end { return (i, false, end) }; m.log[i].to = end }
            if i == all.count - 1 { return nil }
            let rest = m.log[i].to!.addingTimeInterval(Double(whole(all[i]["break_minutes"]) * 60))
            if t < rest { return (i, true, rest) }
            m.log.append((from: rest, to: nil))
        }
    }
    private func end(_ m: Mock) -> Date? { m.started.map { $0.addingTimeInterval(Double(m.minutes * 60)) } }
    private func hand(_ m: inout Mock, byClock: Bool) { m.status = "submitted"; m.handedIn = now(); m.byClock = byClock }
    /// Moves a running exam on; time that is over hands it in.
    private func follow(_ m: inout Mock) { guard m.status == "running" else { return }; if m.paper != nil { if place(&m) == nil { hand(&m, byClock: true) } } else if let e = end(m), now() > e { hand(&m, byClock: true) } }

    private func graded(_ m: Mock) -> [JSON] {
        let penalty = Self.number(m.paper?["negative_marking"]) ?? 0, places = parts(m)
        return m.ids.compactMap { id in
            guard let q = question(id) else { return nil }
            var x = q; let g = m.given[id] ?? [:], picked = g["selected"] as? [any Sendable] ?? [], result = picked.isEmpty ? nil : mark(q, ["selected": picked])
            var most = 1.0, marks: Double = result == "correct" ? 1 : result == "partial" ? 0.5 : result == "incorrect" ? -penalty : 0
            if q["type"] as? String == "multiple_tf" {
                let ids = (q["options"] as? [any Sendable] ?? []).compactMap { ($0 as? JSON)?["id"] as? String }, right = (q["correct_option_ids"] as? [any Sendable] ?? []).compactMap { $0 as? String }, said = picked.compactMap { $0 as? String }
                let hits = ids.count { said.contains($0 + (right.contains($0) ? ":t" : ":f")) }; most = Double(ids.count); marks = Double(hits) - Double(said.count - hits) * penalty
            }
            x["selected"] = picked; x["flagged"] = g["flagged"] ?? false; x["seconds"] = g["seconds"] ?? NSNull(); x["confidence"] = g["confidence"] ?? NSNull()
            x["result"] = orNull(result); x["marks"] = marks; x["max_marks"] = most; x["withdrawn"] = q["status"] as? String == "retired"; x["section"] = places.firstIndex { $0.contains(id) } ?? 0
            return x
        }
    }
    private func tally(_ rows: [JSON]) -> JSON {
        func n(_ r: String) -> Int { rows.count { $0["result"] as? String == r } }
        let right = n("correct"), partly = n("partial"), wrong = n("incorrect"), marks: Double = rows.reduce(0.0) { $0 + (Self.number($1["marks"]) ?? 0) }, most: Double = rows.reduce(0.0) { $0 + (Self.number($1["max_marks"]) ?? 1) }
        return ["total": rows.count, "correct": right, "partial": partly, "incorrect": wrong, "unanswered": rows.count - right - partly - wrong, "points": Double(right) + Double(partly) / 2, "withdrawn": 0, "marks": max(0.0, marks), "max_marks": most]
    }
    private func debrief(_ rows: [JSON]) -> [JSON] {
        var all: [JSON] = []
        func ids(_ r: [JSON]) -> [String] { r.compactMap { $0["id"] as? String } }
        func line(_ key: String, _ r: [JSON], _ more: JSON = [:]) { if !r.isEmpty { let l: JSON = ["key": key, "question_ids": ids(r), "count": r.count]; all.append(l.merging(more) { $1 }) } }
        func lost(_ r: JSON) -> Double { (Self.number(r["max_marks"]) ?? 1) - (Self.number(r["marks"]) ?? 0) }
        let groups: [String: [JSON]] = Dictionary(grouping: rows) { $0["topic_id"] as? String ?? "" }
        var topics: [(id: String, set: [JSON], lost: Double)] = []
        for (id, set) in groups { let l: Double = set.reduce(0.0) { $0 + lost($1) }; if l > 0 { topics.append((id: id, set: set, lost: l)) } }
        topics.sort { $0.lost == $1.lost ? $0.id < $1.id : $0.lost > $1.lost }
        for t in topics.prefix(3) { let name = (t.set[0]["topic"] as? JSON)?["name"] as? String; line("topic_cost", t.set.filter { lost($0) > 0 }, ["topic_id": t.id, "name": orNull(name), "lost": t.lost]) }
        let times = rows.filter { $0["result"] is String }.compactMap { $0["seconds"] as? Int }.sorted()
        if times.count >= 3 { let usual = times[times.count / 2]; line("fast_wrong", rows.filter { r in r["result"] as? String == "incorrect" && (r["seconds"] as? Int).map { Double($0) < min(60, Double(usual) / 2) } == true }, ["median_seconds": usual]) }
        line("lucky_guesses", rows.filter { $0["confidence"] as? String == "guess" && $0["result"] as? String == "correct" })
        line("sure_wrong", rows.filter { $0["confidence"] as? String == "sure" && $0["result"] as? String == "incorrect" })
        let below = rows.filter { (Self.number($0["marks"]) ?? 0) < 0 }
        let taken: Double = below.reduce(0.0) { $0 - (Self.number($1["marks"]) ?? 0) }
        line("negative", below, ["marks": taken, "guesses": below.count { $0["confidence"] as? String == "guess" }])
        return all
    }

    private func summary(_ m: Mock) -> JSON {
        let course: any Sendable = m.course.map { ["id": $0, "name": MadeUpPlanner.subjects(language)[$0] ?? ""] as JSON as any Sendable } ?? NSNull()
        return ["id": m.id, "title": m.title, "course": course, "course_id": orNull(m.course), "paper": orNull(m.paper), "duration_minutes": m.minutes, "status": m.status, "started_at": orNull(m.started.map { stamp($0) }), "deadline_at": orNull(end(m).map { stamp($0) }),
                "submitted_at": orNull(m.handedIn.map { stamp($0) }), "auto_submitted": m.byClock, "question_count": m.ids.count, "server_now": stamp(now())]
    }
    private func show(_ m: Mock) -> JSON {
        var m = m, x = summary(m)
        var rows: [JSON] = m.status == "draft" ? [] : graded(m)
        if m.status == "running" { rows = rows.map { r in var c = closed(r); for k in ["result", "marks", "max_marks", "withdrawn"] { c[k] = nil }; return c } }
        x["questions"] = rows
        if m.paper != nil, m.status == "running", let p = place(&m) { x["sections"] = ["index": p.part, "phase": p.rests ? "break" : "running", "ends_at": stamp(p.ends)] as JSON }
        return x
    }
    /// What the server can mark, inside the chosen subject and chapters.
    private func pool(_ course: String?, _ topics: [String], _ onlyFlagged: Bool) -> [JSON] {
        let kinds = ["single_best", "multiple_correct", "true_false", "multiple_tf", "calculation"]
        return questions.filter { q in
            guard kinds.contains(q["type"] as? String ?? ""), q["status"] as? String == "active", !(q["archived_at"] is String) else { return false }
            if let course, q["course_id"] as? String != course { return false }
            if onlyFlagged, !(q["flagged_at"] is String) { return false }
            return topics.isEmpty || topics.contains(q["topic_id"] as? String ?? "")
        }
    }
    func mock(_ method: String, _ p: [String], _ q: [String: String], _ body: JSON) throws -> (Data, Int) {
        if p.count == 1, method == "GET" {
            for k in mocks.keys { follow(&mocks[k]!) }
            return try say(mocks.values.sorted { ($0.status == "submitted" ? 1 : 0, $1.id) < ($1.status == "submitted" ? 1 : 0, $0.id) }.map { m -> JSON in var x = summary(m); if m.status == "submitted" { x["score"] = tally(graded(m)) }; return x })
        }
        if p.count == 1 {
            let topics = (body["topic_ids"] as? [any Sendable] ?? []).compactMap { $0 as? String }, found = pool(body["course_id"] as? String, topics, body["flagged"] != nil)
            let few = w("A mock exam needs at least 10 questions the app can mark. Add more, or choose more chapters.", "মক পরীক্ষায় অন্তত ১০টি প্রশ্ন লাগে, যা অ্যাপ নিজে দেখতে পারে। আরও প্রশ্ন যোগ করুন বা আরও অধ্যায় বাছুন।", "يحتاج الاختبار التجريبي إلى 10 أسئلة على الأقل يستطيع التطبيق تصحيحها. أضف المزيد أو اختر فصولا أكثر.")
            var ids: [String] = [], minutes = whole(body["duration_minutes"]), paper: JSON? = nil
            if let given = body["paper"] as? JSON {
                paper = given
                for s in (given["sections"] as? [any Sendable] ?? []).compactMap({ $0 as? JSON }) {
                    minutes += whole(s["minutes"])
                    for (kind, n) in (s["counts"] as? JSON ?? [:]).sorted(by: { ($0.key == "any" ? 1 : 0, $0.key) < ($1.key == "any" ? 1 : 0, $1.key) }) {
                        let fit = found.filter { (kind == "any" || $0["type"] as? String == kind) && !ids.contains($0["id"] as! String) }.prefix(whole(n)).map { $0["id"] as! String }
                        if fit.count < whole(n) { return try no(422, "not_enough_questions", few) }
                        ids += fit
                    }
                }
            } else { ids = found.prefix(whole(body["count"])).map { $0["id"] as! String } }
            guard ids.count >= 10 else { return try no(422, "not_enough_questions", few) }
            made += 1; let m = Mock(id: "mx-new\(made)", title: body["title"] as? String ?? w("Mock exam", "মক পরীক্ষা", "اختبار تجريبي"), ids: ids, minutes: minutes, paper: paper, course: body["course_id"] as? String)
            mocks[m.id] = m; return try say(show(m), 201)
        }
        if p[1] == "available" { return try say(["count": pool(q["course_id"], q.filter { $0.key.hasPrefix("topic_ids[") }.map(\.value), q["flagged"] != nil).count] as JSON) }
        guard var m = mocks[p[1]] else { return try no(404, "not_found") }
        follow(&m); mocks[m.id] = m
        switch p.count > 2 ? p[2] : "" {
        case "start": if m.status == "draft" { m.status = "running"; m.started = now(); if m.paper != nil { m.log = [(from: now(), to: nil)] } }
        case "submit": if m.status == "draft" { return try no(409, "exam_not_running") }; if m.status == "running" { hand(&m, byClock: false) }
        case "next-section":
            guard m.status == "running", m.paper != nil else { return try no(409, "exam_not_running") }
            if let at = place(&m) { if at.rests { m.log.append((from: now(), to: nil)) } else { m.log[at.part].to = now(); if place(&m) == nil { hand(&m, byClock: false) } } }
        case "responses":
            guard p.count > 3, m.ids.contains(p[3]) else { return try no(404, "not_found") }
            guard m.status == "running" else { return try no(409, "exam_not_running") }
            if m.paper != nil, let at = place(&m), at.rests || !parts(m)[at.part].contains(p[3]) { return try no(409, "section_closed") }
            m.given[p[3], default: [:]].merge(body) { $1 }; mocks[m.id] = m; return try say(["question_id": p[3]] as JSON)
        case "analysis":
            guard m.status == "submitted" else { return try no(409, "exam_not_submitted") }
            let rows = graded(m), groups = Dictionary(grouping: rows) { $0["topic_id"] as? String ?? "" }
            let topics: [JSON] = groups.sorted { $0.key < $1.key }.map { id, set in var x = tally(set); x["topic_id"] = id; x["name"] = orNull((set[0]["topic"] as? JSON)?["name"] as? String); return x }
            let used = m.started.map { Int((m.handedIn ?? now()).timeIntervalSince($0)) } ?? 0
            let more: JSON = ["score": tally(rows), "negative_marking": Self.number(m.paper?["negative_marking"]) ?? 0, "debrief": debrief(rows), "by_topic": topics, "time_used_seconds": min(used, m.minutes * 60), "time_allowed_seconds": m.minutes * 60, "questions": rows]
            return try say(summary(m).merging(more) { $1 })
        default: break
        }
        mocks[m.id] = m; return try say(show(m))
    }
}
