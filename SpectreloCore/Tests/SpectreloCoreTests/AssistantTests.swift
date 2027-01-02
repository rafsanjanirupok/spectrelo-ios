import Foundation
@testable import SpectreloCore
import Testing

@Suite struct AssistantTests {
    private func status(_ more: String) throws -> AIChoice { try JSONDecoder().decode(AIChoice.self, from: Data(#"{"providers":[],"auto_needs_backup":false,"backup_providers":[],\#(more)}"#.utf8)) }

    @Test func whenAIMayAnswer() throws {
        #expect(try status(#""available":true,"enabled":true,"consent":{"given":true},"usage":{"used":3,"limit":20}"#).standing == .ready)
        #expect(try status(#""available":true,"enabled":true,"consent":{"given":false}"#).standing == .off)
        #expect(try status(#""available":true,"enabled":true,"by_default":true,"consent":{"given":false}"#).standing == .idle)
        #expect(try status(#""available":false,"paused":true,"enabled":true"#).standing == .paused && status(#""available":false,"paused":false,"enabled":true"#).standing == .notConnected)
        #expect(try status(#""available":true,"enabled":true"#).standing == .off) // no word about the yes is no yes
        #expect(try status(#""available":true,"enabled":true,"usage":{"used":25,"limit":20}"#).left == 0 && status(#""available":true,"enabled":true,"usage":{"used":2,"limit":20,"own_key":true}"#).left == nil)
    }

    @Test func aQuestionAndItsSources() async throws {
        let made = MadeUpAssistant(isNew: true), api = made.api(); #expect(try await api.askTalks(token: "x").isEmpty)
        let a = try await api.ask("Does the water move?", in: .file("own1"), talk: nil, token: "x")
        #expect(a.new.map(\.kind) == [.question, .answer] && a.talk.askedIn == .file("own1"))
        let c = a.new[1].answer; #expect(c.claims.map(\.basis) == [.source, .inference] && c.claims[1].cites == [1, 2] && c.gaps != nil)
        #expect(c.citations[0].place == .page(file: "own1", 3, section: nil) && c.citations[1].place == .moment(recording: "rec1", second: 754))
        _ = try await api.ask("And sound?", in: .all, talk: a.talk.id, token: "x"); #expect(try await api.askTalk(a.talk.id, token: "x").messages.count == 4)
        try await api.forget(talk: a.talk.id, token: "x"); #expect(try await api.askTalks(token: "x").isEmpty)
    }

    @Test func whatIsNotInThePagesIsSaidAndExplainedOnlyOnce() async throws {
        let made = MadeUpAssistant(isNew: true), api = made.api(), a = try await api.ask("How far is the moon?", in: .all, talk: nil, token: "x")
        #expect(a.new[1].missing == .nothing && a.new[1].answer.claims.isEmpty && a.talk.general(for: a.new[1]) == nil); #expect(await made.used == 0)
        let g = try await api.askGenerally(after: a.new[1].id, talk: a.talk.id, token: "x"), again = try await api.askGenerally(after: a.new[1].id, talk: a.talk.id, token: "x")
        #expect(g == again); #expect(await made.used == 1)
        #expect(try await api.askTalk(a.talk.id, token: "x").general(for: a.new[1]) == g)
    }

    @Test func oldAndOddCitationsAreRead() throws {
        let m = try JSONDecoder().decode(AskMessage.self, from: Data(#"{"id":"m","role":"assistant","kind":"answer","claims":[{"text":"a","cites":[1]},{"cites":[2]}],"citations":[{"n":1,"source_id":"s","source_title":"t","page":2,"origin":"ocr"},{"n":2,"source_id":"s","page":4,"status":"old_version","origin":"ocr","reviewed":true},{"title":"no number"}]}"#.utf8))
        #expect(m.answer.claims.count == 1 && m.answer.claims[0].basis == nil && m.answer.citations.map(\.state) == [.ok, .older] && m.answer.citations.map(\.isUnchecked) == [true, false])
    }

    @Test func aPageInPieces() {
        let page = "One two three. Four\nfive  six?\n\n" + String(repeating: "word ", count: 300) + "end.", all = Reading.pieces(page, around: 20)
        #expect(all[0] == "One two three. Four five six?" && all.allSatisfy { $0.count <= Reading.longest })
        #expect(all.joined(separator: " ") == page.split(whereSeparator: \.isWhitespace).joined(separator: " ")) // no word is lost or changed
        #expect(Reading.pieces(" \n").isEmpty && Reading.pieces(String(repeating: "x", count: 900)).allSatisfy { $0.count <= Reading.longest })
    }

    @Test func explainingCostsOnce() async throws {
        let made = MadeUpAssistant(), api = made.api(), words = try await api.words(file: "own1", page: 3, token: "x"), piece = try #require(Reading.pieces(words).first)
        #expect(try await !api.isExplained(piece, file: "own1", page: 3, language: "en", token: "x"))
        let e = try await api.explain(piece, file: "own1", page: 3, language: "en", token: "x"); #expect(e.missing == nil && !e.wasSaved && e.answer.claims.count == 2)
        #expect(try await api.isExplained(piece, file: "own1", page: 3, language: "en", token: "x")); #expect(try await api.explain(piece, file: "own1", page: 3, language: "en", token: "x").wasSaved); #expect(await made.used == 1)
        #expect(try await api.whyWrongCosts("a", token: "x").hasPages); #expect(try await api.whyWrong("a", token: "x").hint != nil)
        #expect(try JSONDecoder().decode(PageExplanation.self, from: Data(#"{"found":false,"reason":"wrong_language","cached":false}"#.utf8)).missing == .otherLanguage)
    }

    @Test func aReportCarriesTheAnswerOnlyWhenAsked() async throws {
        let seen = Seen(), api = API(transport: { r in seen.add(try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]); return (Data(#"{"data":{}}"#.utf8), 201) })
        try await api.report(ai: .assistant, "m", .notInMyPages, note: " ", answer: nil, token: "x"); try await api.report(ai: .explanation, "e", .wrong, note: "n", answer: "words", token: "x")
        #expect(seen.all[0]["include_answer"] as? Bool == false && seen.all[0]["answer"] is NSNull && seen.all[0]["note"] is NSNull && seen.all[0]["reason"] as? String == "not_in_sources")
        #expect(seen.all[1]["include_answer"] as? Bool == true && seen.all[1]["answer"] as? String == "words")
    }

    @Test func resultsInWords() async throws {
        let made = MadeUpAssistant(), r = try await made.api().explainResults(days: 30, token: "x")
        #expect(!r.isTooEarly && r.findings.count == 3 && r.summary != nil && r.made != nil && r.topics["t4"] == "Reaction rate"); #expect(await made.used == 1)
        #expect(r.findings[0].step == .practice && r.findings[0].topic == "t4" && r.findings[1].step == nil && r.findings[2].step == .review)
        #expect(r.findings.flatMap(\.metrics).allSatisfy { r.metrics[$0] != nil }) // every sentence has its number
        #expect(r.metrics["pace.s1"]?.kind == .pace && r.metrics["pace.s1"]?.seconds == 84 && r.metrics["pace.s1.quick_wrong"]?.of == "Physics")
        func read(_ j: String) throws -> ResultsReading { try JSONDecoder().decode(ResultsReading.self, from: Data(j.utf8)) }
        let few = try read(#"{"status":"too_little_data","attempts":3,"needed":10,"window":{"days":30},"course_id":null}"#); #expect(few.isTooEarly && few.answers == 3 && few.needed == 10 && few.findings.isEmpty)
        let odd = try read(#"{"status":"ok","attempts":12,"needed":10,"summary":"S","findings":[{"text":"F","metric_ids":["new"],"action":{"type":"dance"}},{"metric_ids":[]}],"uncertainty":"","metrics":{"new":{"kind":"later","label":"L","value":null},"bad":7},"topics":[],"cached":true}"#)
        #expect(odd.findings.count == 1 && odd.findings[0].step == nil && odd.metrics["new"]?.kind == .unknown && odd.metrics["bad"] == nil && odd.topics.isEmpty && odd.wasSaved && odd.words == "S\nF")
    }

    @Test func ownThingsAreFound() async throws {
        let hits = try await MadeUpAssistant().api().own(with: "wave", token: "x")
        #expect(hits.map(\.kind) == [.note, .file, .group, .course] && hits[0].subject == "o1" && hits[1].page == 3)
        let none = API(transport: { _ in (Data(#"{"data":[]}"#.utf8), 200) }); #expect(try await none.own(with: "zz", token: "x").isEmpty)
        let odd = API(transport: { _ in (Data(#"{"data":{"viva":[{"id":"v","title":"v"}],"courses":[{"id":"c1","title":"Law","subtitle":null}],"notes":[{"title":"no id"}]}}"#.utf8), 200) })
        #expect(try await odd.own(with: "zz", token: "x").map(\.kind) == [.subject, .oral])
        let said = API(transport: { _ in (Data(#"{"data":{"audio":[{"id":"r","title":"Lecture","subtitle":"1:05","at":65.5}]}}"#.utf8), 200) }); #expect(try await said.own(with: "zz", token: "x").first?.at == 65.5)
    }
    private final class Seen: @unchecked Sendable { private let lock = NSLock(); private var list: [[String: Any]] = []; var all: [[String: Any]] { lock.withLock { list } }; func add(_ j: [String: Any]) { lock.withLock { list.append(j) } } }

    /// The smaller helpers, and the server's odd shapes: numbers that are pairs, lists that are missing.
    @Test func theSmallHelpers() async throws {
        let api = MadeUpAssistant().api()
        let day = try await api.draftDay(token: "x")
        #expect(day.blocks.count == 2 && day.blocks[0].activity == .review && day.blocks[0].start == "17:00" && day.blocks[1].topic == "t1" && day.topics["t1"] == "Waves")
        #expect(day.blocks[0].id != day.blocks[1].id && day.blocks.allSatisfy(\.isReady))
        let week = try await api.weekNote(token: "x"), share = try #require(week.numbers["week.fresh_accuracy"])
        #expect(!week.isTooEarly && week.behind == ["due.backlog"] && share.isShare && share.now == 0.72 && share.before == 0.64 && week.numbers["week.minutes"]?.now == 210 && week.numbers["due.backlog"]?.value == 8)
        let early = try JSONDecoder().decode(WeekNote.self, from: Data(#"{"status":"too_little_data","window":{}}"#.utf8))
        #expect(early.isTooEarly && early.note == nil && early.numbers.isEmpty)
        let parts = try await api.compare("q", answers: ["a": "Force", "b": ""], token: "x")
        #expect(parts.map(\.isAnswered) == [true, false] && parts[0].has == ["Names the quantity"] && parts[0].misses == ["Gives the unit"])
        let lines = try await api.word(mock: "m1", token: "x"), hints = try await api.hints(for: "What is sound?", answer: nil, course: "o1", token: "x")
        #expect(lines.count == 1 && lines[0].key == "topic_cost" && hints.difficulty == 2 && hints.tags.count == 2 && hints.chapter == nil)
        let word = try await api.explain(word: "refraction", language: "en", token: "x"), doubt = try await api.askBooks(about: "d1", token: "x"), answer = try #require(doubt.answer)
        #expect(!word.text.isEmpty && doubt.missing == nil && answer.draft.contains("[1]") && answer.draft.contains("\n\n[1]"))
        let none = try JSONDecoder().decode(DoubtAnswer.self, from: Data(#"{"data":{"id":"d1","ai_proposal":null},"meta":{"found":false,"reason":"nothing_indexed"}}"#.utf8))
        #expect(none.answer == nil && none.missing == .notReadable)
    }
}
