import Foundation
import Observation

/// An exam while the student sits it: the picks, each saved at once; the clock; pausing and handing in. It follows the website's
/// rules (web/src/features/chapterexams: useAnswers, ExamRun), so a weak connection loses nothing.
@MainActor @Observable
public final class ExamSitting {
    /// What goes to the server. The app gives the real ones, tests and pictures their own.
    public struct Server: Sendable {
        public var read: @Sendable (String) async throws -> Exam
        public var save: @Sendable (_ exam: String, _ question: String, _ answer: Int?, _ seconds: [String: Int]) async throws -> Void
        public var pause: @Sendable (String, [String: Int?], _ seconds: [String: Int]) async throws -> Exam
        public var resume: @Sendable (String) async throws -> Exam
        public var handIn: @Sendable (_ exam: String, _ answers: [String: Int?], _ isTimed: Bool, _ seconds: [String: Int]) async throws -> Exam
        public init(read: @escaping @Sendable (String) async throws -> Exam, save: @escaping @Sendable (String, String, Int?, [String: Int]) async throws -> Void, pause: @escaping @Sendable (String, [String: Int?], [String: Int]) async throws -> Exam,
                    resume: @escaping @Sendable (String) async throws -> Exam, handIn: @escaping @Sendable (String, [String: Int?], Bool, [String: Int]) async throws -> Exam) { self.read = read; self.save = save; self.pause = pause; self.resume = resume; self.handIn = handIn }
        public init(api: @escaping @Sendable () async throws -> (API, String), home: ExamHome) {
            self.init(read: { let (a, t) = try await api(); return try await a.exam($0, of: home, token: t) }, save: { let (a, t) = try await api(); try await a.save(answer: $2, to: $1, in: $0, seconds: $3, of: home, token: t) },
                      pause: { let (a, t) = try await api(); return try await a.pause($0, answers: $1, seconds: $2, of: home, token: t) }, resume: { let (a, t) = try await api(); return try await a.resume($0, of: home, token: t) },
                      handIn: { let (a, t) = try await api(); return try await a.handIn($0, answers: $1, isTimed: $2, seconds: $3, of: home, token: t) })
        }
    }
    public enum Work: Equatable, Sendable { case none, sending, waitingForInternet, tryingAgain, pausing, resuming }
    public enum Notice: Equatable, Sendable { case timeOver, notHandedIn, notPaused, notResumed, refused(String) }

    public private(set) var exam: Exam { didSet { tick() } }
    public private(set) var clock: ExamClock
    public private(set) var picks: [String: Int]
    public private(set) var work = Work.none { didSet { tick() } }
    /// A pick has waited too long: the student is told, whether it failed or not.
    public private(set) var isLate = false
    public private(set) var notice: Notice?
    /// The exam is not theirs any more, or gone: nothing more can be done here.
    public private(set) var isGone = false
    public private(set) var later: Set<String> = []

    public var isPaused: Bool { exam.isRunning && exam.pausedAt != nil }
    public var answered: Int { exam.questions.count { picks[$0.id] != nil } }
    public var hasUnsaved: Bool { !waiting.isEmpty || !unsure.isEmpty }

    @ObservationIgnored private var times: QuestionTimes
    @ObservationIgnored private let server: Server
    @ObservationIgnored private let pace: Duration
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var waiting: [(question: String, answer: Int?)] = []
    /// A save that failed may still arrive after a newer one: handing in repeats the pick for these.
    @ObservationIgnored private var unsure: [String: Int?] = [:]
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var lateness: Task<Void, Never>?
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var isBusy = false
    @ObservationIgnored private var isOver = false
    @ObservationIgnored private var isLeft = false

