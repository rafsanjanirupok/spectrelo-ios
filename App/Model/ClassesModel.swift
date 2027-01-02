import SpectreloCore
import SwiftUI

/// Something asked of the server: what came last, and what went wrong since. The old answer stays while a new one fails.
struct Fetched<T> { var value: T?, trouble: SignInTrouble? }

/// The student's classes. A guest and the pictures get made-up ones that live on the phone and answer as the server does.
@Observable
final class ClassesModel {
    typealias Door = @Sendable () async throws -> (API, String)
    /// Whose classes these are, and in which language made-up ones speak.
    struct Owner: Equatable { let account: String?, language: AppLanguage }
    static let shared = ClassesModel()
    private(set) var owner: Owner?
    private(set) var all = Fetched<[ClassRoom]>()
    private(set) var hidden = Fetched<[HiddenPerson]>()
    /// Live classes of the student's courses in the next seven days.
    private(set) var live = Fetched<[LiveClass]>()
    /// The courses a tutor runs, and those the team took down.
    private(set) var taught = Fetched<[ClassRoom]>()
    private(set) var takenDown: [TakenDownCourse] = []
    private(set) var isMadeUp = true
    /// What was typed on the way into a class: it stays when the page is left or the server says no.
    var code = ""
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private(set) var round = 0
    @ObservationIgnored private var desks: [String: ClassDesk] = [:]
    @ObservationIgnored private var asked = 0
    private init() {}

    func enter(_ door: @escaping Door) { clear(); isMadeUp = false; self.door = door }
    func enterMadeUp(language: AppLanguage, zone: TimeZone) { let api = MadeUpClasses(language: language.rawValue, teaches: UserDefaults.standard.bool(forKey: "teacher"), zone: zone).api(language: language.rawValue); clear(); isMadeUp = true; door = { (api, "made-up") } }
    func clear() { round += 1; owner = nil; all = .init(); hidden = .init(); live = .init(); taught = .init(); takenDown = []; desks = [:]; code = ""; door = { throw CancellationError() } }
    /// Opens the door for whoever uses the app now. Nothing happens when it is open for them already.
    func ready(for app: AppModel) {
        let o = Self.owner(in: app); guard owner != o else { return }
        if o.account == nil { enterMadeUp(language: app.language, zone: app.zone) } else { enter { [weak app] in guard let app else { throw CancellationError() }; return try await app.call { ($0, $1) } } }
        owner = o
    }
    static func owner(in app: AppModel) -> Owner { app.isDemo || app.saved == nil ? Owner(account: nil, language: app.language) : Owner(account: app.saved?.user.id, language: .english) }

    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { let (api, token) = try await door(); return try await work(api, token) }
    func load() async {
        let me = round; asked += 1; let mine = asked
        if all.value == nil, !isMadeUp, let c = try? await ask({ try await $0.last().classes(token: $1) }), me == round, mine == asked { all.value = c }
        do { let c = try await ask { try await $0.classes(token: $1) }; if me == round, mine == asked { all = .init(value: isMadeUp && UserDefaults.standard.string(forKey: "student") != nil ? [] : c) } } catch { if me == round, mine == asked { all.trouble = SignInTrouble(error, google: false) } }
    }
    func loadLive() async {
        let me = round
        do { let l = try await ask { try await $0.liveSoon(token: $1) }; if me == round { live = .init(value: isMadeUp && UserDefaults.standard.string(forKey: "student") != nil ? [] : l) } } catch { if me == round { live.trouble = SignInTrouble(error, google: false) } }
    }
    func desk(_ room: ClassRoom) -> ClassDesk { if let d = desks[room.id] { return d }; let d = ClassDesk(room, classes: self); desks[room.id] = d; return d }

