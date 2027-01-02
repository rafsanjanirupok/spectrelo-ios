import SpectreloCore
import SwiftUI

/// The student's own learning: words, results, subjects and comparison. A guest and the pictures get made-up ones that
/// live on the phone and answer as the server does.
@Observable
final class LearningModel {
    static let shared = LearningModel()
    typealias Door = @Sendable () async throws -> (API, String)
    struct OpenedWord: Codable, Hashable, Identifiable { let id: String, term: String }

    /// The words that were opened last, newest first. Kept on this phone, for this account.
    private(set) var recent: [OpenedWord] = []
    /// Words kept or let go on this phone since their list was loaded.
    private(set) var kept: [String: Bool] = [:]

    /// The subjects the student made, and their marks together.
    private(set) var subjects = Loaded<[OwnSubject]>()
    private(set) var grades = Loaded<GradeBook>()
    private(set) var terms: [StudyTerm] = []
    /// What they study, and what goes in front for it. nil until the server said so: then everything is in front.
    private(set) var studies: Enrollment?
    /// The places for some levels, own level first. nil: not known, or an older server.
    fileprivate(set) var doors: [LevelDoor]?
    var words: TermWords { studies?.words ?? .semester }
    /// Semesters are offered to who studies by them; whoever has one already sees them anyway.
    var hasTerms: Bool { studies?.offersTerms == true || !terms.isEmpty }
    func isInFront(_ door: String) -> Bool { studies?.isInFront(door) ?? true }
    private(set) var lines = Loaded<[OwnLine]>()
    struct Deleted: Equatable { let kind: SubjectDraft.Kind, id: String, name: String }
    /// The last thing that was deleted: it can be taken back while this stands.
    private(set) var deleted: Deleted?
    /// What is written and not sent yet, by its place; and answers to doubts, by the doubt.
    private struct Written: Codable { var drafts: [String: SubjectDraft] = [:], answers: [String: String] = [:] }
    @ObservationIgnored private var written = Written()
    /// Sent, and the answer got lost: it may stand there already. With what stood there before.
    @ObservationIgnored private var unsure: [String: Set<String>] = [:]

    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private(set) var round = 0
    @ObservationIgnored private var key: String?
    @ObservationIgnored fileprivate var owner: String?

    /// Which account and language the pages speak for. What was loaded for another one is dropped.
    static func key(_ m: AppModel) -> String { "\(m.isDemo || m.saved == nil ? "made-up" : m.saved!.user.id) \(m.language.rawValue)" }
    /// Every page calls this before it loads.
    func follow(_ m: AppModel) {
        let k = Self.key(m); guard k != key else { return }
        clear(); key = k
        if m.isDemo || m.saved == nil {
            let l = m.language.rawValue, api = MadeUpLearning(language: l, isEmpty: UserDefaults.standard.string(forKey: "student") != nil, flow: UserDefaults.standard.string(forKey: "flow") ?? "semester", free: UserDefaults.standard.bool(forKey: "free")).api(language: l)
            door = { (api, "made-up") }
        } else {
            let exams = m.exams; door = { try await exams.ask { ($0, $1) } }; owner = m.saved?.user.id
            recent = UserDefaults.standard.data(forKey: Self.place(owner)).flatMap { try? JSONDecoder().decode([OpenedWord].self, from: $0) } ?? []
            written = UserDefaults.standard.data(forKey: Self.desk(owner)).flatMap { try? JSONDecoder().decode(Written.self, from: $0) } ?? Written()
        }
    }
    func clear() { round += 1; key = nil; owner = nil; recent = []; kept = [:]; subjects = .init(); Subject.choose([:]); grades = .init(); terms = []; studies = nil; doors = nil; lines = .init(); deleted = nil; written = Written(); unsure = [:]; door = { throw CancellationError() } }
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T {
        let me = round, (api, token) = try await door(), a = try await work(api, token)
        guard me == round else { throw CancellationError() } // an answer for an account that is gone
        return a
    }

    // MARK: Words

