import Foundation
import Testing
@testable import SpectreloCore

struct TeachingTests {
    private func api() -> API { MadeUpClasses(language: "en", teaches: true).api(language: "en") }
    private func room(_ json: String) throws -> ClassRoom { try JSONDecoder().decode(ClassRoom.self, from: Data(json.utf8)) }

    @Test func readsAPriceAsTutorsTypeIt() {
        let good = ["1500": 150_000, "1,500": 150_000, "1500.5": 150_050, "1500,50": 150_050, "10,00,000": 100_000_000, "1,500.00": 150_000, "১৫০০": 150_000, "١٥٠٠٫٥": 150_050, " 1 ": 100]
        for (typed, minor) in good { #expect(PriceDraft.minor(from: typed) == minor, "\(typed)") }
        for bad in ["", "0", "0.99", "1000001", "1.234", "-5", "12a", "1,50,00", "9999999"] { #expect(PriceDraft.minor(from: bad) == nil, "\(bad)") }
        #expect(PriceDraft(Money(150_050)).amount == "1500.50"); #expect(PriceDraft(Money(150_005)).minor == 150_005); #expect(PriceDraft(nil).money == nil)
    }
    /// A course must never turn into a class on the way back, and a paused tutor may not change anything.
    @Test func aCourseStaysACourseAndOnlyTheServerSaysWhoRunsIt() throws {
        let runs = try room(#"{"id":"a","name":"A","type":"course","my_role":"rep","access_state":"runs","price":{"minor":500,"currency":"BDT"},"waiting_count":2,"exams":{"open":1,"to_mark":3},"listed":true}"#)
        #expect(runs.isCourse); #expect(runs.isRep); #expect(runs.taught?.price == Money(500)); #expect(runs.taught?.waiting == 2); #expect(runs.taught?.toMark == 3)
        let paused = try room(#"{"id":"a","name":"A","type":"course","my_role":"rep","access_state":"has"}"#); #expect(paused.isCourse); #expect(!paused.isRep); #expect(!paused.mayPost); #expect(paused.taught == nil)
        let helper = try room(#"{"id":"a","name":"A","type":"course","my_role":"assistant","access_state":"has","helps":true}"#); #expect(!helper.isRep); #expect(helper.mayPost)
        let member = try room(#"{"id":"a","name":"A","type":"course","my_role":"member","access_state":"free"}"#); #expect(!member.maySave)
        let old = try room(#"{"id":"k","name":"K","type":"class","my_role":"rep"}"#); #expect(old.isRep); #expect(!old.isCourse); #expect(old.maySave); #expect(old.taught == nil)
    }
    @Test func sendsOnlyWhatChanged() {
        var old = CourseAbout(); old.about = "Waves"; old.price = PriceDraft(Money(500))
        var new = old; new.about = "Waves and sound"; #expect(Set(new.sent(from: old).keys) == ["description"]); #expect(new.turn(from: old) == nil)
        new = old; new.price.isPaid = false; let sent = new.sent(from: old)
        #expect(sent["price_minor"] is NSNull); #expect(sent["price_currency"] is NSNull); #expect(sent["description"] == nil); #expect(new.turn(from: old) == .toFree)
        new = old; new.price.currency = "USD"; #expect(new.sent(from: old)["price_minor"] as? Int == 500); #expect(new.sent(from: old)["price_currency"] as? String == "USD")
        new = old; new.price.amount = "5.00"; #expect(new.sent(from: old).isEmpty)
        var d = CourseDraft(); #expect(!d.isReady); d.name = " Waves "; #expect(d.isReady); #expect(d.sent["name"] as? String == "Waves"); #expect(d.sent["price_minor"] == nil)
        d.price.isPaid = true; #expect(!d.isReady); d.price.amount = "20"; #expect(d.isReady); #expect(d.sent["price_minor"] as? Int == 2000)
    }
    @Test func runsACourse() async throws {
        let api = api(), all = try await api.taughtCourses(token: "x"), c = try #require(all.first)
        #expect(all.map(\.id) == ["t1"]); #expect(c.students == 4); #expect(c.taught?.waiting == 2); #expect(c.code != nil)
        #expect(try await api.classes(token: "x").contains { $0.id == "t1" } == false)
        let again = try await api.room("t1", token: "x"); #expect(again.isCourse && again.isRep)
        var people = try await api.people(in: "t1", token: "x"); #expect(people.filter { $0.hasAccess == false }.count == 2); #expect(people.first { $0.isMe }?.runs == true)
        try await api.set(access: true, person: "p5", in: "t1", token: "x"); #expect(try await api.room("t1", token: "x").taught?.waiting == 1)
        try await api.set(access: false, person: "p3", in: "t1", token: "x"); #expect(try await api.room("t1", token: "x").taught?.waiting == 2)
        try await api.set(assistant: true, person: "p3", in: "t1", token: "x"); people = try await api.people(in: "t1", token: "x"); #expect(people.first { $0.id == "p3" }?.role == .assistant)
        let old = CourseAbout(c); var new = old; new.price.isPaid = false; let free = try await api.change(course: "t1", from: old, to: new, token: "x"); #expect(free.taught?.price == nil); #expect(free.about == c.about)
        #expect(try await api.turn(.listed, true, course: "t1", token: "x").taught?.isListed == true); #expect(try await api.turn(.questions, false, course: "t1", token: "x").asks == false)
        #expect(try await api.takenDown(token: "x").count == 1)
        var d = CourseDraft(); d.name = "Heat"; d.price.isPaid = true; d.price.amount = "10"; let made = try await api.start(course: d, token: "x"); #expect(made.taught?.price == Money(1000)); #expect(!made.asks)
        #expect(try await api.taughtCourses(token: "x").count == 2)
    }
    @Test func addsLinksAndMovesResources() async throws {
        let api = api(); var d = ResourceDraft(); #expect(!d.isReady); d.title = "Reading list"; d.link = "example.org/list"; #expect(d.isReady); #expect(d.address == "https://example.org/list")
        let f = try await api.add(link: d, in: "t1", token: "x"); #expect(f.file.isLink); #expect(f.file.host == "example.org"); #expect(f.lesson == nil)
        var e = ResourceDraft(f); #expect(e.isLink); e.lesson = "tl1"; e.title = "Books"; let moved = try await api.change(resource: f.id, to: e, in: "t1", token: "x")
        #expect(moved.lesson?.id == "tl1"); #expect(moved.file.title == "Books"); #expect(moved.id == f.id); d.link = "http://example.org"; #expect(!d.isReady)
        try await api.remove(file: f.id, in: "t1", token: "x"); #expect(try await api.files(in: "t1", token: "x").isEmpty)
    }

    @Test func theOrderHoldsEveryLessonOnce() {
        #expect(CourseLessons.arranged(["a", "x", "b", "y", "c"], ["c", "a", "b"]) == ["c", "x", "a", "y", "b"])
        #expect(CourseLessons.arranged(["a", "b", "new"], ["b", "a"]) == ["b", "a", "new"]) // added elsewhere meanwhile
        #expect(CourseLessons.arranged(["a", "b"], ["b", "gone", "a"]) == ["b", "a"]); #expect(CourseLessons.arranged([], ["a"]).isEmpty)
    }
    /// The order and the headings are sent back complete, so a row that cannot be read must stop the page and not vanish from it.
    @Test func anUnreadableLessonStopsTheWholeList() async throws {
        let api = API(language: "en") { r in
            let lessons = r.url!.path().hasSuffix("lessons")
            return (Data((lessons ? #"{"data":[{"id":"a","title":"A","video_kind":"none"},{"id":"b"}]}"# : #"{"data":{"id":"t","lesson_sections":null}}"#).utf8), 200)
        }
        await #expect(throws: (any Error).self) { try await api.taughtLessons(of: "t", token: "x") }
        await #expect(throws: (any Error).self) { try await api.arrange(["a"], in: "t", token: "x") }
    }
    @Test func aLessonSendsOnlyWhatChanged() throws {
        var d = LessonDraft(); #expect(!d.isReady(from: nil)); d.title = " Waves "; #expect(d.isReady(from: nil))
        var b = d.sent(from: nil); #expect(b["title"] as? String == "Waves"); #expect(b["published"] as? Bool == true); #expect(b["video_kind"] == nil); #expect(b["body"] == nil)
        d.kind = .file; d.address = "example.org/a.mp4"; #expect(!d.isReady(from: nil)); d.hasRight = true; d.minutes = "১২"; #expect(d.isReady(from: nil))
        b = d.sent(from: nil); #expect(b["video_url"] as? String == "https://example.org/a.mp4"); #expect(b["rights"] as? Bool == true); #expect(b["duration_seconds"] as? Int == 720)
        d.minutes = "0"; #expect(!d.isReady(from: nil)); d.minutes = "1441"; #expect(!d.isReady(from: nil)); d.minutes = "12"
        var old = d; old.hasRight = false; var new = old; new.title = "Sound"; #expect(new.isReady(from: old)); #expect(Set(new.sent(from: old).keys) == ["title"])
        new.address = "https://example.org/b.mp4"; #expect(!new.isReady(from: old)); new = old; new.kind = .nothing
        #expect(new.sent(from: old)["video_url"] is NSNull); #expect(new.sent(from: old)["duration_seconds"] is NSNull); #expect(!new.dropsVideo(from: old))
        old = LessonDraft(); old.title = "A"; old.kind = .upload; old.publishes = false; new = old; new.text = "Read this"; #expect(Set(new.sent(from: old).keys) == ["body"])
        new.kind = .embed; new.address = "https://youtu.be/x"; new.publishes = true; #expect(new.dropsVideo(from: old)); #expect(new.sent(from: old)["published"] as? Bool == true)
        var out = old; out.publishes = true; new = out; new.publishes = false; #expect(new.sent(from: out).isEmpty)
    }
    @Test func writesAndSortsLessons() async throws {
        let api = api(); var all = try await api.taughtLessons(of: "t1", token: "x"); #expect(all.rows.map(\.id) == ["tl1", "tl2"]); #expect(all.rows.last?.lesson.isDraft == true); #expect(all.groups.count == 1)
        let heads = try await api.save(sections: [SectionDraft("Start"), SectionDraft("Later")], of: "t1", token: "x"); #expect(heads.map(\.title) == ["Start", "Later"])
        var d = LessonDraft(); d.title = "Sound"; d.kind = .embed; d.address = "https://youtu.be/abc"; d.section = heads[1].id; d.publishes = false; d.isPreview = true
        let made = try await api.add(lesson: d, to: "t1", token: "x"); #expect(made.lesson.isDraft); #expect(made.isPreview); #expect(made.kind == .embed)
        all = try await api.taughtLessons(of: "t1", token: "x"); #expect(all.groups.map(\.lessons.count) == [2, 0, 1])
        try await api.arrange([made.id, "tl2", "tl1"], in: "t1", token: "x"); #expect(try await api.taughtLessons(of: "t1", token: "x").rows.map(\.id) == [made.id, "tl2", "tl1"])
        #expect(try await api.publish(lesson: made.id, of: "t1", token: "x").lesson.isDraft == false)
        let old = LessonDraft(try await api.taughtLesson(made.id, of: "t1", token: "x"), sections: heads); #expect(old.section == heads[1].id); #expect(old.publishes); var new = old; new.section = nil
        #expect(try await api.change(lesson: made.id, from: old, to: new, of: "t1", token: "x").lesson.section == nil)
        let kept = try await api.save(sections: [SectionDraft(heads[1])], of: "t1", token: "x"); #expect(kept.map(\.id) == [heads[1].id])
        #expect(try await api.watchers(ofLesson: "tl1", of: "t1", token: "x").first?.isDone == true)
        let far = try await api.progress(in: "t1", token: "x"); #expect(far.lessons == 2); #expect(far.students.count == 2)
        try await api.archive(lesson: made.id, of: "t1", token: "x"); #expect(try await api.taughtLessons(of: "t1", token: "x").rows.count == 2)
    }

    // MARK: Live classes and exams
    /// A start sent back untouched would tell the whole course of a move that is none.
    @Test func aLiveClassSendsOnlyWhatChanged() throws {
        var old = LiveDraft(starts: Date(timeIntervalSince1970: 1_800_000_030)); #expect(!old.isReady); old.title = "Waves"; #expect(old.isReady)
        #expect(Set(old.sent(from: nil).keys) == ["title", "starts_at", "duration_minutes", "provider"])
        var new = old; new.note = " Bring paper "; #expect(Set(new.sent(from: old).keys) == ["note"]); #expect(new.sent(from: old)["note"] as? String == "Bring paper")
        new = old; new.isRoom = false; #expect(!new.isReady); new.link = "https://meet.example.org/a"; #expect(new.isReady)
        let sent = new.sent(from: old); #expect(sent["provider"] as? String == "link"); #expect(sent["meeting_url"] as? String == "https://meet.example.org/a"); #expect(sent["starts_at"] == nil)
        #expect(old.sent(from: new)["meeting_url"] == nil); #expect(old.sent(from: new)["provider"] as? String == "room")
        new = old; new.minutes = 4; #expect(!new.isReady)
    }
    @Test func runsLiveClasses() async throws {
        let api = api(); var all = try await api.taughtLive(of: "t1", token: "x"); #expect(all.count == 2)
        let soon = try #require(all.first { $0.isOpenToChange(at: .now) }), past = try #require(all.first { !$0.isOpenToChange(at: .now) }); #expect(soon.live.isOurRoom); #expect(past.link != nil)
        let old = LiveDraft(soon); var new = old; new.title = "Waves again"; let changed = try await api.change(live: soon.id, from: old, to: new, of: "t1", token: "x"); #expect(changed.live.title == "Waves again"); #expect(changed.live.starts == soon.live.starts)
        #expect(try await api.cancel(live: soon.id, of: "t1", token: "x").live.state(at: .now) == .cancelled)
        let film = try await api.set(recording: "tl2", ofLive: past.id, of: "t1", token: "x"); #expect(film.recording == nil); #expect(film.draft?.lesson == "tl2")
        #expect(try await api.set(recording: "tl1", ofLive: past.id, of: "t1", token: "x").recording?.lesson == "tl1")
        var d = LiveDraft(starts: .now + 7200); d.title = "Sound"; _ = try await api.add(live: d, to: "t1", token: "x"); all = try await api.taughtLive(of: "t1", token: "x"); #expect(all.count == 3)
    }
    @Test func anExamSendsOnlyWhatChanged() async throws {
        let e = try await api().taughtExam("te1", of: "t1", token: "x"), old = ExamDraft(e.exam); var new = old
        #expect(new.sent(from: old).isEmpty); new.minutes = "৩০"; #expect(new.isReady); #expect(new.sent(from: old)["time_limit_minutes"] as? Int == 30)
        new.minutes = ""; #expect(new.isReady); #expect(new.sent(from: old)["time_limit_minutes"] is NSNull); for bad in ["0", "301", "2.5", "x"] { new.minutes = bad; #expect(!new.isReady, "\(bad)") }
        new = old; new.opens = .now; new.closes = .now - 60; #expect(!new.isReady); new.closes = .now + 60; #expect(new.isReady); #expect(Set(new.sent(from: old).keys) == ["opens_at", "closes_at"])
        #expect(ExamStep.half("2.5") == 2.5); #expect(ExamStep.half("০.৫") == 0.5); for bad in ["", "0", "0.3", "101"] { #expect(ExamStep.half(bad) == nil, "\(bad)") }
    }
    /// The questions go back whole, so a list that cannot be read whole must not go back at all.
    @Test func anExamWithAQuestionThatCannotBeReadIsRefused() {
        let bad = #"{"id":"e","space_id":"t1","title":"T","status":"draft","questions":[{"key":"a","type":"single_best","stem":"S"},{"type":"single_best"}]}"#
        #expect(throws: (any Error).self) { try JSONDecoder().decode(TaughtExam.self, from: Data(bad.utf8)) }
    }
    @Test func anExamStepKeepsWhatWasAddedElsewhere() {
        let now = [(key: "a", marks: 1.0), (key: "b", marks: 2.0), (key: "new", marks: 3.0)]
        #expect(ExamStep.order(["b", "a"]).made(to: now).map(\.key) == ["b", "a", "new"]); #expect(ExamStep.remove("a").made(to: now).map(\.key) == ["b", "new"])
        #expect(ExamStep.marks("b", 4.5).made(to: now).map(\.marks) == [1, 4.5, 3])
    }
    @Test func setsAnExamAndMarksIt() async throws {
        let api = api(), sat = try await api.taughtExam("te1", of: "t1", token: "x"); #expect(sat.isFixed); #expect(!sat.canDelete); #expect(sat.canWithdraw); #expect(!sat.canPublish); #expect(sat.counts?.to_mark == 1)
        var e = try await api.add(exam: " Sound ", to: "t1", token: "x"); #expect(e.exam.title == "Sound"); #expect(e.isDraft); #expect(!e.canPublish)
        e = try await api.add(questions: ["q8", "q9"], toExam: e.id, of: "t1", token: "x"); #expect(e.taken == ["q8", "q9"]); #expect(e.canPublish)
        let keys = try #require(e.questions).map(\.id); e = try await api.change(exam: e.id, .order(keys.reversed()), of: "t1", token: "x"); #expect(e.questions?.map(\.id) == keys.reversed())
        e = try await api.change(exam: e.id, .marks(keys[0], 2.5), of: "t1", token: "x"); #expect(e.exam.marks == 3.5); e = try await api.change(exam: e.id, .remove(keys[1]), of: "t1", token: "x"); #expect(e.exam.count == 1)
        e = try await api.publish(exam: e.id, of: "t1", token: "x"); #expect(!e.isDraft); e = try await api.withdraw(exam: e.id, of: "t1", token: "x"); #expect(e.isWithdrawn); #expect(!e.canPublish)
        try await api.delete(exam: e.id, of: "t1", token: "x"); #expect(try await api.taughtExams(of: "t1", token: "x").count == 2)

        let all = try await api.results(ofExam: "te1", of: "t1", token: "x"); #expect(all.toMark == 1); let row = try #require(all.rows.first { $0.paper.isProvisional })
        let paper = try await api.sitting(row.id, ofExam: "te1", of: "t1", token: "x"), old = MarkDraft(paper.paper); var new = old; #expect(old.scores == ["k2": ""]); #expect(new.sent(from: old).isEmpty)
        new.scores["k2"] = "4.5"; #expect(new.wrong(in: paper.paper) == ["k2"]); new.scores["k2"] = "3.5"; new.comments["k1"] = "Good"; #expect(new.wrong(in: paper.paper).isEmpty)
        let done = try await api.mark(row.id, from: old, to: new, ofExam: "te1", of: "t1", token: "x"); #expect(done.paper.isMarked); #expect(done.paper.score == 4.5); #expect(done.paper.comments["k1"] == "Good")
        #expect(try await api.room("t1", token: "x").taught?.toMark == 0)
    }

    // MARK: Video
    /// 50 000 bytes in parts of 20 000: three parts, and the lesson keeps its old video until the last one is in.
    @Test func aVideoGoesUpInParts() async throws {
        let api = api(), file = URL.temporaryDirectory.appending(path: "t-\(UUID().uuidString).mp4"); defer { try? FileManager.default.removeItem(at: file) }
        try Data(repeating: 7, count: 50_000).write(to: file)
        var d = LessonDraft(); d.title = "Film"; d.kind = .upload; #expect(!d.isReady(from: nil)); #expect(d.isReady(from: nil, hasVideo: true)); d.publishes = false; d.seconds = 12
        let l = try await api.add(lesson: d, to: "t1", token: "x"); #expect(l.kind == .nothing); #expect(l.lesson.isDraft)
        let up = try await api.upload(video: file, toLesson: l.id, of: "t1", token: "x") { _ in }; #expect(up.kind == .upload); #expect(up.upload == nil); #expect(up.lesson.seconds == 12)
        #expect(try await api.publish(lesson: l.id, of: "t1", token: "x").lesson.isDraft == false)
        #expect(d.sent(from: nil)["video_kind"] == nil); #expect(d.sent(from: d).isEmpty)
    }
    /// A stopped upload goes on where the server stands, and a server that never moves on ends it.
    @Test func aStoppedVideoGoesOn() async throws {
        actor Server {
            var has = 30_000, offsets: [Int] = [], stuck = false
            init(stuck: Bool) { self.stuck = stuck }
            func start() -> Data { Data(#"{"data":{"size":50000,"received":10000,"part_bytes":20000}}"#.utf8) } // it says less than it has
            func put(_ offset: Int, _ n: Int) -> (Data, Int) {
                offsets.append(offset)
                if stuck || offset != has { return (Data("{\"code\":\"upload_offset\",\"received\":\(stuck ? 10_000 : has)}".utf8), 409) }
                has += n; return (Data((has < 50_000 ? "{\"data\":{\"size\":50000,\"received\":\(has),\"part_bytes\":20000}}" : #"{"data":{"size":null,"received":0,"part_bytes":20000,"lesson":{"id":"l","title":"L","video_kind":"upload"}}}"#).utf8), 200)
            }
        }
        let file = URL.temporaryDirectory.appending(path: "t-\(UUID().uuidString).mp4"); defer { try? FileManager.default.removeItem(at: file) }
        try Data(repeating: 7, count: 50_000).write(to: file)
        func api(_ s: Server) -> API {
            API(base: URL(string: "https://made.up/api/v1")!, transport: { _ in (await s.start(), 200) }, uploader: { r, part, tell in
                tell(1); let q = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value ?? ""
                return await s.put(Int(q) ?? -1, try Data(contentsOf: part).count)
            })
        }
        let good = Server(stuck: false); let l = try await api(good).upload(video: file, toLesson: "l", of: "t1", token: "x") { _ in }
        #expect(l.kind == .upload); #expect(await good.offsets == [10_000, 30_000])
        let bad = Server(stuck: true); await #expect(throws: APIError.self) { _ = try await api(bad).upload(video: file, toLesson: "l", of: "t1", token: "x") { _ in } }; #expect(await bad.offsets.count == 6)
    }
    @Test func readsAnInvitation() async throws {
        #expect(inviteCode(in: " https://spectrelo.com/tutor-invite#made-up-invitation \n") == "made-up-invitation"); #expect(inviteCode(in: "made-up-invitation") == "made-up-invitation")
        for bad in ["", "https://spectrelo.com/tutor-invite#", "https://spectrelo.com/tutor-invite", "short", "two words that are long"] { #expect(inviteCode(in: bad) == nil, "\(bad)") }
        try await api().accept(invite: "made-up-invitation", token: "x"); await #expect(throws: APIError.self) { try await api().accept(invite: "another-invitation", token: "x") }
    }
}
