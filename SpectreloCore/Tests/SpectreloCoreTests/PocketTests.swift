import Foundation
@testable import SpectreloCore
import Testing

/// The student's own records without internet: read, changed and practised on the phone, sent in order when it is back.
@Suite struct PocketTests {
    /// A small server behind a cable that can be pulled.
    actor Server {
        var isDown = false, feed: [[String: Any]] = [], asked: [String] = [], mutations: [[String: Any]] = [], attempts: [[String: Any]] = [], sessions: [[String: Any]] = [], verdict = "applied", isBusy = false
        func set(down: Bool) { isDown = down }
        func set(verdict: String) { self.verdict = verdict }
        func set(busy: Bool) { isBusy = busy }
        func fill(_ json: String) { feed = (try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [[String: Any]]) ?? [] }
        func sent() -> [String] { mutations.map { "\($0["op"] ?? "") \($0["type"] ?? "") \($0["base_version"] as? Int ?? 0) \(($0["data"] as? [String: Any]).map { $0.keys.sorted().joined(separator: ",") } ?? "")" } }
        func lastWords() -> [String: String]? { mutations.last?["data"] as? [String: String] }
        func practised() -> (sessions: Int, questions: Int, attempts: Int, finished: Bool) { (sessions.count, (sessions.last?["question_ids"] as? [String])?.count ?? 0, attempts.count, sessions.last?["finished_at"] is String) }
        func answer(_ r: URLRequest) throws -> (Data, Int) {
            if isDown { throw APIError.offline }
            let path = (r.httpMethod ?? "") + " " + (r.url!.path().components(separatedBy: "/api/v1/").last ?? ""); asked.append(path)
            if isBusy { return (Data("{}".utf8), 500) }
            let body = r.httpBody.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] } ?? [:]
            var said: [String: Any] = ["data": [] as [Any]]
            switch path {
            case "GET sync": said = ["changes": feed, "next_cursor": "c1", "has_more": false, "reset": false]; feed = []
            case "POST sync":
                let all = body["mutations"] as? [[String: Any]] ?? []; mutations += all
                said = ["results": all.map { m -> [String: Any] in
                    var d = m["data"] as? [String: Any] ?? [:]; d["id"] = m["id"]
                    let server: [String: Any] = ["type": m["type"]!, "id": m["id"]!, "op": m["op"]!, "data": d, "version": (m["base_version"] as? Int ?? 0) + 1]
                    return ["mutation_id": m["mutation_id"]!, "status": verdict, "server": server]
                }]
            case "POST practice-sessions": sessions.append(body); said = ["data": ["id": body["id"] ?? ""]]
            case "POST attempts": attempts += body["attempts"] as? [[String: Any]] ?? []; said = ["results": [] as [Any]]
            default: break
            }
            return (try JSONSerialization.data(withJSONObject: said), 200)
        }
    }
    static let feed = #"""
    [{"type":"courses","id":"c1","op":"upsert","version":1,"data":{"id":"c1","name":"Physics","colour":"blue","position":1}},
     {"type":"topics","id":"t1","op":"upsert","version":1,"data":{"id":"t1","course_id":"c1","name":"Waves","position":1}},
     {"type":"notes","id":"n1","op":"upsert","version":4,"data":{"id":"n1","course_id":"c1","topic_id":"t1","title":"Sound","body":"Air moves","updated_at":"2026-12-28T10:00:00Z"}},
     {"type":"notes","id":"n2","op":"upsert","version":1,"data":{"id":"n2","course_id":null,"topic_id":null,"title":"Later","body":"Water","updated_at":"2026-12-29T10:00:00Z"}},
     {"type":"doubts","id":"d1","op":"upsert","version":2,"data":{"id":"d1","course_id":"c1","question_text":"Why?","status":"open","priority":"high","question_ids":["q1"],"updated_at":"2026-12-28T10:00:00Z"}},
     {"type":"questions","id":"q1","op":"upsert","version":1,"data":{"id":"q1","type":"single_best","course_id":"c1","topic_id":"t1","status":"active","stem":"Sound needs","options":[{"id":"a","text":"Air"},{"id":"b","text":"Light"}],"correct_option_ids":["a"],"explanation":"It moves air","version":1}},
     {"type":"questions","id":"q2","op":"upsert","version":1,"data":{"id":"q2","type":"calculation","course_id":"c1","status":"active","stem":"Speed","calculation":{"answer":340,"unit":"m/s","tolerance":5,"tolerance_type":"absolute"},"version":1}},
     {"type":"questions","id":"q3","op":"upsert","version":1,"data":{"id":"q3","type":"cloze","course_id":"c1","status":"retired","stem":"In {{c1::air::a gas}}","version":1}}]
    """#
    let root = FileManager.default.temporaryDirectory.appending(path: "pocket-" + UUID().uuidString)

    func ready(_ server: Server, isThere: Bool = false) async throws -> (Pocket, API) {
        let p = Pocket(root, now: { serverDate("2026-12-30T08:00:00Z")! }, isThere: { isThere }), api = API(language: "en", device: "iPhone", transport: p.over { try await server.answer($0) })
        p.open(for: "u1"); await server.fill(Self.feed); try await p.refresh(api, token: "t", force: true)
        return (p, api)
    }

    @Test func theCopyAnswersWithoutInternet() async throws {
        let server = Server(), (_, api) = try await ready(server); await server.set(down: true)
        let subjects = try await api.ownSubjects(token: "t"); #expect(subjects.map(\.name) == ["Physics"])
        let notes = try await api.allNotes("", token: "t"); #expect(notes.map(\.id) == ["n2", "n1"] && notes.last?.chapter?.name == "Waves")
        let found = try await api.allNotes("AIR", token: "t"); #expect(found.map(\.id) == ["n1"])
        await #expect(throws: APIError.offline) { try await api.me(token: "t") }
    }
    @Test func whatWasNeverFilledIsNotCalledEmpty() async throws {
        let server = Server(); await server.set(down: true)
        let p = Pocket(root, isThere: { false }), api = API(language: "en", device: "iPhone", transport: p.over { try await server.answer($0) }); p.open(for: "u1")
        await #expect(throws: APIError.offline) { try await api.allNotes("", token: "t") }
    }
    /// Taken off the day without internet, and back again: one change waits, with the day and the hour it had.
    @Test func undoWithoutInternetKeepsTheDayAndTheHour() async throws {
        let server = Server(), (p, api) = try await ready(server)
        await server.fill(#"[{"type":"tasks","id":"k1","op":"upsert","version":3,"data":{"id":"k1","title":"Waves","status":"open","due_date":"2026-12-30","due_time":"17:30","position":1}}]"#); try await p.refresh(api, token: "t", force: true)
        await server.set(down: true)
        let off = try await api.move(task: "k1", to: nil, token: "t"); #expect(off.due == nil)
        let back = try await api.move(task: "k1", to: "2026-12-30", time: "17:30", token: "t"); #expect(back.due == "2026-12-30")
        #expect(await p.waiting == 1)
        await server.set(down: false); try await p.refresh(api, token: "t", force: true)
        let last = await server.lastWords()
        #expect(last == ["due_date": "2026-12-30", "due_time": "17:30"])
    }
    @Test func changesWaitTogetherAndGoInOrder() async throws {
        let server = Server(), (p, api) = try await ready(server); await server.set(down: true)
        let note = try await api.allNotes("", token: "t").first { $0.id == "n1" }!
        var d = SubjectDraft(note); d.words = "Air moves fast"; try await api.save(d, token: "t"); d.words = "Air moves very fast"; try await api.save(d, token: "t")
        var new = SubjectDraft(new: .note, course: "c1"); new.name = "New"; new.words = "Mine"; try await api.save(new, token: "t")
        try await api.delete(.note, "n2", token: "t")
        let now = try await api.allNotes("", token: "t"); #expect(now.count == 2 && now.contains { $0.body == "Air moves very fast" } && now.contains { $0.id == new.id })
        #expect(await p.waiting == 3)
        // Closed and opened again, everything still waits.
        let again = Pocket(root, isThere: { false }), later = API(language: "en", device: "iPhone", transport: again.over { try await server.answer($0) }); again.open(for: "u1")
        #expect(try await later.allNotes("", token: "t").count == 2)
        #expect(await again.waiting == 3)
        await server.set(down: false); _ = try await later.allNotes("", token: "t")
        let sent = await server.sent(); #expect(sent.count == 3 && sent[0].hasPrefix("upsert notes 4") && sent[1].hasPrefix("upsert notes 0") && sent[2].hasPrefix("delete notes 1"))
        #expect(await again.waiting == 0); #expect(await server.asked.suffix(2) == ["POST sync", "GET notes"])
    }
    /// The send was lost on the way, so nobody knows whether it arrived. What is written after it goes by itself, on the version the first one made.
    @Test func aChangeAfterALostSendIsNoTwin() async throws {
        let server = Server(), (p, api) = try await ready(server, isThere: true); await server.set(down: true)
        let note = try await api.allNotes("", token: "t").first { $0.id == "n1" }!
        var d = SubjectDraft(note); d.words = "First"; try await api.save(d, token: "t"); _ = try await api.allNotes("", token: "t") // tries to send, and fails
        d.words = "Second"; try await api.save(d, token: "t"); #expect(await p.waiting == 2)
        await server.set(down: false); _ = try await api.allNotes("", token: "t")
        let sent = await server.sent(); #expect(sent.count == 2 && sent[0].hasPrefix("upsert notes 4") && sent[1].hasPrefix("upsert notes 5"), "\(sent)"); #expect(await p.waiting == 0)
        #expect(await server.asked.count { $0 == "POST sync" } == 2)
    }
    @Test func aRefusalIsTold() async throws {
        let server = Server(), (p, api) = try await ready(server), box = Box(); await p.listen { box.set($0) }; await server.set(down: true)
        var new = SubjectDraft(new: .note, course: "c1"); new.name = "Too long"; new.words = "Mine"; try await api.save(new, token: "t"); #expect(box.news.isAway && box.news.waiting == 1)
        await server.set(down: false); await server.set(verdict: "rejected"); _ = try await api.allNotes("", token: "t")
        #expect(box.news.refused == ["Too long"] && box.news.waiting == 0 && !box.news.isAway)
        await p.heard(); #expect(box.news.refused.isEmpty)
    }
    @Test func aBusyServerLosesNothing() async throws {
        let server = Server(), (p, api) = try await ready(server); await server.set(down: true)
        try await api.delete(.note, "n2", token: "t"); await server.set(down: false); await server.set(busy: true); _ = try? await api.allNotes("", token: "t")
        #expect(await p.waiting == 1)
    }
    @Test func withInternetNothingIsMadeTwice() async throws {
        let server = Server(), (_, api) = try await ready(server, isThere: true); await server.set(down: true)
        // The answer was lost, not the way: the server may have it already, and its own list decides.
        await #expect(throws: APIError.offline) { try await api.save(SubjectDraft(new: .mark, course: "c1", date: "2026-12-30"), token: "t") }
    }
    @Test func anotherStudentFindsNothing() async throws {
        let server = Server(), (p, api) = try await ready(server); await server.set(down: true); p.open(for: "u2")
        await #expect(throws: APIError.offline) { try await api.allNotes("", token: "t") }
        p.open(for: "u1"); #expect(try await api.allNotes("", token: "t").count == 2)
        p.close(); p.open(for: "u1"); await #expect(throws: APIError.offline) { try await api.allNotes("", token: "t") }
    }
    @Test func onePractisesWithoutInternet() async throws {
        let server = Server(), (p, api) = try await ready(server); await server.set(down: true)
        let setup = PracticeSetup(course: "c1"); #expect(try await api.practiceCount(setup, token: "t") == 2)
        let id = try await api.startPractice(setup, token: "t"), s = try await api.practice(id, token: "t"); #expect(s.items.count == 2)
        for q in s.items.map(\.question) {
            #expect(q.key.right == nil && q.key.explanation == nil && q.key.sum?.answer == nil)
            let a = PracticeAnswer(session: id, question: q, response: PracticeResponse(selected: [q.id == "q1" ? "a" : "৩৪২ m/s"]), shown: .now, zone: .gmt)
            let o = try await api.send(a, token: "t"); #expect(o.attempt?.result == .correct)
            if q.id == "q1" { #expect(o.key?.explanation == "It moves air") }
        }
        try await api.finishPractice(id, token: "t"); #expect(try await api.practice(id, token: "t").isDone)
        #expect(await p.waiting == 3)
        await server.set(down: false); _ = try await api.allNotes("", token: "t")
        let done = await server.practised(); #expect(done.sessions == 1 && done.questions == 2 && done.attempts == 2 && done.finished)
    }
    @Test func marksAreTheServersMarks() {
        let several: [String: Any] = ["type": "multiple_correct", "correct_option_ids": ["a", "b"]]
        #expect(Pocket.mark(several, ["selected": ["a"]]) == "partial" && Pocket.mark(several, ["selected": ["b", "a"]]) == "correct" && Pocket.mark(several, ["selected": ["a", "c"]]) == "incorrect" && Pocket.mark(several, ["selected": [String]()]) == "incorrect")
        let says: [String: Any] = ["type": "multiple_tf", "options": [["id": "a"], ["id": "b"], ["id": "c"]], "correct_option_ids": ["a"]]
        #expect(Pocket.mark(says, ["selected": ["a:t", "b:f", "c:f"]]) == "correct" && Pocket.mark(says, ["selected": ["a:t"]]) == "partial" && Pocket.mark(says, ["selected": ["a:f"]]) == "incorrect")
        let sum: [String: Any] = ["type": "calculation", "calculation": ["answer": 1500.0, "tolerance": 0.0]]
        #expect(Pocket.mark(sum, ["selected": ["1,500"]]) == "correct" && Pocket.mark(sum, ["selected": ["1.4"]]) == "incorrect")
        #expect(Pocket.mark(["type": "short_answer"], ["rating": "good"]) == "good")
        #expect(Pocket.withoutKey(["type": "cloze", "stem": "In {{c1::air::a gas}} and {{c2::water}}"])["stem"] as? String == "In {{c1::::a gas}} and {{c2::}}")
    }
    final class Box: @unchecked Sendable { private let lock = NSLock(); private var n = Pocket.News(); var news: Pocket.News { lock.withLock { n } }; func set(_ v: Pocket.News) { lock.withLock { n = v } } }
}
