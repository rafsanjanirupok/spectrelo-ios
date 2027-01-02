import CoreGraphics
import Foundation
import ImageIO

/// Exams of one made-up course, answered as the server does. No real question.
struct MadeUpCourseExams: Sendable {
    typealias JSON = [String: any Sendable]
    struct Page: Sendable { let id: String, client: String, question: String, data: Data }
    struct Sat: Sendable { let id: String, exam: String, number: Int, started: Date, deadline: Date?; var status = "running", answers: [String: [String: any Sendable]] = [:], pages: [Page] = [], handedIn: Date? = nil, isAuto = false, seconds: [String: Int] = [:] }
    struct Exam: Sendable { let id: String, title: String, status: String, minutes: Int?, photos: Int, tries: Int, board: Bool, keys: [String], isKeyOut: Bool }
    let language: Int, now: @Sendable () -> Date
    /// Seconds for the photos after the writing, in place of the exam's minutes: tests.
    var photoSeconds: Double?, writingSeconds: Double?
    var sat: [Sat] = [], made = 0
    init(language: Int, now: @escaping @Sendable () -> Date) {
        self.language = language; self.now = now; let t = now()
        sat = [Sat(id: "s0", exam: "x2", number: 1, started: t - 90_000, deadline: t - 88_000, status: "marked", answers: ["q1": ["selected": ["b"]], "q2": ["selected": ["a"]], "q4": ["text": w("The wave carries energy, the water stays.", "তরঙ্গ শক্তি বহন করে, পানি জায়গায় থাকে।", "تنقل الموجة الطاقة ويبقى الماء.")]], handedIn: t - 88_500)]
    }
    private func w(_ t: String...) -> String { t[language] }
    private var exams: [Exam] { [
        Exam(id: "x1", title: w("Waves, first test", "তরঙ্গ, প্রথম পরীক্ষা", "الموجات، الاختبار الأول"), status: "open", minutes: 30, photos: 10, tries: 2, board: false, keys: ["q1", "q2", "q3", "q4"], isKeyOut: false),
        Exam(id: "x2", title: w("What a wave is", "তরঙ্গ কী", "ما الموجة"), status: "closed", minutes: 20, photos: 10, tries: 1, board: true, keys: ["q1", "q2", "q4"], isKeyOut: true),
        Exam(id: "x3", title: w("Swinging", "দোলন", "التأرجح"), status: "scheduled", minutes: 45, photos: 0, tries: 1, board: false, keys: ["q1", "q3"], isKeyOut: false),
    ] }
    private func stamp(_ d: Date?) -> any Sendable { d.map { $0.formatted(.iso8601.year().month().day().time(includingFractionalSeconds: true).timeZone(separator: .omitted)) as any Sendable } ?? NSNull() }

