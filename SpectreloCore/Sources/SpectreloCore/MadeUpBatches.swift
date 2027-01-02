import Foundation

/// One made-up batch with its talk, answered as the server does.
struct MadeUpBatches: Sendable {
    typealias JSON = [String: any Sendable]
    struct Said: Sendable { let id: String, room: String; var body: String?; let by: String?, isMentor: Bool, at: Date }
    let language: Int, now: @Sendable () -> Date
    var said: [Said]
    init(language: Int, now: @escaping @Sendable () -> Date) {
        self.language = language; self.now = now; let t = now()
        func w(_ x: String...) -> String { x[language] }
        said = [Said(id: "m1", room: "chat", body: w("Welcome, everybody. This week we do waves.", "সবাইকে স্বাগত। এই সপ্তাহে আমরা তরঙ্গ পড়ব।", "أهلًا بالجميع. ندرس الموجات هذا الأسبوع."), by: w("Nila Sen", "নীলা সেন", "نيلا سين"), isMentor: true, at: t - 90_000),
                Said(id: "m2", room: "chat", body: w("Is the first test open already?", "প্রথম পরীক্ষাটি কি খুলেছে?", "هل فُتح الاختبار الأول؟"), by: w("Mitu", "মিতু", "ميتو"), isMentor: false, at: t - 7_000),
                Said(id: "m3", room: "chat", body: w("Yes, until Friday.", "হ্যাঁ, শুক্রবার পর্যন্ত।", "نعم، حتى الجمعة."), by: w("Nila Sen", "নীলা সেন", "نيلا سين"), isMentor: true, at: t - 6_500),
                Said(id: "m4", room: "chat", body: nil, by: w("Mitu", "মিতু", "ميتو"), isMentor: false, at: t - 6_000)]
    }
    private func w(_ t: String...) -> String { t[language] }
    private func stamp(_ d: Date) -> String { d.formatted(.iso8601) }
    private func say(_ v: any Sendable, _ status: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["data": v]), status) }
    private func no(_ status: Int, _ code: String) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["code": code, "title": "The made-up server says no"]), status) }
    private var name: String { w("Physics together", "একসঙ্গে পদার্থবিজ্ঞান", "الفيزياء معًا") }
    private var home: JSON {
        let t = now()
        return ["id": "c1", "name": w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"), "lessons": 6, "done": 2, "next_lesson": ["id": "l2", "title": w("The next lesson", "পরের পাঠ", "الدرس التالي")] as JSON,
                "plan": ["id": "n1", "title": w("This week: waves", "এই সপ্তাহ: তরঙ্গ", "هذا الأسبوع: الموجات"), "body": w("Watch the first two lessons.\nSit the first test before Friday.", "প্রথম দুটি পাঠ দেখুন।\nশুক্রবারের আগে প্রথম পরীক্ষা দিন।", "شاهد الدرسين الأولين.\nأدِّ الاختبار الأول قبل الجمعة.")] as JSON,
                "next_live": ["id": "v1", "title": w("Your questions about waves", "তরঙ্গ নিয়ে আপনার প্রশ্ন", "أسئلتك عن الموجات"), "starts_at": stamp(t + 26 * 3600), "ends_at": stamp(t + 27 * 3600), "join_opens_at": stamp(t + 26 * 3600 - 900), "provider": "link"] as JSON,
                "has": ["live": true, "questions": true, "files": true, "notices": true] as JSON,
                "recordings": [["lesson_id": "l1", "title": w("The first class", "প্রথম ক্লাস", "الحصة الأولى"), "held_at": stamp(t - 6 * 86_400), "thumbnail_url": NSNull()] as JSON]]
    }
    var learning: JSON {
        let t = now(), to = stamp(t + 200 * 86_400)
        let mine: [JSON] = [["id": "b1", "title": name, "starts_at": stamp(t - 20 * 86_400), "ends_at": to, "end_label": NSNull()], ["id": "b2", "title": w("Next year's physics", "আগামী বছরের পদার্থবিজ্ঞান", "فيزياء العام القادم"), "starts_at": stamp(t + 40 * 86_400), "ends_at": to, "end_label": NSNull(), "upcoming": true]]
        let waiting: [JSON] = [["id": "b3", "title": w("Chemistry together", "একসঙ্গে রসায়ন", "الكيمياء معًا"), "starts_at": stamp(t + 60 * 86_400), "enroll_opens_at": stamp(t + 30 * 86_400)]]
        return ["batches": mine, "preregistered": waiting, "mentoring": [JSON]()]
    }
    /// Everything the batch gives, as on the website: books by their number, the rest with what they hold.
    private var inside: [JSON] {
        let books = ["u1", "u2", "u5", "u7", "u3", "gone"] + (1...9).map { "p\($0)" }
        let exams: [JSON] = [["id": "bank1", "title": "bank", "bank": "hsc", "counts": ["mcq": 640, "cq": 120] as JSON, "open": true], ["id": "bank2", "title": "bank", "bank": "engineering", "counts": ["mcq": 210, "cq": 40] as JSON, "open": false]]
        let sets: [JSON] = [["id": "ps1", "type": "practice_set", "title": w("Made-up questions on waves", "তরঙ্গের কাল্পনিক প্রশ্ন", "أسئلة مختلقة عن الموجات"), "subject": "physics", "questions": 120, "open": true]]
        let courses: [JSON] = [["id": "c1", "title": w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"), "lessons": 6, "done": 2, "open": true]]
        return [["kind": "ebooks", "ids": books, "count": books.count, "open": books.count - 1], ["kind": "exams", "items": exams, "count": 2, "open": 1], ["kind": "questions", "items": sets, "count": 1, "open": 1], ["kind": "courses", "items": courses, "count": 1, "open": 1],
                ["kind": "a kind from next year", "items": [["id": "z1", "title": w("Something this version does not know", "এই সংস্করণ যা চেনে না", "شيء لا تعرفه هذه النسخة"), "open": true] as JSON], "count": 1, "open": 1]]
    }
    private static func nothingYet(_ title: String) -> [JSON] { [["kind": "questions", "items": [["id": "ps2", "type": "question_set", "title": title, "questions": 30, "open": false] as JSON], "count": 1, "open": 0]] }
    /// `p`: what stands after "me" in the address.
    mutating func answer(_ method: String, _ p: [String], _ body: [String: Any]) throws -> (Data, Int) {
        let t = now(), from = stamp(t - 20 * 86_400), to = stamp(t + 200 * 86_400)
        guard p.count > 1, p[0] == "batches", ["b1", "b2"].contains(p[1]) else { return try no(404, "not_found") }
        if p.count == 2 {
            let b2 = p[1] == "b2"
            return try say(["id": p[1], "as_admin": false, "title": b2 ? w("Next year's physics", "আগামী বছরের পদার্থবিজ্ঞান", "فيزياء العام القادم") : name, "stage": b2 ? "enrolling" : "running", "starts_at": b2 ? stamp(t + 40 * 86_400) : from, "ends_at": to, "end_label": NSNull(), "seats": NSNull(), "archive_until": NSNull(),
                            "mentor": w("Nila Sen", "নীলা সেন", "نيلا سين"), "mentor_bio": w("Has taught physics for nine years.", "নয় বছর ধরে পদার্থবিজ্ঞান পড়াচ্ছেন।", "تدرّس الفيزياء منذ تسع سنوات."), "cover_url": NSNull(), "courses": [JSON](), "home": b2 ? NSNull() : home, "month": NSNull(), "chat": !b2, "messages": !b2, "paid_until": b2 ? NSNull() : to,
                            "ebooks": b2 ? NSNull() : ["count": 12, "folder_id": NSNull()] as JSON, "exam_bank": NSNull(), "inside": b2 ? Self.nothingYet(w("A made-up book for next year", "আগামী বছরের একটি কাল্পনিক বই", "كتاب مختلق للعام القادم")) : inside, "exam_banks": b2 ? [JSON]() : [["id": "bank1", "kind": "hsc", "counts": ["mcq": 640, "cq": 120] as JSON] as JSON]] as JSON)
        }
        switch (method, p[2]) {
        case ("GET", "chat"), ("GET", "mentor"):
            return try say(["messages": said.filter { $0.room == p[2] }.map { m in ["id": m.id, "body": m.body.map { $0 as any Sendable } ?? NSNull(), "author": m.by ?? w("You", "আপনি", "أنت"), "mine": m.by == nil, "mentor": m.isMentor, "can_remove": m.by == nil && m.body != nil, "created_at": stamp(m.at)] as JSON }, "more": false, "can_post": true, "moderator": false] as JSON)
        case ("POST", "chat"), ("POST", "mentor"):
            let words = (body["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines); guard !words.isEmpty, words.count <= 2000 else { return try no(422, "validation") }
            let id = "n\(said.count)"; said.append(Said(id: id, room: p[2], body: words, by: nil, isMentor: false, at: t)); return try say(["id": id] as JSON, 201)
        case ("DELETE", "messages") where p.count == 4: guard let i = said.firstIndex(where: { $0.id == p[3] }) else { return try no(404, "not_found") }; guard said[i].by == nil else { return try no(403, "forbidden") }; said[i].body = nil; return (Data(), 204)
        case ("POST", "messages") where p.last == "report": return (Data(), 204)
        default: return try no(404, "not_found") // the mentor's own pages
        }
    }
}
