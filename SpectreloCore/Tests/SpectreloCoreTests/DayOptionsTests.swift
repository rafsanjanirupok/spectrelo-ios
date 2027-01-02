import Foundation
import Testing
@testable import SpectreloCore

struct DayOptionsTests {
    private let begin = Date(timeIntervalSince1970: 1_800_000_000)

    @Test func aStopwatchCountsUpAndTellsTheServerNoLength() throws {
        var c = StudyClock(Session(id: "free", subject: .maths, minutes: 0), now: begin)
        #expect(c.isOpen && !c.isOver(at: begin + 7200) && c.part(at: begin + 1800) == 0.5 && c.part(at: begin + 7200) == 1)
        c.extend(minutes: 5, at: begin + 60); #expect(c.length == TimeInterval(StudyClock.longest * 60))
        c.pause(at: begin + 600); c.resume(at: begin + 900)
        let f = try #require(c.studied(at: begin + 1500)); #expect(f.planned == 0 && f.minutes == 20 && f.paused == 300)
        #expect(f.body["minutes"] is NSNull)
        let forgotten = try #require(StudyClock(Session(id: "free", subject: .maths, minutes: 0), now: begin).studied(at: begin + 90_000)); #expect(forgotten.minutes == 720, "never more than twelve hours")
        let kept = try JSONDecoder().decode(StudyClock.self, from: JSONEncoder().encode(c)); #expect(kept == c && kept.isOpen)
    }

    @Test func quietHoursTravelAsTwoAndLimitsCanGo() {
        var u = User(id: "u", displayName: "A", email: "a@example.com", emailVerified: true), w = Unsent()
        w.change(.quiet, to: .text("22:00-07:00"), server: u); w.change(.reviewCap, to: .number(40), server: u)
        #expect(w.body["quiet_start"] as? String == "22:00" && w.body["quiet_end"] as? String == "07:00" && w.body["quiet"] == nil && w.body["review_daily_cap"] as? Int == 40)
        let s = w.shown(on: u); #expect(s.quietStart == "22:00" && s.quietEnd == "07:00" && s.reviewCap == 40)
        u.quietStart = "22:00:00"; u.quietEnd = "07:00:00"; u.reviewCap = 40; #expect(u[.quiet] == .text("22:00-07:00"))
        w.settle(with: u); #expect(w.isEmpty)
        w.change(.quiet, to: .nothing, server: u); w.change(.reviewCap, to: .nothing, server: u)
        #expect(w.body["quiet_start"] is NSNull && w.body["quiet_end"] is NSNull && w.body["review_daily_cap"] is NSNull && w.shown(on: u).quietStart == nil && w.shown(on: u).reviewCap == nil)
    }

    @Test func aReminderRingsAtATimeOrBeforeSomething() throws {
        var d = ReminderDraft(at: begin); #expect(!d.canSave); d.title = " Pack "; #expect(d.canSave)
        #expect(d.body["title"] as? String == "Pack" && d.body["remind_at"] as? String == begin.formatted(.iso8601) && d.body["related_id"] is NSNull && d.body["body"] is NSNull)
        d.isBefore = true; #expect(!d.canSave); d.thing = "t1"; d.kind = "task"; #expect(d.canSave && d.body["remind_at"] is NSNull && d.body["related_type"] as? String == "task" && d.body["relative_minutes"] as? Int == 60)
        let r = try JSONDecoder().decode(Reminder.self, from: Data(#"{"id":"r","title":"T","body":null,"due_at":"2026-12-31T09:00:00Z","related_type":"assessment","related_id":"e","relative_minutes":1440,"done_at":"2026-12-31T10:00:00Z","delayed_by_quiet_hours":true}"#.utf8))
        #expect(r.kind == "assessment" && r.before == 1440 && r.doneAt != nil && r.isMoved == true && ReminderDraft(r).isBefore && ReminderDraft(r).minutes == 1440)
        #expect(try JSONDecoder().decode(Reminder.self, from: JSONEncoder().encode(r)) == r)
    }
}

extension DayOptionsTests {
    @Test func aSubjectsOwnColourGoesThroughTheApp() {
        #expect(Subject(colour: "amber") == .physics); #expect(Subject(colour: "slate") == Subject(colour: "blue")); #expect(Subject(colour: "red") == nil); #expect(Subject(colour: nil) == nil)
    }
    @Test func whatIsPutAwayComesBack() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), token = "t"
        try await api.put(.note, "n1", away: true, token: token)
        #expect(try await !api.allNotes("", token: token).contains { $0.id == "n1" })
        #expect(try await api.away(.note, course: "o1", token: token).map(\.id) == ["n1"])
        try await api.put(.note, "n1", away: false, token: token)
        #expect(try await api.allNotes("", token: token).contains { $0.id == "n1" })
        #expect(try await api.away(.note, course: "o1", token: token).isEmpty)
    }
    @Test func aListOfChaptersIsAddedAtOnce() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), token = "t", before = try await api.chapters(of: "o1", token: token).count
        try await api.add(chapters: ["Heat", " ", "Light"], to: "o1", token: token)
        #expect(try await api.chapters(of: "o1", token: token).count == before + 2)
        #expect(try await api.allNotes("no such words", token: token).isEmpty)
    }
}

