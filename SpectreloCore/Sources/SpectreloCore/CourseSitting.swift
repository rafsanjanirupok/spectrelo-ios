import Foundation
import Observation

/// A course exam while the student sits it, by the website's rules (web/src/features/exams/ExamPlayer): every answer is saved as it is
/// given; the clock does not stop; when the writing time ends some exams leave minutes only for photos of handwritten pages; and
/// the server hands in by itself what this phone does not.
@MainActor @Observable
public final class CourseSitting {
    public struct Server: Sendable {
        public var read: @Sendable () async throws -> CoursePaper
        public var save: @Sendable (CourseAnswer, CourseQuestion, _ seconds: [String: Int]) async throws -> Void
        public var handIn: @Sendable (_ seconds: [String: Int]) async throws -> CoursePaper
        public init(read: @escaping @Sendable () async throws -> CoursePaper, save: @escaping @Sendable (CourseAnswer, CourseQuestion, [String: Int]) async throws -> Void, handIn: @escaping @Sendable ([String: Int]) async throws -> CoursePaper) { self.read = read; self.save = save; self.handIn = handIn }
        public init(_ e: CourseExam, _ paper: String, api: @escaping @Sendable () async throws -> (API, String)) {
            self.init(read: { let (a, t) = try await api(); return try await a.coursePaper(paper, of: e, token: t) }, save: { let (a, t) = try await api(); try await a.save($0, to: $1, in: paper, seconds: $2, of: e, token: t) },
                      handIn: { let (a, t) = try await api(); return try await a.handIn(paper, seconds: $0, of: e, token: t) })
        }
    }
    /// How long things take; tests make it short.
    public struct Pace: Sendable {
        public var again: Duration, typing: Duration, lastPages: Duration, byHand: Duration, serverHandsIn: Duration
        public init(again: Duration = .seconds(3), typing: Duration = .milliseconds(800), lastPages: Duration = .seconds(25), byHand: Duration = .seconds(15), serverHandsIn: Duration = .seconds(36)) { self.again = again; self.typing = typing; self.lastPages = lastPages; self.byHand = byHand; self.serverHandsIn = serverHandsIn }
    }
    public enum Work: Equatable, Sendable { case none, sending, lastPhotos, waitingForInternet }
    public enum Notice: Equatable, Sendable { case notSaved, textLate, closed, timeOver, notHandedIn, refused(String?) }
    public enum Saving: Equatable, Sendable { case none, saving, saved, again }

    public private(set) var paper: CoursePaper { didSet { tick() } }
    public private(set) var answers: [String: CourseAnswer]
    public private(set) var clock: ExamClock?
    public private(set) var photoClock: ExamClock?
    /// The writing is over: only photos now.
    public private(set) var isPhotosOnly = false { didSet { tick() } }
    public private(set) var work = Work.none { didSet { tick() } }
    public private(set) var saving = Saving.none
    public private(set) var isGone = false
    /// Pages that never arrived, said once the sitting is over.
    public private(set) var lost = 0
    public var notice: Notice?
    public let pages: AnswerPages

    @ObservationIgnored private var times: QuestionTimes
    @ObservationIgnored private let server: Server
    @ObservationIgnored private let pace: Pace
    @ObservationIgnored private var waiting: [(question: CourseQuestion, answer: CourseAnswer)] = []
    @ObservationIgnored private var drainer: Task<Void, Never>?
    @ObservationIgnored private var typing: Task<Void, Never>?
    @ObservationIgnored private var watcher: Task<Void, Never>?
    @ObservationIgnored private var isLeft = false

