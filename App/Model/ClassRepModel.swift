import SpectreloCore
import SwiftUI

/// What a class rep does. Every change is shown from the server's own answer.
extension ClassDesk {
    // MARK: The class and its people
    /// How many files wait and what was reported comes with the class itself.
    func loadRoom() async { if let r = try? await ask({ try await $0.room(room.id, token: $1) }) { put(r) } }
    private func put(_ r: ClassRoom) { withAnimation(Motion.settle) { room = r }; classes.put(r) }
    func change(to d: ClassDetails) async throws { put(try await ask { try await $0.change(class: room.id, to: d, token: $1) }) }
    func newCode() async throws { put(try await ask { try await $0.newCode(of: room.id, token: $1) }) }
    func set(rep on: Bool, _ person: String) async throws { try await ask { try await $0.set(rep: on, person: person, in: room.id, token: $1) }; await loadPeople(); await loadRoom() }
    func remove(person: String) async throws { try await ask { try await $0.remove(person: person, from: room.id, token: $1) }; change(\.people) { $0.removeAll { $0.id == person } }; await loadRoom() }

    // MARK: Notices and polls
    func save(_ d: NoticeDraft, as id: String?) async throws {
        let n: ClassNotice = try await ask { api, t in if let id { try await api.change(notice: id, to: d, in: room.id, token: t) } else { try await api.post(d, in: room.id, token: t) } }
        put(n); if id == nil { await loadNotices() } // a pinned one stands first
    }
    func remove(notice id: String) async throws { try await ask { try await $0.remove(notice: id, in: room.id, token: $1) }; change(\.notices) { $0.removeAll { $0.id == id } } }
    /// Only an addition to the list: without it the list stands as it is.
    func loadReach() async { guard room.mayPost, let r = try? await ask({ try await $0.reach(in: room.id, token: $1) }) else { return }; withAnimation(Motion.settle) { reach = Dictionary(r.map { ($0.id, $0) }) { $1 } } }
    func loadReaders(of id: String) async {
        do { let r = try await ask { try await $0.readers(of: id, in: room.id, token: $1) }; withAnimation(Motion.settle) { readers[id] = .init(value: r) } } catch { if let t = SignInTrouble(error, google: false) { readers[id, default: .init()].trouble = t } }
    }
    func nudge(_ id: String) async throws -> NoticeNudge { try await ask { try await $0.nudge(notice: id, in: room.id, token: $1) } }
    func start(poll d: PollDraft) async throws { let p = try await ask { try await $0.start(poll: d, in: room.id, token: $1) }; if polls.value == nil { await loadPolls() } else { change(\.polls) { $0.insert(p, at: 0) } } }
    func close(poll id: String) async throws { let p = try await ask { try await $0.close(poll: id, in: room.id, token: $1) }; change(\.polls) { l in if let i = l.firstIndex(where: { $0.id == p.id }) { l[i] = p } } }
    func remove(poll id: String) async throws { try await ask { try await $0.remove(poll: id, in: room.id, token: $1) }; change(\.polls) { $0.removeAll { $0.id == id } } }

    // MARK: Routine
    func loadSlots() async { await load(\.slots) { try await $0.slots(of: room.id, token: $1) } }
    func save(_ s: RoutineSlot) async throws { _ = try await ask { try await $0.save(slot: s, in: room.id, token: $1) }; await loadWeek() }
    func remove(slot id: String) async throws { try await ask { try await $0.remove(slot: id, in: room.id, token: $1) }; await loadWeek() }
    func save(_ c: RoutineChange) async throws { try await ask { try await $0.save(change: c, in: room.id, token: $1) }; await loadHours() }
    func undo(change id: String) async throws { try await ask { try await $0.undo(change: id, in: room.id, token: $1) }; await loadHours() }
    private func loadWeek() async { async let a: Void = loadSlots(), b: Void = loadHours(); _ = await (a, b) }

