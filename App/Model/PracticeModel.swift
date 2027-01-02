import SpectreloCore
import SwiftUI

/// The student's own questions and practising with them. A guest and the pictures get a made-up student who lives on the
/// phone and answers as the server does.
@Observable
final class PracticeModel {
    static let shared = PracticeModel()
    typealias Door = @Sendable () async throws -> (API, String)

    private(set) var courses = Loaded<[PlanCourse]>()
    private(set) var rows = Loaded<[PracticeRow]>()
    private(set) var review = Loaded<PracticeReview>()
    private(set) var mocks = Loaded<[MockRow]>()
    /// The mock exam that is being set up. It stays while the page is closed.
    var mock = MockSetup()
    private(set) var topics: [String: [PlanTask.Topic]] = [:]
    private(set) var isMadeUp = false
    /// Goes up with everything that changes the lists.
    private(set) var changes = 0
    /// The question that was deleted last: it can be taken back while this stands.
    private(set) var deleted: OwnQuestion?

    /// Answers and questions that are being written, by their place. They survive an error, going back and a restart.
    private struct Written: Codable { var answers: [String: PracticeResponse] = [:], questions: [String: OwnQuestionDraft] = [:], mocks: [String: [String: MockPatch]]? = nil }
    @ObservationIgnored private var written = Written()
    /// Sent, and the answer got lost: which questions stood there before.
    @ObservationIgnored private var unsure: [String: Set<String>] = [:]
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private(set) var round = 0
    @ObservationIgnored private var key: String?
    @ObservationIgnored private var owner: String?
    @ObservationIgnored private(set) var zone = TimeZone.current

    /// Every page calls this before it loads: which account and language it speaks for.
    func follow(_ m: AppModel) {
        let k = LearningModel.key(m); guard k != key else { return }
        clear(); key = k; zone = m.zone
        if m.isDemo || m.saved == nil {
            let l = m.language.rawValue, api = MadeUpPractice(language: l, isEmpty: UserDefaults.standard.string(forKey: "student") != nil).api(language: l)
            isMadeUp = true; door = { (api, "made-up") }
        } else {
            let exams = m.exams; door = { try await exams.ask { ($0, $1) } }; owner = m.saved?.user.id
            written = UserDefaults.standard.data(forKey: place).flatMap { try? JSONDecoder().decode(Written.self, from: $0) } ?? Written()
        }
    }
    func clear() {
        round += 1; key = nil; owner = nil; isMadeUp = false; courses = .init(); rows = .init(); review = .init(); mocks = .init(); mock = MockSetup(); topics = [:]; deleted = nil; written = Written(); unsure = [:]; door = { throw CancellationError() }
    }
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T {
        let me = round, (api, token) = try await door(), a = try await work(api, token)
        guard me == round else { throw CancellationError() } // an answer for an account that is gone
        return a
    }
    func changed() { changes += 1 }

    func load() async {
        if courses.value == nil, let v = try? await ask({ try await $0.last().practiceCourses(token: $1) }) { courses.take(v) }
        if rows.value == nil, let v = try? await ask({ try await $0.last().practiceRows(token: $1) }) { rows.take(v) }
        do { courses.take(try await ask { try await $0.practiceCourses(token: $1) }) } catch { courses.fail(error) }
        do { rows.take(try await ask { try await $0.practiceRows(token: $1) }) } catch { rows.fail(error) }
        do { review.take(try await ask { try await $0.practiceReview(token: $1) }) } catch { review.fail(error) }
    }
    func loadCourses() async { do { courses.take(try await ask { try await $0.practiceCourses(token: $1) }) } catch { courses.fail(error) } }
    func loadTopics(of course: String?) async {
        guard let course, topics[course] == nil, let t = try? await ask({ try await $0.practiceTopics(of: course, token: $1) }) else { return }
        topics[course] = t
    }
    /// The subjects that are in use, in the order of the server.
    var inUse: [PlanCourse] { (courses.value ?? []).filter { !$0.isArchived } }
    var questions: Int { inUse.reduce(0) { $0 + $1.questions } }

