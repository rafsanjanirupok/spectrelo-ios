import CoreText
import Foundation
@testable import SpectreloCore
import Testing

@MainActor struct ExamTests {
    private final class Time: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    /// A server that can be switched off, or made to say no.
    private final class Line: @unchecked Sendable { var isDown = false, refuses: Int?, asked: [String] = [], bodies: [String] = [] }
    private func world(_ time: Time = Time()) -> (MadeUpExams, API, Line) {
        let made = MadeUpExams(bangla: false, now: { time.now }), line = Line(), through = made.transport
        var api = made.api(language: "en")
        api.transport = { r in
            line.asked.append("\(r.httpMethod!) \(r.url!.path().dropFirst(8))"); line.bodies.append(r.httpBody.map { String(decoding: $0, as: UTF8.self) } ?? "")
            if line.isDown { throw APIError.offline }
            if let s = line.refuses { return (Data("{}".utf8), s) }
            return try await through(r)
        }
        return (made, api, line)
    }
    private func start(_ api: API, _ chapter: String = "c1") async throws -> Exam {
        guard case .new(let e) = try await api.startExam(chapter: chapter, token: "t") else { throw APIError.unreadable(status: 0) }
        return e
    }
    private func sitting(_ e: Exam, _ api: API) -> ExamSitting { ExamSitting(e, server: .init(api: { (api, "t") }, home: .chapters), pace: .milliseconds(20), patience: .milliseconds(60)) }
    private func until(_ ok: () -> Bool) async { for _ in 0..<300 where !ok() { try? await Task.sleep(for: .milliseconds(10)) } }

