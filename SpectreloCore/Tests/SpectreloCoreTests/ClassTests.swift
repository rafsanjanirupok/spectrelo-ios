import Foundation
@testable import SpectreloCore
import Testing

@Suite struct ClassTests {
    /// Answers every question with these words.
    private func api(_ json: String, _ status: Int = 200) -> API { API(base: URL(string: "https://made.up/api/v1")!, transport: { _ in (Data(json.utf8), status) }) }

    @Test func onlyClassesAndNoneIsLostForOneBadRow() async throws {
        let all = try await api("""
        {"data":[{"id":"c","type":"course","name":"A course","my_role":"member"},{"id":"x","type":"class"},{"id":"q","type":"club","name":"New kind"},
        {"id":"k","type":"class","name":"Optics","department":"Physics","term_label":"Term 1","university":"","description":null,"my_role":"rep","as_admin":false,"helps":false,"member_count":31,"join_code":"AAAA2222","talk":true,"attendance":false,"groups":true,"questions_on":true,"member_uploads":false,"created_at":"2026-12-01T10:00:00.000000Z"}]}
        """).classes(token: "x")
        #expect(all.map(\.id) == ["k"]); #expect(all[0].line == "Physics · Term 1" && all[0].people == 31 && all[0].isRep && all[0].hasTalk && !all[0].hasAttendance && all[0].hasGroups)
    }

    @Test func theCodeIsFoundInALinkOrAMessage() {
        #expect(InviteCode.find(in: "Join us: https://example.org/join?code=WAVE-2345 see you") == "WAVE-2345")
        #expect(InviteCode.find(in: "https://example.org/join?x=1&code=wave2345&y=2") == "wave2345")
        #expect(InviteCode.find(in: "  wave 2345\n") == "wave 2345")
    }

