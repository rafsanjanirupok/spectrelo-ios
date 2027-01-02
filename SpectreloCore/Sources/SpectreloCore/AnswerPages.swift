import Foundation
import Observation

/// The photographed pages of one sitting and their way to the server: one at a time, in order. After a lost connection it tries
/// again by itself, and a page sent twice is one page (its client id). What is not sent yet lies in a file, so that a phone that
/// closes the app while its camera is open loses nothing.
@MainActor @Observable
public final class AnswerPages {
    public struct Server: Sendable {
        public var add: @Sendable (Data, _ client: String, _ question: String) async throws -> AnswerPage
        public var remove: @Sendable (AnswerPage) async throws -> Void
        public var order: @Sendable (_ question: String, [String]) async throws -> Void
        public var look: @Sendable () async throws -> [String: [AnswerPage]]
        public init(add: @escaping @Sendable (Data, String, String) async throws -> AnswerPage, remove: @escaping @Sendable (AnswerPage) async throws -> Void, order: @escaping @Sendable (String, [String]) async throws -> Void, look: @escaping @Sendable () async throws -> [String: [AnswerPage]]) { self.add = add; self.remove = remove; self.order = order; self.look = look }
        public init(at sitting: String, api: @escaping @Sendable () async throws -> (API, String)) {
            self.init(add: { let (a, t) = try await api(); return try await a.add(page: $0, named: $1, to: $2, at: sitting, token: t) }, remove: { let (a, t) = try await api(); try await a.remove($0, token: t) },
                      order: { let (a, t) = try await api(); try await a.order(pages: $1, of: $0, at: sitting, token: t) }, look: { let (a, t) = try await api(); return try await a.pages(at: sitting, token: t) })
        }
    }
    public enum State: Equatable, Sendable { case waiting, sending, again, sent, refused(String?) }
    public struct Page: Identifiable, Equatable, Sendable { public let id: String, question: String; public var state: State, page: AnswerPage?
        public init(id: String, question: String, state: State, page: AnswerPage? = nil) { self.id = id; self.question = question; self.state = state; self.page = page } }
    public static let perAnswer = 8, perSitting = 40

    public private(set) var all: [Page]
    /// The server takes no more: the time is over, or the exam ended for everyone.
    public private(set) var isClosed = false
    /// The last thing that went wrong with removing or moving a page.
    public private(set) var trouble: APIError?
    public var missing: [Page] { all.filter { $0.state != .sent } }
    /// Something is still on its way: a page, or a new order.
    public var isPending: Bool { !moved.isEmpty || all.contains { onItsWay($0) } }

    @ObservationIgnored private let server: Server
    @ObservationIgnored private let folder: URL
    @ObservationIgnored private let pace: Duration
    @ObservationIgnored private var tried: Set<String> = []
    @ObservationIgnored private var removing: Set<String> = []
    @ObservationIgnored private var gone: Set<String> = []
    @ObservationIgnored private var moved: Set<String> = []
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var rest: Task<Void, Never>?
    @ObservationIgnored private var isOver = false

    public init(_ photos: [String: [AnswerPage]], server: Server, folder: URL, pace: Duration = .seconds(4)) {
        self.server = server; self.folder = folder; self.pace = pace
        all = photos.sorted { $0.key < $1.key }.flatMap { k, v in v.map { Page(id: $0.clientID, question: k, state: .sent, page: $0) } }
        let known = Set(all.map(\.id))
        for (id, question) in Self.list(folder) {
            if known.contains(id) { drop(id) } else if FileManager.default.fileExists(atPath: file(id).path()) { all.append(Page(id: id, question: question, state: .waiting)); tried.insert(id) }
        }
        write(); send()
    }
    private func onItsWay(_ p: Page) -> Bool { switch p.state { case .waiting, .sending, .again: true; default: false } }
    public func pages(of question: String) -> [Page] { all.filter { $0.question == question } }
    public func room(in question: String) -> Int { isOver || isClosed ? 0 : max(0, min(Self.perAnswer - pages(of: question).count, Self.perSitting - all.count)) }

    // MARK: On this phone

