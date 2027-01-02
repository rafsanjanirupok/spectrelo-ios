import SpectreloCore
import SwiftUI

/// Today's tasks as light, the study timer, and what was studied and ticked until the account has it.
@Observable
final class StudyModel {
    /// One for the whole app: the buttons in the Dynamic Island find it here, also when no window is open.
    static let shared = StudyModel()
    private(set) var sessions: [Session] = []
    private(set) var clock: StudyClock? { didSet { if clock != oldValue { follow() } } }
    /// Minutes and ticks the account has not got yet. Kept on the phone: a button in the island may be the last thing for hours.
    private(set) var waiting = Studied() { didSet { if waiting != oldValue { keep(waiting, "studied"); if !waiting.isEmpty { changed?() } } } }
    @ObservationIgnored var changed: (() -> Void)?
    var language = AppLanguage.english { didSet { if language != oldValue, clock != nil { follow() } } }
    /// The student's choice in Settings: a sound when the time is over.
    var rings: Bool { didSet { UserDefaults.standard.set(rings, forKey: "focus-rings"); if clock != nil { follow() } } }
    /// Free study starts with the length chosen last time; 0 counts upwards.
    var lastLength = UserDefaults.standard.object(forKey: "focus-length") as? Int ?? 25 { didSet { if !isDemo { UserDefaults.standard.set(lastLength, forKey: "focus-length") } } }
    /// Until when the break lasts. It is not study time.
    var rest: Date?
    /// Counts up when something was finished: haptics listen to it.
    private(set) var finished = 0
    private let outside = FocusOutside()
    private let isDemo = ProcessInfo.processInfo.arguments.contains("-demo")

    private init() {
        rings = UserDefaults.standard.object(forKey: "focus-rings") as? Bool ?? true
        guard !isDemo else { return }
        func kept<T: Decodable>(_ t: T.Type, _ key: String) -> T? { UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(t, from: $0) } }
        clock = kept(StudyClock.self, "clock"); waiting = kept(Studied.self, "studied") ?? Studied() // both go on when the app was closed meanwhile
    }
    private func keep<T: Encodable>(_ v: T?, _ key: String) { if !isDemo { UserDefaults.standard.set(v.flatMap { try? JSONEncoder().encode($0) }, forKey: key) } }

    /// The island, the Lock Screen and the notification follow the clock.
    func follow() { keep(clock, "clock"); outside.show(clock, language: language, rings: rings) }
    /// A button outside the app.
    func press(_ act: FocusIntent.Act?) async {
        switch act { case .hold: toggle(); case .more: more(); case .finish: finish(); case nil: break }
        await outside.settled()
    }

    // MARK: The day

    func show(_ s: [Session]) { if s != sessions { withAnimation(Motion.light) { sessions = s } } }
    /// The subjects of the picture that can be moved, from the top down.
    var places: [String] { var seen = Set<String>(); return sessions.map(\.band).filter { seen.insert($0).inserted } }
    var running: Session? { clock?.session }
    var next: Session? { sessions.first { !$0.isDone && $0.id != clock?.sessionID } }
    /// Studying without a task: also possible on a day with nothing planned.
    static let free = "free"
    var free: Session {
        var words: LocalizedStringResource = "Free study"; words.locale = language.locale; let w = String(localized: words)
        return Session(id: Self.free, subject: .physics, minutes: 25, title: w, course: w)
    }
    /// What the light shows: the day's tasks, and what is studied besides them.
    var lit: [Session] {
        if let r = running, !sessions.contains(where: { $0.id == r.id }) { var l = r; if l.minutes == 0 { l.minutes = max(25, sessions.map(\.minutes).max() ?? 0); l.isGuess = true }; return sessions + [l] }
        return sessions.isEmpty ? [free] : sessions
    }
    func bands(at now: Date) -> [Band] { Day.bands(lit, running: clock.map { ($0.sessionID, $0.part(at: now)) }) }

    // MARK: The timer

    /// Another one that runs is put down first, and its minutes count.
    func start(_ s: Session) { log(); rest = nil; withAnimation(Motion.settle) { clock = StudyClock(s, now: .now) } }
    func toggle() { withAnimation(Motion.quick) { clock?.isRunning == true ? clock?.pause(at: .now) : clock?.resume(at: .now) } }
    func more() { withAnimation(Motion.quick) { clock?.extend(minutes: 5, at: .now) } }
    /// Nothing of it counts.
    func throwAway() { withAnimation(Motion.settle) { clock = nil } }
    /// The minutes count, the task stays open.
    func putDown() { log(); withAnimation(Motion.settle) { clock = nil } }
    func finish() {
        guard let r = running else { return }
        log(); withAnimation(Motion.light) { clock = nil }
        if r.id != Self.free { tick(r.id, true) } else { finished += 1 }
    }
    private func log() { if let f = clock?.studied(at: .now) { waiting.add(f) } }
    func tick(_ id: String, _ done: Bool) {
        if done, clock?.sessionID == id { log(); clock = nil }
        waiting.tick(id, done); if done { finished += 1 }
    }
    /// The account has these now.
    func settle(_ sent: Studied, left: Studied) {
        for f in sent.focus where !left.focus.contains(f) { waiting.forget(focus: f.id) }
        for (id, done) in sent.ticks where left.ticks[id] == nil { waiting.forget(tick: id, done) }
    }
    /// Someone else's day begins here.
    func clear() { clock = nil; rest = nil; waiting = Studied(); sessions = [] }
}
