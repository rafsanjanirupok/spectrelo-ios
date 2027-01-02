import SpectreloCore
import SwiftUI

/// Today: the student's own day from the account, kept on the phone; a made-up one for a guest and in pictures.
@Observable
final class DayModel {
    typealias Door = @Sendable () async throws -> (API, String)
    private(set) var book: DayBook?
    private(set) var trouble: SignInTrouble?
    private(set) var notices: [Notice]?
    private(set) var subjects: [StudyTask.Course] = []
    /// Every reminder, done ones too: for their own page.
    private(set) var bells: [Reminder]?
    private(set) var bellTrouble: SignInTrouble?
    private(set) var isMadeUp = true
    @ObservationIgnored private var door: Door?
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var asksAgain = false
    /// When the server last said which day it is: it wins over a phone whose clock is wrong.
    private var came: Date?
    /// Notices have their own answer, and their own word when it fails.
    private(set) var noticeTrouble: SignInTrouble?
    private let study = StudyModel.shared, file = URL.applicationSupportDirectory.appending(path: "day.json")
    private(set) var zone = TimeZone.current

    /// `isNew`: another person signed in, so nothing of the one before may stay.
    func enter(zone: TimeZone, isNew: Bool, _ door: @escaping Door) {
        round += 1; came = nil; noticeTrouble = nil; going?.cancel(); going = nil; self.zone = zone; self.door = door; isMadeUp = false; notices = nil; bells = nil; bellTrouble = nil; subjects = []; trouble = nil; moveTrouble = nil
        if isNew { study.clear(); order = []; keepOrder(); try? FileManager.default.removeItem(at: file); book = nil } else { order = UserDefaults.standard.stringArray(forKey: "day-order") ?? []; book = (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(DayBook.self, from: $0) }; if book?.day.date != DayClock(zone).date(.now) { book = nil } }
        study.changed = { [weak self] in self?.goSoon() }
        show()
    }
    func enterMadeUp(language: AppLanguage, zone: TimeZone, isNew: Bool) {
        round += 1; came = nil; noticeTrouble = nil; going?.cancel(); going = nil; door = nil; isMadeUp = true; self.zone = zone; notices = Self.madeUpNotices(language); bells = nil; bellTrouble = nil; subjects = []; trouble = nil; moveTrouble = nil
        order = []; if isNew { study.clear(); keepOrder(); try? FileManager.default.removeItem(at: file) }
        study.changed = { [weak self] in self?.show() }
        let new = DayBook.madeUp(language: language.rawValue, isLaw: UserDefaults.standard.string(forKey: "student") == "law", isEmpty: UserDefaults.standard.bool(forKey: "free-day"), zone: zone), me = round
        guard API.pause > 0 else { book = new; show(); return }
        book = nil; show(); Task { try? await Task.sleep(for: .seconds(API.pause)); if me == round { withAnimation(Motion.settle) { book = new; show() } } } // a slow line, for the pictures
    }