    /// Sent once. A class stands in the list at once, and is greeted when it is new to the student.
    func join() async throws -> (joined: Joined, isNew: Bool) {
        let me = round, c = InviteCode.find(in: code), j = try await ask { try await $0.join(code: c, token: $1) }
        guard me == round else { throw CancellationError() }
        code = ""
        guard case .room(let r) = j else { return (j, true) }
        let isNew = all.value?.contains { $0.id == r.id } != true
        asked += 1
        if isNew { withAnimation(Motion.settle) { all = .init(value: [r] + (all.value ?? [])) } }
        if isNew { desks[r.id] = nil; desk(r).isNew = true }
        return (j, isNew)
    }
    /// The founder is its class rep.
    func start(_ d: ClassDetails) async throws -> ClassRoom {
        let me = round, r = try await ask { try await $0.start(class: d, token: $1) }
        guard me == round else { throw CancellationError() }
        asked += 1; withAnimation(Motion.settle) { all = .init(value: [r] + (all.value ?? [])) }
        return r
    }
    func put(_ r: ClassRoom) { asked += 1; if let i = all.value?.firstIndex(where: { $0.id == r.id }) { withAnimation(Motion.settle) { all.value?[i] = r } }; if let i = taught.value?.firstIndex(where: { $0.id == r.id }) { withAnimation(Motion.settle) { taught.value?[i] = r } } }
    func close(_ room: ClassRoom) async throws { let me = round; try await ask { try await $0.close(class: room.id, token: $1) }; forget(room, me) }
    func leave(_ room: ClassRoom) async throws { let me = round; try await ask { try await $0.leave(space: room.id, token: $1) }; forget(room, me) }
    private func forget(_ room: ClassRoom, _ me: Int) {
        if me == round { asked += 1; withAnimation(Motion.settle) { all.value?.removeAll { $0.id == room.id }; taught.value?.removeAll { $0.id == room.id } }; desks[room.id] = nil }
    }

    // MARK: Courses a tutor runs

    func loadTaught() async {
        let me = round
        do { let c = try await ask { try await $0.taughtCourses(token: $1) }; if me == round { withAnimation(Motion.settle) { taught = .init(value: c) }; for r in c { desks[r.id]?.room = r } } } catch { if me == round { taught.trouble = SignInTrouble(error, google: false) } }
        if let t = try? await ask({ try await $0.takenDown(token: $1) }), me == round { withAnimation(Motion.settle) { takenDown = t } }
    }
    func start(course d: CourseDraft) async throws -> ClassRoom {
        let me = round, r = try await ask { try await $0.start(course: d, token: $1) }
        guard me == round else { throw CancellationError() }
        withAnimation(Motion.settle) { taught = .init(value: (taught.value ?? []) + [r]) }
        return r
    }

    // MARK: People who were hidden

    func loadHidden() async {
        let me = round
        do { let h = try await ask { try await $0.hiddenPeople(token: $1) }; if me == round { hidden = .init(value: h) } } catch { if me == round { hidden.trouble = SignInTrouble(error, google: false) } }
    }
    func unhide(_ id: String) async throws {
        let me = round; try await ask { try await $0.unhide(id, token: $1) }
        if me == round { withAnimation(Motion.settle) { hidden.value?.removeAll { $0.id == id } }; await readAgain() }
    }
    /// Hidden words are kept back by the server: whatever is on the phone is asked for again.
    func readAgain() async { for d in desks.values { await d.readAgain() } }
}

extension AppModel { var classes: ClassesModel { .shared } }

/// One class, with everything of it that was opened. What was typed here stays while the app runs.
@Observable
final class ClassDesk {
    /// Renewed when the course's own options come after the page was opened.
    var room: ClassRoom
    var notices = Fetched<[ClassNotice]>()
    var polls = Fetched<[Poll]>()
    var hours = Fetched<[ClassHour]>()
    var people = Fetched<[ClassMate]>()
    var files = Fetched<[ClassFile]>()
    var questions = Fetched<[ClassQuestion]>()
    /// Questions that were opened, with their answers.
    var opened: [String: Fetched<ClassQuestion>] = [:]
    var chapters = Fetched<[ChapterList]>()
    var attendance = Fetched<OwnAttendance>()
    var groups = Fetched<[StudyGroup]>()
    /// For the class rep alone.
    var slots = Fetched<[RoutineSlot]>()
    var rolls = Fetched<RollSheets>()
    var reported = Fetched<[ClassReport]>()
    var readers: [String: Fetched<[NoticeReader]>] = [:]
    /// For the class rep: how many have read each of the last notices.
    var reach: [String: NoticeReach] = [:]
    /// Attendance being taken: a phone put away in the middle of it loses nothing while the app runs.
    var roll: RollDraft?
    var noticeDraft: NoticeDraft?
    var sending: Double?
    /// For a tutor: every lesson of the course, drafts too.
    var lessons = Fetched<CourseLessons>()
    var live = Fetched<[TaughtLive]>()
    var exams = Fetched<[TaughtExam]>()
    /// Marks that were given and not saved yet, by the try. Going back loses none.
    var marking: [String: MarkDraft] = [:]
    /// What is being written, by place. It stays after an error and after going back.
    var drafts: [String: String] = [:]
    /// Just joined: the class greets once.
    var isNew = false
    @ObservationIgnored let classes: ClassesModel
    @ObservationIgnored private let round: Int
    @ObservationIgnored private var turns: [AnyKeyPath: Int] = [:]
    @ObservationIgnored private var tables: [String: GroupDesk] = [:]
    init(_ room: ClassRoom, classes: ClassesModel) { self.room = room; self.classes = classes; round = classes.round }

