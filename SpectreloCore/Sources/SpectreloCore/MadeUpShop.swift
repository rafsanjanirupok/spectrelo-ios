import Foundation

/// A shop for the pictures and the tests: made-up things at made-up prices, answered in the server's own words.
public struct MadeUpShop: Sendable {
    public typealias JSON = [String: any Sendable]
    let language: String, isEmpty: Bool, hasNext: Bool, till: MadeUpTill
    /// `hasNext`: also a batch whose enrolling has not opened.
    public init(language: String, isEmpty: Bool = false, hasNext: Bool = false, till: MadeUpTill = MadeUpTill()) { self.language = language; self.isEmpty = isEmpty; self.hasNext = hasNext; self.till = till }
    public func api() -> API {
        API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { r in
            let path = r.url!.path().split(separator: "/").dropFirst(2).map(String.init), all = isEmpty ? [] : products().map { till.dress($0) }
            func say(_ v: JSON, _ s: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: v), s) }
            if let a = till.answer(r.httpMethod ?? "GET", path, r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:], all, language) { return a }
            if path.count == 2 { return try say(isEmpty ? ["data": all] : ["data": all, "shop": ["level": "hsc", "for_you": ["why": "goes", "ids": ["i-set", "i-moving", "i-lines", "i-bonding"]] as JSON] as JSON]) }
            if path.count == 5, path[3] == "lessons" { return path[4] == "l1" ? try say(["data": ["id": "l1", "title": w("What a wave is", "তরঙ্গ কী", "ما هي الموجة"), "video_kind": "none", "video_url": NSNull(), "body": w("Throw a stone into a pond. Rings run outwards, but a leaf on the water only goes up and down. What travels is the push, not the water.", "পুকুরে একটি ঢিল ছুড়ুন। ঢেউয়ের বৃত্ত বাইরে ছোটে, কিন্তু পানিতে ভাসা পাতা শুধু ওঠে আর নামে। যা এগোয় তা ধাক্কা, পানি নয়।", "ارمِ حجرًا في بركة. تنطلق الحلقات إلى الخارج، أما الورقة على الماء فتصعد وتهبط فقط. ما ينتقل هو الدفعة لا الماء.")] as JSON]) : try say(["code": "not_available"], 404) }
            guard path.count == 3, var p = all.first(where: { $0["id"] as? String == path[2] }) else { return try say(["code": "not_available"], 404) }
            p["details"] = details(path[2]); return try say(["data": p])
        })
    }

    private func w(_ en: String, _ bn: String, _ ar: String) -> String { ["bn": bn, "ar": ar][language] ?? en }
    private func offer(_ normal: Int, _ now: Int, percent: Int?, name: String?, hours: Double?) -> JSON {
        // The made-up server's clock is a day behind on purpose: the time left must not care.
        let clock = Date.now.addingTimeInterval(-86_400)
        var o: JSON = ["normal_minor": normal, "off_minor": normal - now, "now": clock.formatted(.iso8601)]
        o["percent"] = percent; o["name"] = name; o["ends_at"] = hours.map { clock.addingTimeInterval($0 * 3600).formatted(.iso8601) }; return o
    }
    private func item(_ id: String, _ kind: String, _ title: String, _ taka: Int, _ more: JSON = [:]) -> JSON {
        ["id": id, "kind": kind, "title": title, "target_id": "t-\(id)", "price": ["minor": taka * 100, "currency": "BDT"] as JSON, "buyable": true, "enroll_open": true, "payments_open": true, "gateway": "eps", "last_phone": "01700000000", "owned": false].merging(more) { $1 }
    }
    private func products() -> [JSON] { hasNext ? goods() + [item("i-next", "batch", w("The next batch", "পরের ব্যাচ", "الدفعة القادمة"), 1000, ["billing": "whole", "enroll_open": false, "stage": "prereg", "enroll_opens_at": Date.now.addingTimeInterval(9 * 86_400).formatted(.iso8601)])] : goods() }
    private func goods() -> [JSON] {
        let teacher = w("A made-up teacher", "একজন কাল্পনিক শিক্ষক", "معلّم مُختلَق"), month = 30.0 * 86_400
        return [
            item("i-batch", "batch", w("Revision batch", "রিভিশন ব্যাচ", "دفعة المراجعة"), 1200, ["description": w("A plan for each day, exams every week and a teacher who marks your answers.", "প্রতিদিনের পরিকল্পনা, প্রতি সপ্তাহে পরীক্ষা, আর একজন শিক্ষক যিনি আপনার উত্তর দেখে দেন।", "خطة لكل يوم، واختبارات كل أسبوع، ومعلّم يصحّح إجاباتك."),
                "billing": "both", "monthly_price": 30000, "teacher": teacher, "level": "hsc", "offer": offer(160000, 120000, percent: 25, name: "special", hours: 75), "seats": ["few": 9] as JSON,
                "starts_at": Date.now.formatted(.iso8601), "ends_at": Date.now.addingTimeInterval(4 * month).formatted(.iso8601)]),
            item("i-course", "course", w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"), 450, ["teacher": teacher, "lesson_count": 14, "level": "admission", "description": w("Fourteen short lessons, from a swinging string to sound.", "চৌদ্দটি ছোট পাঠ, দুলন্ত সুতা থেকে শব্দ পর্যন্ত।", "أربعة عشر درسًا قصيرًا، من خيط يتأرجح إلى الصوت.")]),
            item("i-set", "ebook_folder", w("All of physics", "পুরো পদার্থবিজ্ঞান", "الفيزياء كاملة"), 480, ["description": w("Every chapter of two papers, with worked examples.", "দুই পত্রের সব অধ্যায়, সমাধান করা উদাহরণসহ।", "كل فصول الورقتين مع أمثلة محلولة."), "level": "hsc", "offer": offer(80000, 48000, percent: 40, name: "limited", hours: 20), "mine": ["n": 2, "of": 9] as JSON, "holders": 40]),
            item("i-law", "ebook", w("Law of contract in short", "সংক্ষেপে চুক্তি আইন", "قانون العقود باختصار"), 220, ["description": w("Offer, acceptance and consideration, each with a short case.", "প্রস্তাব, গ্রহণ ও প্রতিদান, প্রতিটির সাথে একটি ছোট মামলা।", "العرض والقبول والمقابل، مع قضية قصيرة لكل منها.")]),
            item("i-lines", "ebook", w("Straight lines", "সরলরেখা", "الخطوط المستقيمة"), 120, ["level": "hsc", "holders": 25]),
            item("i-bonding", "ebook", w("Chemical bonding", "রাসায়নিক বন্ধন", "الروابط الكيميائية"), 127, ["level": "hsc", "offer": offer(15000, 12750, percent: 15, name: nil, hours: nil), "price": ["minor": 12750, "currency": "BDT"] as JSON]),
            item("i-waves", "ebook", w("Waves and sound", "তরঙ্গ ও শব্দ", "الموجات والصوت"), 140, ["level": "hsc", "owned": true]),
            item("i-moving", "ebook", w("Moving pictures of light", "আলোর চলমান ছবি", "صور متحركة للضوء"), 90, ["format": "animated", "level": "hsc"]),
            item("i-questions", "practice_set", w("Three hundred questions on motion", "গতির তিনশ প্রশ্ন", "ثلاثمئة سؤال عن الحركة"), 80, ["level": "hsc"]),
            item("i-theme", "theme", w("A made-up theme", "একটি কাল্পনিক থিম", "مظهر مُختلَق"), 60),
            ["id": "i-new", "kind": "a kind from next year", "title": "x", "price": ["minor": 100, "currency": "BDT"] as JSON],
        ]
    }
    private func details(_ id: String) -> JSON {
        let learn = [w("The idea behind each formula", "প্রতিটি সূত্রের পেছনের ধারণা", "الفكرة وراء كل قانون"), w("Worked examples, easy to hard", "সহজ থেকে কঠিন সমাধান", "أمثلة محلولة من السهل إلى الصعب"), w("Questions as they come in the exam", "পরীক্ষায় যেমন আসে তেমন প্রশ্ন", "أسئلة كما تأتي في الاختبار")]
        let teacher = w("A made-up teacher", "একজন কাল্পনিক শিক্ষক", "معلّم مُختلَق")
        switch id {
        case "i-batch": return ["learn": learn, "teacher": teacher, "teacher_bio": w("Teaches physics and loves drawings.", "পদার্থবিজ্ঞান পড়ান, আঁকতে ভালোবাসেন।", "يدرّس الفيزياء ويحب الرسم."),
            "includes": [["kind": "course", "title": w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية")] as JSON, ["kind": "exam_bank", "bank": "hsc", "title": "bank", "teacher": ["sets": 4, "days": 30] as JSON,
                "subjects": [["title": "পদার্থবিজ্ঞান ১ম পত্র", "title_en": "Physics 1st paper", "mcq": 600, "cq": 90] as JSON, ["title": "রসায়ন ১ম পত্র", "title_en": "Chemistry 1st paper", "mcq": 550, "cq": 80] as JSON]] as JSON,
                ["kind": "ebook", "title": "পদার্থবিজ্ঞান ১ম পত্র", "books": 10, "pages": 420] as JSON,
                ["kind": "practice_set", "group": "questions", "title": w("Made-up questions on waves", "তরঙ্গের কাল্পনিক প্রশ্ন", "أسئلة مختلقة عن الموجات"), "questions": 120] as JSON] as [JSON],
            "not_included": [w("Printed books", "ছাপা বই", "كتب مطبوعة")], "faq": [["q": w("Can I start late?", "দেরিতে শুরু করা যাবে?", "هل يمكنني البدء متأخرًا؟"), "a": w("Yes. Every lesson stays open until the batch ends.", "হ্যাঁ। ব্যাচ শেষ হওয়া পর্যন্ত সব পাঠ খোলা থাকে।", "نعم. تبقى كل الدروس مفتوحة حتى نهاية الدفعة.")]],
            "week": [w("Saturday to Wednesday: one chapter", "শনি থেকে বুধ: একটি অধ্যায়", "من السبت إلى الأربعاء: فصل واحد"), w("Friday: an exam", "শুক্রবার: একটি পরীক্ষা", "الجمعة: اختبار")],
            "schedule": [["title": w("Questions about waves", "তরঙ্গ নিয়ে প্রশ্ন", "أسئلة عن الموجات"), "starts_at": Date.now.addingTimeInterval(2 * 86_400).formatted(.iso8601), "minutes": 60] as JSON]]
        case "i-course": return ["learn": learn, "teacher": teacher, "sections": [["id": "s1", "title": w("Waves", "তরঙ্গ", "الموجات")]], "counts": ["lessons": 14, "videos": 14, "video_seconds": 9000, "files": 6, "exams": 2, "live": 1, "questions_on": true] as JSON,
            "lessons": [["id": "l1", "title": w("What a wave is", "তরঙ্গ কী", "ما هي الموجة"), "video": true, "files": 1, "seconds": 540, "free_preview": true, "section_id": "s1"] as JSON, ["id": "l2", "title": w("Speed and length", "বেগ ও দৈর্ঘ্য", "السرعة والطول"), "video": true, "files": 0, "seconds": 660, "free_preview": false, "section_id": "s1"] as JSON]]
        case "i-set": return ["learn": learn, "singles_minor": 90000, "books": [["id": "b1", "title": w("Motion", "গতি", "الحركة"), "pages": 60] as JSON, ["id": "b2", "title": w("Force", "বল", "القوة"), "pages": 72] as JSON, ["id": "b3", "title": w("Waves", "তরঙ্গ", "الموجات"), "pages": 64] as JSON]]
        case "i-questions": return ["learn": [String](), "question_count": 300, "samples": [["stem": w("Which of these has a direction?", "কোনটির দিক আছে?", "أي مما يلي له اتجاه؟"), "options": [w("Mass", "ভর", "الكتلة"), w("Speed", "দ্রুতি", "السرعة القياسية"), w("Velocity", "বেগ", "السرعة المتجهة"), w("Time", "সময়", "الزمن")]] as JSON]]
        case "i-theme": return ["learn": [String]()]
        default: return ["learn": learn, "ebook": ["id": "t-\(id)", "author": teacher, "pages": 96, "preview_pages": 8, "download": false,
            "chapters": [["title": w("The idea in short", "সংক্ষেপে মূল কথা", "الفكرة باختصار"), "page": 1] as JSON, ["title": w("Worked examples", "সমাধান করা উদাহরণ", "أمثلة محلولة"), "page": 24] as JSON]] as JSON, "related": [["id": "i-lines", "title": w("Straight lines", "সরলরেখা", "الخطوط المستقيمة")]]]
        }
    }
}