    func discard(_ id: String) async throws { try await ask { try await $0.discardPractice(id, token: $1) }; changed() }

    // MARK: What is being written

    private var place: String { "practice-written-\(owner ?? "")" }
    private func store() { if owner != nil { UserDefaults.standard.set(try? JSONEncoder().encode(written), forKey: place) } }
    func answer(at place: String) -> PracticeResponse? { written.answers[place] }
    func keep(_ r: PracticeResponse?, at place: String) { if written.answers[place] != r { written.answers[place] = r; store() } }
    func forgetAnswers(of session: String) { let old = written.answers.count; written.answers = written.answers.filter { !$0.key.hasPrefix(session + " ") }; if old != written.answers.count { store() } }
    func draft(at place: String) -> OwnQuestionDraft? { written.questions[place] }
    func keep(_ d: OwnQuestionDraft?, at place: String) { if written.questions[place] != d { written.questions[place] = d; store() } }

    /// Answers of a mock exam the server has not taken yet.
    func unsent(of mock: String) -> [String: MockPatch] { written.mocks?[mock] ?? [:] }
    func keep(_ p: [String: MockPatch], of mock: String) {
        guard unsent(of: mock) != p else { return }
        var all = written.mocks ?? [:]; all[mock] = p.isEmpty ? nil : p; written.mocks = all; store()
    }
    func loadMocks() async { do { mocks.take(try await ask { try await $0.mocks(token: $1) }) } catch { mocks.fail(error) } }

    // MARK: The bank

    /// A new question has no id of its own: after a lost answer it is looked for first, so it never stands there twice.
    @discardableResult func save(_ d: OwnQuestionDraft) async throws -> OwnQuestion {
        let place = d.place
        if d.id == nil {
            let search = OwnQuestionFilter(course: d.course, status: .all), there = try await ask { try await $0.ownQuestions(search, token: $1) }
            if let before = unsure[place], let mine = there.first(where: { !before.contains($0.id) && $0.type == d.kind.rawValue && $0.stem == d.cleanStem }) { unsure[place] = nil; keep(nil as OwnQuestionDraft?, at: place); changed(); return mine }
            if unsure[place] == nil { unsure[place] = Set(there.map(\.id)) }
        }
        let q = try await ask { try await $0.saveQuestion(d, token: $1) }
        unsure[place] = nil; keep(nil as OwnQuestionDraft?, at: place); changed(); return q
    }
    func delete(_ q: OwnQuestion) async throws { try await ask { try await $0.deleteQuestion(q.id, token: $1) }; deleted = q; changed() }
    func takeBack() async throws { guard let q = deleted else { return }; try await ask { try await $0.restoreQuestion(q.id, token: $1) }; if deleted?.id == q.id { deleted = nil }; changed() }
    func forgetDeleted() { deleted = nil }
}

/// One session on the screen, from the first question to the end page.
@Observable
final class PracticeDesk {
    /// How it begins: with one that is there, or a new one made by the server.
    enum Way: Hashable { case open(String), new(PracticeSetup), review(beforeExam: Bool, anyway: Bool) }
    let way: Way
    private(set) var run: PracticeRun?
    /// Why the session did not open.
    private(set) var trouble: SignInTrouble?
    /// Why the last answer is not with the server. It is still here.
    private(set) var sendTrouble: SignInTrouble?
    private(set) var isSending = false
    private(set) var isShowing = false
    /// A question that is no longer there was passed over.
    private(set) var hasSkipped = false
    /// What is picked and written, by question.
    private(set) var given: [String: PracticeResponse] = [:]
    @ObservationIgnored private var id: String?
    @ObservationIgnored private var waiting: PracticeAnswer?
    @ObservationIgnored private var seen: [String: Date] = [:]
    @ObservationIgnored private var stopped: [String: Date] = [:]
    @ObservationIgnored private var hasFinished = false
    init(_ way: Way) { self.way = way; if case .open(let i) = way { id = i } }
    private var model: PracticeModel { .shared }