    /// The day with what still waits on the phone counted in.
    var shown: DayBook? {
        guard var b = book, isMadeUp || b.day.date == DayClock(zone).date(.now) || came.map({ Date.now.timeIntervalSince($0) < 900 }) ?? false else { return nil } // yesterday's list is not today's
        b.day = study.waiting.shown(on: b.day, in: zone)
        for i in b.overdue.indices { if let done = study.waiting.ticks[b.overdue[i].id] { b.overdue[i].doneAt = done ? b.day.date : nil } }
        return b
    }
    func session(_ t: StudyTask) -> Session { t.session(other: told("Other tasks")) }
    private func told(_ r: LocalizedStringResource) -> String { var r = r; r.locale = study.language.locale; return String(localized: r) }
    func isDone(_ r: Reminder) -> Bool { study.waiting.ticks[API.bell + r.id] ?? false }
    func show() {
        study.show(Day.ordered((shown?.day.tasks ?? []).map(session), by: order))
        guard let b = book else { return }
        if !isMadeUp { try? JSONEncoder().encode(b).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        Knocks.shared.tell(isMadeUp ? [] : (shown ?? b).knocks(after: .now).filter { study.waiting.ticks[$0.id] != true }, study.language)
    }

    private func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { guard let door else { throw CancellationError() }; let (a, t) = try await door(); return try await work(a, t) }
    private func goSoon() { show(); Task { await load() } }

    /// Sends what waits, then brings the day. One at a time; asked meanwhile, it goes round once more.
    func load() async {
        guard door != nil else { return }
        if let going { asksAgain = true; await going.value; return }
        let hold = UIApplication.shared.beginBackgroundTask()
        let t = Task { repeat { asksAgain = false; await once() } while asksAgain && !Task.isCancelled }
        going = t; await t.value; if going == t { going = nil }
        UIApplication.shared.endBackgroundTask(hold)
    }
    private func once() async {
        let me = round, sent = study.waiting
        if notices == nil, let n = try? await ask({ try await $0.last().notices(token: $1) }), me == round, notices == nil { notices = n }
        do {
            let left = try await ask { try await $0.send(sent, token: $1) }
            let new = try await ask { [book] in try await $0.dayBook(token: $1, before: book) }
            guard me == round else { return }
            study.changed = nil; book = new; came = .now; if let z = new.day.zone.flatMap({ TimeZone(identifier: $0) }) { zone = z }
            study.settle(sent, left: left); study.changed = { [weak self] in self?.goSoon() } // together, so no minute is missing in between
            withAnimation(Motion.settle) { show(); trouble = nil }
        } catch { if me == round { trouble = SignInTrouble(error, google: false) } }
        do { let n = try await ask { try await $0.notices(token: $1) }; if me == round { notices = n; noticeTrouble = nil } } catch { if me == round { noticeTrouble = SignInTrouble(error, google: false) } }
    }

    // MARK: The picture's subjects

    /// The student's own order of them, on this phone.
    @ObservationIgnored private var order: [String] = []
    /// Moving a subject away did not work.
    private(set) var moveTrouble: SignInTrouble?
    private func keepOrder() { if order.isEmpty { UserDefaults.standard.removeObject(forKey: "day-order") } else { UserDefaults.standard.set(order, forKey: "day-order") } }
    func shift(_ band: String, by step: Int) {
        order = Day.order(order, shown: study.places, moving: band, by: step)
        if !isMadeUp { keepOrder() }
        show()
    }
    /// What is not done yet of one subject goes to another day, or stays in the plan without one. Nothing is deleted.
    func move(_ band: String, to day: String?) async {
        let me = round, away = (shown?.day.tasks ?? []).filter { !$0.isDone && session($0).band == band }, ids = Set(away.map(\.id))
        guard !away.isEmpty else { return }
        moveTrouble = nil; withAnimation(Motion.settle) { book?.day.tasks.removeAll { ids.contains($0.id) }; show() }
        do { try await send(away) { _ in (day, nil) } } catch { if me == round { back(away); moveTrouble = SignInTrouble(error, google: false); await load() }; return }
        guard me == round else { return }
        PlannerModel.shared.offer(day == nil ? "Off today. It stays in your study plan." : "Moved") { [self] in
            guard me == round else { return }
            moveTrouble = nil
            do { try await send(away) { ($0.dueDate.map { String($0.prefix(10)) }, $0.dueTime) }; if me == round { back(away) } } catch { if me == round { moveTrouble = SignInTrouble(error, google: false) } }
        }
        await load()
    }
    private func send(_ tasks: [StudyTask], _ to: (StudyTask) -> (day: String?, time: String?)) async throws {
        guard !isMadeUp else { return }
        for t in tasks { let w = to(t); _ = try await ask { try await $0.move(task: t.id, to: w.day, time: w.time, token: $1) } }
    }
    private func back(_ tasks: [StudyTask]) {
        let here = Set((book?.day.tasks ?? []).map(\.id))
        withAnimation(Motion.settle) { book?.day.tasks += tasks.filter { !here.contains($0.id) }; show() }
    }

    // MARK: Tasks and reminders

    func loadSubjects() async { if subjects.isEmpty, let s = try? await ask({ try await $0.subjects(token: $1) }) { subjects = s } }
    func add(_ t: StudyTask) async throws {
        if isMadeUp { book?.day.tasks.append(t); show(); return }
        let new = try await ask { try await $0.add(task: t, token: $1) }
        if book?.day.tasks.contains(where: { $0.id == new.id }) == false { withAnimation(Motion.settle) { book?.day.tasks.append(new); show() } }
    }
    func remind(_ title: String, at: Date) async throws {
        let r = isMadeUp ? Reminder(id: UUID().uuidString, title: title, due: at) : try await ask { try await $0.remind(title, at: at, token: $1) }
        withAnimation(Motion.settle) { book?.reminders.append(r); show() }
    }
    func loadBells() async {
        let me = round
        if isMadeUp {
            if bells == nil {
                var done = Reminder(id: "r3", title: told("Return the library book"), due: .now - 86_400); done.doneAt = .now - 80_000
                bells = (book?.reminders ?? []) + [Reminder(id: "r2", title: told("Print the lab report"), body: told("Two copies"), due: .now + 90_000), done]
            }
            return
        }
        do { let all = try await ask { try await $0.reminders(token: $1) }; if me == round { withAnimation(Motion.settle) { bells = all; bellTrouble = nil } } } catch { if me == round { bellTrouble = SignInTrouble(error, google: false) } }
    }
    func comingThings() async -> [ComingThing] {
        let today = DayClock(zone).date(.now), last = DayClock(zone).date(.now + 90 * 86_400)
        if isMadeUp { return [ComingThing(id: "e1", kind: "assessment", title: told("Class test"), date: last)] + (book?.day.tasks ?? []).map { ComingThing(id: $0.id, kind: "task", title: $0.title, date: today) } }
        return (try? await ask { try await $0.comingThings(from: today, to: last, token: $1) }) ?? []
    }
    func save(_ d: ReminderDraft) async throws {
        var r: Reminder
        if isMadeUp { r = Reminder(id: d.id ?? UUID().uuidString, title: d.title, body: d.details.isEmpty ? nil : d.details, due: d.isBefore ? .now + 86_400 : d.at, about: d.isBefore ? d.thing : nil); if d.isBefore { r.kind = d.kind; r.before = d.minutes } }
        else { r = try await ask { try await $0.save(d, token: $1) } }
        withAnimation(Motion.settle) { put(r); if let i = book?.reminders.firstIndex(where: { $0.id == r.id }) { book?.reminders[i] = r } else { book?.reminders.append(r) }; show() }
    }
    func delete(_ r: Reminder) async throws {
        if !isMadeUp { try await ask { try await $0.delete(reminder: r.id, token: $1) } }
        withAnimation(Motion.settle) { bells?.removeAll { $0.id == r.id }; book?.reminders.removeAll { $0.id == r.id }; show() }
    }
    /// Done goes the way every tick goes, also without internet; opening it again asks the account at once.
    func set(_ r: Reminder, done: Bool) async throws {
        if done { tick(r, true); return }
        if r.doneAt == nil { tick(r, false); return }
        var new = r; new.doneAt = nil
        if !isMadeUp { new = try await ask { try await $0.again(reminder: r.id, token: $1) } }
        withAnimation(Motion.settle) { put(new); if book?.reminders.contains(where: { $0.id == r.id }) == false { book?.reminders.append(new) }; show() }
    }
    private func put(_ r: Reminder) { guard bells != nil else { return }; bells?.removeAll { $0.id == r.id }; bells?.append(r); bells?.sort { ($0.doneAt == nil ? 0 : 1, $0.due) < ($1.doneAt == nil ? 0 : 1, $1.due) } }
    func tick(_ r: Reminder, _ done: Bool) { study.tick(API.bell + r.id, done) }
    /// Called by the notification's own button too, when the list may not be loaded.
    func snooze(_ id: String, _ s: API.Snooze) async throws {
        guard !isMadeUp else { return }
        let i = book?.reminders.firstIndex { $0.id == id }
        do {
            let r = try await ask { try await $0.snooze(reminder: id, s, token: $1) }
            if let i { withAnimation(Motion.settle) { book?.reminders[i] = r; show() } }
            put(r)
        } catch { // it still rings here in an hour, when that was asked
            if s == .hour, let i { book?.reminders[i].due = .now + 3600; show() }
            throw error
        }
    }

    // MARK: Notices

    var hasNews: Bool { notices?.contains { !$0.isRead } ?? false }
    func open(_ n: Notice) async throws -> Notice {
        guard !isMadeUp else { read(n); return n }
        let whole = try await ask { try await $0.notice(n, token: $1) }
        if !n.isRead { try? await ask { try await $0.read(notice: n, token: $1) }; read(n) }
        return whole
    }
    private func read(_ n: Notice) { if let i = notices?.firstIndex(where: { $0.id == n.id }) { notices![i].isRead = true } }
    func answer(_ n: Notice) async throws {
        if !isMadeUp { try await ask { try await $0.answer(notice: n, token: $1) } }
        if let i = notices?.firstIndex(where: { $0.id == n.id }) { notices![i].isAnswered = true }
    }
    private static func madeUpNotices(_ language: AppLanguage) -> [Notice] {
        func told(_ r: LocalizedStringResource) -> String { var r = r; r.locale = language.locale; return String(localized: r) }
        if UserDefaults.standard.string(forKey: "student") != nil { return [] }
        return [Notice(id: "n1", home: told("Physics class"), title: told("Physics test moved to Thursday"), body: told("The test is in the same room, at the usual time."), at: .now - 7200, isUrgent: true, asksAnswer: true),
                Notice(id: "n2", home: told("Physics class"), title: told("The notes of this week are here"), body: told("Read them before the next class."), at: .now - 90000, isRead: true)]
    }
}
