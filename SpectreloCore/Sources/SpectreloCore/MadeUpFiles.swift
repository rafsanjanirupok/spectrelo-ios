import Foundation

/// The student's own files as the server answers them, on this phone only: for pictures and tests.
public actor MadeUpFiles {
    private typealias JSON = [String: any Sendable]
    private struct File { var cfi: String?, part = 0.0; var id: String, title: String, kind = "pdf", pages = 12, page: Int? = nil, status = "ready", failure: String? = nil, course: String? = nil, marks: [String: Int] = [:], isGone = false, isAway = false, link: String? = nil }
    private var files: [File], pdf: [String: Data] = [:], made = 0
    /// Words marked in a file, as the server keeps them.
    private var lights: [String: [JSON]] = [:]
    private let language: String
    private var freeOnes: [String: String] = [:]
    /// A deleted file, and the subjects it was the syllabus of.
    private var syllabusOf: [String: [String]] = [:]
    /// What was read from the scanned pages, by page.
    private var scanned: [Int: JSON] = [:]
    public init(language: String = "en") {
        self.language = language
        func w(_ en: String, _ bn: String, _ ar: String) -> String { language == "bn" ? bn : language == "ar" ? ar : en }
        files = [File(id: "own1", title: w("My notes on waves", "তরঙ্গ নিয়ে আমার নোট", "ملاحظاتي عن الموجات"), pages: 18, page: 7, course: "Physics", marks: ["m1": 3]),
                 File(id: "own2", title: w("Class sheet, week 4", "ক্লাসের শিট, সপ্তাহ ৪", "ورقة الصف، الأسبوع 4"), pages: 4),
                 File(id: "own3", title: w("A locked file", "একটি তালাবদ্ধ ফাইল", "ملف مقفل"), failure: "password_protected"),
                 File(id: "own-scan", title: w("A scanned sheet", "একটি স্ক্যান করা শিট", "ورقة ممسوحة ضوئيًا"), pages: 3),
                 File(id: "own4", title: w("A made-up novel", "একটি কাল্পনিক উপন্যাস", "رواية مُختلَقة"), kind: "epub"),
                 File(id: "own-syl", title: w("Chemistry syllabus", "রসায়নের সিলেবাস", "منهج الكيمياء"), pages: 3, course: "Chemistry")]
    }
    public nonisolated func api(language: String = "en") -> API {
        API(language: language, transport: { try await self.answer($0, body: $0.httpBody ?? Data()) }, uploader: { r, file, tell in
            for i in 1...8 { try await Task.sleep(for: .milliseconds(120)); tell(Double(i) / 8) }
            return try await self.answer(r, body: Data(contentsOf: file))
        })
    }
    private func show(_ f: File) -> JSON {
        var j: JSON = ["id": f.id, "title": f.title, "kind": f.kind, "opens_externally": f.kind == "link", "current_version": 1, "created_at": "2026-12-20T10:00:00.000000Z", "updated_at": "2026-12-28T10:00:00.000000Z"]
        if f.kind != "link" { j["current"] = ["id": "v-\(f.id)", "version": 1, "mime": "application/pdf", "bytes": data(f).count, "page_count": f.pages, "status": f.status, "failure_code": f.failure ?? NSNull(), "has_text_layer": f.id != "own-scan", "metadata": (scanned.isEmpty || f.id != "own-scan" ? [String]() : ["ocr": ["pages": scanned.count] as JSON] as JSON) as any Sendable, "created_at": "2026-12-20T10:00:00.000000Z"] as JSON } else { j["origin_url"] = f.link }
        if f.isAway { j["archived_at"] = "2026-12-31T10:00:00Z" }
        if f.kind == "link" { j["origin_url"] = f.link ?? "" }
        if let c = f.course { j["course"] = ["id": c == "Physics" ? "o1" : c == "Chemistry" ? "o2" : "c", "name": c, "colour": "blue"] as JSON }
        if let p = f.page { j["position"] = ["source_version_id": "v-\(f.id)", "page": p, "progress": Double(p) / Double(f.pages), "updated_at": "2026-12-28T10:00:00.000000Z"] as JSON }
        if let c = f.cfi { j["position"] = ["source_version_id": "v-\(f.id)", "cfi": c, "progress": f.part, "updated_at": "2026-12-28T10:00:00.000000Z"] as JSON }
        return j
    }
    private func data(_ f: File) -> Data { if let d = pdf[f.id] { return d }; let d = f.kind == "pdf" ? MadeUpBook.pdf(title: f.title, pages: f.pages, password: f.failure == "password_protected" ? "1234" : nil) : f.kind == "epub" ? MadeUpEpub.book(f.title, language) : Data(); pdf[f.id] = d; return d }
    private func say(_ j: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": j]), status) }

    func answer(_ r: URLRequest, body: Data) throws -> (Data, Int) {
        let path = (r.url?.path() ?? "").components(separatedBy: "/api/v1/").last ?? "", p = path.split(separator: "/").map(String.init), way = r.httpMethod ?? "GET"
        let said = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        if p.first == "annotations", way == "DELETE" { for i in files.indices { files[i].marks[p[1]] = nil }; for k in lights.keys { lights[k]?.removeAll { $0["id"] as? String == p[1] } }; return (Data(), 204) }
        if p.first == "annotations" { for k in lights.keys { for i in lights[k]!.indices where lights[k]![i]["id"] as? String == p[1] { lights[k]![i]["colour"] = said["colour"] as? String } }; return try say(["id": p[1]]) }
        if p.first == "reading-sessions" { return try say(["id": p.last ?? ""]) }
        if p.first == "notes" || p.first == "doubts" { return try say(["id": said["id"] as? String ?? ""], 201) }
        if p.count >= 5, p[0] == "sources", p[4] == "ocr" {
            if way == "PUT" { for one in said["pages"] as? [[String: Any]] ?? [] { if let n = one["page"] as? Int { scanned[n] = ["page": n, "origin": "ocr", "text": one["text"] as? String ?? "", "reviewed": true, "chars": (one["text"] as? String ?? "").count] } } }
            if way == "DELETE", let n = p.last.flatMap({ Int($0) }) { scanned[n] = nil }
            if way == "GET", p.count == 7, let n = Int(p[6]) { return scanned[n] == nil ? (Data(), 404) : try say(scanned[n]!) }
            return try say(["page_count": 3, "eligible": true, "pages": scanned.keys.sorted().map { scanned[$0]! }] as JSON)
        }
        if p.first == "catalog" {
            func w(_ en: String, _ bn: String, _ ar: String) -> String { language == "bn" ? bn : language == "ar" ? ar : en }
            let title = w("A small free reader", "একটি ছোট ফ্রি পাঠ", "كتاب قراءة مجاني صغير")
            if p.count == 3 {
                if freeOnes[p[1]] == nil { freeOnes[p[1]] = "own-free"; files.insert(File(id: "own-free", title: title, kind: "epub", pages: 3), at: 0) }
                guard let f = files.first(where: { $0.id == freeOnes[p[1]] }) else { return (Data(), 404) }
                return try say(show(f), 201)
            }
            var one: JSON = ["id": "free1", "title": title, "author": w("Made up", "কাল্পনিক", "مُختلَق"), "kind": "epub", "licence": "CC BY 4.0", "licence_url": "https://creativecommons.org/licenses/by/4.0/", "source_url": "https://example.org/reader"]
            one["description"] = w("Three short chapters, made up for this app.", "এই অ্যাপের জন্য বানানো তিনটি ছোট অধ্যায়।", "ثلاثة فصول قصيرة أُعدّت لهذا التطبيق.")
            one["current"] = ["bytes": 5200, "page_count": 3] as JSON
            one["library_source_id"] = freeOnes["free1"]
            return try say([one])
        }
        guard p.first == "sources" else { return (Data(), 404) }
        if p.count == 1 {
            guard way == "POST" else { let all = r.url?.query()?.contains("include_archived=1") == true; return try say(files.filter { !$0.isGone && (all || !$0.isAway) }.map(show)) }
            made += 1; let text = String(decoding: body.prefix(2000), as: UTF8.self), title = text.firstMatch(of: /name="title"\r\n\r\n(.*)\r\n/).map { String($0.1) } ?? "New file"
            files.insert(File(id: "new\(made)", title: title, pages: 6), at: 0)
            if text.contains("name=\"syllabus\""), let c = text.firstMatch(of: /name="course_id"\r\n\r\n(.*)\r\n/) { MadeUpSyllabi[course: String(c.1)] = (files[0].id, title) }
            return try say(show(files[0]), 201)
        }
        if p[1] == "link" { made += 1; files.insert(File(id: "link\(made)", title: said["title"] as? String ?? "", kind: "link", link: said["url"] as? String), at: 0); return try say(show(files[0]), 201) }
        guard let i = files.firstIndex(where: { $0.id == p[1] }) else { return (Data(), 404) }
        switch (way, p.dropFirst(2).first) {
        case ("PATCH", nil): files[i].title = said["title"] as? String ?? files[i].title; if let c = said["course_id"] { files[i].course = c as? String == "o1" ? "Physics" : c is String ? "Chemistry" : nil }; return try say(show(files[i]))
        case ("DELETE", nil): files[i].isGone = true; syllabusOf[p[1]] = MadeUpSyllabi.drop(file: p[1]); return (Data(), 204)
        case ("POST", "archive"): files[i].isAway = true; return try say(["ok": true])
        case ("POST", "unarchive"): files[i].isAway = false; return try say(["ok": true])
        case ("POST", "restore"): files[i].isGone = false; for c in syllabusOf.removeValue(forKey: p[1]) ?? [] { MadeUpSyllabi[course: c] = (p[1], files[i].title) }; return try say(["ok": true])
        case ("GET", "sections"): return try say((1...3).map { ["page": $0, "title": "\($0)", "anchor": "part\($0).xhtml"] as JSON })
        case ("PUT", "position"):
            files[i].page = said["page"] as? Int; files[i].cfi = said["cfi"] as? String; files[i].part = said["progress"] as? Double ?? 0; return try say(["page": files[i].page ?? 1])
        case ("GET", "annotations"):
            let pages = files[i].marks.map { ["id": $0.key, "kind": "bookmark", "page": $0.value, "source_version_id": "v-\(p[1])"] as JSON }
            return try say(pages + (lights[p[1]] ?? []))
        case ("POST", "annotations") where said["kind"] as? String == "highlight":
            made += 1
            var new: JSON = ["id": "l-\(made)", "kind": "highlight", "page": said["page"] as? Int ?? 1, "source_version_id": "v-\(p[1])"]
            new["colour"] = said["colour"] as? String ?? "yellow"
            new["cfi"] = said["cfi"] as? String
            if said["cfi"] != nil { new["page"] = nil }
            new["quote"] = said["quote"] as? String ?? ""
            new["rects"] = said["rects"] as? [[Double]] ?? []
            new["note_id"] = said["note_id"] as? String
            new["doubt_id"] = said["doubt_id"] as? String
            lights[p[1], default: []].append(new)
            return try say(new, 201)
        case ("POST", "reanchor"): return try say(["moved": 0, "unmatched": 0, "ambiguous": 0])
        case ("POST", "annotations") where said["cfi"] != nil:
            made += 1; let new: JSON = ["id": "b-\(made)", "kind": "bookmark", "cfi": said["cfi"] as? String ?? "", "source_version_id": "v-\(p[1])"]
            lights[p[1], default: []].append(new); return try say(new, 201)
        case ("POST", "annotations"): made += 1; files[i].marks["m-\(made)"] = said["page"] as? Int; return try say(["id": "m-\(made)", "kind": "bookmark", "page": said["page"] as? Int ?? 1, "source_version_id": "v-\(p[1])"] as JSON, 201)
        case ("GET", "search"): return try (JSONSerialization.data(withJSONObject: ["data": [["page": 2, "snippet": "made-up words on this page"]], "total": 1, "truncated": false]), 200)
        case ("POST", "versions"): files[i].pages = 6; pdf[p[1]] = nil; return try say(show(files[i]), 201)
        case ("GET", "versions"):
            let d = data(files[i]), ends = (r.value(forHTTPHeaderField: "Range") ?? "").dropFirst(6).split(separator: "-").compactMap { Int($0) }
            return ends.count == 2 && ends[0] < d.count ? (d.subdata(in: ends[0]..<min(d.count, ends[1] + 1)), 206) : (d, 200)
        default: return (Data(), 404)
        }
    }
}
