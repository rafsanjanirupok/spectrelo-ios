import Foundation
import Observation

/// A written set for a teacher after it was handed in: some minutes for the photos of its pages, then it is sent, by the student or
/// when the time is over. The website's rules (web/src/features/exambank/TeacherPaper.tsx).
@MainActor @Observable
public final class PaperSending {
    public struct Server: Sendable {
        public var send: @Sendable (_ isTimed: Bool) async throws -> Exam
        public var read: @Sendable () async throws -> Exam
        public init(send: @escaping @Sendable (Bool) async throws -> Exam, read: @escaping @Sendable () async throws -> Exam) { self.send = send; self.read = read }
        public init(_ exam: String, api: @escaping @Sendable () async throws -> (API, String)) {
            self.init(send: { let (a, t) = try await api(); return try await a.sendPaper(exam, isTimed: $0, token: t) }, read: { let (a, t) = try await api(); return try await a.exam(exam, of: .bank, token: t) })
        }
    }
    public enum Notice: Equatable, Sendable { case someMissing, notSent(APIError?) }

    public let pages: AnswerPages
    public private(set) var clock: ExamClock
    public private(set) var isSending = false
    public private(set) var notice: Notice?
    /// The paper once it is with the teacher, or back with the student because no photo arrived.
    public private(set) var done: Exam?
    /// Pages that never arrived.
    public private(set) var lost = 0

    @ObservationIgnored private let server: Server
    @ObservationIgnored private let last: Duration
    @ObservationIgnored private let byHand: Duration
    @ObservationIgnored private let again: Duration
    @ObservationIgnored private var ending: Task<Void, Never>?
    @ObservationIgnored private var isTimeOver = false
    @ObservationIgnored private var isLeft = false

    /// `last`: the server still takes a page 30 seconds after zero; `again`: between two tries once the time is over.
    public init(_ exam: Exam, server: Server, pages: AnswerPages, last: Duration = .seconds(25), byHand: Duration = .seconds(15), again: Duration = .seconds(5)) {
        self.server = server; self.pages = pages; self.last = last; self.byHand = byHand; self.again = again; clock = Self.clock(exam); watch(clock.remaining())
    }
    private static func clock(_ e: Exam) -> ExamClock { ExamClock(deadline: e.bank?.photosUntil ?? .distantPast, now: e.now ?? .now, pausedAt: nil) }
    private func watch(_ wait: Duration) {
        ending?.cancel()
        ending = Task { [weak self] in try? await Task.sleep(for: wait, clock: .continuous); if !Task.isCancelled { self?.ending = nil; await self?.go(isTimed: true) } }
    }

    public func send() async { await go(isTimed: false) }
    private func go(isTimed: Bool) async {
        guard done == nil, !isLeft else { return }
        if isSending { isTimeOver = isTimeOver || isTimed; return }
        isSending = true; notice = nil
        await pages.settle(isTimed ? last : byHand)
        if !isTimed, !pages.missing.isEmpty { notice = .someMissing } else {
            do { take(try await server.send(isTimed)) } catch {
                let e = error as? APIError
                if !isTimed { notice = .notSent(e) } else if let s = e?.status, s < 500, let now = try? await server.read() { take(now) } else { watch(again) }
            }
        }
        isSending = false
        if isTimeOver, done == nil { isTimeOver = false; await go(isTimed: true) }
    }
    /// The server may have minutes or seconds left: this phone's clock was wrong, or a last page may still arrive.
    private func take(_ e: Exam) {
        guard !isLeft else { return }
        guard e.bank?.waitsForPhotos != true else { clock = Self.clock(e); pages.sync(e.bank?.photos ?? [:]); watch(max(clock.remaining(), again)); return }
        ending?.cancel(); isTimeOver = false; lost = pages.stop(); done = e
    }
    /// Another student signs in, or this one leaves.
    public func leave() { isLeft = true; ending?.cancel(); pages.stop() }
}