    func open() async {
        guard run == nil else { return }
        trouble = nil
        do {
            if id == nil {
                switch way {
                case .open(let i): id = i
                case .new(let s): id = try await model.ask { try await $0.startPractice(s, token: $1) }
                case .review(let e, let a): id = try await model.ask { try await $0.startReview(beforeExam: e, anyway: a, token: $1) }
                }
                model.changed()
            }
            guard let id else { return }
            let r = PracticeRun(try await model.ask { try await $0.practice(id, token: $1) })
            for x in r.session.items { given[x.id] = x.attempt?.response ?? model.answer(at: place(x.id)) ?? PracticeResponse() }
            hasFinished = r.session.isDone; run = r; arrive()
        } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
    private func place(_ q: String) -> String { "\(id ?? "") \(q)" }
    /// A question came on the screen, or the end did.
    private func arrive() {
        guard let run else { return }
        sendTrouble = nil
        if let x = run.item {
            if seen[x.id] == nil { seen[x.id] = .now }
            if x.wasShown, !x.isOpen, x.question.isMarked { Task { await show() } } // seen before a break: it is counted as seen already
        } else if !hasFinished, let id {
            hasFinished = true; model.forgetAnswers(of: id)
            Task { do { try await model.ask { try await $0.finishPractice(id, token: $1) } } catch { hasFinished = false }; model.changed() }
        }
    }
    func go(to i: Int) { guard run != nil, !isSending else { return }; waiting = nil; hasSkipped = false; run?.at = max(0, i); arrive() }
    func next() { go(to: (run?.at ?? 0) + 1) }
    func leave() { if (run?.answered ?? 0) > 0 { model.changed() } }

    func response(_ q: String) -> PracticeResponse { given[q] ?? PracticeResponse() }
    /// Changes what is given for the question on the screen; nothing once it is with the server.
    func give(_ change: (inout PracticeResponse) -> Void) {
        guard let x = run?.item, x.attempt == nil, !isSending else { return }
        var r = response(x.id); change(&r); given[x.id] = r; waiting = nil; model.keep(r.isEmpty ? nil : r, at: place(x.id))
    }
    /// When writing began, and how long it took once it is over.
    func began(_ q: String) -> Date { seen[q] ?? .now }
    func wrote(_ q: String) -> Int? { stopped[q].map { max(0, Int($0.timeIntervalSince(began(q)))) } }

    func show() async {
        guard let x = run?.item, let id, !x.isOpen, !isShowing else { return }
        isShowing = true; sendTrouble = nil; if stopped[x.id] == nil { stopped[x.id] = .now }
        do { let k = try await model.ask { try await $0.showKey(of: x.id, in: id, token: $1) }; run?.show(k, for: x.id) } catch { sendTrouble = SignInTrouble(error, google: false) }
        isShowing = false
    }
    func rate(_ r: PracticeRating) async {
        guard let x = run?.item, x.attempt == nil else { return }
        let took = wrote(x.id); give { $0.rating = r; if x.question.kind == .written { $0.seconds = took } }
        await send()
    }
    /// Sent again after a failure it is the same answer, not a second one.
    func send() async {
        guard let x = run?.item, x.attempt == nil, let id, !isSending else { return }
        let r = response(x.id); guard r.answers(x.question) else { return }
        let a = waiting?.question.id == x.id ? waiting! : PracticeAnswer(session: id, question: x.question, response: r, shown: seen[x.id] ?? .now, zone: model.zone)
        waiting = a; isSending = true; sendTrouble = nil
        do {
            let o = try await model.ask { try await $0.send(a, token: $1) }
            isSending = false; waiting = nil; model.keep(nil as PracticeResponse?, at: place(x.id))
            if o.attempt != nil { run?.take(o, for: x.id) } else { next(); hasSkipped = true }
        } catch { isSending = false; sendTrouble = SignInTrouble(error, google: false) }
    }
    func flag(_ q: OwnQuestion) async {
        let before = q.flaggedAt, on = before == nil
        run?.flag(on ? "now" : nil, for: q.id)
        do { let at = try await model.ask { try await $0.flag(q.id, on, token: $1) }; run?.flag(at, for: q.id) } catch { run?.flag(before, for: q.id); sendTrouble = SignInTrouble(error, google: false) }
    }
}

/// One mock exam on the screen: its rules, the paper against the server's clock, a break, and the result.
@Observable
final class MockDesk {
    enum Saving { case idle, saving, saved, waiting }
    let id: String
    private(set) var exam: MockExam?
    private(set) var result: MockResult?
    /// Why the exam or its result did not open.
    private(set) var trouble: SignInTrouble?
    /// Why starting, going on or handing in did not work.
    private(set) var stepTrouble: SignInTrouble?
    private(set) var saving = Saving.idle
    private(set) var isBusy = false
    /// The time is over; the last answers are on their way.
    private(set) var isOver = false
    private(set) var at = 0
    @ObservationIgnored private var waiting: [String: MockPatch] = [:]
    @ObservationIgnored private var sender: Task<Void, Never>?
    @ObservationIgnored private var later: Task<Void, Never>?
    @ObservationIgnored private var since = Date.now
    @ObservationIgnored private var isAway = false
    @ObservationIgnored private var why: SignInTrouble?
    init(_ id: String) { self.id = id }
    private var model: PracticeModel { .shared }
    private var isRunning: Bool { exam?.row.status == .running && exam?.now?.isBreak != true }
    var item: MockItem? { guard let o = exam?.open, o.indices.contains(at) else { return nil }; return o[at] }