    /// `pace`: between two tries; `patience`: until an unsaved pick is spoken of.
    public init(_ exam: Exam, server: Server, pace: Duration = .seconds(3), patience: Duration = .seconds(4)) {
        self.exam = exam; self.server = server; self.pace = pace; self.patience = patience; picks = exam.answers; times = QuestionTimes(exam.times)
        clock = Self.clock(exam); watch()
    }
    private static func clock(_ e: Exam) -> ExamClock { ExamClock(deadline: e.deadline, now: e.now ?? .now, pausedAt: e.pausedAt) }
    private func take(_ new: Exam) {
        exam = new; clock = Self.clock(new); times.keep(new.times)
        if !new.isRunning { picks = new.answers } else if waiting.isEmpty, unsure.isEmpty { picks = new.answers }
        watch()
    }
    /// Hands in by itself when the time is over.
    private func watch() {
        ending?.cancel(); ending = nil
        guard exam.isRunning, !isPaused, !isLeft else { return }
        ending = Task { [weak self, clock] in
            try? await Task.sleep(for: clock.remaining(), clock: .continuous)
            guard !Task.isCancelled else { return }
            await self?.timeIsOver()
        }
    }

    // MARK: Time for each question

    /// The question in front; nil when the app is not. A written one has no time: the writing happens on paper.
    public func look(at question: String?, now: ContinuousClock.Instant = .now) { times.show(exam.questions.contains { $0.id == question && !$0.options.isEmpty } ? question : nil, at: now) }
    public func touched(now: ContinuousClock.Instant = .now) { times.touch(at: now) }
    private func tick() { times.run(exam.isRunning && !isPaused && work == .none) }

    // MARK: Answers

    /// Tapping the picked option again takes it back.
    public func pick(_ option: Int, for q: ExamQuestion) {
        guard exam.isRunning, !isPaused, work == .none, q.options.indices.contains(option) else { return }
        let new = picks[q.id] == option ? nil : option
        picks[q.id] = new; later.remove(q.id); touched()
        if let i = waiting.firstIndex(where: { $0.question == q.id }) { waiting[i].answer = new } else { waiting.append((q.id, new)) }
        if unsure[q.id] != nil { unsure[q.id] = .some(new) }
        if lateness == nil { lateness = Task { [weak self, patience] in try? await Task.sleep(for: patience); if !Task.isCancelled { self?.isLate = true } } }
        drain()
    }
    public func putOff(_ q: ExamQuestion) { touched(); if later.remove(q.id) == nil { later.insert(q.id) } }

    private func drain() {
        guard saving == nil, !waiting.isEmpty, !isLeft else { return }
        saving = Task { [weak self] in
            while let self, !Task.isCancelled, let next = waiting.first {
                do {
                    try await server.save(exam.id, next.question, next.answer, times.totals())
                    if let i = waiting.firstIndex(where: { $0.question == next.question }), waiting[i].answer == next.answer { waiting.remove(at: i) }
                } catch {
                    if Task.isCancelled { break }
                    let e = error as? APIError
                    // Handed in elsewhere, its time is up, or no longer theirs: read it again instead of trying for ever.
                    if e?.problem?.code == "attempt_closed" || [401, 403, 404].contains(e?.status) { waiting = []; unsure = [:]; settled(); saving = nil; await readAgain(isClosed: true); return }
                    if let now = waiting.first(where: { $0.question == next.question }) { unsure[next.question] = .some(now.answer) }
                    isLate = true
                    try? await Task.sleep(for: pace)
                }
            }
            guard let self, !Task.isCancelled else { return }
            saving = nil
            if waiting.isEmpty { settled() } else { drain() }
        }
    }
    private func settled() { lateness?.cancel(); lateness = nil; isLate = false }
    private func hold() { saving?.cancel(); saving = nil }
    /// What handing in sends: only the picks the server has not confirmed, so an old phone cannot put back what was changed elsewhere.
    private var unsaved: [String: Int?] { var u = unsure; for w in waiting { u[w.question] = .some(w.answer) }; return u }

    // MARK: Pause, hand in

