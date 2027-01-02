import Foundation
import Testing
@testable import SpectreloCore

struct SyllabusTests {
    private func read(_ s: String) throws -> CourseSyllabus { try JSONDecoder().decode(CourseSyllabus.self, from: Data(s.utf8)) }

    @Test func whatIsSureIsTickedAndDoubtIsNot() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        let s = try #require(try await api.syllabus(of: "o2", token: "t")), units = try #require(s.reading?.units)
        #expect(s.readsAlone && s.needs == 1 && s.reading?.hasAI == false && s.reading?.found == 5 && s.reading?.hasDoubts == true)
        #expect(s.unread == .pages([3]) && s.reading?.skipped.first?.name == "Assessment")
        var d = SyllabusDraft()
        // "Bonding" is in the course, "Heat given and taken" is not certain.
        #expect(units[0].topics[1].isThere && d.ticked(units[0]) == .all && d.ticked(units[1]) == .some)
        #expect(SyllabusDraft.count(d.chosen(of: units)) == 3)
        d.names[units[0].key] = "  Atoms  "
        d.names[units[0].key(of: units[0].topics[0])] = ""
        #expect(d.chosen(of: units)[0] == .init(name: "Atoms", topics: ["Inside an atom", "Metals and salts"]))
        d.tick(units, true); #expect(SyllabusDraft.count(d.chosen(of: units)) == 4)
        d.tick([units[1]], false); #expect(d.ticked(units[1]) == .none && d.chosen(of: units).count == 1)
    }

    @Test func topicsGoInUnderTheirUnitAndOutAgain() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        var s = try await api.readSyllabus(of: "o2", token: "t"); #expect(s.needs == 0 && s.reading?.isFinished == true && s.reading?.units.count == 3 && !s.readsAlone)
        let chosen = SyllabusDraft().chosen(of: s.reading?.units ?? []), added = try await api.add(chosen, to: "o2", token: "t")
        #expect(added.units == 3 && added.topics == 5 && added.ids.count == 8)
        let every = try await api.chaptersAndUnits(of: "o2", token: "t"), groups = every.groups
        #expect(groups.count == 4 && groups[0].unit == nil && groups[1].chapters.count == 2 && every.studied.count == 6)
        // Everywhere else a unit is no chapter.
        #expect(try await api.chapters(of: "o2", token: "t").count == 6)
        let own = try await api.ownSubjects(token: "t"); #expect(own.first { $0.id == "o2" }?.chapters == 6)
        s = try #require(try await api.syllabus(of: "o2", token: "t")); #expect(s.reading?.units.allSatisfy { $0.topics.allSatisfy { $0.isThere || !$0.isSure } } == true)
        try await api.undo(topics: added.ids, in: "o2", token: "t"); #expect(try await api.chapters(of: "o2", token: "t").count == 1)
    }

    @Test func aChapterWithoutItsUnitStandsAlone() throws {
        let all = try JSONDecoder().decode([SubjectChapter].self, from: Data("""
        [{"id":"a","name":"A"},{"id":"b","name":"B","parent_topic_id":"gone"},{"id":"c","name":"C","parent_topic_id":"u"},{"id":"u","name":"U","is_unit":true,"study_rounds":0},{"id":"d","name":"D","study_rounds":2}]
        """.utf8))
        let g = all.groups
        #expect(g.map { $0.chapters.map(\.id) } == [["a", "b"], ["c"], ["d"]] && g[1].unit?.name == "U")
        let r = try #require(all.round); #expect(r.number == 1 && r.left == 3)
    }

    @Test func whyAFileCannotBeRead() throws {
        #expect(try read(#"{"source":{"id":"f","title":"S","status":"ready","failure_code":"password_protected"},"pages":4,"readable":0,"problems":[]}"#).unread == .locked)
        #expect(try read(#"{"source":{"id":"f","title":"S","status":"failed"},"pages":0,"readable":0}"#).unread == .failed)
        #expect(try read(#"{"source":{"id":"f","title":"S","status":"ready"},"pages":1,"readable":0,"problems":[{"page":1,"reason":"no_text"}]}"#).unread == .scan)
        #expect(try read(#"{"source":{"id":"f","title":"S","status":"ready"},"pages":1,"readable":0,"problems":[{"page":1,"reason":"garbled"}]}"#).unread == .garbled)
        let fine = try read(#"{"source":{"id":"f","title":"S","status":"ready"},"pages":1,"readable":1,"problems":[],"requests_left":4,"reading":null}"#)
        #expect(fine.unread == nil && fine.reading == nil && !fine.readsAlone && fine.today == 4)
    }

    @Test func aFileBecomesTheSyllabusOfItsCourse() async throws {
        #expect(FilePlace(course: "o7", isSyllabus: true).fields.map(\.0) == ["course_id", "syllabus"] && FilePlace().fields.isEmpty)
        let files = MadeUpFiles().api(), learning = MadeUpLearning(language: "en").api(language: "en")
        #expect(try await learning.syllabus(of: "o7", token: "t") == nil)
        let f = try await files.add(.init(field: "file", name: "file.pdf", type: "application/pdf", source: .data(Data("x".utf8))), title: "Mine", place: FilePlace(course: "o7", isSyllabus: true), token: "t") { _ in }
        #expect(try await learning.syllabus(of: "o7", token: "t")?.file.title == "Mine")
        try await files.trash(file: f.id, token: "t"); #expect(try await learning.syllabus(of: "o7", token: "t") == nil)
        try await files.restore(file: f.id, token: "t"); #expect(try await learning.syllabus(of: "o7", token: "t")?.file.id == f.id)
    }

    @Test func aUnitIsNothingToPlanOrPractise() throws {
        let w = try JSONDecoder().decode(PlanCourse.Whole.self, from: Data(#"{"topics":[{"id":"u","name":"U","is_unit":true},{"id":"a","name":"A","is_unit":false,"parent_topic_id":"u"},{"id":"b","name":"B"}]}"#.utf8))
        #expect(w.topics.map(\.id) == ["a", "b"])
    }

    @Test func classHoursAndDeadlinesStandInThePlan() async throws {
        let zone = try #require(TimeZone(identifier: "Asia/Dhaka")), made = MadeUpPlanner(language: "en", zone: zone), api = made.api(language: "en"), today = await made.today, end = PlanDate.adding(6, to: today)
        func ask<T>(_ a: PlanAsk<T>) async throws -> T { try a.read(try await api.plan(a, token: "t")) }
        let spaces = try await ask(API.planSpaces).rows, s = try #require(spaces.first), hours = s.items(try await ask(s.hours(from: today, to: end)))
        #expect(s.isOpen && hours.count == 2 && hours[0].isOff && hours[1].start == "14:00" && hours[1].home == "Physics, first year")
        let dues = SharedItem.Due.items(try await ask(API.planDues).rows, spaces: spaces, clock: DayClock(zone)); #expect(dues.first?.notice == "n1" && dues.first?.isCourse == false)
        let week = PlanWeek(shared: hours + dues); #expect(week.rows(on: PlanDate.adding(3, to: today)).count == 1 && !week.isOpen(on: PlanDate.adding(3, to: today)))
    }
}