    func open() async {
        isAway = false; since = .now
        guard exam?.row.status != .submitted else { return }
        trouble = nil
        do {
            if exam == nil { waiting = model.unsent(of: id) } else { await flush() }
            take(try await look()); if !waiting.isEmpty { soon() }
        } catch { if !Task.isCancelled, exam == nil { trouble = SignInTrouble(error, google: false) } }
    }
    func loadResult() async {
        guard exam?.row.status == .submitted, result == nil else { return }
        trouble = nil; let id = id
        do { result = try await model.ask { try await $0.mockResult(id, token: $1) } } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
    private func look() async throws -> MockExam { let id = id; return try await model.ask { try await $0.mock(id, token: $1) } }
    private func step(_ s: API.MockStep) async throws -> MockExam { let id = id; return try await model.ask { try await $0.stepMock(id, s, token: $1) } }
    private func take(_ e: MockExam) {
        let old = exam, isNew = old?.row.status != e.row.status || old?.now?.part != e.now?.part || old?.now?.isBreak != e.now?.isBreak
        exam = e
        if e.row.status == .submitted { waiting = [:]; model.keep([:], of: id); isOver = false } else { for (q, p) in waiting { exam?.take(p, for: q) } }
        guard isNew else { return }
        at = exam?.open.firstIndex { $0.selected.isEmpty } ?? 0; since = .now; isOver = false
        if old != nil { model.changed() }
    }

    func begin() async {
        guard !isBusy else { return }; isBusy = true; stepTrouble = nil
        do { take(try await step(.start)) } catch { stepTrouble = SignInTrouble(error, google: false) }
        isBusy = false
    }
    /// Hands in, or ends the part that runs, or ends the break. The server's place is looked at first, so a lost answer never skips a break.
    func moveOn() async {
        guard !isBusy, let before = exam else { return }; isBusy = true; stepTrouble = nil; defer { isBusy = false }
        spend(); await flush()
        guard exam?.now == before.now, exam?.row.status == .running else { return } // time was over meanwhile
        if waiting.values.contains(where: \.hasAnswer) { stepTrouble = why; return } // nothing is handed in without them
        do {
            if before.isLastPart, before.now?.isBreak != true { take(try await step(.submit)); return }
            let now = try await look()
            if now.now?.part != before.now?.part || now.now?.isBreak != before.now?.isBreak { take(now) } else { take(try await step(.next)) }
        } catch { stepTrouble = SignInTrouble(error, google: false) }
    }
    /// Waits for the end of the part, the break or the exam. The page runs it anew for every clock.
    func watch() async {
        guard let c = exam?.clock, let e = exam else { return }
        let left = c.remaining()
        do { try await Task.sleep(for: left > .zero ? left : .seconds(2)) } catch { return } // the server gives a few seconds of grace
        let rests = e.now?.isBreak == true
        if !rests { isOver = true; spend(); await flush() }
        while !Task.isCancelled {
            do { take(try await (e.isLastPart && !rests ? step(.submit) : look())); return } catch { if !Task.isCancelled { stepTrouble = SignInTrouble(error, google: false) } }
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
        }
    }

    // MARK: Answers

    func give(_ change: (inout PracticeResponse) -> Void) {
        guard let i = item else { return }
        var r = PracticeResponse(selected: i.selected); change(&r); if r.selected != i.selected { put(MockPatch(selected: r.selected)) }
    }
    func flag() { if let i = item { put(MockPatch(isFlagged: !i.isFlagged)) } }
    func say(_ s: MockSure) { if let i = item { put(MockPatch(sure: .init(i.sure == s ? nil : s))) } }
    func go(to i: Int) { guard let n = exam?.open.count, (0..<n).contains(i) else { return }; spend(); at = i }
    private func put(_ p: MockPatch) {
        guard isRunning, !isBusy, !isOver, let q = item?.id else { return }
        exam?.take(p, for: q); waiting[q] = (waiting[q] ?? MockPatch()).followed(by: p); model.keep(waiting, of: id); soon()
    }
    /// The seconds this question was on the screen.
    private func spend() {
        let add = Int(Date.now.timeIntervalSince(since)); guard isRunning, add > 0, let i = item else { return }
        since = .now; let p = MockPatch(seconds: (i.seconds ?? 0) + add)
        exam?.take(p, for: i.id); waiting[i.id] = (waiting[i.id] ?? MockPatch()).followed(by: p); model.keep(waiting, of: id); soon()
    }
    func away() { spend(); isAway = true; Task { await flush() } }
    func back() { isAway = false; since = .now; if !waiting.isEmpty { soon() } }

    private func soon(after d: Duration = .milliseconds(250)) {
        later?.cancel()
        later = Task { do { try await Task.sleep(for: d) } catch { return }; await flush() }
    }
    /// One answer at a time, in the order of the server's reading.
    private func flush() async {
        while let s = sender { await s.value }
        guard !waiting.isEmpty else { return }
        let s = Task { await drain() }; sender = s; await s.value
    }
    private func drain() async {
        defer { sender = nil }
        let id = id
        while let next = waiting.first {
            let q = next.key, p = next.value
            waiting[q] = nil; saving = .saving
            do { try await model.ask { try await $0.saveMock(p, for: q, in: id, token: $1) }; model.keep(waiting, of: id) } catch {
                if error is CancellationError { return }
                if (error as? APIError)?.isMockClosed == true {
                    waiting = [:]; model.keep([:], of: id); saving = .idle
                    if let e = try? await look() { take(e) }
                    return
                }
                waiting[q] = p.followed(by: waiting[q] ?? MockPatch()); saving = .waiting; why = SignInTrouble(error, google: false)
                if !isAway { soon(after: .seconds(3)) }
                return
            }
        }
        saving = .saved; if why != nil { why = nil; stepTrouble = nil }
    }
}
