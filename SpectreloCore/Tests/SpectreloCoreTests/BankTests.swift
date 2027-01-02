import CoreText
import Foundation
@testable import SpectreloCore
import Testing

/// Made-up texts in the bank's own format, the same ones the website's test uses.
struct RichTextTests {
    private func words(_ s: String) -> [String] {
        RichText.blocks(s).map { b in
            switch b {
            case .line(let l): l.map { switch $0 { case .words(let w, _): w; case .code(let c): "<\(c)>"; case .formula(let f): "{\(f)}" } }.joined()
            case .program(let p): "P:\(p)"; case .display(let d): "D:\(d)"; case .picture(let p): "I:\(p)"
            case .table(let rows): "T:" + rows.map { $0.map(plain).joined(separator: "¦") }.joined(separator: "/")
            }
        }
    }
    private func plain(_ l: [RichText.Piece]) -> String { l.map { switch $0 { case .words(let w, _): w; case .code(let c): "<\(c)>"; case .formula(let f): "{\(f)}" } }.joined() }
    @Test func tablesAsTheWebsiteReadsThem() {
        #expect(words("আগে\n| ক | $|z|$ |\n|---|:---:|\n| <b>x</b> | |\n| y | 2 | 3 |\nপরে") == ["আগে", "T:ক¦{|z|}/<b>x</b>¦/y¦2", "পরে"])
        #expect(words("|x| < 3 ও |y| > 2") == ["|x| < 3 ও |y| > 2"])
        #expect(words("| ক | খ |\n| গ | ঘ |").allSatisfy { !$0.hasPrefix("T:") }, "without the line under the head it is no table")
        #expect(words("| | |\n|---|---|\n| ক | `a|b` |").first?.hasPrefix("T:¦/ক") == true)
    }
    @Test func theWebsitesOwnExamples() {
        #expect(words("লেখো:\n```\nprintf(\"%d $\", a);\n  <b>x</b>\n```\nআর `<p>$5</p>` ট্যাগ") == ["লেখো:", "P:printf(\"%d $\", a);\n  <b>x</b>", "আর <<p>$5</p>> ট্যাগ"])
        #expect(words("বেগ $v$ হলে $$v=u+at$$ শেষ") == ["বেগ {v} হলে ", "D:v=u+at", " শেষ"])
        #expect(words(#"$\ce{A ->[$\Delta$] B}$ ও $\{x\}$ ও $y$"#) == [#"{\ce{A ->[$\Delta$] B}} ও {\{x\}} ও {y}"#])
        #expect(words(#"40\% ও 10--20 ও ``ab'' ও a\_b\par"#) == ["40% ও 10–20 ও “ab” ও a_b "])
        #expect(words("ক ** খ\nগ ** ঘ") == ["ক ** খ", "গ ** ঘ"])
        #expect(words("`a**b` ও $a**b$ ও 2**3") == ["<a**b> ও {a**b} ও 2**3"])
        #expect(words("ক\n[[img:F07]]\nখ") == ["ক", "I:F07", "খ"])
        #expect(RichText.blocks("**ধাপ $x$ ১:** মান") == [.line([.words("ধাপ ", isBold: true), .formula("x"), .words(" ১:", isBold: true), .words(" মান", isBold: false)])])
        #expect(words("") == [] && words("$") == ["$"])
    }
    @Test func theEngineReadsWhatTheBankWrites() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Resources/Formula").standardizedFileURL
        let engine = FormulaEngine(folder: folder) { CTFontCreateWithName("Helvetica" as CFString, $0, nil) }
        for b in RichText.blocks(#"$\ce{X ->[{140^\circ C}] Y}$ $\text{ক (\ce{CoO2}, খ)}$ $\textdollar$"#) {
            guard case .line(let l) = b else { Issue.record("one line"); continue }
            for case .formula(let f) in l { #expect(try !engine.read(f).parts.isEmpty) }
        }
        // On a line of its own the limits stand above and below the sum.
        let small = try engine.read(#"\sum_{i=1}^{n} i"#), large = try engine.read(#"\sum_{i=1}^{n} i"#, isLarge: true)
        let h = { (f: Formula) in f.parts.map { $0.height + $0.depth }.max() ?? 0 }
        #expect(h(large) > h(small) * 1.5 && large.parts.map(\.width).reduce(0, +) > 0)
    }
}

@MainActor struct BankTests {
    private final class Time: @unchecked Sendable { var now = Date(timeIntervalSince1970: 1_800_000_000) }
    private func start(_ s: API.Started) throws -> Exam { guard case .new(let e) = s else { throw APIError.unreadable(status: 0) }; return e }