    private func file(_ id: String) -> URL { folder.appending(path: "\(id).jpg") }
    private static func list(_ folder: URL) -> [(String, String)] { ((try? JSONDecoder().decode([[String]].self, from: Data(contentsOf: folder.appending(path: "pages.json")))) ?? []).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil } }
    private func write() {
        let left = missing.map { [$0.id, $0.question] }
        if left.isEmpty { try? FileManager.default.removeItem(at: folder.appending(path: "pages.json")) } else if let d = try? JSONEncoder().encode(left) { try? d.write(to: folder.appending(path: "pages.json"), options: .atomic) }
    }
    private func drop(_ id: String) { try? FileManager.default.removeItem(at: file(id)) }
    /// The picture as it was taken, as long as the server does not have it.
    public func picture(_ p: Page) -> Data? { p.state == .sent ? nil : try? Data(contentsOf: file(p.id)) }

    // MARK: The student

    /// How many found no room, or could not be kept.
    @discardableResult public func add(_ jpegs: [Data], to question: String) -> Int {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var u = URLResourceValues(); u.isExcludedFromBackup = true; var f = folder; try? f.setResourceValues(u)
        var added = 0
        for d in jpegs.prefix(room(in: question)) {
            let id = UUID().uuidString.lowercased()
            #if os(iOS)
            guard (try? d.write(to: file(id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil else { continue }
            #else
            guard (try? d.write(to: file(id), options: .atomic)) != nil else { continue }
            #endif
            all.append(Page(id: id, question: question, state: .waiting)); added += 1
        }
        write(); send(); return jpegs.count - added
    }
    /// One place earlier or later within its answer.
    public func move(_ id: String, by: Int) {
        guard !isOver, let i = all.firstIndex(where: { $0.id == id }) else { return }
        let same = all.indices.filter { all[$0].question == all[i].question }, at = same.firstIndex(of: i)! + by
        guard same.indices.contains(at) else { return }
        moved.insert(all[i].question); all.swapAt(i, same[at]); write(); send()
    }
    public func remove(_ id: String) async {
        guard let p = all.first(where: { $0.id == id }), p.state != .sending, !removing.contains(id) else { return }
        removing.insert(id); trouble = nil; defer { removing.remove(id) }
        do {
            // Sent, but the answer was lost on the way: the teacher would see a page the student took out.
            var there = p.page
            if there == nil, tried.contains(id) { there = try await server.look().values.joined().first { $0.clientID == id } }
            if let there { try await server.remove(there); gone.insert(there.id) }
            all.removeAll { $0.id == id }; drop(id); write()
        } catch { fail(error); removing.remove(id); send() }
    }
    private func fail(_ e: any Error) { let e = e as? APIError; if e?.problem?.code == "attempt_closed" { isClosed = true }; trouble = e }

    /// Pages the server has and this phone does not know, sent from another device.
    public func sync(_ photos: [String: [AnswerPage]]) {
        let known = Set(all.map(\.id))
        for (q, rows) in photos { for p in rows where !known.contains(p.clientID) && !gone.contains(p.id) { all.append(Page(id: p.clientID, question: q, state: .sent, page: p)) } }
    }

    // MARK: Sending

    public func send() {
        rest?.cancel(); rest = nil
        guard going == nil, !isOver, !isClosed, isPending else { return }
        going = Task { [weak self] in
            let ok = await self?.drain() ?? true
            guard let self else { return }
            going = nil
            guard !isOver, !isClosed, isPending else { return }
            if ok { send() } else { rest = Task { [weak self, pace] in try? await Task.sleep(for: pace); if !Task.isCancelled { self?.rest = nil; self?.send() } } }
        }
    }
    private func put(_ id: String, _ s: State, _ p: AnswerPage? = nil) { if let i = all.firstIndex(where: { $0.id == id }) { all[i].state = s; if let p { all[i].page = p } } }
    private static func waits(_ e: any Error) -> Bool { guard let s = (e as? APIError)?.status else { return true }; return s >= 500 || s < 300 || [408, 419, 429].contains(s) }
    /// False: something did not go, and a pause is due.
    private func drain() async -> Bool {
        while !isOver, let p = all.first(where: { onItsWay($0) && !removing.contains($0.id) }) {
            guard let d = try? Data(contentsOf: file(p.id)) else { put(p.id, .refused(nil)); continue }
            put(p.id, .sending); tried.insert(p.id)
            do { let there = try await server.add(d, p.id, p.question); guard !isOver else { return true }; put(p.id, .sent, there); drop(p.id); write() } catch {
                if isOver { return true }
                if Self.waits(error) { put(p.id, .again); return false }
                let why = (error as? APIError)?.problem
                put(p.id, .refused(why?.title)); if why?.code == "attempt_closed" { isClosed = true; return true }
            }
        }
        for q in moved {
            let ids = pages(of: q).compactMap { $0.page?.id }; moved.remove(q)
            do { if !ids.isEmpty { try await server.order(q, ids) } } catch {
                if isOver { return true }
                if Self.waits(error) { moved.insert(q); return false }
                // Another device added or removed a page of this answer: what is there now counts.
                if (error as? APIError)?.problem?.code == "photos_changed", let now = try? await server.look() { all.removeAll { $0.state == .sent }; let left = all; all = []; sync(now); all += left }
                fail(error)
            }
        }
        return !all.contains { $0.state == .again }
    }
    /// Waits until the server has everything, or the time is over.
    @discardableResult public func settle(_ most: Duration) async -> Bool {
        let end = ContinuousClock.now + most
        while isPending, !isOver, !isClosed, ContinuousClock.now < end { send(); try? await Task.sleep(for: .milliseconds(100)) }
        return !isPending
    }
    /// Pages of a sitting that ended while the app was closed never arrived: how many. Nothing of them stays.
    public static func forget(_ folder: URL) -> Int { let n = list(folder).count; try? FileManager.default.removeItem(at: folder); return n }
    /// The sitting is over: nothing more is sent, and nothing of it stays on this phone. Says how many never arrived.
    @discardableResult public func stop() -> Int {
        guard !isOver else { return 0 }
        isOver = true; going?.cancel(); rest?.cancel(); moved = []; let lost = missing.count
        all.removeAll { $0.state != .sent }; try? FileManager.default.removeItem(at: folder); return lost
    }
}
