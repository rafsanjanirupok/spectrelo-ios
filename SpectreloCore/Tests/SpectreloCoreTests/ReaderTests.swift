import CoreGraphics
import Foundation
import Testing
@testable import SpectreloCore

@Suite struct ReaderTests {
    // MARK: Pages

    /// Made up here: page n has a red box in its top left corner, and noise that fills the file.
    static func pdf(_ pages: Int, noise: Int = 0) -> Data {
        let out = NSMutableData(), c = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: nil, nil)!
        for n in 1...pages {
            var box = CGRect(x: 0, y: 0, width: 200, height: 300)
            c.beginPage(mediaBox: &box); c.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1)); c.fill(CGRect(x: 0, y: 250, width: 50, height: 50))
            if noise > 0 {
                var r = UInt64(n), bytes = [UInt8](repeating: 0, count: noise * noise * 4); for i in bytes.indices { r = r &* 6364136223846793005 &+ 1442695040888963407; bytes[i] = UInt8(truncatingIfNeeded: r >> 33) }
                let i = CGImage(width: noise, height: noise, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: noise * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue), provider: CGDataProvider(data: Data(bytes) as CFData)!, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
                c.draw(i, in: CGRect(x: 100, y: 0, width: 100, height: 100))
            }
            c.endPage()
        }
        c.closePDF(); return out as Data
    }
    final class Server: @unchecked Sendable {
        let file: Data, lock = NSLock(); var sent = 0, down: Int?
        init(_ d: Data) { file = d }
        func pages() -> BookPages {
            BookPages(Pieces(URLRequest(url: URL(string: "https://example.com/f")!), length: file.count, transport: { r in
                let p = r.value(forHTTPHeaderField: "Range")!.dropFirst(6).split(separator: "-").map { Int($0)! }
                let down = self.lock.withLock { () -> Int? in if self.down == nil { self.sent += p[1] - p[0] + 1 }; return self.down }
                if let down { if down == 0 { throw APIError.offline }; return (Data(), down) }
                return (self.file.subdata(in: p[0]..<p[1] + 1), 206)
            }, pause: .milliseconds(1)))
        }
    }
    func colour(_ i: CGImage, _ x: Int, _ y: Int) -> [Int] {
        var px = [UInt8](repeating: 0, count: 4)
        let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        c.draw(i, in: CGRect(x: -x, y: y - i.height + 1, width: i.width, height: i.height)); return px.prefix(3).map { $0 > 200 ? 1 : $0 < 60 ? 0 : 2 }
    }

    @Test func drawsAPageAndAPartOfIt() async throws {
        let p = Server(Self.pdf(3)).pages()
        #expect(try await p.open() == 3); #expect(try await p.size(of: 2) == CGSize(width: 200, height: 300))
        let i = try await p.picture(1, width: 400); #expect(i.width == 400 && i.height == 600)
        #expect(colour(i, 20, 20) == [1, 0, 0] && colour(i, 300, 20) == [1, 1, 1] && colour(i, 20, 580) == [1, 1, 1], "the red box stands at the top left")
        let corner = try await p.picture(1, width: 800, part: CGRect(x: 0, y: 0, width: 0.25, height: 0.25)); #expect(corner.width == 200 && corner.height == 300)
        #expect(colour(corner, 190, 190) == [1, 0, 0] && colour(corner, 100, 250) == [1, 1, 1])
        await #expect(throws: BookPages.Trouble.unreadable) { try await p.picture(9, width: 10) }
        await #expect(throws: BookPages.Trouble.unreadable) { try await Server(Data(repeating: 65, count: 5000)).pages().open() }
    }
    @Test func paperChangesColourAndInkStaysReadable() async throws {
        let p = BookPages(Pieces(data: Self.pdf(1)))
        func at(_ tone: BookPages.Tone, _ x: Int, _ y: Int) async throws -> [Int] {
            let i = try await p.picture(1, width: 200, tone: tone); var px = [UInt8](repeating: 0, count: 4)
            let c = CGContext(data: &px, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
            c.draw(i, in: CGRect(x: -x, y: y - i.height + 1, width: i.width, height: i.height)); return px.prefix(3).map(Int.init)
        }
        for tone in BookPages.Tone.allCases {
            let paper = try await at(tone, 150, 150), want = [16, 8, 0].map { Int(tone.paper >> $0 & 255) }
            #expect(zip(paper, want).allSatisfy { abs($0 - $1) <= 2 }, "\(tone): \(paper), wanted \(want)")
        }
    }
    @Test func theMadeUpBookOpens() async throws {
        let p = BookPages(Pieces(data: MadeUpBook.pdf(title: "Waves", pages: 12)))
        #expect(try await p.open() == 12); #expect(try await p.contents().map(\.page) == [1, 4, 7, 10]); _ = try await p.picture(12, width: 300)
    }
    @Test func aBigBookOpensWithoutBeingFetchedWhole() async throws {
        let s = Server(Self.pdf(40, noise: 260)), p = s.pages(); #expect(s.file.count > 5_000_000)
        #expect(try await p.open() == 40); _ = try await p.picture(20, width: 300)
        #expect(s.sent < s.file.count / 3, "\(s.sent) of \(s.file.count)")
    }
    /// A page with a hole in it is never shown, and the book goes on when the line is back.
    @Test func aLostLineNeverShowsHalfAPage() async throws {
        let s = Server(Self.pdf(40, noise: 260)), p = s.pages(); _ = try await p.open(); let whole = try await p.picture(20, width: 100)
        let q = s.pages(); _ = try await q.open(); s.lock.withLock { s.down = 0 }
        await #expect(throws: BookPages.Trouble.file(.offline)) { try await q.picture(20, width: 100) }
        s.lock.withLock { s.down = nil }
        #expect(try await q.picture(20, width: 100).dataProvider?.data as Data? == whole.dataProvider?.data as Data?)
        s.lock.withLock { s.down = 403 }
        await #expect(throws: BookPages.Trouble.file(.refused)) { try await q.picture(30, width: 100) }
    }

    // MARK: Place and bookmarks

    func book(_ more: String = "", marks: [Int] = []) throws -> OpenEbook { try JSONDecoder().decode(OpenEbook.self, from: Data(#"{"id":"a","title":"T","bytes":9,"version":"v","access":"full","page":10,"pages":50,"read_at":"2026-12-29T10:00:00Z","bookmarks":\#(marks)\#(more)}"#.utf8)) }
    let ten = Date(timeIntervalSince1970: 1_798_538_400) // 29 December 2026, 10:00 UTC

    @Test func theNewerPlaceWins() throws {
        let b = try book(); #expect(b.ebook.readAt == ten)
        var p = ReadingPlaces(); #expect(p.start(b.ebook) == 10)
        p.turned(b.ebook, to: 30, of: 50, at: ten - 60); #expect(p.start(b.ebook) == 10, "read on another device since")
        p.turned(b.ebook, to: 31, of: 50, at: ten + 60); #expect(p.start(b.ebook) == 31 && p.start(b.ebook, pages: 20) == 20)
        #expect(try JSONDecoder().decode(ReadingPlaces.self, from: JSONEncoder().encode(p)) == p)
    }
    @Test func aPreviewHasItsOwnPlace() throws {
        let full = try book().ebook, sample = try JSONDecoder().decode(Ebook.self, from: Data(#"{"id":"a","title":"T","access":"preview"}"#.utf8))
        var p = ReadingPlaces(); p.turned(sample, to: 3, of: 5, at: ten + 60); #expect(p.start(sample) == 3 && p.start(full) == 10)
    }
    @Test func bookmarksFromTwoDevicesAreBothKept() async throws {
        let b = try book(marks: [4, 9]); var p = ReadingPlaces()
        p.mark(b.ebook, 7, true); p.mark(b.ebook, 4, false); #expect(p.bookmarks(b) == [7, 9])
        p.turned(b.ebook, to: 12, of: 50, at: ten + 5)
        final class Box: @unchecked Sendable { var body: [String: Any] = [:] }; let box = Box()
        // 20 was set on the website meanwhile.
        let api = API { r in if r.httpMethod == "PUT" { box.body = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]; return (Data("{}".utf8), 200) }; return (Data(#"{"data":{"id":"a","title":"T","access":"full","bookmarks":[4,9,20]}}"#.utf8), 200) }
        let going = try #require(p[b.ebook]); try await api.send(going, for: b.ebook, token: "t")
        #expect(box.body["bookmarks"] as? [Int] == [7, 9, 20] && box.body["page"] as? Int == 12)
        p.mark(b.ebook, 30, true); p.sent(b.ebook, going); let rest = try #require(p[b.ebook])
        #expect(!rest.waits && rest.added == [30] && rest.removed.isEmpty && rest.needsSending)
    }
    /// Found with two phones on the practice server: a bookmark alone sent the book back to page 1.
    @Test func aBookmarkOrAnOldPlaceNeverMovesTheBookBack() async throws {
        final class Box: @unchecked Sendable { var sent: [[String: Any]] = [] }; let box = Box()
        let api = API { r in if r.httpMethod == "PUT" { box.sent.append(try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]); return (Data("{}".utf8), 200) }; return (Data(#"{"data":{"id":"a","title":"T","access":"full","page":41,"pages":50,"read_at":"2026-12-29T12:00:00Z","bookmarks":[4]}}"#.utf8), 200) }
        let e = try JSONDecoder().decode(Ebook.self, from: Data(#"{"id":"a","title":"T"}"#.utf8)) // the shelf as it was before
        var p = ReadingPlaces(); p.mark(e, 9, true); #expect(p.start(e) == 1)
        try await api.send(p[e]!, for: e, token: "t"); #expect(box.sent.count == 1 && box.sent[0]["page"] as? Int == 41 && box.sent[0]["bookmarks"] as? [Int] == [4, 9])
        var old = ReadingPlaces(); old.turned(e, to: 6, of: 50, at: ten) // two hours before the other device
        try await api.send(old[e]!, for: e, token: "t", now: ten + 9000); #expect(box.sent.count == 1, "nothing to send")
        var new = ReadingPlaces(); new.turned(e, to: 44, of: 50, at: ten + 8000)
        try await api.send(new[e]!, for: e, token: "t", now: ten + 8004); #expect(box.sent.count == 2 && box.sent[1]["page"] as? Int == 44 && box.sent[1]["bookmarks"] == nil)
    }
    @Test func aPageTurnedWhileSendingStillWaits() throws {
        let e = try book().ebook; var p = ReadingPlaces(); p.turned(e, to: 11, of: 50, at: ten); let going = p[e]!
        p.turned(e, to: 12, of: 50, at: ten + 1); p.sent(e, going); #expect(p[e]!.waits && p[e]!.page == 12)
        p.sent(e, p[e]!); #expect(!p[e]!.needsSending)
    }
    @Test func searchesInTheBook() async throws {
        let h = try await API { r in #expect(r.url!.query()!.contains("q=")); return (Data(#"{"data":[{"page":3,"snippet":["the ","ক","ি wave"]},{"page":8,"snippet":"plain"}],"total":2,"truncated":false,"text":"all"}"#.utf8), 200) }.search(book().ebook, for: "ক", token: "t")
        #expect(h.data[0].snippet.match == "কি" && h.data[0].snippet.after == " wave" && h.data[1].snippet.before == "plain")
    }

    @Test func theNextStudentFindsNothingOfTheLast() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); defer { try? FileManager.default.removeItem(at: place) }
        let vault = MemoryVault(["token": "abc"])
        let k = AccountKeeper(api: API { r in (Data(r.httpMethod == "GET" ? #"{"data":{"folders":[],"ebooks":[{"id":"a","title":"T"}]}}"#.utf8 : "{}".utf8), 200) }, vault: vault, folder: place)
        #expect(k.shelf() == nil); let s = try await k.newShelf(token: "abc"); #expect(s.ebooks.count == 1 && k.shelf() == s)
        var p = ReadingPlaces(); p.turned(s.ebooks[0], to: 4, of: 9, at: ten); k.keep(p); #expect(k.places() == p)
        await k.signOut(); #expect(k.shelf() == nil && k.places() == ReadingPlaces())
        _ = try await k.newShelf(token: "abc"); #expect(k.shelf() == nil, "an answer that comes after signing out is not kept")
    }
}
