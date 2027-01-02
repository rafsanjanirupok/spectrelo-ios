import Foundation

/// The assistant without an account and without any AI: made-up pages and answers that live on the phone, in the server's own shape.
public actor MadeUpAssistant {
    private typealias JSON = [String: any Sendable]
    private let language: String
    private var talks: [(id: String, title: String, scope: JSON, messages: [JSON])] = [], made = 0
    private var explained: Set<String> = []
    private var drafts: [JSON] = []
    /// Requests that would have used AI.
    public private(set) var used = 0
    public init(language: String = "en", isNew: Bool = false) {
        self.language = language
        if !isNew { drafts = [Self.draft("d1", language, page: 3), Self.draft("d2", language, page: nil)] }
        if !isNew { talks = [Self.first(language)] }
    }
    public nonisolated func api() -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { try await self.answer($0) }) }

    private static func w(_ l: String, _ en: String, _ bn: String, _ ar: String) -> String { l == "bn" ? bn : l == "ar" ? ar : en }
    private static func file(_ l: String) -> String { w(l, "My notes on waves", "তরঙ্গ নিয়ে আমার নোট", "ملاحظاتي عن الموجات") }
    static func pageWords(_ l: String) -> String {
        w(l, "A wave carries energy from one place to another. The water itself does not travel with it: a cork on a pond only goes up and down.\nThe distance from one crest to the next is the wavelength. The number of crests that pass in a second is the frequency.\nMultiply the two and you have the speed of the wave.",
          "তরঙ্গ এক জায়গা থেকে আরেক জায়গায় শক্তি নিয়ে যায়। পানি নিজে তার সঙ্গে যায় না: পুকুরে ভাসা কর্ক শুধু ওপরে-নিচে নড়ে।\nএক চূড়া থেকে পরের চূড়ার দূরত্ব হলো তরঙ্গদৈর্ঘ্য। এক সেকেন্ডে যত চূড়া পার হয় তা কম্পাঙ্ক।\nদুটি গুণ করলে তরঙ্গের বেগ পাওয়া যায়।",
          "تنقل الموجة الطاقة من مكان إلى آخر. أما الماء نفسه فلا ينتقل معها: الفلينة على البركة تصعد وتهبط فقط.\nالمسافة من قمة إلى التالية هي الطول الموجي. وعدد القمم التي تمر في الثانية هو التردد.\nاضرب الاثنين تحصل على سرعة الموجة.")
    }
    /// With a page: one with options, from the file. Without: a card from a note.
    private static func draft(_ id: String, _ l: String, page: Int?) -> JSON {
        let course: JSON = ["id": "o1", "name": w(l, "Physics", "পদার্থবিজ্ঞান", "الفيزياء")]
        guard let page else {
            return ["id": id, "type": "flashcard", "status": "draft", "course": course, "stem": w(l, "What moves along with a wave?", "তরঙ্গের সঙ্গে কী এগিয়ে যায়?", "ما الذي ينتقل مع الموجة؟"), "model_answer": w(l, "Energy. The water only goes up and down.", "শক্তি। পানি শুধু ওপরে-নিচে ওঠানামা করে।", "الطاقة. أما الماء فيصعد ويهبط فقط."), "difficulty": 1, "origin": ["kind": "note", "id": "n1"] as JSON]
        }
        let options: [JSON] = [["id": "a", "text": w(l, "The water", "পানি", "الماء")], ["id": "b", "text": w(l, "Energy", "শক্তি", "الطاقة")], ["id": "c", "text": w(l, "The cork", "কর্ক", "الفلينة")]]
        return ["id": id, "type": "single_best", "status": "draft", "course": course, "stem": w(l, "What does a wave carry from one place to another?", "তরঙ্গ এক জায়গা থেকে আরেক জায়গায় কী নিয়ে যায়?", "ماذا تنقل الموجة من مكان إلى آخر؟"), "options": options, "correct_option_ids": ["b"], "explanation": w(l, "A cork on a pond only goes up and down.", "পুকুরে ভাসা কর্ক শুধু ওপরে-নিচে ওঠানামা করে।", "الفلينة على البركة تصعد وتهبط فقط."), "difficulty": 2, "source": ["id": "own1", "title": file(l), "kind": "pdf", "page": page] as JSON]
    }
    private static func cited(_ l: String) -> JSON {
        ["claims": [
            ["text": w(l, "A wave carries energy, not water.", "তরঙ্গ শক্তি বহন করে, পানি নয়।", "تنقل الموجة الطاقة لا الماء."), "cites": [1], "basis": "source"] as JSON,
            ["text": w(l, "So a boat far from the shore is lifted, but not pushed towards it.", "তাই তীর থেকে দূরের নৌকা ওপরে ওঠে, কিন্তু তীরের দিকে সরে না।", "لذلك يرتفع القارب البعيد عن الشاطئ ولا يُدفع نحوه."), "cites": [1, 2], "basis": "inference"] as JSON],
         "citations": [
            ["n": 1, "source_id": "own1", "source_title": file(l), "version": 1, "page": 3, "snippet": w(l, "a cork on a pond only goes up and down", "পুকুরে ভাসা কর্ক শুধু ওপরে-নিচে নড়ে", "الفلينة على البركة تصعد وتهبط فقط"), "status": "ok", "origin": "text"] as JSON,
            ["n": 2, "kind": "audio", "audio_item_id": "rec1", "source_title": w(l, "Class of Monday", "সোমবারের ক্লাস", "درس الاثنين"), "start_ms": 754_000, "snippet": w(l, "the boat goes up, not along", "নৌকা ওঠে, এগোয় না", "القارب يصعد ولا يتقدم"), "status": "ok"] as JSON],
         "gaps": w(l, "how strong the wind has to be", "বাতাস কত জোরে হতে হয়", "مقدار قوة الريح اللازمة")]
    }
    private static func reading(_ l: String, _ days: Int) -> JSON {
        let physics = w(l, "Physics", "পদার্থবিজ্ঞান", "الفيزياء"), rate = w(l, "Reaction rate", "বিক্রিয়ার হার", "سرعة التفاعل")
        let findings: [JSON] = [
            ["text": w(l, "Reaction rate is your weakest topic. Ten questions today would show whether it is getting better.", "বিক্রিয়ার হার আপনার সবচেয়ে দুর্বল টপিক। আজ দশটি প্রশ্ন করলে বোঝা যাবে উন্নতি হচ্ছে কি না।", "سرعة التفاعل أضعف موضوعاتك. عشرة أسئلة اليوم تُظهر إن كنت تتحسن."), "metric_ids": ["acc.topic.t4"], "action": ["type": "practice", "topic_id": "t4"] as JSON],
            ["text": w(l, "In physics you are often quick but wrong. Read the question once more before you answer.", "পদার্থবিজ্ঞানে আপনি প্রায়ই দ্রুত কিন্তু ভুল উত্তর দেন। উত্তর দেওয়ার আগে প্রশ্নটি আরেকবার পড়ুন।", "في الفيزياء تجيب غالبًا بسرعة لكن خطأً. اقرأ السؤال مرة أخرى قبل الإجابة."), "metric_ids": ["pace.s1", "pace.s1.quick_wrong"], "action": NSNull()],
            ["text": w(l, "Eight cards wait for review. They take a few minutes.", "আটটি কার্ড রিভিউয়ের অপেক্ষায় আছে। কয়েক মিনিট লাগবে।", "ثماني بطاقات تنتظر المراجعة، ولن تأخذ سوى دقائق."), "metric_ids": ["due.backlog", "activity.days"], "action": ["type": "review", "topic_id": NSNull()] as JSON],
        ]
        let metrics: JSON = [
            "acc.topic.t4": ["kind": "accuracy", "label": rate, "value": 0.45, "n": 20, "topic_id": "t4"] as JSON,
            "pace.s1": ["kind": "pace", "label": physics, "value": 0.7, "n": 33, "seconds": 84, "timed": 30] as JSON,
            "pace.s1.quick_wrong": ["kind": "count", "label": "Physics: quick and wrong", "label_key": "pace_quick_wrong", "label_params": ["subject": physics], "value": 6, "of": 30] as JSON,
            "due.backlog": ["kind": "count", "label": "Reviews due now", "label_key": "dueBacklog", "value": 8] as JSON,
            "activity.days": ["kind": "count", "label": "Days with answers", "label_key": "activityDays", "value": 12, "of_days": days] as JSON,
        ]
        return ["status": "ok", "attempts": 82, "needed": 10, "window": ["days": days] as JSON, "summary": w(l, "You answer regularly, and most of it is right. One topic pulls the rest down.", "আপনি নিয়মিত উত্তর দিচ্ছেন, আর বেশির ভাগই সঠিক। একটি টপিক বাকিগুলোকে পিছিয়ে দিচ্ছে।", "أنت تجيب بانتظام، ومعظم إجاباتك صحيحة. موضوع واحد يُضعف الباقي."), "findings": findings,
                "uncertainty": w(l, "Reaction rate rests on 20 answers only.", "বিক্রিয়ার হারের হিসাব মাত্র ২০টি উত্তরের ওপর।", "سرعة التفاعل مبنية على 20 إجابة فقط."), "metrics": metrics, "topics": ["t4": rate], "generated_at": "2026-12-30T04:00:00Z", "cached": false]
    }
    private static func first(_ l: String) -> (String, String, JSON, [JSON]) {
        let q = w(l, "Does the water move along with a wave?", "তরঙ্গের সঙ্গে কি পানি এগিয়ে যায়?", "هل يتحرك الماء مع الموجة؟")
        return ("talk1", q, ["type": "all", "id": NSNull(), "label": NSNull()], [question("m1", q), answer("m2", to: "m1", l)])
    }
    private static func question(_ id: String, _ text: String) -> JSON { ["id": id, "role": "user", "kind": "question", "text": text] }
    private static func answer(_ id: String, to q: String, _ l: String) -> JSON { cited(l).merging(["id": id, "role": "assistant", "kind": "answer", "reply_to_id": q]) { $1 } }
    private func head(_ i: Int) -> JSON { ["id": talks[i].id, "title": talks[i].title, "scope": talks[i].scope, "updated_at": Date.now.formatted(.iso8601)] }
    private func give(_ v: any Sendable, _ code: Int = 200) throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: v), code) }

    private var includes = false
    private var recording: JSON { ["id": "au1", "title": Self.w(language, "Waves, lecture 4", "তরঙ্গ, লেকচার ৪", "الموجات، المحاضرة 4"), "lines": 4, "included": includes, "archived": false] }

    /// The made-up search for a place: sure, not sure, nothing, and a question back from "AI".
    private static func place(_ q: String, ai: Bool, _ l: String) -> JSON {
        func page(_ id: String, _ to: String, _ t: String, steps: String? = nil) -> JSON { ["kind": steps == nil ? "page" : "place", "id": id, "to": to, "title": t, "steps": steps.map { $0 as any Sendable } ?? NSNull()] }
        func says(_ words: String?, _ places: [JSON], back: Bool = false, maybe: Bool = false, _ helper: String, _ button: String) -> JSON { ["answer": words.map { $0 as any Sendable } ?? NSNull(), "ask_back": back, "maybe": maybe, "places": places, "source": places.isEmpty ? "none" : "search", "ai": helper, "ai_button": button] }
        let low = q.lowercased(), results = page("performance", "/performance", w(l, "My analysis", "আমার বিশ্লেষণ", "تحليلي")), marks = page("marks", "/study/marks", w(l, "Marks", "নম্বর", "الدرجات"))
        let key = page("change-password", "/settings", w(l, "Change or reset your password", "পাসওয়ার্ড বদলান", "تغيير كلمة المرور"), steps: w(l, "Settings → Account → Password", "সেটিংস → অ্যাকাউন্ট → পাসওয়ার্ড", "الإعدادات ← الحساب ← كلمة المرور"))
        let book: JSON = ["kind": "site", "id": "s1", "group": "ebooks", "title": w(l, "Waves, a made-up book", "তরঙ্গ, একটি কাল্পনিক বই", "الموجات، كتاب مختلق"), "hit": ["id": "u1", "owned": true] as JSON]
        if ai { return says(w(l, "Do you mean the marks of an exam, or your average of the semester?", "আপনি কি পরীক্ষার নম্বর, নাকি সেমিস্টারের গড় খুঁজছেন?", "هل تقصد درجات اختبار أم معدّل الفصل؟"), [], back: true, "used", "off") }
        if ["password", "পাসওয়ার্ড", "المرور"].contains(where: low.contains) { return says(w(l, "You change it in the settings.", "সেটিংস থেকে বদলানো যায়।", "تغيّرها من الإعدادات."), [key], "not_needed", "off") }
        if ["result", "ফল", "نتائج"].contains(where: low.contains) { return says(nil, [results, marks], maybe: true, "not_asked", "available") }
        if ["hsc", "এইচএসসি"].contains(where: low.contains) {
            let plan = page("hsc_planner", "/plan/hsc", w(l, "HSC study planner", "HSC পড়ার পরিকল্পনা", "مخطط دراسة HSC")).merging(["levels": ["hsc"], "front": false] as JSON) { $1 }
            return says(nil, [plan], maybe: true, "not_asked", "available")
        }
        if ["boi", "book", "বই", "كتب"].contains(where: low.contains) { return says(nil, [page("library", "/ebooks", w(l, "Ebooks", "ইবুক", "الكتب الإلكترونية")), book], maybe: true, "not_asked", "used_up") }
        return says(nil, [], "off", "off")
    }
    private func answer(_ r: URLRequest) async throws -> (Data, Int) {
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), way = r.httpMethod ?? "GET"
        let said = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        func pause() async throws { try await Task.sleep(for: .milliseconds(700)) }
        switch (way, p.joined(separator: "/")) {
        case ("POST", "ai/ask"): try await pause(); return try give(["data": Self.place(said["q"] as? String ?? "", ai: said["ai"] as? Bool ?? false, language)])
        case ("GET", "ai/assistant/sources"):
            return try give(["data": [["id": "own1", "title": Self.file(language), "course_id": "o1", "searchable": true] as JSON, ["id": "own3", "title": Self.w(language, "A locked file", "একটি তালাবদ্ধ ফাইল", "ملف مقفل"), "searchable": false, "reason": "no_text"] as JSON]])
        case ("GET", "ai/assistant/recordings"): return try give(["data": [recording]])
        case ("PUT", "ai/assistant/recordings/au1"): includes = said["included"] as? Bool ?? false; return try give(["data": recording])
        case ("GET", "ai/conversations"): return try give(["data": talks.indices.map { head($0) }])
        case ("DELETE", "ai/conversations"): let n = talks.count; talks = []; return try give(["data": ["deleted": n]])
        case ("POST", "tools/packet/preview"):
            return try give(["data": ["items": [["pages": [["page": 3, "text": Self.pageWords(language)] as JSON]]]]])
        case ("POST", "ai/explain-passage/peek"): return try give(["data": ["cached": explained.contains(said["quote"] as? String ?? "")]])
        case ("POST", "ai/explain-passage"):
            let q = said["quote"] as? String ?? "", was = !explained.insert(q).inserted
            if !was { used += 1; try await pause() }
            return try give(["data": Self.cited(said["language"] as? String ?? language).merging(["found": true, "id": "e1", "cached": was]) { $1 }])
        case ("GET", _) where p.starts(with: ["ai", "why-wrong"]): return try give(["data": ["has_sources": true, "cached": false]])
        case ("POST", _) where p.starts(with: ["ai", "why-wrong"]):
            used += 1; try await pause()
            return try give(["data": Self.cited(language).merging(["found": true, "id": "e2", "cached": false, "mnemonic": Self.w(language, "Cork up, cork down, never to town.", "কর্ক ওঠে, কর্ক নামে, থাকে নিজের ধামে।", "فلينة تصعد، فلينة تهبط، ومكانها لا يتغير.")]) { $1 }])
        case ("POST", "insights/analysis"): used += 1; try await pause(); return try give(["data": Self.reading(language, said["days"] as? Int ?? 30)])
        case ("POST", "insights/morning-plan"):
            used += 1; try await pause()
            let blocks: [JSON] = [
                ["title": Self.w(language, "Review the cards that wait", "বাকি কার্ডগুলো রিভিউ", "مراجعة البطاقات المنتظرة"), "minutes": 20, "activity": "review", "topic_id": NSNull(), "course_id": NSNull(), "start": "17:00"],
                ["title": Self.w(language, "Ten questions on waves", "তরঙ্গের দশটি প্রশ্ন", "عشرة أسئلة عن الأمواج"), "minutes": 25, "activity": "practice", "topic_id": "t1", "course_id": "o1", "start": NSNull()],
            ]
            let slots: [JSON] = [["start": "16:30", "end": "18:00"]]
            return try give(["data": ["status": "draft", "date": "2026-12-30", "blocks": blocks, "slots": slots, "topics": ["t1": Self.w(language, "Waves", "তরঙ্গ", "الأمواج")], "generated_at": "2026-12-30T10:00:00Z"] as JSON])
        case ("POST", "insights/weekly-note"):
            used += 1; try await pause()
            func pair(_ a: Int, _ b: Int) -> JSON { ["kind": "count", "label": "Count", "this_week": a, "last_week": b] }
            let share: JSON = ["kind": "accuracy", "label": "Fresh accuracy", "this_week": ["value": 0.72, "n": 40] as JSON, "last_week": ["value": 0.64, "n": 31] as JSON]
            let focus: JSON = ["text": Self.w(language, "Take the reviews first: eight are waiting.", "আগে রিভিউগুলো নিন: আটটি অপেক্ষায় আছে।", "ابدأ بالمراجعات: ثمانٍ تنتظر."), "metric_ids": ["due.backlog"], "topic_id": NSNull()]
            let numbers: JSON = ["week.active_days": pair(5, 3), "week.minutes": pair(210, 150), "week.answers": pair(64, 51), "week.fresh_accuracy": share, "due.backlog": ["kind": "count", "label": "Reviews due now", "value": 8] as JSON]
            return try give(["data": ["status": "ok", "note": Self.w(language, "You studied on five days, two more than last week, and more answers were right.", "আপনি পাঁচ দিন পড়েছেন, গত সপ্তাহের চেয়ে দুই দিন বেশি, আর বেশি উত্তর ঠিক হয়েছে।", "درست خمسة أيام، أكثر بيومين من الأسبوع الماضي، وزادت الإجابات الصحيحة."), "focus": focus, "metrics": numbers, "generated_at": "2026-12-30T10:00:00Z", "cached": false] as JSON])
        case ("POST", "ai/viva/compare"):
            used += 1; try await pause()
            return try give(["data": ["covered": [Self.w(language, "Names the quantity", "রাশিটির নাম বলে", "تسمّي الكمية")], "missed": [Self.w(language, "Gives the unit", "একক বলে", "تذكر الوحدة")], "unsure": [String]()] as JSON])
        case ("POST", "ai/structured/compare"):
            used += 1; try await pause()
            let answers = said["answers"] as? [String: String] ?? [:]
            let has: [JSON] = [["text": Self.w(language, "Names the quantity", "রাশিটির নাম বলে", "تسمّي الكمية"), "part": "a", "point": 1]], misses: [JSON] = [["text": Self.w(language, "Gives the unit", "একক দেয়", "تذكر الوحدة"), "part": "a", "point": 2]]
            let parts: [JSON] = answers.keys.sorted().map { k in
                let isAnswered = answers[k]?.isEmpty == false
                return ["id": k, "answered": isAnswered, "covered": has, "missed": misses, "unsure": [JSON]()]
            }
            return try give(["data": ["parts": parts] as JSON])
        case ("POST", "ai/cloze-blanks"):
            used += 1; try await pause()
            let words = (said["text"] as? String ?? "").split(whereSeparator: { !$0.isLetter }), longest = words.max { $0.count < $1.count }.map(String.init)
            return try give(["data": ["blanks": [longest].compactMap { $0 }] as JSON])
        case ("POST", "ai/discovery"):
            used += 1; try await pause()
            let new: JSON = ["name": Self.w(language, "Statistics", "পরিসংখ্যান", "الإحصاء"), "existing_course_id": NSNull(), "confidence": "high", "topics": [Self.w(language, "Averages", "গড়", "المتوسطات"), Self.w(language, "Probability", "সম্ভাবনা", "الاحتمالات")]]
            let there: JSON = ["name": Self.w(language, "Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "existing_course_id": "o1", "confidence": "medium", "topics": [Self.w(language, "Light", "আলো", "الضوء")]]
            return try give(["data": ["basis": ["institution": NSNull(), "programme": Self.w(language, "A made-up programme", "বানানো একটি প্রোগ্রাম", "برنامج مُختلق"), "year": 1] as JSON, "courses": [new, there]] as JSON])
        case ("POST", "ai/question-meta"):
            used += 1; try await pause()
            return try give(["data": ["tags": [Self.w(language, "waves", "তরঙ্গ", "أمواج"), Self.w(language, "sound", "শব্দ", "صوت")], "difficulty": 2, "topic": NSNull()] as JSON])
        case ("POST", _) where p.first == "references" && p.last == "summary":
            used += 1; try await pause()
            return try give(["data": ["aim": "To see whether drawing a wave helps students to remember it.", "method": "Two made-up groups read the same page; one of them also drew it.", "finding": NSNull()] as JSON])
        case ("POST", _) where p.starts(with: ["ai", "mock-debrief"]):
            used += 1; try await pause()
            let line: JSON = ["key": "topic_cost", "text": Self.w(language, "Waves cost you the most. Do ten questions on it tomorrow.", "তরঙ্গে আপনার সবচেয়ে বেশি নম্বর গেছে। কাল এর দশটি প্রশ্ন করুন।", "كلّفتك الأمواج أكثر الدرجات. حلّ عشرة أسئلة عنها غدًا."), "question_ids": [String]()]
            return try give(["data": ["lines": [line]] as JSON])
        case ("POST", _) where p.starts(with: ["ai", "dictionary"]):
            if p.last == "glossary" { return try give(["data": ["id": "g9"] as JSON], 201) }
            used += 1; try await pause()
            return try give(["data": ["term": p[2], "language": language, "text": Self.w(language, "Think of a straw in a glass of water: it looks bent at the surface. Light changes its direction there.", "পানির গ্লাসে একটি নলের কথা ভাবুন: পৃষ্ঠে সেটি বাঁকা দেখায়। আলো সেখানে দিক বদলায়।", "تخيّل قشة في كوب ماء: تبدو منحنية عند السطح. هناك يغيّر الضوء اتجاهه.")] as JSON])
        case ("GET", "ai/drafts"): return try give(["data": drafts])
        case ("POST", "ai/study-pack/terms"): return try give(["data": [["id": "g1"]]], 201)
        case ("POST", "ai/study-pack"):
            used += 1; try await pause(); made += 1
            let isSound = said["audio_item_id"] is String, cards = said["cards"] as? Int ?? 5 > 0 ? [Self.draft("n\(made)", language, page: isSound ? nil : 3)] : []
            func at(_ page: Int, _ v: JSON) -> JSON { var v = v; if isSound { v["at"] = page * 10 } else { v["page"] = page }; return v }
            drafts.insert(contentsOf: cards, at: 0)
            let outline: [JSON] = [at(1, ["text": Self.w(language, "What a wave is", "তরঙ্গ কী", "ما الموجة"), "level": 1]), at(1, ["text": Self.w(language, "A wave carries energy, not water.", "তরঙ্গ শক্তি বহন করে, পানি নয়।", "تنقل الموجة الطاقة لا الماء."), "level": 2])]
            let terms: [JSON] = [at(1, ["term": Self.w(language, "Wavelength", "তরঙ্গদৈর্ঘ্য", "الطول الموجي"), "definition": Self.w(language, "The distance from one crest to the next.", "এক চূড়া থেকে পরের চূড়ার দূরত্ব।", "المسافة من قمة إلى التالية.")])]
            let origin: JSON = ["kind": isSound ? "audio" : "source", "id": (isSound ? said["audio_item_id"] : said["source_id"]) as? String ?? "", "title": Self.file(language)]
            return try give(["data": ["origin": origin, "outline": outline, "terms": terms, "cards": cards, "course_id": orNull(said["course_id"] as? String)] as JSON], 201)
        case ("POST", _) where p.first == "doubts" && p.last == "draft-question":
            drafts.insert(Self.draft("d9", language, page: nil), at: 0)
            return try give(["data": drafts[0]], 201)
        case ("POST", _) where p.starts(with: ["ai", "drafts"]) && p.count == 4, ("DELETE", _) where p.starts(with: ["ai", "drafts"]) && p.count == 3:
            drafts.removeAll { $0["id"] as? String == p[2] }
            if way == "DELETE" { return (Data(), 204) }
            return try give(["data": ["id": p[2]] as JSON])
        case ("POST", "ai/drafts"), ("POST", _) where p.last == "rework":
            used += 1; try await pause(); made += 1
            let new = Self.draft("n\(made)", language, page: said["note_id"] == nil ? 3 : nil)
            drafts.insert(new, at: 0)
            return try give(["data": [new], "meta": ["saved": 1, "left_out": [Int]()] as JSON] as JSON, 201)
        case ("POST", _) where p.first == "doubts":
            used += 1; try await pause()
            return try give(["data": ["id": p[1], "ai_proposal": Self.cited(language).merging(["question_text": "?"]) { $1 }] as JSON, "meta": ["found": true] as JSON])
        case ("POST", "ai/reports"): return try give(["data": ["id": "r"]], 201)
        case ("GET", "search"):
            let c: JSON = ["id": "o1", "name": Self.w(language, "Physics", "পদার্থবিজ্ঞান", "الفيزياء")], q = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "q" }?.value ?? ""
            let note = Self.w(language, "What moves in a wave", "তরঙ্গে কী নড়ে", "ما الذي يتحرك في الموجة"), title = Self.file(language), found = Self.w(language, "a cork on a pond only goes up and down", "পুকুরে ভাসা কর্ক শুধু ওপরে-নিচে নড়ে", "الفلينة على البركة تصعد وتهبط فقط")
            var data: JSON = [:]
            if note.localizedStandardContains(q) { data["notes"] = [["id": "n1", "title": note, "course": c] as JSON] }
            if (title + " " + found).localizedStandardContains(q) { data["sources"] = [["id": "own1", "title": title, "page": 3, "subtitle": found, "named": title.localizedStandardContains(q)] as JSON] }
            let bank = Self.w(language, "the bank of the river", "নদীর পাড়, ইংরেজিতে bank", "ضفة النهر، بالإنجليزية bank")
            if bank.localizedStandardContains(q) { data["sources"] = [["id": "own1", "title": title, "page": 2, "subtitle": bank, "named": false] as JSON] }
            let club = Self.w(language, "Wave study class", "তরঙ্গ পড়ার ক্লাস", "صف دراسة الموجات"), free = Self.w(language, "Waves for beginners", "নতুনদের জন্য তরঙ্গ", "الموجات للمبتدئين")
            if club.localizedStandardContains(q) { data["classes"] = [["id": "k1", "title": club, "subtitle": NSNull(), "in": true] as JSON] }
            if free.localizedStandardContains(q) { data["site_courses"] = [["id": "s9", "title": free, "subtitle": NSNull(), "in": false] as JSON, ["id": "c1", "title": free, "subtitle": NSNull(), "in": true] as JSON] }
            let vectors = Self.w(language, "Vectors", "ভেক্টর", "المتجهات"), list = Self.w(language, "Mathematics, a made-up list", "গণিত, একটি বানানো তালিকা", "الرياضيات، قائمة مختلقة")
            let other: JSON = ["levels": ["hsc", "admission"], "front": false]
            if vectors.localizedStandardContains(q) { data["bank_chapters"] = [(["id": "b1", "title": vectors, "subtitle": NSNull(), "to": "/exam-bank/chapters/b1"] as JSON).merging(other) { $1 }] }
            if list.localizedStandardContains(q) { data["chapter_lists"] = [(["id": "y2", "title": list, "subtitle": NSNull(), "to": "/study?lists=y2"] as JSON).merging(other) { $1 }] }
            return try give(["data": data])
        case ("POST", "ai/conversations"):
            made += 1; let q = said["question"] as? String ?? ""
            talks.insert(("new\(made)", q, ["type": said["scope_type"] as? String ?? "all", "id": orNull(said["scope_id"] as? String)], []), at: 0)
            return try await reply(q, 0)
        default: break
        }
        guard p.count >= 3, p[0] == "ai", p[1] == "conversations", let i = talks.firstIndex(where: { $0.id == p[2] }) else { return (Data(), 404) }
        switch (way, p.count) {
        case ("GET", 3): return try give(["data": head(i).merging(["messages": talks[i].messages]) { $1 }])
        case ("DELETE", 3): talks.remove(at: i); return (Data(), 204)
        case ("POST", 4): return try await reply(said["question"] as? String ?? "", i)
        case ("POST", 6):
            guard let m = talks[i].messages.first(where: { $0["id"] as? String == p[4] }), let q = m["reply_to_id"] as? String else { return (Data(), 404) }
            if let old = talks[i].messages.first(where: { $0["kind"] as? String == "general" && $0["reply_to_id"] as? String == q }) { return try give(["message": old]) }
            used += 1; made += 1
            let g: JSON = ["id": "g\(made)", "role": "assistant", "kind": "general", "reply_to_id": q, "text": Self.w(language, "In general, a made-up answer stands here. It does not come from your files.", "সাধারণভাবে, এখানে একটি কাল্পনিক উত্তর আছে। এটি আপনার ফাইল থেকে নয়।", "بوجه عام، هنا إجابة مُختلَقة. وهي ليست من ملفاتك.")]
            talks[i].messages.append(g); return try give(["message": g], 201)
        default: return (Data(), 404)
        }
    }
    /// A question with "moon" in it, in the app's languages, is not answered by the made-up pages.
    private func reply(_ q: String, _ at: Int) async throws -> (Data, Int) {
        let id = talks[at].id; try await Task.sleep(for: .milliseconds(900)); guard let i = talks.firstIndex(where: { $0.id == id }) else { return (Data(), 404) }
        made += 1; let ask = Self.question("q\(made)", q), isFar = ["moon", "চাঁদ", "القمر"].contains { q.localizedCaseInsensitiveContains($0) }
        if !isFar { used += 1 }
        let back = isFar ? ["id": "a\(made)", "role": "assistant", "kind": "not_found", "reason": "no_match", "reply_to_id": "q\(made)"] as JSON : Self.answer("a\(made)", to: "q\(made)", language)
        talks[i].messages += [ask, back]
        return try give(["data": head(i), "messages": [ask, back]] as JSON, 201)
    }
}
