import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

extension Covered {
    var name: LocalizedStringResource { switch self { case .notStarted: "Not started"; case .inClass: "Covered in class"; case .alone: "Studied by myself"; case .revised: "Revised" } }
    var symbol: String { switch self { case .notStarted: "circle.dashed"; case .inClass: "graduationcap"; case .alone: "book"; case .revised: "arrow.counterclockwise" } }
}

/// What was taken out of a list just now.
struct TakenOut: Equatable { let id: String, name: String }
struct TakenOutRow: View {
    let thing: TakenOut, back: () -> Void
    var body: some View {
        HStack(spacing: Space.m) {
            Text("“\(Text(verbatim: thing.name))” is in the trash").type(.detail).foregroundStyle(Color.ink).lineLimit(2); Spacer(minLength: 0)
            Button(action: back) { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("taken-undo")
        }
        .card(Space.m)
    }
}

/// The lectures of an own subject: when, by whom, the slides, and how far one is.
struct LecturesPage: View {
    private struct Writes: Identifiable { let id = UUID(); let draft: LectureDraft }
    let course: String, name: String
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @State private var all = Loaded<[Lecture]>()
    @State private var writes: Writes?
    @State private var gone: TakenOut?
    @State private var reads: Book?
    @State private var picks = false
    @State private var wants: Lecture?
    @State private var turn = 0
    @State private var say = Say()
    var body: some View {
        let files = model.files
        SmallPage(title: "Lectures", line: Text(verbatim: name)) {
            if let gone { TakenOutRow(thing: gone) { act { try await $0.restore(gone.id, in: .lectures, token: $1) } then: { self.gone = nil } } }
            if let s = files.sending { SendingRow(sending: s) }
            if let l = all.value {
                if l.isEmpty { EmptyCard(symbol: "person.wave.2", words: "No lectures yet. Add each lecture with its day and teacher, put its slides beside it, and mark how far you are.") }
                ForEach(l) { row($0) }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            Button { writes = .init(draft: LectureDraft(course: course, date: studyDay(.now, in: model.zone))) } label: { Label("Add a lecture", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("lecture-add")
            AwayList(turn: "lectures \(turn)", list: { [course] in try await LearningModel.shared.ask { try await $0.away(in: .lectures, course: course, token: $1) } }, bring: { id in try await LearningModel.shared.ask { try await $0.put(id, in: .lectures, away: false, token: $1) } }) { await load() }
        }
        .task { LearningModel.shared.follow(model); if files.all == nil { await files.load() }; await load() }.refreshable { await load() }.says(say)
        .onChange(of: files.arrived) { _, new in if new != nil { Task { await load() } } }
        .reader($reads, in: space)
        .sheet(item: $writes) { w in LectureSheet(draft: w.draft) { await load() } }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.pdf, .epub]) { r in
            guard case .success(let u) = r, let l = wants else { return }
            let c = FilesModel.copy(u); if let form = c.form { files.add(form, title: c.title, place: .init(course: course, chapter: l.chapterID, lecture: l.id)) } else if let t = c.trouble { say(t) }
        }
    }
    private func load() async { do { all.take(try await LearningModel.shared.ask { [course] in try await $0.lectures(of: course, token: $1) }) } catch { all.fail(error) } }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: @escaping () -> Void = {}) {
        Task { do { try await LearningModel.shared.ask(work); withAnimation(Motion.settle) { then() }; await load(); turn += 1 } catch { say(error) } }
    }
    private func row(_ l: Lecture) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: l.title).type(.headline).foregroundStyle(Color.ink)
                    if let d = l.date { Text(plan: d, .dateTime.day().month(.wide).year()).type(.detail).foregroundStyle(Color.muted) }
                    let who = [l.teacher, l.chapter?.name].compactMap { $0 }.joined(separator: " · ")
                    if !who.isEmpty { Text(verbatim: who).type(.detail).foregroundStyle(Color.muted) }
                }
                Spacer(minLength: 0)
                Menu {
                    Button { writes = .init(draft: LectureDraft(l, course: course)) } label: { Label("Edit", systemImage: "pencil") }
                    Button { wants = l; picks = true } label: { Label("Add slides or a handout", systemImage: "doc.badge.plus") }.disabled(model.files.sending != nil)
                    Button { act { try await $0.put(l.id, in: .lectures, away: true, token: $1) } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                    Button(role: .destructive) { act { try await $0.delete(l.id, in: .lectures, token: $1) } then: { gone = .init(id: l.id, name: l.title) } } label: { Label("Move to the trash", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for \(Text(verbatim: l.title))")).accessibilityIdentifier("lecture-more-\(l.id)")
            }
            ForEach(l.files) { f in
                let own = model.files.all?.first { $0.id == f.id }
                Button { if let own { reads = Book(own) } } label: {
                    HStack(spacing: Space.m) { Image(systemName: "doc.text").foregroundStyle(Color.brand).accessibilityHidden(true); Text(verbatim: f.title).type(.body).foregroundStyle(Color.ink).lineLimit(2); Spacer(minLength: 0); state(f).type(.detail, digits: true).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading).frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).disabled(own?.opens != true).accessibilityIdentifier("lecture-file-\(f.id)")
            }
            if l.files.isEmpty { Button { wants = l; picks = true } label: { Label("Add slides or a handout", systemImage: "doc.badge.plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(model.files.sending != nil).accessibilityIdentifier("lecture-attach-\(l.id)") }
            FlowRow(spacing: Space.m) {
                if l.notes > 0 { Text("Notes: \(l.notes)").frame(minHeight: l.questions > 0 ? Size.tap : nil) }
                if l.doubts > 0 { Text("Doubts: \(l.doubts)").frame(minHeight: l.questions > 0 ? Size.tap : nil) }
                if l.questions > 0, let c = l.chapterID { NavigationLink { PracticePlaceView(place: .start(PracticeSetup(course: course, topics: [c]))) } label: { Text("Practise \(l.questions) questions").foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.buttonStyle(.plain) }
            }
            .type(.detail, digits: true).foregroundStyle(Color.muted)
            CoveredMenu(name: l.title, now: l.covered, day: l.coveredOn) { c in act { try await $0.cover(lecture: l.id, c, token: $1) } }.accessibilityIdentifier("lecture-covered-\(l.id)")
        }
        .card()
    }
    private func state(_ f: Lecture.File) -> Text { f.isRead ? Text("Read to the end") : f.progress > 0 ? Text(f.progress, format: .percent.precision(.fractionLength(0))) : Text("Not opened yet") }
}

/// How far one is, with the day it was said.
struct CoveredMenu: View {
    let name: String, now: Covered?, day: String?, set: (Covered?) -> Void
    var body: some View {
        let marked = now != nil && now != .notStarted
        Menu {
            Picker(selection: Binding { now } set: { set($0) }) { ForEach(Covered.allCases, id: \.self) { c in Label { Text(c.name) } icon: { Image(systemName: c.symbol) }.tag(Covered?.some(c)) } } label: { Text("How far are you?") }
            if now != nil { Button { set(nil) } label: { Label("Take the mark away", systemImage: "xmark") } }
        } label: {
            HStack(spacing: Space.s) {
                Image(systemName: now?.symbol ?? "circle.dashed").accessibilityHidden(true); Text(now?.name ?? "How far are you?")
                if marked, let day { Text(plan: day, .dateTime.day().month(.abbreviated)) }
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).accessibilityHidden(true)
            }
            .type(.headline).foregroundStyle(marked ? Color.right : .brand).frame(minHeight: Size.tap).contentShape(.rect)
        }
        .accessibilityLabel(Text(verbatim: name)).accessibilityValue(Text(now?.name ?? "How far are you?"))
    }
}

private struct LectureSheet: View {
    let saved: () async -> Void
    @State private var draft: LectureDraft
    @State private var first: LectureDraft
    @State private var chapters: [SubjectChapter] = []
    init(draft: LectureDraft, saved: @escaping () async -> Void) { self.saved = saved; _draft = State(initialValue: draft); _first = State(initialValue: draft) }
    var body: some View {
        PlanSheet(title: draft.id == nil ? "Add a lecture" : "Edit the lecture", save: "Save", canSave: draft.isReady, isChanged: draft != first) { [draft] in try await LearningModel.shared.ask { try await $0.save(lecture: draft, token: $1) }; await saved() } fields: {
            PlanField(name: "Title", limit: 255, text: $draft.title).accessibilityIdentifier("lecture-title")
            PlanField(name: "Teacher (optional)", limit: 160, text: $draft.teacher)
            Text("Only a name for yourself. Nobody is contacted.").type(.detail).foregroundStyle(Color.muted)
            Toggle(isOn: Binding { draft.date != nil } set: { draft.date = $0 ? PlanDate.text(.now) : nil }) { Text("With a day").type(.body) }
            if let d = draft.date { DatePicker(selection: Binding(planDay: Binding { d } set: { draft.date = $0 }), displayedComponents: .date) { Text("Day").type(.body) }.planClock() }
            if !chapters.isEmpty { PlanLine(name: "Chapter") { Picker(selection: $draft.chapter) { Text("No chapter").tag(String?.none); ForEach(chapters) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") } } }
        }
        .task { [draft] in chapters = (try? await LearningModel.shared.ask { try await $0.chapters(of: draft.course, token: $1) }) ?? [] }
    }
}

// MARK: Aims

/// What one wants to be able to do, each with the questions that test it.
struct AimsPage: View {
    private struct Writes: Identifiable { let id = UUID(); let draft: AimDraft }
    let course: String, name: String
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[Aim]>()
    @State private var chapters: [SubjectChapter] = []
    @State private var writes: Writes?
    @State private var gone: TakenOut?
    @State private var turn = 0
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Learning goals", line: Text("What you should be able to do at the end of \(Text(verbatim: name))")) {
            if let gone { TakenOutRow(thing: gone) { act { try await $0.restore(gone.id, in: .objectives, token: $1) } then: { self.gone = nil } } }
            if let l = all.value {
                if l.isEmpty { EmptyCard(symbol: "target", words: "No learning goals yet. Write what you must be able to explain or do, then link the questions that test it.") }
                ForEach(chapters) { c in part(Text(verbatim: c.name), l.filter { $0.chapterID == c.id }) }
                part(Text("General"), l.filter { a in !chapters.contains { $0.id == a.chapterID } })
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            Button { writes = .init(draft: AimDraft(course: course)) } label: { Label("Add a goal", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("aim-add")
            AwayList(turn: "aims \(turn)", list: { [course] in try await LearningModel.shared.ask { try await $0.away(in: .objectives, course: course, token: $1) } }, bring: { id in try await LearningModel.shared.ask { try await $0.put(id, in: .objectives, away: false, token: $1) } }) { await load() }
        }
        .task { LearningModel.shared.follow(model); await load() }.refreshable { await load() }.says(say)
        .sheet(item: $writes) { w in AimSheet(draft: w.draft, chapters: chapters) { await load() } }
    }
    private func load() async {
        let learning = LearningModel.shared
        if let c = try? await learning.ask({ [course] in try await $0.chapters(of: course, token: $1) }) { chapters = c }
        do { all.take(try await learning.ask { [course] in try await $0.aims(of: course, token: $1) }) } catch { all.fail(error) }
    }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: @escaping () -> Void = {}) {
        Task { do { try await LearningModel.shared.ask(work); withAnimation(Motion.settle) { then() }; await load(); turn += 1 } catch { say(error) } }
    }
    @ViewBuilder private func part(_ title: Text, _ aims: [Aim]) -> some View {
        if !aims.isEmpty {
            title.type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            ForEach(aims) { row($0) }
        }
    }
    private func row(_ a: Aim) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.s) {
                Text(verbatim: a.text).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                Menu {
                    Button { writes = .init(draft: AimDraft(a, course: course)) } label: { Label("Edit", systemImage: "pencil") }
                    Button { act { try await $0.put(a.id, in: .objectives, away: true, token: $1) } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                    Button(role: .destructive) { act { try await $0.delete(a.id, in: .objectives, token: $1) } then: { gone = .init(id: a.id, name: a.text) } } label: { Label("Move to the trash", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for \(Text(verbatim: a.text))")).accessibilityIdentifier("aim-more-\(a.id)")
            }
            let links = [a.lecture?.name, a.file?.name, a.exam?.name].compactMap { $0 }.joined(separator: " · ")
            if !links.isEmpty { Label { Text(verbatim: links) } icon: { Image(systemName: "link") }.type(.detail).foregroundStyle(Color.muted) }
            if a.questions.isEmpty { Text("No questions linked yet").type(.detail).foregroundStyle(Color.muted) } else {
                NavigationLink { PracticePlaceView(place: .start(PracticeSetup(questions: a.questions))) } label: { Label("Practise \(a.questions.count) questions", systemImage: "play.fill").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("aim-practise-\(a.id)")
            }
        }
        .card()
    }
}

private struct AimSheet: View {
    let chapters: [SubjectChapter], saved: () async -> Void
    @State private var draft: AimDraft
    @State private var first: AimDraft
    @State private var questions = Loaded<[OwnQuestion]>()
    @State private var lectures: [Lecture] = []
    @State private var exams: [SubjectMark] = []
    @Environment(AppModel.self) private var model
    init(draft: AimDraft, chapters: [SubjectChapter], saved: @escaping () async -> Void) { self.chapters = chapters; self.saved = saved; _draft = State(initialValue: draft); _first = State(initialValue: draft) }
    var body: some View {
        PlanSheet(title: draft.id == nil ? "Add a goal" : "Edit the goal", save: "Save", canSave: draft.isReady, isChanged: draft != first) { [draft] in try await LearningModel.shared.ask { try await $0.save(aim: draft, token: $1) }; await saved() } fields: {
            PlanField(name: "I can…", limit: 1000, text: $draft.text, isLong: true).accessibilityIdentifier("aim-text")
            Text("For example: explain why a wave moves energy, but no water.").type(.detail).foregroundStyle(Color.muted)
            if !chapters.isEmpty { pick("Chapter", chapters.map { ($0.id, $0.name) }, $draft.chapter) }
            let files = (model.files.all ?? []).filter { $0.course == nil || $0.course?.id == draft.course }
            if !lectures.isEmpty { pick("Lecture", lectures.map { ($0.id, $0.title) }, $draft.lecture) }
            if !files.isEmpty { pick("File", files.map { ($0.id, $0.title) }, $draft.file) }
            if !exams.isEmpty { pick("Exam", exams.map { ($0.id, $0.name) }, $draft.exam) }
            Text("Questions that test it").type(.headline).foregroundStyle(Color.ink)
            if let q = questions.value {
                let shown = q.filter { draft.chapter == nil || $0.topic?.id == draft.chapter || draft.questions.contains($0.id) }
                if shown.isEmpty { Text("There are no questions here yet. Write some in My questions.").type(.detail).foregroundStyle(Color.muted) }
                ForEach(shown) { x in Choice(text: Text(verbatim: x.line), isOn: draft.questions.contains(x.id)) { draft.pick(x.id) }.accessibilityIdentifier("aim-question-\(x.id)") }
            } else if let t = questions.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) } else { ProgressView() }
        }
        .task { [course = draft.course] in
            if model.files.all == nil { await model.files.load() }
            lectures = (try? await LearningModel.shared.ask { try await $0.lectures(of: course, token: $1) }) ?? []
            exams = (try? await LearningModel.shared.ask { try await $0.marks(of: course, token: $1) }) ?? []
            PracticeModel.shared.follow(model)
            do { questions.take(try await PracticeModel.shared.ask { try await $0.ownQuestions(OwnQuestionFilter(course: course), token: $1) }) } catch { questions.fail(error) }
        }
    }
    private func pick(_ name: LocalizedStringResource, _ all: [(id: String, name: String)], _ to: Binding<String?>) -> some View {
        PlanLine(name: name) { Picker(selection: to) { Text("None").tag(String?.none); ForEach(all, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text(name) } }
    }
}
