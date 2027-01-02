import Foundation
import Testing
@testable import SpectreloCore

struct WordBookTests {
    private actor Sent { var body = Data(); func keep(_ d: Data) { body = d } }
    @Test func aStoredZipHasTheRightCheckNumbers() {
        #expect(MadeUpEpub.Zip.check(Data("123456789".utf8)) == 0xCBF4_3926)
        let z = MadeUpEpub.book("T", "en")
        #expect(z.starts(with: [0x50, 0x4B, 3, 4]) && z.range(of: Data("application/epub+zip".utf8))?.lowerBound == 38)
    }
    /// A free book is taken once; read, its place comes back in the website's own words.
    @Test func aFreeBookIsTakenAndKeepsItsPlace() async throws {
        let server = MadeUpFiles(), api = server.api()
        let free = try #require(try await api.freeBooks(token: "t").first)
        #expect(free.isEpub && free.mine == nil && free.licence == "CC BY 4.0" && free.source?.host() == "example.org")
        let mine = try await api.take(free: free.id, token: "t"), again = try await api.take(free: free.id, token: "t")
        #expect(mine.id == again.id && mine.opensWords && mine.opens && !mine.opensPages)
        #expect(try await api.freeBooks(token: "t").first?.mine == mine.id)
        try await api.keepPlace(file: mine, cfi: "epubcfi(/6/4!/4/2/1:0)", part: 0.4, token: "t")
        let f = try #require(try await api.ownFiles(token: "t").first { $0.id == mine.id })
        #expect(f.cfi == "epubcfi(/6/4!/4/2/1:0)" && f.progress == 0.4 && f.page == nil)
        #expect(try await api.sections(of: mine.id, token: "t").map(\.anchor) == ["part1.xhtml", "part2.xhtml", "part3.xhtml"])
        #expect(try await api.pieces(of: f, token: "t").whole() == MadeUpEpub.book("A small free reader", "en"))
    }
    /// A mark in an EPUB has no page and no measures: only its place and its words.
    @Test func aMarkInAnEpubIsSentWithItsPlace() async throws {
        let box = Sent()
        let api = API(transport: { r in
            await box.keep(r.httpBody ?? Data())
            return (Data(#"{"data":{"id":"m","kind":"highlight","page":null,"cfi":"epubcfi(/6/2!/4,/2,/4)","quote":"a","colour":"green"}}"#.utf8), 201)
        })
        let f = try JSONDecoder().decode(OwnFile.self, from: Data(#"{"id":"a","title":"N","kind":"epub","current":{"id":"v","bytes":9,"status":"ready"}}"#.utf8))
        let m = try await api.highlight(PickedWords(cfi: "epubcfi(/6/2!/4,/2,/4)", words: " a  b "), .green, in: f, token: "t")
        let sent = try #require(try JSONSerialization.jsonObject(with: await box.body) as? [String: Any])
        #expect(sent["cfi"] as? String == "epubcfi(/6/2!/4,/2,/4)" && sent["page"] is NSNull && sent["rects"] == nil && sent["quote"] as? String == "a b")
        #expect(m.cfi != nil && m.page == nil && m.colour == .green)
    }
    @Test func theAssistantLooksOnlyThroughTickedRecordings() async throws {
        let api = MadeUpAssistant(isNew: true).api()
        let r = try #require(try await api.askRecordings(token: "t").first); #expect(!r.isIncluded && r.lines == 4)
        #expect(try await api.include(recording: r.id, true, token: "t").isIncluded)
        #expect(try await api.askRecordings(token: "t").first?.isIncluded == true)
    }

    /// Only what was looked at is sent, and the file can be searched afterwards.
    @Test func aScanIsReadAndSaved() async throws {
        let api = MadeUpFiles().api(), scan = try #require(try await api.ownFiles(token: "t").first { $0.id == "own-scan" })
        #expect(scan.isScan && !scan.hasText && scan.opens)
        #expect(try await api.scan(of: scan, token: "t").pages.isEmpty)
        try await api.save(scans: [ScanPage(page: 2, text: "Waves", sure: 91, doubts: [], isChecked: true)], in: [.ben, .eng], of: scan, token: "t")
        let s = try await api.scan(of: scan, token: "t"); #expect(s.pages.map(\.page) == [2] && s.pages[0].isRead && s.isEligible)
        #expect(try await api.scanned(2, of: scan, token: "t") == "Waves")
        #expect(try await api.ownFiles(token: "t").first { $0.id == "own-scan" }?.hasText == true)
        try await api.remove(scan: 2, of: scan, token: "t"); #expect(try await api.scan(of: scan, token: "t").pages.isEmpty)
        #expect(ScanTongue.words([.ben, .eng]) == "eng+ben" && ScanTongue.first("ar") == [.eng, .ara])
    }
}