    public init(_ paper: CoursePaper, server: Server, pages: AnswerPages, pace: Pace = Pace()) {
        self.paper = paper; self.server = server; self.pages = pages; self.pace = pace; answers = paper.answers; times = QuestionTimes(paper.times)
        setClocks(); watch()
    }
    public var isRunning: Bool { paper.isRunning && !isGone }
    public func isAnswered(_ q: CourseQuestion) -> Bool { !(answers[q.id]?.isEmpty ?? true) || q.kind == .written && !pages.pages(of: q.id).isEmpty }
    public var answered: Int { paper.questions.count(where: isAnswered) }
    public var hasUnsaved: Bool { !waiting.isEmpty || saving == .saving }
    /// What the student sees running down.
    public var shown: ExamClock? { isPhotosOnly ? photoClock : clock }

    private func setClocks() {
        let now = paper.now ?? .now
        clock = paper.deadline.map { ExamClock(deadline: $0, now: now, pausedAt: nil) }; photoClock = paper.photosUntil.map { ExamClock(deadline: $0, now: now, pausedAt: nil) }
        isPhotosOnly = paper.isRunning && photoClock != nil && clock?.remaining() == .zero
    }
    private func take(_ new: CoursePaper) {
        paper = new; setClocks(); times.keep(new.times)
        if new.isRunning { pages.sync(new.photos) } else { waiting = []; typing?.cancel(); saving = .none; answers = new.answers; lost += pages.stop(); watcher?.cancel(); work = .none }
    }

    // MARK: Time for each question

    /// The question in front; nil when the app is not, or the page is closed. A written one has no time.
    public func look(at question: String?, now: ContinuousClock.Instant = .now) { times.show(paper.questions.contains { $0.id == question && $0.kind != .written } ? question : nil, at: now) }
    public func touched(now: ContinuousClock.Instant = .now) { times.touch(at: now) }
    private func tick() { times.run(paper.isRunning && !isPhotosOnly && work == .none) }

    // MARK: Answers

    public func choose(_ option: String, in q: CourseQuestion) {
        guard isRunning, !isPhotosOnly, work == .none, q.options.contains(where: { $0.id == option }) else { return }
        var s = answers[q.id]?.selected ?? []; touched()
        if let i = s.firstIndex(of: option) { s.remove(at: i) } else if q.kind == .several { s.append(option) } else { s = [option] }
        answers[q.id] = CourseAnswer(selected: s); put(q); drain()
    }
    public func write(_ text: String, in q: CourseQuestion) {
        guard isRunning, !isPhotosOnly, work == .none, q.kind == .written, answers[q.id]?.text ?? "" != text else { return }
        answers[q.id] = CourseAnswer(text: String(text.prefix(5000))); put(q); typing?.cancel()
        typing = Task { [weak self, pace] in try? await Task.sleep(for: pace.typing); if !Task.isCancelled { self?.drain() } }
    }
    private func put(_ q: CourseQuestion) {
        let a = answers[q.id] ?? CourseAnswer()
        if let i = waiting.firstIndex(where: { $0.question.id == q.id }) { waiting[i].answer = a } else { waiting.append((q, a)) }
    }
    private func drain() {
        guard drainer == nil, !waiting.isEmpty else { return }
        drainer = Task { [weak self] in await self?.saveAll(); self?.drainer = nil; if self?.waiting.isEmpty == false { self?.drain() } }
    }
    private func saveAll() async {
        while let next = waiting.first, isRunning {
            saving = .saving
            do {
                try await server.save(next.answer, next.question, times.totals())
                if let i = waiting.firstIndex(where: { $0.question.id == next.question.id }), waiting[i].answer == next.answer { waiting.remove(at: i) }
                if waiting.isEmpty { saving = .saved }
            } catch {
                let e = error as? APIError, isClosed = e?.problem?.code == "attempt_closed"
                if isClosed || [401, 403, 404, 410].contains(e?.status) {
                    waiting = []; saving = .none; let had = paper.photosUntil != nil
                    if let new = try? await server.read() { take(new); if new.isRunning { notice = had && isClosed ? .textLate : .refused(e?.problem?.title) } else { notice = .closed } } else if !isClosed { isGone = true; watcher?.cancel() }
                    return
                }
                if e?.status == 422 { waiting.removeAll { $0.question.id == next.question.id && $0.answer == next.answer }; notice = .refused(e?.problem?.title); saving = .none; continue }
                saving = .again; try? await Task.sleep(for: pace.again)
            }
        }
    }
    /// Sends what waits, but not for ever.
    @discardableResult public func flush(_ most: Duration = .seconds(4)) async -> Bool {
        typing?.cancel(); drain(); let end = ContinuousClock.now + most
        while hasUnsaved, ContinuousClock.now < end { try? await Task.sleep(for: .milliseconds(50)) }
        return !hasUnsaved
    }

