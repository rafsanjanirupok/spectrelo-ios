import AVFoundation
import SpectreloCore
import SwiftUI

/// Where a lesson is: its course and its own id.
struct LessonPlace: Hashable { let course: String, lesson: String }

/// The student's courses. A guest and the pictures get made-up ones that live on the phone and answer as the server does.
@Observable
final class CoursesModel {
    typealias Door = @Sendable () async throws -> (API, String)
    private(set) var all: [Course]?
    private(set) var lessons: [String: [Lesson]] = [:]
    private(set) var trouble: SignInTrouble?
    private(set) var exams: [String: [CourseExam]] = [:]
    /// My learning, as the server says it in one answer. The batches are a part of it.
    private(set) var learning = Loaded<Learning>()
    var batches: BatchList? { learning.value?.batches }
    /// A batch to open there, asked for on another tab.
    var opensBatch: String?
    /// A course to go on to from the page that is open there.
    var pushes: Course?
    /// Words begun in a batch's talk, kept when the page is left.
    @ObservationIgnored var begun: [String: String] = [:]
    @ObservationIgnored private(set) var sittings: [String: CourseSitting] = [:]
    /// The lesson that goes on in the small window after its page was left.
    var small: LessonDesk?
    /// The small window was asked to become the page again.
    var wanted: LessonPlace?
    /// The Books tab shows its courses: chosen there, or by whoever leads to a course.
    /// The choice stays for the next start; somebody who has courses and never chose finds them first.
    var isChosen = UserDefaults.standard.bool(forKey: "learn-courses") { didSet { if !ProcessInfo.processInfo.arguments.contains("-demo") { UserDefaults.standard.set(isChosen, forKey: "learn-courses") } } }
    /// Courses and batches: every one there is, or only the student's own.
    var showsAll = false
    private(set) var catalogue = Loaded<[ListedCourse]>()
    func loadCatalogue() async { let me = round; do { let l = try await ask { try await $0.allCourses(token: $1) }; if me == round { catalogue.take(l) } } catch { if me == round { catalogue.fail(error) } } }
    /// A course to open there, asked for on another tab.
    var opens: Course?
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private var round = 0
    /// What was watched and could not be told yet.
    @ObservationIgnored var unsent: [LessonPlace: WatchLog] = [:]
    @ObservationIgnored private let pictures: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 120; return c }()

    func enter(_ door: @escaping Door) { clear(); self.door = door }
    func enterMadeUp(language: AppLanguage) {
        let made = MadeUpCourses(language: language.rawValue), api = made.api(language: language.rawValue), isLong = UserDefaults.standard.bool(forKey: "long"); clear()
        door = { if isLong { await made.grow() }; return (api, "made-up") }
    }
    func clear() { round += 1; small?.stop(); small = nil; wanted = nil; opens = nil; all = nil; lessons = [:]; exams = [:]; homes = [:]; learning = Loaded(); catalogue = Loaded(); showsAll = false; opensBatch = nil; pushes = nil; begun = [:]; sittings = [:]; unsent = [:]; trouble = nil; pictures.removeAllObjects(); door = { throw CancellationError() } }

    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { let (api, token) = try await door(); return try await work(api, token) }
    /// What the server said last time, for the first look at a page.
    private func early<T: Sendable>(_ work: (API, String) async throws -> T) async -> T? { try? await ask { try await work($0.last(), $1) } }
    func load() async {
        let me = round
        Task { await loadLearning() }
        if all == nil, let c = await early({ try await $0.courses(token: $1) }), me == round, all == nil { all = c }
        do { let c = try await ask { try await $0.courses(token: $1) }; if me == round { all = UserDefaults.standard.string(forKey: "student") == nil ? c : []; trouble = nil; if !c.isEmpty, UserDefaults.standard.object(forKey: "learn-courses") == nil, !ProcessInfo.processInfo.arguments.contains("-demo") { isChosen = true } } } catch { if me == round { trouble = SignInTrouble(error, google: false) }; return }
        // The lesson to go on with is known only from a course's lessons: asked for the first courses that were begun, no more.
        for c in (all ?? []).filter({ c in c.isOpen && !c.runs && c.lessons.map { $0.done < $0.total } ?? false }).prefix(3) where lessons[c.id] == nil { try? await loadLessons(of: c) }
    }
    func loadLearning() async {
        let me = round
        if learning.value == nil, let l = await early({ try await $0.learning(token: $1) }), me == round, learning.value == nil { learning.take(l) }
        do { let l = try await ask { try await $0.learning(token: $1) }, shown = UserDefaults.standard.string(forKey: "student") == nil ? l : Learning(); if me == round, shown != learning.value || learning.trouble != nil { withAnimation(Motion.quick) { learning.take(shown) } } }
        catch { if me == round { learning.fail(error) } }
    }
    func loadLessons(of course: Course) async throws {
        guard course.isOpen else { return } // the server would refuse, and there is nothing to show
        let me = round
        if lessons[course.id] == nil, let l = await early({ try await $0.lessons(of: course.id, token: $1) }), me == round, lessons[course.id] == nil { lessons[course.id] = l }
        do { let l = try await ask { try await $0.lessons(of: course.id, token: $1) }; if me == round { if lessons[course.id] != l { lessons[course.id] = l }; count(course.id) } } catch { if me == round, error.closesDoor { lessons[course.id] = nil }; throw error }
    }
    /// The circle in the list of lessons.
    func setDone(_ on: Bool, _ lesson: String, in course: String) async throws { let l = try await ask { try await $0.setDone(on, lesson, of: course, token: $1) }; changed(lesson, in: course) { $0.isDone = l.isDone } }
    func leave(_ course: String) async throws {
        let me = round; try await ask { try await $0.leave(space: course, token: $1) }
        guard me == round else { return }
        if small?.place.course == course { small?.stop(); small = nil }
        withAnimation(Motion.settle) { all?.removeAll { $0.id == course } }; lessons[course] = nil; exams[course] = nil; await loadLearning()
    }
    /// A batch's home as it was seen last, renewed each time it is opened.
    private(set) var homes: [String: Batch] = [:]
    func loadBatch(_ id: String) async throws {
        let me = round
        if homes[id] == nil, let b = await early({ try await $0.batch(id, token: $1) }), me == round, homes[id] == nil { homes[id] = b }
        do { let b = try await ask { try await $0.batch(id, token: $1) }; if me == round, homes[id] != b { withAnimation(homes[id] == nil ? nil : Motion.quick) { homes[id] = b } } } catch { if me == round, error.closesDoor { homes[id] = nil }; throw error }
    }
    /// Search looks through the lessons of every course that is open; those not read yet are read once.
    func loadAllLessons() async { for c in all ?? [] where c.isOpen && lessons[c.id] == nil { if Task.isCancelled { return }; try? await loadLessons(of: c) } }
    func loadExams(of course: String) async throws { let me = round; if exams[course] == nil, let l = await early({ try await $0.courseExams(of: course, token: $1) }), me == round, exams[course] == nil { exams[course] = l }; let l = try await ask { try await $0.courseExams(of: course, token: $1) }; if me == round, exams[course] != l { withAnimation(Motion.quick) { exams[course] = l } } }
    func loadExam(_ id: String, of course: String) async throws -> CourseExam {
        let me = round, e = try await ask { try await $0.courseExam(id, of: course, token: $1) }
        if me == round, let i = exams[course]?.firstIndex(where: { $0.id == id }) { exams[course]![i] = e }
        return e
    }
    /// Photographed pages that are not sent yet lie here, a folder for each sitting.
    static let pagesFolder = URL.applicationSupportDirectory.appending(path: "answer-pages")
    /// The sitting goes on with the same clock and the same waiting answers when its page is opened again.
    func sitting(_ p: CoursePaper, of e: CourseExam) -> CourseSitting {
        if let s = sittings[p.id], s.isRunning { return s }
        let door = door, s = CourseSitting(p, server: .init(e, p.id, api: door), pages: AnswerPages(p.photos, server: .init(at: API.sittingPath(e, p.id), api: door), folder: Self.pagesFolder.appending(path: p.id)))
        sittings[p.id] = s; return s
    }
    /// At signing out nothing of an answer stays on this phone.
    func forgetPages() { sittings.values.forEach { $0.pages.stop() }; sittings = [:]; try? FileManager.default.removeItem(at: Self.pagesFolder) }
    func page(_ p: AnswerPage) async -> UIImage? {
        if let i = pictures.object(forKey: p.id as NSString) { return i }
        guard let d = try? await ask({ try await $0.bytes(of: p, token: $1) }), let i = await UIImage(data: d)?.byPreparingForDisplay() else { return nil }
        pictures.setObject(i, forKey: p.id as NSString); return i
    }
    func course(_ id: String) -> Course? { all?.first { $0.id == id } }
    /// Changed on a lesson's page: the list shows it at once.
    func changed(_ id: String, in course: String, _ how: (inout Lesson) -> Void) {
        guard let i = lessons[course]?.firstIndex(where: { $0.id == id }) else { return }
        how(&lessons[course]![i]); count(course)
    }
    private func count(_ course: String) {
        guard let l = lessons[course], let i = all?.firstIndex(where: { $0.id == course }) else { return }
        all![i].lessons = .init(total: l.count, done: l.count(where: \.isDone))
    }
    /// The lesson to go on with: the one that was begun, or the first that is not done.
    func next(in course: String) -> Lesson? { lessons[course].flatMap { l in l.first { !$0.isDone && $0.resumeAt > 0 } ?? l.first { !$0.isDone } } }

    func picture(_ l: Lesson) async -> UIImage? {
        guard let p = l.picture else { return nil }
        if let i = pictures.object(forKey: p as NSString) { return i }
        guard let d = try? await ask({ try await $0.picture(of: l, token: $1) }), let i = await UIImage(data: d)?.byPreparingForDisplay() else { return nil }
        pictures.setObject(i, forKey: p as NSString); return i
    }
}

