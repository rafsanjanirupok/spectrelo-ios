import CryptoKit
import Foundation

/// What the server's own clock said last: a phone's clock can be turned.
public final class ServerClock: @unchecked Sendable {
    public static let shared = ServerClock()
    private let lock = NSLock()
    private var said: Date?
    public var latest: Date? { lock.withLock { said } }
    /// "Tue, 29 Dec 2026 12:00:00 GMT"
    static func date(_ header: String) -> Date? {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = .gmt; f.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return f.date(from: header)
    }
    func heard(_ r: URLResponse) { if let d = (r as? HTTPURLResponse)?.value(forHTTPHeaderField: "Date").flatMap(Self.date) { lock.withLock { said = d } } }
}

/// The books kept on this phone for reading without internet. Every file, and the list of them, is locked with a key that
/// never leaves this phone; the rule for opening one is `KeptBook`.
public final class KeptFiles: @unchecked Sendable {
    public struct Entry: Codable, Equatable, Sendable, Identifiable {
        public var book: KeptBook
        public let title: String, bytes: Int
        let file: String
        var answer: Data, marks: [Int]?
        /// A file of the student's own, not a book of the shelf. An older app wrote nothing here.
        var own: Bool?
        public var isOwn: Bool { own == true }
        public var id: String { book.id }
    }
    public enum Trouble: Error, Equatable, Sendable { case notAllowed, noRoom, unreadable }
    /// A book that came only in part: the connection went away. The rest is asked for from there on.
    struct Half: Codable, Equatable, Sendable { let book: KeptBook, bytes: Int, file: String, own: Bool; var part: String { file + ".part" } }
    /// `halves`: an older app wrote none.
    private struct List: Codable { var owner: String, latest: Date, entries: [Entry] = [], halves: [Half]? = nil }

    static let spare = 300_000_000, keyName = "kept-books-key", extra = 28 // bytes a locked piece is longer: its nonce and its seal
    private let folder: URL, vault: any Vault, lock = NSLock()
    private var list: List?, round = 0

    public init(folder: URL, vault: any Vault) { self.folder = folder; self.vault = vault }

    // MARK: Who and what

    /// The books of this student. What another one left is deleted, and so is every file the list does not know.
    public func open(for owner: String) -> [Entry] {
        lock.withLock {
            if list?.owner != owner { list = saved(owner) }
            guard let list else { wipe(); return [] }
            let known = Set(list.entries.map(\.file) + (list.halves ?? []).map(\.part) + ["list"])
            for f in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where !known.contains(f) { try? FileManager.default.removeItem(at: folder.appending(path: f)) }
            return list.entries
        }
    }
    private func saved(_ owner: String) -> List? {
        guard let key = try? key(), let sealed = try? Data(contentsOf: folder.appending(path: "list")), let box = try? AES.GCM.SealedBox(combined: sealed),
              let data = try? AES.GCM.open(box, using: key), let l = try? JSONDecoder().decode(List.self, from: data), l.owner == owner else { return nil }
        return l
    }
    /// Signed out, or the account is gone: nothing stays, the key first.
    public func clear() { lock.withLock { round += 1; list = nil; try? vault.write(nil, Self.keyName); wipe() } }
    private func wipe() { try? FileManager.default.removeItem(at: folder) }