    /// The study words and, for an English word, the ordinary meaning: together, so that their order never jumps.
    func lookUp(_ q: DictionaryQuery) async throws -> (list: DictionaryList, plain: PlainWord?) {
        guard let word = PlainWord.asked(q.words) else { return (try await ask { try await $0.dictionary(q, token: $1) }, nil) }
        if q.isSaved || q.category != nil || q.letter != nil {
            let list = try await ask { try await $0.dictionary(q, token: $1) }
            guard list.words.isEmpty else { return (list, nil) }
            let p = await plain(word); return (list, p)
        }
        async let early = plain(word)
        let list = try await ask { try await $0.dictionary(q, token: $1) }
        let p = await early; return (list, p)
    }
    /// An extra: without it the study words stand as they are.
    private func plain(_ word: String) async -> PlainWord? { try? await ask { try await $0.plainWord(word, token: $1) } }

    private static func place(_ owner: String?) -> String { "words-\(owner ?? "")" }
    func opened(_ e: DictionaryEntry, as term: String) {
        recent = Array(([OpenedWord(id: e.id, term: term)] + recent.filter { $0.id != e.id }).prefix(12)); store()
    }
    func forgetWords() { recent = []; store() }
    private func store() { if let owner { UserDefaults.standard.set(try? JSONEncoder().encode(recent), forKey: Self.place(owner)) } }
    func isSaved(_ e: DictionaryEntry) -> Bool { kept[e.id] ?? e.isSaved }
    /// Seen at once; it goes back when the server says no.
    func save(_ e: DictionaryEntry, _ on: Bool) async throws {
        let before = kept[e.id]; kept[e.id] = on
        do { let now = try await ask { try await $0.save(word: e.id, on, token: $1) }; kept[e.id] = now } catch { if kept[e.id] == on { kept[e.id] = before }; throw error }
    }
}

// MARK: Own subjects

extension LearningModel {
    fileprivate static func desk(_ owner: String?) -> String { "written-\(owner ?? "")" }
    private func storeWritten() { if let owner { UserDefaults.standard.set(try? JSONEncoder().encode(written), forKey: Self.desk(owner)) } }
    func draft(at place: String) -> SubjectDraft? { written.drafts[place] }
    func keep(_ d: SubjectDraft?, at place: String) { if written.drafts[place] != d { written.drafts[place] = d; storeWritten() } }
    func answer(to doubt: String) -> String { written.answers[doubt] ?? "" }
    func keep(answer: String, to doubt: String) { written.answers[doubt] = answer.isEmpty ? nil : answer; storeWritten() }

    func loadSubjects() async {
        if subjects.value == nil, let v = try? await ask({ try await $0.last().ownSubjects(token: $1) }) { show(v) }
        if grades.value == nil, let v = try? await ask({ try await $0.last().gradeBook(token: $1) }) { grades.take(v) }
        do { show(try await ask { try await $0.ownSubjects(token: $1) }) } catch { subjects.fail(error) }
        do { grades.take(try await ask { try await $0.gradeBook(token: $1) }) } catch { grades.fail(error) }
        if let t = try? await ask({ try await $0.terms(token: $1) }) { terms = t }
        if studies == nil { await loadStudies() }
    }
    func loadStudies() async { if let e = try? await ask({ try await $0.enrollment(token: $1) }) { studies = e } }
    /// Saved in Settings or at the start: what is in front changes with it.
    func took(_ e: Enrollment) { studies = e; Task { await askDoors() } }
    func loadDoors(_ m: AppModel) async { follow(m); if studies == nil { await loadStudies() }; await askDoors() }
    private func askDoors() async { if let d = try? await ask({ try await $0.doors(token: $1) }) { doors = d } }
    func moveUp(to year: Int) async throws { studies = try await ask { try await $0.moveUp(to: year, token: $1) } }
    /// Something about a semester or a mark, and then everything that hangs on it.
    func change(_ work: @Sendable (API, String) async throws -> Void) async throws { try await ask(work); await loadSubjects() }
    func count(archived yes: Bool) async throws { grades.take(try await ask { try await $0.count(archived: yes, token: $1) }) }
    func setTarget(_ gpa: Double?, degree: Double?, scale: Int) async throws { grades.take(try await ask { try await $0.setTarget(gpa, degree: degree, scale: scale, token: $1) }) }
    func setLetters(_ l: [GradeBook.Letter], scale: Int) async throws { grades.take(try await ask { try await $0.setLetters(l, scale: scale, token: $1) }) }
    func loadLines() async {
        if lines.value == nil, let v = try? await ask({ try await $0.last().lines(token: $1) }) { lines.take(v) }
        do { lines.take(try await ask { try await $0.lines(token: $1) }) } catch { lines.fail(error) }
    }
    /// The colours the student chose go through the whole app.
    private func show(_ all: [OwnSubject]) {
        Subject.choose(Dictionary(all.compactMap { s in Subject(colour: s.colour).map { (s.name, $0) } }) { a, _ in a })
        subjects.take(all)
    }
    func add(term: String) async throws -> StudyTerm { let t = try await ask { try await $0.add(term: term, token: $1) }; terms.append(t); return t }
    func setScale(_ n: Int, clear: Int? = nil) async throws { grades.take(try await ask { try await $0.setScale(n, clear: clear, token: $1) }) }

