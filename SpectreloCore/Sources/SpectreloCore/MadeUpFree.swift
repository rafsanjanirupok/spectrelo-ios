import Foundation

/// A made-up free bank: a few questions written for this app only, in a Bangla and an English version. Closed unless it is asked for.
extension MadeUpExams {
    static let freeSubjects = [("fphy1", "Physics 1st Paper", "পদার্থবিজ্ঞান ১ম পত্র"), ("fphy2", "Physics 2nd Paper", "পদার্থবিজ্ঞান ২য় পত্র"), ("fchem1", "Chemistry 1st Paper", "রসায়ন ১ম পত্র"), ("ephy1", "Physics 1st Paper", "পদার্থবিজ্ঞান ১ম পত্র")]
    static let freeChapters: [(id: String, paper: String, number: Int, en: String, bn: String)] = [
        ("fb1", "fphy1", 1, "Vectors", "ভেক্টর"), ("fb2", "fphy1", 2, "Motion in a line", "সরলরেখায় গতি"), ("fb3", "fphy2", 1, "Heat", "তাপ"), ("fb4", "fchem1", 1, "Laboratory safety", "ল্যাবরেটরির নিরাপত্তা"), ("fe1", "ephy1", 1, "Vectors", "ভেক্টর"),
    ]
    private static let table = "একটি গাড়ির বেগ নিচের ছকে দেওয়া আছে।\n| সময় $t$ | বেগ $|v|$ |\n|---|---|\n| $0\\,\\mathrm s$ | $0$ |\n| $2\\,\\mathrm s$ | $10\\,\\mathrm{m\\,s^{-1}}$ |\n| $4\\,\\mathrm s$ | $20\\,\\mathrm{m\\,s^{-1}}$ |\nত্বরণ কত?"
    static let freeItems: [Item] = [
        m("fq1", "fb2", table, ["$2\\,\\mathrm{m\\,s^{-2}}$", "$5\\,\\mathrm{m\\,s^{-2}}$", "$10\\,\\mathrm{m\\,s^{-2}}$", "$20\\,\\mathrm{m\\,s^{-2}}$"], 1, "$a=\\dfrac{20}{4}=5$", InBank(note: "ছকে বেগ সমান হারে বাড়ছে, তাই যেকোনো দুটি সারি নিলেই চলে।")),
        m("fq2", "fb1", "একক ভেক্টরের মান কত?", ["$0$", "$1$", "$2$", "অসীম"], 1, "একক ভেক্টরের মান $1$।"),
        m("fq3", "fb1", "কোনটি ভেক্টর রাশি?", ["ভর", "সময়", "সরণ", "তাপমাত্রা"], 2, "সরণের মান ও দিক দুটিই আছে।"),
        m("fq4", "fb3", "পানি কত ডিগ্রি সেলসিয়াসে জমে?", ["$0$", "$4$", "$37$", "$100$"], 0, "স্বাভাবিক চাপে $0$ ডিগ্রিতে।"),
        m("fq5", "fb4", "ল্যাবরেটরিতে চোখ বাঁচাতে কী পরা হয়?", ["চশমা", "ঘড়ি", "আংটি", "টুপি"], 0, "নিরাপত্তা চশমা চোখকে ছিটে আসা তরল থেকে বাঁচায়।"),
        m("fe1q", "fe1", "Which one is a vector?", ["Mass", "Time", "Displacement", "Temperature"], 2, "Displacement has a size and a direction."),
        m("fc1", "fb1", "একজন ছাত্র $3\\,\\mathrm m$ পূর্বে ও $4\\,\\mathrm m$ উত্তরে যায়।", [], 0, "", InBank(parts: [("ক", nil, "সরণ কী?", "নির্দিষ্ট দিকে অবস্থানের পরিবর্তন।"), ("খ", nil, "সরণের মান বের করো।", "$\\sqrt{3^2+4^2}=5\\,\\mathrm m$")])),
        m("fc2", "fb2", "একটি গাড়ি স্থির অবস্থা থেকে চলা শুরু করে।", [], 0, "", InBank(parts: [("ক", 1, "ত্বরণ কী?", "বেগ বদলের হার।"), ("খ", nil, "লেখচিত্রটি আঁকো।", "মূলবিন্দু দিয়ে যাওয়া একটি সরলরেখা।")])),
    ]
    private static let freePapers: [(id: String, bank: String, subject: String, paper: Int, number: Int, name: String, mcq: [String], cq: [String], isFull: Bool)] = [
        ("fp1", "free-bn", "phy", 1, 1, "Made-up term exam 2025", ["fq2", "fq3", "fq1"], ["fc1", "fc2"], true), ("fp2", "free-bn", "phy", 1, 2, "Made-up quiz 2024", ["fq2"], [], false), ("fp3", "free-en", "phy", 1, 1, "Made-up quiz 2025", ["fe1q"], [], false),
    ]
    private func label(_ p: String) -> JSON { let p = Self.freePapers.first { $0.id == p }!; return ["id": p.id, "subject": p.subject, "paper": p.paper, "number": p.number, "year": 2025, "name": p.name, "held_on": NSNull()] }
    /// What a free exam's line has more. Without any marks there is no score.
    func freeRow(_ s: Sat) -> JSON {
        let b = s.bank!, said = b.checks.values.flatMap(\.self).compactMap(\.self), parts = s.items.flatMap { item($0).bank!.parts }
        var r: JSON = ["title": NSNull(), "language": s.chapter == "fe1" ? "en" : "bn", "paper": b.paper.map { label($0) as any Sendable } ?? NSNull(), "checks": NSNull()]
        if b.isWritten, parts.contains(where: { $0.marks == nil }) { r["checks"] = ["right": said.count { $0 == "right" }, "partly": said.count { $0 == "partly" }, "wrong": said.count { $0 == "wrong" }] as JSON }
        if b.isWritten, !parts.contains(where: { $0.marks != nil }) { r["score"] = NSNull(); r["percentage"] = NSNull() }
        return r
    }

