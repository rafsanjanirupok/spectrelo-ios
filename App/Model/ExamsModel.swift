import SpectreloCore
import SwiftUI

/// Chapter exams: the list, what is left wrong, the ranking, and the marked papers. A guest and the pictures get a made-up server
/// that lives on the phone and answers as the real one does.
@Observable
final class ExamsModel {
    typealias Door = @Sendable () async throws -> (API, String)
    private(set) var list: ExamList?
    private(set) var counts: RetryCounts?
    /// The leaderboards open to this student: a door to one stands only while it is open.
    private(set) var boards: BoardList?
    /// A subject to show there, asked for on another page.
    var wants: Subject?
    private(set) var recent: [Exam] = []
    /// The exam bank of the student's batches, or the batch it comes with. nil: not known yet.
    private(set) var bank: BankOverview?
    /// The free bank. Without banks in it, it is closed and nothing of it is shown.
    private(set) var free: FreeOverview?
    /// Asked for on another page.
    var opens: SitePlace?
    private(set) var trouble: SignInTrouble?
    @ObservationIgnored private(set) var door: Door
    @ObservationIgnored private var made: MadeUpExams?
    @ObservationIgnored private var round = 0
    @ObservationIgnored private let pictures: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 60; return c }()

    init() { door = { throw CancellationError() } }

    /// Papers whose photos are on their way: they go on while the student looks at something else.
    @ObservationIgnored private var sendings: [String: PaperSending] = [:]
    private static func folder(_ exam: String) -> URL { CoursesModel.pagesFolder.appending(path: "bank-\(exam)") }
    func sending(_ e: Exam) -> PaperSending {
        if let s = sendings[e.id], s.done == nil { return s }
        let door = door, s = PaperSending(e, server: .init(e.id, api: door), pages: AnswerPages(e.bank?.photos ?? [:], server: .init(at: API.bankPath(e.id), api: door), folder: Self.folder(e.id)))
        sendings[e.id] = s; return s
    }
    /// Pages of a paper that went to the teacher while the app was closed: how many never arrived.
    func lost(_ e: Exam) -> Int { sendings[e.id].map(\.lost) ?? AnswerPages.forget(Self.folder(e.id)) }
    func page(_ p: AnswerPage) async -> UIImage? {
        if let i = pictures.object(forKey: p.id as NSString) { return i }
        guard let d = try? await ask({ try await $0.bytes(of: p, token: $1) }), let i = await UIImage(data: d)?.byPreparingForDisplay() else { return nil }
        pictures.setObject(i, forKey: p.id as NSString); return i
    }

    /// Who is asking has changed: nothing of the last student stays.
    func enter(_ door: @escaping Door) { clear(); self.door = door }
    func enterMadeUp(language: AppLanguage) {
        let m = MadeUpExams(bangla: language == .bangla, free: UserDefaults.standard.bool(forKey: "free")), api = m.api(language: language.rawValue)
        clear(); made = m; door = { (api, "made-up") }
    }
    func clear() { round += 1; sendings.values.forEach { $0.leave() }; sendings = [:]; list = nil; counts = nil; boards = nil; wants = nil; recent = []; bank = nil; free = nil; trouble = nil; made = nil; pictures.removeAllObjects(); door = { throw CancellationError() } }

    /// The list at once; what stands under it when it comes. What was seen last stays while the internet is away.
    func load() async {
        let me = round
        do {
            let (api, token) = try await door()
            if list == nil, let l = try? await api.last().examList(token: token), me == round, l.running == nil { list = l }
            let l = try await api.examList(token: token)
            guard me == round else { return }
            list = l; trouble = nil
            async let c = try? api.retryCounts(token: token), b = try? api.leaderboards(token: token), h = try? api.examHistory(page: 1, token: token), k = try? api.bank(token: token), f = try? api.freeBank(token: token)
            let (counts, boards, history, bank, free) = await (c, b, h, k, f)
            guard me == round else { return }
            if let counts { self.counts = counts }; if let boards { self.boards = boards }; if let history { recent = history.rows }; if let bank { self.bank = bank }; if let free { self.free = free }
        } catch { if me == round { trouble = SignInTrouble(error, google: false) } }
    }

    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { let (api, token) = try await door(); return try await work(api, token) }

    func picture(_ p: ExamPicture) async -> UIImage? {
        if let i = pictures.object(forKey: p.id as NSString) { return i }
        guard let d = try? await ask({ try await $0.picture(p, token: $1) }), let i = UIImage(data: d) else { return nil }
        // Never larger than the screen can show at its largest.
        let k = min(1, 2400 / max(i.size.width * i.scale, i.size.height * i.scale, 1)), small = await i.byPreparingThumbnail(ofSize: CGSize(width: i.size.width * k, height: i.size.height * k)) ?? i
        pictures.setObject(small, forKey: p.id as NSString)
        return small
    }
}

/// One exam on the screen, from its rules to its marked paper.
@Observable
final class ExamDesk: Identifiable {
    enum Way: Equatable { case chapter(ExamChapter), retry(ExamRetry, count: Int), bank(BankChoice), going(String, ExamHome), past(String, ExamHome) }
    enum Stage { case rules, opening, sitting(ExamSitting), mustGet, closed, resting, stopped(SignInTrouble?), gone }
    let id = UUID(); let way: Way
    private(set) var stage: Stage
    private(set) var note: LocalizedStringResource?
    /// The student's own marks of a written exam, by question, as the page shows them.
    private(set) var marks: [String: [GivenMark?]] = [:]
    private(set) var markTrouble: SignInTrouble?
    private(set) var isMarking = false
    @ObservationIgnored private var safeMarks: [String: [GivenMark?]] = [:]
    @ObservationIgnored private var marking: Task<Void, Never>?
    /// A written set goes to a teacher; chosen before it starts.
    var toTeacher = false
    /// The photos of a paper for the teacher, and pages of it that never arrived.
    private(set) var sending: PaperSending?
    private(set) var lost = 0
    /// The best result before this exam, to say whether it is a new one.
    private(set) var bestBefore: Int?
    @ObservationIgnored let exams: ExamsModel
    @ObservationIgnored private var em: CGFloat = 0
    @ObservationIgnored private var drawing: Task<Void, Never>?

