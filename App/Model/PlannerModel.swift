import SpectreloCore
import SwiftUI

/// The student's plan: tasks, exams, plans made for them. A guest and the pictures get a made-up server that lives on the phone.
@Observable
final class PlannerModel {
    typealias Door = @Sendable () async throws -> (API, String)
    static let shared = PlannerModel()
    /// Weeks that were opened, by their first day.
    private(set) var weeks: [String: PlanWeek] = [:]
    /// Exams and deadlines from today on.
    private(set) var ahead: [PlanExam]?
    private(set) var courses: [PlanCourse]?
    var trouble: SignInTrouble?
    /// nil: not looked yet.
    private(set) var steps: [PlanStep]?
    private(set) var stepTrouble: SignInTrouble?
    /// The subjects and practice the last look for a next step found; the start guide ticks by them.
    private(set) var found: (courses: [PlanCourse], hasPractised: Bool)?
    /// Where a step goes that is not a page of the planner: practice, review, doubts. Set where the app is put together; nil shows the step without a button.
    @ObservationIgnored var goes: ((PlanStep.Kind) -> (() -> Void)?)?
    private(set) var isMadeUp = true
    /// What is shown was kept on the phone; the internet is away.
    private(set) var isOld = false
    /// What was just taken away and can come back.
    private(set) var undo: Undo?
    private(set) var zone = TimeZone.current
    /// What was being written when the sheet was closed: it is there again next time.
    var taskDraft: PlanTask?
    var examDraft: PlanExam?
    /// School, college, admission: it decides which kinds of exam stand first.
    var studyType: StudyType? { studies?.type }
    var studies: Enrollment? { LearningModel.shared.studies }
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private(set) var round = 0
    @ObservationIgnored private var forgetting: Task<Void, Never>?
    @ObservationIgnored private var folder: URL?
    private let study = StudyModel.shared

    struct Undo: Identifiable {
        let id: UUID, words: LocalizedStringResource, back: () async throws -> Void
        init(words: LocalizedStringResource, back: @escaping () async throws -> Void) { id = UUID(); self.words = words; self.back = back }
    }

    /// `isNew`: another person signed in, so nothing of the one before may stay.
    func enter(zone: TimeZone, isNew: Bool, _ door: @escaping Door) {
        let f = URL.applicationSupportDirectory.appending(path: "planner")
        clear(); if isNew { try? FileManager.default.removeItem(at: f); UserDefaults.standard.removeObject(forKey: "thoughts") }
        folder = f; self.zone = zone; self.door = door; isMadeUp = false; thoughts = UserDefaults.standard.string(forKey: "thoughts") ?? ""
    }
    func enterMadeUp(language: AppLanguage, zone: TimeZone) {
        let student = UserDefaults.standard.string(forKey: "student"), api = MadeUpPlanner(language: language.rawValue, zone: zone, isEmpty: student != nil).api(language: language.rawValue)
        clear(); if student == nil, !ProcessInfo.processInfo.arguments.contains("-demo") { try? FileManager.default.removeItem(at: URL.applicationSupportDirectory.appending(path: "planner")); UserDefaults.standard.removeObject(forKey: "thoughts") }
        self.zone = zone; door = { (api, "made-up") }
    }
    func clear() {
        round += 1; weeks = [:]; months = [:]; allCourses = []; ahead = nil; courses = nil; trouble = nil; isOld = false; undo = nil; said = nil; cards = nil; found = nil; saved = [:]; hsc = nil; ready = nil; readyPages = [:]; inputs = PlanInputs(); goal = GoalWish(); hscInputs = nil; syllabus = nil; arrived = nil; studied = nil; thoughtsSent = ""; steps = nil; stepTrouble = nil; taskDraft = nil; examDraft = nil; forgetting?.cancel(); folder = nil; isMadeUp = true; thoughts = ""
        door = { throw CancellationError() }
    }

    var today: String { DayClock(zone).date(.now) }
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { let (api, token) = try await door(); return try await work(api, token) }

    // MARK: Asking, with a copy on the phone

