import AVFoundation
import CoreGraphics
import Foundation
import ImageIO

/// A small film drawn by the app itself, a wave with one marked dot, for samples, pictures and tests. No real lesson.
public enum MadeUpFilm {
    static let size = CGSize(width: 640, height: 360), pace = 12

    static func draw(_ t: Double, hue: Int, in c: CGContext) {
        let light = [CGColor(srgbRed: 0.52, green: 0.72, blue: 1, alpha: 1), CGColor(srgbRed: 1, green: 0.76, blue: 0.35, alpha: 1), CGColor(srgbRed: 0.55, green: 0.88, blue: 0.62, alpha: 1)][hue % 3]
        c.setFillColor(CGColor(srgbRed: 0.05, green: 0.07, blue: 0.13, alpha: 1)); c.fill(CGRect(origin: .zero, size: size))
        c.setStrokeColor(CGColor(gray: 1, alpha: 0.12)); c.setLineWidth(1); for i in 1..<8 { c.move(to: CGPoint(x: Double(i) * 80, y: 0)); c.addLine(to: CGPoint(x: Double(i) * 80, y: 360)) }; c.strokePath()
        for i in 0...32 {
            let x = Double(i) * 20, y = 180 + 70 * sin(x / 70 - t * 2.2), marked = i == 12, r = marked ? 13.0 : 6
            c.setFillColor(marked ? CGColor(gray: 1, alpha: 1) : light); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: 2 * r, height: 2 * r))
        }
    }
    private static func context(_ data: UnsafeMutableRawPointer? = nil, _ row: Int = 0) -> CGContext? {
        CGContext(data: data, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: row, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
    }
    static func picture(_ t: Double, hue: Int) -> Data {
        guard let c = context() else { return Data() }
        draw(t, hue: hue, in: c)
        let out = NSMutableData(); guard let i = c.makeImage(), let d = CGImageDestinationCreateWithData(out, "public.png" as CFString, 1, nil) else { return Data() }
        CGImageDestinationAddImage(d, i, nil); CGImageDestinationFinalize(d); return out as Data
    }
    public static func mp4(seconds: Int, hue: Int) async throws -> Data {
        let file = FileManager.default.temporaryDirectory.appending(path: "made-up-\(UUID().uuidString).mp4"); defer { try? FileManager.default.removeItem(at: file) }
        let w = try AVAssetWriter(outputURL: file, fileType: .mp4); w.shouldOptimizeForNetworkUse = true
        let i = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: Int(size.width), AVVideoHeightKey: Int(size.height)])
        let a = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: i, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: Int(size.width), kCVPixelBufferHeightKey as String: Int(size.height)])
        w.add(i); guard w.startWriting() else { throw APIError.unreadable(status: 0) }; w.startSession(atSourceTime: .zero)
        for n in 0..<seconds * pace {
            while !i.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
            var b: CVPixelBuffer?; guard let pool = a.pixelBufferPool, CVPixelBufferPoolCreatePixelBuffer(nil, pool, &b) == kCVReturnSuccess, let b else { throw APIError.unreadable(status: 0) }
            CVPixelBufferLockBaseAddress(b, []); if let c = context(CVPixelBufferGetBaseAddress(b), CVPixelBufferGetBytesPerRow(b)) { draw(Double(n) / Double(pace), hue: hue, in: c) }; CVPixelBufferUnlockBaseAddress(b, [])
            a.append(b, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(pace)))
        }
        i.markAsFinished(); await w.finishWriting()
        return try Data(contentsOf: file)
    }
}

