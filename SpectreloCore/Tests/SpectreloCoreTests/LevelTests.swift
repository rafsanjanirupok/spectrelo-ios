import Foundation
@testable import SpectreloCore
import Testing

/// Levels, fields of study, classes of every other week, and the lab part of a course.
@Suite struct LevelTests {
    private func read<T: Decodable>(_ t: T.Type, _ s: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(s.utf8)) }

    @Test func theServersOrderStandsFirstAndNothingIsLost() throws {
        let school = try read(Enrollment.self, #"{"study_type":"school","year":9,"levels":{"front":["school"],"behind":["hsc_planner"],"flow":"year"},"study_profile":{"assessment_types":["quiz","homework","new_kind"],"timetable_kinds":["period","coaching"],"default_kind":"period","clearance_chips":["class_test"]}}"#)
        let kinds = PlanExam.Kind.order(for: school)
        #expect(kinds.first == .quiz && kinds[1] == .homework && !kinds.contains(.thesis) && PlanExam.Kind.order(for: school, chosen: .thesis).contains(.thesis) && kinds.count == PlanExam.Kind.allCases.count - 1)
        let classes = WeeklyClass.Kind.order(for: school, chosen: .period)
        #expect(Array(classes.prefix(2)) == [.period, .coaching] && !classes.contains(.ward) && WeeklyClass.Kind.order(for: school, chosen: .ward).last == .ward && school.profile.firstClass == "period")
        let doctor = try read(Enrollment.self, #"{"study_type":"university","field":"medical","study_field":"medical","study_profile":{"timetable_kinds":["lecture","ward"],"terms":"block"}}"#)
        #expect(WeeklyClass.Kind.order(for: doctor, chosen: .lecture).contains(.ward) && doctor.words == .block)
        // An older server sends none of it.
        #expect(PlanExam.Kind.order(for: Enrollment?.none) == PlanExam.Kind.order(for: StudyType?.none) && WeeklyClass.Kind.order(for: nil, chosen: .other).count == WeeklyClass.Kind.allCases.count - 1)
    }
    @Test func everyOtherWeekCountsFromItsFirstDay() throws {
        var c = WeeklyClassDraft(weekday: 3, from: "2027-01-02") // a Saturday: the first class is on the 6th
        #expect(c.next(2, from: "2027-01-02") == ["2027-01-06", "2027-01-13"])
        c.every = 2; #expect(c.next(3, from: "2027-01-02") == ["2027-01-06", "2027-01-20", "2027-02-03"])
        #expect(c.next(2, from: "2027-01-07") == ["2027-01-20", "2027-02-03"] && c.next(1, from: "2027-01-20") == ["2027-01-20"])
        c.until = "2027-01-25"; #expect(c.next(3, from: "2027-01-02") == ["2027-01-06", "2027-01-20"])
    }
    @Test func aClassKeepsItsGroupAndAKindThisAppDoesNotKnow() throws {
        let c = try read(WeeklyClass.self, #"{"id":"1","title":"Anatomy","kind":"dissection","weekday":2,"start_time":"09:00","end_time":"11:00","valid_from":"2027-01-01","group_name":"B2","every_weeks":2}"#)
        #expect(c.kind == .other && c.type == "dissection" && c.group == "B2" && c.every == 2)
        var d = WeeklyClassDraft(c); #expect(d.body["kind"] as? String == "dissection" && d.body["group_name"] as? String == "B2" && d.body["every_weeks"] as? Int == 2)
        d.group = " "; d.kind = .ward; #expect(d.body["group_name"] is NSNull && d.body["kind"] as? String == "ward")
    }
    @Test func listsForOtherLevelsAreMarkedAndAnOlderServerMarksNone() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), lists = try await api.readyChapters(token: "t")
        #expect(lists.contains { $0.isFront } && lists.contains { !$0.isFront })
        #expect(try read(ChapterList.self, #"{"id":"1","course_name":"A","items":[]}"#).isFront)
    }
    @Test func theLabPartIsKeptByTheSubject() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), all = try await api.ownSubjects(token: "t"), one = try #require(all.first { !$0.hasLab })
        var d = SubjectDraft(one, scale: nil); #expect(d.body["has_lab"] == nil)
        d.hasLab = true; try await api.save(d, token: "t"); #expect(try await api.ownSubjects(token: "t").first { $0.id == one.id }?.hasLab == true)
        var x = HurdleDraft(course: one.id); x.kind = Hurdle.experiment; x.title = "Ohm's law"; try await api.save(hurdle: x, token: "t")
        #expect(try await api.hurdles(of: one.id, token: "t").filter(\.isExperiment).map(\.title) == ["Ohm's law"])
        #expect(LabLines.read(" a \n\n  b\n") == ["a", "b"])
    }

    @Test func placesOfOtherLevelsComeLastAndKnowTheirSpot() async throws {
        let all = try await MadeUpLearning(language: "en", free: true).api(language: "en").doors(token: "t")
        #expect(all.map(\.id) == ["chapter_lists", "question_sets", "hsc_planner", "free_bank"]); #expect(all.map(\.isFront) == [true, true, false, false])
        #expect(all.allSatisfy { SitePlace($0.to) != nil } && all[2].levels == [.hsc])
        let closed = try await MadeUpLearning(language: "en").api(language: "en").doors(token: "t"); #expect(!closed.contains { $0.id == "free_bank" })
        #expect(all[3].matches("Question BANK") && all[3].matches("hsc mcq")); #expect(!all[3].matches("hsc mcq zebra") && !all[3].matches(" "))
        let odd = try read(LevelDoor.self, #"{"id":"x","to":"/new","title":"T","levels":["school","later"]}"#); #expect(odd.isFront && odd.levels == [.school] && SitePlace(odd.to) == nil)
    }
    @Test func anAddressOpensItsVerySpot() {
        #expect(SitePlace("/practice/free-bank?bank=7&paper=phy1") == .freeBank(bank: "7", subject: "phy1")); #expect(SitePlace("/practice/free-bank") == .freeBank(bank: nil, subject: nil))
        #expect(SitePlace("/exam-bank?bank=3&paper=9") == .examBank(bank: "3", subject: "9")); #expect(SitePlace("/exam-bank/chapters/12") == .bankChapter("12")); #expect(SitePlace("/exam-bank/other/12") == nil)
        #expect(SitePlace("/study?lists=all") == .chapterLists(nil)); #expect(SitePlace("/study?lists=5") == .chapterLists("5")); #expect(SitePlace("/study") == nil)
        #expect(SitePlace("/plan/hsc") == .hscPlanner); #expect(SitePlace("/practice/first-questions") == .questionSets)
    }
    @Test func whatTheSearchFindsForAnotherLevelSaysSo() async throws {
        let hits = try await MadeUpAssistant().api().own(with: "vector", token: "x"), one = try #require(hits.first { $0.kind == .bankChapter })
        #expect(one.place == .bankChapter("b1") && one.others == [.hsc, .admission])
        let said = API(transport: { _ in (Data(#"{"data":{"question_sets":[{"id":"1","title":"A","kind":"practice_set"},{"id":"2","title":"B","kind":"starter_pack","levels":["hsc"],"front":true}],"bank_chapters":[{"id":"3","title":"C","to":"/later"}]}}"#.utf8), 200) })
        let few = try await said.own(with: "a", token: "x"); #expect(few.map(\.item) == ["2"] && few[0].others.isEmpty && few[0].place == .questionSets)
        let place = try #require(try await MadeUpAssistant(language: "en").api().askPlace("hsc plan", ai: false, token: "t").places.first); #expect(place.others == [.hsc])
    }
}
