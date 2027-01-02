import Foundation
import Testing
@testable import SpectreloCore

@Suite struct AnswerTimesTests {
    private func subject(_ more: String) throws -> AnswerTimes.InSubject { try JSONDecoder().decode(AnswerTimes.InSubject.self, from: Data(#"{"key":"k","title":"My own","answers":3,"timed":3,"right":null,"seconds":null,"speed":null,"groups":null\#(more)}"#.utf8)) }
    @Test func whereTheTimeGoes() async throws {
        let t = try #require(try await MadeUpLearning(language: "en").api(language: "en").answerTimes(days: 30, token: "t")), p = t.subjects[0]
        #expect(t.needed == 5 && p.known == .physics && p.stat.seconds == 72 && p.stat.percent == 64 && p.groups.map(\.kind) == AnswerTimes.Kind.allCases && p.groups[0].most.first?.key == "t2")
        #expect(p.chapters[0].stat.isSlow && p.chapters[0].topics.count == 5 && p.chapters[0].topics[4].stat.answers == 0 && p.chapters[2].title == nil && p.weeks.count == 8 && p.change == .faster(38))
        let few = t.subjects[1]; #expect(few.known == nil && few.stat.seconds == nil && few.stat.right == nil && few.groups.isEmpty && few.change == .tooFew)
        #expect(try await MadeUpLearning(language: "en", isEmpty: true).api(language: "en").answerTimes(days: 7, token: "t")?.subjects.isEmpty == true)
    }
    @Test func aServerThatDoesNotCountYet() async throws {
        let api = API(base: URL(string: "https://made.up/api/v1")!, language: "en", transport: { _ in (Data("{}".utf8), 404) }); #expect(try await api.answerTimes(days: 30, token: "t") == nil)
    }
    @Test func fasterSlowerOrTheSame() throws {
        func weeks(_ s: [Int?]) -> String { #","weeks":["# + s.enumerated().map { i, n in #"{"from":"2026-12-0\#(i + 1)","to":"2026-12-0\#(i + 2)","seconds":\#(n.map(String.init) ?? "null")}"# }.joined(separator: ",") + "]" }
        #expect(try subject(weeks([nil, 100, nil, 95])).change == .same); #expect(try subject(weeks([100, 90])).change == .faster(10)); #expect(try subject(weeks([60, nil, 80, nil])).change == .slower(20))
        #expect(try subject(weeks([nil, 60])).change == .tooFew); #expect(try subject("").title == "My own")
    }
}

@Suite struct DictionaryTests {
    static let whole = #"{"slug":"refraction","term":"Refraction","initial":"R","category":"physics","illustration":null,"part_of_speech":"noun","pronunciation_ipa":"x","review_status":"reviewed","is_favourite":true,"audio_url":null,"mesh_id":"D000001","source_refs":[{"title":"A book","url":"https://example.org/a"},{"url":"no title"}],"licence":"CC BY 4.0","picture":{"url":"/api/v1/p?signature=a","expires_at":"2026-12-29T10:00:00Z","width":10,"height":5,"credit":"Someone","licence":"CC0","source_url":null},"reviewer":"A Reviewer","review_source":null,"last_reviewed_at":"2026-12-01T10:00:00.000000Z","translations":[{"language":"en","term":"Refraction","synonyms":["Bending"],"definition":"Reference words","student_definition":"Simple words","example":"A straw","kind":"reviewed","review_source":null,"reviewer":"A Reviewer"},{"language":"bn","term":"প্রতিসরণ","synonyms":[],"definition":null,"student_definition":null,"example":null,"kind":"machine_draft","review_source":"ai","reviewer":null},{"term":"no language"},null],"related":[{"slug":"wave","term":"Wave","headwords":[]},{"slug":"lens","term":"Lens","headwords":{"bn":"লেন্স"}}],"matched":null}"#
    func entry(_ s: String = whole) throws -> DictionaryEntry { try JSONDecoder().decode(DictionaryEntry.self, from: Data(s.utf8)) }

    @Test func readsAllTheServerKnowsOfAWord() throws {
        let e = try entry()
        #expect(e.id == "refraction" && e.isSaved && e.mesh == "D000001" && e.sources.map(\.title) == ["A book"] && e.picture?.credit == "Someone" && e.reviewer == "A Reviewer" && e.checked != nil && e.licence == "CC BY 4.0")
        #expect(e.translations.count == 2) // the one without a language and the empty one are left out
        #expect(e.related.map { $0.term(in: "bn") } == ["Wave", "লেন্স"]) // an empty map comes as a list
    }
    @Test func oneLanguageAtATimeWithEnglishStandingIn() throws {
        let e = try entry(), en = e.shown(in: "en"), bn = e.shown(in: "bn"), ar = e.shown(in: "ar")
        #expect(en.meaning == "Simple words" && en.reference == "Reference words" && !en.isStandIn && en.synonyms == ["Bending"])
        #expect(bn.word == "প্রতিসরণ" && bn.wordLanguage == "bn" && bn.language == "en" && bn.meaning == "Simple words" && bn.isStandIn && bn.synonyms == ["Bending"])
        #expect(ar.word == "Refraction" && ar.isStandIn)
        #expect(e.others(than: en).map(\.language) == ["bn"] && e.others(than: bn).isEmpty)
    }
    @Test func aWordIsCalledReviewedOnlyWhenAPersonDid() throws {
        let e = try entry(); #expect(e.trust(in: "en") == .reviewed && e.trust(of: e.translations[1]) == .checkedByAI)
        #expect(try entry(Self.whole.replacing(#""review_status":"reviewed""#, with: #""review_status":"draft""#)).trust(in: "en") == .draft)
        #expect(try entry(#"{"slug":"a","term":"A"}"#).trust(in: "en") == .draft)
        #expect(try entry(Self.whole.replacing(#""credit":"Someone""#, with: #""credit":null"#)).picture == nil)
    }
    @Test func searchesInAnyLanguageAndSaysWhatMatched() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        let found = try await api.dictionary(.init(words: " প্রতিসরণ "), token: "t"); #expect(found.words.map(\.id) == ["refraction"] && found.words[0].match?.language == "bn" && found.next == nil)
        #expect(try await api.dictionary(.init(words: "refr"), token: "t").words[0].match == nil)
        #expect(try await api.dictionary(.init(letter: "T"), token: "t").words.map(\.id) == ["tangent"])
        let s = try await api.dictionaryShelves(token: "t"); #expect(s.groups.first { $0.category == "physics" }?.count == 3 && s.letters["R"] == 1)
        #expect(try await MadeUpLearning(language: "en", isEmpty: true).api(language: "en").dictionaryShelves(token: "t").letters.isEmpty)
        #expect(try await api.wordsForMe(token: "t").first?.because?.type == "topic")
    }
    @Test func keepsAWordAndLetsItGo() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en")
        #expect(try await api.save(word: "tangent", true, token: "t")); #expect(try await api.dictionary(.init(isSaved: true), token: "t").words.count == 2)
        #expect(try await !api.save(word: "tangent", false, token: "t")); #expect(try await api.dictionary(.init(isSaved: true), token: "t").words.map(\.id) == ["refraction"])
    }
    @Test func aPictureWhoseLinkRanOutIsAskedForAgainOnce() async throws {
        let made = MadeUpLearning(language: "en"), api = made.api(language: "en"), e = try await api.word("refraction", token: "t")
        await made.expireLinks(); #expect(try await !api.picture(of: e, token: "t").isEmpty)
        await #expect(throws: APIError.self) { try await api.word("nothing", token: "t") }
    }
    @Test func letterIsOnlyAskedInEnglish() async throws {
        let seen = Asked(), api = API(language: "bn") { r in await seen.add(r.url!.query() ?? ""); return (Data(#"{"data":[{"slug":"a","term":"A"},{"bad":1}],"meta":{"page":2,"per_page":30,"has_more":true}}"#.utf8), 200) }
        let l = try await api.dictionary(.init(letter: "B"), page: 2, token: "t"); #expect(l.words.count == 1 && l.next == 3)
        #expect(await !seen.all[0].contains("letter="))
    }
}
@Suite struct ResultsTests {
    @Test func theAnswersBehindANumber() async throws {
        let all = try await MadeUpLearning(language: "en").api(language: "en").answers(AnswersAsked(.first, days: 30, course: "o1"), token: "t")
        #expect(all.count == 12 && all[0].result == .correct && all[0].course == "Physics" && all[4].isRepeat && all[6].sawFirst && all[7].wasRegraded && !all[0].isOwnMark)
        let own = try await MadeUpLearning(language: "en").api(language: "en").answers(AnswersAsked(.ownMark, days: 7), token: "t")
        #expect(own.allSatisfy(\.isOwnMark) && own[1].result == .again)
    }
    func overview(first: String, week: String = "{}", days: Int = 30, daily: String = "[]") throws -> ResultsOverview {
        try JSONDecoder().decode(ResultsOverview.self, from: Data(#"{"window":{"days":\#(days)},"min_sample":5,"fresh_accuracy":\#(first),"fresh_accuracy_7":\#(week),"by_topic":null,"daily":\#(daily)}"#.utf8))
    }
    func tries(_ v: Double, _ n: Int) -> String { #"{"value":\#(v),"n":\#(n),"correct":1,"partial":0,"incorrect":1,"state":"ok"}"# }

    @Test func readsTheWholeAnswer() async throws {
        let api = MadeUpLearning(language: "en").api(language: "en"), r = try await api.results(days: 30, token: "t")
        #expect(r.days == 30 && r.daily.count == 30 && r.courses.map(\.id) == ["o1", "o2", "o3"] && r.courses[2].first.value == nil && r.byChapter == nil && r.due == 8 && r.minutes == 640 && r.laterHours == 24 && r.openDoubts == 2)
        #expect(r.weak.map(\.name) == ["Bonding"] && r.tooFew.map(\.name) == ["Circles"])
        let one = try await api.results(days: 30, course: "o1", token: "t"); #expect(one.courses.count == 1 && one.byChapter?.count == 2)
    }
    @Test func saysInOneSentenceWhatTheNumbersMean() throws {
        #expect(try overview(first: #"{"value":null,"n":0,"state":"none"}"#).meaning == .nothing(needed: 5))
        #expect(try overview(first: #"{"value":null,"n":3,"state":"insufficient"}"#).meaning == .few(more: 2))
        #expect(try overview(first: tries(0.68, 40)).meaning == .about(7, .none))
        #expect(try overview(first: tries(0.68, 40), week: tries(0.8, 9)).meaning == .about(7, .better))
        #expect(try overview(first: tries(0.68, 40), week: tries(0.5, 9)).meaning == .about(7, .lower))
        #expect(try overview(first: tries(0.68, 40), week: tries(0.7, 9)).meaning == .about(7, .same))
        #expect(try overview(first: tries(0.68, 40), week: tries(0.9, 9), days: 7).meaning == .about(7, .none)) // a week beside itself says nothing
    }
    @Test func daysStandTogetherInWeeks() throws {
        let d = (1...30).map { #"{"date":"2026-12-\#($0 < 10 ? "0" : "")\#($0)","answers":2,"fresh":1,"fresh_correct":1}"# }.joined(separator: ",")
        let s = try overview(first: tries(1, 30), daily: "[\(d)]").stretches
        #expect(s.count == 4 && s.last?.to == "2026-12-30" && s.last?.from == "2026-12-24" && s.first?.from == "2026-12-01" && s.reduce(0) { $0 + $1.first } == 30 && s.last?.share == 1)
        #expect(try overview(first: tries(1, 30), daily: "[\(d.prefix(61))]").stretches.first?.share == nil)
        #expect(try overview(first: tries(1, 30)).stretches.isEmpty)
    }
    @Test func studyDaysAreTheStudentsOwnDays() async throws {
        let c = try await MadeUpLearning(language: "en").api(language: "en").studyCalendar(token: "t")
        #expect(c.weeks.count == 26 && c.weeks.dropLast().allSatisfy { $0.count == 7 } && c.streak == 6 && c.activeDays > 50)
        let levels = try JSONDecoder().decode([StudyCalendar.Day].self, from: Data(#"[{"date":"2026-12-29","minutes":0,"answers":0,"active":false},{"date":"2026-12-29","minutes":0,"answers":1,"active":true},{"date":"2026-12-29","minutes":15,"answers":0,"active":true},{"date":"2026-12-29","minutes":59,"answers":0,"active":true},{"date":"2026-12-29","minutes":60,"answers":0,"active":true}]"#.utf8)).map(\.level)
        #expect(levels == [0, 1, 2, 3, 4])
        for z in ["Asia/Dhaka", "Pacific/Honolulu", "Pacific/Auckland"] {
            let zone = TimeZone(identifier: z)!; var g = Calendar(identifier: .gregorian); g.timeZone = zone
            #expect(g.component(.day, from: studyDate("2026-12-29", in: zone)!) == 29)
        }
    }
}
@Suite struct OwnSubjectTests {
    func door() -> API { MadeUpLearning(language: "en").api(language: "en") }

    @Test func readsSubjectsAndWhatIsInThem() async throws {
        let api = door(), all = try await api.ownSubjects(token: "t")
        #expect(all.map(\.id) == ["o1", "o2", "o3"] && all[0].chapters == 2 && all[0].notes == 2 && all[0].doubts == 1 && all[0].grade == 4.5 && all[2].credits == nil)
        let n = try await api.notes(of: "o1", token: "t"), d = try await api.doubts(of: "o1", token: "t"), m = try await api.marks(of: "o1", token: "t")
        #expect(n[0].chapter?.name == "Waves" && n[1].name == "Units first, then numbers." && d[0].priority == .high && d[1].isSolved && m[0].share == 0.8)
        let g = try await api.gradeBook(token: "t"); #expect(g.scale == 5 && g.gpa == 4.38 && g.credits == 13 && g.points == 57 && g.courses[0].marked?.weight == 50 && g.courses[0].marked?.points == 42)
    }
    @Test func aNoteSentTwiceStandsThereOnce() async throws {
        let api = door(); var d = SubjectDraft(new: .note, course: "o2"); d.words = "Salt"; #expect(d.isSafeToRepeat)
        try await api.save(d, token: "t"); try await api.save(d, token: "t")
        #expect(try await api.notes(of: "o2", token: "t").map(\.body) == ["Salt"])
        #expect(!SubjectDraft(new: .subject, course: nil).isSafeToRepeat && !SubjectDraft(new: .mark, course: "o1").isSafeToRepeat)
    }
    @Test func deletedComesBack() async throws {
        let api = door()
        for (kind, id) in [(SubjectDraft.Kind.note, "n1"), (.doubt, "d1"), (.mark, "a1"), (.chapter, "t1"), (.subject, "o1")] {
            try await api.delete(kind, id, token: "t"); await #expect(throws: APIError.self) { try await api.delete(kind, id, token: "t") }
            try await api.restore(kind, id, token: "t")
        }
        #expect(try await api.ownSubjects(token: "t").count == 3); #expect(try await api.notes(of: "o1", token: "t").count == 2)
    }
    @Test func changesASubjectAndADoubt() async throws {
        let api = door(); var d = SubjectDraft(try await api.ownSubjects(token: "t")[2], scale: 5); d.name = "Maths two"; d.credits = "৩"; d.grade = "4,5"
        #expect(d.fault == nil); try await api.save(d, token: "t")
        let s = try await api.ownSubjects(token: "t")[2]; #expect(s.name == "Maths two" && s.credits == 3 && s.grade == 4.5)
        try await api.solve(doubt: "d1", "Air carries it", token: "t"); #expect(try await api.doubts(of: "o1", token: "t")[0].isSolved)
        try await api.solve(doubt: "d1", nil, token: "t"); #expect(try await api.doubts(of: "o1", token: "t")[0].isBack)
    }
    @Test func aLowerScaleAsksBeforeItClears() async throws {
        let api = door()
        do { _ = try await api.setScale(4, token: "t"); Issue.record("it asks first") } catch let e as APIError { #expect(e.problem?.code == "confirm_required") }
        #expect(try await api.setScale(4, clear: 3, token: "t").courses[0].grade == nil)
    }
    @Test func numbersAsPeopleTypeThem() {
        #expect(TypedNumber("৩.৫") == .number(3.5) && TypedNumber("٤٫٢٥") == .number(4.25) && TypedNumber(" 7 ") == .number(7) && TypedNumber("") == .none && TypedNumber("A+") == .wrong && TypedNumber("1.2.3") == .wrong && TypedNumber("-3") == .wrong)
        #expect(TypedNumber.text(4) == "4" && TypedNumber.text(3.5) == "3.5" && TypedNumber.text(nil) == "")
    }
    @Test func saysWhatIsMissingBeforeSending() {
        var m = SubjectDraft(new: .mark, course: "o1", date: "2026-12-29"); #expect(m.fault == .empty)
        m.name = "Test"; #expect(m.fault == nil); m.got = "8"; #expect(m.fault == .needsWhole); m.of = "10"; #expect(m.fault == nil); m.weight = "130"; #expect(m.fault == .tooHigh(100))
        var s = SubjectDraft(new: .subject, course: nil); s.name = "Law"; s.scale = 4; s.grade = "4.5"; #expect(s.fault == .tooHigh(4)); s.grade = "good"; #expect(s.fault == .notANumber)
    }
    @Test func whatIsNeededInTheRest() throws {
        func marked(_ w: Double, _ p: Double) throws -> GradeBook.Marked { try JSONDecoder().decode(GradeBook.Marked.self, from: Data(#"{"count":1,"counted":1,"percent":80,"weight":\#(w),"points":\#(p)}"#.utf8)) }
        #expect(GradeBook.needed(80, try marked(50, 42)) == .percent(76)); #expect(GradeBook.needed(80, try marked(70, 55)) == .percent(83.4))
        #expect(GradeBook.needed(40, try marked(50, 42)) == .reached); #expect(GradeBook.needed(99, try marked(50, 42)) == .impossible); #expect(GradeBook.needed(80, try marked(100, 70)) == .allMarked)
        #expect(GradeBook.needed(80, try JSONDecoder().decode(GradeBook.Marked.self, from: Data(#"{"count":1,"weight":null}"#.utf8))) == .noWeights)
    }
    @Test func aNewDoubtWithoutAStateIsOpen() throws {
        let d = try JSONDecoder().decode(SubjectDoubt.self, from: Data(#"{"id":"x","question_text":"Why?"}"#.utf8)); #expect(!d.isSolved && d.priority == .medium)
    }
    @Test func draftsAreKeptAndCompared() throws {
        var a = SubjectDraft(new: .note, course: "o1"); a.words = "Half a thought"
        #expect(try JSONDecoder().decode(SubjectDraft.self, from: JSONEncoder().encode(a)) == a && a.place == "new-note-o1")
        #expect(!a.says(sameAs: SubjectDraft(new: .note, course: "o1")) && SubjectDraft(new: .note, course: "o1").says(sameAs: SubjectDraft(new: .note, course: "o1")))
    }
}
@Suite struct NoticesAndCompareTests {
    @Test func olderUnreadNoticesStandWithTheNewest() async throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000), read = Notice(id: "a", home: "", title: "A", body: "", at: now, isRead: true), stale = Notice(id: "a", home: "", title: "A", body: "", at: now), old = Notice(id: "b", home: "", title: "B", body: "", at: now - 9_000_000), mid = Notice(id: "c", home: "", title: "C", body: "", at: now - 50)
        let all = Notice.together([read, mid], unread: [old, stale]); #expect(all.map(\.id) == ["a", "c", "b"] && all[0].isRead)
        let api = API { _ in (Data(#"{"data":[{"id":"n","space_id":"s","title":"T","created_at":"2026-12-29T10:00:00.000000Z"},{"id":"broken"}]}"#.utf8), 200) }
        #expect(try await api.unreadNotices(token: "t").map(\.id) == ["n"])
    }
    @Test func nothingIsAskedWhileTheSwitchIsOff() async throws {
        let made = MadeUpLearning(language: "en"), api = made.api(language: "en")
        for off in [false, nil] { #expect(try await api.comparison(isOn: off, token: "t") == .off) }
        #expect(await made.asked.isEmpty)
        #expect(try await api.comparison(isOn: true, token: "t") == .place(70, days: 30)); #expect(await made.asked == ["GET comparison"])
        #expect(try await MadeUpLearning(language: "en", compares: false).api(language: "en").comparison(isOn: true, token: "t") == .off) // the server has the last word
        #expect(try await MadeUpLearning(language: "en", isEmpty: true).api(language: "en").comparison(isOn: true, token: "t") == .needsAnswers(5, days: 30))
    }
    @Test func saysWhyThereIsNoPlaceYet() throws {
        func c(_ reason: String) throws -> Comparison { try JSONDecoder().decode(Comparison.self, from: Data(#"{"enabled":true,"cohort":{"size_band":"under_5","percentile":{"state":"not_enough","reason":\#(reason),"value":null,"window_days":30,"min_participants":5}},"limits":{"min_participants":5,"min_answers":7,"window_days":30}}"#.utf8)) }
        #expect(try c(#""group""#) == .needsStudents(5, days: 30) && c(#""your_answers""#) == .needsAnswers(7, days: 30) && c(#""no_cohort""#) == .needsProgramme && c("null") == .notYet && c(#""new one""#) == .notYet)
    }
}
actor Asked { var all: [String] = []; func add(_ s: String) { all.append(s) } }