    init(_ way: Way, exams: ExamsModel) {
        self.way = way; self.exams = exams
        switch way { case .chapter(let c): bestBefore = c.best; stage = .rules; case .retry, .bank: stage = .rules; case .going, .past: stage = .opening }
    }
    /// The row it grows out of.
    var source: String? { switch way { case .chapter(let c): c.id; case .bank(let b): b.set ?? b.paper?.id ?? "mixed"; case .going: "going"; default: nil } }
    var home: ExamHome { switch way { case .chapter, .retry: .chapters; case .bank(let b): b.isFree ? .free : .bank; case .going(_, let h), .past(_, let h): h } }
    var sitting: ExamSitting? { if case .sitting(let s) = stage { s } else { nil } }

    /// An exam that runs already, or a past one, opens at once; a new one waits for the student's tap.
    func begin(em: CGFloat) async {
        self.em = em
        if case .opening = stage { await open() }
    }
    func open() async {
        stage = .opening
        do {
            let home = home, exam = try await exams.ask { api, token -> Exam in
                let begun: API.Started
                switch way {
                case .going(let id, _), .past(let id, _): return try await api.exam(id, of: home, token: token)
                case .bank(let b): begun = if b.isFree { try await api.startFree(b, token: token) } else if let s = b.set { try await api.startBank(set: s, toTeacher: toTeacher, token: token) } else { try await api.startBank(chapters: b.chapters, token: token) }
                case .chapter(let c): begun = try await api.startExam(chapter: c.id, token: token)
                case .retry(let r, _): begun = try await api.startRetry(r, token: token)
                }
                switch begun { case .new(let e): return e; case .alreadyRunning(let id): note = "You have an exam open already. Here it is."; return try await api.exam(id, of: home, token: token) }
            }
            // The first questions are ready to read when the paper appears; the others follow while the first is read.
            let isRich = home != .chapters, texts = exam.questions.map(\.texts)
            await Maths.shared.prepare(texts.prefix(2).flatMap(\.self), em: em, isRich: isRich)
            drawing = Task { [em] in for t in texts.dropFirst(2) { await Maths.shared.prepare(t, em: em, isRich: isRich); if Task.isCancelled { return } } }
            if bestBefore == nil, !isRich { bestBefore = exams.list?.chapters.first { $0.id == exam.chapter.id }?.best }
            safeMarks = Self.marks(of: exam); marks = safeMarks
            withAnimation(Motion.settle) { stage = .sitting(ExamSitting(exam, server: .init(api: exams.door, home: home))) }
        } catch let e as APIError where e.problem?.code == "needs_purchase" { stage = .mustGet
        } catch let e as APIError where e.problem?.code == "exam_bank_locked" { stage = .closed
        } catch let e as APIError where e.problem?.code == "free_bank_closed" { stage = .resting
        } catch let e as APIError where e.status == 404 {
            // A closed free bank answers as if it were not there.
            if home == .free { await exams.load() }
            stage = home == .free && exams.free?.isOpen != true ? .resting : .gone
        } catch { stage = .stopped(SignInTrouble(error, google: false)) }
    }
    func leave() { drawing?.cancel(); sitting?.leave(); Task { [exams] in await exams.load() } }
    func bookmark(_ q: ExamQuestion, _ on: Bool) {
        sitting?.bookmarked(q.id, on)
        Task { do { try await exams.ask { try await $0.bookmark(q.id, on, of: q.home, token: $1) } } catch { sitting?.bookmarked(q.id, !on) } }
    }

    /// After handing in, or when a past paper is opened again.
    func follow() async {
        guard let sitting, let b = sitting.exam.bank, b.isForTeacher else { return }
        guard b.waitsForPhotos else { if b.isWithTeacher { lost = exams.lost(sitting.exam) }; return }
        let s = exams.sending(sitting.exam); sending = s
        while s.done == nil { do { try await Task.sleep(for: .milliseconds(200)) } catch { return } }
        guard let e = s.done else { return }
        safeMarks = Self.marks(of: e); marks = safeMarks
        withAnimation(Motion.settle) { lost = s.lost; sending = nil; sitting.follow(e) }
        await exams.load()
    }

    private static func marks(of e: Exam) -> [String: [GivenMark?]] { e.bank?.isWritten == true ? Dictionary(uniqueKeysWithValues: e.questions.map { ($0.id, $0.parts.map(\.given)) }) : [:] }
    /// One after the other, so an earlier mark never lands over a later one; a mark that does not arrive goes back to what the server has.
    func mark(_ question: String, part: Int, _ value: GivenMark?) {
        guard let sitting, let asked = sitting.exam.questions.first(where: { $0.id == question }), var row = marks[question], row.indices.contains(part) else { return }
        row[part] = value; marks[question] = row; markTrouble = nil; isMarking = true
        let before = marking, exam = sitting.exam.id, new = row
        marking = Task {
            await before?.value
            do { _ = try await exams.ask { try await $0.mark(exam, asked, new, token: $1) }; safeMarks[question] = new } catch {
                if marks[question] == new { marks[question] = safeMarks[question] ?? new.map { _ in nil } }
                markTrouble = SignInTrouble(error, google: false)
            }
            isMarking = !marks.allSatisfy { safeMarks[$0.key] == $0.value }
        }
    }
}
