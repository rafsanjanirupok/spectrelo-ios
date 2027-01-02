import Foundation
import Testing
@testable import SpectreloCore

/// Leaderboards, the ordinary dictionary and "Ask AI".
struct PlacesTests {
    private func read<T: Decodable>(_ t: T.Type, _ s: String) throws -> T { try JSONDecoder().decode(T.self, from: Data(s.utf8)) }

    @Test func boardsAreWhatTheServerSays() async throws {
        let api = MadeUpExams(bangla: false).api(language: "en"), l = try await api.leaderboards(token: "t")
        #expect(l.boards.map(\.id) == [BoardLine.chapters, "free-bn"] && !l.isAdmin && l.first?.id == BoardLine.chapters && l.boards[0].periods.count == 5 && l.boards[1].periods == [.week] && !l.boards[1].isSeen)
        let hour = try await api.leaderboard(BoardLine.chapters, period: .hour, token: "t"); #expect(hour.period == .hour && hour.startsAgainIn == 1_201 && !hour.rows.isEmpty && hour.rows.contains { $0.name == nil })
        // A period that is not open is answered with another: the page shows the answer's.
        let other = try await api.leaderboard("free-bn", period: .hour, token: "t"); #expect(other.period == .week && other.rows.isEmpty && !other.line.isSeen && other.startsAgainIn == nil)
        #expect(try await api.leaderboard(BoardLine.chapters, period: .all, token: "t").until == nil)
        await #expect(throws: APIError.self) { _ = try await api.leaderboard("closed", period: .week, token: "t") }
    }
    @Test func oneOddBoardTakesNothingAway() throws {
        let l = try read(BoardList.self, #"{"data":[{"kind":"no key"},{"key":"x","kind":"odd","name":{"en":"X"},"periods":["fortnight","day"],"opens_with":"fortnight","me":{"points":3,"place":2}}],"meta":{"admin":true}}"#)
        #expect(l.isAdmin && l.boards.count == 1 && l.boards[0].periods == [.day] && l.boards[0].opensWith == .day && l.boards[0].name(in: "bn") == "X" && l.first?.me.place == 2)
        #expect(try read(BoardList.self, #"{"data":[]}"#).first == nil)
    }
    /// The countdown goes by the server's clock: a phone that is a day wrong waits no longer.
    @Test func theServersClockCounts() throws {
        let b = try read(Leaderboard.self, #"{"key":"x","period":"hour","now":"2020-01-01T10:50:00Z","until":"2020-01-01T11:00:00Z","rows":[{"place":1,"points":4,"seconds":61,"me":true},{"points":1}]}"#)
        #expect(b.startsAgainIn == 601 && b.rows.count == 1 && b.rows[0].isMe && b.rows[0].seconds == 61)
    }

    @Test func plainMeanings() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        let t = try await api.plainWord("table", token: "t"); #expect(t.study == nil && t.entries.first?.part == "noun" && !t.isFromOldBook)
        let old = try await api.plainWord("wherefore", token: "t"); #expect(old.isFromOldBook && old.entries[0].senses[0].isOld)
        #expect(try await api.plainWord("waves", token: "t").study?.slug == "refraction"); #expect(try await api.plainWord("xyzzy", token: "t").entries.isEmpty)
        #expect(PlainWord.asked(" a ") == nil && PlainWord.asked(" ab ") == "ab" && PlainWord.asked(String(repeating: "x", count: 99))?.count == 80 && PlainWord.asked("তরঙ্গ") == nil)
    }
    @Test func theServerSaysWhichMeaningComesFirst() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        func order(_ w: String) async throws -> WordOrder { WordOrder(try await api.dictionary(.init(words: w), token: "t").words, try await api.plainWord(w, token: "t")) }
        let plain = try await order("balance")
        if case .meaning = plain.lead {} else { Issue.record("the ordinary meaning leads") }
        #expect(plain.short == nil && plain.rest.map(\.id) == ["equilibrium"] && plain.isRelated)
        let ours = try await order("tangent")
        if case .words(let w) = ours.lead { #expect(w.map(\.id) == ["tangent"]) } else { Issue.record("our entry leads") }
        #expect(ours.short?.senses.count == 1 && ours.rest.isEmpty && !ours.isRelated)
        let base = try await order("waves")
        if case .base(let s) = base.lead { #expect(s.slug == "refraction") } else { Issue.record("it says where the word is") }
        #expect(try await order("xyzzy").isEmpty)
    }
    @Test func anOlderServerKeepsTheOldOrder() throws {
        let old = try read(PlainWord.self, #"{"study":null,"plain":[{"word":"table","pos":"n","senses":[{"text":"Furniture."}]}]}"#)
        if case .meaning = WordOrder([], old).lead {} else { Issue.record("nothing of ours: the ordinary meaning") }
        let row = try read(DictionaryEntry.self, #"{"slug":"x","term":"X"}"#), kept = WordOrder([row], old)
        #expect(kept.lead == .none && kept.rest == [row] && !kept.isRelated && WordOrder([row], nil) == kept)
    }
    @Test func aHitInsideATextSaysSo() async throws {
        let api = MadeUpAssistant(language: "en").api(), inside = try await api.own(with: "cork", token: "t")
        #expect(!inside.isEmpty && inside.allSatisfy { !$0.isNamed }); #expect(try await api.own(with: "wave", token: "t").contains(where: \.isNamed))
    }

    @Test func askingForAPlace() async throws {
        let api = MadeUpAssistant(language: "en").api(), key = try await api.askPlace("How do I change my password?", ai: false, token: "t")
        #expect(key.places.map(\.path) == ["/settings"] && key.places[0].steps != nil && key.button == .off && key.excuse == nil)
        let unsure = try await api.askPlace("Where are my exam results?", ai: false, token: "t"); #expect(unsure.isUnsure && unsure.button == .available && unsure.places.count == 2)
        let back = try await api.askPlace("Where are my exam results?", ai: true, token: "t"); #expect(back.asksBack && back.places.isEmpty && back.words != nil)
        let book = try await api.askPlace("boi kothay pabo?", ai: false, token: "t"); #expect(book.button == .usedUp && book.places.last?.path == nil)
        guard case .thing("ebooks", let hit) = book.places.last?.target else { Issue.record("a book is a thing"); return }; #expect(hit?.id == "u1" && hit?.isOwned == true)
        #expect(try await api.askPlace("zzz", ai: false, token: "t").excuse == .off)
        #expect(AskAnswer.asked("?") == nil && AskAnswer.asked(String(repeating: "x", count: 400))?.count == 300)
    }
    /// The question is in the body: an address is written down along its way, a body is not.
    @Test func theQuestionIsNotInTheAddress() async throws {
        let seen = Seen(), api = API(base: URL(string: "https://made.up/api/v1")!, language: "bn") { r in await seen.keep(r); return (Data(#"{"data":{"places":[{"id":"x","title":"leads nowhere"}]}}"#.utf8), 200) }
        let a = try await api.askPlace("a private question", ai: false, token: "t"), r = try #require(await seen.last)
        #expect(r.url?.absoluteString == "https://made.up/api/v1/ai/ask" && a.places.isEmpty && a.button == .off)
        let body = try #require(try JSONSerialization.jsonObject(with: r.httpBody ?? Data()) as? [String: Any]); #expect(body["ai"] as? Bool == false && body["language"] as? String == "bn")
    }
    private actor Seen { private(set) var last: URLRequest?; func keep(_ r: URLRequest) { last = r } }
}