extension DayOptionsTests {
    @Test func aFileIsSortedPutAwayAndALinkAdded() async throws {
        let api = MadeUpFiles(language: "en").api(), token = "t"
        try await api.change(file: "own2", title: "Sheet", course: "o1", chapter: nil, token: token)
        let f = try #require(try await api.ownFiles(token: token).first { $0.id == "own2" }); #expect(f.title == "Sheet" && f.course?.id == "o1")
        try await api.put(file: "own2", away: true, token: token)
        #expect(try await !api.ownFiles(token: token).contains { $0.id == "own2" }); #expect(try await api.awayFiles(token: token).map(\.name) == ["Sheet"])
        try await api.put(file: "own2", away: false, token: token); #expect(try await api.awayFiles(token: token).isEmpty)
        try await api.addLink("A book", "https://example.com/book", course: nil, token: token)
        let l = try #require(try await api.ownFiles(token: token).first); #expect(l.kind == .link && l.link?.host() == "example.com" && !l.opens)
    }
    @Test func wordsAreFoundInAllBooks() throws {
        let b = try JSONDecoder().decode(BookWithWords.self, from: Data(#"{"id":"b","title":"T","pages":4,"page":9,"snippet":["a ","wave"," b"]}"#.utf8))
        #expect(b.page == 9 && b.pages == 4 && b.snippet.match == "wave")
    }
}

extension DayOptionsTests {
    @Test func onePinnedLineADay() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), token = "t"
        try await api.save(line: nil, text: "Second", kind: .motivation, isPinned: true, token: token)
        let all = try await api.lines(token: token); #expect(all.filter(\.isPinned).count == 2)
        #expect(OwnLine.today(of: all, day: "2026-12-30") != OwnLine.today(of: all, day: "2026-12-31"))
        #expect(OwnLine.today(of: [], day: "2026-12-30") == nil)
        try await api.put(line: "r1", away: true, token: token)
        #expect(try await api.awayLines(token: token).map(\.id) == ["r1"]); #expect(try await !api.lines(token: token).contains { $0.id == "r1" })
    }
}

extension DayOptionsTests {
    @Test func ownListsAreKept() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), token = "t"
        var t = OwnTermDraft(); #expect(!t.canSave); t.term = "Node"; t.meaning = "A point at rest."; t.others = "zero, still point"; #expect(t.canSave); try await api.save(term: t, token: token)
        #expect(try await api.ownTerms(token: token).contains { $0.term == "Node" && $0.has("point") })
        try await api.put("w1", in: .glossary, away: true, token: token); #expect(try await api.away(in: .glossary, token: token).map(\.name) == ["Amplitude"])
        #expect(OwnLink.safe("example.org/a")?.absoluteString == "https://example.org/a"); for bad in ["", "javascript:alert(1)", "file:///etc/x", "word", "ftp://a.b"] { #expect(OwnLink.safe(bad) == nil, "\(bad)") }
        try await api.opened(link: "k1", token: token); #expect(try await api.links(token: token).first?.opened == 4)
        let g = Hurdle.groups(try await api.hurdles(of: "o1", token: token)); #expect(g.count == 1 && g[0].parts.count == 1)
        try await api.set(hurdle: "h1", .cleared, token: token); #expect(try await api.hurdleCounts(token: token).first?.cleared == 2)
        try await api.delete("h2", in: .milestones, token: token); try await api.restore("h2", in: .milestones, token: token); #expect(try await api.hurdles(of: "o1", token: token).count == 2)
    }
}