    @Test func aReadySetFromTheListToItsResult() async throws {
        let time = Time(), api = MadeUpExams(bangla: true, now: { time.now }).api(language: "bn")
        let o = try await api.bank(token: "t"), paper = try #require(o.banks.first?.papers.first)
        #expect(o.running == nil && paper.subject == .physics && paper.chapters[0].best == 50 && paper.chapters[0].mcqSets == 1 && paper.chapters[0].cqSets == 1)
        let sets = try await api.bankSets(chapter: "b1", token: "t").sets
        #expect(sets.map(\.isWritten) == [false, true] && sets[0].best == 50 && sets[0].last == "bpast0" && sets[1].last == nil)
        let e = try start(await api.startBank(set: "s1", token: "t"))
        #expect(e.answers.isEmpty && e.bank?.set == "s1" && e.bank?.isWritten == false && e.questions.allSatisfy { $0.isRich && $0.answer == nil && $0.solution == nil && $0.source == nil })
        #expect(e.questions[2].group == e.questions[3].group && e.questions[2].passage != nil && e.questions[0].group == nil && e.questions[1].statements.count == 3)
        // Only one exam of the bank at a time; a chapter exam may run beside it.
        guard case .alreadyRunning(let id) = try await api.startBank(chapters: ["b2"], token: "t") else { Issue.record("one at a time"); return }
        #expect(id == e.id)
        guard case .new = try await api.startExam(chapter: "c1", token: "t") else { Issue.record("beside it"); return }
        let s = ExamSitting(e, server: .init(api: { (api, "t") }, home: .bank), pace: .milliseconds(20))
        s.pick(1, for: e.questions[0]); await s.finishSaving(); time.now += 60
        #expect(await s.pause()); #expect(try await api.bank(token: "t").running?.id == e.id)
        await s.resume(); await s.handIn()
        #expect(s.exam.result?.score == 1 && s.exam.result?.percent == 25 && s.exam.result?.points == 0 && s.exam.questions[0].answer == 1 && s.exam.questions[0].source == "DB'25")
        let past = try await api.bankHistory(written: false, page: 1, token: "t").rows
        #expect(past.count == 2 && past[0].questions.isEmpty && past[0].bank?.chapters.first?.paperEn == "Physics 1st Paper")
        #expect(try await api.examHistory(page: 1, token: "t").rows.allSatisfy { $0.bank == nil }, "the two lists stay apart")
    }

    @Test func aWrittenSetIsMarkedByTheStudent() async throws {
        let api = MadeUpExams(bangla: true).api(language: "bn")
        let e = try start(await api.startBank(set: "s2", token: "t"))
        #expect(e.bank?.isWritten == true && e.bank?.total == 20 && e.questions[0].options.isEmpty && e.questions[0].parts.count == 4 && e.questions[0].parts[0].answer == nil)
        let s = ExamSitting(e, server: .init(api: { (api, "t") }, home: .bank)); await s.handIn()
        #expect(s.exam.result != nil && s.exam.result?.score == nil && s.exam.result?.percent == nil && s.exam.questions[0].parts[0].answer != nil)
        _ = try await api.mark(e.id, ["bc1": [1, 2, 2.5, nil]], token: "t")
        #expect(try await api.mark(e.id, ["bc1": [1, 2, 2.5, 4]], token: "t").result?.score == nil)
        let done = try await api.mark(e.id, ["bc2": [1, 2, 3, 0]], token: "t")
        #expect(done.result?.score == 15.5 && done.result?.percent == 78 && done.questions[0].parts[2].own == 2.5 && done.bank?.isOwnMarks == true)
    }

    @Test func aPictureOfTheBankIsAskedForWithTheSignIn() async throws {
        final class Seen: @unchecked Sendable { var asked: [URLRequest] = [] }
        let seen = Seen(), made = MadeUpExams(bangla: true), through = made.transport
        var api = made.api(language: "bn"); api.transport = { seen.asked.append($0); return try await through($0) }
        let e = try start(await api.startBank(chapters: ["b1", "b2"], token: "t"))
        #expect(e.bank?.title == nil && e.bank?.chapters.count == 2 && e.questions.count == 5)
        let p = try #require(e.questions.last?.picture)
        #expect(p.isMembers && p.id == "f1/bq5"); #expect(try await !api.picture(p, token: "t").isEmpty)
        #expect(seen.asked.last?.value(forHTTPHeaderField: "Authorization") == "Bearer t" && seen.asked.last?.url?.host() == "made.up")
        let saved = try await api.bankBookmarks(page: 1, token: "t").rows
        #expect(saved.map(\.id) == ["bq2"] && saved[0].from?.titleEn == "Vectors" && saved[0].answer != nil && saved[0].chapter?.subject == .physics)
    }

