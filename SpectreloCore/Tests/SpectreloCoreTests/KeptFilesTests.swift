import Foundation
@testable import SpectreloCore
import Testing

@Suite struct KeptFilesTests {
    let folder = FileManager.default.temporaryDirectory.appending(path: "kept-\(UUID().uuidString)"), vault = MemoryVault()
    let t = serverDate("2026-12-29T00:00:00Z")!, day = 86_400.0
    let file = Data((0..<(3 * 1024 * 1024 + 77)).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) })

    private func answer(_ id: String = "a", _ more: String = #","may_keep":true"#, version: String = "v") -> Data {
        Data(#"{"data":{"id":"\#(id)","title":"T","version":"\#(version)","bytes":\#(file.count),"locked":false,"access":"full","format":"pdf"\#(more)}}"#.utf8)
    }
    private func shelf(_ answers: Data...) throws -> Shelf { Shelf(ebooks: try answers.map { try OpenEbook(answer: $0).ebook }) }
    private func files() -> KeptFiles { let k = KeptFiles(folder: folder, vault: vault); _ = k.open(for: "me"); return k }
    @discardableResult private func keep(_ k: KeptFiles, _ a: Data, room: Int? = nil) async throws -> KeptFiles.Entry { try await k.keep(Pieces(data: file), answer: a, for: "me", at: t, room: room) { _ in } }
    private var there: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted() }

    @Test func aKeptBookIsLockedAndReadsBackWhole() async throws {
        let k = files(); defer { k.clear() }
        let e = try await keep(k, answer())
        let onDisk = try Data(contentsOf: folder.appending(path: e.file))
        #expect(onDisk.count == file.count + 25 * KeptFiles.extra && onDisk.range(of: file.subdata(in: 1000..<1032)) == nil)
        #expect(try Data(contentsOf: folder.appending(path: "list")).range(of: Data("title".utf8)) == nil)
        #expect(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        // The app was closed and opened again.
        let again = KeptFiles(folder: folder, vault: vault); #expect(again.open(for: "me") == [e] && there.count == 2)
        let (o, p) = try again.read("a")
        #expect(o.ebook.title == "T"); #expect(try await p.bytes(0, file.count) == file)
        #expect(try await again.read("a").1.bytes(Pieces.size * 3 - 2, 9) == file.subdata(in: Pieces.size * 3 - 2..<Pieces.size * 3 + 7))
    }
    @Test func aChangedFileIsNeverShown() async throws {
        let k = files(); defer { k.clear() }
        let e = try await keep(k, answer()), url = folder.appending(path: e.file)
        var d = try Data(contentsOf: url); d[40] ^= 1; try d.write(to: url)
        let p = try k.read("a").1
        await #expect(throws: Pieces.Trouble.refused) { try await p.bytes(0, 10) }
    }
    @Test func onlyWhatTheServerAllowsIsKept() async throws {
        let k = files(); defer { k.clear() }
        for no in ["", #","may_keep":false"#, #","may_keep":true,"access_until":"2026-12-28T00:00:00Z""#] { await #expect(throws: KeptFiles.Trouble.notAllowed) { try await keep(k, answer("a", no)) } }
        let sample = Data(String(decoding: answer(), as: UTF8.self).replacing(#""access":"full""#, with: #""access":"preview""#).utf8), moving = Data(String(decoding: answer(), as: UTF8.self).replacing(#""pdf""#, with: #""animated""#).utf8)
        for no in [sample, moving] { await #expect(throws: KeptFiles.Trouble.notAllowed) { try await keep(k, no) } }
        await #expect(throws: KeptFiles.Trouble.noRoom) { try await keep(k, answer(), room: 200_000_000) }
        #expect(k.open(for: "me").isEmpty && there.filter { $0 != "list" }.isEmpty, "nothing is left behind")
    }
    @Test func thirtyDaysAndTheEndOfABatch() async throws {
        let k = files(); defer { k.clear() }
        try await keep(k, answer()); try await keep(k, answer("b", #","may_keep":true,"access_until":"2027-01-10T00:00:00Z""#))
        #expect(k.state("a", at: t - 300) == .opens, "a phone some minutes slow")
        #expect(k.state("a", at: t + 29 * day) == .opens && k.state("a", at: t + 31 * day) == .asksForInternet)
        #expect(k.state("a", at: t + 2 * day) == .asksForInternet, "the clock was turned back"); #expect(k.state("a", at: t + 32 * day) != nil, "the file waits for the internet")
        #expect(k.state("b", at: t + 12 * day) == .ended && k.state("b", at: t) == nil && there.count == 2, "its time is over: deleted")
        #expect(k.settle(try shelf(answer()), for: "me", at: t + 33 * day).count == 1 && k.state("a", at: t + 62 * day) == .opens)
        #expect(KeptFiles(folder: folder, vault: vault).open(for: "me").first?.book.checked == t + 33 * day, "written down")
    }
    @Test func aRefundThenOnlineDeletesTheFile() async throws {
        let k = files(); defer { k.clear() }
        try await keep(k, answer()); try await keep(k, answer("b")); try await keep(k, answer("c"))
        #expect(k.settle(try shelf(answer("a", #","may_keep":false"#), answer("b"), answer("c", version: "new")), for: "me", at: t).map(\.id) == ["b"])
        #expect(there.count == 2); #expect(throws: KeptFiles.Trouble.unreadable) { try k.read("a") }
        k.remove("b"); #expect(there == ["list"])
    }
    @Test func bookmarksStayAsTheyWere() async throws {
        let k = files(); defer { k.clear() }
        try await keep(k, answer("a", #","may_keep":true,"bookmarks":[3]"#)); #expect(try k.read("a").0.bookmarks == [3])
        k.mark("a", [3, 9]); #expect(try KeptFiles(folder: folder, vault: vault).open(for: "me").first?.marks == [3, 9] && k.read("a").0.bookmarks == [3, 9])
        k.renew("a", answer("a", #","may_keep":true,"bookmarks":[4]"#)); #expect(try k.read("a").0.bookmarks == [4])
    }
    @Test func theWatermarkIsAsTheServerSaidLast() async throws {
        let k = files(); defer { k.clear() }
        try await keep(k, answer()); #expect(try k.read("a").0.ebook.watermark == nil)
        _ = k.settle(try shelf(answer("a", #","may_keep":true,"watermark":true"#)), for: "me", at: t); #expect(try files().read("a").0.ebook.watermark == true)
        k.renew("a", answer("a", #","may_keep":true,"watermark":false"#)); #expect(try k.read("a").0.ebook.watermark == false)
    }
    @Test func signingOutOrAnotherAccountLeavesNothing() async throws {
        let k = files(); try await keep(k, answer()); k.clear()
        #expect(there.isEmpty); #expect(try vault.read(KeptFiles.keyName) == nil)
        let again = files(); try await keep(again, answer())
        #expect(KeptFiles(folder: folder, vault: vault).open(for: "someone else").isEmpty && there.isEmpty)
        // Signed out while a book was still coming.
        let slow = files(), gate = Data(repeating: 1, count: file.count)
        let p = Pieces(URLRequest(url: URL(filePath: "/")), length: file.count, transport: { r in slow.clear(); let e = r.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }; return (gate.subdata(in: e[0]..<e[1] + 1), 206) })
        await #expect(throws: (any Error).self) { try await slow.keep(p, answer: answer(), for: "me", at: t, room: nil) { _ in } }
        #expect(there.isEmpty && files().open(for: "me").isEmpty)
    }
    /// A line that breaks once after some requests; it counts what was asked for.
    private final class Line: @unchecked Sendable {
        let file: Data, lock = NSLock(); var good: Int, from: [Int] = []
        init(_ file: Data, good: Int) { self.file = file; self.good = good }
        func answer(_ r: URLRequest) throws -> (Data, Int) {
            let e = r.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }
            return try lock.withLock { guard good > 0 else { throw APIError.offline }; good -= 1; from.append(e[0]); return (file.subdata(in: e[0]..<e[1] + 1), 206) }
        }
        func pieces() -> Pieces { Pieces(URLRequest(url: URL(filePath: "/")), length: file.count, transport: { r in try self.answer(r) }, pause: .milliseconds(1)) }
    }
    @Test func aLostConnectionGoesOnWhereItStopped() async throws {
        let k = files(), line = Line(file, good: 1), two = 2 * 1024 * 1024; defer { k.clear() }
        await #expect(throws: Pieces.Trouble.offline) { try await k.keep(line.pieces(), answer: answer(), for: "me", at: t, room: nil) { _ in } }
        #expect(throws: KeptFiles.Trouble.unreadable) { try k.read("a") } // half a book is never opened
        // The app was closed, opened again, and the connection is back.
        let again = files(), part = Double(two) / Double(file.count); #expect(again.open(for: "me").isEmpty && again.halves() == ["a": part])
        line.good = 99
        try await again.keep(line.pieces(), answer: answer(), for: "me", at: t, room: nil) { p in #expect(p >= part) }
        #expect(line.from == [0, two]); #expect(try await again.read("a").1.bytes(0, file.count) == file); #expect(again.halves().isEmpty && there.count == 2)
    }
    @Test func aHalfOfAnotherVersionOrADamagedOneBeginsAgain() async throws {
        let k = files(); defer { k.clear() }
        func half() async throws { let l = Line(file, good: 1); await #expect(throws: Pieces.Trouble.offline) { try await k.keep(l.pieces(), answer: answer(), for: "me", at: t, room: nil) { _ in } } }
        try await half(); let new = Line(file, good: 99)
        try await k.keep(new.pieces(), answer: answer("a", version: "w"), for: "me", at: t, room: nil) { _ in }
        #expect(new.from.first == 0 && there.count == 2); k.remove("a")
        try await half(); let url = folder.appending(path: there.first { $0.hasSuffix(".part") }!), size = try Data(contentsOf: url).count
        var d = try Data(contentsOf: url); d[size - 5] ^= 1; try d.write(to: url)
        let l = Line(file, good: 99); try await k.keep(l.pieces(), answer: answer(), for: "me", at: t, room: nil) { _ in }
        #expect(l.from.first == 0); #expect(try await k.read("a").1.bytes(0, file.count) == file)
    }
    @Test func aHalfGoesWhenItIsNotWantedOrNotTheirs() async throws {
        let k = files(); defer { k.clear() }
        func half() async { let l = Line(file, good: 1); await #expect(throws: Pieces.Trouble.offline) { try await k.keep(l.pieces(), answer: answer(), for: "me", at: t, room: nil) { _ in } } }
        await half(); k.remove("a"); #expect(there == ["list"] && k.halves().isEmpty)
        await half(); _ = k.settle(try shelf(answer()), for: "me", at: t); #expect(k.halves().count == 1)
        _ = k.settle(try shelf(answer("a", #","may_keep":false"#)), for: "me", at: t); #expect(there == ["list"] && k.halves().isEmpty)
        await half(); k.clear(); #expect(there.isEmpty)
    }
    /// Small, exactly some whole pieces, and larger than what is held in memory while it comes.
    @Test(arguments: [900, Pieces.size, Pieces.size * 16, 60 * 1024 * 1024 + 5]) func everySizeReadsBackWhole(_ size: Int) async throws {
        var big = Data(count: size); for i in stride(from: 0, to: size, by: 997) { big[i] = UInt8(truncatingIfNeeded: i / 997 &* 31 &+ 7) }
        let k = files(); defer { k.clear() }
        let a = Data(String(decoding: answer(), as: UTF8.self).replacing("\"bytes\":\(file.count)", with: "\"bytes\":\(size)").utf8)
        try await k.keep(Pieces(data: big), answer: a, for: "me", at: t, room: nil) { _ in }
        let p = try files().read("a").1; var at = 0
        while at < size { let d = try await p.bytes(at, 4 * 1024 * 1024); #expect(d == big.subdata(in: at..<min(size, at + 4 * 1024 * 1024))); at += 4 * 1024 * 1024 }
    }
    @Test func anOwnFileStaysUntilItIsPutAwayOrRenewed() async throws {
        func own(_ id: String, _ version: String) throws -> OwnFile { try JSONDecoder().decode(OwnFile.self, from: Data(#"{"id":"\#(id)","title":"N","kind":"pdf","current_version":1,"current":{"id":"\#(version)","bytes":\#(file.count),"status":"ready"}}"#.utf8)) }
        let k = files(), a = try own("a", "v1"), b = try own("b", "v1"); defer { k.clear() }; try await keep(k, answer("book"))
        for f in [a, b] { #expect(try await k.keep(Pieces(data: file), own: f, for: "me", at: t, room: nil) { _ in }.isOwn) }
        #expect(try await k.file("own-a").bytes(0, file.count) == file)
        #expect(k.settle(try shelf(), for: "me", at: t).map(\.id) == ["own-a", "own-b"]) // the shelf says nothing about own files
        try await keep(k, answer("book")); let later = t.addingTimeInterval(20 * 86_400)
        #expect(Set(k.settle(own: [a, try own("b", "v2")], for: "me", at: later).map(\.id)) == ["own-a", "book"]) // a newer version is another file; books stay
        #expect(k.state("own-a", at: t.addingTimeInterval(45 * 86_400)) == .opens && k.state("own-a", at: t.addingTimeInterval(51 * 86_400)) == .asksForInternet)
        #expect(files().open(for: "me").contains { $0.id == "own-a" && $0.isOwn }) // read again from the phone
    }

    @Test func theServersClock() { #expect(ServerClock.date("Tue, 29 Dec 2026 00:00:00 GMT") == t && ServerClock.date("soon") == nil) }
}