    /// A page that is still open after another account signed in asks for nothing any more.
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T {
        guard round == classes.round else { throw CancellationError() }
        let v = try await classes.ask(work); guard round == classes.round else { throw CancellationError() }; return v
    }
    /// Only the last question counts: an older answer that arrives late is dropped.
    func load<T: Sendable>(_ k: ReferenceWritableKeyPath<ClassDesk, Fetched<T>>, _ work: (API, String) async throws -> T) async {
        let me = turn(k)
        if self[keyPath: k].value == nil, let v = try? await ask({ try await work($0.last(), $1) }), turns[k] == me { self[keyPath: k].value = v }
        do { let v = try await ask(work); if turns[k] == me { withAnimation(Motion.settle) { self[keyPath: k] = Fetched(value: v) } } } catch { if turns[k] == me, let t = SignInTrouble(error, google: false) { self[keyPath: k] = Fetched(value: error.closesDoor ? nil : self[keyPath: k].value, trouble: t) } }
    }
    /// Changed here: an answer that is still on its way knows nothing of it.
    func change<T>(_ k: ReferenceWritableKeyPath<ClassDesk, Fetched<T>>, _ how: (inout T) -> Void) { _ = turn(k); if var v = self[keyPath: k].value { how(&v); withAnimation(Motion.settle) { self[keyPath: k] = Fetched(value: v) } } }
    @discardableResult private func turn(_ k: AnyKeyPath) -> Int { turns[k, default: 0] += 1; return turns[k]! }

    func start() async {
        async let a: Void = loadNotices(), b: Void = loadPolls(), c: Void = loadHours()
        _ = await (a, b, c)
    }
    func loadNotices() async { await load(\.notices) { try await $0.notices(in: room.id, token: $1) } }
    func loadPolls() async { if room.hasTalk { await load(\.polls) { try await $0.polls(in: room.id, token: $1) } } }
    func loadHours() async { await load(\.hours) { try await $0.routine(of: room.id, token: $1) } }
    func loadPeople() async { await load(\.people) { try await $0.people(in: room.id, token: $1) } }

    /// Opening a notice is reading it; the answer brings all of it.
    func read(_ id: String) async throws { let n = try await ask { try await $0.read(notice: id, in: room.id, token: $1) }; put(n) }
    func answer(_ id: String) async throws { let n = try await ask { try await $0.answer(notice: id, in: room.id, token: $1) }; put(n) }
    func put(_ n: ClassNotice) { change(\.notices) { l in if let i = l.firstIndex(where: { $0.id == n.id }) { l[i] = n } else { l.insert(n, at: 0) } } }
    func vote(_ option: String, in poll: String) async throws { let p = try await ask { try await $0.vote(option, poll: poll, in: room.id, token: $1) }; change(\.polls) { l in if let i = l.firstIndex(where: { $0.id == p.id }) { l[i] = p } } }

    func report(_ t: ClassThing, _ why: ReportReason) async throws { try await ask { try await $0.report(t, in: room.id, why, note: nil, token: $1) } }
    func hide(_ t: ClassThing) async throws { _ = try await ask { try await $0.hide(t, in: room.id, token: $1) }; await classes.readAgain() }
    func readAgain() async {
        if polls.value != nil { await loadPolls() }
        if people.value != nil { await loadPeople() }
        if questions.value != nil { await loadQuestions() }
        for id in opened.keys { await open(question: id) }
        for t in tables.values { await t.load() }
    }

