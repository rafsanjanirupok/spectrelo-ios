import Foundation
import Testing
@testable import SpectreloCore

@Suite struct EbookTests {
    func book(_ more: String) throws -> Ebook { try JSONDecoder().decode(Ebook.self, from: Data(#"{"id":"a","title":"Made-up book","bytes":10,"version":"v1"\#(more)}"#.utf8)) }

    /// What the server does not say is not drawn and not kept.
    @Test func theWatermarkOnlyWhereTheServerSaysSo() throws {
        #expect(try book("").watermark != true); #expect(try book(#","watermark":false"#).watermark == false); #expect(try book(#","watermark":true"#).watermark == true)
        #expect(try !book("").mayKeep)
        func lesson(_ more: String) throws -> Lesson { try JSONDecoder().decode(Lesson.self, from: Data(#"{"id":"l","title":"L"\#(more)}"#.utf8)) }
        #expect(try !lesson("").watermark); #expect(try lesson(#","watermark":true"#).watermark)
        #expect(try API().open("/api/v1/x").value(forHTTPHeaderField: "X-Client-Platform") == "ios", "a signed address says it too")
    }
    @Test func readsTheShelf() async throws {
        let api = API { r in
            #expect(r.url!.path().hasSuffix("/ebooks") && r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
            return (Data(#"""
            {"data":{"folders":[{"id":"f1","parent_id":null,"name":"Physics"},{"id":"f2","parent_id":"f1","name":"Waves"}],"ebooks":[
              {"id":"10","folder_id":"f2","title":"Chapter 10","format":"pdf","author":"","subject":"Physics","description":null,"bytes":300000,"version":"abc","cover":"c1","access":"full","locked":false,"preview_pages":3,"total_pages":40,"private":false,"can_download":true,"comes_with":null,"page":12,"pages":40,"read_at":"2026-12-28T10:00:00.000000Z"},
              {"id":"2","folder_id":"f2","title":"Chapter 2","format":"animated","subject":"Physics","bytes":0,"version":"","access":"preview","locked":true,"comes_with":{"id":"p","title":"A batch"},"page":null,"pages":null,"read_at":null},
              {"id":"3","folder_id":null,"title":"Once read","access":"locked","locked":true,"bytes":1,"version":"x","page":4,"pages":9,"read_at":"2026-12-29T10:00:00+00:00"}]}}
            """#.utf8), 200)
        }
        let s = try await api.shelf(token: "t")
        #expect(s.folders(in: nil).map(\.name) == ["Physics"] && s.path(to: "f2").map(\.id) == ["f1", "f2"] && s.all(under: "f1").count == 2)
        #expect(s.ebooks(in: "f2").map(\.id) == ["2", "10"], "2 stands before 10")
        #expect(s.reading.map(\.id) == ["10"], "a locked book is not offered to go on with")
        let e = s.ebooks[0]; #expect(e.author == nil && e.access == .full && e.part == 0.3 && e.canDownload && !e.isAnimated)
        #expect(s.ebooks[1].isAnimated && s.ebooks[1].comesWith == "A batch" && s.ebooks[1].access == .preview && s.ebooks[1].part == nil)
        #expect(s.search("phys 10").map(\.id) == ["10"] && s.search("  ").isEmpty)
    }
    @Test func neverOpensMoreThanTheServerSays() throws {
        #expect(try book("").access == .locked)
        #expect(try book(#","access":"something new","locked":false"#).access == .locked)
        #expect(try book(#","locked":false"#).access == .full, "a server from before previews")
        #expect(try book(#","locked":true"#).access == .locked)
        #expect(try book(#","format":"something new""#).isAnimated, "never read as a PDF")
    }
    @Test func keepsOnlyWhatTheServerAllows() throws {
        #expect(try !book("").mayKeep, "a server without the fields")
        #expect(try !book(#","may_keep":false,"access_until":"2027-01-10T00:00:00Z""#).mayKeep && book(#","may_keep":false,"access_until":"2027-01-10T00:00:00Z""#).accessUntil == nil)
        #expect(try book(#","may_keep":true,"access_until":null"#).mayKeep && book(#","may_keep":true"#).accessUntil == nil)
        #expect(try book(#","may_keep":true,"access_until":"2027-01-10T00:00:00.000000Z""#).accessUntil == serverDate("2027-01-10T00:00:00Z"))
        #expect(try !book(#","may_keep":true,"access_until":"soon""#).mayKeep, "an end that cannot be read is never no end")
    }
    /// Purchased and saved books stand in the same folders and the same order as the whole shelf.
    @Test func someOfTheBooksKeepTheirFolders() {
        let whole = Shelf.madeUp, some = whole.only(["p10", "p2", "p31", "u1"])
        #expect(some.counts == ["f1": 3, "f2": 2, "f3": 1]); #expect(some.ebooks(in: "f2").map(\.id) == ["p2", "p10"]); #expect(some.loose.map(\.id) == ["u1"])
        #expect(some.path(to: "f2").map(\.id) == ["f1", "f2"]); #expect(whole.counts["f1"] == 48); #expect(whole.counts["f4"] == nil)
        // A book whose folder is gone is not lost.
        #expect(Shelf(folders: [], ebooks: some.ebooks).loose.count == 4)
    }
    @Test func aKeptBookFollowsTheThirtyDays() throws {
        let t = serverDate("2026-12-29T00:00:00Z")!, day = 86_400.0
        #expect(try KeptBook(book(""), checked: t) == nil)
        let free = try #require(KeptBook(book(#","may_keep":true"#), checked: t))
        #expect(free.state(at: t + 29 * day, latest: t) == .opens && free.state(at: t + 31 * day, latest: t) == .asksForInternet)
        #expect(free.state(at: t + 2 * day, latest: t + 5 * day) == .asksForInternet, "the clock was turned back")
        let batch = try #require(KeptBook(book(#","may_keep":true,"access_until":"2027-01-10T00:00:00Z""#), checked: t))
        #expect(batch.state(at: t + 11 * day, latest: t) == .opens && batch.state(at: t + 12 * day, latest: t) == .ended)
        #expect(batch.state(at: t, latest: t + 13 * day) == .ended, "turning the clock back does not bring it back")
        // Online again: 30 more days; refunded, animated, gone or another file: the copy goes.
        let still = Shelf(ebooks: [try book(#","may_keep":true"#)])
        #expect(free.after(still, at: t + 40 * day)?.state(at: t + 60 * day, latest: t) == .opens)
        #expect(free.after(Shelf(ebooks: [try book("")]), at: t) == nil && free.after(Shelf(), at: t) == nil)
        let newer = try JSONDecoder().decode(Ebook.self, from: Data(#"{"id":"a","title":"T","version":"v2","may_keep":true}"#.utf8))
        #expect(free.after(Shelf(ebooks: [newer]), at: t) == nil)
    }
    @Test func subjectsWrittenByHandGetTheirColour() {
        #expect(Subject(written: "Physics 1st Paper") == .physics && Subject(written: "উচ্চতর গণিত") == .maths && Subject(written: "রসায়ন") == .chemistry && Subject(written: "Economics") == Subject(written: "economics"))
        #expect(Shelf.madeUp.ebooks.count == 56 && Shelf.madeUp.all(under: "f1").count == 48 && Shelf.madeUp.all(under: "f4").isEmpty && Shelf.madeUp.reading.map(\.id) == ["u1", "u3", "u7"])
    }
    @Test func foldersInARingDoNotHang() {
        let s = Shelf(folders: [.init(id: "a", parent_id: "b", name: "A"), .init(id: "b", parent_id: "a", name: "B")])
        #expect(s.path(to: "a").count == 2)
    }
    @Test func opensABook() async throws {
        let o = try await API { _ in (Data(#"{"data":{"id":"a","title":"T","bytes":9,"version":"v","access":"full","locked":false,"text":"some","chapters":[{"page":1,"title":"One"},{"page":9,"title":"Two"}],"bookmarks":[3,7]}}"#.utf8), 200) }.ebook("a", token: "t")
        #expect(o.chapter(at: 8)?.title == "One" && o.chapter(at: 9)?.title == "Two" && o.bookmarks == [3, 7] && o.isSearchable)
    }
    @Test func keepsThePlace() async throws {
        let api = API { r in
            let b = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]
            #expect(r.httpMethod == "PUT" && r.url!.path().hasSuffix("/ebooks/a/progress") && b["page"] as? Int == 5 && b["pages"] as? Int == 9)
            return (Data((b["bookmarks"] as? [Int]).map { "\($0)" }?.utf8 ?? "none".utf8), 200)
        }
        try await api.keepPlace("a", page: 5, pages: 9, token: "t"); try await api.keepPlace("a", page: 5, pages: 9, bookmarks: [7, 3, 7], token: "t")
    }

    // MARK: The file, in pieces

    final class Server: @unchecked Sendable {
        let file: Data, lock = NSLock(); var asked: [Range<Int>] = [], answers: [Int] = []
        init(_ n: Int) { file = Data((0..<n).map { UInt8(truncatingIfNeeded: $0 &* 31 &+ $0 >> 9) }) }
        func pieces(_ length: Int? = nil) -> Pieces {
            Pieces(URLRequest(url: URL(string: "https://example.com/file")!), length: length ?? file.count, transport: { r in
                let p = r.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }, range = p[0]..<p[1] + 1
                let status = self.lock.withLock { self.asked.append(range); return self.answers.isEmpty ? 206 : self.answers.removeFirst() }
                if status == 0 { throw APIError.offline }
                return status == 206 ? (self.file.subdata(in: range.clamped(to: 0..<self.file.count)), 206) : status == 200 ? (self.file, 200) : (Data("{}".utf8), status)
            }, pause: .milliseconds(1))
        }
    }
    /// `read` waits, so it gets a thread of its own, as in the app.
    func read(_ p: Pieces, _ at: Int, _ n: Int) async -> Data { await withCheckedContinuation { c in Thread.detachNewThread { c.resume(returning: p.read(at, n)) } } }

    @Test func givesExactlyTheBytesAskedFor() async {
        let s = Server(5 * Pieces.size + 77), p = s.pieces()
        for (at, n) in [(0, 10), (Pieces.size - 3, 6), (Pieces.size * 2 + 5, Pieces.size * 2), (s.file.count - 5, 50)] {
            #expect(await read(p, at, n) == s.file.subdata(in: at..<min(s.file.count, at + n)))
        }
        #expect(await read(p, s.file.count, 1).isEmpty)
        let before = s.asked.count; _ = await read(p, 0, 10); #expect(s.asked.count == before, "kept")
    }
    @Test func opensWithBothEnds() async throws {
        let s = Server(9 * Pieces.size + 1), p = s.pieces(); try await p.warm()
        #expect(s.asked.count == 2 && s.asked.contains { $0.lowerBound == 0 } && s.asked.contains { $0.upperBound == s.file.count })
        _ = await read(p, 0, 1); _ = await read(p, s.file.count - 1, 1); #expect(s.asked.count == 2)
        let small = Server(50); try await small.pieces().warm()
    }
    @Test func readingOnAsksForMoreAtOnce() async {
        let s = Server(60 * Pieces.size), p = s.pieces()
        for i in 0..<60 { #expect(await read(p, i * Pieces.size, Pieces.size).count == Pieces.size) }
        #expect(s.asked.count < 10 && s.asked.allSatisfy { $0.count <= 2 * 1024 * 1024 })
    }
    @Test func triesAgainWhenTheLineDrops() async {
        let s = Server(100), p = s.pieces(); s.answers = [0, 503]
        #expect(await read(p, 0, 100) == s.file && p.trouble == nil && s.asked.count == 3)
        let off = Server(100), q = off.pieces(); off.answers = [0, 0, 0]
        #expect(await read(q, 0, 100).isEmpty && q.trouble == .offline)
        #expect(await read(q, 0, 100) == off.file && q.trouble == nil, "and works again by itself")
    }
    @Test func neverMixesTwoFilesAndStopsWhenRefused() async {
        for (status, why) in [(409, Pieces.Trouble.changed), (403, .refused), (404, .refused), (401, .refused)] {
            let s = Server(100), p = s.pieces(); s.answers = [status]
            #expect(await read(p, 0, 100).isEmpty && p.trouble == why && s.asked.count == 1)
        }
        let short = Server(50), p = short.pieces(100)
        #expect(await read(p, 0, 100).isEmpty && p.trouble == .changed, "too few bytes are never drawn")
        let whole = Server(3 * Pieces.size), w = whole.pieces(); whole.answers = [200]
        #expect(await read(w, Pieces.size, 9) == whole.file.subdata(in: Pieces.size..<Pieces.size + 9))
    }
}

@Suite struct PurchasedTests {
    private func shelf(_ books: String) throws -> Shelf { try JSONDecoder().decode(Shelf.self, from: Data(#"{"folders":[{"id":"f","parent_id":null,"name":"Papers"}],"ebooks":[\#(books)]}"#.utf8)) }
    /// Whatever folder a book lies in, an animated one too, and what is free or locked is not among them.
    @Test func purchasedIsOneFlatList() throws {
        let s = try shelf(#"{"id":"a","title":"Chapter 10","access":"full","yours":true,"folder_id":"f"},{"id":"b","title":"Chapter 2","access":"full","format":"animated","yours":true},{"id":"c","title":"Free","access":"full","yours":false},{"id":"d","title":"Locked","access":"locked","yours":false}"#)
        #expect(s.purchased?.map(\.id) == ["b", "a"])
    }
    /// An older server says nothing of it: then there is no such choice. Said and none of them theirs: an empty list.
    @Test func anOlderServerHasNoSuchChoice() throws {
        #expect(try shelf(#"{"id":"a","title":"A","access":"full"}"#).purchased == nil)
        #expect(try shelf(#"{"id":"a","title":"A","access":"full","yours":false}"#).purchased == [])
    }
}
