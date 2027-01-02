import Foundation
import Testing
@testable import SpectreloCore

struct BatchTests {
    private let api = MadeUpCourses(language: "en").api(language: "en")
    @Test func theListKnowsWhatBeginsLater() async throws { let l = try await api.learning(token: "t").batches; #expect(l.mine.map(\.state) == [.running, .later] && !l.isEmpty && l.waiting.first?.enrolls != nil) }
    /// My learning: where one stopped, what comes next, and how far everything is, in one answer.
    @Test func myLearning() async throws {
        let l = try await api.learning(token: "t")
        #expect(l.goOn?.id == "c1" && l.goOn?.next?.id == "l2" && l.goOn?.next?.resumeAt == 9 && l.live?.course == "c1" && l.live?.starts != nil)
        #expect(l.exams.map(\.isOpen) == [true, false] && l.courses.map(\.done) == [1, 0] && l.books.map(\.percent) == [43, nil] && !l.isEmpty)
        // What is not known, or nobody has, is left out; one bad row does not take the page away.
        let bare = try JSONDecoder().decode(Learning.self, from: Data(#"{"courses":[{"id":"c","name":"C","lessons":2,"done":2,"next":null},{"name":"no id"}],"continue":null,"next_live":null,"exams":[],"books":[],"batches":[]}"#.utf8))
        #expect(bare.courses.count == 1 && bare.courses[0].isDone && bare.goOn == nil && bare.live == nil && !bare.isEmpty && Learning().isEmpty)
    }
    @Test func theHomeSaysWhatIsInside() async throws {
        let b = try await api.batch("b1", token: "t")
        #expect(b.stage == .running && b.books?.count == 12 && b.banks.map(\.id) == ["bank1"] && b.home?.id == "c1" && b.home?.live != nil && b.home?.recordings.count == 1 && b.paidUntil != nil)
        let inside = try #require(b.inside); #expect(inside.map(\.id) == ["ebooks", "exams", "questions", "courses", "a kind from next year"])
        #expect(inside[0].books.count == inside[0].count && inside[0].open == inside[0].count - 1 && inside[1].things.map(\.isOpen) == [true, false] && inside[2].things[0].questions == 120 && inside[3].things[0].done == 2 && inside[4].things[0].title.isEmpty == false)
        let later = try await api.batch("b2", token: "t"); #expect(later.home == nil && later.books == nil && later.banks.isEmpty)
    }
    /// What is off or empty is not offered: its page would not be there.
    @Test func onlyWhatIsSwitchedOn() async throws {
        let b = try await api.batch("b1", token: "t"); #expect(b.hasChat && b.hasMentorTalk && b.home?.hasQuestions == true && b.home?.hasFiles == true && b.home?.hasNotices == true)
        let off = try JSONDecoder().decode(Batch.self, from: Data(#"{"id":"b","title":"T","chat":false,"messages":false,"home":{"id":"c","name":"C","has":{"live":false,"questions":false,"files":true,"notices":false}}}"#.utf8))
        #expect(!off.hasChat && !off.hasMentorTalk && off.home?.hasQuestions == false && off.home?.hasFiles == true && off.home?.hasNotices == false)
    }
    /// A server from before there could be two banks says `exam_bank` only.
    @Test func oneBankAlone() throws {
        let b = try JSONDecoder().decode(Batch.self, from: Data(#"{"id":"b","title":"T","stage":null,"exam_bank":{"id":"k","counts":{"mcq":1,"cq":2}},"month":{"state":"grace","can_pay":true,"due_at":"2026-12-01T00:00:00Z","pauses_at":"2026-12-04T00:00:00Z","released_at":null}}"#.utf8))
        #expect(b.banks.map(\.id) == ["k"] && b.month?.state == .grace && b.month?.canPay == true && b.stage == nil)
    }
    @Test func whatIsSaidStandsAtTheEnd() async throws {
        var t = try await api.talk(.all, of: "b1", token: "t"); #expect(t.messages.count == 4 && t.messages[3].body == nil && t.messages[0].isMentor && t.mayPost)
        try await api.say("Thank you", in: .all, of: "b1", token: "t"); t = try await api.talk(.all, of: "b1", token: "t")
        let mine = try #require(t.messages.last); #expect(mine.isMine && mine.body == "Thank you" && mine.mayRemove)
        try await api.removeMessage(mine.id, of: "b1", token: "t"); #expect(try await api.talk(.all, of: "b1", token: "t").messages.last?.body == nil)
        #expect(try await api.talk(.mentor, of: "b1", token: "t").messages.isEmpty, "the talk with the mentor is another one")
    }
}