/// One lesson that is open: its video, what was watched of it, and its comments.
@Observable
final class LessonDesk {
    enum Film { case none, playing(AVPlayer), youtube(YouTubeFilm), theirs(Lesson.Host, URL), cannot(LocalizedStringResource) }
    enum State { case opening, ready, stopped(SignInTrouble?) }
    let place: LessonPlace
    private(set) var state = State.opening
    private(set) var lesson: Lesson?
    private(set) var film = Film.none
    /// The video came to its end; the next lesson may follow.
    private(set) var isOver = false
    private(set) var talk: Talk?
    private(set) var trouble: SignInTrouble?
    private(set) var isMarking = false
    @ObservationIgnored let courses: CoursesModel
    @ObservationIgnored private var loader: VideoLoader?
    @ObservationIgnored private var log = WatchLog()
    @ObservationIgnored private var sending: Task<Void, Never>?
    @ObservationIgnored private var ticks: Any?
    @ObservationIgnored private var ended: Task<Void, Never>?
    @ObservationIgnored private var watch: NSKeyValueObservation?
    @ObservationIgnored private var said = Date.now
    @ObservationIgnored private var tries = 0
    @ObservationIgnored private var liking = false
    /// The page is on the screen. Without it only the small window may go on.
    @ObservationIgnored var isSeen = false
    /// Holds the player of the small window.
    @ObservationIgnored var keeper: AnyObject?

