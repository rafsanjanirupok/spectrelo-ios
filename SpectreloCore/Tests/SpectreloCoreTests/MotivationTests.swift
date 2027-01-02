import Foundation
import Testing
@testable import SpectreloCore

@Suite struct MotivationTests {
    struct Picks: Decodable { struct Pick: Decodable { let date: String, hour: Int, verse: Int, quote: Int }; let verses: Int, quotes: Int, picks: [Pick] }
    let dhaka = TimeZone(identifier: "Asia/Dhaka")!
    var file: URL { URL(filePath: #filePath).deletingLastPathComponent().appending(path: "../../../App/Resources/motivation.json") }

    @Test func picksWhatTheWebsitePicks() throws {
        let p = try JSONDecoder().decode(Picks.self, from: fixture("motivation-picks"))
        #expect(p.picks.count == 20)
        for x in p.picks {
            let date = try Date("\(x.date)T\(String(format: "%02d", x.hour)):30:00+06:00", strategy: .iso8601)
            #expect(Motivation.index(of: p.verses, at: date, in: dhaka) == x.verse)
            #expect(Motivation.index(of: p.quotes, at: date, in: dhaka, extra: 2) == x.quote)
        }
    }
    @Test func everyTextIsThere() throws {
        let m = try JSONDecoder().decode(Motivation.self, from: Data(contentsOf: file))
        #expect(m.verses.count == 59 && m.quotes.count == 241)
        #expect(m.verses.allSatisfy { !$0.ar.isEmpty && !$0.ref.isEmpty && !$0.surah.en.isEmpty && !$0.surah.ar.isEmpty && !$0.en.isEmpty && !$0.bn.isEmpty })
        for q in m.quotes { for l in ["en", "bn", "ar"] { #expect(m.by[q.by]?[l]?.isEmpty == false); if l != q.lang { #expect(q.translation(l)?.isEmpty == false, "\(q.id) \(l)") } } }
        // For lines, only a space may become one that does not break: not one letter or mark differs.
        #expect(m.verses.allSatisfy { v in v.arabicForLines.unicodeScalars.map { $0 == "\u{00A0}" ? " " : $0 }.elementsEqual(v.ar.unicodeScalars) })
        #expect(m.verses.contains { $0.arabicForLines.unicodeScalars.contains("\u{00A0}") })
    }
    @Test func greetsByTheClockOfTheStudent() throws {
        func at(_ h: Int) throws -> Greeting { Greeting(at: try Date("2026-12-29T\(String(format: "%02d", h)):00:00+06:00", strategy: .iso8601), in: dhaka) }
        #expect(try at(4) == .evening); #expect(try at(5) == .morning); #expect(try at(12) == .afternoon); #expect(try at(17) == .evening)
    }
}
