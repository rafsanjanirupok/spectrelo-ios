import Foundation
@testable import SpectreloCore
import Testing

@Suite struct DeckTests {
    private func file() throws -> Deck.File { let u = URL.temporaryDirectory.appending(path: UUID().uuidString + ".csv"); try Data("a,b\n".utf8).write(to: u); return .init(url: u, name: "cards.csv") }

    @Test func aTableAsksForItsColumnsThenIsAddedOnce() async throws {
        let server = MadeUpPractice(language: "en"), api = server.api(language: "en"), f = try file(); defer { try? FileManager.default.removeItem(at: f.url) }
        let course = try #require(try await api.practiceCourses(token: "x").first?.id), before = try await api.ownQuestions(.init(course: course), token: "x").count
        var p = try await api.deckPreview(f, course: course, token: "x"); #expect(p.asksColumns && p.count == 0 && p.names.count == 2 && p.columns[.front] == nil)
        var c = p.columns; c[.front] = 0; c[.back] = 1
        p = try await api.deckPreview(f, course: course, columns: c, header: true, token: "x")
        #expect(!p.asksColumns && p.count == 2 && p.columns == c && p.skipped == [.duplicate: 1] && p.kinds.first?.kind == .card && p.sample.count == 2)
        // The answer is lost on the way: the same key again adds nothing twice.
        let key = UUID(); await server.set(loses: true)
        await #expect(throws: APIError.self) { _ = try await api.addDeck(f, course: course, topic: nil, columns: c, header: true, key: key, token: "x") }
        let a = try await api.addDeck(f, course: course, topic: nil, columns: c, header: true, key: key, token: "x"); #expect(a.wasDone && a.count == 2)
        #expect(try await api.ownQuestions(.init(course: course), token: "x").count == before + 2)
    }

    @Test func theServersOddShapesAreRead() throws {
        // PHP writes an empty map as an empty list.
        let p = try JSONDecoder().decode(Deck.Preview.self, from: Data(#"{"format":"later","importable":1,"by_type":[],"skipped":[],"mapping":{"front":null},"warnings":[{"code":"new"},{"code":"tags_trimmed","count":3}],"sample":[{"stem":"s"}]}"#.utf8))
        #expect(p.format == nil && p.skipped.isEmpty && p.kinds.isEmpty && p.warnings.count == 1 && p.warnings[0].count == 3 && p.sample.count == 1)
        let s = try JSONDecoder().decode(Deck.Saved.self, from: Data(#"{"filename":"../../x/questions.csv","content":"a","exported":4,"skipped":{"images":2,"cases":0}}"#.utf8))
        #expect(s.name == "questions.csv" && s.left == [.images: 2]); #expect(Deck.most("APKG") == 50 << 20 && Deck.most("csv") == 5 << 20)
    }
}