extension DayOptionsTests {
    @Test func aWeekOfClasses() async throws {
        let api = MadeUpPlanner(language: "en", zone: TimeZone(identifier: "Asia/Dhaka")!).api(language: "en"), token = "t", from = "2026-12-28", to = "2027-01-03"
        var week = try await api.timetable(from: from, to: to, token: token); #expect(week.classes.count == 2 && week.hours.count == 2)
        let h = try #require(week.hours.first); try await api.cancel(h, token: token)
        week = try await api.timetable(from: from, to: to, token: token); #expect(week.hours.first?.isOff == true)
        try await api.move(h, start: "12:00", end: "13:00", token: token); week = try await api.timetable(from: from, to: to, token: token); #expect(week.hours.first?.isMoved == true && week.hours.first?.start == "12:00")
        try await api.usual(h, token: token); week = try await api.timetable(from: from, to: to, token: token); #expect(week.hours.first?.start == "10:00" && week.hours.first?.isOff == false)
        var d = WeeklyClassDraft(weekday: 5, from: from); d.title = "Lab"; d.start = "15:00"; #expect(!d.canSave); d.end = "16:30"; #expect(d.canSave)
        _ = try await api.save(class: d, token: token); #expect(try await api.timetable(from: from, to: to, token: token).hours(on: "2027-01-01").map(\.title) == ["Lab"])
        let f = try await api.look(calendar: "BEGIN:VCALENDAR", token: token); #expect(f.entries.count == 1 && f.singles.count == 1 && f.skipped == 1); try await api.take(calendar: f, token: token)
        #expect(try await api.timetable(from: from, to: to, token: token).classes.count == 4)
        let a = try await api.calendarLink(token: token), b = try await api.calendarLink(isNew: true, token: token); #expect(a.webcal.scheme == "webcal" && a.url != b.url)
    }
}

extension DayOptionsTests {
    @Test func aGroupsWork() async throws {
        let api = MadeUpClasses(language: "en").api(language: "en"), k = "k1", g = "g1"
        var d = GroupTaskDraft(); #expect(!d.canSave); d.title = "Print the notes"; d.owner = "p2"; d.due = "2027-01-05"; #expect(d.canSave)
        let t = try await api.save(task: d, inGroup: g, in: k, token: "x"); #expect(t.owner?.id == "p2" && t.due == "2027-01-05" && t.mayRemove)
        #expect(try await api.tick(task: t.id, done: true, inGroup: g, in: k, token: "x").isDone)
        var e = GroupTaskDraft(t); e.owner = nil; e.due = nil; let u = try await api.save(task: e, inGroup: g, in: k, token: "x"); #expect(u.owner == nil && u.due == nil && u.title == "Print the notes")
        let n = try await api.tasks(inGroup: g, in: k, token: "x").count; try await api.remove(task: t.id, inGroup: g, in: k, token: "x"); #expect(try await api.tasks(inGroup: g, in: k, token: "x").count == n - 1)
        let m = try #require(try await api.meetings(inGroup: g, in: k, token: "x").first), one = try #require(m.times.first)
        let ticked = try await api.tick(times: m.mine.union([one.id]), meeting: m.id, inGroup: g, in: k, token: "x"); #expect(ticked.mine == [one.id] && ticked.times[0].names.count == 3)
        #expect(try await api.settle(time: one.id, meeting: m.id, inGroup: g, in: k, token: "x").settled?.id == one.id)
        #expect(try await api.settle(time: nil, meeting: m.id, inGroup: g, in: k, token: "x").settled == nil)
        let asked = try await api.ask(meeting: "Revision", times: [.now + 7200, .now + 3600, .now + 7200], inGroup: g, in: k, token: "x"); #expect(asked.times.count >= 2 && asked.mayManage)
        try await api.remove(meeting: asked.id, inGroup: g, in: k, token: "x"); #expect(try await api.meetings(inGroup: g, in: k, token: "x").count == 1)
        let mine = try await api.start(group: "Mine", in: k, token: "x"); #expect(mine.mayClose); try await api.close(group: mine.id, in: k, token: "x"); #expect(try await api.groups(in: k, token: "x").contains { $0.id == mine.id } == false)
    }
}