    init(_ place: LessonPlace, courses: CoursesModel) { self.place = place; self.courses = courses; if let l = courses.unsent.removeValue(forKey: place) { log = l } }
    var course: Course? { courses.course(place.course) }
    /// As the list knows it, before the lesson itself is here.
    var listed: Lesson? { courses.lessons[place.course]?.first { $0.id == place.lesson } }
    var next: Lesson? { courses.lessons[place.course].flatMap { l in l.firstIndex { $0.id == place.lesson }.flatMap { l.indices.contains($0 + 1) ? l[$0 + 1] : nil } } }

    func open() async {
        guard lesson == nil else { return }
        state = .opening
        do {
            let l = try await courses.ask { try await $0.lesson(place.lesson, of: place.course, token: $1) }
            lesson = l; state = .ready; send()
            await put(l, from: l.resumeAt)
            if course?.hasTalk == true { await loadTalk() }
        } catch is CancellationError {} catch { state = .stopped(SignInTrouble(error, google: false)) }
    }

    private func put(_ l: Lesson, from start: Double) async {
        switch l.video {
        case .none: film = .none
        case .unknown: film = .cannot("This video cannot be played in the app yet.")
        case .theirs(.youtube, let url) where YouTubeFilm.isClean:
            let f = YouTubeFilm(url, title: l.title, from: start)
            f.heard = { [weak self] t, d, r, over in self?.at(t, of: d, rate: r); if over { self?.over() } }
            film = .youtube(f)
        case .theirs(let host, let url): film = .theirs(host, url)
        case .link(let url): if url.pathExtension.lowercased() == "webm" { film = .cannot(Self.webm) } else { play(AVURLAsset(url: url), l, from: start) }
        case .own(let bytes):
            do {
                let p = try await courses.ask { try await $0.video(of: l.id, bytes: bytes, course: place.course, token: $1) }
                guard try await VideoLoader.canPlay(p.bytes(0, 16)) else { film = .cannot(Self.webm); return }
                let v = VideoLoader(p); loader = v; play(v.asset, l, from: start)
            } catch is CancellationError {} catch { film = .cannot(Self.words(error)) }
        }
    }
    private static let webm: LocalizedStringResource = "This video is a WebM film, which an iPhone cannot play. It opens on a computer."
    private static func words(_ e: any Error) -> LocalizedStringResource {
        switch e { case Pieces.Trouble.offline, APIError.offline: "No internet. Check the connection and try again."; case Pieces.Trouble.refused, APIError.refused(403, _): "This lesson is not open to you now."; default: "The video did not load. Try again." }
    }

