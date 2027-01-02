import CoreGraphics
import Foundation
import Testing
@testable import SpectreloCore

struct PageMarksTests {
    @Test func aTurnedPageGivesTheSamePlaceBack() {
        let box = CGRect(x: 10, y: 20, width: 200, height: 400)
        for turn in [0, 90, 180, 270, -90] {
            let s = PageWords.Sheet(box: box, turn: turn), p = CGPoint(x: 0.25, y: 0.125), r = s.place(CGRect(origin: s.point(p), size: .zero))
            #expect(abs(r.minX - p.x) < 1e-9 && abs(r.minY - p.y) < 1e-9)
        }
        // The foot of the page on the left stands at the top left once it is turned to the right.
        #expect(PageWords.Sheet(box: box, turn: 90).place(CGRect(x: 10, y: 20, width: 20, height: 40)) == CGRect(x: 0, y: 0, width: 0.1, height: 0.1))
    }
    @Test func wordsAreFoundUnderAFinger() async throws {
        let words = try #require(PageWords(MadeUpBook.pdf(title: "Waves", pages: 4)))
        // The first line of the text begins 40 points from the left and a little over 264 from the top.
        let one = try #require(await words.words(on: 1, from: CGPoint(x: 0.12, y: 0.459), to: CGPoint(x: 0.12, y: 0.459)))
        let more = try #require(await words.words(on: 1, from: CGPoint(x: 0.12, y: 0.459), to: CGPoint(x: 0.6, y: 0.5)))
        #expect(!one.words.contains(" ") && more.words.hasPrefix(one.words) && more.words.count > one.words.count && more.places.count >= 2)
        #expect(more.places.allSatisfy { CGRect(x: 0, y: 0, width: 1, height: 1).contains($0) })
        #expect(await words.words(on: 9, from: .zero, to: .zero) == nil)
        #expect(PageWords(Data("no file".utf8)) == nil)
    }
    @Test func whatIsLookedUp() {
        let p = PickedWords(page: 1, words: "  (Sound   waves) move, the air ", places: [])
        #expect(p.words == "(Sound waves) move, the air" && p.term == "Sound waves) move, the air" && p.singles.first == "Sound" && p.singles.contains("waves"))
        #expect(PickedWords(page: 1, words: "Waves.", places: []).singles.isEmpty)
        #expect(PickedWords(page: 1, words: "x", places: [CGRect(x: 0.9, y: 0.5, width: 0.4, height: 0.1), .zero]).places.count == 1)
    }
    @Test func gapsKeepTheSignsOutside() {
        var g = GapSentence("Sound is made by  vibrations, which travel."); #expect(g.count == 0 && g.stem == "Sound is made by vibrations, which travel.")
        g.hidden = [4]; #expect(g.stem == "Sound is made by {{c1::vibrations}}, which travel.")
        g.hidden = [0, 1, 6]; #expect(g.stem == "{{c1::Sound is}} made by vibrations, which {{c2::travel}}." && g.count == 2 && OwnBlanks.fault(g.stem) == nil)
        g.hidden = []; #expect(g.hide(["made by", "no such words"]) == 1 && g.hidden == [2, 3])
        var b = GapSentence("শব্দ বাতাসে চলে।"); b.hidden = [2]; #expect(b.stem == "শব্দ বাতাসে {{c1::চলে}}।")
        var signs = GapSentence("a - b"); signs.hidden = [1]; #expect(signs.count == 0 && signs.stem == "a - b")
    }
    @Test func marksAreKeptWithTheirPlace() async throws {
        let api = MadeUpFiles().api(), file = try #require(try await api.ownFiles(token: "t").first)
        let p = PickedWords(page: 2, words: "made up", places: [CGRect(x: 0.1, y: 0.2, width: 0.3, height: 0.02)])
        let m = try await api.highlight(p, .green, note: "n", in: file, token: "t")
        #expect(m.colour == .green && m.quote == "made up" && m.note == "n" && !m.isBookmark && !m.isOld)
        let place = try #require(m.places.first); #expect(m.places.count == 1 && abs(place.minX - 0.1) < 0.001 && abs(place.minY - 0.2) < 0.001 && abs(place.width - 0.3) < 0.001 && abs(place.height - 0.02) < 0.001)
        try await api.recolour(mark: m.id, .pink, token: "t")
        #expect(try await api.marks(in: file, token: "t").first { !$0.isBookmark }?.colour == .pink)
        try await api.note("Why?", id: "x", about: p, in: file, token: "t"); try await api.doubt("Why?", id: "y", about: p, in: file, token: "t")
        try await api.unmark(m.id, token: "t"); #expect(try await api.marks(in: file, token: "t").allSatisfy(\.isBookmark))
        let old = try JSONDecoder().decode(FileMark.self, from: Data(#"{"id":"a","kind":"highlight","page":3,"rects":null,"colour":"mauve","version":1,"on_previous_version":true}"#.utf8))
        #expect(old.isOld && old.places.isEmpty && old.colour == .yellow)
        #expect(try await api.pieces(of: file, token: "t").whole().count == file.bytes)
    }
}
