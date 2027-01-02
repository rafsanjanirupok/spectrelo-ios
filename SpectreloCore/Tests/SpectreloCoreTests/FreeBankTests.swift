import Foundation
@testable import SpectreloCore
import Testing

@MainActor struct FreeBankTests {
    private final class Seen: @unchecked Sendable { var asked: [URLRequest] = [] }
    private func start(_ s: API.Started) throws -> Exam { guard case .new(let e) = s else { throw APIError.unreadable(status: 0) }; return e }
    private func body(_ r: URLRequest?) throws -> [String: Any] { let d = try #require(r?.httpBody); return try #require(try JSONSerialization.jsonObject(with: d) as? [String: Any]) }

    @Test func itStaysAwayWhileItIsClosed() async throws {
        let api = MadeUpExams(bangla: true).api(language: "bn"), o = try await api.freeBank(token: "t")
        #expect(!o.isOpen && o.running == nil && o.startWith == nil)
        // An older server does not know it at all.
        var old = api; old.transport = { _ in (Data(#"{"code":"not_found"}"#.utf8), 404) }
        #expect(await (try? old.freeBank(token: "t")) == nil)
    }

    @Test func anExamFromChapters() async throws {
        let seen = Seen(), made = MadeUpExams(bangla: true, free: true), through = made.transport
        let api = { var a = made.api(language: "bn"); a.transport = { seen.asked.append($0); return try await through($0) }; return a }()
        let o = try await api.freeBank(token: "t"), bank = try #require(o.banks.first), physics = try #require(bank.subjects.first)
        #expect(o.isOpen && o.name("ar") == "بنك أسئلة مفتوح" && o.name("xx") == o.name("en") && !o.about("bn").isEmpty && o.startWith == "free-bn" && o.banks.map(\.language) == ["bn", "en"])
        #expect(bank.subjects.map(\.subject) == [.physics, .chemistry] && physics.papers.map(\.id) == ["fphy1", "fphy2"] && physics.papers[0].chapters[0].mcq == 2 && physics.papers[0].chapters[0].best == nil)
        let both = physics.papers[0].chapters.map { ($0, physics.papers[0]) }, choice = BankChoice(free: both, isWritten: false, count: 2)
        #expect(choice.isFree && choice.minutes == 2 && choice.place.count == 2)
        let e = try start(await api.startFree(choice, token: "t"))
        let sent = try body(seen.asked.last); #expect(seen.asked.last?.url?.path() == "/api/v1/free-bank/exams" && sent["kind"] as? String == "mcq" && sent["chapter_ids"] as? [String] == ["fb1", "fb2"] && sent["count"] as? Int == 2 && sent["paper_id"] == nil)
        #expect(e.bank?.isFree == true && e.home == .free && e.questions.count == 2 && e.questions.allSatisfy { $0.answer == nil && $0.note == nil })
        guard case .alreadyRunning(let id) = try await api.startFree(choice, token: "t") else { Issue.record("one at a time"); return }
        #expect(id == e.id); #expect(try await api.freeBank(token: "t").running?.id == e.id); #expect(try await api.bank(token: "t").running == nil, "the batch's bank does not see it")
        let s = ExamSitting(e, server: .init(api: { (api, "t") }, home: .free), pace: .milliseconds(20))
        for q in e.questions { s.pick(1, for: q) }; await s.handIn()
        #expect(seen.asked.last { $0.url!.path().hasSuffix("/submit") }?.url?.path() == "/api/v1/exam-bank/exams/\(e.id)/submit")
        #expect(s.exam.result?.score == 2 && s.exam.questions.contains { $0.note != nil })
        #expect(try await api.bankHistory(written: false, page: 1, of: .free, token: "t").rows.map(\.id) == [e.id])
        #expect(try await api.bankHistory(written: false, page: 1, token: "t").rows.allSatisfy { $0.bank?.isFree == false }, "the two lists stay apart")
        #expect(try await api.bankBookmarks(page: 1, of: .free, token: "t").rows.map(\.id) == ["fq2"])
        #expect(try await api.bankBookmarks(page: 1, token: "t").rows.map(\.id) == ["bq2"])
    }

    @Test func aWholePaperAndTheWayBackToIt() async throws {
        let api = MadeUpExams(bangla: true, free: true).api(language: "bn"), all = try await api.freePapers(of: "free-bn", .physics, token: "t")
        #expect(all.map(\.isFull) == [true, false] && all[0].mcq?.hidden == 1 && all[0].label.name == "Made-up term exam 2025" && all[0].label.paper == 1 && all[1].cq == nil)
        #expect(BankChoice(free: all[1], isWritten: true) == nil)
        let c = try #require(BankChoice(free: all[0], isWritten: false)), e = try start(await api.startFree(c, token: "t"))
        #expect(c.subject == .physics && e.bank?.paper == all[0].label && e.questions.map(\.id) == ["fq2", "fq3", "fq1"], "in the paper's own order")
        let s = ExamSitting(e, server: .init(api: { (api, "t") }, home: .free)); await s.handIn()
        #expect(BankChoice(again: s.exam)?.paper?.id == "fp1")
        #expect(try await api.freePapers(of: "free-bn", .physics, token: "t")[0].mcq?.last == e.id)
        #expect(try await api.freePapers(of: "free-en", .chemistry, token: "t").isEmpty)
    }

    @Test func partsWithoutMarksGetAWord() async throws {
        let seen = Seen(), made = MadeUpExams(bangla: true, free: true), through = made.transport
        let api = { var a = made.api(language: "bn"); a.transport = { seen.asked.append($0); return try await through($0) }; return a }()
        let bank = try #require(try await api.freeBank(token: "t").banks.first), p = bank.papers[0]
        // No marks at all: no score, only words.
        let one = try start(await api.startFree(BankChoice(free: [(p.chapters[0], p)], isWritten: true, count: 1), token: "t"))
        #expect(one.bank?.total == 0 && one.questions[0].parts.allSatisfy { $0.marks == nil })
        let s = ExamSitting(one, server: .init(api: { (api, "t") }, home: .free)); await s.handIn()
        #expect(s.exam.result != nil && s.exam.result?.score == nil && s.exam.result?.percent == nil && s.exam.bank?.checks == OwnChecks(right: 0, partly: 0, wrong: 0))
        let done = try await api.mark(one.id, s.exam.questions[0], [.word(.partly), nil], token: "t"), sent = try body(seen.asked.last)
        #expect(sent["marks"] == nil && ((sent["checks"] as? [String: [Any]])?["fc1"]?.first as? String) == "partly" && (sent["checks"] as? [String: [Any]])?["fc1"]?.last is NSNull)
        #expect(done.bank?.checks == OwnChecks(right: 0, partly: 1, wrong: 0) && done.questions[0].parts.map(\.given) == [.word(.partly), nil] && done.result?.score == nil)
        // Marks for some parts, words for the others: each goes its own way.
        let two = try start(await api.startFree(BankChoice(free: [(p.chapters[1], p)], isWritten: true, count: 1), token: "t")), t = ExamSitting(two, server: .init(api: { (api, "t") }, home: .free)); await t.handIn()
        let both = try await api.mark(two.id, t.exam.questions[0], [.number(0.5), .word(.right)], token: "t"), mixed = try body(seen.asked.last)
        #expect((mixed["marks"] as? [String: [Any]])?["fc2"]?.last is NSNull && (mixed["checks"] as? [String: [Any]])?["fc2"]?.first is NSNull)
        #expect(both.questions[0].parts.map(\.given) == [.number(0.5), .word(.right)] && both.result?.score == 0.5 && both.bank?.total == 1)
    }

    @Test func howManyQuestionsCanBeChosen() {
        #expect(FreeBank.sizes(isWritten: false, there: 60, most: 100) == [10, 25, 50, 60] && FreeBank.sizes(isWritten: false, there: 400, most: 100) == [10, 25, 50, 100] && FreeBank.sizes(isWritten: true, there: 4, most: 10) == [1, 2, 3, 4])
        #expect(FreeBank.sizes(isWritten: false, there: 0, most: 100).isEmpty && FreeBank.sizes(isWritten: false, there: 7, most: 100) == [7])
        #expect(FreeBank.usual(isWritten: false, of: [10, 25, 50]) == 25 && FreeBank.usual(isWritten: false, of: [7]) == 7 && FreeBank.usual(isWritten: true, of: [1, 2]) == 1 && FreeBank.usual(isWritten: false, of: []) == 0)
    }
}