    @Test func joiningLeadsToAClassOrACourse() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en")
        guard case .room(let c) = try await made.join(code: "wave-2345", token: "x") else { Issue.record("not a class"); return }
        #expect(c.id == "k2"); #expect(try await made.classes(token: "x").map(\.id) == ["k1", "k2"])
        await #expect(throws: APIError.self) { _ = try await made.join(code: "NOPE", token: "x") }
        #expect(try await api(#"{"data":{"id":"c","type":"course","name":"Waves","has_access":false}}"#).join(code: "a", token: "x") == .course(id: "c", title: "Waves"))
        try await made.leave(space: "k2", token: "x"); #expect(try await made.classes(token: "x").count == 1)
    }

    @Test func aNoticeWithEveryField() async throws {
        let n = try await api("""
        {"data":{"id":"n","space_id":"k","title":"Test","category":"exam","level":"pinned","ack_required":true,"deadline_at":"2026-12-30T10:00:00+06:00","author":"A","mine":false,"lesson_id":null,"exam_id":null,"live_session_id":"l","live_starts_at":"2026-12-30T10:00:00Z","live_cancelled":true,"created_at":"2026-12-29T10:00:00.000000Z","edited_at":"2026-12-29T11:00:00Z","read":true,"acknowledged":false,"excerpt":"Ex","body":"Body","versions":[{"title":"Old","body":"Older","replaced_at":"2026-12-29T11:00:00Z"},{"nothing":1}]}}
        """).notice("n", in: "k", token: "x")
        #expect(n.kind == .exam && n.level == .pinned && n.asksAnswer && n.isRead && !n.isAnswered && n.body == "Body" && n.isLiveOff); #expect(n.versions.map(\.title) == ["Old"] && n.edited != nil && n.deadline != nil && n.liveAt != nil)
        let l = try await api(#"{"data":[{"id":"a","title":"A","category":"party","level":"loud"},{"id":3}]}"#).notices(in: "k", token: "x")
        #expect(l.count == 1 && l[0].kind == .other && l[0].level == .normal && !l[0].isRead)
    }

    @Test func readingAndAnsweringStay() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en")
        #expect(try await made.notices(in: "k1", token: "x").filter { !$0.isRead }.count == 2)
        #expect(try await made.read(notice: "n1", in: "k1", token: "x").isAnswered == false)
        #expect(try await made.answer(notice: "n1", in: "k1", token: "x").isAnswered)
        #expect(try await made.notices(in: "k1", token: "x").filter { !$0.isRead }.map(\.id) == ["n2"])
    }

    @Test func aPollKeepsItsCountsBackUntilTheChoice() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en"), p = try await made.polls(in: "k1", token: "x")
        #expect(p[0].total == nil && p[0].part(p[0].options[0]) == nil && p[1].isClosed && p[1].part(p[1].options[0]) == 0.8)
        let v = try await made.vote("v1-0", poll: "v1", in: "k1", token: "x"); #expect(v.mine == "v1-0" && v.total == 5 && v.options[0].votes == 3)
        #expect(try await made.vote("v1-1", poll: "v1", in: "k1", token: "x").total == 5) // changed, not added
        await #expect(throws: APIError.self) { _ = try await made.vote("v2-0", poll: "v2", in: "k1", token: "x") }
    }

    @Test func hidingTakesTheWordsAndUnhidingBringsThemBack() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en"), h = try await made.hide(.poll("v1"), in: "k1", token: "x")
        let p = try await made.polls(in: "k1", token: "x")[0]; #expect(p.hidden == h.id && p.question.isEmpty && p.options.isEmpty)
        #expect(try await made.people(in: "k1", token: "x").first?.hidden == h.id); #expect(try await made.hiddenPeople(token: "x") == [h])
        try await made.unhide(h.id, token: "x"); try await made.unhide(h.id, token: "x") // the second time it was undone already
        #expect(try await made.polls(in: "k1", token: "x")[0].hidden == nil)
        #expect(!ClassThing.notice("n").canHide && ClassThing.answer("a", in: "q").path == "/questions/q/answers/a")
    }

    @Test func theRoutineByDay() async throws {
        let h = try await api("""
        {"data":{"from":"2026-12-29","to":"2027-01-11","slots":[],"occurrences":[
        {"key":"b","space_id":"k","slot_id":"s","change_id":null,"date":"2026-12-30","starts_at":"09:00:00","ends_at":"10:00:00","title":"B","teacher":"T","room":"1","link":"https://example.org/a","note":"N","status":"normal","moved_to":null,"moved_from":null},
        {"key":"a","date":"2026-12-29","starts_at":"09:00","ends_at":"10:00","title":"A","status":"moved_away","link":"javascript:alert(1)","moved_to":{"date":"2026-12-31","starts_at":"11:00:00"}},
        {"key":"c","date":"2026-12-29","starts_at":"08:00","ends_at":"08:30","title":"C","status":"something new"},{"key":"broken"}]}}
        """).routine(of: "k", token: "x")
        let d = ClassHour.byDay(h); #expect(d.map(\.day) == ["2026-12-29", "2026-12-30"] && d[0].hours.map(\.id) == ["c", "a"])
        #expect(d[1].hours[0].starts == "09:00" && d[1].hours[0].link != nil && d[0].hours[1].link == nil && d[0].hours[1].to?.starts == "11:00" && d[0].hours[0].state == .normal)
        #expect(ClassHour.next(in: h, today: "2026-12-29", now: "08:10")?.id == "c"); #expect(ClassHour.next(in: h, today: "2026-12-29", now: "08:30")?.id == "b") // the moved one is not next
        #expect(ClassHour.next(in: h, today: "2026-12-30", now: "10:00") == nil)
    }

    @Test func aReportSaysWhatAndWhy() async throws {
        let seen = Box(), api = API(base: URL(string: "https://made.up/api/v1")!, transport: { r in await seen.keep(r); return (Data(), 201) })
        try await api.report(.message("m", in: "g"), in: "k", .abuse, note: " ", token: "x")
        let r = await seen.r; #expect(r?.url?.path() == "/api/v1/spaces/k/groups/g/messages/m/report" && r?.httpMethod == "POST")
        #expect(r?.httpBody.flatMap { String(data: $0, encoding: .utf8) }?.contains("\"abuse\"") == true)
    }
    // MARK: Files, questions, chapters, attendance

    @Test func filesStandUnderTheirLabels() async throws {
        let f = try await api("""
        {"data":[{"status":"pending","mine":true,"id":"a","title":null,"label":null,"name":"a.pdf","mime":"application/pdf","size":10,"uploader":"U","created_at":"2026-12-29T10:00:00Z","kind":"file","url":null,"host":null,"note":null,"lesson":null,"lesson_gone":false},
        {"status":"approved","mine":false,"id":"b","title":"B","label":"Waves","name":"b","mime":"","size":0,"kind":"link","url":"https://example.org/b","host":"example.org"},{"title":"no id"}],"meta":{"used_bytes":10,"quota_bytes":100}}
        """).files(in: "k", token: "x"), g = ClassFile.byLabel(f)
        #expect(f.count == 2 && f[0].isWaiting && f[0].isMine && f[0].file.title == "a.pdf" && f[1].file.link != nil); #expect(g.map(\.label) == ["Waves", nil])
        let made = MadeUpClasses(language: "en").api(language: "en"), o = try await made.open(file: "f1", of: "k1", token: "x")
        #expect(o.kind == "pdf"); #expect(try await MadeUpCourses(language: "en").api(language: "en").pieces(of: o, course: "k1", token: "x").bytes(0, 4) == Data("%PDF".utf8)) // the reader asks the courses
        #expect(try await made.open(file: "f3", of: "k1", token: "x").kind == "other")
    }

    @Test func aQuestionWithEveryField() async throws {
        let q = try await api("""
        {"data":{"id":"q","hidden_id":null,"title":"T","body":"B","author":null,"mine":true,"can_manage":true,"media":{"kind":"voice","seconds":12,"url":"/api/v1/x?signature=a"},"lesson_id":null,"answer_count":3,"helped_answer_id":"a","created_at":"2026-12-29T10:00:00Z","answers":[
        {"id":"a","hidden_id":null,"body":"","author":"A","mine":false,"media":{"kind":"photo","seconds":null,"url":"/api/v1/y"},"official":true,"can_remove":false,"helped":true,"created_at":"2026-12-29T10:00:00Z"},
        {"id":"b","hidden_id":"h","body":null,"author":"B","mine":false,"media":null,"official":false,"can_remove":false,"helped":false,"created_at":"2026-12-29T10:00:00Z"},{"body":"no id"}]}}
        """).question("q", in: "k", token: "x")
        #expect(q.author == nil && q.media?.isVoice == true && q.media?.seconds == 12 && q.helped == "a" && q.mayManage && q.answers?.count == 2)
        #expect(q.answers?[0].isOfficial == true && q.answers?[0].media?.isVoice == false && q.answers?[0].body == "" && q.answers?[1].hidden == "h")
    }

    @Test func askingAnsweringMarkingAndRemoving() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en"), q = try await made.ask("Mine", more: "", in: "k1", token: "x")
        #expect(try await made.questions(in: "k1", token: "x").first?.id == q.id); #expect(q.mayManage)
        try await made.answer("Like this", question: "q1", in: "k1", token: "x"); try await made.helped("a1", question: "q1", in: "k1", token: "x")
        let one = try await made.question("q1", in: "k1", token: "x"); #expect(one.answers?.last?.body == "Like this" && one.answers?.last?.mayRemove == true && one.helped == "a1")
        try await made.helped(nil, question: "q1", in: "k1", token: "x"); #expect(try await made.question("q1", in: "k1", token: "x").helped == nil)
        try await made.remove(question: "q1", answer: one.answers!.last!.id, in: "k1", token: "x"); #expect(try await made.question("q1", in: "k1", token: "x").answers?.count == 2)
        _ = try await made.hide(.answer("a1", in: "q1"), in: "k1", token: "x"); #expect(try await made.question("q1", in: "k1", token: "x").answers?[0].hidden == "h-p2")
        try await made.remove(question: q.id, in: "k1", token: "x"); #expect(try await made.questions(in: "k1", token: "x").count == 2)
    }

    @Test func chaptersAndAttendance() async throws {
        let l = try await api("""
        {"data":[{"id":"s","space":{"id":"k","name":"K","type":"class"},"programme":null,"course_name":"Optics","items":[{"name":"Light","size":3},{"name":"Lenses","size":null}],"attribution":"From a list","shared_by":"A","is_mine":false,"can_remove":false,"check":{"name":"R","role":null,"at":"2026-12-29T10:00:00Z"},"my_course_id":"m","to_add":1,"created_at":"2026-12-29T10:00:00Z"},{"id":"no name"}]}
        """).chapterLists(in: "k", token: "x")
        #expect(l.count == 1 && l[0].chapters == ["Light", "Lenses"] && l[0].check?.isTutor == false && l[0].isInMyCourses && l[0].toAdd == 1)
        let made = MadeUpClasses(language: "en").api(language: "en"); #expect(try await made.add(chapters: "s1", in: "k1", token: "x").added == 4); #expect(try await made.chapterLists(in: "k1", token: "x")[0].toAdd == 0)
        let a = try await api("""
        {"data":{"mine":{"counts":{"present":5,"late":1,"absent":1,"excused":1},"attended":6,"counted":7,"percent":85.7,"rows":[{"id":"r","date":"2026-12-28","title":"Optics","starts_at":"09:00","status":"late"},{"id":"t","date":"2026-12-27","title":"Optics","starts_at":null,"status":"asleep"}]},"sheets":null,"more":false}}
        """).attendance(in: "k", token: "x")
        #expect(a.counts[.late] == 1 && a.attended == 6 && a.percent == 85.7 && a.rows.map(\.mark) == [.late, nil])
        #expect(try await api(#"{"data":{"mine":{"counts":{},"attended":0,"counted":0,"percent":null,"rows":[]},"sheets":null}}"#).attendance(in: "k", token: "x").percent == nil)
    }

    // MARK: Study groups and live classes

    private func talk(_ json: String) throws -> GroupTalk { try JSONDecoder().decode(GroupTalk.self, from: Data(json.utf8)) }
    private func m(_ id: String, _ t: String) -> String { #"{"id":"\#(id)","hidden_id":null,"body":"w","author":"A","mine":false,"can_remove":false,"created_at":"2026-12-29T\#(t):00Z"}"# }

    @Test func groupMessagesWithComingsAndGoings() async throws {
        var t = try talk(#"{"messages":[\#(m("3", "10:00")),{"id":"4","hidden_id":null,"body":null,"author":null,"mine":true,"can_remove":false,"created_at":"2026-12-29T11:00:00Z"},{"body":"no id"}],"more":true,"visits":[{"id":"v","display_name":"B","is_me":false,"joined_at":"2026-12-29T08:00:00Z","left_at":"2026-12-29T10:30:00Z"}]}"#)
        #expect(t.lines.map(\.id) == ["3", "left-v", "4"] && t.messages[1].body == nil) // the arrival is older than what is here
        t.add(older: try talk(#"{"messages":[\#(m("1", "07:00")),\#(m("2", "09:00")),\#(m("3", "10:00"))],"more":false,"visits":[]}"#))
        #expect(t.lines.map(\.id) == ["1", "came-v", "2", "3", "left-v", "4"])
        t.renew(try talk(#"{"messages":[\#(m("3", "10:00")),\#(m("5", "12:00"))],"more":true,"visits":[]}"#)); #expect(t.messages.map(\.id) == ["1", "2", "3", "5"] && !t.hasMore) // older pages stay
        t.renew(try talk(#"{"messages":[\#(m("9", "13:00"))],"more":true,"visits":[]}"#)); #expect(t.messages.map(\.id) == ["9"] && t.hasMore) // a gap: from the newest again
    }
    @Test func joiningAGroupWritingAndLeaving() async throws {
        let made = MadeUpClasses(language: "en").api(language: "en"), all = try await made.groups(in: "k1", token: "x")
        #expect(all.map(\.isJoined) == [true, false, false] && all[2].isFull)
        #expect(try await made.join(group: "g2", in: "k1", token: "x").isJoined); await #expect(throws: APIError.self) { _ = try await made.join(group: "g3", in: "k1", token: "x") }
        let s = try await made.say("Hello", inGroup: "g1", in: "k1", token: "x"); #expect(try await made.talk(inGroup: "g1", in: "k1", token: "x").messages.last?.body == "Hello")
        try await made.remove(message: s.id, inGroup: "g1", in: "k1", token: "x"); #expect(try await made.talk(inGroup: "g1", in: "k1", token: "x").messages.last?.body == nil)
        #expect(try await made.start(group: "New", in: "k1", token: "x").isInCharge); #expect(try await made.groups(in: "k1", token: "x").count == 4); #expect(try await made.people(inGroup: "g1", in: "k1", token: "x").contains { $0.isMe })
        try await made.leave(group: "g1", in: "k1", token: "x"); #expect(try await made.groups(in: "k1", token: "x")[0].isJoined == false)
    }

    @Test func aPhotoOrAVoiceNoteGoesWithAQuestion() async throws {
        let plain = Data([0, 0, 0, 28]) + Data("ftypM4A ".utf8) + Data(repeating: 7, count: 20), v = PostNote(voice: plain, seconds: 12)
        #expect(v.data.count == plain.count && v.data[4..<12] == Data("ftypM4B ".utf8) && v.data[12...] == plain[12...])
        #expect(PostNote(voice: Data([1, 2]), seconds: 1).data == Data([1, 2]) && PostNote(photo: plain).data == plain) // nothing else is touched
        let sent = Sent()
        let api = API(base: URL(string: "https://made.up/api/v1")!, transport: { _ in (Data(), 500) }, uploader: { r, file, _ in
            await sent.keep(r.url!.path(), String(decoding: try Data(contentsOf: file), as: UTF8.self))
            return (Data(#"{"data":{"id":"q","title":"T","created_at":"2026-12-29T10:00:00Z"}}"#.utf8), 201)
        })
        #expect(try await api.ask("T", more: "", note: v, in: "k1", token: "x").id == "q")
        var form = await sent.form; #expect(form.contains("name=\"media_seconds\"\r\n\r\n12\r\n") && form.contains("name=\"media\"; filename=\"voice.m4a\"") && form.contains("name=\"title\"") && !form.contains("name=\"body\""))
        try await api.answer("", note: PostNote(photo: Data("jpeg".utf8)), question: "q", in: "k1", token: "x")
        form = await sent.form; let path = await sent.path; #expect(path.hasSuffix("spaces/k1/questions/q/answers") && form.contains("photo.jpg") && !form.contains("media_seconds") && !form.contains("name=\"body\""))
        let made = MadeUpClasses(language: "en").api(language: "en"); #expect(try await made.ask("With a photo", more: "", note: PostNote(photo: Data("jpeg".utf8)), in: "k1", token: "x").title == "With a photo")
    }
    private actor Sent { var path = "", form = ""; func keep(_ p: String, _ f: String) { path = p; form = f } }

    @Test func aLiveClassAndItsState() async throws {
        let l = try await api("""
        {"data":[{"id":"l","space_id":"c","space_name":"C","title":"T","note":"N","starts_at":"2026-12-29T10:00:00Z","ends_at":"2026-12-29T11:00:00Z","duration_minutes":60,"join_opens_at":"2026-12-29T09:50:00Z","status":"scheduled","cancelled_at":null,"meeting_host":"meet.example.org","provider":"link","recording":{"lesson_id":"x","title":"Film"}},
        {"id":"no start","title":"T"},{"id":"u","title":"U","starts_at":"2026-12-29T10:00:00Z","status":"new word"},{"id":"o","title":"O","starts_at":"2026-12-29T10:00:00Z","status":"cancelled"}],"meta":{"now":"2026-12-29T09:00:00Z"}}
        """).live(in: "c", token: "x")
        func at(_ h: String) -> Date { serverDate("2026-12-29T\(h):00Z")! }
        #expect(l.map(\.id) == ["l", "u", "o"] && l[0].recording == "Film" && l[0].host == "meet.example.org" && !l[0].isOurRoom && l[1].minutes == 60)
        #expect(l[0].state(at: at("09:00")) == .scheduled && l[0].state(at: at("10:30")) == .live && l[0].state(at: at("11:00")) == .ended); #expect(l[2].state(at: at("10:30")) == .cancelled && l[1].state(at: at("09:00")) == .unknown)
        #expect(try await MadeUpClasses(language: "en").api(language: "en").liveSoon(token: "x").map { $0.state(at: .now) } == [.live, .scheduled, .live, .cancelled])
        #expect(l[0].state(at: at("09:49")) == .scheduled && l[0].state(at: at("09:50")) == .open)
    }
    private actor Box { var r: URLRequest?; func keep(_ r: URLRequest) { self.r = r } }
}

struct LiveDoorTests {
    private func api(_ json: String, _ status: Int = 200) -> API { API(base: URL(string: "https://made.up/api/v1")!, transport: { _ in (Data(json.utf8), status) }) }
    @Test func theDoorOfALiveClass() async throws {
        #expect(try await api(#"{"data":{"kind":"link","url":"https://meet.example.org/a","host":"meet.example.org"}}"#).join(live: "l", in: "c", token: "x") == .meeting(URL(string: "https://meet.example.org/a")!))
        let way = try await api(#"{"data":{"kind":"room","driver":"jaas","domain":"rooms.example.org","room":"a/r","jwt":"made-up","moderator":false,"muted":true,"title":"Waves","name":"Sam","ends_at":"2026-12-31T10:00:00+00:00"}}"#).join(live: "l", in: "c", token: "x")
        if case .room(let p) = way {
            #expect(p.domain == "rooms.example.org"); #expect(!p.isPractice); #expect(p.isMuted); #expect(p.shuts.timeIntervalSince(p.ends) == 900)
            let said = String(decoding: p.wish, as: UTF8.self); #expect(said.contains("made-up")); #expect(said.contains("Sam"))
        } else { Issue.record("the room opens") }
        await #expect(throws: APIError.unreadable(status: 200)) { try await api(#"{"data":{"kind":"room","domain":"evil.org/x?","room":"r"}}"#).join(live: "l", in: "c", token: "x") }
        for bad in ["http://meet.example.org/a", "javascript:alert(1)", "tel:123", ""] { // only a real web address is opened
            await #expect(throws: APIError.unreadable(status: 200)) { try await api(#"{"data":{"kind":"link","url":"\#(bad)"}}"#).join(live: "l", in: "c", token: "x") }
        }
        let made = MadeUpClasses(language: "en").api(language: "en")
        #expect(try await made.join(live: "w4", in: "c1", token: "x") == .meeting(URL(string: "https://meet.example.org/made-up")!))
        do { _ = try await made.join(live: "w2", in: "c1", token: "x"); Issue.record("not open yet") } catch let e as APIError { #expect(e.problem?.code == "not_open") }
    }
}