    // MARK: Files, questions, chapters, attendance

    func loadFiles() async { await load(\.files) { try await $0.files(in: room.id, token: $1) } }
    func remove(file id: String) async throws { try await ask { try await $0.remove(file: id, in: room.id, token: $1) }; change(\.files) { $0.removeAll { $0.id == id } } }
    func loadQuestions() async { await load(\.questions) { try await $0.questions(in: room.id, token: $1) } }
    /// The whole list holds the newest hundred: those under one lesson are asked for by themselves and put with them.
    func loadQuestions(of lesson: String) async {
        await loadQuestions()
        if let l = try? await ask({ try await $0.questions(in: room.id, lesson: lesson, token: $1) }) { change(\.questions) { all in all += l.filter { q in !all.contains { $0.id == q.id } } } }
    }
    func open(question id: String) async {
        do { let q = try await ask { try await $0.question(id, in: room.id, token: $1) }; withAnimation(Motion.settle) { opened[id] = .init(value: q) }; change(\.questions) { l in if let i = l.firstIndex(where: { $0.id == id }) { l[i] = q } } } catch { if let t = SignInTrouble(error, google: false) { opened[id, default: .init()].trouble = t } }
    }
    /// Sent once: an answer that got lost may have arrived, so the student decides whether to send again.
    func ask(_ title: String, more: String, lesson: String? = nil, note: PostNote? = nil) async throws -> ClassQuestion { let q = try await ask { try await $0.ask(title, more: more, lesson: lesson, note: note, in: room.id, token: $1) }; change(\.questions) { $0.insert(q, at: 0) }; return q }
    func answer(_ words: String, note: PostNote? = nil, to q: String) async throws { try await ask { try await $0.answer(words, note: note, question: q, in: room.id, token: $1) }; await open(question: q) }
    func remove(question q: String, answer: String? = nil) async throws {
        try await ask { try await $0.remove(question: q, answer: answer, in: room.id, token: $1) }
        if answer == nil { opened[q] = nil; change(\.questions) { $0.removeAll { $0.id == q } } } else { await open(question: q) }
    }
    func helped(_ answer: String?, in q: String) async throws { try await ask { try await $0.helped(answer, question: q, in: room.id, token: $1) }; await open(question: q) }
    func loadChapters() async { await load(\.chapters) { try await $0.chapterLists(in: room.id, token: $1) } }
    func add(chapters id: String) async throws -> AddedChapters { let a = try await ask { try await $0.add(chapters: id, in: room.id, token: $1) }; await loadChapters(); return a }
    func loadAttendance() async { await load(\.attendance) { try await $0.attendance(in: room.id, token: $1) } }

    // MARK: Study groups

    func loadGroups() async { await load(\.groups) { try await $0.groups(in: room.id, token: $1) } }
    func put(_ g: StudyGroup) { change(\.groups) { l in if let i = l.firstIndex(where: { $0.id == g.id }) { l[i] = g } else { l.insert(g, at: 0) } } }
    func start(group name: String) async throws -> StudyGroup { let g = try await ask { try await $0.start(group: name, in: room.id, token: $1) }; put(g); return g }
    func table(_ id: String) -> GroupDesk { if let t = tables[id] { return t }; let t = GroupDesk(id, desk: self); tables[id] = t; return t }
}

/// One study group: its messages and its people.
@Observable
final class GroupDesk {
    let id: String
    private(set) var talk = Fetched<GroupTalk>()
    private(set) var people = Fetched<[GroupMate]>()
    private(set) var tasks = Fetched<[GroupTask]>()
    private(set) var meetings = Fetched<[GroupMeeting]>()
    @ObservationIgnored let desk: ClassDesk
    @ObservationIgnored private var turn = 0
    init(_ id: String, desk: ClassDesk) { self.id = id; self.desk = desk }
    var group: StudyGroup? { desk.groups.value?.first { $0.id == id } }