    // MARK: Attendance
    func loadRolls(most: Int = 30) async { await load(\.rolls) { try await $0.rollSheets(in: room.id, most: most, token: $1) } }
    func open(roll id: String) async throws -> RollSheet { try await ask { try await $0.rollSheet(id, in: room.id, token: $1) } }
    func save(_ d: RollDraft) async throws { _ = try await ask { try await $0.save(roll: d, in: room.id, token: $1) }; await loadRolls(most: max(30, rolls.value?.sheets.count ?? 0)); await loadAttendance() }
    func remove(roll id: String) async throws { try await ask { try await $0.remove(roll: id, in: room.id, token: $1) }; await loadRolls(); await loadAttendance() }
    /// Written where only this app reads it, until it is handed on.
    func rollTable() async throws -> URL {
        let data = try await ask { try await $0.rollTable(of: room.id, token: $1) }
        let url = URL.temporaryDirectory.appending(path: "spectrelo-attendance.csv"); try data.write(to: url, options: [.atomic, .completeFileProtection]); return url
    }

    // MARK: Files, reports and chapter lists
    func share(_ f: UploadForm.File, title: String, label: String, lesson: String? = nil) async throws {
        sending = 0; defer { sending = nil }
        let tell: @Sendable (Double) -> Void = { part in Task { @MainActor in if let s = self.sending { self.sending = max(s, part) } } }
        let new = try await ask { try await $0.share(f, title: title, label: label, lesson: lesson, in: room.id, token: $1, progress: tell) }
        change(\.files) { $0.insert(new, at: 0) }
    }
    func approve(file id: String) async throws { try await ask { try await $0.approve(file: id, in: room.id, token: $1) }; await loadFiles(); await loadRoom() }
    func loadReports() async { await load(\.reported) { try await $0.reports(in: room.id, token: $1) } }
    func settle(_ r: ClassReport, removes: Bool) async throws {
        try await ask { try await $0.settle(report: r.id, removes: removes, in: room.id, token: $1) }
        change(\.reported) { $0.removeAll { $0.id == r.id } }; await loadRoom()
        if removes { if files.value != nil { await loadFiles() }; if questions.value != nil { await loadQuestions() } }
    }
    func share(chaptersOf course: String) async throws { try await ask { try await $0.share(chaptersOf: course, in: room.id, token: $1) }; await loadChapters() }
    func remove(chapters id: String) async throws { try await ask { try await $0.remove(chapters: id, in: room.id, token: $1) }; change(\.chapters) { $0.removeAll { $0.id == id } } }
    func set(checked on: Bool, _ id: String) async throws { try await ask { try await $0.set(checked: on, chapters: id, in: room.id, token: $1) }; await loadChapters() }

    // MARK: A course of one's own
    func change(from old: CourseAbout, to new: CourseAbout) async throws { put(try await ask { try await $0.change(course: room.id, from: old, to: new, token: $1) }); if people.value != nil { await loadPeople() } }
    func turn(_ s: CourseSwitch, _ on: Bool) async throws { put(try await ask { try await $0.turn(s, on, course: room.id, token: $1) }) }
    func set(access on: Bool, _ person: String) async throws { try await ask { try await $0.set(access: on, person: person, in: room.id, token: $1) }; await loadPeople(); await loadRoom() }
    func set(assistant on: Bool, _ person: String) async throws { try await ask { try await $0.set(assistant: on, person: person, in: room.id, token: $1) }; await loadPeople() }
    func loadLessons() async { await load(\.lessons) { try await $0.taughtLessons(of: room.id, token: $1) } }
    func lesson(_ id: String) async throws -> TaughtLesson { try await ask { try await $0.taughtLesson(id, of: room.id, token: $1) } }
    func save(lesson d: LessonDraft, from old: LessonDraft?, as id: String?) async throws -> TaughtLesson {
        let l = try await ask { api, t in if let id, let old { try await api.change(lesson: id, from: old, to: d, of: room.id, token: t) } else { try await api.add(lesson: d, to: room.id, token: t) } }
        await loadLessons(); return l
    }
    func upload(video: URL, lesson id: String, progress: @escaping @Sendable (Double) -> Void) async throws -> TaughtLesson { let l = try await ask { try await $0.upload(video: video, toLesson: id, of: room.id, token: $1, progress: progress) }; await loadLessons(); return l }
    func publish(lesson id: String) async throws -> TaughtLesson { let l = try await ask { try await $0.publish(lesson: id, of: room.id, token: $1) }; await loadLessons(); return l }
    func archive(lesson id: String) async throws { try await ask { try await $0.archive(lesson: id, of: room.id, token: $1) }; change(\.lessons) { $0.rows.removeAll { $0.id == id } }; if files.value != nil { await loadFiles() } }
    func arrange(_ part: [String]) async throws { try await ask { try await $0.arrange(part, in: room.id, token: $1) } }
    func save(sections all: [SectionDraft]) async throws { _ = try await ask { try await $0.save(sections: all, of: room.id, token: $1) }; await loadLessons(); await loadRoom() }
    func set(picture: Data, lesson id: String) async throws -> TaughtLesson { try await ask { try await $0.set(picture: picture, lesson: id, of: room.id, token: $1) }; await loadLessons(); return try await lesson(id) }
    func save(_ d: ResourceDraft, as id: String?) async throws {
        _ = try await ask { api, t in if let id { try await api.change(resource: id, to: d, in: room.id, token: t) } else { try await api.add(link: d, in: room.id, token: t) } }
        await loadFiles()
    }