    private func question(_ key: String, open: Bool) -> JSON {
        func o(_ id: String, _ t: String) -> JSON { ["id": id, "text": t] }
        var q: JSON
        switch key {
        case "q1": q = ["type": "single_best", "marks": 1.0, "stem": w("What does a wave carry from place to place?", "তরঙ্গ এক জায়গা থেকে আরেক জায়গায় কী বহন করে?", "ماذا تنقل الموجة من مكان إلى آخر؟"), "options": [o("a", w("Water", "পানি", "الماء")), o("b", w("Energy", "শক্তি", "الطاقة")), o("c", w("Colour", "রং", "اللون"))]]
            q["pictures"] = ["stem": ["id": "graph", "url": "/api/v1/made-up/graph", "width": 800, "height": 440, "alt": NSNull(), "credit": NSNull(), "updated_at": "2026-12-01T00:00:00Z"] as JSON, "options": [String]()] as JSON
            if open { q["correct_option_ids"] = ["b"]; q["explanation"] = w("The parts swing about one place. Only the energy moves on.", "কণাগুলো এক জায়গায় দোলে। শুধু শক্তি এগোয়।", "تتأرجح الجسيمات في مكانها، والطاقة وحدها تنتقل.") }
        case "q2": q = ["type": "true_false", "marks": 1.0, "stem": w("Sound can travel through empty space.", "শব্দ ফাঁকা স্থানের ভেতর দিয়ে যেতে পারে।", "ينتقل الصوت عبر الفراغ."), "options": [o("true", "True"), o("false", "False")]]; if open { q["correct_option_ids"] = ["false"] }
        case "q3": q = ["type": "multiple_correct", "marks": 2.0, "stem": w("Which of these are waves?", "এগুলোর কোনগুলো তরঙ্গ?", "أيّ مما يلي موجات؟"), "options": [o("a", w("Sound", "শব্দ", "الصوت")), o("b", w("Light", "আলো", "الضوء")), o("c", w("A stone", "পাথর", "حجر")), o("d", w("Ripples on a pond", "পুকুরের ঢেউ", "تموّجات بركة"))]]; if open { q["correct_option_ids"] = ["a", "b", "d"] }
        default: q = ["type": "short_answer", "marks": 5.0, "stem": w("A leaf floats on a pond. Say what happens to it when a wave passes, and why.", "পুকুরে একটি পাতা ভাসছে। তরঙ্গ গেলে পাতাটির কী হয় ও কেন, লিখুন।", "ورقة تطفو على بركة. ماذا يحدث لها عند مرور موجة، ولماذا؟"), "options": [JSON]()]; if open { q["model_answer"] = w("It goes up and down and stays near its place, because only the energy moves on.", "পাতাটি ওঠানামা করে, কিন্তু প্রায় একই জায়গায় থাকে, কারণ শুধু শক্তি এগোয়।", "تعلو وتهبط وتبقى قرب مكانها، لأن الطاقة وحدها تنتقل.") }
        }
        q["key"] = key; return q
    }
    private func photoEnd(_ s: Sat, _ e: Exam) -> Date? { e.keys.contains("q4") && e.photos > 0 ? s.deadline.map { $0 + (photoSeconds ?? Double(e.photos * 60)) } : nil }
    private func page(_ p: Page, _ s: Sat) -> JSON { ["id": p.id, "client_id": p.client, "width": 900, "height": 1200, "removed": false, "url": "/api/v1/spaces/c1/exams/\(s.exam)/attempts/\(s.id)/photos/\(p.id)"] }
    private func show(_ s: Sat, whole: Bool) -> JSON {
        let e = exams.first { $0.id == s.exam }!, marks = e.keys.reduce(0.0) { $0 + (question($1, open: false)["marks"] as? Double ?? 0) }, runs = s.status == "running"
        var j: JSON = ["id": s.id, "number": s.number, "status": s.status, "score": runs ? NSNull() : e.isKeyOut ? 5.5 as any Sendable : 2.0, "max_marks": marks, "provisional": s.status == "submitted", "started_at": stamp(s.started), "deadline_at": stamp(s.deadline), "submitted_at": stamp(s.handedIn), "auto_submitted": s.isAuto, "marked_at": s.status == "marked" ? stamp(s.handedIn) : NSNull()]
        guard whole else { return j }
        j["server_now"] = stamp(now()); j["seconds"] = s.seconds.isEmpty ? NSNull() : s.seconds; j["photo_until"] = runs ? stamp(photoEnd(s, e)) : NSNull(); j["key_visible"] = e.isKeyOut; j["answers"] = s.answers.mapValues { $0 as any Sendable }
        j["photos"] = Dictionary(grouping: s.pages, by: \.question).mapValues { $0.map { page($0, s) } as any Sendable }
        j["comments"] = e.isKeyOut ? ["q4": w("Clear and right. Name the direction too.", "পরিষ্কার ও ঠিক। দিকটিও বলুন।", "واضح وصحيح. اذكر الاتجاه أيضًا.")] as JSON : JSON(); j["questions"] = e.keys.map { question($0, open: e.isKeyOut) }
        if e.isKeyOut { j["marks"] = ["q1": ["result": "correct", "score": 1.0] as JSON, "q2": ["result": "incorrect", "score": 0.0] as JSON, "q4": ["result": NSNull(), "score": 4.5] as JSON] as JSON }
        return j
    }
    private func show(_ e: Exam) -> JSON {
        let mine = sat.filter { $0.exam == e.id }, t = now()
        return ["id": e.id, "space_id": "c1", "title": e.title, "instructions": e.id == "x1" ? w("Read each question twice. Drawings help.", "প্রতিটি প্রশ্ন দুবার পড়ুন। ছবি আঁকলে সুবিধা হয়।", "اقرأ كل سؤال مرتين. الرسم يساعد.") : NSNull(), "status": e.status, "open": e.status == "open", "key_visible": e.isKeyOut,
                "opens_at": e.status == "scheduled" ? stamp(t + 86_400 * 2) : NSNull(), "closes_at": e.status == "open" ? stamp(t + 86_400 * 3) : NSNull(), "time_limit_minutes": e.minutes.map { $0 as any Sendable } ?? NSNull(), "photo_minutes": e.photos, "has_written": e.keys.contains("q4"), "max_attempts": e.tries, "leaderboard": e.board,
                "question_count": e.keys.count, "max_marks": e.keys.reduce(0.0) { $0 + (question($1, open: false)["marks"] as? Double ?? 0) }, "attempts_used": mine.count, "attempts_left": max(0, e.tries - mine.count), "running_attempt_id": mine.first { $0.status == "running" }.map { $0.id as any Sendable } ?? NSNull(),
                "best": mine.contains { $0.status != "running" } ? ["attempt_id": mine[0].id, "score": e.isKeyOut ? 5.5 : 2.0, "provisional": !e.isKeyOut] as JSON : NSNull(), "my_attempts": mine.map { show($0, whole: false) }]
    }
    private func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), status) }
    private func no(_ status: Int, _ code: String, _ more: JSON = [:]) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: more.merging(["code": code, "title": "The made-up server says no"]) { a, _ in a }), status) }
    private mutating func catchUp() { for i in sat.indices where sat[i].status == "running" { if let e = exams.first(where: { $0.id == sat[i].exam }), let end = photoEnd(sat[i], e) ?? sat[i].deadline, end < now() { sat[i].status = "submitted"; sat[i].handedIn = end; sat[i].isAuto = true } } }

    /// `p`: what stands after "exams" in the address.
    mutating func answer(_ method: String, _ p: [String], _ body: Data) throws -> (Data, Int) {
        catchUp()
        let said = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any] ?? [:]
        if p.isEmpty { return try say(exams.map(show)) }
        guard let e = exams.first(where: { $0.id == p[0] }) else { return try no(404, "not_found") }
        if p.count == 1 { return try say(show(e)) }
        if p[1] == "leaderboard" { return try say(["max_marks": 7.0, "me": ["place": 2, "score": 5.5] as JSON, "rows": [["place": 1, "name": w("Mitu", "মিতু", "ميتو"), "score": 6.5, "me": false] as JSON, ["place": 2, "name": w("You", "আপনি", "أنت"), "score": 5.5, "me": true] as JSON, ["place": 3, "name": NSNull(), "score": 4.0, "me": false] as JSON]] as JSON) }
        if p.count == 2, method == "POST" {
            guard e.status == "open" else { return try no(409, "exam_closed") }
            if let r = sat.first(where: { $0.exam == e.id && $0.status == "running" }) { return try no(409, "attempt_running", ["attempt_id": r.id]) }
            let n = sat.count { $0.exam == e.id }; guard n < e.tries else { return try no(409, "no_attempts_left") }
            sat.append(Sat(id: "s\(sat.count)", exam: e.id, number: n + 1, started: now(), deadline: e.minutes.map { now() + (writingSeconds ?? Double($0 * 60)) })); return try say(show(sat[sat.count - 1], whole: true), 201)
        }
        guard p.count > 2, let i = sat.firstIndex(where: { $0.id == p[2] && $0.exam == e.id }) else { return try no(404, "not_found") }
        let runs = sat[i].status == "running", writes = runs && (sat[i].deadline.map { $0 + 1 > now() } ?? true)
        if runs { for (q, n) in said["seconds"] as? [String: Int] ?? [:] { sat[i].seconds[q] = max(sat[i].seconds[q] ?? 0, n) } }
        switch (method, p.count, p.count > 3 ? p[3] : "") {
        case ("GET", 3, _): return try say(show(sat[i], whole: true))
        case ("POST", 4, "submit"): if runs { sat[i].status = "submitted"; sat[i].handedIn = now() }; return try say(show(sat[i], whole: true))
        case ("PUT", 5, "answers"):
            guard writes else { return try no(409, "attempt_closed") }
            sat[i].answers[p[4]] = (said["selected"] as? [String]).map { ["selected": $0] } ?? ["text": said["text"] as? String ?? ""]; return try say(["key": p[4]] as JSON)
        case ("POST", 6, "answers"):
            guard let (client, data) = UploadForm.made(body) else { return try no(422, "validation") }
            if let old = sat[i].pages.first(where: { $0.client == client }) { return try say(page(old, sat[i])) }
            guard runs else { return try no(409, "attempt_closed") }
            made += 1; let new = Page(id: "p\(made)", client: client, question: p[4], data: data)
            sat[i].pages.append(new); return try say(page(new, sat[i]), 201)
        case ("PUT", 6, "answers"):
            guard runs else { return try no(409, "attempt_closed") }
            let ids = said["ids"] as? [String] ?? [], have = sat[i].pages.filter { $0.question == p[4] }; guard Set(ids) == Set(have.map(\.id)) else { return try no(409, "photos_changed") }
            sat[i].pages = sat[i].pages.filter { $0.question != p[4] } + ids.compactMap { id in have.first { $0.id == id } }; return (Data(), 204)
        case ("GET", 5, "photos"): return sat[i].pages.first { $0.id == p[4] }.map { ($0.data, 200) } ?? (Data(), 404)
        case ("DELETE", 5, "photos"): guard runs else { return try no(409, "attempt_closed") }; sat[i].pages.removeAll { $0.id == p[4] }; return (Data(), 204)
        default: return try no(404, "not_found")
        }
    }
}