/// Made-up courses that answer as the server does. Nothing leaves the phone.
public actor MadeUpCourses {
    typealias JSON = [String: any Sendable]
    struct Item { let id: String, course: String, section: String?, title: [String], seconds: Int, hue: Int, kind: String; var at = 0.0, watched = 0.0, furthest = 0.0, done = false, likes = 3, liked = false, files = false }
    struct Said { let id: String, lesson: String, by: String?, body: String, at: Date; var likes = 0, liked = false }
    static let seconds = 24
    let language: Int, now: @Sendable () -> Date
    var films: [Int: Data] = [:], count = 0
    var joinedFree = false
    /// How long a link lasts: tests make it short.
    let lasts: TimeInterval
    var items: [Item] = [
        Item(id: "l1", course: "c1", section: "s1", title: ["What a wave is", "তরঙ্গ কী", "ما الموجة"], seconds: seconds, hue: 0, kind: "upload", at: 24, watched: 24, furthest: 24, done: true),
        Item(id: "l2", course: "c1", section: "s1", title: ["Circles make waves", "বৃত্ত থেকে তরঙ্গ", "الدوائر تصنع الموجات"], seconds: seconds, hue: 1, kind: "upload", at: 9, watched: 9, furthest: 9, files: true),
        Item(id: "l3", course: "c1", section: "s2", title: ["The swing", "দোলনা", "الأرجوحة"], seconds: seconds, hue: 2, kind: "upload"),
        Item(id: "l4", course: "c1", section: "s2", title: ["Read before the class", "ক্লাসের আগে পড়ুন", "اقرأ قبل الدرس"], seconds: 0, hue: 0, kind: "none", files: true),
        Item(id: "l6", course: "c2", section: nil, title: ["Two paths", "দুই পথ", "مساران"], seconds: seconds, hue: 0, kind: "embed", at: 6, watched: 6, furthest: 6),
        Item(id: "l5", course: "c2", section: nil, title: ["Inside a wire", "তারের ভেতরে", "داخل السلك"], seconds: seconds, hue: 1, kind: "upload"),
    ]
    var said: [Said]
    public init(language: String, lasts: TimeInterval = 600, now: @escaping @Sendable () -> Date = { .now }) {
        self.language = ["en", "bn", "ar"].firstIndex(of: language) ?? 0; self.now = now; self.lasts = lasts
        let t = now(), l = self.language
        said = [Said(id: "k1", lesson: "l2", by: ["Arif", "আরিফ", "عارف"][l], body: ["The marked dot helped me.", "চিহ্ন দেওয়া বিন্দুটি আমাকে সাহায্য করেছে।", "النقطة المميزة ساعدتني."][l], at: t - 90000, likes: 4),
                Said(id: "k2", lesson: "l2", by: ["Mitu", "মিতু", "ميتو"][l], body: ["Can you show the same with a rope?", "দড়ি দিয়ে একই জিনিস দেখাবেন?", "هل تعرض الشيء نفسه بحبل؟"][l], at: t - 5000, likes: 2)]
    }
    public nonisolated func api(language: String) -> API {
        API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { [self] in try await answer($0) }, uploader: { [self] r, file, tell in
            try await Task.sleep(for: .milliseconds(300)); tell(1); var r = r; r.httpBody = try Data(contentsOf: file); return try await answer(r)
        })
    }
    private(set) lazy var exams = MadeUpCourseExams(language: language, now: now)
    private lazy var batches = MadeUpBatches(language: language, now: now)
    /// Twenty-four more lessons in the second part, as a real course has them.
    public func grow() { guard !items.contains(where: { $0.id == "m1" }) else { return }; for n in 1...24 { items.append(Item(id: "m\(n)", course: "c1", section: n < 13 ? "s1" : "s2", title: ["Exercise \(n)", "অনুশীলন \(n)", "تمرين \(n)"], seconds: Self.seconds, hue: n, kind: "upload")) } }
    func hurry(writing: Double, photos: Double) { exams.writingSeconds = writing; exams.photoSeconds = photos }

    private func w(_ t: String...) -> String { t[language] }
    private func film(_ hue: Int) async throws -> Data { if let f = films[hue] { return f }; let f = try await MadeUpFilm.mp4(seconds: Self.seconds, hue: hue); films[hue] = f; return f }
    private func stamp(_ d: Date) -> String { d.formatted(.iso8601) }
    private func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), status) }
    private func no(_ status: Int, _ code: String) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["code": code]), status) }

    private func course(_ id: String) -> JSON {
        let l = items.filter { $0.course == id }
        var c: JSON = ["id": id, "type": "course", "my_role": "member", "has_access": true, "access_state": "free", "talk": true, "tutor_name": w("Nila Sen", "নীলা সেন", "نيلا سين"), "lessons": ["total": l.count, "done": l.count(where: \.done)] as JSON]
        switch id {
        case "c1": c["name"] = w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"); c["department"] = "Physics"; c["description"] = w("Short lessons, one idea at a time.", "ছোট ছোট পাঠ, একবারে একটি ধারণা।", "دروس قصيرة، فكرة واحدة في كل مرة.")
            c["lesson_sections"] = [["id": "s1", "title": w("Waves", "তরঙ্গ", "الموجات")] as JSON, ["id": "s2", "title": w("Swinging", "দোলন", "التأرجح")] as JSON]
        case "c2": c["video_downloads"] = true; c["name"] = w("Electric circuits", "বৈদ্যুতিক বর্তনী", "الدوائر الكهربائية"); c["department"] = "ICT"
        default: c["name"] = w("Falling and flying", "পড়া ও ওড়া", "السقوط والطيران"); c["department"] = "Maths"; c["has_access"] = false; c["access_state"] = "waiting"; c["lessons"] = NSNull(); c["comes_with"] = ["id": "b", "title": w("A made-up batch", "একটি নমুনা ব্যাচ", "دفعة تجريبية")] as JSON
        }
        return c
    }
    private func row(_ i: Item, whole: Bool) async throws -> JSON {
        var r: JSON = ["id": i.id, "space_id": i.course, "title": i.title[language], "published_at": "2026-12-01T10:00:00Z", "video_kind": i.kind, "section_id": i.section.map { $0 as any Sendable } ?? NSNull(), "done": i.done, "resume_at": Int(i.at),
                       "percent": i.watched > 0 ? min(100, Int(100 * i.watched / Double(max(1, i.seconds)))) as any Sendable : NSNull(), "file_count": i.files ? 1 : 0, "link_count": i.files ? 1 : 0]
        if i.kind == "embed" { r["video_url"] = "https://youtu.be/made-up-f1m"; r["video_embed"] = "https://www.youtube-nocookie.com/embed/made-up-f1m" }
        if i.kind == "upload" || i.kind == "embed" { r["duration_seconds"] = i.seconds; r["thumbnail_url"] = "/api/v1/store/lessons/\(i.id)/thumbnail?v=1" }
        if whole {
            if i.kind == "upload" { r["video_size"] = try await film(i.hue).count }
            r["body"] = w("Watch the marked dot first. Then watch the whole wave, and say in your own words what moves.", "প্রথমে চিহ্ন দেওয়া বিন্দুটি দেখুন। তারপর পুরো তরঙ্গটি দেখে নিজের ভাষায় বলুন কী নড়ছে।", "راقب النقطة المميزة أولًا، ثم راقب الموجة كلها، وقل بكلماتك ما الذي يتحرك.")
            r["files"] = i.files ? [["id": "f1", "kind": "file", "title": w("Notes of this lesson", "এই পাঠের নোট", "ملاحظات هذا الدرس"), "name": "notes.pdf", "mime": "application/pdf", "size": notes.count] as JSON, ["id": "f2", "kind": "link", "title": w("A drawing to print", "প্রিন্ট করার ছবি", "رسم للطباعة"), "name": "example.org", "mime": "", "size": 0, "url": "https://example.org/drawing", "host": "example.org", "note": NSNull()] as JSON] : [JSON]()
        }
        return r
    }
    private lazy var notes = MadeUpBook.pdf(title: w("Notes of this lesson", "Notes", "Notes"), pages: 8)
    private func comment(_ s: Said) -> JSON { ["id": s.id, "body": s.body, "author": s.by.map { $0 as any Sendable } ?? w("You", "আপনি", "أنت"), "mine": s.by == nil, "may_remove": s.by == nil, "likes": s.likes, "liked": s.liked, "created_at": stamp(s.at)] }
    private func link(_ path: String) -> String { "/api/v1/\(path)?expires=\(Int((now() + lasts).timeIntervalSince1970))&signature=made+up%2Fsign" }

    /// The same courses, lessons, exams and batches as on their own pages; the books are the samples on the shelf.
    private func learning() -> JSON {
        let t = now()
        let mine: [JSON] = ["c1", "c2"].map { id in
            let l = items.filter { $0.course == id }, n = l.first { !$0.done }, c = course(id)
            let next: any Sendable = n.map { ["id": $0.id, "title": $0.title[language], "resume_at": Int($0.at)] as JSON } ?? NSNull()
            return ["id": id, "name": c["name"] ?? "", "tutor": c["tutor_name"] ?? NSNull(), "lessons": l.count, "done": l.count(where: \.done), "next": next]
        }
        let going: any Sendable = mine.first { !($0["next"] is NSNull) } ?? NSNull(), name = mine[0]["name"] ?? ""
        var all = batches.learning
        all["courses"] = mine; all["continue"] = going
        all["next_live"] = ["id": "v1", "space_id": "c1", "course": name, "title": w("Your questions about waves", "তরঙ্গ নিয়ে আপনার প্রশ্ন", "أسئلتك عن الموجات"), "starts_at": stamp(t + 26 * 3600)] as JSON
        all["exams"] = [["id": "x1", "space_id": "c1", "course": name, "title": w("Waves, first test", "তরঙ্গ, প্রথম পরীক্ষা", "الموجات، الاختبار الأول"), "opens_at": stamp(t - 86_400), "open": true] as JSON, ["id": "x3", "space_id": "c1", "course": name, "title": w("Swinging", "দোলন", "التأرجح"), "opens_at": stamp(t + 3 * 86_400 + 600), "open": false] as JSON]
        all["books"] = [["id": "waves", "title": "Waves and sound", "page": 41, "pages": 96] as JSON, ["id": "bonding", "title": "Chemical bonding", "page": NSNull(), "pages": NSNull()] as JSON]
        return all
    }

    func answer(_ r: URLRequest) async throws -> (Data, Int) {
        count += 1
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        func part(_ all: Data) -> (Data, Int) {
            let ends = (r.value(forHTTPHeaderField: "Range") ?? "").dropFirst(6).split(separator: "-").compactMap { Int($0) }
            return ends.count == 2 && ends[1] < all.count ? (all.subdata(in: ends[0]..<ends[1] + 1), 206) : (all, 200)
        }
        /// The real server checks the whole address, letter by letter, and the sign-in as well.
        func isSigned() -> Bool {
            guard r.value(forHTTPHeaderField: "Authorization") != nil, let q = r.url?.query(percentEncoded: true), q.hasSuffix("&signature=made+up%2Fsign"), let t = Double(q.dropFirst(8).prefix { $0 != "&" }) else { return false }
            return t > now().timeIntervalSince1970
        }
        if p == ["store", "courses"] {
            let mine: JSON = ["id": "c1", "free": true, "space_id": "c1", "title": w("Physics from the start", "শুরু থেকে পদার্থবিজ্ঞান", "الفيزياء من البداية"), "teacher": "T. Sample", "subject": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "lesson_count": 6, "seconds": 5400, "owned": true, "price": NSNull()]
            let free: JSON = ["id": "c8", "free": true, "space_id": "c8", "title": w("Writing a good answer", "ভালো উত্তর লেখা", "كتابة إجابة جيدة"), "description": w("Eight short lessons on writing for an exam.", "পরীক্ষায় লেখার ওপর আটটি ছোট লেসন।", "ثمانية دروس قصيرة عن الكتابة في الامتحان."), "teacher": "T. Sample", "subject": w("English", "ইংরেজি", "الإنجليزية"), "lesson_count": 8, "seconds": 2400, "owned": joinedFree, "price": NSNull()]
            let sold: JSON = ["id": "i-course", "kind": "course", "free": false, "space_id": "c9", "title": w("Chemistry in twelve weeks", "বারো সপ্তাহে রসায়ন", "الكيمياء في اثني عشر أسبوعًا"), "teacher": "T. Sample", "subject": w("Chemistry", "রসায়ন", "الكيمياء"), "lesson_count": 24, "seconds": 0, "owned": false, "price": ["minor": 120000, "currency": "BDT"] as JSON, "buyable": true]
            return try say([mine, free, sold])
        }
        if p.first == "store", p.last == "join", method == "POST" { joinedFree = true; return try say(["id": p[2]] as JSON, 201) }
        if p.first == "store", p.count == 4, let i = items.first(where: { $0.id == p[2] }) { return (MadeUpFilm.picture(1.4, hue: i.hue), 200) }
        if p == ["me", "learning"] { return try say(learning()) }
        if p.first == "me" { return try batches.answer(method, Array(p.dropFirst()), body) }
        guard p.first == "spaces" else { return try no(404, "not_found") }
        if p.count == 1 { return try say([course("c1"), course("c2"), course("c3"), ["id": "k", "type": "class", "name": "A class"] as JSON]) }
        guard ["c1", "c2"].contains(p[1]), p.count > 2 else { return try no(403, "no_access") }
        if p[2] == "files", p.count == 5 {
            if p[4] == "open" { return try say(["id": "f1", "title": w("Notes of this lesson", "এই পাঠের নোট", "ملاحظات هذا الدرس"), "kind": "pdf", "size": notes.count, "url": link("spaces/c1/files/f1/view")] as JSON) }
            return isSigned() ? part(notes) : try no(403, "invalid_signature")
        }
        if p[2] == "exams" { return p[1] == "c1" ? try exams.answer(method, Array(p.dropFirst(3)), r.httpBody ?? Data()) : try say([JSON]()) }
        if p.count == 3 { var all: [JSON] = []; for i in items where i.course == p[1] { all.append(try await row(i, whole: false)) }; return try say(all) }
        guard let n = items.firstIndex(where: { $0.id == p[3] && $0.course == p[1] }) else { return try no(404, "not_found") }
        let i = items[n]
        switch (method, Array(p.dropFirst(4))) {
        case ("GET", []): return try say(await row(i, whole: true))
        case (_, ["done"]): items[n].done = method == "POST"; return try say(await row(items[n], whole: true))
        case ("GET", ["video"]):
            let u = link(p.joined(separator: "/") + "/stream"); return try say(["url": u, "download_url": i.course == "c2" ? u as any Sendable : NSNull()] as JSON)
        case ("GET", ["video", "stream"]): return isSigned() ? part(try await film(i.hue)) : try no(403, "invalid_signature")
        case ("POST", ["progress"]):
            // As the server counts: only new ground, and only when the stretch joins what was reached before.
            let at = body["position"] as? Double ?? 0, long = body["duration"] as? Double ?? 1, played = body["played"] as? Double ?? 0
            if at - played.rounded() <= i.furthest + 2 { items[n].watched = min(long, i.watched + max(0, at - i.furthest)); items[n].furthest = max(at, i.furthest) }
            items[n].at = at.rounded(.down); if items[n].watched >= 0.9 * long, i.watched < 0.9 * long { items[n].done = true }
            return try say(["done": items[n].done, "position": items[n].at, "percent": Int(100 * items[n].watched / long)] as JSON)
        case (_, ["like"]): let on = method == "PUT"; if on != i.liked { items[n].liked = on; items[n].likes += on ? 1 : -1 }; return try say(["likes": items[n].likes, "liked": on] as JSON)
        case ("GET", ["comments"]):
            let mine = said.filter { $0.lesson == i.id }.sorted { $0.at > $1.at }
            return (try JSONSerialization.data(withJSONObject: ["data": mine.map(comment), "meta": ["likes": i.likes, "liked": i.liked, "total": mine.count] as JSON] as JSON), 200)
        case ("POST", ["comments"]): let s = Said(id: "n\(said.count)", lesson: i.id, by: nil, body: body["body"] as? String ?? "", at: now()); said.append(s); return try say(comment(s), 201)
        default:
            guard p.count > 5, let k = said.firstIndex(where: { $0.id == p[5] }) else { return try no(404, "not_found") }
            switch (method, p.last) {
            case (_, "like"): let on = method == "PUT"; if on != said[k].liked { said[k].liked = on; said[k].likes += on ? 1 : -1 }; return try say(["likes": said[k].likes, "liked": on] as JSON)
            case (_, "report"): return try say([:] as JSON, 201)
            default: said.remove(at: k); return (Data(), 204)
            }
        }
    }
}