    // MARK: Live classes and exams of a course
    func loadLive() async { await load(\.live) { try await $0.taughtLive(of: room.id, token: $1) } }
    func save(live d: LiveDraft, from old: LiveDraft?, as id: String?) async throws {
        _ = try await ask { api, t in if let id, let old { try await api.change(live: id, from: old, to: d, of: room.id, token: t) } else { try await api.add(live: d, to: room.id, token: t) } }
        await loadLive()
    }
    func cancel(live id: String) async throws { _ = try await ask { try await $0.cancel(live: id, of: room.id, token: $1) }; await loadLive() }
    func set(recording lesson: String, ofLive id: String) async throws { _ = try await ask { try await $0.set(recording: lesson, ofLive: id, of: room.id, token: $1) }; await loadLive() }

    func loadExams() async { await load(\.exams) { try await $0.taughtExams(of: room.id, token: $1) } }
    func exam(_ id: String) async throws -> TaughtExam { try await ask { try await $0.taughtExam(id, of: room.id, token: $1) } }
    func start(exam title: String) async throws -> TaughtExam { let e = try await ask { try await $0.add(exam: title, to: room.id, token: $1) }; await loadExams(); return e }
    func change(exam id: String, from old: ExamDraft, to new: ExamDraft) async throws -> TaughtExam { let e = try await ask { try await $0.change(exam: id, from: old, to: new, of: room.id, token: $1) }; await loadExams(); return e }
    func change(exam id: String, _ step: ExamStep) async throws -> TaughtExam { let e = try await ask { try await $0.change(exam: id, step, of: room.id, token: $1) }; await loadExams(); return e }
    func add(questions ids: [String], toExam id: String) async throws -> TaughtExam { let e = try await ask { try await $0.add(questions: ids, toExam: id, of: room.id, token: $1) }; await loadExams(); return e }
    func publish(exam id: String) async throws -> TaughtExam { let e = try await ask { try await $0.publish(exam: id, of: room.id, token: $1) }; await loadExams(); return e }
    func withdraw(exam id: String) async throws -> TaughtExam { let e = try await ask { try await $0.withdraw(exam: id, of: room.id, token: $1) }; await loadExams(); return e }
    func delete(exam id: String) async throws { try await ask { try await $0.delete(exam: id, of: room.id, token: $1) }; change(\.exams) { $0.removeAll { $0.id == id } } }
    func results(of exam: String) async throws -> ExamResults { try await ask { try await $0.results(ofExam: exam, of: room.id, token: $1) } }
    func sitting(_ paper: String, of exam: String) async throws -> TaughtSitting { try await ask { try await $0.sitting(paper, ofExam: exam, of: room.id, token: $1) } }
    func mark(_ paper: String, from old: MarkDraft, to new: MarkDraft, of exam: String) async throws -> TaughtSitting {
        let s = try await ask { try await $0.mark(paper, from: old, to: new, ofExam: exam, of: room.id, token: $1) }
        marking[paper] = nil; await loadExams(); await loadRoom(); return s
    }
}
