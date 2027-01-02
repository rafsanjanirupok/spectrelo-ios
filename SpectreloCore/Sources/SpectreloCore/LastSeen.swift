import CryptoKit
import Foundation

/// What the server said last time about the student's own lists, so a page opens with it and not with an empty wait.
/// Only lists of names and progress: never the pages of a book, the questions of an exam or anything an AI wrote.
/// It belongs to one sign-in, lies in the part of the phone that is never backed up, and goes at signing out.
public final class LastSeen: @unchecked Sendable {
    public static let shared = LastSeen(URL.cachesDirectory.appending(path: "last-seen"))
    /// Longer than this nothing is worth showing.
    static let days = 14.0, largest = 600_000
    private let folder: URL, lock = NSLock(), now: @Sendable () -> Date
    public init(_ folder: URL, now: @escaping @Sendable () -> Date = { .now }) { self.folder = folder; self.now = now }

    /// The pages whose lists are kept, by the shape of their address; `*` is one id.
    private static let kept = ["me/learning", "me/batches/*", "spaces", "spaces/*/lessons", "spaces/*/exams", "spaces/*/files", "spaces/*/notices", "spaces/*/questions", "spaces/*/polls", "spaces/*/routine", "spaces/*/live", "spaces/*/syllabi", "spaces/*/attendance", "live/soon", "live/upcoming", "notices/recent", "courses", "courses/*/topics", "chapter-exams", "chapter-exams/history", "practice-sessions", "review/summary", "mock-exams", "sources", "grades", "questions/tags"].map { $0.split(separator: "/") }
    static func keeps(_ r: URLRequest) -> Bool {
        guard r.httpMethod == "GET", r.value(forHTTPHeaderField: "Range") == nil, let u = r.url, let v = u.path().range(of: "/api/v1/") else { return false }
        let p = u.path()[v.upperBound...].split(separator: "/")
        return kept.contains { k in k.count == p.count && zip(k, p).allSatisfy { $0 == "*" || $0 == $1 } }
    }
    /// The sign-in is part of the name, so another account on this phone never finds it.
    private func file(_ r: URLRequest) -> URL {
        let who = r.value(forHTTPHeaderField: "Authorization") ?? "", what = (r.url?.absoluteString ?? "") + "|" + (r.value(forHTTPHeaderField: "Accept-Language") ?? "")
        return folder.appending(path: SHA256.hash(data: Data((who + "|" + what).utf8)).map { String(format: "%02x", $0) }.joined())
    }
    func keep(_ d: Data, for r: URLRequest) {
        guard d.count <= Self.largest else { return }
        lock.withLock { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? d.write(to: file(r), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
    }
    func find(_ r: URLRequest) -> Data? {
        lock.withLock {
            let f = file(r); guard let at = try? f.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate else { return nil }
            guard now().timeIntervalSince(at) < Self.days * 86_400 else { try? FileManager.default.removeItem(at: f); return nil }
            return try? Data(contentsOf: f)
        }
    }
    func forget(_ r: URLRequest) { lock.withLock { try? FileManager.default.removeItem(at: file(r)) } }
    public func clear() { lock.withLock { try? FileManager.default.removeItem(at: folder) } }

    /// The network, and what it says about a list is kept. A list that is closed to the student now is forgotten.
    public func over(_ network: @escaping Transport) -> Transport {
        { r in
            let (d, s) = try await network(r)
            if Self.keeps(r) { if s == 200 { self.keep(d, for: r) } else if (400..<500).contains(s), s != 429 { self.forget(r) } }
            return (d, s)
        }
    }
    struct Nothing: Error {}
}

extension API {
    /// Answers only with what was said last time, and asks nobody.
    public func last(_ kept: LastSeen = .shared) -> API {
        var a = self; a.transport = { r in guard LastSeen.keeps(r), let d = kept.find(r) else { throw LastSeen.Nothing() }; return (d, 200) }; a.isLast = true; return a
    }
}
extension Error {
    /// The server itself says that this is not the student's, or not any more: an older answer must not stay on the screen.
    public var closesDoor: Bool { guard let e = self as? APIError, case .refused(let s, _) = e else { return false }; return [401, 403, 404, 410].contains(s) }
}