    func load() async {
        turn += 1; let me = turn
        do {
            let p = try await desk.ask { try await $0.people(inGroup: id, in: desk.room.id, token: $1) }; if me == turn { people = .init(value: p) }
            guard group?.isJoined == true else { return } // what is written inside is for the people in it
            let t = try await desk.ask { try await $0.talk(inGroup: id, in: desk.room.id, token: $1) }
            if me == turn { withAnimation(Motion.quick) { if talk.value == nil { talk.value = t } else { talk.value!.renew(t) }; talk.trouble = nil } }
        } catch { if me == turn, let t = SignInTrouble(error, google: false) { if people.value == nil { people.trouble = t } else { talk.trouble = t } } }
    }
    func older() async throws {
        guard let first = talk.value?.messages.first else { return }
        let t = try await desk.ask { try await $0.talk(inGroup: id, before: first.id, in: desk.room.id, token: $1) }; talk.value?.add(older: t)
    }
    func say(_ words: String) async throws { let m = try await desk.ask { try await $0.say(words, inGroup: id, in: desk.room.id, token: $1) }; turn += 1; withAnimation(Motion.settle) { talk.value?.messages.append(m) } }
    func remove(_ message: String) async throws { try await desk.ask { try await $0.remove(message: message, inGroup: id, in: desk.room.id, token: $1) }; await load() }
    func join() async throws { let g = try await desk.ask { try await $0.join(group: id, in: desk.room.id, token: $1) }; desk.put(g); await load() }
    func leave() async throws { try await desk.ask { try await $0.leave(group: id, in: desk.room.id, token: $1) }; turn += 1; talk = .init(); tasks = .init(); meetings = .init(); await desk.loadGroups() }
    /// Whoever is in charge closes it for everyone.
    func close() async throws { try await desk.ask { try await $0.close(group: id, in: desk.room.id, token: $1) }; turn += 1; await desk.loadGroups() }

    // MARK: To do, and a time to meet

    func loadTasks() async {
        do { let t = try await desk.ask { try await $0.tasks(inGroup: id, in: desk.room.id, token: $1) }; withAnimation(Motion.quick) { tasks = .init(value: t) } } catch { if let t = SignInTrouble(error, google: false) { tasks.trouble = t } }
    }
    func save(_ d: GroupTaskDraft) async throws { _ = try await desk.ask { try await $0.save(task: d, inGroup: id, in: desk.room.id, token: $1) }; await loadTasks() }
    func tick(_ t: GroupTask) async throws { _ = try await desk.ask { try await $0.tick(task: t.id, done: !t.isDone, inGroup: id, in: desk.room.id, token: $1) }; await loadTasks() }
    func remove(task: String) async throws { try await desk.ask { try await $0.remove(task: task, inGroup: id, in: desk.room.id, token: $1) }; await loadTasks() }

    func loadMeetings() async {
        do { let m = try await desk.ask { try await $0.meetings(inGroup: id, in: desk.room.id, token: $1) }; withAnimation(Motion.quick) { meetings = .init(value: m) } } catch { if let t = SignInTrouble(error, google: false) { meetings.trouble = t } }
    }
    private func put(_ m: GroupMeeting) { guard let i = meetings.value?.firstIndex(where: { $0.id == m.id }) else { return }; withAnimation(Motion.quick) { meetings.value?[i] = m } }
    func ask(meeting title: String, times: [Date]) async throws { _ = try await desk.ask { try await $0.ask(meeting: title, times: times, inGroup: id, in: desk.room.id, token: $1) }; await loadMeetings() }
    func tick(_ times: Set<String>, in m: String) async throws { put(try await desk.ask { try await $0.tick(times: times, meeting: m, inGroup: id, in: desk.room.id, token: $1) }) }
    func settle(_ time: String?, in m: String) async throws { put(try await desk.ask { try await $0.settle(time: time, meeting: m, inGroup: id, in: desk.room.id, token: $1) }) }
    func remove(meeting: String) async throws { try await desk.ask { try await $0.remove(meeting: meeting, inGroup: id, in: desk.room.id, token: $1) }; await loadMeetings() }
}

extension Date.FormatStyle {
    /// Days and hours of the account, not of the phone.
    func `in`(_ zone: TimeZone) -> Self { var s = self; s.timeZone = zone; return s }
}
extension String {
    /// A name keeps its own direction inside a sentence of another one.
    var alone: String { "\u{2068}\(self)\u{2069}" }
}