    @discardableResult public func pause() async -> Bool {
        guard exam.isRunning, !isPaused, begin(.pausing) else { return isPaused }
        do { let new = try await server.pause(exam.id, unsaved, times.totals()); forget(); isBusy = false; work = .none; take(new); return true } catch {
            isBusy = false; work = .none
            if clock.remaining() == .zero { await timeIsOver(); return false } // the time ran out meanwhile, and its call was turned away
            if (error as? APIError)?.problem?.code == "attempt_closed" { await readAgain(isClosed: true); return false }
            notice = .notPaused; drain(); return false
        }
    }
    public func resume() async {
        guard isPaused, begin(.resuming) else { return }
        do { let new = try await server.resume(exam.id); isBusy = false; work = .none; take(new) } catch { isBusy = false; work = .none; notice = .notResumed; if [401, 403, 404].contains((error as? APIError)?.status) { isGone = true } }
    }
    public func handIn() async { await send(isTimed: false) }
    private func timeIsOver() async { isOver = true; await send(isTimed: true) }

    /// By hand, a failure gives the paper back. Once the time is over it is sent again until it lands; if the server says there is
    /// time left (this phone's clock jumped), the exam goes on by the server's clock.
    private func send(isTimed: Bool) async {
        guard exam.isRunning else { return }
        if work == .sending { return }
        guard begin(.sending) else { return }
        var isRefused = false
        while !isLeft {
            do {
                // Refused for good (an old app, say): stop sending, and read it until the server closes it by itself.
                let new = isRefused ? try await server.read(exam.id) : try await server.handIn(exam.id, unsaved, isOver, times.totals())
                if !new.isRunning { forget(); isBusy = false; work = .none; take(new); if isOver { notice = .timeOver }; return }
                if Self.clock(new).remaining() > .zero { giveBack(); exam = new; clock = Self.clock(new); watch(); return }
            } catch {
                let status = (error as? APIError)?.status
                if [401, 403, 404].contains(status) { isBusy = false; work = .none; isGone = true; return }
                if !isOver { notice = .notHandedIn; giveBack(); return }
                if !isRefused, let status, (400..<500).contains(status), ![408, 409, 419, 429].contains(status) { isRefused = true; notice = .refused((error as? APIError)?.problem?.words ?? "") }
                work = status == nil ? .waitingForInternet : .tryingAgain
            }
            try? await Task.sleep(for: pace)
        }
    }
    private func begin(_ w: Work) -> Bool { guard !isBusy else { return false }; isBusy = true; notice = nil; work = w; hold(); return true }
    private func giveBack() { isBusy = false; isOver = false; work = .none; drain() }
    private func forget() { waiting = []; unsure = [:]; settled() }

    /// Back in the app after a while, or after the phone's clock was set: the server's clock again. A failure leaves the paper as it is.
    public func readAgain(isClosed: Bool = false) async {
        guard !isBusy, exam.isRunning, !isLeft else { return }
        do {
            let new = try await server.read(exam.id)
            guard !isBusy, exam.isRunning else { return } // a slow answer from before the hand-in must not bring the paper back
            take(new)
        } catch { if isClosed, [401, 403, 404].contains((error as? APIError)?.status) { isGone = true } }
    }
    /// What became of a paper after it was handed in: sent to the teacher, or marked.
    public func follow(_ new: Exam) { if new.id == exam.id, !exam.isRunning, !new.isRunning { exam = new } }
    public func seen(_ n: Notice) { if notice == n { notice = nil } }
    public func bookmarked(_ id: String, _ on: Bool) { if let i = exam.questions.firstIndex(where: { $0.id == id }) { exam.questions[i].isBookmarked = on } }
    /// The student has left the screen. What is not saved yet is tried once more by the app before this.
    public func leave() { isLeft = true; times.show(nil); hold(); ending?.cancel(); lateness?.cancel() }
    /// Waits for the picks on their way, but not for ever.
    public func finishSaving(within limit: Duration = .seconds(5)) async {
        let end = ContinuousClock.now + limit
        while !waiting.isEmpty, !isLeft, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
    }
}
