import Foundation

// A lesson's video on its way to the server: in parts, so a lost connection costs one part and not the whole film.

extension API {
    private struct Parts: Decodable { let received: Int, part_bytes: Int, lesson: TaughtLesson? }
    private struct Stands: Decodable { let code: String?, received: Int? }

    /// The same file goes on where it stopped. The answer is the lesson once its last part is in; until then the lesson keeps the video it had.
    public func upload(video file: URL, toLesson id: String, of course: String, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> TaughtLesson {
        let handle = try FileHandle(forReadingFrom: file); defer { try? handle.close() }
        let size = Int(try handle.seekToEnd()), path = "spaces/\(course)/lessons/\(id)/video/upload"
        let state: Parts = try await one(request("POST", path, token: token, body: ["size": size]))
        let part = URL.temporaryDirectory.appending(path: "part-\(UUID().uuidString)"); defer { try? FileManager.default.removeItem(at: part) }
        var offset = state.received, most = state.part_bytes, moved = 0
        progress(Self.share(offset, size))
        while true {
            try Task.checkCancellation()
            guard offset < size, most > 0 else { throw APIError.unreadable(status: 200) }
            let length = min(most, size - offset), from = offset
            try await Self.cut(file, from: from, length: length, to: part)
            var r = try request("PUT", path, token: token, query: ["offset": String(from)]); r.timeoutInterval = 300
            r.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let (data, status) = try await uploader(r, part) { p in progress(Self.share(from + Int(Double(length) * p), size)) }
            // The server has more or less than was thought: on from there, but not for ever.
            if status == 409, moved < 5, let s = try? JSONDecoder().decode(Stands.self, from: data), s.code == "upload_offset", let n = s.received { moved += 1; offset = n; continue }
            guard (200..<300).contains(status) else { throw APIError.refused(status: status, try? JSONDecoder().decode(Problem.self, from: data)) }
            guard let now = try? JSONDecoder().decode(Wrapped<Parts>.self, from: data).data else { throw APIError.unreadable(status: status) }
            if let lesson = now.lesson { progress(1); return lesson }
            guard now.received > from else { throw APIError.unreadable(status: status) }
            offset = now.received; most = now.part_bytes; moved = 0
        }
    }
    private static func share(_ n: Int, _ all: Int) -> Double { all > 0 ? min(1, Double(n) / Double(all)) : 0 }
    @concurrent private static func cut(_ file: URL, from: Int, length: Int, to part: URL) async throws {
        let h = try FileHandle(forReadingFrom: file); defer { try? h.close() }
        try h.seek(toOffset: UInt64(from))
        guard let d = try h.read(upToCount: length), d.count == length else { throw CocoaError(.fileReadCorruptFile) }
        try d.write(to: part)
    }

    /// Makes the person who is signed in a tutor. Only the email address the invitation was sent to can use it.
    public func accept(invite: String, token: String) async throws { _ = try await send(request("POST", "tutor-invites/accept", token: token, body: ["token": invite])) }
}
/// What stands behind the "#" of the emailed link, or the code alone.
public func inviteCode(in text: String) -> String? {
    let t = text.trimmingCharacters(in: .whitespacesAndNewlines), code = t.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).last.map(String.init) ?? ""
    return code.count >= 16 && code.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != "/" }) ? code : nil
}