    private func play(_ asset: AVURLAsset, _ l: Lesson, from start: Double) {
        let item = AVPlayerItem(asset: asset), title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle; title.value = l.title as NSString; title.extendedLanguageTag = "und"
        item.externalMetadata = [title]
        let p = AVPlayer(playerItem: item)
        // Back where the student stopped, unless that was the very end.
        if start > 0, l.seconds.map({ start < Double($0) - 5 }) ?? true { p.seek(to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
        ticks = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self, weak p] t in
            MainActor.assumeIsolated { if let self, let p { self.at(t.seconds, of: p.currentItem?.duration.seconds ?? 0, rate: Double(p.rate)) } }
        }
        ended = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map({ _ in () }) { self?.over() }
        }
        watch = item.observe(\.status) { [weak self] i, _ in if i.status == .failed { Task { @MainActor in self?.failed() } } }
        film = .playing(p)
    }
    /// A film that stops for good is begun again once, at the same second; the tutor may have put a new one in its place.
    private func failed() {
        guard case .playing(let p) = film else { return }
        let at = p.currentTime().seconds, isLost = loader?.trouble == .offline
        close(); tries += 1
        guard !isLost, tries < 2 else { film = .cannot(isLost ? Self.words(Pieces.Trouble.offline) : "The video did not load. Try again."); return }
        Task { await again(from: at.isFinite ? at : 0) }
    }
    func again(from at: Double? = nil) async {
        guard let l = try? await courses.ask({ try await $0.lesson(place.lesson, of: place.course, token: $1) }) else { film = .cannot(Self.words(Pieces.Trouble.offline)); return }
        lesson = l; await put(l, from: at ?? l.resumeAt)
    }

    // MARK: What was watched

    /// From our player twice a second, from YouTube's once: the same words for both.
    func at(_ t: Double, of d: Double, rate: Double) {
        guard course?.runs != true else { return }
        if rate > 0, t < d - 1 { isOver = false } // a last tick may come after the end
        log.at(t, of: d, rate: rate)
        if rate == 0 || Date.now.timeIntervalSince(said) >= 15 { log.cut(); said = .now; send() }
    }
    func over() { isOver = true; log.cut(); send() }
    private func send() {
        guard sending == nil, !log.waiting.isEmpty else { return }
        // What was watched last goes out even when the app is left right after.
        let hold = UIApplication.shared.beginBackgroundTask()
        sending = Task {
            while let s = log.waiting.first {
                guard let w = try? await courses.ask({ try await $0.watched(s, place.lesson, of: place.course, token: $1) }) else { break } // it waits, and goes with the next one
                log.sent(s); lesson?.resumeAt = w.position; if w.done { lesson?.isDone = true }
                courses.changed(place.lesson, in: place.course) { $0.resumeAt = w.position; $0.percent = w.percent.map { Int($0) }; if w.done { $0.isDone = true } }
            }
            sending = nil; if !isSeen { courses.unsent[place] = log.waiting.isEmpty ? nil : log } // told when the lesson is opened again
            UIApplication.shared.endBackgroundTask(hold)
        }
    }
    /// Something else is looked at on this page.
    func pause() { switch film { case .playing(let p): p.pause(); case .youtube(let f): f.pause(); default: break } }
    /// The page was left: the last stretch is told, and nothing plays on unseen.
    func stop() { log.cut(); send(); close() }
    private func close() {
        if case .playing(let p) = film { p.pause(); if let ticks { p.removeTimeObserver(ticks) }; p.replaceCurrentItem(with: nil); film = .none }
        if case .youtube(let f) = film { f.close(); film = .none }
        ticks = nil; ended?.cancel(); ended = nil; watch = nil; loader = nil
    }

    // MARK: Done, likes and comments

    func setDone(_ on: Bool) {
        guard !isMarking else { return }
        isMarking = true; trouble = nil
        Task {
            do { let l = try await courses.ask { try await $0.setDone(on, place.lesson, of: place.course, token: $1) }; lesson?.isDone = l.isDone; courses.changed(place.lesson, in: place.course) { $0.isDone = l.isDone } } catch { trouble = SignInTrouble(error, google: false) }
            isMarking = false
        }
    }
    func loadTalk() async { if let t = try? await courses.ask({ try await $0.talk(place.lesson, of: place.course, token: $1) }) { talk = t } }
    /// Seen at once; it goes back when the server says no.
    func like(_ on: Bool, comment: String? = nil) {
        guard !liking, let before = talk else { return }
        func put(_ l: Likes) { if let comment { if let i = talk?.comments.firstIndex(where: { $0.id == comment }) { talk?.comments[i].likes = l.likes; talk?.comments[i].isLiked = l.liked } } else { talk?.likes = l.likes; talk?.isLiked = l.liked } }
        let now = comment.flatMap { c in before.comments.first { $0.id == c }?.likes } ?? before.likes
        put(Likes(likes: max(0, now + (on ? 1 : -1)), liked: on)); liking = true; trouble = nil
        Task {
            do { put(try await courses.ask { try await $0.like(on, comment: comment, place.lesson, of: place.course, token: $1) }) } catch { put(Likes(likes: now, liked: !on)); trouble = SignInTrouble(error, google: false) }
            liking = false
        }
    }
    /// Sent once: an answer that got lost may have arrived, so the student decides whether to send again.
    func say(_ words: String) async throws {
        let c = try await courses.ask { try await $0.say(words, place.lesson, of: place.course, token: $1) }
        withAnimation(Motion.settle) { talk?.comments.insert(c, at: 0); talk?.total += 1 }
    }
    func unsay(_ id: String) {
        trouble = nil
        Task {
            do { try await courses.ask { try await $0.unsay(id, place.lesson, of: place.course, token: $1) }; withAnimation(Motion.settle) { talk?.comments.removeAll { $0.id == id }; talk?.total -= 1 } } catch { trouble = SignInTrouble(error, google: false) }
        }
    }
    func report(_ id: String, _ why: ReportReason, note: String) async throws { try await courses.ask { try await $0.report(comment: id, why, note: note, place.lesson, of: place.course, token: $1) } }
}