    @Test func theRealServersAnswerIsRead() throws {
        let e = try JSONDecoder().decode(Wrapped<Exam>.self, from: Data(#"""
        {"data":{"id":"a","status":"running","chapter":{"id":"c","subject":"higher_math","paper":2,"number":11,"title":"সম্ভাবনা","credit":null},"question_count":1,"started_at":"2026-12-29T08:00:00.000000Z","deadline_at":"2026-12-29T08:02:00.000000Z","retry":null,"paused_at":null,"server_now":"2026-12-29T08:00:30.500000Z","answers":[],
        "questions":[{"id":"q","stem":"$x$","options":["1","2","3","4","5"],"source_tag":"T","bookmarked":false,"pictures":{"stem":null,"options":[null,{"id":"p","url":"/api/v1/x?signature=1","width":10,"height":5,"alt":null,"updated_at":"2026-12-29T08:00:00.000000Z"},null,null,null]}}]}}
        """#.utf8)).data
        #expect(e.isRunning && e.chapter.subject == .maths && e.answers.isEmpty && e.questions[0].optionPictures[1]?.id == "p" && e.questions[0].answer == nil)
        let t = ContinuousClock.now, c = ExamClock(deadline: e.deadline, now: e.now!, pausedAt: nil, at: t)
        #expect(c.seconds(at: t) == 90 && c.seconds(at: t + .seconds(30)) == 60 && c.seconds(at: t + .seconds(500)) == 0)
        #expect(ExamClock(deadline: e.deadline, now: e.now!, pausedAt: e.now! - 10, at: t).seconds(at: t + .seconds(500)) == 100)
    }

    @Test func aWholeExam() async throws {
        let (_, api, line) = world(), e = try await start(api), s = sitting(e, api)
        #expect(e.questions.count == 6 && e.questions.allSatisfy { $0.answer == nil && $0.solution == nil }) // no key before handing in
        let right = Dictionary(uniqueKeysWithValues: MadeUpExams.items.map { ($0.id, $0.answer) })
        for q in e.questions.prefix(4) { s.pick(right[q.id]!, for: q) }
        s.pick((right[e.questions[4].id]! + 1) % 5, for: e.questions[4])
        s.pick(0, for: e.questions[5]); s.pick(0, for: e.questions[5]) // tapped twice: taken back
        s.pick(9, for: e.questions[5])
        await until { !s.hasUnsaved }
        #expect(s.answered == 5 && !s.isLate && s.work == .none)
        await s.handIn()
        let r = try #require(s.exam.result)
        #expect(r.score == 4 && r.percent == 67 && s.exam.mark(s.exam.questions[4]) == .wrong && s.exam.mark(s.exam.questions[5]) == .open && s.exam.questions[0].solution != nil)
        #expect(line.bodies.last == #"{"answers":{},"timed":false}"# || line.bodies.last == #"{"timed":false,"answers":{}}"#) // everything was saved: nothing old is sent again
        s.pick(1, for: e.questions[0]); #expect(s.picks[e.questions[0].id] == right[e.questions[0].id])
        let list = try await api.examList(token: "t")
        #expect(list.running == nil && list.chapters(of: .physics, paper: 1).first?.best == 67 && list.subjects() == [.physics, .chemistry, .maths] && list.papers(of: .maths) == [1, 2])
        #expect(try await api.examHistory(page: 1, token: "t").rows.first?.id == e.id)
        #expect(try await api.retryCounts(token: "t").count(.init(.both, chapter: "c1")) == 2)
    }

    @Test func withoutInternetNothingIsLost() async throws {
        let (_, api, line) = world(), e = try await start(api), s = sitting(e, api)
        line.isDown = true
        s.pick(1, for: e.questions[0]); s.pick(2, for: e.questions[1])
        await until { s.isLate }; #expect(s.isLate && s.hasUnsaved)
        s.pick(3, for: e.questions[0]) // changed while the first is still on its way
        await s.handIn(); #expect(s.notice == .notHandedIn && s.work == .none && s.exam.isRunning) // by hand: the paper comes back
        line.isDown = false
        await until { !s.isLate }
        #expect(try await api.exam(e.id, of: .chapters, token: "t").answers == [e.questions[0].id: 3, e.questions[1].id: 2])
        await s.pause(); #expect(s.isPaused)
        s.pick(1, for: e.questions[2]); #expect(s.picks[e.questions[2].id] == nil)
        await s.resume(); #expect(!s.isPaused && s.picks.count == 2)
    }

    @Test func theClockStandsStillInAPause() async throws {
        let time = Time(), (_, api, _) = world(time), e = try await start(api), s = sitting(e, api)
        time.now += 100; await s.readAgain(); #expect((619...620).contains(s.clock.seconds()))
        #expect(await s.pause()); time.now += 9000; #expect(s.clock.seconds() == 620)
        await s.resume(); #expect((619...620).contains(s.clock.seconds()))
    }

    @Test func whenTheTimeIsOver() async throws {
        let time = Time(), (_, api, line) = world(time), e = try await start(api)
        time.now += 719.8; let s = sitting(try await api.exam(e.id, of: .chapters, token: "t"), api)
        s.pick(1, for: e.questions[0]); await until { !s.hasUnsaved }
        line.isDown = true // the internet is gone at the very end: tried until it lands
        await until { s.work == .waitingForInternet }; #expect(s.work == .waitingForInternet)
        time.now += 5; line.isDown = false
        await until { !s.exam.isRunning }
        #expect(s.exam.result?.isAutomatic == true && s.notice == .timeOver && s.exam.answers.count == 1)
    }

    @Test func aClockThatJumpedGivesThePaperBack() async throws {
        let (_, api, _) = world(), e = try await start(api)
        var early = e; early = try JSONDecoder().decode(Wrapped<Exam>.self, from: Data(#"{"data":{"id":"\#(e.id)","status":"running","chapter":{"subject":"physics"},"question_count":6,"started_at":"2026-12-29T08:00:00Z","deadline_at":"2026-12-29T08:02:00Z","server_now":"2026-12-29T08:02:00Z","answers":{}}}"#.utf8)).data
        let s = sitting(early, api)
        await until { s.clock.seconds() > 600 }
        #expect(s.exam.isRunning && s.work == .none && s.exam.questions.count == 6)
    }

    @Test func everyQuestionHasItsOwnTime() async throws {
        let (_, api, line) = world(), e = try await start(api), s = sitting(e, api), q = e.questions, t = ContinuousClock.now
        s.look(at: q[0].id, now: t - .seconds(60)); s.look(at: q[1].id, now: t - .seconds(19)); s.look(at: nil, now: t - .seconds(7)) // away for the last seven
        s.pick(1, for: q[1]); await until { !s.hasUnsaved }
        #expect(line.bodies.last!.contains(#""seconds":{"#)); #expect(try await api.exam(e.id, of: .chapters, token: "t").times == [q[0].id: 41, q[1].id: 12]) // the one left out too
        #expect(await s.pause()); s.look(at: q[2].id, now: t - .seconds(5)); await s.resume(); #expect(s.exam.times?[q[2].id] == nil) // nothing runs in a pause
        let there = sitting(try await api.exam(e.id, of: .chapters, token: "t"), api) // another phone goes on from the same totals
        there.look(at: q[0].id, now: t - .seconds(9)); there.look(at: nil, now: t); await there.handIn()
        #expect(there.exam.times?[q[0].id] == 50 && there.exam.times?[q[1].id] == 12)
    }
    @Test func theStopwatch() {
        let t = ContinuousClock.now; var w = QuestionTimes(["a": 10], at: t)
        w.show("a", at: t); w.touch(at: t + .seconds(200)); #expect(w.totals(at: t + .seconds(450)) == ["a": 460])
        #expect(w.totals(at: t + .seconds(5000)) == ["a": 510]) // five minutes after the last touch it stands
        w.touch(at: t + .seconds(6000)); w.run(false, at: t + .seconds(6003)); #expect(w.totals(at: t + .seconds(6100)) == ["a": 513])
        w.run(true, at: t + .seconds(6200)); w.show("b", at: t + .milliseconds(6_200_400)); w.show(nil, at: t + .milliseconds(6_200_900))
        #expect(w.totals(at: t + .seconds(6300)) == ["a": 513]); w.keep(["a": 400, "b": 7]); #expect(w.totals(at: t + .seconds(6300)) == ["a": 513, "b": 7])
        #expect(QuestionTimes.slowest(["a": 5, "b": 9, "c": 9, "e": 1, "f": 7], of: ["a", "b", "c", "d", "e", "f"]).map(\.number) == [2, 3, 6])
        #expect(QuestionTimes.slowest(["a": 5, "b": 9], of: ["a", "b"]).isEmpty && QuestionTimes.slowest(nil, of: ["a"]).isEmpty)
    }
    @Test(arguments: ["", #","seconds":null"#, #","seconds":[]"#, #","seconds":{}"#, #","seconds":{"q":"41"}"#, #","seconds":{"q":0}"#]) func notTimedIsNeverZero(_ more: String) throws {
        let e = try JSONDecoder().decode(Exam.self, from: Data(#"{"id":"a","status":"running","chapter":{"subject":"physics"},"question_count":1,"started_at":"2026-12-29T08:00:00Z","deadline_at":"2026-12-29T09:00:00Z"\#(more)}"#.utf8)); #expect(e.times == nil)
        #expect(try JSONDecoder().decode(CoursePaper.self, from: Data(#"{"id":"a","number":1,"status":"running"\#(more)}"#.utf8)).times == nil)
    }

    @Test func handedInOnAnotherPhone() async throws {
        let (_, api, line) = world(), e = try await start(api), here = sitting(e, api), there = sitting(e, api)
        await there.handIn()
        here.pick(1, for: e.questions[0]); await until { !here.exam.isRunning }
        #expect(here.exam.result?.score == 0 && here.picks.isEmpty)
        guard case .new = try await api.startExam(chapter: "c3", token: "t"), case .alreadyRunning(let id) = try await api.startExam(chapter: "c1", token: "t") else { Issue.record("one at a time"); return }
        let other = sitting(try await api.exam(id, of: .chapters, token: "t"), api)
        line.refuses = 404; other.pick(0, for: other.exam.questions[0]); await until { other.isGone }; #expect(other.isGone)
    }

    @Test func aPicturesLinkStaysWithTheServer() async throws {
        let line = Line(), api = API(base: URL(string: "https://x.test/api/v1")!) { r in
            line.asked.append(r.url!.absoluteString + (r.value(forHTTPHeaderField: "Authorization") == nil ? "" : " signed"))
            if r.url!.query() == "old" { return (Data(), 403) }
            return r.url!.path().hasSuffix("/pictures/p") ? (Data(#"{"data":{"id":"p","url":"/api/v1/f?new","width":1,"height":1,"alt":null}}"#.utf8), 200) : (Data("png".utf8), 200)
        }
        let p = try JSONDecoder().decode(ExamPicture.self, from: Data(#"{"id":"p","url":"/api/v1/f?old","width":1,"height":1,"alt":null}"#.utf8))
        #expect(try await api.picture(p, token: "t") == Data("png".utf8))
        #expect(line.asked == ["https://x.test/api/v1/f?old", "https://x.test/api/v1/chapter-exams/pictures/p signed", "https://x.test/api/v1/f?new"])
    }

    @Test func formulasAreDrawnWithoutAPage() throws {
        #expect(Piece.split("A $x$ b $\\frac12$") == [.words("A "), .formula("x"), .words(" b "), .formula("\\frac12")])
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Resources/Formula").standardizedFileURL
        let engine = FormulaEngine(folder: folder) { CTFontCreateWithName("Helvetica" as CFString, $0, nil) }
        for q in MadeUpExams.items { for t in [q.stem, q.why] + q.options { for v in t.values { for case .formula(let f) in Piece.split(v) { #expect(try !engine.read(f).parts.isEmpty, "\(f)") } } } }
        let f = try engine.read("a+\\frac{1}{2}=b")
        #expect(f.parts.count == 3 && f.words.contains("fraction") && f.parts[1].depth > 0.3)
        #expect(throws: (any Error).self) { try engine.read("\\nosuch") }
        #expect(try engine.read("x").parts.count == 1) // still works after a refusal
        let p = FormulaEngine.path("M10,20c1,2,3,4,5,6s1-2 3 4h10V0z")
        #expect(p.currentPoint == CGPoint(x: 10, y: 20) && p.boundingBox.maxX == 28)
    }
}