    /// What has no id of its own is looked for first when an earlier answer got lost, so it never stands there twice.
    func save(_ d: SubjectDraft) async throws {
        let place = d.place
        func like() async throws -> [(id: String, name: String)] {
            switch d.kind {
            case .subject: try await ask { try await $0.ownSubjects(token: $1) }.map { ($0.id, $0.name) }
            case .chapter: try await ask { try await $0.chapters(of: d.course ?? "", token: $1) }.map { ($0.id, $0.name) }
            case .mark: try await ask { try await $0.marks(of: d.course ?? "", token: $1) }.map { ($0.id, $0.name) }
            case .note, .doubt: []
            }
        }
        if !d.isSafeToRepeat {
            let there = try await like()
            if let before = unsure[d.id] { if there.contains(where: { !before.contains($0.id) && $0.name == d.name.trimmingCharacters(in: .whitespacesAndNewlines) }) { unsure[d.id] = nil; keep(nil, at: place); return } } else { unsure[d.id] = Set(there.map(\.id)) }
        }
        try await ask { try await $0.save(d, token: $1) }
        unsure[d.id] = nil; keep(nil, at: place)
    }
    func delete(_ kind: SubjectDraft.Kind, _ id: String, name: String) async throws {
        try await ask { try await $0.delete(kind, id, token: $1) }
        deleted = Deleted(kind: kind, id: id, name: name)
    }
    func takeBack() async throws { guard let d = deleted else { return }; try await ask { try await $0.restore(d.kind, d.id, token: $1) }; if deleted == d { deleted = nil } }
    func forgetDeleted() { deleted = nil }
}

/// The pages of this area by the names the pictures ask for, so that one line opens any of them.
enum LearnPage: String, Hashable, CaseIterable {
    case words, progress, subjects, notices, compare, ask, references, worksheets, packet, recordings
    @ViewBuilder var page: some View { switch self { case .words: DictionaryPage(); case .progress: ResultsPage(); case .subjects: SubjectsPage(); case .notices: NoticesPage(); case .compare: ComparePage(); case .ask: AssistantPage(); case .references: ReferencesPage(); case .worksheets: WorksheetsPage(); case .packet: PacketPage(); case .recordings: RecordingsPage() } }
}

/// What a part of a page has to show: nothing yet, an answer, or why there is none. An answer stays when a later try fails.
struct Loaded<T: Equatable>: Equatable {
    var value: T?, trouble: SignInTrouble?
    mutating func take(_ v: T) { value = v; trouble = nil }
    mutating func fail(_ e: any Error) { if !Task.isCancelled { trouble = SignInTrouble(e, google: false) } }
}
