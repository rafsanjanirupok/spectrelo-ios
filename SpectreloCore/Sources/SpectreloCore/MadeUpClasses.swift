import Foundation

/// Made-up classes for guests and pictures: they live on the phone and answer as the server does. No real person, no real class.
public actor MadeUpClasses {
    typealias JSON = [String: any Sendable]
    struct Post { let id: String, by: String; var words: String, detail = ""; let at: Date; var removed = false }
    /// Who is in the classes. "me" is the student.
    static let names = ["p1": ["Sadia Noor", "সাদিয়া নূর", "سعدية نور"], "p2": ["Arif Hasan", "আরিফ হাসান", "عارف حسن"], "p3": ["Mitu Das", "মিতু দাস", "ميتو داس"], "p4": ["Nabil Khan", "নাবিল খান", "نبيل خان"], "p5": ["Tuli Roy", "তুলি রায়", "تولي روي"], "me": ["You", "আপনি", "أنت"]]
    let language: Int, now: @Sendable () -> Date, zone: TimeZone
    var rooms = ["k1"], read: Set = ["n3", "n4"], answered: Set<String> = [], votes: [String: String] = [:], hidden: [String] = []
    var questions: [Post] = [], answers: [String: [Post]] = [:], helped: [String: String] = [:], messages: [Post] = [], inGroups: Set = ["g1"], ownGroups: [String: String] = [:], groupTasks: [JSON]?, groupMeetings: [JSON] = [], added: Set<String> = []
    var count = 0
    /// Classes the student started here.
    var own: [String: MadeUpOwnClass] = [:]
    /// The student is an approved tutor with one course.
    let teaches: Bool
    private var began = false

    public init(language: String, teaches: Bool = false, zone: TimeZone = .current, now: @escaping @Sendable () -> Date = { .now }) {
        self.language = ["en", "bn", "ar"].firstIndex(of: language) ?? 0; self.now = now; self.zone = zone; self.teaches = teaches
    }
    public nonisolated func api(language: String) -> API { API(base: URL(string: "https://made.up/api/v1")!, language: language, transport: { [self] in try await answer($0) }, uploader: { [self] r, file, tell in
        for i in 1...6 { try await Task.sleep(for: .milliseconds(120)); tell(Double(i) / 6) }
        if r.httpMethod == "PUT" { // a part of a video: how long it is, and where it belongs
            let at = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "offset" }?.value ?? ""
            var r = r; r.httpBody = try JSONSerialization.data(withJSONObject: ["offset": Int(at) ?? -1, "length": try Data(contentsOf: file).count]); return try await answer(r)
        }
        var r = r; r.httpBody = try JSONSerialization.data(withJSONObject: Self.fields(of: file)); return try await answer(r)
    }) }

    /// The words of a sent form, without its file.
    static func fields(of file: URL) throws -> [String: String] {
        let all = String(decoding: try Data(contentsOf: file), as: UTF8.self)
        var out: [String: String] = [:]
        for m in all.matches(of: /name="([a-z_]+)"\r\n\r\n([^\r]*)\r\n/) { out[String(m.1)] = String(m.2) }
        return out
    }
    func w(_ t: String...) -> String { t[language] }
    func name(_ p: String) -> String { Self.names[p]?[language] ?? p }
    func stamp(_ d: Date) -> String { d.formatted(.iso8601) }
    func ago(_ hours: Double) -> String { stamp(now() - hours * 3600) }
    func or(_ v: (any Sendable)?) -> any Sendable { v ?? NSNull() }
    func say(_ v: any Sendable, _ status: Int = 200, meta: JSON? = nil) throws -> (Data, Int) { var a: JSON = ["data": v]; if let meta { a["meta"] = meta }; return (try JSONSerialization.data(withJSONObject: a), status) }
    func no(_ status: Int, _ code: String, _ title: String = "") throws -> (Data, Int) { (try JSONSerialization.data(withJSONObject: ["code": code, "title": title]), status) }
    func hiddenID(_ p: String) -> String? { hidden.contains(p) ? "h-\(p)" : nil }

    private func room(_ id: String) -> JSON {
        ownRoom(id) ?? ["id": id, "type": "class", "name": id == "k1" ? w("Physics, first year", "পদার্থবিজ্ঞান, প্রথম বর্ষ", "الفيزياء، السنة الأولى") : w("Evening study class", "সান্ধ্য পড়ার ক্লাস", "صف الدراسة المسائي"),
         "department": w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), "term_label": id == "k1" ? w("Autumn term", "শরৎ সেমিস্টার", "فصل الخريف") : NSNull(), "university": NSNull(), "my_role": "member", "member_count": id == "k1" ? 6 : 4, "talk": true, "attendance": true, "groups": true, "questions_on": true, "member_uploads": false]
    }

    // MARK: Notices and polls

    private func notices(_ whole: Bool) -> [JSON] {
        func n(_ id: String, _ by: String, _ title: String, _ body: String, _ kind: String, _ level: String, _ hours: Double, _ more: JSON = [:]) -> JSON {
            var j: JSON = ["id": id, "title": title, "category": kind, "level": level, "author": name(by), "mine": false, "created_at": ago(hours), "excerpt": String(body.prefix(140)), "ack_required": false, "read": read.contains(id), "acknowledged": answered.contains(id)]
            j.merge(more) { $1 }; if whole { j["body"] = body }; return j
        }
        return [
            n("n1", "p1", w("The lab report is due", "ল্যাব রিপোর্ট জমা দেওয়ার সময়", "موعد تسليم تقرير المختبر"), w("Please hand in the report on the swinging weight before the lab closes. Write your group number on the first page.", "দোলকের রিপোর্ট ল্যাব বন্ধ হওয়ার আগে জমা দিন। প্রথম পাতায় আপনার দলের নম্বর লিখুন।", "يرجى تسليم تقرير البندول قبل إغلاق المختبر. اكتب رقم مجموعتك على الصفحة الأولى."), "assignment", "urgent", 3, ["ack_required": true, "deadline_at": stamp(now() + 3 * 86400)]),
            n("n2", "p2", w("Bring your drawing tools", "আঁকার সরঞ্জাম আনবেন", "أحضروا أدوات الرسم"), w("Tomorrow we draw how light bends in a glass of water. Bring a ruler and a pencil.", "আগামীকাল পানির গ্লাসে আলো কীভাবে বাঁকে তা আঁকব। একটি স্কেল ও একটি পেনসিল আনবেন।", "غدًا نرسم كيف ينكسر الضوء في كأس ماء. أحضر مسطرة وقلم رصاص."), "class", "pinned", 26, ["edited_at": ago(20), "versions": whole ? [["title": w("Bring your drawing tools", "আঁকার সরঞ্জাম আনবেন", "أحضروا أدوات الرسم"), "body": w("Bring a ruler.", "একটি স্কেল আনবেন।", "أحضر مسطرة."), "replaced_at": ago(20)] as JSON] : [] as [JSON]]),
            n("n3", "p1", w("First test: chapters 1 and 2", "প্রথম পরীক্ষা: অধ্যায় ১ ও ২", "الاختبار الأول: الفصلان 1 و2"), w("The test takes one hour. A calculator is allowed.", "পরীক্ষা এক ঘণ্টার। ক্যালকুলেটর ব্যবহার করা যাবে।", "مدة الاختبار ساعة واحدة. يُسمح بالآلة الحاسبة."), "exam", "normal", 70),
            n("n4", "p2", w("A walk by the river on Friday", "শুক্রবার নদীর ধারে হাঁটা", "نزهة على ضفة النهر يوم الجمعة"), w("Everyone is welcome. We meet at the gate.", "সবাই আসতে পারেন। আমরা গেটে মিলিত হব।", "الجميع مرحب بهم. نلتقي عند البوابة."), "event", "normal", 120),
        ]
    }
    private func polls() -> [JSON] {
        func p(_ id: String, _ by: String, _ q: String, _ options: [(String, Int)], closed: Bool, _ hours: Double) -> JSON {
            if let h = hiddenID(by) { return ["id": id, "hidden_id": h, "question": "", "author": name(by), "mine": false, "options": [] as [JSON], "closed": closed, "created_at": ago(hours)] }
            let mine = votes[id], shown = mine != nil || closed, all = options.enumerated().map { i, o in (id: "\(id)-\(i)", label: o.0, votes: o.1 + (mine == "\(id)-\(i)" ? 1 : 0)) }
            return ["id": id, "question": q, "author": name(by), "mine": false, "can_manage": false, "closed": closed, "closes_at": stamp(now() + (closed ? -20 : 40) * 3600), "created_at": ago(hours),
                    "options": all.map { ["id": $0.id, "label": $0.label, "votes": shown ? $0.votes as any Sendable : NSNull()] as JSON }, "total": shown ? all.map(\.votes).reduce(0, +) as any Sendable : NSNull(), "my_option_id": or(mine)]
        }
        return [p("v1", "p1", w("When shall we do the extra lab?", "অতিরিক্ত ল্যাব কখন করব?", "متى نجري المختبر الإضافي؟"), [(w("Sunday morning", "রবিবার সকালে", "صباح الأحد"), 2), (w("Monday afternoon", "সোমবার বিকেলে", "بعد ظهر الاثنين"), 1), (w("Any day is fine", "যেকোনো দিন হলেই হবে", "أي يوم مناسب"), 1)], closed: false, 5),
                p("v2", "p4", w("Which chapter needs one more class?", "কোন অধ্যায়ে আরও একটি ক্লাস দরকার?", "أي فصل يحتاج إلى درس إضافي؟"), [(w("Waves", "তরঙ্গ", "الموجات"), 4), (w("Heat", "তাপ", "الحرارة"), 1)], closed: true, 90)]
    }

    // MARK: Routine and people

    private func routine() -> JSON {
        let clock = DayClock(zone), day = { [self] (n: Int) in clock.date(now() + Double(n) * 86400) }
        func h(_ n: Int, _ s: String, _ e: String, _ title: String, _ teacher: String, _ room: String, _ more: JSON = [:]) -> JSON {
            let j: JSON = ["key": "\(n)-\(s)", "space_id": "k1", "date": day(n), "starts_at": s, "ends_at": e, "title": title, "teacher": teacher, "room": room, "status": "normal"]
            return j.merging(more) { $1 }
        }
        let waves = w("Waves", "তরঙ্গ", "الموجات"), heat = w("Heat", "তাপ", "الحرارة"), lab = w("Lab", "ল্যাব", "المختبر"), maths = w("Mathematics", "গণিত", "الرياضيات"), t = w("Teacher A", "শিক্ষক ক", "المعلم أ"), u = w("Teacher B", "শিক্ষক খ", "المعلم ب")
        return ["from": day(0), "to": day(13), "slots": [] as [JSON], "occurrences": [
            h(0, "09:00", "10:30", waves, t, "204"), h(0, "23:00", "23:50", maths, u, "B-12", ["note": w("Bring last week's sheet.", "গত সপ্তাহের শিটটি আনবেন।", "أحضر ورقة الأسبوع الماضي.")]),
            h(1, "09:00", "10:30", heat, u, "204", ["status": "cancelled", "note": w("The teacher is travelling.", "শিক্ষক সফরে আছেন।", "المعلم مسافر.")]), h(1, "11:00", "12:30", lab, t, w("Lab 2", "ল্যাব ২", "المختبر 2")),
            h(2, "10:00", "11:00", waves, t, "204", ["status": "moved_away", "moved_to": ["date": day(3), "starts_at": "14:00"] as JSON]), h(3, "14:00", "15:00", waves, t, "110", ["status": "moved_here", "moved_from": ["date": day(2), "starts_at": "10:00"] as JSON]),
            h(6, "12:00", "13:00", heat, u, "204", ["status": "extra"]), h(7, "09:00", "10:30", waves, t, "204"),
        ]]
    }
    private func people(_ room: String) -> [JSON] {
        (room == "k1" ? ["p1", "p2", "p3", "p4", "p5", "me"] : ["p3", "p5", "p4", "me"]).enumerated().map { i, p in ["id": p, "display_name": name(p), "role": i == 0 ? "rep" : "member", "joined_at": ago(900), "is_me": p == "me", "hidden_id": or(hiddenID(p))] }
    }
    private func live() -> [JSON] {
        func l(_ id: String, _ title: String, _ hours: Double, _ status: String, _ provider: String) -> JSON { ["id": id, "space_id": "c1", "space_name": w("Waves from the start", "শুরু থেকে তরঙ্গ", "الموجات من البداية"), "title": title, "starts_at": ago(-hours), "ends_at": ago(-hours - 1), "duration_minutes": 60, "join_opens_at": ago(-hours + 0.17), "status": status, "provider": provider, "meeting_host": provider == "link" ? "meet.example.org" : NSNull(), "recording": NSNull()] }
        return [l("w1", w("Questions about waves", "তরঙ্গ নিয়ে প্রশ্ন", "أسئلة عن الموجات"), -0.2, "live", "room"), l("w2", w("Before the test", "পরীক্ষার আগে", "قبل الاختبار"), 26, "scheduled", "link"), l("w4", w("Help with the exercises", "অনুশীলনীতে সাহায্য", "مساعدة في التمارين"), -0.1, "live", "link"), l("w3", w("One more example", "আরও একটি উদাহরণ", "مثال آخر"), 50, "cancelled", "room")]
    }
    func hide(_ p: String) throws -> (Data, Int) { if p == "me" { return try no(422, "own_post", "You cannot hide yourself") }; if !hidden.contains(p) { hidden.append(p) }; return try say(["id": "h-\(p)", "name": name(p)] as JSON) }

    // MARK: The answers

    func answer(_ r: URLRequest) async throws -> (Data, Int) {
        count += 1; if teaches, !began { began = true; teach() }
        let p = Array(r.url!.path().split(separator: "/").map(String.init).dropFirst(2)), method = r.httpMethod ?? "GET"
        let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
        switch (method, p.first, p.count) {
        case ("GET", "tutor", _): return try say([["id": "t9", "name": w("An older course", "পুরোনো একটি কোর্স", "دورة أقدم"), "taken_down_at": ago(100)] as JSON])
        case ("GET", "hidden-people", _): return try say(hidden.map { ["id": "h-\($0)", "name": name($0)] as JSON })
        case ("POST", "tutor-invites", 2): return body["token"] as? String == "made-up-invitation" ? try say(["id": "me"] as JSON) : try no(404, "invite_invalid", "This invite link is not valid")
        case ("DELETE", "hidden-people", 2): guard hidden.contains(where: { "h-\($0)" == p[1] }) else { return try no(404, "not_found") }; hidden.removeAll { "h-\($0)" == p[1] }; return (Data(), 204)
        case ("GET", "live", 2): return try say(live())
        case ("GET", "spaces", 3) where p[2] == "live" && !rooms.contains(p[1]): return try say(p[1] == "c1" ? live() : [JSON]())
        case ("GET", "spaces", 1): return try say([["id": "c1", "type": "course", "name": "A course", "my_role": "member"] as JSON] + rooms.map(room))
        case ("POST", "spaces", 1): return try start(body)
        case (_, "spaces", _) where p.count > 1 && own[p[1]] != nil: if let a = try rep(p, method, body) { return a }
        case ("POST", "spaces", 2):
            let code = (body["code"] as? String ?? "").uppercased().filter { $0.isLetter || $0.isNumber }
            guard code == "WAVE2345" else { return try no(404, "space_not_found", w("No class has that code", "এই কোডে কোনো ক্লাস নেই", "لا يوجد صف بهذا الرمز")) }
            if !rooms.contains("k2") { rooms.append("k2") }; return try say(room("k2"))
        case ("POST", "spaces", 5) where p[2] == "live" && p[4] == "join":
            if p[3] == "w1" { return try say(["kind": "room", "driver": "public", "domain": "example.org", "room": "made-up", "jwt": NSNull(), "moderator": false, "muted": true, "title": w("Questions about waves", "তরঙ্গ নিয়ে প্রশ্ন", "أسئلة عن الموجات"), "name": "Sam", "ends_at": Date.now.addingTimeInterval(1800).formatted(.iso8601)] as JSON) }
            guard p[3] == "w4" else { return try no(409, "not_open") }
            return try say(["kind": "link", "url": "https://meet.example.org/made-up", "host": "meet.example.org"] as JSON)
        case (_, "spaces", 3...): break
        default: return try no(404, "not_found")
        }
        guard p.count > 2 else { return try no(404, "not_found") }
        guard rooms.contains(p[1]) || p[1] == "c1" && ["notices", "questions", "files", "syllabi", "membership", "report"].contains(p[2]) else { return try no(404, "not_found") } // c1: the course of a batch
        let id = p.count > 3 ? p[3] : "", isFirst = p[1] != "k2" && own[p[1]] == nil
        switch (method, p[2], p.count > 4 ? p[4] : "") {
        case ("DELETE", "membership", _): rooms.removeAll { $0 == p[1] }; return (Data(), 204)
        case ("GET", "members", _): return try say(people(p[1]))
        case ("POST", "members", "hide"): return try hide(id)
        case ("POST", "polls", "hide"): return try hide(id == "v1" ? "p1" : "p4")
        case ("POST", _, "report"), ("POST", "report", _): return try say([:] as JSON, 201)
        case ("GET", "notices", _) where id == "read-summary": return try say(notices(false).map { ["id": $0["id"]!, "read_count": 5, "member_count": 7] as JSON })
        case ("GET", "notices", _):
            if id.isEmpty { return try say(isFirst ? notices(false) : []) }
            return try notices(true).first { $0["id"] as? String == id }.map { try say($0) } ?? no(404, "not_found")
        case ("POST", "notices", let what): read.insert(id); if what == "acknowledge" { answered.insert(id) }; return try notices(true).first { $0["id"] as? String == id }.map { try say($0) } ?? no(404, "not_found")
        case ("GET", "polls", _): return try say(isFirst ? polls() : [])
        case ("POST", "polls", "vote"): if id == "v2" { return try no(422, "poll_closed", "This poll is closed") }; votes[id] = body["option_id"] as? String; return try say(polls().first { $0["id"] as? String == id }!)
        case ("GET", "routine", _): return try say(isFirst ? routine() : ["occurrences": [] as [JSON]] as JSON)
        default: return try more(p, method, body, r)
        }
    }

    // MARK: Files, questions, chapters, attendance

    /// The same pages the made-up courses hold: the reader asks them for the file.
    private lazy var pages = MadeUpBook.pdf(title: w("Notes of this lesson", "Notes", "Notes"), pages: 8).count
    private func files() -> [JSON] {
        func f(_ id: String, _ title: String, _ label: String?, _ mime: String, _ size: Int, _ by: String, _ hours: Double, _ more: JSON = [:]) -> JSON {
            let j: JSON = ["id": id, "status": "approved", "mine": false, "title": title, "label": or(label), "name": id, "mime": mime, "size": size, "uploader": name(by), "created_at": ago(hours), "kind": "file"]
            return j.merging(more) { $1 }
        }
        let waves = w("Waves", "তরঙ্গ", "الموجات")
        return [f("f1", w("Lecture notes, week one", "লেকচার নোট, প্রথম সপ্তাহ", "ملاحظات المحاضرة، الأسبوع الأول"), waves, "application/pdf", pages, "p1", 30), f("f2", w("The board after class", "ক্লাসের পরে বোর্ড", "السبورة بعد الدرس"), waves, "image/png", 48_000, "p2", 20),
                f("f3", w("Short text on heat", "তাপ নিয়ে ছোট লেখা", "نص قصير عن الحرارة"), nil, "application/rtf", 1_200, "p1", 80)]
    }
    private func begin() {
        guard questions.isEmpty, answers.isEmpty else { return }
        let t = now()
        questions = [Post(id: "q1", by: "p3", words: w("Why does the rope come back to the same place?", "দড়িটি কেন আগের জায়গায় ফিরে আসে?", "لماذا يعود الحبل إلى المكان نفسه؟"), detail: w("The wave moves on, but the marked knot stays. I do not see why.", "তরঙ্গ এগিয়ে যায়, কিন্তু চিহ্ন দেওয়া গিঁটটি থেকে যায়। কেন, বুঝতে পারছি না।", "تتقدم الموجة لكن العقدة المميزة تبقى. لا أفهم السبب."), at: t - 7000),
                     Post(id: "q2", by: "p5", words: w("Is the lab open on Saturday?", "শনিবার কি ল্যাব খোলা?", "هل المختبر مفتوح يوم السبت؟"), at: t - 20000)]
        answers = ["q1": [Post(id: "a1", by: "p2", words: w("Each piece only goes up and down. What travels is the movement.", "প্রতিটি অংশ শুধু ওঠানামা করে। যা এগোয় তা হলো নড়াচড়া।", "كل جزء يصعد ويهبط فقط. ما ينتقل هو الحركة."), at: t - 5000), Post(id: "a2", by: "p1", words: w("Try it with a towel at home, you will see it at once.", "বাড়িতে গামছা দিয়ে করে দেখুন, সঙ্গে সঙ্গে বুঝবেন।", "جرّبها بمنشفة في البيت وسترى ذلك فورًا."), at: t - 3000)]]
        messages = [Post(id: "m1", by: "p2", words: w("Shall we go through chapter 2 tonight?", "আজ রাতে কি অধ্যায় ২ দেখব?", "هل نراجع الفصل 2 الليلة؟"), at: t - 9000), Post(id: "m2", by: "p5", words: w("Yes. I bring the drawings.", "হ্যাঁ। আমি ছবিগুলো আনব।", "نعم. سأحضر الرسوم."), at: t - 8000), Post(id: "m3", by: "p4", words: "", at: t - 7000, removed: true)]
    }
    /// Which lesson of the made-up course a question is about.
    private var about: [String: String] = ["q1": "l2"]
    private func question(_ q: Post, whole: Bool) -> JSON {
        let a = answers[q.id] ?? [], hidden = hiddenID(q.by)
        var j: JSON = ["id": q.id, "hidden_id": or(hidden), "title": hidden == nil ? q.words : "", "body": hidden == nil && !q.detail.isEmpty ? q.detail : NSNull(), "author": name(q.by), "mine": q.by == "me", "can_manage": q.by == "me", "answer_count": a.count, "helped_answer_id": or(helped[q.id]), "created_at": stamp(q.at), "lesson_id": or(about[q.id]), "closed": false]
        if whole { j["answers"] = a.map { ["id": $0.id, "hidden_id": or(hiddenID($0.by)), "body": hiddenID($0.by) == nil ? $0.words : "", "author": name($0.by), "mine": $0.by == "me", "official": false, "can_remove": $0.by == "me", "helped": helped[q.id] == $0.id, "created_at": stamp($0.at)] as JSON } }
        return j
    }
    private func chapters() -> [JSON] {
        func l(_ id: String, _ name: String, _ all: [String], _ check: JSON?) -> JSON { ["id": id, "course_name": name, "items": all.map { ["name": $0, "size": NSNull()] as JSON }, "attribution": NSNull(), "shared_by": self.name("p1"), "is_mine": false, "can_remove": false, "check": or(check), "my_course_id": or(added.contains(id) ? "mine" : nil), "to_add": added.contains(id) ? 0 : all.count, "created_at": ago(300)] }
        return [l("s1", w("Physics", "পদার্থবিজ্ঞান", "الفيزياء"), [w("Waves", "তরঙ্গ", "الموجات"), w("Heat", "তাপ", "الحرارة"), w("Light", "আলো", "الضوء"), w("Circuits", "বর্তনী", "الدوائر")], ["name": name("p1"), "role": "rep", "at": ago(200)]), l("s2", w("Mathematics", "গণিত", "الرياضيات"), [w("Curves", "বক্ররেখা", "المنحنيات"), w("Areas", "ক্ষেত্রফল", "المساحات")], nil)]
    }
    private func attendance() -> JSON {
        let clock = DayClock(zone), marks = ["present", "late", "present", "absent", "present", "excused", "present", "present"], titles = [w("Waves", "তরঙ্গ", "الموجات"), w("Heat", "তাপ", "الحرارة")]
        return ["mine": ["counts": ["present": 5, "late": 1, "absent": 1, "excused": 1] as JSON, "attended": 6, "counted": 7, "percent": 85.7, "rows": marks.enumerated().map { i, m in ["id": "r\(i)", "date": clock.date(now() - Double(i * 2 + 1) * 86400), "title": titles[i % 2], "starts_at": "09:00", "status": m] as JSON }] as JSON, "sheets": NSNull(), "more": false]
    }

    // MARK: Study groups

    private static let mates = ["g1": ["p2", "p5", "p4"], "g2": ["p3", "p1"], "g3": ["p1", "p2", "p3", "p4", "p5"]]
    private var started: [String] { ownGroups.keys.sorted() }
    private func group(_ id: String) -> JSON {
        let name = ownGroups[id] ?? [w("Evening readers", "সন্ধ্যার পাঠক", "قراء المساء"), w("Lab partners", "ল্যাবের সঙ্গী", "رفاق المختبر"), w("Before the test", "পরীক্ষার আগে", "قبل الاختبار")][["g1": 0, "g2": 1][id] ?? 2], isIn = inGroups.contains(id), n = (Self.mates[id]?.count ?? 0) + (isIn ? 1 : 0)
        return ["id": id, "name": name, "member_count": id == "g3" ? 12 : n, "full": id == "g3", "started_by": ownGroups[id] == nil ? self.name(Self.mates[id]?.first ?? "p2") : self.name("me"), "mine": ownGroups[id] != nil, "joined": isIn, "in_charge": ownGroups[id] != nil, "can_close": ownGroups[id] != nil, "created_at": ago(400)]
    }
    private func message(_ m: Post) -> JSON { ["id": m.id, "hidden_id": or(hiddenID(m.by)), "body": m.removed || hiddenID(m.by) != nil ? NSNull() : m.words, "author": name(m.by), "mine": m.by == "me", "can_remove": m.by == "me" && !m.removed, "created_at": stamp(m.at)] }

    /// What the made-up groups have to do, and when they can meet.
    private func groupWork(_ method: String, _ g: String, _ what: String, _ p: [String], _ body: [String: Any]) throws -> (Data, Int) {
        func person(_ i: String) -> JSON { ["id": i, "display_name": name(i), "is_me": i == "me"] }
        if groupTasks == nil {
            func task(_ i: String, _ t: String, _ by: String, _ who: String?, _ day: String?, done: Bool = false) -> JSON { ["id": i, "hidden_id": NSNull(), "title": t, "author": name(by), "mine": by == "me", "due_on": or(day), "done": done, "owner": or(who.map(person)), "can_remove": by == "me"] }
            let day = String(stamp(now() + 3 * 86_400).prefix(10))
            groupTasks = [task("gt1", w("Bring the graph paper", "গ্রাফ পেপার আনা", "إحضار ورق الرسم البياني"), "me", "me", day), task("gt2", w("Write the summary of chapter two", "দ্বিতীয় অধ্যায়ের সারাংশ লেখা", "كتابة ملخص الفصل الثاني"), "p5", "p2", nil), task("gt3", w("Share the lab photos", "ল্যাবের ছবি দেওয়া", "مشاركة صور المختبر"), "p2", nil, nil, done: true)]
            func time(_ i: String, _ hours: Double, _ who: [String]) -> JSON { ["id": i, "starts_at": stamp(now() + hours * 3600), "mine": false, "names": who.map { name($0) }] }
            groupMeetings = [["id": "gm1", "hidden_id": NSNull(), "title": w("Go through the hard questions", "কঠিন প্রশ্নগুলো একসঙ্গে দেখা", "مراجعة الأسئلة الصعبة"), "author": name("me"), "mine": true, "can_manage": true, "chosen_time_id": NSNull(), "times": [time("x1", 26, ["p2", "p5"]), time("x2", 50, ["p4"]), time("x3", 74, [])]]]
        }
        guard g == "g1" || method != "GET" else { return try say([JSON]()) }
        let i = p.count > 5 ? p[5] : "", act = p.count > 6 ? p[6] : ""
        if act == "report" || act == "hide" { return try say([:] as JSON, 201) }
        if what == "tasks" {
            if method == "GET" { return try say(groupTasks!.filter { $0["done"] as? Bool != true } + groupTasks!.filter { $0["done"] as? Bool == true }) }
            if method == "DELETE" { groupTasks!.removeAll { $0["id"] as? String == i }; return (Data(), 204) }
            var t: JSON = groupTasks!.first { $0["id"] as? String == i } ?? ["id": "gt-\(count)", "author": name("me"), "mine": true, "done": false, "can_remove": true]
            if let v = body["title"] as? String { t["title"] = v }; if let v = body["done"] as? Bool { t["done"] = v }
            if let v = body["due_on"] { t["due_on"] = or(v as? String) }; if let v = body["owner_id"] { t["owner"] = or((v as? String).map(person)) }
            if let n = groupTasks!.firstIndex(where: { $0["id"] as? String == i }) { groupTasks![n] = t } else { groupTasks!.append(t) }
            return try say(t, method == "POST" ? 201 : 200)
        }
        if method == "GET" { return try say(groupMeetings) }
        if method == "DELETE" { groupMeetings.removeAll { $0["id"] as? String == i }; return (Data(), 204) }
        if method == "POST" {
            let times = (body["times"] as? [String] ?? []).enumerated().map { n, t in ["id": "x-\(count)-\(n)", "starts_at": t, "mine": false, "names": [String]()] as JSON }
            let m: JSON = ["id": "gm-\(count)", "title": body["title"] as? String ?? "", "author": name("me"), "mine": true, "can_manage": true, "chosen_time_id": NSNull(), "times": times]; groupMeetings.insert(m, at: 0); return try say(m, 201)
        }
        guard let n = groupMeetings.firstIndex(where: { $0["id"] as? String == i }) else { return try no(404, "not_found") }
        if act == "chosen" { groupMeetings[n]["chosen_time_id"] = or(body["time_id"] as? String) } else {
            let on = body["time_ids"] as? [String] ?? [], me = name("me")
            groupMeetings[n]["times"] = (groupMeetings[n]["times"] as? [JSON] ?? []).map { t -> JSON in
                var t = t; let isOn = on.contains(t["id"] as? String ?? ""), others = (t["names"] as? [String] ?? []).filter { $0 != me }
                t["mine"] = isOn; t["names"] = others + (isOn ? [me] : []); return t
            }
        }
        return try say(groupMeetings[n])
    }

    func more(_ p: [String], _ method: String, _ body: [String: Any], _ r: URLRequest) throws -> (Data, Int) {
        begin()
        let isFirst = p[1] != "k2" && own[p[1]] == nil, id = p.count > 3 ? p[3] : "", what = p.count > 4 ? p[4] : "", words = body["body"] as? String ?? ""
        switch (method, p[2], what) {
        case ("GET", "files", "open"):
            let (kind, size, url) = switch id { case "f1": ("pdf", pages, "/api/v1/spaces/c1/files/f1/view?expires=\(Int(now().timeIntervalSince1970) + 86400)&signature=made+up%2Fsign"); case "f2": ("image", 48_000, "/api/v1/spaces/k1/files/f2/view"); default: ("other", 1_200, "/api/v1/spaces/k1/files/f3/view") }
            return try say(["id": id, "title": files().first { $0["id"] as? String == id }?["title"] ?? "", "kind": kind, "size": size, "url": url, "name": id == "f3" ? "heat.rtf" : id == "f2" ? "board.png" : "notes.pdf", "mime": id == "f3" ? "application/rtf" : "", "download_url": p[1] == "c1" ? NSNull() : url as any Sendable] as JSON)
        case ("GET", "files", "view"): return (id == "f3" ? Data(#"{\rtf1\ansi\fs32 Heat moves from the warm side to the cold side.\par}"#.utf8) : MadeUpFilm.picture(1.4, hue: 1), 200)
        case ("GET", "files", _): return try say(p[1] == "c1" ? files().enumerated().map { i, f in i == 0 ? f.merging(["lesson": ["id": "l2", "title": w("Circles make waves", "বৃত্ত থেকে তরঙ্গ", "الدوائر تصنع الموجات")] as JSON, "label": NSNull()]) { $1 } : f } : isFirst ? files() : [], meta: ["used_bytes": 900_000, "quota_bytes": 500_000_000])
        case ("GET", "questions", _):
            guard !id.isEmpty else { return try say(isFirst ? questions.sorted { $0.at > $1.at }.map { question($0, whole: false) } : []) }
            return try questions.first { $0.id == id }.map { try say(question($0, whole: true)) } ?? no(404, "not_found")
        case ("POST", "questions", ""): let q = Post(id: "q\(count + 10)", by: "me", words: body["title"] as? String ?? "", detail: words, at: now()); questions.append(q); if let l = body["lesson_id"] as? String { about[q.id] = l }; return try say(question(q, whole: true), 201)
        case ("POST", "questions", "answers"):
            if p.count > 6, p[6] == "hide" { return try hide(answers[id]?.first { $0.id == p[5] }?.by ?? "p2") }
            guard p.count == 5 else { return try say([:] as JSON, 201) }
            let a = Post(id: "a\(count + 10)", by: "me", words: words, at: now()); answers[id, default: []].append(a); return try say(["id": a.id, "body": a.words] as JSON, 201)
        case ("POST", "questions", "hide"): return try hide(questions.first { $0.id == id }?.by ?? "p3")
        case ("PUT", "questions", "helped"): helped[id] = body["answer_id"] as? String; return try questions.first { $0.id == id }.map { try say(question($0, whole: true)) } ?? no(404, "not_found")
        case ("DELETE", "questions", _): if p.count > 5 { answers[id]?.removeAll { $0.id == p[5] } } else { questions.removeAll { $0.id == id } }; return (Data(), 204)
        case ("GET", "syllabi", _): return try say(isFirst ? chapters() : [])
        case ("POST", "syllabi", "add"): let l = chapters().first { $0["id"] as? String == id }, n = l?["to_add"] as? Int ?? 0; added.insert(id); return try say(["syllabus_id": id, "course_id": "mine", "course_name": l?["course_name"] ?? "", "course_created": true, "added": n, "skipped": 0] as JSON)
        case ("GET", "attendance", _): return try say(attendance())
        case ("GET", "groups", ""): return try say(isFirst ? (["g1", "g2", "g3"] + started).map(group) : [])
        case ("POST", "groups", ""): let g = "n\(count)"; ownGroups[g] = body["name"] as? String ?? ""; inGroups.insert(g); return try say(group(g), 201)
        case ("POST", "groups", "membership"): if id == "g3" { return try no(422, "group_full", w("This group is full", "এই দলটি পূর্ণ", "هذه المجموعة ممتلئة")) }; inGroups.insert(id); return try say(group(id))
        case ("DELETE", "groups", ""): ownGroups[id] = nil; inGroups.remove(id); return (Data(), 204)
        case (_, "groups", "tasks"), (_, "groups", "meetings"): return try groupWork(method, id, what, p, body)
        case ("DELETE", "groups", "membership"): inGroups.remove(id); return (Data(), 204)
        case ("GET", "groups", "people"): return try say(((Self.mates[id] ?? []) + (inGroups.contains(id) ? ["me"] : [])).map { ["id": $0, "display_name": name($0), "is_me": $0 == "me", "in_charge": $0 == Self.mates[id]?.first, "joined_at": ago(300)] as JSON })
        case ("GET", "groups", "messages"): return try say(["messages": id == "g1" ? messages.map(message) : [], "more": false, "visits": id == "g1" ? [["id": "x", "display_name": name("p5"), "is_me": false, "joined_at": stamp(now() - 8500), "left_at": NSNull()] as JSON] : [] as [JSON]] as JSON)
        case ("POST", "groups", "messages"):
            if p.count > 6, p[6] == "hide" { return try hide(messages.first { $0.id == p[5] }?.by ?? "p2") }
            guard p.count == 5 else { return try say([:] as JSON, 201) }
            let m = Post(id: "m\(count + 10)", by: "me", words: words, at: now()); messages.append(m); return try say(message(m), 201)
        case ("DELETE", "groups", "messages"): if p.count > 5, let i = messages.firstIndex(where: { $0.id == p[5] }) { messages[i].removed = true }; return (Data(), 204)
        default: return try no(404, "not_found")
        }
    }
}