    @Test func withoutAccessTheBankNamesItsBatch() async throws {
        var api = API(base: URL(string: "https://x.y/api/v1")!, language: "en", transport: { _ in (Data(), 500) })
        api.transport = { _ in (Data(#"{"data":{"server_now":"2026-12-29T08:00:30.500000Z","comes_with":{"id":"p","title":"T"},"running":null,"adding":null,"banks":[]}}"#.utf8), 200) }
        let o = try await api.bank(token: "t")
        #expect(o.banks.isEmpty && o.comesWith?.title == "T")
        // Two banks, and a result of a paper that is closed now: no questions, no points.
        let row = try JSONDecoder().decode(Exam.self, from: Data(#"{"id":"a","kind":"cq","bank":"engineering","marking":"teacher","status":"submitted","title":null,"set_id":"s","chapters":[{"id":"c","number":1,"title":"ক","title_en":null,"subject":"phy1","subject_title":"পদার্থবিজ্ঞান","subject_title_en":null}],"question_count":2,"total":20,"started_at":"2026-12-29T08:00:00.000000Z","deadline_at":"2026-12-29T09:00:00.000000Z","submitted_at":"2026-12-29T08:30:00.000000Z","auto_submitted":false,"score":null,"percentage":null,"own_marks":false,"marked_at":null,"photos_until":null,"sent_at":"2026-12-29T08:31:00.000000Z","seconds_taken":1800}"#.utf8))
        #expect(row.bank?.kind == .engineering && row.bank?.isForTeacher == true && row.bank?.isMarked == false && row.result?.score == nil && row.chapter.subject == .physics)
    }
}

@MainActor struct TeacherPaperTests {
    private let made = MadeUpExams(bangla: true)
    private var api: API { made.api(language: "bn") }
    private func paper(photos: Double? = nil) async throws -> (Exam, PaperSending) {
        if let photos { await made.hurry(photos: photos) }
        let api = api
        guard case .new(let e) = try await api.startBank(set: "s2", toTeacher: true, token: "t") else { throw CancellationError() }
        #expect(e.bank?.isForTeacher == true && e.isRunning)
        let done = try await api.handIn(e.id, answers: [:], isTimed: false, of: .bank, token: "t")
        #expect(done.bank?.waitsForPhotos == true && done.bank?.photosUntil != nil && done.questions[0].parts[0].answer == nil, "no model answer before the marks")
        let pages = AnswerPages([:], server: .init(at: API.bankPath(e.id)) { (api, "t") }, folder: .temporaryDirectory.appending(path: "bank-" + UUID().uuidString), pace: .milliseconds(40))
        return (done, PaperSending(done, server: .init(e.id) { (api, "t") }, pages: pages, last: .milliseconds(500), byHand: .seconds(3), again: .milliseconds(100)))
    }

    @Test func aPaperGoesToTheTeacherAndComesBackMarked() async throws {
        let (e, s) = try await paper(), api = api
        #expect(try await api.bank(token: "t").adding?.id == e.id)
        s.pages.add([MadeUpPaper.page(1), MadeUpPaper.page(2)], to: "bc1"); await s.send()
        let sent = try #require(s.done); #expect(sent.bank?.isWithTeacher == true && sent.bank?.photos["bc1"]?.count == 2 && sent.questions[0].parts[0].answer == nil && s.lost == 0)
        let p = try #require(sent.bank?.photos["bc1"]?.first); #expect(try await !api.bytes(of: p, token: "t").isEmpty)
        let rule = try #require(try await api.bankSets(chapter: "b1", token: "t").teacher); #expect(rule.sets == 1 && rule.next != nil, "the next one waits")
        await made.teacherMarks(e.id, "Good")
        let marked = try await api.exam(e.id, of: .bank, token: "t")
        #expect(marked.bank?.isMarked == true && marked.bank?.comments["bc1"] == "Good" && marked.result?.score == 18 && marked.questions[0].parts[2].own == 2.5 && marked.questions[0].parts[0].answer != nil)
    }
    @Test func withoutAPhotoNothingIsSent() async throws {
        let (_, s) = try await paper(); await s.send()
        let e = try #require(s.done); #expect(e.bank?.isForTeacher == false && e.bank?.nothingSent == true && e.bank?.isOwnMarks == true && e.questions[0].parts[0].answer != nil)
    }
    @Test func whenTheTimeIsOverItGoesByItself() async throws {
        let (_, s) = try await paper(photos: 0.6); s.pages.add([MadeUpPaper.page(1)], to: "bc2")
        for _ in 0..<80 where s.done == nil { try await Task.sleep(for: .milliseconds(50)) }
        #expect(s.done?.bank?.isWithTeacher == true && s.done?.bank?.photos["bc2"]?.count == 1)
    }
}
