import Foundation
@testable import SpectreloCore
import Testing

@Suite struct PracticeTests {
    /// A clock the test moves by hand.
    final class Hand: @unchecked Sendable { var at = serverDate("2026-12-29T06:00:00Z")! }
    let zone = TimeZone(identifier: "Asia/Dhaka")!
    func made(_ hand: Hand = Hand(), empty: Bool = false) -> MadeUpPractice { MadeUpPractice(language: "en", isEmpty: empty, now: { hand.at }) }
    func read<T: Decodable>(_ s: String, _ t: T.Type) throws -> T { try JSONDecoder().decode(T.self, from: Data(s.utf8)) }

    // MARK: Reading

    @Test func aFullQuestionIsRead() throws {
        let q = try read(#"{"id":"q","type":"single_best","variant":null,"version":3,"course_id":"c","course":{"id":"c","name":"Physics"},"topic_id":"t","topic":{"id":"t","name":"Waves"},"status":"retired","archived_at":null,"flagged_at":"2026-12-28T10:00:00.000000Z","case_set_id":null,"case_set":null,"stem":"What?","options":[{"id":"a","text":"One"},{"id":"b"},{"id":"c","text":"Three"}],"correct_option_ids":["c"],"model_answer":null,"explanation":"So","mnemonic":null,"difficulty":4,"tags":["hard"],"past_papers":[{"label":"Dhaka","year":2024}],"attempts_count":7,"marking":null,"pictures":null,"media":null,"new_field":{"x":1}}"#, OwnQuestion.self)
        #expect(q.kind == .choice && q.isMarked && q.isRetired && q.canEdit && q.options.map(\.id) == ["a", "c"] && q.key.right == ["c"] && q.key.explanation == "So")
        #expect(q.topic?.name == "Waves" && q.papers == [.init(label: "Dhaka", year: 2024)] && q.tags == ["hard"] && q.attempts == 7 && q.flaggedAt != nil)
        let odd = try read(#"{"id":"q","type":"hologram"}"#, OwnQuestion.self); #expect(odd.kind == nil && !odd.isMarked && !odd.canEdit)
    }
    @Test func picturesAndPartsAreRead() throws {
        let c = try read(#"{"id":"q","type":"image_occlusion","media":{"kind":"occlusion","mode":"hide_all","target":"b1","image":null,"boxes":[{"id":"b1","shape":"ellipse","x":0.1,"y":0.2,"w":0.3,"h":0.1},{"id":"b2"}]}}"#, OwnQuestion.self)
        guard case .covered(_, let boxes, let target, let all)? = c.media else { Issue.record("covered"); return }
        #expect(boxes.count == 1 && boxes[0].isRound && target == "b1" && all && !c.canEdit)
        let w = try read(#"{"id":"q","type":"structured","parts":[{"id":"a","prompt":"P","marks":3,"points":["x","y"]}],"marking":{"time_minutes":8}}"#, OwnQuestion.self)
        #expect(w.marks == 3 && w.minutes == 8 && w.key.parts?.first?.points == ["x", "y"])
    }
    @Test func blanksAreReadAndChecked() {
        #expect(OwnBlanks.pieces("In {{c1::water::a liquid}} fast") == [.words("In "), .blank(answer: "water", hint: "a liquid"), .words(" fast")])
        #expect(OwnBlanks.fault("No blank") == .noBlank && OwnBlanks.fault("{{c1::}}") == .empty && OwnBlanks.fault("{{c1::a}} {{c2::b") == .unbalanced && OwnBlanks.fault("{{c1::a}}") == nil)
    }
    @Test func numbersAreReadAsPeopleTypeThem() {
        #expect(OwnNumber.read("১২.৫") == 12.5 && OwnNumber.read("١٢٫٥") == 12.5 && OwnNumber.read("12,5") == 12.5 && OwnNumber.read("1,234,567") == 1_234_567 && OwnNumber.read("1.234,5") == 1234.5 && OwnNumber.read("−3 m/s", unit: "m/s") == -3)
        #expect(OwnNumber.read("ten") == nil && OwnNumber.read("") == nil && OwnNumber.isUnclear("1,500") && !OwnNumber.isUnclear("0,500") && !OwnNumber.isUnclear("1500"))
    }

    // MARK: Practising

    @Test func aSessionGoesOnWhereItStopped() async throws {
        let api = made().api(language: "en"); var run = PracticeRun(try await api.practice("ps1", token: "t"))
        #expect(run.session.items.count == 10 && run.answered == 3 && run.item?.id == "oq4" && run.item?.question.key.model == nil)
        run.show(try await api.showKey(of: "oq4", in: "ps1", token: "t"), for: "oq4"); #expect(run.item?.isOpen == true && run.item?.question.key.model != nil)
        var r = PracticeResponse(); let card = try #require(run.item?.question); #expect(!r.answers(card)); r.rating = .good; #expect(r.answers(card))
        run.take(try await api.send(PracticeAnswer(session: "ps1", question: card, response: r, shown: .now, zone: zone), token: "t"), for: "oq4")
        #expect(run.answered == 4 && run.item?.attempt?.isRated == true && run.score.rated == 1)
    }
    @Test func anAnswerSentTwiceCountsOnce() async throws {
        let m = made(), api = m.api(language: "en"), id = try await api.startPractice(PracticeSetup(questions: ["oq1", "oq2"]), token: "t"), s = try await api.practice(id, token: "t")
        #expect(s.items.map(\.id) == ["oq1", "oq2"] && s.items[0].question.key.right == nil)
        let a = PracticeAnswer(session: id, question: s.items[0].question, response: PracticeResponse(selected: ["a"]), shown: .now, zone: zone)
        await m.set(loses: true); await #expect(throws: APIError.offline) { try await api.send(a, token: "t") }
        let o = try await api.send(a, token: "t"); #expect(o.attempt?.result == .correct && o.key?.right == ["a"])
        #expect(try await api.practiceRows(token: "t").first { $0.id == id }?.answered == 1)
    }
    @Test func whatWasShownFirstCountsForNothing() async throws {
        let api = made().api(language: "en"), id = try await api.startPractice(PracticeSetup(questions: ["oq12"]), token: "t")
        var run = PracticeRun(try await api.practice(id, token: "t")); run.show(try await api.showKey(of: "oq12", in: id, token: "t"), for: "oq12")
        let q = try #require(run.item?.question); run.take(try await api.send(PracticeAnswer(session: id, question: q, response: PracticeResponse(selected: ["a"]), shown: .now, zone: zone), token: "t"), for: "oq12")
        #expect(run.score.shown == 1 && run.score.marked == 0 && run.score.firstTries == 0)
    }
    @Test func aRetiredQuestionIsPassedOver() async throws {
        let api = made().api(language: "en"), id = try await api.startPractice(PracticeSetup(questions: ["oq1"]), token: "t"), q = try await api.practice(id, token: "t").items[0].question
        try await api.stepQuestion("oq1", .retire, token: "t")
        let o = try await api.send(PracticeAnswer(session: id, question: q, response: PracticeResponse(selected: ["a"]), shown: .now, zone: zone), token: "t"); #expect(o.attempt == nil && o.isGone)
    }
    @Test func statementsAndPointsAreCounted() throws {
        let q = try read(#"{"id":"q","type":"multiple_tf","options":[{"id":"a","text":"A"},{"id":"b","text":"B"},{"id":"c","text":"C"}],"correct_option_ids":["a"],"marking":{"penalty":0.25}}"#, OwnQuestion.self)
        var r = PracticeResponse(); r.say(true, about: "a", in: q); r.say(true, about: "b", in: q); #expect(r.selected == ["a:t", "b:t"])
        let m = PracticeStatementMarks(q, r); #expect(m.right == 1 && m.wrong == 1 && m.blank == 1 && m.earned == 0.75)
        r.say(nil, about: "b", in: q); #expect(r.selected == ["a:t"])
        let own = PracticeSelfMarks([.init(id: "a", prompt: "", marks: 3, points: ["x", "y"])], ticked: ["a.0"]); #expect(own.earned == 1.5 && own.most == 3 && PracticeRating.suggested(1.5, of: 3) == .hard)
    }
    @Test func reviewAndMistakes() async throws {
        let api = made().api(language: "en"), r = try await api.practiceReview(token: "t"); #expect(r.due == 8 && r.cap == 20 && !r.isCapped && r.oldest != nil)
        let id = try await api.startReview(token: "t"); #expect(try await api.practice(id, token: "t").isReview)
        let wrong = try await api.mistakes(days: 30, token: "t"), lost = try await api.forgotten(token: "t"); #expect(wrong.map(\.count) == [3, 2] && lost.map(\.id) == ["oq4"])
        let full = try read(#"{"due":30,"today":{"reviews_done":20,"review_cap":20,"review_left":0,"new_done":0,"new_cap":null},"catch_up":{"backlog":30,"per_day":20,"incoming_per_day":5,"days":null,"finish_on":null},"exam_pull":{"count":4,"exam":{"name":"Final","days_left":3}}}"#, PracticeReview.self)
        #expect(full.isCapped && full.catchUp?.days == nil && full.beforeExam == 4 && full.exam == "Final" && full.examIn == 3)
    }
    @Test func theSetupChoosesQuestions() async throws {
        let api = made().api(language: "en"); var s = PracticeSetup(topics: ["t4"]); #expect(try await api.practiceCount(s, token: "t") == 2)
        s.kinds = [.several]; #expect(try await api.practiceCount(s, token: "t") == 1); s = PracticeSetup(); s.onlyFlagged = true; #expect(try await api.practiceCount(s, token: "t") == 1)
    }

    // MARK: The bank

    private func work(_ k: CitedWork.Kind, _ t: String, _ by: [CitedPerson], _ home: String = "", _ year: Int? = 2024) -> CitedWork { var w = CitedWork(); w.kind = k; w.title = t; w.authors = by; w.container = home; w.year = year; return w }
    @Test func citationsAsTheStylesWantThem() {
        let ada = CitedPerson(family: "Example", given: "Ada P."), ben = CitedPerson(family: "Sample", given: "Jean-Paul"), group = CitedPerson(literal: "Made-up Study Group")
        var a = work(.article, "Waves in the mind", [ada, ben, group], "Journal of Made-up Studies"); a.containerShort = "J Made Up Stud"; a.month = 7; a.day = 25; a.volume = "38"; a.issue = "4"; a.pages = "2603-2615"; a.doi = "10.1000/x.1"
        #expect(CitedLine(a, .apa).plain == "Example, A. P., Sample, J.-P., & Made-up Study Group. (2024). Waves in the mind. Journal of Made-up Studies, 38(4), 2603–2615. https://doi.org/10.1000/x.1")
        #expect(CitedLine(a, .apa).parts.filter(\.isItalic).map(\.words) == ["Journal of Made-up Studies", "38"])
        #expect(CitedLine(a, .vancouver).plain == "Example AP, Sample JP, Made-up Study Group. Waves in the mind. J Made Up Stud. 2024 Jul 25;38(4):2603-15. doi:10.1000/x.1")
        var b = work(.book, "A small book of light", [ada]); b.edition = "7"; b.publisher = "Example Press"; b.place = "Dhaka"
        #expect(CitedLine(b, .apa).plain == "Example, A. P. (2024). A small book of light (7th ed.). Example Press."); #expect(CitedLine(b, .vancouver).plain == "Example AP. A small book of light. 7th ed. Dhaka: Example Press; 2024.")
        var c = work(.chapter, "Shadows", [ben], "All about light"); c.editors = [ada, CitedPerson(family: "Third", given: "Cy")]; c.publisher = "Example Press"; c.place = "Dhaka"; c.pages = "93-113"
        #expect(CitedLine(c, .apa).plain == "Sample, J.-P. (2024). Shadows. In A. P. Example & C. Third (Eds.), All about light (pp. 93–113). Example Press.")
        #expect(CitedLine(c, .vancouver).plain == "Sample JP. Shadows. In: Example AP, Third C, editors. All about light. Dhaka: Example Press; 2024. p. 93-113.")
        var w = work(.website, "Rain", [group], "Made-up Study Group", nil); w.url = "https://example.com/rain"; w.accessed = "2026-05-05"; w.place = "Dhaka"
        #expect(CitedLine(w, .apa).plain == "Made-up Study Group. (n.d.). Rain. Retrieved May 5, 2026, from https://example.com/rain")
        #expect(CitedLine(w, .vancouver).plain == "Made-up Study Group. Rain [Internet]. Dhaka: Made-up Study Group [cited 2026 May 5]. Available from: https://example.com/rain")
        #expect(CitedLine(work(.article, "Nobody wrote it", [], "Journal of Made-up Studies"), .apa).plain == "Nobody wrote it. (2024). Journal of Made-up Studies.")
        let many = (1...22).map { CitedPerson(family: "Writer\($0)", given: "A") }
        #expect(CitedLine.apaAuthors(many).hasSuffix("Writer19, A., . . . Writer22, A.")); #expect(CitedLine.apaAuthors(Array(many.prefix(20))).hasSuffix("Writer19, A., & Writer20, A.")); #expect(CitedLine.vancouverAuthors(many).hasSuffix("Writer6 A, et al"))
        #expect(["3rd edition", "1", "13", "Rev."].map(CitedLine.edition) == ["3rd ed.", "", "13th ed.", "Rev. ed."]); #expect(["284-287", "99-101", "e1234"].map(CitedLine.shortPages) == ["284-7", "99-101", "e1234"])
        #expect(CitedLine.list([c, a], .apa)[0].hasPrefix("Example")); #expect(CitedLine.list([c, a], .vancouver)[0].hasPrefix("1. Sample"))
    }
    @Test func filesOfOtherReferencePrograms() throws {
        var a = work(.article, "Waves & rain: 50% of it", [CitedPerson(family: "Example", given: "Ada"), CitedPerson(literal: "Made-up Group and Friends")], "Journal of Made-up Studies"); a.volume = "3"; a.issue = "2"; a.pages = "10-19"; a.doi = "10.1000/x.1"; a.month = 3; a.tags = ["waves", "rain"]; a.origin = "import"
        for text in [ReferenceFile.ris([a]), ReferenceFile.bibtex([a])] { let f = try #require(ReferenceFile(text)); #expect(f.skipped == 0); #expect(f.works == [a]) }
        let bib = #"@comment{no} @string{jm = "Made-up Journal"} @article{k1, author = {M{\"u}ller, Jos\'{e} and Ann van der Berg and {A and B Society}}, title = "The {DNA} of rain", journal = jm # { B}, year = 2020, month = mar, pages = {1--9}} @book{k2, author = {X}} @misc{k3, title = {Page}, url = {https://example.com/a}} @article{broken, title = {"#
        let f = try #require(ReferenceFile(bib)); #expect(f.works.count == 2 && f.skipped == 2); let m = f.works[0]
        #expect(m.authors == [CitedPerson(family: "Müller", given: "José"), CitedPerson(family: "van der Berg", given: "Ann"), CitedPerson(literal: "A and B Society")]); #expect(m.title == "The DNA of rain" && m.container == "Made-up Journal B" && m.month == 3 && m.pages == "1-9"); #expect(f.works[1].kind == .website)
        let ris = "TY  - JOUR\r\nAU  - Example, Ada\r\nTI  - One title\r\nthat goes on\r\nPY  - 2020/05/06/\r\nSP  - 5\r\nEP  - 9\r\nAN  - PMID: 12345\r\nER  - \r\nTY  - BOOK\r\nER  - \r\n"
        let r = try #require(ReferenceFile(ris)); #expect(r.works.count == 1 && r.skipped == 1); let o = r.works[0]; #expect(o.title == "One title that goes on" && o.year == 2020 && o.month == 5 && o.day == 6 && o.pages == "5-9" && o.pmid == "12345")
        #expect(ReferenceFile("only words") == nil)
    }
    @Test func referencesAndWhatTheyBelongTo() async throws {
        let api = made().api(language: "en"); let all = try await api.references(token: "x"); #expect(all.count == 2 && all[0].links == 1)
        let f = try await api.findWork("10.1000/made-up.2", token: "x"); #expect(f.existing == nil && f.work.twin(in: all) == nil && all[0].work.twin(in: all)?.id == "ref1")
        let r = try await api.save(work: f.work, id: nil, token: "x"); let q = try #require(try await api.linkable(.questions, search: "", token: "x").first)
        try await api.link(r.id, to: .questions, q.thing, isOn: true, token: "x"); #expect(try await api.references(of: .questions, q.thing, token: "x").map(\.id) == [r.id]); #expect(try await api.reference(r.id, token: "x").linked.first?.name == q.name)
        try await api.link(r.id, to: .questions, q.thing, isOn: false, token: "x"); #expect(try await api.references(of: .questions, q.thing, token: "x").isEmpty)
        try await api.put(r.id, in: .references, away: true, token: "x"); #expect(try await api.awayReferences(token: "x").map(\.id) == [r.id]); try await api.delete(r.id, in: .references, token: "x"); #expect(try await api.references(token: "x").count == 2)
    }
    @Test func labelsAreCoveredMovedAndSaved() async throws {
        let api = made().api(language: "en"), t = "x", picture = try #require(try await api.ownPictures(token: t).first?.picture)
        var d = CoveredDraft(prompt: "What is it?", course: "k1"); #expect(d.fault == .noPicture); d.picture = picture; #expect(d.fault == .noCovers)
        #expect(LabelCover.drawn(from: (0.5, 0.5), to: (0.505, 0.505)) == nil); let r = try #require(LabelCover.drawn(from: (0.5, 0.6), to: (0.2, 0.4)))
        let first = d.add(x: r.x, y: r.y, w: r.w, h: r.h); #expect(first == "b1" && d.fault == .noLabel(1)); var c = try #require(d.covers.first); #expect(c.x == 0.2 && c.w == 0.3 && c.h == 0.2)
        let far = c.moved(5, 5); #expect(far.x == 0.7 && far.y == 0.8); let small = c.resized(.topLeft, 5, 5); #expect(small.w == LabelCover.least && small.h == LabelCover.least)
        c.label = "Heart"; d.put(c); d.add(x: 0.7, y: 0.1, w: 0.1, h: 0.1, isRound: true, label: "heart "); #expect(d.isTwice(c) && d.fault == nil)
        #expect(d.cover(at: 0.75, 0.15)?.id == "b2" && d.cover(at: 0.705, 0.105) == nil); d.undo(); #expect(d.covers.count == 1); d.redo(); #expect(d.covers.count == 2)
        let kept = try await api.save(covered: d, token: t); #expect(kept.covers.map(\.label) == ["Heart", "heart"])
        var again = CoveredDraft(try await api.coveredSet(kept.id, token: t)); #expect(again.covers.count == 2 && again.withoutChoice == again); again.remove("b2"); #expect(again.covers.count == 1)
        let less = try await api.save(covered: again, token: t); #expect(less.covers.count == 1); try await api.delete(covered: kept.id, token: t)
        await #expect(throws: (any Error).self) { try await api.coveredSet(kept.id, token: t) }
    }
    @Test func readWordsBecomeLabels() {
        let words: [LabelReader.Word] = [.init(text: "Lung", sureness: 0.9, x: 0.6, y: 0.5, w: 0.1, h: 0.04), .init(text: "Heart", sureness: 0.9, x: 0.1, y: 0.1, w: 0.1, h: 0.04), .init(text: "x", sureness: 0.5, x: 0.3, y: 0.3, w: 0.02, h: 0.04), .init(text: "BIG", sureness: 0.9, x: 0, y: 0, w: 0.9, h: 0.5)]
        #expect(LabelReader.labels(words, shape: 1, besides: []).map(\.label) == ["Heart", "Lung"])
        let single: [LabelReader.Word] = [.init(text: "ventricle", sureness: 0.9, x: 0.17, y: 0.101, w: 0.1, h: 0.04), .init(text: "Left", sureness: 0.8, x: 0.1, y: 0.1, w: 0.05, h: 0.04), .init(text: "Aorta", sureness: 0.9, x: 0.6, y: 0.1, w: 0.1, h: 0.04), .init(text: "xx", sureness: 0.3, x: 0.5, y: 0.5, w: 0.1, h: 0.04), .init(text: "Big", sureness: 0.9, x: 0.2, y: 0.5, w: 0.3, h: 0.3)]
        #expect(LabelReader.joined(single, shape: 1).map(\.text) == ["Left ventricle", "Aorta"])
        #expect(LabelReader.labels(words, shape: 1, besides: [LabelCover(id: "b1", x: 0.05, y: 0.05, w: 0.3, h: 0.2)]).map(\.label) == ["Lung"])
    }
    @Test func aStudyPackNamesItsPlaces() async throws {
        var w = PackWish(from: .file("own1", pages: 12), course: nil, page: 11); #expect(w.first == 11 && w.last == 12 && !w.isReady); w.cards = 0; #expect(w.isReady); w.first = 1; #expect(!w.isReady)
        let api = MadeUpAssistant().api(), pack = try await api.studyPack(PackWish(from: .file("own1", pages: 12), course: "o1"), token: "x")
        #expect(pack.cards == 1 && pack.terms.count == 1 && pack.outline.first?.place == .page(1)); #expect(pack.note { _ in "p" }.hasPrefix("- What a wave is (p)\n  - A wave"))
        let sound = try await api.studyPack(PackWish(from: .recording("au1"), course: "o1"), token: "x"); #expect(sound.outline.first?.place == .second(10)); try await api.keep(terms: pack.terms, course: nil, token: "x")
    }
    @Test func aRecordingIsHeardCorrectedAndTurnedIntoText() async throws {
        let api = made().api(language: "en"), t = "x"; var all = try await api.recordings(token: t); #expect(all.map(\.id) == ["au1", "au2"]); #expect(all[0].courseName == "Physics" && all[0].lineCount == 5 && all[0].noteCount == 1 && all[0].textBy == .phone && all[1].textBy == nil)
        var r = try await api.recording("au1", token: t); #expect(r.lines.count == 5 && r.notes.first?.at == 24); #expect(r.lines[3].isUnsure && !r.lines[0].isUnsure); #expect(r.goesOn == 22)
        #expect(Recording.line(at: 0.5, in: r.lines) == nil && Recording.line(at: 13, in: r.lines) == 1 && Recording.line(at: 500, in: r.lines) == 4); #expect(Recording.find("ENERGY wave", in: r.lines) == [1] && Recording.find(" ", in: r.lines).isEmpty)
        #expect(Recording.clock(65.9) == "1:05" && Recording.clock(3725) == "1:02:05"); #expect(Recording.copy(Array(r.lines.prefix(1))) == "[0:01] Today we look at waves.")
        let better = try await api.correct(line: "sl3", "Speed is wavelength × frequency.", token: t); #expect(better.first == "Speed is wavelength times frequency." && !better.isUnsure); let back = try await api.correct(line: "sl3", nil, token: t); #expect(back.first == nil && back.text == "Speed is wavelength times frequency.")
        let n = try await api.note(on: "au1", at: 3, "First", token: t); try await api.change(soundNote: n.id, "Earlier", token: t); r = try await api.recording("au1", token: t); #expect(r.notes.map(\.words).first == "Earlier"); try await api.delete(soundNote: n.id, token: t); r = try await api.recording("au1", token: t); #expect(r.notes.count == 1)
        try await api.heard(recording: "au1", at: 40, of: 60, token: t); r = try await api.recording("au1", token: t); #expect(r.position == 40)
        let sound = try await api.fetchSound(api.sound(of: "au1", token: t)); #expect(try Data(contentsOf: sound) == MadeUpSounds.sound)
        r = try await api.keep(lines: [HeardLine(start: 1, end: 2, text: "Hello", sureness: 0.9)], of: "au2", language: "en", token: t); #expect(r.lines.map(\.text) == ["Hello"] && r.textBy == .phone); r = try await api.deleteText(of: "au2", token: t); #expect(r.lines.isEmpty && r.textBy == nil)
        let can = try await api.textMakers(token: t); #expect(can.isReady && can.companies.first?.learns == .no); let job = try await api.makeText(of: "au2", by: "madeup", language: nil, afresh: false, token: t); #expect(job.way == .whole && job.all == 1); let p = try await api.piece(0, of: "au2", cut: nil, seconds: nil, token: t); #expect(p.isDone && p.item?.textBy == .company("Example AI"))
        let new = try await api.add(recording: .init(field: "file", name: "a.m4a", type: "audio/mp4", source: .data(Data("sound".utf8))), title: "Optics", course: "k1", seconds: 12, isOwn: true, token: t) { _ in }; #expect(new.title == "Optics"); try await api.delete(new.id, in: .audio, token: t); all = try await api.recordings(token: t); #expect(all.count == 2); try await api.restore(new.id, in: .audio, token: t); all = try await api.recordings(token: t); #expect(all.first?.title == "Optics")
    }
    @Test func linesThePhoneHeardAreTidied() {
        let h = HeardLine.tidy([.init(start: 5, end: 6, text: "b", sureness: 1.4), .init(start: 1, end: 2, text: " a  a ", sureness: nil), .init(start: 2.5, end: 3, text: "A a", sureness: nil), .init(start: 4, end: 4.5, text: " ", sureness: nil)])
        #expect(h == [.init(start: 1, end: 2, text: "a a", sureness: nil), .init(start: 5, end: 6, text: "b", sureness: 1)])
        #expect(DraftWish(from: .recording("r", from: 12.5), course: "c").body["to_ms"] as? Int == 612_500)
    }
    @Test func wordsOfFilesForAnotherTool() async throws {
        let p = try read(#"{"total_chars":29,"items":[{"source":{"id":"s","title":"Optique générale","author":"A. Author","licence":"CC BY 4.0","licence_url":"https://example.com/by","version":2},"personal_use_only":false,"page_from":2,"page_to":3,"chars":29,"pages":[{"page":2,"text":"Light is a wave.","chars":16},{"page":3,"text":"","chars":0},{"page":4,"title":"Colour","text":"Red.","chars":4}]},{"source":{"id":"t","title":"আলো","version":1},"personal_use_only":true,"page_from":1,"page_to":1,"pages":[]}]}"#, SourcePacket.self)
        let l = SourcePacket.Labels(title: "Source packet", made: "Made with Spectrelo.", exported: "Exported", author: "Author", licence: "Licence", version: "File version", pages: "Pages", page: "Page", personal: "Personal use only", noLicence: "No licence recorded", empty: "(no text on this page)")
        let md = p.written(markdown: true, l, on: "29 October 2026"), txt = p.written(markdown: false, l, on: "29 October 2026")
        #expect(md.hasPrefix("# Source packet\n\nExported: 29 October 2026")); #expect(md.contains("## Optique générale\n\n- Author: A. Author\n- Licence: CC BY 4.0 (https://example.com/by)\n- File version: 2\n- Pages: 2–3\n\n### Page 2\n\nLight is a wave."))
        #expect(md.contains("### Page 3\n\n(no text on this page)")); #expect(md.contains("### Colour\n\nRed.")); #expect(md.contains("- Licence: No licence recorded\n- **Personal use only**\n- File version: 1\n- Pages: 1"))
        #expect(txt.hasPrefix("SOURCE PACKET\nExported: 29 October 2026")); #expect(txt.contains("--- Page 2 ---\nLight is a wave.")); #expect(!txt.contains("#"))
        #expect(p.name("md", on: "2026-10-29") == "source-packet-optique-generale-2026-10-29.md")
        let api = made().api(language: "en"); var c = SourcePacket.Choice("own1"); c.from = "৩"; c.to = "4"; let q = try await api.packet([c], token: "x"); #expect(q.items.first?.pages.map(\.page) == [3, 4]); try await api.keep(answer: "Yes", of: "A tool", title: "", file: "own1", token: "x")
    }
    @Test func aWorksheetIsMadeFilledInAndChecked() async throws {
        let server = made(), api = server.api(language: "en"); var s = try await api.worksheet("ws1", token: "x")
        #expect(s.numbers["b1"] == 1 && s.questions["oq1"]?.key.right == nil && !s.isShown && s.goals.count == 1); #expect(try await api.worksheets(token: "x").first?.done == 1)
        var mine = s.answers; mine["b8"] = .init(text: "Because it needs less energy"); mine["b2"] = .init(text: "  "); mine["gone"] = .init(text: "x")
        #expect(s.clean(mine).keys.sorted() == ["b1", "b8"])
        let kept = try await api.answer(worksheet: "ws1", s.clean(mine), version: s.version, token: "x"); #expect(kept.version == s.version + 1 && Worksheet.same(kept.answers, s.clean(mine)))
        do { _ = try await api.answer(worksheet: "ws1", kept.answers, version: s.version, token: "x"); Issue.record("an old version was taken") } catch let e as APIError { #expect(e.problem?.code == "version_conflict") }
        await server.otherDevice("ws1", "b8", "From the other phone"); s = try await api.worksheet("ws1", token: "x"); #expect(s.answers["b8"]?.text == "From the other phone")
        s = try await api.show(worksheet: "ws1", true, token: "x"); let q = try #require(s.questions["oq1"]), right = try #require(q.key.right)
        #expect(Worksheet.mark(q, .init(options: right)) == .right); #expect(Worksheet.mark(q, .init(options: ["zz"])) == .wrong); #expect(Worksheet.mark(q, nil) == .empty); #expect(s.score(["b1": .init(options: right)]).right == 1)
        let t = try #require(s.questions["oq7"]), key = Set(t.key.right ?? []), all = t.options.map { $0.id + (key.contains($0.id) ? ":t" : ":f") }
        #expect(Worksheet.mark(t, .init(options: all)) == .right); #expect(Worksheet.mark(t, .init(options: Array(all.dropLast()))) == .wrong)
        var d = WorksheetDraft(s); d.toggle(question: "oq1"); #expect(!d.chosen.contains("oq1")); d.toggle(question: "oq1"); let last = d.blocks.lastIndex { $0.kind == .question }; #expect(last.map { d.blocks[$0].question } == "oq1")
        d.blocks.removeAll { $0.id == "b8" }; s = try await api.save(worksheet: d, token: "x"); #expect(s.answers["b8"] == nil)
        var new = WorksheetDraft(); #expect(!new.isReady); new.title = " Waves "; new.blocks.append(.init(.box)); let n = try await api.save(worksheet: new, token: "x"); #expect(n.title == "Waves" && n.blocks.map(\.kind) == [.aims, .box])
        try await api.put(n.id, in: .worksheets, away: true, token: "x"); #expect(try await api.worksheets(token: "x").first { $0.id == n.id }?.isAway == true)
    }
    @Test func answersOfTwoDevicesArePutTogether() {
        typealias A = Worksheet.Answer; let base: Worksheet.Answers = ["a": A(text: "one"), "c": A(options: ["x"])]
        var r = Worksheet.merge(base: base, mine: ["a": A(text: "one mine"), "c": A(options: ["x"])], theirs: ["a": A(text: "one"), "b": A(text: "new"), "c": A(options: ["x"])])
        #expect(r.both.isEmpty && r.answers["a"]?.text == "one mine" && r.answers["b"]?.text == "new")
        r = Worksheet.merge(base: base, mine: ["a": A(text: "mine"), "c": A(options: ["y"])], theirs: ["a": A(text: "theirs"), "c": A(options: ["z"])])
        #expect(r.both == ["a", "c"] && r.answers["a"]?.text == "theirs\n\nmine" && r.answers["c"]?.options == ["z"])
        r = Worksheet.merge(base: base, mine: ["a": A(text: "one and two")], theirs: ["a": A(text: "one and"), "c": A(options: ["x"])]); #expect(r.answers["a"]?.text == "one and two" && r.answers["c"] == nil)
        r = Worksheet.merge(base: base, mine: [:], theirs: base); #expect(r.answers.isEmpty && r.both.isEmpty)
    }
    @Test func anOralExamRunsAgainstTheTime() async throws {
        let api = made().api(language: "en"); var s = OralSetup(course: "k1"); s.count = 3; s.seconds = 60
        #expect(try await api.oralPool(s, token: "x").available > 2)
        let t = Date(timeIntervalSince1970: 1_800_000_000); var r = try await api.beginOral(s, token: "x"); #expect(r.questions.count == 3 && r.phase == .ready)
        r.begin(t); var isOver = r.tick(t.addingTimeInterval(59)); #expect(!isOver); r.pause(t.addingTimeInterval(50)); #expect(r.isPaused && r.left == 10)
        isOver = r.tick(t.addingTimeInterval(900)); #expect(!isOver); r.resume(t.addingTimeInterval(900))
        isOver = r.tick(t.addingTimeInterval(910)); #expect(isOver && r.phase == .review && r.isTimeUp); isOver = r.tick(t.addingTimeInterval(911)); #expect(!isOver)
        var a = OralAnswer(); a.rating = .partly; a.words = " energy "; r.answers[r.now.id] = a; r.next(t.addingTimeInterval(920)); #expect(r.index == 1 && r.phase == .answer)
        r.done(); #expect(r.phase == .review && !r.isTimeUp); r.next(t); r.stop(t.addingTimeInterval(990)); #expect(r.phase == .over && r.wasStopped && r.asked.count == 3 && r.count(nil) == 2 && r.count(.partly) == 1)
        let items = try #require(r.body["items"] as? [[String: any Sendable]]); #expect(items[0]["transcript"] is NSNull && items[1]["rating"] is NSNull) // words go only when wished, unjudged is not missed
        let k = try await api.keep(oral: r, token: "x"); #expect(k.partly == 1 && k.unrated == 2 && k.total == 3); #expect(try await api.oral(k.id, token: "x").items.count == 3)
        try await api.delete(oral: k.id, token: "x"); #expect(try await api.orals(token: "x").isEmpty); try await api.restore(oral: k.id, token: "x"); #expect(try await api.orals(token: "x").count == 1)
    }
    @Test func aStoryWithItsQuestions() async throws {
        let api = made().api(language: "en"); #expect(try await api.questionSets(token: "x").map(\.count) == [2])
        var d = QuestionSetDraft(.story, course: "k1"); #expect(d.items.count == 2 && d.fault == .noTitle); d.title = "Waves"; #expect(d.fault == .noStory); d.stem = "A stone falls into a pond."; #expect(d.fault == .noWords)
        d.items[0].question.stem = "What travels?"; d.items[1].question.stem = "Water moves along."; #expect(d.fault == .fewOptions)
        d.items[0].question.options[0].text = "Energy"; d.items[0].question.options[1].text = "Water"; d.items[0].question.mark("d"); d.items[1].question.setKind(.trueFalse); #expect(d.fault == .noRight) // a line without words is no answer
        d.items[0].question.mark("a"); d.items[1].question.mark("false"); #expect(d.fault == nil)
        let s = try await api.save(set: d, token: "x"); #expect(s.questions.map(\.type) == ["single_best", "true_false"] && s.questions[0].options.count == 2 && s.questions[0].story?.stem == "A stone falls into a pond.")
        var e = QuestionSetDraft(s); #expect(e.course == "k1" && e.fault == nil && !e.changesKey(of: s)); e.items[1].question.mark("true"); #expect(e.changesKey(of: s)); e.corrects = true; #expect(e.body["key_correction"] as? Bool == true)
        #expect(try await api.save(set: e, token: "x").questions[1].key.right == ["true"])
        try await api.delete(set: s.id, token: "x"); #expect(try await api.questionSets(token: "x").count == 1); try await api.restore(set: s.id, token: "x"); #expect(try await api.questionSet(s.id, token: "x").questions.count == 2)
    }
    @Test func oneListOfAnswersForManyQuestions() async throws {
        let api = made().api(language: "en"); var d = QuestionSetDraft(.matching, course: "k1"); d.title = "Units"; d.stem = "Choose the unit."
        d.options[0].text = "Newton"; d.options[1].text = "Joule"; #expect(d.fault == .fewOptions); d.options[2].text = "Watt"; d.addOption(); #expect(d.options.last?.id == "d" && d.choices.count == 3)
        d.items[0].question.stem = "Force"; d.items[1].question.stem = "Power"; #expect(d.fault == .noRight); d.items[0].question.right = ["a"]; d.items[1].question.right = ["c"]; #expect(d.fault == nil)
        let s = try await api.save(set: d, token: "x"); #expect(s.kind == .matching && s.options.count == 3 && s.questions.map { $0.key.right } == [["a"], ["c"]] && s.questions.allSatisfy { $0.isInSet && !$0.canEdit })
        d.removeOption("c"); #expect(d.items[1].question.right.isEmpty && d.fault == .fewOptions)
    }
    @Test func aQuestionThatComparesTwoPictures() async throws {
        let api = made().api(language: "en"), one = try #require(try await api.ownPictures(token: "x").first), two = try await api.addPicture(Data("jpeg".utf8), credit: "Mine", licence: "Own work", alt: "", token: "x") { _ in }
        var d = OwnQuestionDraft(course: "k1", kind: .choice); d.stem = "Which one shows a steady speed?"; d.mark("c"); d.setKind(.compared); #expect(d.right.isEmpty && d.fault == .noPictures)
        d.put(one.picture, at: .side(0)); #expect(d.fault == .noPictures); d.put(two.picture, at: .side(1)); #expect(d.fault == .noRight); d.mark("a"); d.mark("b"); #expect(d.right == ["b"] && d.fault == nil)
        d.compared.labels[0] = "Before"; d.compared.slides = true
        #expect(d.body["pictures"] == nil && d.body["layout"] as? String == "slider" && d.body["variant"] as? String == "which" && d.body["model_answer"] == nil)
        let q = try await api.saveQuestion(d, token: "x"); guard case .compared(let sides, let slides)? = q.media else { Issue.record("no pictures"); return }
        #expect(slides && sides.map(\.image?.id) == [one.id, two.id] && sides.map(\.label) == ["Before", nil] && q.isMarked && q.canEdit); #expect(try await api.uses(ofPicture: two.id, token: "x").count == 1)
        var e = OwnQuestionDraft(q); #expect(e.compared == d.compared && e.picture(at: .side(1))?.id == two.id && !e.changesKey(of: q)); e.mark("a"); #expect(e.changesKey(of: q))
        var f = OwnQuestionDraft(course: "k1", kind: .compared); f.stem = "What differs?"; f.put(one.picture, at: .side(0)); f.put(two.picture, at: .side(1)); f.compared.differs = true; #expect(f.fault == .noRight); f.model = "The slope"
        #expect(f.fault == nil && f.body["correct_option_ids"] == nil && f.body["model_answer"] as? String == "The slope"); #expect(try await !api.saveQuestion(f, token: "x").isMarked)
    }
    @Test func picturesBesideAnOwnQuestion() async throws {
        let api = made().api(language: "en"), old = try #require(try await api.ownPictures(token: "x").first)
        let new = try await api.addPicture(Data("jpeg".utf8), credit: "My photo", licence: "Own work", alt: "", token: "x") { _ in }
        #expect(new.credit == "My photo" && new.id != old.id); #expect(try await api.ownPictures(token: "x").map(\.id) == [new.id, old.id])
        var d = OwnQuestionDraft(course: "k1"); d.stem = "Which graph?"; d.options[0].text = "This"; d.options[1].text = "That"; d.mark("a")
        d.put(new.picture, at: .question); d.put(old.picture, at: .option("b")); d.put(old.picture, at: .option("d")); d.put(old.picture, at: .explanation)
        #expect(try JSONDecoder().decode(OwnQuestionDraft.self, from: JSONEncoder().encode(d)) == d) // kept on the phone while writing
        let q = try await api.saveQuestion(d, token: "x")
        #expect(q.picture?.id == new.id && q.optionPictures.mapValues(\.id) == ["b": old.id] && q.key.picture?.id == old.id) // a line without words takes no picture along
        var e = OwnQuestionDraft(q); #expect(e.picture(at: .option("b"))?.id == old.id && !e.changesKey(of: q)); e.put(nil, at: .question); e.removeOption("b"); e.options.append(.init(id: "c", text: "Third"))
        let after = try await api.saveQuestion(e, token: "x"); #expect(after.picture == nil && after.optionPictures.isEmpty && after.key.picture?.id == old.id)
        #expect(try await api.ownPictures(token: "x").map(\.uses) == [0, 1]); #expect(try await api.uses(ofPicture: old.id, token: "x").map(\.stem) == ["Which graph?"])
        await #expect(throws: APIError.self) { try await api.deletePicture(old.id, token: "x") }
        try await api.changePicture(new.id, credit: "My graph", licence: "CC BY 4.0", alt: "", token: "x"); let changed = try #require(try await api.ownPictures(token: "x").first); #expect(changed.credit == "My graph" && changed.licence == "CC BY 4.0" && changed.picture.alt == nil)
        try await api.deletePicture(new.id, token: "x"); #expect(try await api.ownPictures(token: "x").map(\.id) == [old.id])
        // A draft of an older app knows nothing of pictures.
        var j = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(d)) as? [String: Any]); j["pictures"] = nil
        #expect(try JSONDecoder().decode(OwnQuestionDraft.self, from: JSONSerialization.data(withJSONObject: j)).picture(at: .question) == nil)
    }
    @Test func aQuestionIsWrittenChangedDeletedAndTakenBack() async throws {
        let api = made().api(language: "en"); var d = OwnQuestionDraft(course: "k1"); #expect(d.fault == .noWords)
        d.stem = "Unit of force?"; #expect(d.fault == .fewOptions); d.options[0].text = "Newton"; d.options[1].text = "Joule"; #expect(d.fault == .noRight); d.mark("a"); #expect(d.fault == nil)
        let q = try await api.saveQuestion(d, token: "t"); #expect(q.stem == "Unit of force?" && q.options.count == 2 && q.key.right == ["a"])
        var e = OwnQuestionDraft(q); #expect(!e.changesKey(of: q)); e.mark("b"); #expect(e.changesKey(of: q)); e.corrects = true; #expect(e.body["key_correction"] as? Bool == true)
        #expect(try await api.saveQuestion(e, token: "t").key.right == ["b"])
        try await api.deleteQuestion(q.id, token: "t"); #expect(try await !api.ownQuestions(OwnQuestionFilter(), token: "t").contains { $0.id == q.id })
        try await api.restoreQuestion(q.id, token: "t"); #expect(try await api.ownQuestions(OwnQuestionFilter(course: "k1"), token: "t").contains { $0.id == q.id })
    }
    @Test func everyKindIsCheckedBeforeItIsSent() {
        var d = OwnQuestionDraft(course: "k1", kind: .sum); d.stem = "Speed?"; #expect(d.fault == .noAnswer); d.answer = "1,500"; #expect(d.fault == .unclearNumber); d.answer = "1500"; #expect(d.fault == nil); d.tolerance = "x"; #expect(d.fault == .badTolerance)
        d.setKind(.written); d.parts[0].prompt = "Why?"; #expect(d.fault == .noPoints); d.parts[0].points = "- first\n2. second\n"; #expect(d.fault == nil && d.parts[0].lines == ["first", "second"]); d.minutes = "500"; #expect(d.fault == .badMinutes)
        d.setKind(.blanks); d.stem = ""; d.addBlank(); d.addBlank(); #expect(d.stem == "{{c1::…}} {{c2::…}}" && d.fault == nil)
        d.setKind(.trueFalse); #expect(d.right == ["true"])
    }
    @Test func starterPacksAreCopied() async throws {
        let api = made().api(language: "en"), before = try await api.practiceCourses(token: "t").first { $0.id == "k4" }?.questions
        try await api.addStarterPack("sp1", to: "k4", token: "t"); let packs = try await api.starterPacks(token: "t"), after = try await api.practiceCourses(token: "t").first { $0.id == "k4" }?.questions
        #expect(before == 0 && after == 6 && packs.map(\.isAdded) == [true, false])
        #expect(try await made(empty: true).api(language: "en").practiceCourses(token: "t").isEmpty)
    }

    // MARK: Mock exams

    @Test func aMockExamIsSatAndMarked() async throws {
        let hand = Hand(), api = made(hand).api(language: "en"); var s = MockSetup(); s.count = 12
        #expect(try await api.mockCount(s, token: "t") == 12)
        let new = try await api.makeMock(s, zone: zone, token: "t"); #expect(new.row.status == .draft && new.items.isEmpty && new.clock == nil)
        let e = try await api.stepMock(new.id, .start, token: "t"); #expect(e.row.status == .running && e.open.count == 12 && e.clock?.seconds() == 1800 && e.items.allSatisfy { $0.question.key.right == nil && $0.result == nil })
        try await api.saveMock(MockPatch(selected: ["a"], seconds: 9, sure: .init(.guess)), for: "oq1", in: new.id, token: "t"); try await api.saveMock(MockPatch(selected: ["a"], sure: .init(.sure)), for: "oq10", in: new.id, token: "t")
        let again = try await api.mock(new.id, token: "t"); #expect(again.items.first { $0.id == "oq1" }?.selected == ["a"] && again.items.first { $0.id == "oq1" }?.sure == .guess)
        #expect(try await api.stepMock(new.id, .submit, token: "t").row.status == .submitted)
        let r = try await api.mockResult(new.id, token: "t"); #expect(r.score.correct == 1 && r.score.wrong == 1 && r.score.blank == 10 && r.lines.contains { $0.kind == .luckyGuess } && r.lines.contains { $0.kind == .sureWrong })
        #expect(r.items(of: r.lines.first { $0.kind == .sureWrong }).map(\.id) == ["oq10"])
    }
    @Test func timeThatIsOverHandsItIn() async throws {
        let hand = Hand(), api = made(hand).api(language: "en"), id = try await api.makeMock(MockSetup(), zone: zone, token: "t").id; _ = try await api.stepMock(id, .start, token: "t")
        hand.at = hand.at.addingTimeInterval(1900)
        await #expect { try await api.saveMock(MockPatch(selected: ["a"]), for: "oq1", in: id, token: "t") } throws: { ($0 as? APIError)?.isMockClosed == true }
        let e = try await api.mock(id, token: "t"); #expect(e.row.status == .submitted && e.row.byClock)
    }
    @Test func partsRunOneAfterAnother() async throws {
        let hand = Hand(), api = made(hand).api(language: "en"); var s = MockSetup(), p = MockPaper(); p.parts = [.init(), .init()]; p.parts[0].counts = [.choice: 5]; p.parts[0].minutes = 10; p.parts[0].pause = 5; p.parts[1].counts = [.any: 5]; p.parts[1].minutes = 10; p.penalty = 0.25
        #expect(p.fault == nil && p.total == 10 && p.minutes == 20); s.paper = p
        let id = try await api.makeMock(s, zone: zone, token: "t").id; var e = try await api.stepMock(id, .start, token: "t")
        #expect(e.now?.part == 0 && e.open.count == 5 && !e.isLastPart && e.nextPart?.minutes == 10 && e.clock?.seconds() == 600)
        let late = try #require(e.items.last?.id); await #expect { try await api.saveMock(MockPatch(selected: ["a"]), for: late, in: id, token: "t") } throws: { ($0 as? APIError)?.isMockClosed == true }
        e = try await api.stepMock(id, .next, token: "t"); #expect(e.now?.isBreak == true && e.clock?.seconds() == 300)
        hand.at = hand.at.addingTimeInterval(301); e = try await api.mock(id, token: "t"); #expect(e.now?.part == 1 && e.now?.isBreak == false && e.isLastPart && e.open.count == 5)
    }
    @Test func unsentAnswersAreJoined() throws {
        let p = MockPatch(selected: ["a"], seconds: 4).followed(by: MockPatch(isFlagged: true, seconds: 9)); #expect(p == MockPatch(selected: ["a"], isFlagged: true, seconds: 9) && p.hasAnswer && !MockPatch(seconds: 3).hasAnswer)
        #expect(MockPatch(sure: .init(nil)).body["confidence"] is NSNull && MockPatch(seconds: 3).body["confidence"] == nil)
        #expect(try JSONDecoder().decode(MockPatch.self, from: JSONEncoder().encode(p)) == p)
    }
    @Test func aFullResultIsRead() throws {
        let r = try read(#"{"id":"m","title":"T","question_count":10,"duration_minutes":20,"status":"submitted","score":{"total":10,"correct":6,"partial":1,"incorrect":2,"unanswered":1,"points":6.5,"marks":6,"max_marks":10,"withdrawn":0},"negative_marking":0.25,"time_used_seconds":800,"time_allowed_seconds":1200,"debrief":[{"key":"lucky_guesses","question_ids":["b"]},{"key":"brand_new","question_ids":[]},{"key":"topic_cost","topic_id":null,"name":null,"lost":2.5,"question_ids":["a"]}],"by_topic":[{"topic_id":null,"name":null,"total":1}],"questions":[{"id":"a","type":"single_best","result":"incorrect","marks":-0.25,"max_marks":1,"confidence":"certain","selected":null},{"type":"x"}]}"#, MockResult.self)
        #expect(r.score.marks == 6 && r.lines.map(\.kind) == [.topic(name: nil, lost: 2.5), .luckyGuess] && r.items.count == 1 && r.items[0].marks == -0.25 && r.items[0].sure == nil && r.topics.count == 1)
    }
}
