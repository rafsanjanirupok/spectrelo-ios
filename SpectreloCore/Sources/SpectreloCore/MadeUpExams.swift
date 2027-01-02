import CoreGraphics
import CoreText
import Foundation
import ImageIO

/// A made-up server for the pictures, the tests and a guest: it answers as the real one does, from questions written for this app
/// only. Nothing leaves the phone, and nothing here is a real question.
public actor MadeUpExams {
    struct Item { let id: String, chapter: String, stem: [String: String], options: [[String: String]], answer: Int, why: [String: String], source: String?, figure: Bool; var bank: InBank? = nil }
    struct Sat { let id: String, chapter: String, retry: [String: any Sendable]?, items: [String]; var started: Date, deadline: Date, paused: Date? = nil, done: Date? = nil, isAutomatic = false, answers: [String: Int] = [:], points = 0, bank: BankSat? = nil, seconds: [String: Int] = [:] }
    var sat: [Sat] = [], saved: Set<String> = ["q2", "q9", "bq2", "fq2"], showsName = false
    let bangla: Bool, now: @Sendable () -> Date
    /// The free bank is closed until the server opens it.
    let isFreeOpen: Bool
    /// Seconds for the photos of a set for a teacher, in place of its 15 minutes: tests.
    private var photoSeconds: Double?
    public func hurry(photos: Double) { photoSeconds = photos }
    public init(bangla: Bool, free: Bool = false, now: @escaping @Sendable () -> Date = { .now }) {
        self.bangla = bangla; self.now = now; isFreeOpen = free
        let t = now()
        for (n, (c, day, right)) in [("c2", 3.0, 3), ("c1", 1.0, 4)].enumerated() {
            let items = Self.items.filter { $0.chapter == c }
            sat.append(Sat(id: "past\(n)", chapter: c, retry: nil, items: items.map(\.id), started: t - day * 86400 - 900, deadline: t - day * 86400 + 900, done: t - day * 86400, answers: Dictionary(uniqueKeysWithValues: items.enumerated().compactMap { i, q in i < right ? (q.id, q.answer) : i == right ? (q.id, (q.answer + 1) % 5) : nil }), points: right, seconds: n == 1 ? Self.madeTimes(items.map(\.id)) : [:]))
        }
        sat.append(Self.pastOfBank(t))
    }

    public nonisolated var transport: Transport { { [self] in try await answer($0) } }
    public nonisolated func api(language: String) -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: transport, uploader: { [self] r, file, tell in try await Task.sleep(for: .milliseconds(200)); tell(1); var r = r; r.httpBody = try Data(contentsOf: file); return try await answer(r) }) }

    static let chapters: [(id: String, subject: String, paper: Int, number: Int, en: String, bn: String)] = [
        ("c1", "physics", 1, 1, "Motion", "গতি"), ("c4", "physics", 1, 2, "Force", "বল"), ("c5", "physics", 2, 1, "Waves", "তরঙ্গ"),
        ("c2", "chemistry", 1, 1, "Chemical bonding", "রাসায়নিক বন্ধন"), ("c3", "higher_math", 1, 1, "Straight lines", "সরলরেখা"), ("c6", "higher_math", 2, 1, "Integration", "যোগজীকরণ"),
    ]
    private static func q(_ id: String, _ c: String, _ en: String, _ bn: String, _ options: [String], _ answer: Int, _ why: String, _ whyBn: String, bnOptions: [String]? = nil, source: String? = nil, figure: Bool = false) -> Item {
        Item(id: id, chapter: c, stem: ["en": en, "bn": bn], options: options.enumerated().map { ["en": $1, "bn": bnOptions?[$0] ?? $1] }, answer: answer, why: ["en": why, "bn": whyBn], source: source, figure: figure)
    }
    static let items: [Item] = [
        q("q1", "c1", "The graph shows speed against time. How far does the body go in $4\\,\\mathrm{s}$?", "লেখচিত্রে সময়ের সাপেক্ষে বেগ দেখানো হয়েছে। $4\\,\\mathrm{s}$-এ বস্তুটি কত দূর যায়?", ["$20\\,\\mathrm{m}$", "$40\\,\\mathrm{m}$", "$60\\,\\mathrm{m}$", "$80\\,\\mathrm{m}$", "$100\\,\\mathrm{m}$"], 1, "The distance is the area under the line.\n$s=\\dfrac12\\times4\\times20=40\\,\\mathrm{m}$", "দূরত্ব হলো রেখার নিচের ক্ষেত্রফল।\n$s=\\dfrac12\\times4\\times20=40\\,\\mathrm{m}$", figure: true),
        q("q2", "c1", "A ball is thrown straight up at $u=20\\,\\mathrm{m\\,s^{-1}}$. How high does it rise if $g=10\\,\\mathrm{m\\,s^{-2}}$?", "একটি বল $u=20\\,\\mathrm{m\\,s^{-1}}$ বেগে খাড়া উপরে ছোড়া হলো। $g=10\\,\\mathrm{m\\,s^{-2}}$ হলে কত উঁচুতে উঠবে?", ["$5\\,\\mathrm{m}$", "$10\\,\\mathrm{m}$", "$15\\,\\mathrm{m}$", "$20\\,\\mathrm{m}$", "$40\\,\\mathrm{m}$"], 3, "At the top the speed is $0$.\n$h=\\dfrac{u^2}{2g}=\\dfrac{400}{20}=20\\,\\mathrm{m}$", "সর্বোচ্চ বিন্দুতে বেগ $0$।\n$h=\\dfrac{u^2}{2g}=\\dfrac{400}{20}=20\\,\\mathrm{m}$"),
        q("q3", "c1", "Which relation has no time in it?", "কোন সম্পর্কে সময় নেই?", ["$v^2=u^2+2as$", "$v=u+at$", "$s=ut+\\frac12at^2$", "$s=\\left(\\dfrac{u+v}{2}\\right)t$", "$s=vt$"], 0, "Look for the letter $t$. Only the first has none.", "$t$ অক্ষরটি খুঁজুন। শুধু প্রথমটিতে নেই।"),
        q("q4", "c1", "A stone falls from $45\\,\\mathrm{m}$. After how long does it land?", "$45\\,\\mathrm{m}$ উঁচু থেকে একটি পাথর পড়ে। কত সময় পরে মাটিতে পৌঁছাবে?", ["$1\\,\\mathrm{s}$", "$2\\,\\mathrm{s}$", "$3\\,\\mathrm{s}$", "$4\\,\\mathrm{s}$", "$4.5\\,\\mathrm{s}$"], 2, "$t=\\sqrt{\\dfrac{2h}{g}}=\\sqrt{9}=3\\,\\mathrm{s}$", "$t=\\sqrt{\\dfrac{2h}{g}}=\\sqrt{9}=3\\,\\mathrm{s}$"),
        q("q5", "c1", "The place of a point is $x=3t^2-2t$. What is $\\dfrac{dx}{dt}$ at $t=2$?", "একটি বিন্দুর অবস্থান $x=3t^2-2t$। $t=2$ হলে $\\dfrac{dx}{dt}$ কত?", ["$4$", "$6$", "$8$", "$10$", "$12$"], 3, "$\\dfrac{dx}{dt}=6t-2=10$", "$\\dfrac{dx}{dt}=6t-2=10$"),
        q("q6", "c1", "$\\vec A=2\\hat i+3\\hat j$ and $\\vec B=\\hat i-\\hat j$. What is $\\vec A\\cdot\\vec B$?", "$\\vec A=2\\hat i+3\\hat j$ এবং $\\vec B=\\hat i-\\hat j$ হলে $\\vec A\\cdot\\vec B$ কত?", ["$-1$", "$0$", "$1$", "$5$", "None"], 0, "$\\vec A\\cdot\\vec B=2\\times1+3\\times(-1)=-1$", "$\\vec A\\cdot\\vec B=2\\times1+3\\times(-1)=-1$", bnOptions: ["$-1$", "$0$", "$1$", "$5$", "কোনোটিই নয়"]),
        q("q7", "c2", "Which is right for the making of ammonia?", "অ্যামোনিয়া তৈরির কোন সমীকরণটি ঠিক?", ["$\\ce{N2 + H2 -> NH3}$", "$\\ce{N2 + 3H2 <=> 2NH3}$", "$\\ce{2N2 + 3H2 -> 2NH3}$", "$\\ce{N + 3H -> NH3}$", "None"], 1, "Each side has two $\\ce{N}$ and six $\\ce{H}$.", "দুই দিকেই দুটি $\\ce{N}$ আর ছয়টি $\\ce{H}$ আছে।", bnOptions: ["$\\ce{N2 + H2 -> NH3}$", "$\\ce{N2 + 3H2 <=> 2NH3}$", "$\\ce{2N2 + 3H2 -> 2NH3}$", "$\\ce{N + 3H -> NH3}$", "কোনোটিই নয়"]),
        q("q8", "c2", "How many electrons are shared in $\\ce{N2}$?", "$\\ce{N2}$ অণুতে কয়টি ইলেকট্রন ভাগাভাগি হয়?", ["$1$", "$2$", "$3$", "$4$", "$6$"], 4, "A triple bond is three pairs: $3\\times2=6$.", "ত্রিবন্ধন মানে তিন জোড়: $3\\times2=6$।"),
        q("q9", "c2", "What is the charge of the sulfate ion $\\ce{SO4^{n-}}$?", "সালফেট আয়ন $\\ce{SO4^{n-}}$-এ $n$ কত?", ["$0$", "$1$", "$2$", "$3$", "$4$"], 2, "It is written $\\ce{SO4^{2-}}$.", "এটি লেখা হয় $\\ce{SO4^{2-}}$।"),
        q("q10", "c2", "What shape does $\\ce{H2O}$ have?", "$\\ce{H2O}$ অণুর আকৃতি কেমন?", ["Straight", "Bent", "Flat triangle", "Tetrahedral", "Pyramid"], 1, "Two free pairs on oxygen push the bonds together.", "অক্সিজেনের দুটি মুক্ত জোড় বন্ধন দুটিকে কাছে ঠেলে।", bnOptions: ["সরলরৈখিক", "কৌণিক", "সমতলীয় ত্রিভুজ", "চতুস্তলকীয়", "পিরামিড"]),
        q("q11", "c3", "What is the slope of the line through $(1,2)$ and $(3,8)$?", "$(1,2)$ ও $(3,8)$ বিন্দুগামী রেখার ঢাল কত?", ["$2$", "$3$", "$4$", "$5$", "$6$"], 1, "$m=\\dfrac{8-2}{3-1}=3$", "$m=\\dfrac{8-2}{3-1}=3$"),
        q("q12", "c3", "$\\begin{vmatrix}1&2\\\\3&4\\end{vmatrix}=?$", "$\\begin{vmatrix}1&2\\\\3&4\\end{vmatrix}=?$", ["$-2$", "$2$", "$10$", "$-10$", "$0$"], 0, "$1\\times4-2\\times3=-2$", "$1\\times4-2\\times3=-2$"),
        q("q13", "c6", "$\\displaystyle\\int_0^1 3x^2\\,dx=?$", "$\\displaystyle\\int_0^1 3x^2\\,dx=?$", ["$0$", "$1$", "$2$", "$3$", "$\\frac13$"], 1, "$\\left[x^3\\right]_0^1=1$", "$\\left[x^3\\right]_0^1=1$"),
        q("q14", "c4", "A force of $6\\,\\mathrm N$ acts on $2\\,\\mathrm{kg}$. What is the acceleration?", "$2\\,\\mathrm{kg}$ ভরের ওপর $6\\,\\mathrm N$ বল কাজ করে। ত্বরণ কত?", ["$1\\,\\mathrm{m\\,s^{-2}}$", "$2\\,\\mathrm{m\\,s^{-2}}$", "$3\\,\\mathrm{m\\,s^{-2}}$", "$8\\,\\mathrm{m\\,s^{-2}}$", "$12\\,\\mathrm{m\\,s^{-2}}$"], 2, "$a=\\dfrac Fm=3\\,\\mathrm{m\\,s^{-2}}$", "$a=\\dfrac Fm=3\\,\\mathrm{m\\,s^{-2}}$"),
        q("q15", "c5", "A wave has $f=50\\,\\mathrm{Hz}$ and $\\lambda=4\\,\\mathrm m$. How fast is it?", "একটি তরঙ্গের $f=50\\,\\mathrm{Hz}$, $\\lambda=4\\,\\mathrm m$। বেগ কত?", ["$12.5\\,\\mathrm{m\\,s^{-1}}$", "$54\\,\\mathrm{m\\,s^{-1}}$", "$100\\,\\mathrm{m\\,s^{-1}}$", "$200\\,\\mathrm{m\\,s^{-1}}$", "$400\\,\\mathrm{m\\,s^{-1}}$"], 3, "$v=f\\lambda=200\\,\\mathrm{m\\,s^{-1}}$", "$v=f\\lambda=200\\,\\mathrm{m\\,s^{-1}}$"),
    ]

    /// Speed from 0 to 20 in 4 seconds, on squared paper: two squares are 1 second across and 5 up.
    static func graph() -> Data {
        guard let c = CGContext(data: nil, width: 800, height: 440, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Data() }
        c.setFillColor(gray: 1, alpha: 1); c.fill(CGRect(x: 0, y: 0, width: 800, height: 440))
        let o = CGPoint(x: 120, y: 60), end = CGPoint(x: 680, y: 380)
        c.setStrokeColor(gray: 0.86, alpha: 1); c.setLineWidth(1.5)
        for i in 1...8 { let x = o.x + CGFloat(i) * 70, y = o.y + CGFloat(i) * 40; c.move(to: CGPoint(x: x, y: o.y)); c.addLine(to: CGPoint(x: x, y: end.y)); c.move(to: CGPoint(x: o.x, y: y)); c.addLine(to: CGPoint(x: end.x, y: y)) }
        c.strokePath()
        c.setFillColor(red: 1, green: 0.76, blue: 0.3, alpha: 0.45); c.addLines(between: [o, end, CGPoint(x: end.x, y: o.y)]); c.fillPath()
        c.setStrokeColor(gray: 0.1, alpha: 1); c.setLineWidth(4); c.addLines(between: [CGPoint(x: o.x, y: 410), o, CGPoint(x: 740, y: o.y)]); c.strokePath()
        c.setLineWidth(7); c.setLineCap(.round); c.addLines(between: [o, end]); c.strokePath()
        c.textMatrix = .identity
        for (t, p) in [("20", CGPoint(x: 60, y: end.y - 12)), ("0", CGPoint(x: 84, y: o.y - 34)), ("4", CGPoint(x: end.x - 10, y: 16)), ("v (m/s)", CGPoint(x: 140, y: 396)), ("t (s)", CGPoint(x: 730, y: 16))] {
            let l = CTLineCreateWithAttributedString(NSAttributedString(string: t, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName("Helvetica" as CFString, 34, nil)])); c.textPosition = p; CTLineDraw(l, c)
        }
        let out = NSMutableData()
        guard let image = c.makeImage(), let to = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(to, image, nil); CGImageDestinationFinalize(to)
        return out as Data
    }

    typealias JSON = [String: any Sendable]
    func stamp(_ d: Date) -> String { d.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)) }
    func words(_ t: [String: String]) -> String { t[bangla ? "bn" : "en"] ?? "" }
    private func chapter(_ id: String) -> JSON {
        guard let c = Self.chapters.first(where: { $0.id == id }) else { return ["id": "", "subject": "physics", "paper": 1, "number": 0, "title": "", "credit": NSNull()] }
        return ["id": c.id, "subject": c.subject, "paper": c.paper, "number": c.number, "title": bangla ? c.bn : c.en, "credit": NSNull()]
    }
    func item(_ id: String) -> Item { Self.items.first { $0.id == id } ?? Self.bankItems.first { $0.id == id }! }
    func score(_ s: Sat) -> Int { s.items.count { s.answers[$0] == item($0).answer } }
    private func row(_ s: Sat) -> JSON {
        var r: JSON = ["id": s.id, "status": s.done == nil ? "running" : "submitted", "chapter": chapter(s.chapter), "question_count": s.items.count, "started_at": stamp(s.started), "deadline_at": stamp(s.deadline), "retry": s.retry.map { $0 as any Sendable } ?? NSNull()]
        if let d = s.done { r["submitted_at"] = stamp(d); r["auto_submitted"] = s.isAutomatic; r["score"] = score(s); r["percentage"] = Int((100 * Double(score(s)) / Double(s.items.count)).rounded()); r["points"] = s.points; r["seconds_taken"] = max(0, Int(d.timeIntervalSince(s.started))) } else { r["paused_at"] = s.paused.map { stamp($0) as any Sendable } ?? NSNull() }
        return r
    }
    private func question(_ q: Item, open: Bool) -> JSON {
        var r: JSON = ["id": q.id, "stem": words(q.stem), "options": q.options.map(words), "source_tag": NSNull(), "bookmarked": saved.contains(q.id)]
        if q.figure { r["pictures"] = ["stem": ["id": q.id, "url": "/api/v1/made-up/\(q.id)", "width": 800, "height": 440, "alt": bangla ? "সময়ের সাপেক্ষে বেগের লেখচিত্র: 0 থেকে 4 সেকেন্ডে 0 থেকে 20" : "Graph of speed against time: from 0 to 20 in 4 seconds"] as JSON, "options": [any Sendable]()] as JSON }
        if open { r["answer"] = q.answer; r["solution"] = words(q.why) }
        return r
    }
    /// Times a made-up student could have had. Older papers have none.
    static func madeTimes(_ ids: [String]) -> [String: Int] { Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, 24 + ($0 * 47 + 31) % 113) }) }
    func times(_ s: Sat) -> any Sendable { s.seconds.isEmpty ? NSNull() : s.seconds }
    private func whole(_ s: Sat) -> JSON {
        var r = row(s); r["seconds"] = times(s); r["server_now"] = stamp(now()); r["answers"] = s.answers
        r["questions"] = s.items.map { id -> JSON in var q = question(item(id), open: s.done != nil); if s.done != nil { q["correct"] = s.answers[id] == item(id).answer }; return q }
        return r
    }
    /// The latest handed-in answer to each question.
    private func latest() -> [String: Int?] { var l: [String: Int?] = [:]; for s in sat where s.done != nil && s.bank == nil { for q in s.items { l[q] = .some(s.answers[q]) } }; return l }
    private func missed(_ which: String, _ subject: String?, _ chapter: String?) -> [Item] {
        let l = latest()
        return Self.items.filter { q in
            guard let a = l[q.id], a != q.answer, chapter == nil || q.chapter == chapter, subject == nil || Self.chapters.first(where: { $0.id == q.chapter })?.subject == subject else { return false }
            return which == "both" || (which == "wrong") == (a != nil)
        }
    }
    private func close(_ i: Int, automatic: Bool) {
        guard sat[i].done == nil else { return }
        let met = Set(sat.filter { $0.done != nil }.flatMap(\.items))
        sat[i].done = min(now(), sat[i].paused ?? sat[i].deadline); sat[i].isAutomatic = automatic
        if sat[i].bank?.toTeacher == true { sat[i].bank!.photosUntil = sat[i].done! + (photoSeconds ?? 900) }
        sat[i].points = sat[i].retry != nil ? 0 : sat[i].items.count { sat[i].answers[$0] == item($0).answer && !met.contains($0) }
    }

    private func answer(_ r: URLRequest) throws -> (Data, Int) {
        let path = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let query = Dictionary(uniqueKeysWithValues: (URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
        let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        for i in sat.indices where sat[i].done == nil && sat[i].paused == nil && now() >= sat[i].deadline { close(i, automatic: true) }
        let running = sat.firstIndex { $0.done == nil && $0.bank == nil }
        func open(_ chapter: String, _ retry: JSON?, _ items: [String]) throws -> (Data, Int) {
            if let running { return try no(409, "attempt_running", ["attempt_id": sat[running].id]) }
            guard !items.isEmpty else { return try no(422, "nothing_to_retry") }
            sat.append(Sat(id: "a\(sat.count)", chapter: chapter, retry: retry, items: items, started: now(), deadline: now() + Double(items.count * 120)))
            return try say(whole(sat[sat.count - 1]), 201)
        }

        if path.first == "me" { showsName = body["show_name_on_leaderboard"] as? Bool ?? showsName; return try say([:] as JSON) }
        if path.first == "made-up" || path.dropFirst().first == "figure-files" { return (Self.graph(), 200) }
        if path.first == "leaderboards" { return try boards(Array(path.dropFirst()), query) }
        if path.first == "free-bank" { return try free(method, Array(path.dropFirst()), query, body) }
        if path.first == "exam-bank", !(path.count > 2 && path[1] == "exams") { return try bank(method, Array(path.dropFirst()), query, body) }
        if path.first == "exam-bank" {
            if path.count > 3, let i = sat.firstIndex(where: { $0.id == path[2] }), let a = try photos(i, method, Array(path.dropFirst(3)), body, r.httpBody ?? Data()) { return a }
            return try act(on: path[2], Array(path.dropFirst(3)), body, isBank: true)
        }
        guard path.first == "chapter-exams" else { return try no(404, "not_found") }
        switch (method, path.count, path.dropFirst().first) {
        case ("GET", 1, _):
            let best = Dictionary(grouping: sat.filter { $0.done != nil && $0.retry == nil && $0.bank == nil }, by: \.chapter).mapValues { $0.map { Int((100 * Double(score($0)) / Double($0.items.count)).rounded()) }.max()! }
            let all = Self.chapters.map { c -> JSON in var j = chapter(c.id); j["question_count"] = Self.items.count { $0.chapter == c.id }; j["best"] = best[c.id].map { $0 as any Sendable } ?? NSNull(); return j }
            return try say(["groups": [["subject": "physics", "paper": 1, "chapters": all] as JSON], "running": running.map { row(sat[$0]) as any Sendable } ?? NSNull(), "server_now": stamp(now())] as JSON)
        case ("POST", 1, _):
            guard let c = body["chapter_id"] as? String, Self.chapters.contains(where: { $0.id == c }) else { return try no(404, "not_found") }
            return try open(c, nil, Self.items.filter { $0.chapter == c }.map(\.id))
        case ("GET", 2, "history"): return (try JSONSerialization.data(withJSONObject: ["data": sat.filter { $0.done != nil && $0.bank == nil }.sorted { $0.done! > $1.done! }.map(row), "meta": ["page": 1, "has_more": false] as JSON]), 200)
        case ("GET", 2, "retry"):
            let kinds = { (s: String?, c: String?) -> JSON in ["wrong": self.missed("wrong", s, c).count, "skipped": self.missed("skipped", s, c).count] }
            let subjects = ["physics", "chemistry", "higher_math"].compactMap { s -> JSON? in
                guard !missed("both", s, nil).isEmpty else { return nil }
                return kinds(s, nil).merging(["subject": s, "chapters": Self.chapters.filter { $0.subject == s && !missed("both", s, $0.id).isEmpty }.map { chapter($0.id).merging(kinds(s, $0.id)) { a, _ in a } }] as JSON) { a, _ in a }
            }
            return try say(kinds(nil, nil).merging(["max": 100, "subjects": subjects] as JSON) { a, _ in a })
        case ("POST", 2, "retry"):
            let which = body["which"] as? String ?? "both", s = body["subject"] as? String, c = body["chapter_id"] as? String
            return try open(c ?? "", ["which": which, "subject": s.map { $0 as any Sendable } ?? NSNull(), "chapter_id": c.map { $0 as any Sendable } ?? NSNull()], missed(which, s, c).map(\.id))
        case ("GET", 2, "bookmarks"):
            let met = Set(sat.filter { $0.done != nil }.flatMap(\.items)), list = Self.items.filter { q in saved.contains(q.id) && (query["subject"].map { s in Self.chapters.first { $0.id == q.chapter }?.subject == s } ?? true) && (query["chapter_id"].map { $0 == q.chapter } ?? true) }
            let rows = (query["sort"] == "oldest" ? list : list.reversed()).map { q in question(q, open: met.contains(q.id)).merging(["chapter": chapter(q.chapter)]) { a, _ in a } }
            return (try JSONSerialization.data(withJSONObject: ["data": rows, "meta": ["page": 1, "has_more": false] as JSON]), 200)
        case (_, 4, "questions"):
            if path[3] == "bookmark" { if method == "PUT" { saved.insert(path[2]) } else { saved.remove(path[2]) } }
            return try say([:] as JSON)
        default: break
        }
        guard path.count > 1 else { return try no(404, "not_found") }
        return try act(on: path[1], Array(path.dropFirst(2)), body, isBank: false)
    }

    func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), status) }
    func no(_ status: Int, _ code: String, _ more: JSON = [:]) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: more.merging(["code": code]) { a, _ in a }), status) }
    /// What can be done with one exam; the bank's exams answer in the same way.
    private func act(on id: String, _ what: [String], _ body: [String: Any], isBank: Bool) throws -> (Data, Int) {
        guard let i = sat.firstIndex(where: { $0.id == id && ($0.bank != nil) == isBank }) else { return try no(404, "not_found") }
        func merge(_ i: Int) { for (q, a) in body["answers"] as? [String: Any] ?? [:] where sat[i].items.contains(q) { sat[i].answers[q] = a as? Int }; time(i) }
        func time(_ i: Int) { for (q, n) in body["seconds"] as? [String: Int] ?? [:] where sat[i].items.contains(q) { sat[i].seconds[q] = max(sat[i].seconds[q] ?? 0, n) } }
        switch what.first ?? "" {
        case "marks":
            guard sat[i].done != nil else { return try no(409, "not_handed_in") }
            for (q, m) in body["checks"] as? [String: [Any]] ?? [:] { sat[i].bank?.checks[q] = m.map { $0 as? String } }
            for (q, m) in body["marks"] as? [String: [Any]] ?? [:] { sat[i].bank?.marks[q] = m.map { $0 as? Double } }
        case "answers":
            guard sat[i].done == nil else { return try no(409, "attempt_closed") }
            sat[i].answers[what[1]] = body["answer"] as? Int; time(i); return try say([:] as JSON)
        case "pause":
            guard sat[i].done == nil else { return try no(409, "attempt_closed") }
            merge(i); if sat[i].paused == nil { sat[i].paused = now() }
        case "resume": if let p = sat[i].paused { let gone = now().timeIntervalSince(p); sat[i].deadline += gone; sat[i].started += gone; sat[i].paused = nil }
        case "submit": if sat[i].done == nil { merge(i); if body["timed"] as? Bool != true { close(i, automatic: false) } }
        default: break
        }
        return try say(isBank ? wholeOfBank(sat[i]) : whole(sat[i]))
    }
}