    // MARK: Handing in

    public enum HandIn: Equatable, Sendable { case done, notSaved, missing, failed }
    /// By hand: never with an answer unsaved, and without a missing page only when the student said so.
    public func handIn(withoutPages: Bool = false) async -> HandIn {
        guard isRunning, work == .none else { return .failed }
        work = .sending; notice = nil; defer { if work == .sending { work = .none } }
        guard await flush() else { notice = .notSaved; return .notSaved }
        guard isRunning else { return .done }
        if !withoutPages {
            await pages.settle(pace.byHand); if !pages.missing.isEmpty { return .missing }
            if pages.isPending { notice = .notSaved; return .notSaved }
        }
        do { take(try await server.handIn(times.totals())); return .done } catch { if await readAgain(), !isRunning { return .done }; notice = .notHandedIn; return .failed }
    }

    /// Follows the clock: the end of the writing, then the end of the photos.
    private func watch() {
        watcher?.cancel(); guard isRunning, !isLeft else { return }
        watcher = Task { [weak self] in
            while let self, isRunning, !isLeft, !Task.isCancelled {
                guard let left = (isPhotosOnly ? photoClock : clock)?.remaining() else { return }
                if left > .zero { try? await Task.sleep(for: left); continue }
                await timeIsUp()
            }
        }
    }
    private func timeIsUp() async {
        let deadline = paper.deadline, hasPhotos = paper.photosUntil != nil
        // The last words go inside the server's few seconds of grace.
        if !isPhotosOnly { await flush() }
        if hasPhotos, !isPhotosOnly { if await !readAgain() { isPhotosOnly = true }; return }
        while work == .sending { try? await Task.sleep(for: .milliseconds(100)) }
        guard isRunning else { return }
        work = hasPhotos ? .lastPhotos : .sending
        let zero = ContinuousClock.now
        await pages.settle(hasPhotos ? pace.lastPages : .seconds(3))
        // Another phone of this student may still be sending its last page, so with photos the server ends it, not this one.
        if hasPhotos { while ContinuousClock.now - zero < pace.serverHandsIn, isRunning, !Task.isCancelled { try? await Task.sleep(for: min(pace.again, pace.serverHandsIn)) } }
        while isRunning, !isLeft, !Task.isCancelled {
            if let new = try? await server.read() {
                if !new.isRunning { take(new); notice = .timeOver; return }
                if new.deadline != deadline { work = .none; take(new); return } // it closes later now
                do { take(try await server.handIn(times.totals())); notice = .timeOver; return } catch {}
            }
            work = .waitingForInternet; try? await Task.sleep(for: pace.again)
        }
    }
    /// What the server says now. False: it could not be asked.
    @discardableResult public func readAgain() async -> Bool {
        do { let new = try await server.read(), was = paper.deadline; take(new); if was != new.deadline { watch() }; if !new.isRunning { notice = notice ?? .closed }; return true } catch {
            if [401, 403, 404].contains((error as? APIError)?.status) { isGone = true; watcher?.cancel() }; return false
        }
    }
    /// The student leaves the page: the clock goes on, and what waits is still sent.
    public func leave() async { look(at: nil); await flush(); isLeft = true; watcher?.cancel() }
}
