import Foundation
@testable import SpectreloCore
import Testing

@Suite struct SemesterTests {
    let server = MadeUpLearning(language: "en")
    var api: API { server.api(language: "en") }

    private func book(_ json: String) throws -> GradeBook { try JSONDecoder().decode(GradeBook.self, from: Data(json.utf8)) }

    @Test func whatTheTargetAsksGoesByExactPointsAndNeverTooFew() throws {
        let b = try book(#"{"scale":4,"gpa":3.6,"credits":21,"points":75.6,"target":{"gpa":3.75,"degree_credits":168},"terms":[{"id":"a","name":"S1","gpa":3.6,"credits":21,"finished":true}],"courses":[]}"#)
        #expect(b.aim(over: 21) == .average(3.9) && b.left == 147 && b.aim(over: 147) == .average(3.78) && b.ahead == 21 && b.aim(over: 0) == nil)
        let far = try book(#"{"scale":4,"gpa":2,"credits":100,"points":200,"target":{"gpa":3.9,"degree_credits":120},"terms":[],"courses":[]}"#); #expect(far.aim(over: 20) == .out(best: 2.33) && far.ahead == nil)
        let there = try book(#"{"scale":4,"gpa":4,"credits":100,"points":400,"target":{"gpa":2,"degree_credits":100},"terms":[],"courses":[]}"#); #expect(there.aim(over: 10) == .reached && there.left == 0)
        #expect(try book(#"{"scale":4,"gpa":3,"credits":30,"points":90,"terms":[],"courses":[]}"#).aim(over: 10) == nil)
    }
    @Test func theNextCreditsAreThoseBeingTakenNow() throws {
        let b = try book(#"{"scale":4,"gpa":3,"credits":3,"points":9,"target":{"gpa":3.5,"degree_credits":8},"terms":[],"courses":[{"id":"1","name":"A","credits":3,"final_grade":3},{"id":"2","name":"B","credits":4,"has_lab":true,"lab_credits":1.5},{"id":"3","name":"C","credits":3,"gpa_excluded":true}]}"#)
        #expect(b.ahead == 5 && b.left == 5) // 5.5 are being taken, and only 5 are left
    }
    @Test func anOlderServerStillGivesAGradeBook() throws {
        let b = try book(#"{"scale":5,"gpa":4.2,"credits":10,"terms":[{"id":null,"name":null,"gpa":4.2,"credits":10}],"courses":[{"id":"1","name":"A","credits":3,"final_grade":3,"term":null}]}"#)
        #expect(b.points == 42 && b.archived.isEmpty && b.target == nil && b.letters.isEmpty && b.bySubject == nil && b.keptOut == 0 && b.terms[0].id == "none" && !b.courses[0].hasLab)
    }
    @Test func aLetterStandsForItsPoints() async throws {
        let b = try await api.setLetters([.init(letter: "A+", points: 5), .init(letter: "B", points: 3.5)], scale: 5, token: "t")
        #expect(b.letters.count == 2 && b.read(grade: " a+ ") == .number(5) && b.read(grade: "৪.৫") == .number(4.5) && b.read(grade: "5.1") == .wrong && b.read(grade: "Z") == .wrong && b.read(grade: "") == .none)
    }
    @Test func theNextNameCountsOn() {
        #expect(StudyTerm.next(after: "Semester 1") == "Semester 2" && StudyTerm.next(after: "Year 9 B") == "Year 10 B" && StudyTerm.next(after: "সেমিস্টার ৯") == "সেমিস্টার ১০" && StudyTerm.next(after: "Spring") == "" && StudyTerm.next(after: nil) == "")
    }
    @Test func finishingASemesterPutsItAwayAndReopeningBringsItBack() async throws {
        let terms = try await api.terms(token: "t"), now = try #require(terms.current), b = try await api.gradeBook(token: "t")
        let own = try await api.ownSubjects(token: "t")
        #expect(now.id == "s1" && terms.count == 2 && terms.past(using: own).map(\.id) == ["s0"])
        var f = TermFinish(now, b); #expect(!f.byTotal && f.courses.count == 3 && f.result?.gpa == 4.29 && f.result?.credits == 7 && !f.isWrong)
        var t = TermFinish.Typed(); t.credits = "3"; t.grade = "9"; f.typed["o3"] = t; #expect(f.isWrong)
        f.typed["o3"]?.grade = "5"; #expect(!f.isWrong && f.result?.credits == 10 && f.result?.gpa == 4.5)
        var out = TermFinish.Typed(); out.isOut = true; f.typed["o2"] = out; #expect(f.result?.credits == 7)
        try await api.finish(f, token: "t")
        let after = try await api.gradeBook(token: "t"); #expect(after.courses.isEmpty && after.archived.count == 5 && after.credits == 13 && after.archived.first { $0.id == "o2" }?.isOut == true && after.terms.first?.isFinished == true)
        #expect(try await api.ownSubjects(token: "t").isEmpty); #expect(try await api.terms(token: "t").current == nil)
        try await api.reopen(term: "s1", token: "t"); #expect(try await api.ownSubjects(token: "t").count == 3); #expect(try await api.terms(token: "t").current?.id == "s1")
    }
    @Test func theTotalOfASemesterNeedsBothItsNumbers() async throws {
        let now = try #require(try await api.terms(token: "t").current); var f = TermFinish(now, try await api.gradeBook(token: "t"))
        f.byTotal = true; #expect(!f.isWrong); f.gpa = "4"; #expect(f.isHalf && f.isWrong); f.credits = "20"; #expect(!f.isWrong); f.gpa = "5.5"; #expect(f.isWrong)
        f.gpa = "4"; try await api.finish(f, token: "t"); let b = try await api.gradeBook(token: "t"); #expect(b.credits == 26 && b.points == 107)
    }
    @Test func startsAnotherAndAddsOneFromBefore() async throws {
        var d = TermDraft(.start); #expect(!d.canSave); d.name = "Semester 3"; d.starts = "2027-03-01"; d.ends = "2027-02-01"; #expect(!d.canSave); d.ends = nil; #expect(d.canSave)
        let new = try await api.save(d, token: "t"); #expect(new.isCurrent && new.starts == "2027-03-01")
        // The one before it still holds subjects in use, so it stays open.
        let terms = try await api.terms(token: "t"), mine = try await api.ownSubjects(token: "t"); #expect(terms.open(using: mine).map(\.id) == [new.id, "s1"])
        try await api.makeCurrent(term: "s1", token: "t"); let now = try await api.terms(token: "t"); #expect(now.current?.id == "s1" && now.past(using: mine).map(\.id).contains(new.id))
        var old = TermDraft(.past(scale: 5, needsCredits: true), name: "Semester 0"); #expect(!old.canSave); old.gpa = "4"; old.credits = "0"; #expect(!old.canSave); old.credits = "10"; #expect(old.canSave)
        #expect(try await api.save(old, token: "t").isFinished); #expect(try await api.gradeBook(token: "t").credits == 23)
    }
    @Test func theOneQuestionEndsWithEitherAnswer() async throws {
        await server.leaveOut(2); let b = try await api.gradeBook(token: "t"); #expect(b.keptOut == 2 && b.credits == 7)
        let yes = try await api.count(archived: true, token: "t"); #expect(yes.keptOut == 0 && yes.credits == 13)
        await server.leaveOut(2); let no = try await api.count(archived: false, token: "t"); #expect(no.keptOut == 0 && no.credits == 7)
    }
    @Test func savesATargetAndTakesItAway() async throws {
        #expect(try await api.setTarget(4.6, degree: nil, scale: 5, token: "t").target == 4.6); #expect(try await api.setTarget(nil, degree: nil, scale: 5, token: "t").target == nil)
        await #expect(throws: APIError.self) { try await api.setTarget(3, degree: nil, scale: 4, token: "t") }
    }
    @Test func schoolGoesByClassAndKnowsNoCredits() async throws {
        let school = MadeUpLearning(language: "en", flow: "year").api(language: "en"), b = try await school.gradeBook(token: "t"), e = try #require(try await school.enrollment(token: "t"))
        #expect(e.words == .year && e.offersTerms && e.nextYear == 10 && b.credits == 0 && b.target == nil); let s = try #require(b.bySubject); #expect(s.gpa == 4.25 && s.subjects == 2 && s.years.map(\.name) == ["Class 8"] && s.years[0].gpa == 4.5)
        var f = TermFinish(try #require(try await school.terms(token: "t").current), b); #expect(f.result?.count == 2 && f.result?.gpa == 4.25); f.byTotal = true; f.gpa = "4.5"; #expect(!f.isHalf && !f.isWrong)
        #expect(try await school.moveUp(to: 10, token: "t").year == 10)
    }
    @Test func finishedSscIsCollegeBeforeItsFirstYear() {
        var e = Enrollment(); #expect(e.choice == nil && e.words == .semester); e.choice = .finished; #expect(e.type == .college && e.year == 0 && e.body["year"] as? Int == 0 && !e.offersTerms && e.nextYear == nil)
        e.choice = .type(.college); #expect(e.year == nil && e.choice == .type(.college)); e.year = 1; #expect(e.nextYear == 2); e.choice = .type(.university); #expect(e.year == nil && e.offersTerms)
        #expect(e.body["field"] == nil); e.pick(.law); #expect(e.body["field"] as? String == "law"); #expect(Enrollment.Choice.all.count == 8)
    }
    @Test func levelsPutDoorsBehindAndAnOlderServerPutsNone() throws {
        let e = try JSONDecoder().decode(Enrollment.self, from: Data(#"{"study_type":"admission","levels":{"front":["admission"],"behind":["hsc_planner","something new"],"flow":"plain"}}"#.utf8))
        #expect(e.words == .plain && !e.isInFront("hsc_planner") && e.isInFront("free_bank")); #expect(Enrollment().isInFront("hsc_planner"))
        let doctor = try JSONDecoder().decode(Enrollment.self, from: Data(#"{"study_type":"university","study_field":"medical","levels":{"front":null,"behind":[],"flow":"semester"},"study_profile":{"terms":"block"}}"#.utf8)); #expect(doctor.words == .block && doctor.field == nil && doctor.knownField == .medical)
    }
    @Test func aMonthIsWholeWeeksFromTheStudentsFirstDay() {
        let jan = MonthGrid.days(of: "2027-01", weekStart: 6); #expect(jan.first == "2026-12-26" && jan.last == "2027-02-05" && jan.count == 42)
        #expect(MonthGrid.days(of: "2027-02", weekStart: 1).count == 28); #expect(MonthGrid.adding(-1, to: "2027-01") == "2026-12" && MonthGrid.adding(1, to: "2026-12") == "2027-01")
    }
    @Test func aDayKeepsOnlyTheSubjectsAskedFor() async throws {
        let planner = MadeUpPlanner(language: "en", zone: .gmt).api(language: "en"), ask = API.studiedDays(from: "2026-12-01", to: "2026-12-31"), days = try ask.read(try await planner.plan(ask, token: "t")).rows
        let d = try #require(days.first { $0.parts.count == 2 }), one = try #require(d.only { $0 == d.parts[0].id }); #expect(one.minutes == d.parts[0].minutes && one.minutes < d.minutes && d.only { _ in false } == nil && days.allSatisfy { $0.depth > 0 })
    }
    @Test func withoutInternetAFinishedSemesterStepsBackToo() async throws {
        let t = PocketTests(), server = PocketTests.Server(), (p, api) = try await t.ready(server)
        await server.fill(#"""
        [{"type":"terms","id":"old","op":"upsert","version":1,"data":{"id":"old","name":"S1","current_at":"2026-01-01T00:00:00Z","archived_at":"2026-12-01T00:00:00Z"}},
         {"type":"terms","id":"now","op":"upsert","version":1,"data":{"id":"now","name":"S2","current_at":"2026-12-02T00:00:00Z"}},
         {"type":"terms","id":"left","op":"upsert","version":1,"data":{"id":"left","name":"S3","current_at":"2026-12-03T00:00:00Z"}},
         {"type":"courses","id":"gone","op":"upsert","version":1,"data":{"id":"gone","name":"Old","term_id":"left","archived_at":"2026-12-10T00:00:00Z"}},
         {"type":"tasks","id":"k1","op":"upsert","version":1,"data":{"id":"k1","title":"Ahead","course_id":"gone","due_date":"2026-12-30"}},
         {"type":"tasks","id":"k2","op":"upsert","version":1,"data":{"id":"k2","title":"Late","course_id":"gone","due_date":"2026-12-12"}},
         {"type":"tasks","id":"k3","op":"upsert","version":1,"data":{"id":"k3","title":"Mine","course_id":"c1","due_date":"2026-12-30"}},
         {"type":"assessments","id":"e1","op":"upsert","version":1,"data":{"id":"e1","name":"Test","course_id":"gone","date":"2026-12-31","type":"exam"}}]
        """#); try await p.refresh(api, token: "t", force: true); await server.set(down: true)
        let terms = try await api.terms(token: "t"); #expect(terms.current?.id == "now" && terms.map(\.id) == ["now", "left", "old"])
        let week = API.planTasks(from: "2026-12-10", to: "2026-12-31"), tasks = try week.read(try await api.plan(week, token: "t")).rows; #expect(Set(tasks.map(\.id)) == ["k2", "k3"]) // the past day keeps what was not done
        let late = API.stepLate(before: "2026-12-30"); #expect(try late.read(try await api.plan(late, token: "t")).rows.isEmpty)
        let exams = API.planExams(from: "2026-12-30"); #expect(try exams.read(try await api.plan(exams, token: "t")).rows.isEmpty)
    }
}
