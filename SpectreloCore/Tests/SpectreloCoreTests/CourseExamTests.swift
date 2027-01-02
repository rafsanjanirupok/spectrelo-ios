import Foundation
import Testing
@testable import SpectreloCore

@MainActor struct CourseExamTests {
    private let made = MadeUpCourses(language: "en")
    private var api: API { made.api(language: "en") }
    private func folder() -> URL { URL.temporaryDirectory.appending(path: "pages-" + UUID().uuidString) }
    private func sit(at f: URL? = nil) async throws -> (CourseSitting, CourseExam) {
        let api = api, all = try await api.courseExams(of: "c1", token: "t"), e = try #require(all.first), p = try await api.sit(e, token: "t")
        let pages = AnswerPages(p.photos, server: .init(at: API.sittingPath(e, p.id)) { (api, "t") }, folder: f ?? folder(), pace: .milliseconds(40))
        return (CourseSitting(p, server: .init(e, p.id) { (api, "t") }, pages: pages, pace: .init(again: .milliseconds(40), typing: .milliseconds(20), lastPages: .milliseconds(600), byHand: .seconds(2), serverHandsIn: .milliseconds(200))), e)
    }

    @Test func theListSaysWhatEachExamIs() async throws {
        let all = try await api.courseExams(of: "c1", token: "t")
        #expect(all.map(\.status) == [.open, .closed, .scheduled]); #expect(all[0].hasWritten && all[0].photoMinutes == 10 && all[0].left == 2 && all[0].marks == 9)
        #expect(all[1].best?.score == 5.5 && all[1].sittings.first?.isMarked == true && all[1].hasBoard); #expect(all[2].opensAt != nil)
        #expect(try await api.courseBoard(of: all[1], token: "t").rows.map(\.name) == ["Mitu", "You", nil])
    }
    @Test func aMarkedPaperShowsMarksAndAnswers() async throws {
        let e = try await api.courseExam("x2", of: "c1", token: "t"), p = try await api.coursePaper("s0", of: e, token: "t")
        #expect(!p.isRunning && p.isKeyOut && p.questions.map(\.kind) == [.one, .trueFalse, .written]); #expect(p.questions[0].right == ["b"] && p.questions[0].picture?.id == "graph" && p.questions[2].model != nil)
        #expect(p.given["q4"]?.score == 4.5 && p.comments["q4"] != nil && p.answers["q1"]?.selected == ["b"])
    }
    /// PHP writes an empty map as a list.
    @Test func emptyListsWhereMapsAreExpected() throws {
        let p = try JSONDecoder().decode(CoursePaper.self, from: Data(#"{"id":"a","number":1,"status":"running","score":null,"max_marks":3,"answers":[],"comments":[],"photos":[],"questions":[]}"#.utf8))
        #expect(p.isRunning && p.answers.isEmpty && p.photos.isEmpty && p.score == nil)
    }
    @Test func theAnswersAreHiddenWhileItRuns() async throws { let (s, _) = try await sit(); #expect(s.paper.questions.allSatisfy { $0.right.isEmpty && $0.model == nil && $0.why == nil }) }

    @Test func everyKindOfAnswerIsSavedAndHandedIn() async throws {
        let (s, e) = try await sit(), q = s.paper.questions
        s.choose("a", in: q[0]); s.choose("b", in: q[0]); s.choose("a", in: q[2]); s.choose("d", in: q[2]); s.choose("a", in: q[2]); s.write("It goes up", in: q[3]); s.write("It goes up and down", in: q[3])
        #expect(s.answered == 3); #expect(await s.flush())
        let there = try await api.coursePaper(s.paper.id, of: e, token: "t")
        #expect(there.answers["q1"]?.selected == ["b"] && there.answers["q3"]?.selected == ["d"] && there.answers["q4"]?.text == "It goes up and down")
        #expect(await s.handIn() == .done); #expect(!s.isRunning && s.paper.isProvisional)
    }
    @Test func theTimeOfEachQuestionGoesAlong() async throws {
        let (s, e) = try await sit(), q = s.paper.questions, t = ContinuousClock.now
        s.look(at: "q1", now: t - .seconds(90)); s.look(at: "q4", now: t - .seconds(60)); s.look(at: "q2", now: t - .seconds(20)); s.look(at: nil, now: t - .seconds(5)) // q4 is written: no time
        s.choose("a", in: q[0]); #expect(await s.flush()); #expect(try await api.coursePaper(s.paper.id, of: e, token: "t").times == ["q1": 30, "q2": 15])
        s.look(at: "q3", now: t - .seconds(3)); s.look(at: nil, now: t); #expect(await s.handIn() == .done); #expect(s.paper.times == ["q1": 30, "q2": 15, "q3": 3])
    }
    @Test func pagesArriveInOrderAndCountAsAnAnswer() async throws {
        let (s, e) = try await sit(), q = s.paper.questions[3]
        #expect(s.pages.add([Data("one".utf8), Data("two".utf8)], to: q.id) == 0); #expect(s.isAnswered(q)); #expect(await s.pages.settle(.seconds(5)))
        let two = s.pages.all[1].id; s.pages.move(two, by: -1); #expect(await s.pages.settle(.seconds(5)))
        var there = try await api.coursePaper(s.paper.id, of: e, token: "t").photos[q.id] ?? []; #expect(there.first?.clientID == two && there.count == 2)
        #expect(try await api.bytes(of: there[0], token: "t") == Data("two".utf8))
        await s.pages.remove(two); there = try await api.coursePaper(s.paper.id, of: e, token: "t").photos[q.id] ?? []; #expect(there.count == 1 && s.pages.all.count == 1)
    }
    @Test func noMoreThanEightPagesForAnAnswer() async throws { let (s, _) = try await sit(); #expect(s.pages.add(Array(repeating: Data("p".utf8), count: 10), to: "q4") == 2); #expect(s.pages.room(in: "q4") == 0); s.pages.stop() }

    /// The phone closes the app while its camera is open: the page is still there afterwards, and goes out once.
    @Test func anUnsentPageOutlivesTheApp() async throws {
        let f = folder(), away = AnswerPages.Server(add: { _, _, _ in throw APIError.offline }, remove: { _ in }, order: { _, _ in }, look: { [:] })
        let first = AnswerPages([:], server: away, folder: f, pace: .seconds(60)); first.add([Data("mine".utf8)], to: "q4"); try await Task.sleep(for: .milliseconds(60))
        #expect(first.missing.count == 1 && first.all[0].state == .again)
        let got = Got(), second = AnswerPages([:], server: .init(add: { d, c, q in await got.take(c); return try JSONDecoder().decode(AnswerPage.self, from: Data(#"{"id":"1","client_id":"\#(c)","width":1,"height":1,"removed":false,"url":"/u"}"#.utf8)) }, remove: { _ in }, order: { _, _ in }, look: { [:] }), folder: f, pace: .milliseconds(20))
        #expect(second.all.map(\.question) == ["q4"]); #expect(await second.settle(.seconds(3))); #expect(await got.all == [first.all[0].id])
        #expect(AnswerPages([:], server: away, folder: f).all.isEmpty)
    }
    @Test func aRefusedPageStaysAndSaysWhy() async throws {
        let no = AnswerPages.Server(add: { _, _, _ in throw APIError.refused(status: 422, try? JSONDecoder().decode(Problem.self, from: Data(#"{"code":"unsupported_image","title":"This photo could not be read"}"#.utf8))) }, remove: { _ in }, order: { _, _ in }, look: { [:] })
        let p = AnswerPages([:], server: no, folder: folder(), pace: .milliseconds(20)); p.add([Data("x".utf8)], to: "q"); #expect(await p.settle(.seconds(2)))
        #expect(p.missing.count == 1 && p.all[0].state == .refused("This photo could not be read")); await p.remove(p.all[0].id); #expect(p.all.isEmpty)
    }

    /// First the writing ends, then the photos, then the server hands in.
    @Test func theTimeEndsInTwoSteps() async throws {
        await made.hurry(writing: 1, photos: 1.5); let (s, _) = try await sit(), q = s.paper.questions
        s.choose("b", in: q[0]); try await Task.sleep(for: .milliseconds(1300))
        #expect(s.isPhotosOnly && s.isRunning); s.choose("a", in: q[0]); #expect(s.answers["q1"]?.selected == ["b"], "nothing can be chosen any more")
        s.pages.add([Data("late".utf8)], to: "q4"); try await Task.sleep(for: .seconds(2.6))
        #expect(!s.isRunning && s.notice == .timeOver && s.paper.isAuto && s.paper.photos["q4"]?.count == 1 && s.paper.answers["q1"]?.selected == ["b"] && s.lost == 0)
    }
    @Test func handingInWithAPageMissingAsksFirst() async throws {
        let api = api, e = try await api.courseExam("x1", of: "c1", token: "t"), p = try await api.sit(e, token: "t")
        let pages = AnswerPages([:], server: .init(add: { _, _, _ in throw APIError.offline }, remove: { _ in }, order: { _, _ in }, look: { [:] }), folder: folder(), pace: .milliseconds(30))
        let s = CourseSitting(p, server: .init(e, p.id) { (api, "t") }, pages: pages, pace: .init(again: .milliseconds(30), typing: .milliseconds(10), lastPages: .milliseconds(200), byHand: .milliseconds(200), serverHandsIn: .milliseconds(100)))
        pages.add([Data("x".utf8)], to: "q4"); #expect(await s.handIn() == .missing); #expect(s.isRunning)
        #expect(await s.handIn(withoutPages: true) == .done); #expect(s.lost == 1)
    }
}
private actor Got { var all: [String] = []; func take(_ s: String) { all.append(s) } }
