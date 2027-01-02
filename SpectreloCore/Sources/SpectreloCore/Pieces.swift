import Foundation

/// A file on the server, read where it is needed. Nothing is written to the phone.
///
/// Apple's PDF drawing asks for bytes and waits for them, so `read` blocks: call it only from a queue of one's own, never
/// from the main thread or a task.
public final class Pieces: @unchecked Sendable {
    public static let size = 128 * 1024
    static let joined = 16, memory = 384 // pieces: 2 MB in one request, 48 MB kept

    public enum Trouble: Error, Equatable, Sendable {
        case offline, busy
        /// The file is another one now, or this student may no longer read it: open the book again.
        case changed, refused
    }

    public let length: Int
    private let transport: Transport, pause: Duration
    /// Asks for a new address when the old one has run out: a video's lasts ten minutes.
    private let fresh: (@Sendable () async throws -> URLRequest)?
    private let lock = NSLock()
    private var ask: URLRequest
    private var kept: [Int: Data] = [:], used: [Int] = [], trouble_: Trouble?, last = -1, run = 1, missed = 0

    init(_ ask: URLRequest, length: Int, transport: @escaping Transport, pause: Duration = .milliseconds(600), fresh: (@Sendable () async throws -> URLRequest)? = nil) {
        self.ask = ask; self.length = length; self.transport = transport; self.pause = pause; self.fresh = fresh
    }

    /// A file that is here already: made-up books.
    public convenience init(data: Data) {
        self.init(URLRequest(url: URL(filePath: "/")), length: data.count, transport: { r in
            let ends = (r.value(forHTTPHeaderField: "Range") ?? "").dropFirst(6).split(separator: "-").compactMap { Int($0) }
            return ends.count == 2 ? (data.subdata(in: ends[0]..<ends[1] + 1), 206) : (data, 200)
        })
    }

    /// Why the last read gave nothing. A read that works clears it.
    public var trouble: Trouble? { lock.withLock { trouble_ } }
    /// How many reads came to nothing so far: a page drawn while this changed has a hole in it.
    public var misses: Int { lock.withLock { missed } }
    private var count: Int { (length + Self.size - 1) / Self.size }

    /// The beginning and the end, where a PDF keeps its index, together.
    public func warm() async throws {
        let end = max(0, count - 2)
        async let a: Void = fetch(0..<min(1, count)), b: Void = fetch(end..<count)
        _ = try await (a, b)
    }

    /// Bytes from a place on; fewer at the end of the file, none when they cannot be had (`trouble` says why).
    public func read(_ at: Int, _ wanted: Int) -> Data {
        guard at >= 0, wanted > 0, at < length else { return Data() }
        let end = min(length, at + wanted), first = at / Self.size, beyond = (end - 1) / Self.size + 1
        var out = Data(capacity: end - at), i = first
        while i < beyond {
            guard let piece = piece(i, upTo: beyond) else { lock.withLock { missed += 1 }; return Data() }
            let from = i * Self.size
            out += piece[max(0, at - from)..<min(piece.count, end - from)]
            i += 1
        }
        return out
    }

    /// The same for a task: a video is read this way, a stretch at a time. Fewer bytes only at the end of the file.
    public func bytes(_ at: Int, _ wanted: Int) async throws -> Data {
        guard at >= 0, wanted > 0, at < length else { return Data() }
        let end = min(length, at + wanted), first = at / Self.size, beyond = (end - 1) / Self.size + 1
        var i = first
        while i < beyond {
            if has(i) { i += 1; continue }
            var j = i + 1; while j < beyond, j - i < Self.joined, !has(j) { j += 1 }
            try await fetch(i..<j); i = j
        }
        var out = Data(capacity: end - at)
        for i in first..<beyond {
            guard let piece = take(i) else { throw Trouble.busy }
            let from = i * Self.size
            out += piece[max(0, at - from)..<min(piece.count, end - from)]
        }
        return out
    }

    private func piece(_ i: Int, upTo beyond: Int) -> Data? {
        if let d = take(i) { return d }
        // Reading on in order asks for more each time, so a long run is not hundreds of requests.
        let much = lock.withLock { () -> Int in run = i == last ? min(run * 2, Self.joined) : 1; return max(run, min(beyond - i, Self.joined)) }
        var end = i + 1
        while end < min(count, i + much), !has(end) { end += 1 }
        lock.withLock { last = end }
        let done = DispatchSemaphore(value: 0), range = i..<end
        Task.detached { try? await self.fetch(range); done.signal() }
        done.wait()
        return take(i)
    }

    private func has(_ i: Int) -> Bool { lock.withLock { kept[i] != nil } }
    private func take(_ i: Int) -> Data? { lock.withLock { guard let d = kept[i] else { return nil }; if used.last != i { used.removeAll { $0 == i }; used.append(i) }; return d } }

    /// A lost connection or a busy server is tried again; a refusal is not.
    private func fetch(_ r: Range<Int>) async throws {
        guard !r.isEmpty else { return }
        let from = r.lowerBound * Self.size, to = min(length, r.upperBound * Self.size)
        var renewed = false, go = 0
        while true {
            var why: Trouble
            var request = lock.withLock { ask }; request.setValue("bytes=\(from)-\(to - 1)", forHTTPHeaderField: "Range")
            do {
                let (all, status) = try await transport(request)
                // Something on the way that does not know pieces sends the whole file.
                let data = status == 200 && all.count == length ? all.subdata(in: from..<to) : all
                if (status == 206 || status == 200), data.count == to - from { return keep(data, r) }
                why = switch status { case 409: .changed; case 429, 500...: .busy; case 206, 200: .changed; default: .refused }
            } catch APIError.offline { why = .offline }
            if why == .refused, let fresh, !renewed {
                renewed = true
                do { let new = try await fresh(); lock.withLock { ask = new }; continue } catch APIError.offline { why = .offline } catch {}
            }
            guard why == .offline || why == .busy, go < 2 else { lock.withLock { trouble_ = why }; throw why }
            try await Task.sleep(for: pause * (1 << go)); go += 1
        }
    }

    private func keep(_ data: Data, _ r: Range<Int>) {
        lock.withLock {
            trouble_ = nil
            for (n, i) in r.enumerated() { kept[i] = data.subdata(in: n * Self.size..<min(data.count, (n + 1) * Self.size)); used.removeAll { $0 == i }; used.append(i) }
            while used.count > Self.memory { kept[used.removeFirst()] = nil }
        }
    }
}
