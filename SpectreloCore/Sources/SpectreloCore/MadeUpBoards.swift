import Foundation

/// Two made-up leaderboards: the chapter exams' own over every time there is, and one that only who took part may see. The names are invented.
extension MadeUpExams {
    private static let boardIDs = ["engineering-mcq", "free-bn"]
    private func line(_ id: String) -> JSON {
        let mine = sat.filter { $0.done != nil && $0.retry == nil && (id == "free-bn" ? $0.bank?.isFree == true : $0.bank == nil) }, points = mine.reduce(0) { $0 + $1.points }, isOwn = id == "engineering-mcq"
        let seconds = mine.reduce(0) { $0 + max(0, Int($1.done!.timeIntervalSince($1.started))) }, me: JSON = ["points": points, "place": points > 0 ? 4 as any Sendable : NSNull(), "seconds": points > 0 ? seconds as any Sendable : NSNull()]
        let names: JSON = isOwn ? ["en": "Chapter exams", "bn": "অধ্যায়ভিত্তিক পরীক্ষা", "ar": "اختبارات الفصول"] : ["en": "A made-up bank", "bn": "একটি কাল্পনিক প্রশ্নব্যাংক", "ar": "بنك أسئلة مختلق"]
        let parts: [JSON] = [["key": "physics", "title": "পদার্থবিজ্ঞান", "title_en": "Physics"], ["key": "chemistry", "title": "রসায়ন", "title_en": "Chemistry"]]
        return ["key": id, "kind": isOwn ? "chapters" : "a sort from next year", "name": names, "subjects": isOwn ? parts : [JSON](), "chapters": isOwn, "periods": isOwn ? ["hour", "day", "week", "month", "all"] : ["week"], "opens_with": "week",
                "sees": isOwn || !mine.isEmpty, "me": me]
    }
    func boards(_ p: [String], _ q: [String: String]) throws -> (Data, Int) {
        guard let id = p.first else { return (try JSONSerialization.data(withJSONObject: ["data": Self.boardIDs.map(line), "meta": ["admin": false] as JSON] as JSON), 200) }
        guard Self.boardIDs.contains(id) else { return try no(404, "not_found") }
        var b = line(id); let open = b["periods"] as? [String] ?? [], period = q["period"].flatMap { open.contains($0) ? $0 : nil } ?? "week", me = b["me"] as? JSON ?? [:], mine = me["points"] as? Int ?? 0, t = now()
        let more = ["hour": 2, "day": 6, "week": 31, "month": 74, "all": 210][period] ?? 31
        var rows: [JSON] = []
        for (i, r) in [("Tara", more), (nil, more / 2 + 3), ("Noor", more / 4 + 2)].enumerated() { rows.append(["place": i + 1, "name": r.0.map { $0 as any Sendable } ?? NSNull(), "points": mine + r.1, "seconds": 900 + 1_400 * (3 - i), "me": false]) }
        if mine > 0 { rows.append(["place": 4, "name": showsName ? words(["en": "You", "bn": "আপনি", "ar": "أنت"]) as any Sendable : NSNull(), "points": mine, "seconds": me["seconds"] ?? NSNull(), "me": true]) }
        let left: [String: Double] = ["hour": 1_200, "day": 30_000, "week": 3 * 86_400, "month": 12 * 86_400]
        b["period"] = period; b["now"] = stamp(t); b["until"] = left[period].map { stamp(t.addingTimeInterval($0)) as any Sendable } ?? NSNull(); b["admin"] = false; b["show_name"] = showsName
        b["rows"] = b["sees"] as? Bool == true ? rows : [JSON]()
        return try say(b)
    }
}
