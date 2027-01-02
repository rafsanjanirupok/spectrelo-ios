import Foundation
@testable import SpectreloCore
import Testing

@Suite struct PlannerTests {
    let dhaka = TimeZone(identifier: "Asia/Dhaka")!
    let now: @Sendable () -> Date = { serverDate("2026-12-29T06:00:00Z")! }
    func made(_ empty: Bool = false) -> MadeUpPlanner { MadeUpPlanner(language: "en", zone: dhaka, isEmpty: empty, now: now) }
    func ask<T>(_ api: API, _ a: PlanAsk<T>) async throws -> T { try a.read(try await api.plan(a, token: "t")) }
    /// The answer in the server's envelope, read as the app reads it.
    func read<T: Decodable & Sendable>(_ s: String, _ t: T.Type) throws -> T { try PlanAsk<T>("x").read(Data(#"{"data":\#(s)}"#.utf8)) }

    @Test func daysAreCountedWithoutAClock() {
        #expect(PlanDate.adding(3, to: "2026-12-30") == "2027-01-02" && PlanDate.adding(-1, to: "2028-03-01") == "2028-02-29" && PlanDate.days(from: "2026-12-29", to: "2027-01-05") == 7)
        #expect(PlanDate.weekday("2026-12-29") == 2 && PlanDate.weekday("2026-12-27") == 7)
        #expect(PlanDate.week(of: "2026-12-29", from: 6).first == "2026-12-26" && PlanDate.week(of: "2026-12-29", from: 1) == ["2026-12-28", "2026-12-29", "2026-12-30", "2026-12-31", "2027-01-01", "2027-01-02", "2027-01-03"])
    }
    @Test func aFullTaskIsReadAndABadOneLeftOut() throws {
        let t = try read(#"[{"id":"a","title":"Read · Waves","notes":"n","course_id":"c","topic_id":"t","exam_plan_id":"p","study_item_id":"i","estimate_minutes":45,"due_date":"2026-12-29","due_time":"17:30:00","priority":"high","done_at":null,"archived_at":null,"version":3,"course":{"id":"c","name":"Physics","colour":"red"},"topic":{"id":"t","name":"Waves","chapter_key":"phy1-1"},"exam_plan":{"id":"p","exam_date":"2027-01-20"},"study_item":{"id":"i","kind":"ebook"}},{"title":"no id"},{"id":"b","title":"New kind","priority":"someday"}]"#, PlanRows<PlanTask>.self).rows
        #expect(t.map(\.id) == ["a", "b"] && t[0].time == "17:30" && t[0].topic?.chapter_key == "phy1-1" && t[0].isStep && t[0].stepKind == "ebook" && t[0].plan?.exam_date == "2027-01-20" && t[0].priority == .high && !t[0].isDone && t[1].priority == .medium)
    }
    /// AI writes the days; what is kept is what the student saw, with the mark that came along.
    @Test func aGoalBecomesAPlan() async throws {
        let api = made().api(language: "en"), token = "t"
        var w = GoalWish()
        w.goal = "  Waves before the test "; w.end = "2027-01-05"
        #expect(!w.isReady(today: "2026-12-29"))
        w.hours = try await api.studyWeek(token: token).hours
        #expect(w.hours[1] == 1.5 && w.hours.count == 7 && w.isReady(today: "2026-12-29") && !w.isReady(today: "2027-01-05") && !w.isReady(today: "2026-11-01"))
        #expect(w.body["goal"] as? String == "Waves before the test" && w.body["end_date"] as? String == "2027-01-05")
        let days = try await api.goalDays(w, token: token)
        #expect(days.sessions == 3 && days.minutes == 135 && days.shown.count == 3 && days.shown[0].blocks[0].isAI && days.days[2].sessions[0].activity == "mock")
        let p = try await api.saveGoal(w, days, labels: ["read": "Read"], token: token)
        #expect(p.kind == "goal" && p.tasks.count == 3)
        let again = try await api.adjust(plan: p.id, note: "less reading", token: token)
        #expect(again.removes == 2 && again.adds == 3)
        #expect(try await api.saveAdjusted(plan: p.id, note: "less reading", again, labels: [:], token: token).tasks.count == 3)
        try await api.keep(week: [1: 2, 7: 0.5], token: token)
        let kept = try await api.studyWeek(token: token).hours
        #expect(kept[1] == 2 && kept[7] == 0.5 && kept[3] == 0)
    }
    @Test func aPlanLookedOverByAI() async throws {
        let api = made().api(language: "en")
        var i = PlanInputs()
        i.courses = ["k1"]; i.weeks = 1; i.hours = [1: 2, 2: 2, 3: 2]; i.topics = [.init(id: "t1"), .init(id: "t2")]
        let r = try await api.refine(i, token: "t")
        #expect(r.isBetter && r.preview.plan.days.flatMap(\.blocks).allSatisfy { $0.isAI && $0.minutes == 75 })
        let given = r.preview.plan.given, first = given.first?["allocations"] as? [[String: any Sendable]]
        #expect(first?.first?["minutes"] as? Int == 75 && first?.first?["reason"] != nil)
        #expect(try await !api.save(i, refined: r.preview.plan, labels: [:], token: "t").tasks.isEmpty)
    }
    @Test func aFullExamIsRead() throws {
        let e = try read(#"[{"id":"a","user_id":"u","course_id":"c","name":"Final","type":"exam","date":"2026-12-31","time":"09:30:00","weight":12.5,"topic_ids":["t1","t2"],"grade_value":40,"grade_max":50,"grade_note":null,"course":{"id":"c","name":"Physics","colour":null}},{"id":"b","name":"New","type":"hologram","date":"2026-12-31","time":null,"weight":null,"topic_ids":null,"grade_value":null,"grade_max":null,"grade_note":null,"course":null}]"#, PlanRows<PlanExam>.self).rows
        #expect(e.count == 2 && e[0].weight == 12.5 && e[0].topics == ["t1", "t2"] && e[0].mark == 40 && e[0].time == "09:30" && e[1].kind == .other && e[1].body["type"] as? String == "hologram")
    }
    @Test func theDayGoesByTheClock() throws {
        var a = PlanTask(id: "a", title: "Late", due: "2026-12-29"); a.time = "18:00"
        let b = PlanTask(id: "b", title: "Whenever", due: "2026-12-29"); var e = PlanExam(name: "Test", date: "2026-12-29"); e.id = "e"; e.time = "10:00"
        let w = PlanWeek(tasks: [b, a, PlanTask(id: "c", title: "Some day")], exams: [e])
        #expect(w.rows(on: "2026-12-29").map(\.id) == ["exam-e", "task-a", "task-b"] && w.undated.map(\.id) == ["c"] && w.isOpen(on: "2026-12-29") && !w.isOpen(on: "2026-12-30"))
    }
    @Test func remindersAreTheWebsites() {
        var e = PlanExam(name: "T", kind: .exam, date: "2027-01-20"); e.time = "10:00"
        #expect(e.rungs(for: .college, now: now(), zone: dhaka) == [10080, 1440, 120])
        e.kind = .admission_test; #expect(e.rungs(for: .college, now: now(), zone: dhaka) == [10080, 1440]) // thirty days before is over
        e.kind = .homework; #expect(e.rungs(for: .school, now: now(), zone: dhaka) == [900])
        #expect(Set(PlanExam.Kind.order(for: .school)) == Set(PlanExam.Kind.allCases) && PlanExam.Kind.order(for: .own).count == 15)
    }
    @Test func aTaskIsAddedMovedAndTakenBack() async throws {
        let m = made(), api = m.api(language: "en"), q = API.planTasks(from: "2026-12-26", to: "2027-01-01")
        #expect(try await ask(api, q).rows.map(\.id).contains("s2"))
        var t = PlanTask(title: " Draw the cell ", due: "2026-12-30"); t.minutes = 20; t.course = PlanCourse(id: "k4", name: "")
        await m.set(loses: true); await #expect(throws: APIError.offline) { try await api.add(t, token: "t") }
        let s = try await api.add(t, token: "t"); #expect(s.id == t.id && s.title == "Draw the cell" && s.course?.name == "Biology")
        #expect(try await ask(api, q).rows.filter { $0.title == "Draw the cell" }.count == 1) // the lost answer made no second one
        #expect(try await api.move(task: s.id, to: "2026-12-31", token: "t").due == "2026-12-31"); #expect(try await api.move(task: s.id, to: nil, token: "t").due == nil)
        let back = try await api.move(task: s.id, to: "2026-12-30", time: "17:00:00", token: "t"); #expect(back.due == "2026-12-30" && back.time == "17:00", "Undo brings the hour back too")
        try await api.plan("DELETE", "tasks/\(s.id)", token: "t"); #expect(try await !ask(api, q).rows.contains { $0.id == s.id })
        try await api.plan("POST", "tasks/\(s.id)/restore", token: "t"); #expect(try await ask(api, q).rows.contains { $0.id == s.id })
    }
    @Test func anEmptiedFieldIsToldAsEmpty() throws {
        let r = try API().request("PATCH", "tasks/a", body: PlanTask(id: "a", title: "x").body), b = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
        #expect(b["due_date"] is NSNull && b["course_id"] is NSNull && b["priority"] as? String == "medium")
    }
    @Test func numbersAreReadAsPeopleWriteThem() { #expect(PlanNumber.read(" ৪০.৫ ") == 40.5 && PlanNumber.read("12,5") == 12.5 && PlanNumber.read("1,234") == nil && PlanNumber.read("-4") == nil && PlanNumber.read("") == nil && PlanNumber.read("1.2.3") == nil && PlanNumber.text(40) == "40" && PlanNumber.text(12.5) == "12.5") }
    @Test func theCopyOnThePhoneHasASafeName() { #expect(API.planExams(from: "2026-12-29").name == "assessments&from=2026-12-29" && API.planTopics(of: "a/b").name == "courses_a_b") }

    // MARK: The next step

    func facts(_ change: (inout PlanFacts) -> Void) -> [PlanStep] { var f = PlanFacts(); f.courses = [PlanCourse(id: "c1", name: "Pharmacology", topics: 3, questions: 12)]; change(&f); return PlanStep.list(f, now: serverDate("2026-10-29T10:00:00Z")!, today: "2026-10-29") }
    @Test func withoutSubjectsTheStepIsToAddOne() { #expect(facts { $0.courses = [] }.map(\.id) == ["add-course"]) }
    @Test func theOrderOfTheStepsIsTheWebsites() throws {
        let r = try read(#"{"window":{"days":30,"from":"x"},"recurring_mistakes":4,"weak_topics":{"weak":[{"topic":{"id":"t1","name":"Beta blockers","course_id":"c1"},"n":10,"correct":4,"accuracy":0.4,"lower_bound":0.2}],"too_few":[],"threshold":0.6},"by_course":[{"course":{"id":"c1","name":"Pharmacology","colour":null,"code":null},"fresh_accuracy":{"value":0.45,"n":20,"correct":9,"partial":0,"state":"ok"},"coverage":{}},{"course":{"id":"c2","name":"New"},"fresh_accuracy":{"value":null,"n":1,"state":"insufficient"}}]}"#, PlanFacts.Results.self)
        let v = try read(#"{"due":5,"oldest_due_at":"2026-10-27T10:00:00.000000Z","next_due_at":null,"scheduled":9,"today":{},"leeches":0}"#, PlanFacts.Review.self)
        #expect(facts { $0.results = r; $0.review = v }.map(\.id) == ["review", "weak-topic-t1", "mistakes"])
        let only = try read(#"{"window":{"days":30},"recurring_mistakes":0,"weak_topics":{"weak":[]},"by_course":[{"course":{"id":"c1","name":"Pharmacology"},"fresh_accuracy":{"value":0.45,"n":20,"correct":9,"partial":0,"state":"ok"}}]}"#, PlanFacts.Results.self)
        #expect(facts { $0.results = only }.first?.kind == .weakCourse(id: "c1", name: "Pharmacology", right: 9, of: 20, days: 30, part: 0.45))
        #expect(facts { $0.courses.append(PlanCourse(id: "c2", name: "Empty", topics: 2)) }.map(\.id) == ["questions-c2", "practise"])
        #expect(facts { $0.courses = [PlanCourse(id: "c1", name: "A")] }.map(\.id) == ["first-questions"])
    }
    @Test func anUnfinishedPracticeAndAnOldDoubtAreNamed() throws {
        let s = try read(#"[{"id":"s1","started_at":"2026-10-28T10:00:00.000000Z","finished_at":null,"attempts_count":3,"question_ids":["1","2","3","4","5","6","7","8","9","10"],"course":null,"label":{"topic":null}},{"id":"old","started_at":"2026-10-01T10:00:00Z","finished_at":null,"attempts_count":0,"question_ids":["1"]}]"#, PlanRows<PlanFacts.Practice>.self).rows
        let d = try read(#"[{"id":"d1","question_text":"Why?","priority":"high","status":"open","created_at":"2026-10-10T08:00:00.000000Z"},{"id":"d2","question_text":"New","priority":"high","status":"open","created_at":"2026-10-28T08:00:00Z"}]"#, PlanRows<PlanFacts.Doubt>.self).rows
        let f = facts { $0.sessions = s; $0.doubts = d }
        #expect(f[0].kind == .unfinished(session: "s1", done: 3, of: 10, course: nil) && f[1].kind == .doubt(id: "d1", text: "Why?", days: 19))
    }
    @Test func missedSessionsAskForANewPlanUnlessItIsSpent() throws {
        let t = try read(#"[{"id":"1","title":"a","due_date":"2026-10-27","exam_plan":{"id":"p1","exam_date":"2026-11-20"}},{"id":"2","title":"b","due_date":"2026-10-27","exam_plan":{"id":"p2","exam_date":"2026-11-20"}},{"id":"3","title":"c","due_date":"2026-10-28","exam_plan":{"id":"p2","exam_date":"2026-11-20"}},{"id":"4","title":"d","due_date":"2026-10-28","exam_plan":{"id":"p3","exam_date":"2026-10-29"}},{"id":"5","title":"e","due_date":"2026-10-28","study_item_id":"i","exam_plan":{"id":"p1","exam_date":"2026-11-20"}},{"id":"6","title":"f","due_date":null}]"#, PlanRows<PlanTask>.self).rows
        #expect(facts { $0.late = t }.first?.kind == .replan(plan: "p2", count: 2)); #expect(facts { $0.late = [t[3]] }.map(\.id) == ["practise"])
    }
    @Test func aDeadlineCountsWithinThreeDays() throws {
        func f(_ n: Int) throws -> [String] { let d = try read(#"{"date":"x","next_deadline":{"id":"e","name":"Essay","type":"essay","date":"2026-10-31","time":null,"course":null,"days_left":\#(n)}}"#, PlanFacts.TodaysDeadline.self).next; return facts { $0.deadline = d }.map(\.id) }
        #expect(try f(0).first == "deadline-e"); #expect(try f(3).first == "deadline-e"); #expect(try f(4).first == "practise"); #expect(try read(#"{"next_deadline":null}"#, PlanFacts.TodaysDeadline.self).next == nil)
    }

    // MARK: Plans

    @Test func aSavedPlanIsReadWhole() throws {
        let p = try read(#"{"id":"p","name":"Final","assessment_id":null,"course_id":"c","timezone":"Asia/Dhaka","inputs":{"hours":{"1":2.5},"order":"need","weeks":null,"course_ids":["c"],"topics":[{"id":"t1","weight":1},{"id":"t2","weight":0.5}],"hsc":{"order":"serial","per_week":6,"hours":4,"cycle_start":"2026-12-01","subjects":[]}},"summary":{"totals":{},"shortfall":null,"warnings":[],"days":[{"date":"2026-12-30","review_day":false,"capacity_minutes":120,"allocations":[{"topic_id":"t1","minutes":60,"activity":"read","reason":{"key":"not_covered","params":[]},"reason_text":null,"source":"rules"},{"topic_id":"t2","minutes":30,"activity":"hologram","reason":{"key":"weak","params":{"accuracy":45.5,"x":null}},"reason_text":"Because","source":"ai","task_id":"k2"}]}]},"source":"rules","exam_date":"2027-01-10","start_date":"2026-12-20","replanned_at":null,"created_at":"2026-12-20T00:00:00Z","course":null,"courses":[{"id":"c","name":"Physics","colour":null}],"kind":"length","hsc":true,"study":null,"topics":[{"id":"t1","name":"A","course_id":"c","chapter_key":"h1"},{"id":"t2","name":"B","course_id":"c","chapter_key":null}],"tasks":[{"id":"k1","title":"Read: A","course_id":"c","topic_id":"t1","estimate_minutes":60,"priority":"medium","due_date":"2026-12-30","done":true},{"id":"k2","title":"B","course_id":"c","topic_id":"t2","estimate_minutes":30,"priority":"medium","due_date":"2027-01-02","done":false}],"progress":{"tasks":2,"done":1,"missed":0,"minutes_done":60,"minutes_planned":90},"today":"2026-12-29","replan_suggested":false,"catch_up":false,"reviews_due":{}}"#, PlanSaved.self)
        #expect(p.end == "2027-01-09" && p.part == 0.5 && p.byDay.map(\.day) == ["2026-12-30", "2027-01-02"] && p.hsc?.perWeek == 6)
        // Found by topic and day, and by its own id after the student moved it.
        #expect(p.block(of: p.tasks[0])?.reason?.key == "not_covered" && p.block(of: p.tasks[1])?.isAI == true && p.block(of: p.tasks[1])?.reason?.numbers == ["accuracy": 45.5])
        #expect(p.chapters.map(\.isFinished) == [true, false] && p.chapters[1].next == "2027-01-02")
    }
    @Test func aPlanWithoutASummaryStillOpens() throws {
        let p = try read(#"{"id":"p","name":"Goal","inputs":[],"summary":null,"exam_date":"2027-01-10","start_date":"2026-12-20","tasks":[],"today":"2026-12-29","kind":"goal","hsc":false}"#, PlanSaved.self); #expect(p.days.isEmpty && p.chosen.isEmpty && p.part == 0)
    }
    @Test func tooLittleTimeSaysWhatCanBeDone() throws {
        let s = try read(#"{"missing_minutes":300,"missing_hours":5,"drop_topics":{"topics":[{"topic_id":"t1","saves_minutes":100}],"saves_minutes":100,"enough":false},"add_minutes":{"weekdays":[{"weekday":1,"days":3,"minutes_per_day":40,"possible":true},{"weekday":2,"days":1,"minutes_per_day":900,"possible":false}],"every_day":20},"start_earlier":null}"#, PlanShort.self)
        #expect(s.drop == ["t1"] && !s.dropIsEnough && s.onDays == [.init(weekday: 1, minutes: 40)] && s.everyDay == 20 && s.earlier == nil)
        var i = PlanInputs(); i.hours = [1: 2, 2: 15.9]; i.add(minutes: 20, on: nil); #expect(i.hours[1] == 2.5 && i.hours[2] == 16 && i.hours[3] == 0.5)
        i.add(minutes: 40, on: 1); #expect(i.hours[1] == 3.25 && i.hours[3] == 0.5)
        i.topics = [.init(id: "a"), .init(id: "b")]; i.move("b", by: -1); i.move("b", by: -1); #expect(i.topics.map(\.id) == ["b", "a"])
    }
    @Test func aPlanIsMadeKeptMovedAndTakenBack() async throws {
        let m = made(), api = m.api(language: "en"); #expect(try await ask(api, API.planCards).rows.map(\.id) == ["pl1"])
        var i = PlanInputs(); i.courses = ["k1", "k2"]; let s = try await ask(api, API.planSyllabus(exam: nil, courses: i.courses)); #expect(s.topics.count == 5 && s.hours[5] == 0 && s.topics[0].accuracy == 0.55)
        i.topics = s.topics.map { .init(id: $0.id) }; i.topics[0].isOn = false; i.hours = s.hours; i.weeks = 2
        let v = try await api.preview(i, token: "t"); #expect(v.plan.tasks == 12 && v.plan.short == nil && !v.plan.days.contains { $0.blocks.contains { $0.topic == "t1" } })
        let p = try await api.save(i, labels: ["read": "Read"], token: "t"); #expect(p.tasks.count == 12 && p.kind == "length"); #expect(try await ask(api, API.planCards).rows.count == 2)
        let old = try await ask(api, API.planSaved("pl1")); #expect(old.missed == 2 && old.canCatchUp); #expect(try await api.catchUp("pl1", token: "t").missed == 0)
        try await api.plan("DELETE", "exam-plans/\(p.id)", token: "t"); #expect(try await ask(api, API.planCards).rows.count == 1)
        try await api.plan("POST", "exam-plans/\(p.id)/restore", token: "t"); #expect(try await ask(api, API.planSaved(p.id)).tasks.count == 12)
    }
    @Test func studyDaysAreCountedFromThePlansOwnWeek() {
        #expect(HscInputs.studyDays(14, perWeek: 6, start: "2026-12-01") == 12 && HscInputs.studyDays(7, perWeek: 5, start: "2026-12-06", cycle: "2026-12-01") == 5 && HscInputs.studyDays(2, perWeek: 5, start: "2026-12-06", cycle: "2026-12-01") == 0)
    }
    @Test func theHscPlanIsMadeAndChanged() async throws {
        let api = made().api(language: "en"), all = try await ask(api, API.hscChapters).subjects; #expect(all.map(\.subject) == ["physics", "chemistry", "biology"] && all[0].only { $0.name.contains("energy") }?.chapters.map(\.key) == ["h2"] && all[0].only { _ in false } == nil)
        var i = HscInputs(); i.toggle("h1"); i.toggle("h4"); i.toggle("h2"); i.toggle("h2"); i.days = 30
        let p = try await api.hsc(i, plan: nil, read: "Read", token: "t"); #expect(p.isHsc && p.chapters.map(\.key) == ["h1", "h4"] && p.bySubject.map(\.subject) == ["physics", "chemistry"])
        await #expect(throws: APIError.self) { try await api.hsc(i, plan: nil, read: "Read", token: "t") }
        let c = HscInputs(p, today: "2026-12-29"); #expect(c.chapters.map(\.key) == ["h1", "h4"] && c.days == 30 && c.start == nil)
        // A plan that has not begun: its first day is not sent again unless it was moved, or the free days would move.
        var later = HscInputs(p, today: "2026-12-20"); #expect(later.start == "2026-12-29" && later.body(read: "Read")["start_date"] == nil); later.start = "2027-01-01"; #expect(later.body(read: "Read")["start_date"] as? String == "2027-01-01")
        #expect(try await api.shareAgain(p.id, read: "Read", token: "t").chapters.count == 2)
    }
    @Test func aReadyPlanIsStartedPausedAndRead() async throws {
        let api = made().api(language: "en"); #expect(try await api.arrive(token: "t").offered.map(\.days) == [14]); #expect(try await api.start(offer: "o1", token: "t").state == .running)
        #expect(try await ask(api, API.readyPlans).mine.count == 1); #expect(try await api.press(.pause, on: "r1", token: "t").card.state == .paused); #expect(try await api.press(.resume, on: "r1", token: "t").list.count == 5)
        let p = try read(#"{"id":"r","exam_plan_id":"p","name":"N","batch":{"id":"b","title":"Batch"},"day":3,"days":20,"start_on":"2026-12-26","last_on":"2027-01-14","state":"running","paused_on":null,"done":4,"total":40,"today":2,"notice":{"kind":"missed","day":3,"by":2,"on":"2026-12-29","undo":true},"stuck":{"need":9,"left":5,"from":"x","busiest":null},"note":"Hi","now":"2026-12-29","before":0,"can_start_over":false,"end":"2027-01-14","list":[{"date":null,"day":null,"items":[{"task_id":"t","title":"T","note":null,"minutes":null,"time":"17:00","done":true,"kind":"hologram","open":false},{"title":"bad"}]}]}"#, ReadyPlanPage.self)
        #expect(p.card.batch == "Batch" && p.card.notice?.canUndo == true && p.card.stuck?.busiest == nil && p.list[0].items.count == 1 && p.list[0].date == nil)
    }
    @Test func aChaptersThingsAreCounted() throws { let h = try read(#"[{"id":"b","name":"Batch","books":["u1"],"sets":[{"id":"s","kind":"mcq","number":1,"title":null,"best":72.5,"to":"/x"},{"id":"s2","best":null}],"exams":[{"id":"e","title":"Final","questions":10}]}]"#, PlanRows<HscHeld>.self).rows; #expect(h[0].sets == 2 && h[0].best == 73 && h[0].exams == ["Final"] && h[0].books == ["u1"]) }
    @Test func aQuizIsOfferedFromThreeQuestions() async throws { let api = made().api(language: "en"); #expect(!Recall.offers(2, isOn: true) && Recall.offers(3, isOn: true) && !Recall.offers(9, isOn: false)); #expect(try await api.recallReady(course: "k1", token: "t") == 12) }
}