    func kept<T>(_ a: PlanAsk<T>) -> T? { folder.flatMap { try? Data(contentsOf: $0.appending(path: a.name)) }.flatMap { try? a.read($0) } }
    func get<T>(_ a: PlanAsk<T>) async throws -> T {
        let me = round, d = try await ask { try await $0.plan(a, token: $1) }, v = try a.read(d)
        guard me == round else { throw CancellationError() }
        isOld = false
        if let folder { try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try? d.write(to: folder.appending(path: a.name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        return v
    }
    /// The internet is away and there is something kept: a quiet line, not an error in its place.
    func failed(_ error: any Error, hasSomething: Bool) -> SignInTrouble? {
        if hasSomething, error as? APIError == .offline { isOld = true; return nil }
        return SignInTrouble(error, google: false)
    }

    // MARK: From the class groups

    /// Hours and deadlines of the student's classes for these days. Nil: none came and none are kept.
    private func shared(from: String, to: String) async -> [SharedItem]? {
        guard let spaces = ((try? await get(API.planSpaces)) ?? kept(API.planSpaces))?.rows else { return nil }
        var all: [SharedItem] = []
        for s in spaces where s.isOpen { let a = s.hours(from: from, to: to); if let h = (try? await get(a)) ?? kept(a) { all += s.items(h) } }
        if let d = ((try? await get(API.planDues)) ?? kept(API.planDues))?.rows { all += SharedItem.Due.items(d, spaces: spaces, clock: DayClock(zone)) }
        return all.filter { $0.date >= from && $0.date <= to }
    }

    // MARK: The week

    func isDone(_ id: String, _ known: Bool) -> Bool { study.waiting.ticks[id] ?? known }
    /// Ticks that wait on the phone count at once, here as on Today.
    func shown(_ t: PlanTask) -> PlanTask { var t = t; if let done = study.waiting.ticks[t.id] { t.isDone = done }; return t }
    func week(_ first: String) -> PlanWeek? { weeks[first].map { w in var w = w; w.tasks = w.tasks.map(shown); return w } }

    func load(week first: String) async {
        let me = round, last = PlanDate.adding(6, to: first), t = API.planTasks(from: first, to: last), e = API.planExams(from: first, to: last), c = API.planClasses(from: first, to: last)
        if weeks[first] == nil, let k = kept(t) { weeks[first] = PlanWeek(tasks: k.rows, exams: kept(e)?.rows ?? [], classes: kept(c)?.all ?? []) }
        do {
            async let tasks = get(t), exams = get(e)
            async let classes = try? get(c)
            let (a, b, l) = try await (tasks.rows, exams.rows, classes?.all)
            guard me == round else { return }
            withAnimation(Motion.settle) { weeks[first] = PlanWeek(tasks: a, exams: b, classes: l ?? weeks[first]?.classes ?? [], shared: weeks[first]?.shared ?? []) }
            trouble = nil
            if let more = await shared(from: first, to: last), me == round, weeks[first]?.shared != more { withAnimation(Motion.settle) { weeks[first]?.shared = more } }
        } catch { if me == round { trouble = failed(error, hasSomething: weeks[first] != nil) } }
    }
    /// A month with the days of its whole weeks; what was studied on which day stands beside the plan.
    private(set) var months: [String: (plan: PlanWeek, studied: [StudiedDay])] = [:]
    private(set) var allCourses: [PlanCourse] = []
    func month(_ m: String) -> (plan: PlanWeek, studied: [StudiedDay])? { months[m].map { var w = $0; w.plan.tasks = w.plan.tasks.map(shown); return w } }
    func load(month m: String, days: [String]) async {
        guard let first = days.first, let last = days.last else { return }
        let me = round, t = API.planTasks(from: first, to: last), e = API.planExams(from: first, to: last), c = API.planClasses(from: first, to: last), s = API.studiedDays(from: first, to: last), a = API.allPlanCourses
        if allCourses.isEmpty, let k = kept(a)?.rows { allCourses = k }
        if months[m] == nil, let k = kept(t), let d = kept(s) { months[m] = (PlanWeek(tasks: k.rows, exams: kept(e)?.rows ?? [], classes: kept(c)?.all ?? []), d.rows) }
        do {
            async let tasks = get(t), exams = get(e), studied = get(s)
            async let classes = try? get(c), courses = try? get(a)
            let (x, y, z, l, k) = try await (tasks.rows, exams.rows, studied.rows, classes?.all, courses?.rows)
            guard me == round else { return }
            if let k { allCourses = k }
            withAnimation(Motion.settle) { months[m] = (PlanWeek(tasks: x, exams: y, classes: l ?? months[m]?.plan.classes ?? [], shared: months[m]?.plan.shared ?? []), z) }
            trouble = nil
            if let more = await shared(from: first, to: last), me == round, months[m]?.plan.shared != more { withAnimation(Motion.settle) { months[m]?.plan.shared = more } }
        } catch { if me == round { trouble = failed(error, hasSomething: months[m] != nil) } }
    }
    func loadAhead() async {
        let me = round, a = API.planExams(from: today)
        if ahead == nil { ahead = kept(a)?.rows }
        if let e = try? await get(a), me == round { ahead = e.rows.sorted { ($0.date, $0.time ?? "99") < ($1.date, $1.time ?? "99") } }
    }
    func loadCourses() async {
        let me = round
        if courses == nil { courses = kept(API.planCourses)?.rows }
        if let c = try? await get(API.planCourses), me == round { courses = c.rows }
    }

    func topics(of course: String?) async -> [PlanTask.Topic] {
        guard let course else { return [] }
        let a = API.planTopics(of: course); return ((try? await get(a)) ?? kept(a))?.topics ?? []
    }
    func loadStudyType() async {
        if studies == nil { await LearningModel.shared.loadStudies() }
    }

    // MARK: The next step

    func loadSteps() async {
        let me = round, day = today
        do {
            async let courses = get(API.planCourses), sessions = get(API.stepSessions), doubts = get(API.stepDoubts)
            async let late = try? get(API.stepLate(before: day)), deadline = try? get(API.stepDeadline), review = try? get(API.stepReview), results = try? get(API.stepResults)
            var f = PlanFacts(); f.courses = try await courses.rows; f.sessions = try await sessions.rows; f.doubts = try await doubts.rows
            f.late = (await late?.rows ?? []).map(shown); f.deadline = await deadline?.next; f.review = await review; f.results = await results
            guard me == round else { return }
            found = (f.courses, f.hasPractised)
            withAnimation(Motion.settle) { steps = PlanStep.list(f, now: .now, today: day); stepTrouble = nil }
        } catch { if me == round, steps == nil { stepTrouble = SignInTrouble(error, google: false) } }
    }

    // MARK: Plans

    /// Plans made for an exam, for some weeks or for the HSC; and each one that was opened.
    private(set) var cards: [PlanCard]?
    private(set) var saved: [String: PlanSaved] = [:]
    private(set) var hsc: [HscSubject]?
    private(set) var ready: ReadyPlans?
    private(set) var readyPages: [String: ReadyPlanPage] = [:]
    /// A new plan while it is being made: it survives going back and closing the page.
    var inputs = PlanInputs()
    /// What the student told AI about a plan, kept while going back and forth.
    var goal = GoalWish()
    var hscInputs: HscInputs?
    private(set) var syllabus: PlanSyllabus?
    /// Counts what changed, so a page that shows a plan asks again.
    private(set) var changes = 0
    @ObservationIgnored private var arrived: (day: String, at: Date)?

    private var labels: [String: String] { ["read": word("Read"), "practice": word("Practise"), "review": word("Review"), "mock": word("Mock test")] }
    /// The student's language, for a word the server keeps in a title.
    private func word(_ r: LocalizedStringResource) -> String { var r = r; r.locale = study.language.locale; return String(localized: r) }
    var hscPlan: PlanCard? { cards?.filter(\.isHsc).max { $0.examDate < $1.examDate } }

    private func load<T>(_ a: PlanAsk<T>, has: Bool, _ show: (T) -> Void) async {
        let me = round; if !has, let k = kept(a) { show(k) }
        do { let v = try await get(a); if me == round { withAnimation(Motion.settle) { show(v) }; trouble = nil } } catch { if me == round { trouble = failed(error, hasSomething: has || kept(a) != nil) } }
    }
    func loadCards() async { await load(API.planCards, has: cards != nil) { cards = $0.rows } }
    func loadSaved(_ id: String) async { await load(API.planSaved(id), has: saved[id] != nil) { saved[id] = $0 } }
    func loadHsc() async { await load(API.hscChapters, has: hsc != nil) { hsc = $0.subjects } }
    /// Only looked at, from a batch: opening the planner is what moves missed days.
    func loadReadyCards() async { await load(API.readyPlans, has: ready != nil) { ready = $0 } }
    func loadReady(_ id: String) async { await load(API.readyPlan(id), has: readyPages[id] != nil) { readyPages[id] = $0 } }
    func held(_ key: String) async -> HscHolds { let a = API.hscHeld(key); return (try? await get(a)) ?? kept(a) ?? HscHolds() }
    /// The website moves missed days when the planner is opened. Asked again after five minutes or on a new day; ticks go first.
    func arrive(ticks: () async -> Void) async {
        let me = round, day = today
        if let a = arrived, a.day == day, a.at.timeIntervalSinceNow > -300 { await load(API.readyPlans, has: ready != nil) { ready = $0 }; return }
        if ready == nil { ready = kept(API.readyPlans) }
        await ticks(); guard me == round else { return }
        do { let r = try await ask { try await $0.arrive(token: $1) }; if me == round { arrived = (day, .now); withAnimation(Motion.settle) { ready = r } } }
        catch { if me == round { trouble = failed(error, hasSomething: ready != nil) } }
    }
    private func show(_ p: PlanSaved) { withAnimation(Motion.settle) { saved[p.id] = p; changes += 1 } }

    /// The topics of the chosen exam or subjects, all in, and the hours of the student's own week.
    func loadSyllabus() async {
        let me = round, i = inputs; syllabus = nil; trouble = nil
        do {
            let s = try await get(API.planSyllabus(exam: i.exam, courses: i.courses)); guard me == round else { return }
            syllabus = s; let known = Dictionary(inputs.topics.map { ($0.id, $0) }) { $1 }
            // What was chosen before stays chosen, in its order; new topics come after.
            inputs.topics = inputs.topics.filter { t in s.topics.contains { $0.id == t.id } } + s.topics.filter { known[$0.id] == nil }.map { PlanInputs.Topic(id: $0.id) }
            if inputs.hours.isEmpty { inputs.hours = s.hours }
        } catch { if me == round { trouble = SignInTrouble(error, google: false) } }
    }
    func preview() async throws -> PlanPreview { try await ask { [inputs] in try await $0.preview(inputs, token: $1) } }
    func savePlan(refined: PlanDraft? = nil) async throws -> PlanSaved {
        let me = round, p = try await ask { [inputs, labels] api, key in
            if let refined { return try await api.save(inputs, refined: refined, labels: labels, token: key) }
            return try await api.save(inputs, labels: labels, token: key)
        }; guard me == round else { throw CancellationError() }; show(p); inputs = PlanInputs(); Task { await loadCards() }; return p }
    /// The hours of the student's usual week, for a wish that has none yet.
    func loadGoalHours() async { guard goal.hours.isEmpty else { return }; let me = round; if let w = try? await ask({ try await $0.studyWeek(token: $1) }), me == round, goal.hours.isEmpty { goal.hours = w.hours } }
    func keep(week: [Int: Double]) async throws { try await ask { try await $0.keep(week: week, token: $1) } }
    func goalDays(_ w: GoalWish) async throws -> GoalDays { try await ask { try await $0.goalDays(w, token: $1) } }
    func saveGoal(_ w: GoalWish, _ d: GoalDays) async throws -> PlanSaved {
        let me = round, p = try await ask { [labels] in try await $0.saveGoal(w, d, labels: labels, token: $1) }
        guard me == round else { throw CancellationError() }
        show(p); goal = GoalWish(); Task { await loadCards() }
        return p
    }
    func adjusted(_ id: String, note: String) async throws -> GoalDays { try await ask { try await $0.adjust(plan: id, note: note, token: $1) } }
    func saveAdjusted(_ id: String, note: String, _ d: GoalDays) async throws { let me = round, p = try await ask { [labels] in try await $0.saveAdjusted(plan: id, note: note, d, labels: labels, token: $1) }; if me == round { show(p) } }
    func refined() async throws -> RefinedPlan { try await ask { [inputs] in try await $0.refine(inputs, token: $1) } }
    func refined(_ id: String) async throws -> RefinedPlan { try await ask { try await $0.refine(plan: id, token: $1) } }
    func rename(_ id: String, to name: String) async throws { let p = try await ask { try await $0.rename(plan: id, to: name, token: $1) }; show(p); await loadCards() }
    func replanPreview(_ id: String) async throws -> PlanPreview { try await ask { try await $0.replanPreview(id, token: $1) } }
    func replan(_ id: String, refined: PlanDraft? = nil) async throws {
        let me = round, p = try await ask { [labels] api, key in
            if let refined { return try await api.replan(id, refined: refined, labels: labels, token: key) }
            return try await api.replan(id, labels: labels, token: key)
        }
        if me == round { show(p) }
    }
    func catchUp(_ id: String) async throws { let me = round, p = try await ask { try await $0.catchUp(id, token: $1) }; if me == round { show(p) } }
    func saveHsc(_ i: HscInputs, plan id: String?) async throws {
        let me = round
        do { let p = try await ask { [labels] in try await $0.hsc(i, plan: id, read: labels["read"]!, token: $1) }; if me == round { show(p); hscInputs = nil; await loadCards() } }
        catch let e as APIError where e.problem?.code == "plan_exists" { await loadCards(); throw e } // the one that runs is shown instead
    }
    func shareAgain(_ id: String) async throws { let me = round, p = try await ask { [labels] in try await $0.shareAgain(id, read: labels["read"]!, token: $1) }; if me == round { show(p) } }
    /// To the trash with its unfinished sessions; both come back together.
    func delete(plan id: String) async throws {
        let me = round; try await ask { try await $0.plan("DELETE", "exam-plans/\(id)", token: $1) }; guard me == round else { return }
        withAnimation(Motion.settle) { cards?.removeAll { $0.id == id }; saved[id] = nil; ready?.mine.removeAll { $0.plan == id }; changes += 1 }
        offer("Plan deleted") { [self] in try await ask { try await $0.plan("POST", "exam-plans/\(id)/restore", token: $1) }; changes += 1; await loadCards(); arrived = nil }
    }
    func press(_ p: ReadyPress, on id: String) async throws { let me = round, page = try await ask { try await $0.press(p, on: id, token: $1) }; if me == round { withAnimation(Motion.settle) { readyPages[id] = page; if let i = ready?.mine.firstIndex(where: { $0.id == id }) { ready?.mine[i] = page.card }; changes += 1 } } }
    func start(_ o: ReadyPlan.Offer) async throws { let me = round, r = try await ask { try await $0.start(offer: o.id, token: $1) }; if me == round { withAnimation(Motion.settle) { ready?.offered.removeAll { $0.id == o.id }; if ready?.mine.contains(where: { $0.id == r.id }) == false { ready?.mine.append(r) }; changes += 1 } } }

    // MARK: After studying

    /// Thoughts put aside while studying. On the phone until the account has them.
    var thoughts = UserDefaults.standard.string(forKey: "thoughts") ?? "" { didSet { if !isMadeUp { UserDefaults.standard.set(thoughts, forKey: "thoughts") } } }
    /// What the account has of them.
    private(set) var thoughtsSent = ""
    /// The study session they belong to, and its subject.
    private(set) var studied: (id: String, course: String?)?
    /// The server has no place for this choice, so it stays on this phone.
    var offersQuiz = UserDefaults.standard.object(forKey: "offers-quiz") as? Bool ?? true { didSet { UserDefaults.standard.set(offersQuiz, forKey: "offers-quiz") } }

    func studied(_ f: Studied.Focus) { if studied?.id != f.id { studied = (f.id, f.course); thoughtsSent = "" } }
    /// Only after the account has the session itself.
    func sendThoughts() async {
        guard let s = studied, !isMadeUp, !study.waiting.focus.contains(where: { $0.id == s.id }), thoughts != thoughtsSent else { return }
        let me = round, t = thoughts; if (try? await ask({ try await $0.thoughts(t, of: s.id, token: $1) })) != nil, me == round { thoughtsSent = t }
    }
    func noteThoughts() async throws {
        let me = round, t = thoughts, title = word("Study thoughts, \(Date.now.formatted(.dateTime.day().month(.wide).year().locale(study.language.locale)))")
        try await ask { [studied] in try await $0.note(title, body: t, course: studied?.course, token: $1) }; if me == round { thoughts = ""; thoughtsSent = "" }
    }
    func quizCount() async -> Int { guard offersQuiz, let c = try? await ask({ [studied] in try await $0.recallReady(course: studied?.course, token: $1) }) else { return 0 }; return c }
    func startQuiz() async throws { let me = round, id = try await ask { [studied] in try await $0.startRecall(course: studied?.course, token: $1) }; if me == round { goes?(.unfinished(session: id, done: 0, of: Recall.least, course: nil))?() } }

    // MARK: Changing it

    func session(_ t: PlanTask) -> Session { var other: LocalizedStringResource = "Other tasks"; other.locale = study.language.locale; return t.session(other: String(localized: other)) }
    /// The row turns at once and stays so: the account hears of it when it can.
    func tick(_ id: String, _ done: Bool) {
        for k in weeks.keys { if let i = weeks[k]!.tasks.firstIndex(where: { $0.id == id }) { weeks[k]!.tasks[i].isDone = done } }
        for k in months.keys { if let i = months[k]!.plan.tasks.firstIndex(where: { $0.id == id }) { months[k]!.plan.tasks[i].isDone = done } }
        for k in saved.keys { if let i = saved[k]!.tasks.firstIndex(where: { $0.id == id }) { saved[k]!.tasks[i].isDone = done } }
        for k in readyPages.keys { for d in readyPages[k]!.list.indices { if let i = readyPages[k]!.list[d].items.firstIndex(where: { $0.id == id }) { readyPages[k]!.list[d].items[i].isDone = done } } }
        study.tick(id, done)
    }
    private func put(_ t: PlanTask) {
        withAnimation(Motion.settle) { for k in weeks.keys { if t.due == nil || PlanDate.days(from: k, to: t.due!) / 7 == 0 && t.due! >= k { weeks[k]!.put(t) } else { weeks[k]!.tasks.removeAll { $0.id == t.id } } }
            // A month is asked for with the days of its whole weeks: what lies outside is never looked at.
            for k in months.keys { months[k]!.plan.put(t) }
        }
    }
    private func put(_ e: PlanExam) {
        withAnimation(Motion.settle) {
            for k in weeks.keys { weeks[k]!.exams.removeAll { $0.id == e.id }; if e.date >= k, e.date <= PlanDate.adding(6, to: k) { weeks[k]!.put(e) } }
            for k in months.keys { months[k]!.plan.put(e) }
            ahead?.removeAll { $0.id == e.id }; if e.date >= today { ahead = ((ahead ?? []) + [e]).sorted { ($0.date, $0.time ?? "99") < ($1.date, $1.time ?? "99") } }
        }
    }
    private func drop(task id: String) { withAnimation(Motion.settle) { for k in weeks.keys { weeks[k]!.tasks.removeAll { $0.id == id } }; for k in months.keys { months[k]!.plan.tasks.removeAll { $0.id == id } } } }
    private func drop(exam id: String) { withAnimation(Motion.settle) { for k in weeks.keys { weeks[k]!.exams.removeAll { $0.id == id } }; for k in months.keys { months[k]!.plan.exams.removeAll { $0.id == id } }; ahead?.removeAll { $0.id == id } } }
    /// Says what happened and how to take it back. With VoiceOver on it stays for two minutes: for ever, it could undo something newer.
    func offer(_ words: LocalizedStringResource, _ back: @escaping () async throws -> Void) {
        let u = Undo(words: words, back: back); withAnimation(Motion.quick) { undo = u }
        var said = words; said.locale = study.language.locale; AccessibilityNotification.Announcement(String(localized: said)).post()
        forgetting?.cancel()
        let time = UIAccessibility.isVoiceOverRunning ? 120.0 : 8
        forgetting = Task { try? await Task.sleep(for: .seconds(time)); if !Task.isCancelled, undo?.id == u.id { withAnimation(Motion.quick) { undo = nil } } }
    }
    /// Something to know, with nothing to take back.
    private(set) var said: LocalizedStringResource?
    func say(_ words: LocalizedStringResource) { withAnimation(Motion.quick) { said = words }; Task { try? await Task.sleep(for: .seconds(6)); withAnimation(Motion.quick) { said = nil } } }
    func takeBack() async { guard let u = undo else { return }; withAnimation(Motion.quick) { undo = nil }; do { try await u.back(); changes += 1 } catch { trouble = SignInTrouble(error, google: false) } }

    func save(_ t: PlanTask, isNew: Bool) async throws { let me = round, s = try await ask { isNew ? try await $0.add(t, token: $1) : try await $0.change(t, token: $1) }; if me == round { put(s) } }
    func move(_ t: PlanTask, to day: String?) async {
        let me = round; var moved = t; moved.due = day; put(moved); trouble = nil
        do { let s = try await ask { try await $0.move(task: t.id, to: day, token: $1) }; if me == round { put(s); changes += 1; offer("Moved") { [self] in let b = try await ask { try await $0.move(task: t.id, to: t.due, time: t.time, token: $1) }; put(b) } } } catch { if me == round { put(t); trouble = SignInTrouble(error, google: false) } }
    }
    /// Out of the plan, but kept: it can come back.
    func putAway(_ t: PlanTask) async {
        let me = round; drop(task: t.id); trouble = nil
        do { try await ask { try await $0.plan("POST", "tasks/\(t.id)/archive", token: $1) }; if me == round { changes += 1; offer("Task put away") { [self] in try await ask { try await $0.plan("POST", "tasks/\(t.id)/unarchive", token: $1) }; put(t) } } } catch { if me == round { put(t); trouble = SignInTrouble(error, google: false) } }
    }
    func putAway(_ e: PlanExam) async {
        let me = round; drop(exam: e.id); trouble = nil
        do { try await ask { try await $0.plan("POST", "assessments/\(e.id)/archive", token: $1) }; if me == round { offer("Exam put away") { [self] in try await ask { try await $0.plan("POST", "assessments/\(e.id)/unarchive", token: $1) }; put(e) } } } catch { if me == round { put(e); trouble = SignInTrouble(error, google: false) } }
    }
    func delete(_ t: PlanTask) async {
        let me = round; drop(task: t.id); trouble = nil
        do { try await ask { try await $0.plan("DELETE", "tasks/\(t.id)", token: $1) }; if me == round { changes += 1; offer("Task deleted") { [self] in try await ask { try await $0.plan("POST", "tasks/\(t.id)/restore", token: $1) }; put(t) } } } catch { if me == round { put(t); trouble = SignInTrouble(error, google: false) } }
    }
    /// The server cannot tell a repeat of a new exam: after a lost answer the list is looked at before it is sent again.
    func save(_ e: PlanExam, rungs: [Int], isAgain: Bool) async throws -> Bool {
        let me = round
        if e.id.isEmpty, isAgain, let known = try await ask({ try API.planExams(from: e.date, to: e.date).read(await $0.plan(API.planExams(from: e.date, to: e.date), token: $1)) }).rows.first(where: { $0.name == e.name.trimmingCharacters(in: .whitespacesAndNewlines) && $0.type == e.type && $0.time == e.time }) { if me == round { put(known) }; return await remind(known, rungs) }
        let s = try await ask { e.id.isEmpty ? try await $0.add(e, token: $1) : try await $0.change(e, token: $1) }
        if me == round { put(s) }
        return await remind(s, rungs)
    }
    private func remind(_ e: PlanExam, _ rungs: [Int]) async -> Bool {
        var all = true
        for r in rungs { do { try await ask { try await $0.remind(of: e, minutes: r, token: $1) } } catch { all = false } }
        return all
    }
    func delete(_ e: PlanExam) async {
        let me = round; drop(exam: e.id); trouble = nil
        do { try await ask { try await $0.plan("DELETE", "assessments/\(e.id)", token: $1) }; if me == round { offer("Exam deleted") { [self] in try await ask { try await $0.plan("POST", "assessments/\(e.id)/restore", token: $1) }; put(e) } } } catch { if me == round { put(e); trouble = SignInTrouble(error, google: false) } }
    }
}
extension AppModel { var planner: PlannerModel { .shared } }
