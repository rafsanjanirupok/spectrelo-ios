import Foundation
import Testing
@testable import SpectreloCore

@Suite struct SubjectIdeasTests {
    @Test func chaptersBringTheirSubjectAlong() {
        var c = IdeaChoice([.init(name: "A", chapters: ["a1", "a2"]), .init(name: "B", own: "b", chapters: ["b1"])])
        #expect(c.count == 4 && c.body.count == 2)
        c.turn(0); #expect(c.count == 1 && !c.has(0, chapter: 0))
        c.turn(0, chapter: 1); #expect(c.has(0) && c.count == 3)
        #expect(c.body[0]["topics"] as? [String] == ["a2"]); #expect(c.body[1]["existing_course_id"] as? String == "b")
        c.all(false); #expect(c.count == 0 && c.body.isEmpty)
    }
    @Test func readsIdeasAndAddsThem() async throws {
        let ideas = try await MadeUpAssistant(language: "en").api().subjectIdeas(token: "t")
        #expect(ideas.ideas.count == 2 && ideas.ideas[0].sureness == .high && ideas.ideas[1].own == "o1")
        let api = MadeUpLearning(language: "en").api(language: "en"), before = try await api.ownSubjects(token: "t").count
        try await api.add(IdeaChoice(ideas.ideas), token: "t")
        let after = try await api.ownSubjects(token: "t"); #expect(after.count == before + 1)
    }
    @Test func questionsStayWithTheirDoubt() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"); try await api.link(questions: ["q1", "q2"], to: "d1", token: "t")
        let d = try #require(try await api.allDoubts(token: "t").first { $0.id == "d1" }); #expect(d.questions == ["q1", "q2"])
    }
}
@Suite struct NoteFormTests {
    @Test func lecturesAndHowFarOneIs() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), l = try #require(try await api.lectures(of: "o1", token: "x").first)
        #expect(l.covered == .inClass && l.files.map(\.id) == ["own1"] && l.questions == 3 && l.chapter?.id == "t1")
        var d = LectureDraft(course: "o1", date: "2026-12-31"); #expect(!d.isReady); d.title = " Echo "; d.chapter = "t1"; #expect(d.isReady && d.body["title"] as? String == "Echo" && d.body["instructor"] is NSNull)
        try await api.save(lecture: d, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").count == 2)
        let new = try #require(try await api.lectures(of: "o1", token: "x").first { $0.title == "Echo" }); #expect(new.covered == nil && new.files.isEmpty)
        try await api.cover(lecture: new.id, .revised, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").first { $0.id == new.id }?.covered == .revised)
        try await api.cover(lecture: new.id, nil, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").first { $0.id == new.id }?.covered == nil)
        try await api.put(new.id, in: .lectures, away: true, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").count == 1); #expect(try await api.away(in: .lectures, course: "o1", token: "x").map(\.name) == ["Echo"])
        try await api.delete(l.id, in: .lectures, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").isEmpty); try await api.restore(l.id, in: .lectures, token: "x"); #expect(try await api.lectures(of: "o1", token: "x").count == 1)
        try await api.cover(chapter: "t1", .alone, token: "x"); #expect(try await api.chapters(of: "o1", token: "x").first { $0.id == "t1" }?.covered == .alone)
    }
    @Test func learningGoalsWithTheirQuestions() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), a = try #require(try await api.aims(of: "o1", token: "x").first)
        #expect(a.questions == ["oq1", "oq2"] && a.lecture?.name == "What a wave is" && a.file == nil)
        var d = AimDraft(a, course: "o1"); d.pick("oq1"); d.pick("oq3"); #expect(d.questions == ["oq2", "oq3"]); try await api.save(aim: d, token: "x"); #expect(try await api.aims(of: "o1", token: "x").first?.questions == ["oq2", "oq3"])
        var full = AimDraft(course: "o1"); (0..<120).forEach { full.pick("q\($0)") }; #expect(full.questions.count == 100 && !full.isReady)
    }
    @Test func readsTheSigns() {
        #expect(NoteForm.lines("# One\n\n- two\n3. three\n> four\nfive **six**") == [.heading("One", level: 1), .bullet("two"), .numbered("3", "three"), .quote("four"), .words("five **six**")])
        #expect(NoteForm.plain("## A **b**") == "A b")
    }
    @Test func writesAndTakesAway() {
        let b = NoteForm.bold.turned("one two", 4..<7); #expect(b.text == "one **two**" && b.chosen == 6..<9)
        let back = NoteForm.bold.turned(b.text, b.chosen); #expect(back.text == "one two" && back.chosen == 4..<7)
        let l = NoteForm.list.turned("one\ntwo", 0..<7); #expect(l.text == "- one\n- two" && l.chosen == 0..<11)
        #expect(NoteForm.list.turned(l.text, l.chosen).text == "one\ntwo")
        let h = NoteForm.heading.turned("one\ntwo", 5..<5); #expect(h.text == "one\n## two" && h.chosen == 10..<10)
        #expect(NoteForm.list.turned("", 0..<0).text == "- "); #expect(NoteForm.bold.turned("", 3..<9).text == "****")
    }
}