    /// `path` without "free-bank" in front.
    func free(_ method: String, _ path: [String], _ query: [String: String], _ body: [String: Any]) throws -> (Data, Int) {
        let mine = sat.filter { $0.bank?.isFree == true }, running = mine.first { $0.done == nil }
        func page(_ rows: [JSON]) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": rows, "meta": ["page": 1, "has_more": false] as JSON]), 200) }
        func best(_ of: (Sat) -> Bool) -> any Sendable { mine.filter { $0.done != nil && of($0) }.compactMap { rowOfBank($0)["percentage"] as? Int }.max().map { $0 as any Sendable } ?? NSNull() }
        func bank(_ id: String, _ language: String, _ keys: [String]) -> JSON {
            let subjects = Self.freeSubjects.filter { keys.contains($0.0) }.map { s -> JSON in
                let all = Self.freeChapters.filter { $0.paper == s.0 }.map { c -> JSON in
                    let q = Self.freeItems.filter { $0.chapter == c.id }
                    return ["id": c.id, "number": c.number, "title": c.bn, "title_en": c.en, "mcq": q.count { $0.bank!.parts.isEmpty }, "cq": q.count { !$0.bank!.parts.isEmpty }, "best": best { $0.bank!.chapters == [c.id] && !$0.bank!.isWritten }]
                }
                return ["key": s.0, "title": s.2, "title_en": s.1, "chapters": all]
            }
            return ["id": id, "language": language, "counts": ["mcq": 5, "cq": 2, "chapters": 4, "papers": 2] as JSON, "subjects": subjects]
        }
        switch (method, path.first, path.count) {
        case ("GET", nil, _):
            let banks = isFreeOpen ? [bank("free-bn", "bn", ["fphy1", "fphy2", "fchem1"]), bank("free-en", "en", ["ephy1"])] : []
            return try say(["server_now": stamp(now()), "name": ["en": "Open question bank", "bn": "উন্মুক্ত প্রশ্নব্যাংক", "ar": "بنك أسئلة مفتوح"], "about": ["en": "Made-up questions, to look at the pages.", "bn": "পাতাগুলো দেখার জন্য বানানো প্রশ্ন।", "ar": "أسئلة مصطنعة لمعاينة الصفحات."],
                            "running": running.map { rowOfBank($0) as any Sendable } ?? NSNull(), "most": ["mcq": 100, "cq": 10], "start_with": isFreeOpen ? (bangla ? "free-bn" : "free-en") as any Sendable : NSNull(), "banks": banks] as JSON)
        case ("GET", "exams", 1): return try page(mine.filter { $0.done != nil && $0.bank!.isWritten == (query["kind"] == "cq") }.sorted { $0.done! > $1.done! }.map(rowOfBank))
        case ("GET", "bookmarks", 1):
            let met = Set(mine.filter { $0.done != nil }.flatMap(\.items))
            return try page(Self.freeItems.filter { saved.contains($0.id) }.reversed().map { q in questionOfBank(q, open: met.contains(q.id), nil).merging(["chapter": bankChapter(q.chapter), "bank": "free"]) { a, _ in a } })
        case ("GET", let id?, 2) where path[1] == "papers":
            return try say(Self.freePapers.filter { $0.bank == id && $0.subject == query["subject"] }.map { p -> JSON in
                func half(_ items: [String], _ isWritten: Bool) -> any Sendable {
                    guard !items.isEmpty else { return NSNull() }
                    let done = mine.filter { $0.done != nil && $0.bank!.paper == p.id && $0.bank!.isWritten == isWritten }
                    return ["questions": items.count, "hidden": p.isFull && !isWritten ? 1 : 0, "minutes": isWritten ? 20 : items.count, "taken": done.count, "best": best { $0.bank!.paper == p.id && $0.bank!.isWritten == isWritten }, "last_id": done.last.map { $0.id as any Sendable } ?? NSNull()] as JSON
                }
                return label(p.id).merging(["size": p.isFull ? "full" : "short", "mcq": half(p.mcq, false), "cq": half(p.cq, true)] as JSON) { a, _ in a }
            })
        case ("POST", "exams", 1):
            guard isFreeOpen else { return try no(404, "not_found") }
            if let running { return try no(409, "attempt_running", ["attempt_id": running.id]) }
            let isWritten = body["kind"] as? String == "cq", p = Self.freePapers.first { $0.id == body["paper_id"] as? String }, asked = body["chapter_ids"] as? [String] ?? []
            let items = p.map { isWritten ? $0.cq : $0.mcq } ?? Array(Self.freeItems.filter { asked.contains($0.chapter) && $0.bank!.parts.isEmpty != isWritten }.map(\.id).prefix(body["count"] as? Int ?? (isWritten ? 1 : 25)))
            guard !items.isEmpty else { return try no(422, "nothing_to_ask") }
            let chapters = p == nil ? asked : Self.freeChapters.map(\.id).filter { c in items.contains { item($0).chapter == c } }
            sat.append(Sat(id: "f\(sat.count)", chapter: chapters[0], retry: nil, items: items, started: now(), deadline: now() + Double((isWritten ? 20 : items.count) * 60), bank: BankSat(set: nil, chapters: chapters, isWritten: isWritten, isFree: true, paper: p?.id)))
            return try say(wholeOfBank(sat[sat.count - 1]), 201)
        default: return try no(404, "not_found")
        }
    }
}