    private func key(make: Bool = false) throws -> SymmetricKey? {
        if let k = try vault.read(Self.keyName).flatMap({ Data(base64Encoded: $0) }), k.count == 32 { return SymmetricKey(data: k) }
        guard make else { return nil }
        let new = SymmetricKey(size: .bits256)
        try vault.write(new.withUnsafeBytes { Data($0) }.base64EncodedString(), Self.keyName)
        return new
    }
    private func write(_ l: List) throws {
        guard let key = try key(make: true) else { throw Trouble.unreadable }
        try prepare(); try put(AES.GCM.seal(JSONEncoder().encode(l), using: key).combined!, "list"); list = l
    }
    private func prepare() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var u = folder, v = URLResourceValues(); v.isExcludedFromBackup = true; try u.setResourceValues(v)
    }
    private func put(_ d: Data, _ name: String) throws {
        #if os(iOS)
        try d.write(to: folder.appending(path: name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try d.write(to: folder.appending(path: name), options: .atomic)
        #endif
    }

    // MARK: Keeping

    /// Brings the whole file here, a stretch at a time. `answer`: what the server said when it opened the book just now.
    /// `room`: the free space of the phone.
    public func keep(_ pieces: Pieces, answer: Data, for owner: String, at now: Date, room: Int?, progress: @Sendable (Double) -> Void) async throws -> Entry {
        let e = try OpenEbook(answer: answer).ebook
        guard let book = KeptBook(e, checked: now), book.state(at: now, latest: now) == .opens, e.access == .full, !e.isAnimated else { throw Trouble.notAllowed }
        return try await bring(pieces, book, e.title, e.bytes, answer: answer, isOwn: false, for: owner, at: now, room: room, progress: progress)
    }
    /// A file of the student's own.
    public func keep(_ pieces: Pieces, own f: OwnFile, for owner: String, at now: Date, room: Int?, progress: @Sendable (Double) -> Void) async throws -> Entry {
        guard f.opens else { throw Trouble.notAllowed }
        return try await bring(pieces, KeptBook(own: f, checked: now), f.title, f.bytes, answer: Data(), isOwn: true, for: owner, at: now, room: room, progress: progress)
    }
    private func bring(_ pieces: Pieces, _ book: KeptBook, _ title: String, _ bytes: Int, answer: Data, isOwn: Bool, for owner: String, at now: Date, room: Int?, progress: @Sendable (Double) -> Void) async throws -> Entry {
        guard bytes > 0, pieces.length == bytes else { throw Trouble.notAllowed }
        if let room, room < bytes + Self.spare { throw Trouble.noRoom }
        let (key, mine, name) = try lock.withLock { () throws -> (SymmetricKey, Int, String) in
            try prepare(); guard let k = try self.key(make: true) else { throw Trouble.unreadable }
            var l = list ?? List(owner: owner, latest: now); guard l.owner == owner else { throw CancellationError() }
            if let h = l.halves?.first(where: { $0.book.id == book.id }) {
                if h.book.version == book.version, h.bytes == bytes, h.own == isOwn, FileManager.default.fileExists(atPath: folder.appending(path: h.part).path) { return (k, round, h.file) }
                try? FileManager.default.removeItem(at: folder.appending(path: h.part)); l.halves?.removeAll { $0.book.id == book.id } // another file by now
            }
            let h = Half(book: book, bytes: bytes, file: UUID().uuidString, own: isOwn)
            #if os(iOS)
            try Data().write(to: folder.appending(path: h.part), options: .completeFileProtectionUntilFirstUserAuthentication)
            #else
            try Data().write(to: folder.appending(path: h.part))
            #endif
            l.halves = (l.halves ?? []) + [h]; try write(l); return (k, round, h.file)
        }
        let part = folder.appending(path: name + ".part")
        let out = try FileHandle(forUpdating: part); defer { try? out.close() }
        // Whole pieces that came before stay, if the last of them is sound.
        let long = Pieces.size + Self.extra
        var i = Int(try out.seekToEnd()) / long
        if i > 0 {
            try out.seek(toOffset: UInt64((i - 1) * long))
            if (try? AES.GCM.open(AES.GCM.SealedBox(combined: out.read(upToCount: long) ?? Data()), using: key, authenticating: Self.mark(name, i - 1))) == nil { i = 0 }
        }
        try out.truncate(atOffset: UInt64(i * long)); try out.seekToEnd()
        var at = i * Pieces.size
        if at > 0 { progress(Double(at) / Double(bytes)) }
        while at < bytes {
            try Task.checkCancellation()
            let d = try await pieces.bytes(at, Pieces.size * Pieces.joined)
            try Task.checkCancellation(); guard d.count == min(Pieces.size * Pieces.joined, bytes - at) else { throw Trouble.unreadable }
            for from in stride(from: 0, to: d.count, by: Pieces.size) {
                try out.write(contentsOf: AES.GCM.seal(d.subdata(in: from..<min(d.count, from + Pieces.size)), using: key, authenticating: Self.mark(name, i)).combined!); i += 1
            }
            at += d.count; progress(Double(at) / Double(bytes))
        }
        try out.close()
        let new = Entry(book: book, title: title, bytes: bytes, file: name, answer: answer, marks: nil, own: isOwn ? true : nil)
        return try lock.withLock {
            guard round == mine else { throw CancellationError() } // signed out meanwhile
            try FileManager.default.moveItem(at: part, to: folder.appending(path: name))
            var l = list ?? List(owner: owner, latest: now)
            guard l.owner == owner else { throw CancellationError() }
            for old in l.entries where old.id == new.id { try? FileManager.default.removeItem(at: folder.appending(path: old.file)) }
            l.halves?.removeAll { $0.book.id == new.id }; l.entries.removeAll { $0.id == new.id }; l.entries.append(new); l.latest = max(l.latest, now); try write(l)
            return new
        }
    }
    /// Each piece is sealed to its place in its own file.
    private static func mark(_ file: String, _ i: Int) -> Data { Data("\(file)-\(i)".utf8) }

    /// What the server said when the book was opened just now: its chapters and bookmarks.
    public func renew(_ id: String, _ answer: Data) { let said = (try? OpenEbook(answer: answer))?.ebook.watermark; change(id) { $0.answer = answer; $0.marks = nil; $0.book.watermark = said } }
    /// The bookmarks as the student has them, also after the account has them.
    public func mark(_ id: String, _ marks: [Int]) { change(id) { $0.marks = marks } }
    private func change(_ id: String, _ how: (inout Entry) -> Void) {
        lock.withLock { guard var l = list, let i = l.entries.firstIndex(where: { $0.id == id }) else { return }; let old = l.entries[i]; how(&l.entries[i]); if l.entries[i] != old { try? write(l) } }
    }
    public func remove(_ id: String) { lock.withLock { drop { $0.id == id }; dropHalves { $0.book.id == id } } }
    private func dropHalves(_ which: (Half) -> Bool) {
        guard var l = list, let gone = l.halves?.filter(which), !gone.isEmpty else { return }
        for h in gone { try? FileManager.default.removeItem(at: folder.appending(path: h.part)) }
        l.halves?.removeAll(where: which); try? write(l)
    }
    /// How much is here of each book that came only in part, from 0 to 1.
    public func halves() -> [String: Double] {
        lock.withLock {
            var all: [String: Double] = [:]
            for h in list?.halves ?? [] { let there = (try? FileManager.default.attributesOfItem(atPath: folder.appending(path: h.part).path)[.size] as? Int) ?? 0; all[h.book.id] = min(1, Double(there / (Pieces.size + Self.extra) * Pieces.size) / Double(max(1, h.bytes))) }
            return all
        }
    }
    private func drop(_ which: (Entry) -> Bool) {
        guard var l = list else { return }
        let gone = l.entries.filter(which); guard !gone.isEmpty else { return }
        for e in gone { try? FileManager.default.removeItem(at: folder.appending(path: e.file)) }
        l.entries.removeAll(where: which); try? write(l)
    }

    // MARK: The rule

    /// The account was asked: 30 days again for what is still theirs; the rest is deleted. Gives back what stays.
    /// `now` is the server's time, and from here on the latest time known.
    public func settle(_ shelf: Shelf, for owner: String, at now: Date) -> [Entry] { settle(for: owner, at: now) { book, isOwn in isOwn ? book : book.after(shelf, at: now) } }
    /// The same for the student's own files. One that was put away, deleted or replaced by a newer version goes.
    public func settle(own files: [OwnFile], for owner: String, at now: Date) -> [Entry] {
        settle(for: owner, at: now) { book, isOwn in isOwn ? files.first { KeptBook.id(of: $0) == book.id && KeptBook.version(of: $0) == book.version }.map { KeptBook(own: $0, checked: now) } : book }
    }
    private func settle(for owner: String, at now: Date, _ rule: (KeptBook, Bool) -> KeptBook?) -> [Entry] {
        lock.withLock {
            dropHalves { rule($0.book, $0.own) == nil }
            guard var l = list, l.owner == owner else { return [] }
            let before = l.entries
            l.entries = before.compactMap { e in rule(e.book, e.isOwn).map { var n = e; n.book = $0; return n } }
            for e in before where !l.entries.contains(where: { $0.id == e.id }) { try? FileManager.default.removeItem(at: folder.appending(path: e.file)) }
            l.latest = now
            if !before.isEmpty { try? write(l) }
            return l.entries
        }
    }
    /// How a book stands now, nil when it is not kept. One whose time is over is deleted here.
    public func state(_ id: String, at now: Date) -> KeptBook.State? {
        lock.withLock {
            guard var l = list, let e = l.entries.first(where: { $0.id == id }) else { return nil }
            let s = e.book.state(at: now, latest: l.latest)
            if s == .ended { drop { $0.id == id } } else if now > l.latest.addingTimeInterval(3600) { l.latest = now; try? write(l) }
            return s
        }
    }
    /// The book as the server described it, and its file, unlocked piece by piece while it is read.
    public func read(_ id: String) throws -> (OpenEbook, Pieces) {
        let (e, pieces) = try unlocked(id)
        var open = try OpenEbook(answer: e.answer); if let m = e.marks { open.bookmarks = m }; if let w = e.book.watermark { open.ebook.watermark = w }
        return (open, pieces)
    }
    /// Only the file: all there is to an own one.
    public func file(_ id: String) throws -> Pieces { try unlocked(id).1 }
    private func unlocked(_ id: String) throws -> (Entry, Pieces) {
        let (e, key) = try lock.withLock { () throws -> (Entry, SymmetricKey) in guard let e = list?.entries.first(where: { $0.id == id }), let k = try self.key() else { throw Trouble.unreadable }; return (e, k) }
        let handle = try FileHandle(forReadingFrom: folder.appending(path: e.file)), turn = NSLock(), long = Pieces.size + Self.extra
        return (e, Pieces(URLRequest(url: URL(filePath: "/")), length: e.bytes, transport: { r in
            let ends = (r.value(forHTTPHeaderField: "Range") ?? "").dropFirst(6).split(separator: "-").compactMap { Int($0) }
            guard ends.count == 2, ends[0] % Pieces.size == 0 else { return (Data(), 416) }
            var out = Data()
            for i in ends[0] / Pieces.size...ends[1] / Pieces.size {
                let sealed = try turn.withLock { try handle.seek(toOffset: UInt64(i * long)); return try handle.read(upToCount: long) ?? Data() }
                guard let box = try? AES.GCM.SealedBox(combined: sealed), let d = try? AES.GCM.open(box, using: key, authenticating: Self.mark(e.file, i)) else { return (Data(), 410) }
                out += d
            }
            return (out.prefix(ends[1] - ends[0] + 1), 206)
        }))
    }
}