/// A page of made-up handwriting, for pictures where no camera is.
public enum MadeUpPaper {
    public static func page(_ n: Int) -> Data {
        let size = CGSize(width: 900, height: 1200)
        guard let c = CGContext(data: nil, width: 900, height: 1200, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return Data() }
        c.setFillColor(CGColor(srgbRed: 0.99, green: 0.98, blue: 0.95, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
        c.setStrokeColor(CGColor(srgbRed: 0.7, green: 0.8, blue: 0.95, alpha: 1)); c.setLineWidth(1.5)
        for y in stride(from: 90.0, to: 1150, by: 54) { c.move(to: CGPoint(x: 40, y: y)); c.addLine(to: CGPoint(x: 860, y: y)) }; c.strokePath()
        c.setStrokeColor(CGColor(srgbRed: 0.1, green: 0.13, blue: 0.4, alpha: 1)); c.setLineWidth(4); c.setLineCap(.round)
        for row in 0..<14 {
            let y = 1100 - Double(row) * 54, long = 520 + Double((row * 97 + n * 61) % 280); c.move(to: CGPoint(x: 70, y: y))
            for x in stride(from: 70.0, to: 70 + long, by: 7) { if Int(x + Double(row * 13)) % 91 < 9 { c.move(to: CGPoint(x: x + 7, y: y)) } else { c.addLine(to: CGPoint(x: x, y: y + 9 * sin(x * 0.31 + Double(row + n)) + 5 * sin(x * 0.13))) } }
        }
        c.strokePath()
        let out = NSMutableData(); guard let i = c.makeImage(), let d = CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(d, i, [kCGImageDestinationLossyCompressionQuality: 0.7] as CFDictionary); CGImageDestinationFinalize(d); return out as Data
    }
}