extension DayOptionsTests {
    @Test func subjectsWithTermsRoundsAndReadyLists() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), t = "x"
        let term = try await api.add(term: "Semester 3", token: t); #expect(try await api.terms(token: t).contains(term))
        var d = SubjectDraft(new: .subject, course: nil); d.name = "Statistics"; d.term = term.id; try await api.save(d, token: t)
        #expect(try await api.ownSubjects(token: t).first { $0.name == "Statistics" }?.term == term.id)
        let c = try await api.chapters(of: "o1", token: t); #expect(c.round == nil); try await api.read(chapter: c[0].id, rounds: 1, token: t)
        let now = try await api.chapters(of: "o1", token: t); #expect(now.round?.number == 1 && now.round?.left == now.count - 1 && now[0].roundOn != nil)
        let loss = try await api.loss(of: "o1", token: t); #expect(loss.chapters == now.count && !loss.isNothing)
        let lists = try await api.readyChapters(token: t), bio = try #require(lists.first { $0.id == "y2" }); #expect(bio.toAdd == 2 && !bio.isInMyCourses)
        #expect(try await api.take([bio], into: nil, token: t) == 2); #expect(try await api.take([bio], into: nil, token: t) == 0)
    }

    @Test func pastSessionsAndLetters() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), all = try await api.pastFocus(token: "x"), long = try #require(all.last)
        #expect(all.count == 2 && all[0].minutes == 40 && all[0].subject == "Physics" && long.subject == nil && !long.isCorrected)
        #expect(!PastFocus.fits(long.end, long.start) && !PastFocus.fits(long.start, long.start) && PastFocus.fits(long.start, long.end))
        try await api.correct(long, start: long.start, end: long.start.addingTimeInterval(1800), token: "x")
        let now = try #require(try await api.pastFocus(token: "x").last)
        #expect(now.isCorrected && now.end == long.start.addingTimeInterval(1800))
        #expect(Script.language(of: "What is শব্দ?") == "bn" && Script.language(of: "What is a wave?") == "en" && Script.language(of: "ما هو الصوت؟") == "ar" && Script.language(of: "12") == "en")
    }

    @Test func everyCourseInOneList() async throws {
        let api = MadeUpCourses(language: "en").api(language: "en"), all = try await api.allCourses(token: "x")
        #expect(all.map(\.id) == ["c1", "c8", "i-course"] && all.map(\.isMine) == [true, false, false] && all[2].product?.price().minor == 120_000 && all[1].product == nil && all[1].minutes == 40)
        #expect(all.filter { $0.has("chem") }.map(\.id) == ["i-course"] && all.allSatisfy { $0.has(" ") })
        try await api.joinFree(course: "c8", token: "x")
        let after = try await api.allCourses(token: "x")
        #expect(after[1].isMine)
    }

    @Test func draftsWaitForTheStudent() async throws {
        let api = MadeUpAssistant().api()
        let first = try await api.drafts(token: "x")
        #expect(first.map(\.id) == ["d1", "d2"] && first[0].origin == .page(file: "own1", title: "My notes on waves", number: 3) && first[1].origin == .note)
        #expect(first[0].words.contains("✓ Energy") && first[0].words.contains("- The water") && first[1].question.kind == .card)
        try await api.accept(draft: "d1", paper: OwnQuestion.Paper(label: "Final", year: 2025), token: "x")
        try await api.refuse(draft: "d2", token: "x")
        var left = try await api.drafts(token: "x")
        #expect(left.isEmpty)
        let made = try await api.draft(DraftWish(from: .file("own1", pages: 12), course: "o1"), token: "x")
        left = try await api.drafts(token: "x")
        #expect(made.count == 1 && made.leftOut.isEmpty && left.count == 1)
    }

    @Test func pagesOfADraft() {
        var w = DraftWish(from: .file("f", pages: 12), course: nil, page: 12)
        #expect(w.first == 12 && w.last == 12 && w.hasGoodPages && !w.isReady)
        w.first = 1; w.last = 10
        #expect(w.hasGoodPages)
        w.last = 11
        #expect(!w.hasGoodPages)
        #expect(DraftWish(from: .note("n"), course: "c").isReady)
        #expect(DraftWish(from: .note("n"), course: "c").body["note_id"] as? String == "n")
        #expect(DraftWish(from: .note("n"), course: "c").body["page_from"] == nil)
    }
}
