import SpectreloCore
import SwiftUI

/// The subjects a student made for themselves, with the marks of all of them together.
struct SubjectsPage: View {
    @State private var draft: SubjectDraft?
    @State private var trouble: SignInTrouble?
    @State private var turn = 0
    @State private var takes = false
    @State private var thinks = false
    @State private var goes: OwnSubject?
    @State private var term: TermDraft?
    /// What opens on the page of the subject that is being named.
    @State private var step: FirstStep?
    @State private var opens: NewSubject?
    private struct NewSubject: Hashable { let id: String, name: String, step: FirstStep }
    @Environment(AppModel.self) private var model
    var body: some View {
        let learning = LearningModel.shared, all = learning.subjects.value ?? [], past = learning.subjects.value.map { learning.terms.past(using: $0) } ?? []
        SmallPage(title: "My subjects", line: Text("Your own notes, doubts and marks, subject by subject")) {
            PocketLine()
            if model.hasSamples, !model.isDemo { SampleNote() }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            VStack(spacing: 0) {
                if let g = learning.grades.value, !g.isEmpty { NavigationLink { MarksPage() } label: { LinkRow(symbol: "chart.bar.fill", subject: .maths, title: "Marks and GPA") { MarksPage.line(g) } }.accessibilityIdentifier("gpa"); RowLine(inset: 72) }
                NavigationLink { AllNotesPage() } label: { LinkRow(symbol: "note.text", subject: .physics, title: "All notes") { Text("Of every subject, with search") } }.accessibilityIdentifier("all-notes"); RowLine(inset: 72)
                NavigationLink { AllDoubtsPage() } label: { LinkRow(symbol: "questionmark.bubble.fill", subject: .chemistry, title: "All doubts") { Text("Open and solved, of every subject") } }.accessibilityIdentifier("all-doubts"); RowLine(inset: 72)
                NavigationLink { ReferencesPage() } label: { LinkRow(symbol: "text.quote", subject: .physics, title: "References") { Text("Papers and books, ready to be cited") } }.accessibilityIdentifier("all-references")
            }
            .buttonStyle(.plain).rows()
            // Offered to who studies by semester or year and has none yet; whoever made one finds the rest at its heading.
            if learning.studies?.offersTerms == true, learning.terms.isEmpty, !all.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(learning.words.pick("Studying by semester? Start one, and your courses go into it.", year: "Keep each school year apart? Start one, and your subjects go into it. Next year begins clean.", block: "Studying by block or phase? Start one, and your courses go into it.")).type(.body).foregroundStyle(Color.ink)
                    Button { start() } label: { Text(startWords) }.buttonStyle(MainButton()).accessibilityIdentifier("start-term")
                }
                .card()
            }
            if !groups(all).isEmpty {
                ForEach(groups(all), id: \.id) { g in
                if let t = g.term { TermHead(term: t, isEmpty: g.all.isEmpty, write: { term = $0 }, start: start) } else if groups(all).count > 1 { SectionTitle(title: "Other subjects") }
                LazyVStack(spacing: 0) {
                    ForEach(g.all) { s in
                        NavigationLink { SubjectPage(id: s.id, name: s.name) } label: { SubjectRow(subject: s) }
                            .buttonStyle(.plain).accessibilityIdentifier("subject-\(s.id)")
                            .contextMenu { Button("Edit", systemImage: "pencil") { edit(s) }; Button("Put away in the archive", systemImage: "archivebox") { away(s) }; Button("Delete", systemImage: "trash", role: .destructive) { goes = s } }
                        if s.id != g.all.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows().opacity(g.all.isEmpty ? 0 : 1)
                }
            } else if learning.subjects.value != nil {
                VStack(alignment: .leading, spacing: Space.m) {
                    if past.isEmpty { Text("Add a subject to keep its notes, doubts and marks together.").type(.body).foregroundStyle(Color.muted) } else {
                        Text(learning.words.pick("Ready for the next semester", year: "Ready for the next year", block: "Ready for the next block")).type(.headline).foregroundStyle(Color.ink)
                        Text(learning.words.pick("Your finished semesters are below. Start the next one, or add a course.", year: "Your finished years are below. Start the next one, or add a subject.", block: "Your finished blocks are below. Start the next one, or add a course.")).type(.body).foregroundStyle(Color.muted)
                    }
                    Button { step = nil; add() } label: { Text("Add a subject") }.buttonStyle(MainButton())
                    Button { step = .paste; add() } label: { Label("Paste a list of chapters", systemImage: "list.clipboard") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("first-paste")
                    Button { step = .syllabus; add() } label: { Label("Add syllabus", systemImage: "doc.badge.plus") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("first-syllabus")
                    if learning.hasTerms { Button { start() } label: { Text(startWords) }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("start-term") }
                }
                .card()
            }
            PastTerms(terms: past)
            if learning.subjects.value != nil { Button { takes = true } label: { Label("Add from a chapter list", systemImage: "list.number") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("ready-chapters") }
            if learning.subjects.value != nil { Button { thinks = true } label: { Label("Suggest my subjects with AI", systemImage: "sparkles") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("suggest-subjects") }
            AwayList(kind: .subject, course: nil, turn: "\(turn) \(LearningModel.key(model))") { await learning.loadSubjects() }
            if let t = learning.subjects.trouble { TroubleCard(trouble: t) { Task { await learning.loadSubjects() } } } else if learning.subjects.value == nil { WaitingRows() }
        }
        .toolbar { Button { step = nil; add() } label: { Image(systemName: "plus") }.accessibilityLabel(Text("Add a subject")).accessibilityIdentifier("add-subject") }
        .refreshable { await learning.loadSubjects(); turn += 1 }
        .task(id: LearningModel.key(model)) { learning.follow(model); await learning.loadSubjects() }
        .sheet(item: $draft) { d in
            DraftEditor(given: d, intro: step.map { $0 == .paste ? "Name the subject first. Then paste its chapters, one on each line." : "Name the subject first. Then add its syllabus: a PDF, or photos of the pages." }) {
                let before = Set((learning.subjects.value ?? []).map(\.id)), then = step
                step = nil
                await learning.loadSubjects()
                if let then, let new = learning.subjects.value?.first(where: { !before.contains($0.id) }) { opens = NewSubject(id: new.id, name: new.name, step: then) }
            }
        }
        .navigationDestination(item: $opens) { s in SubjectPage(id: s.id, name: s.name, step: s.step) }
        .sheet(item: $term) { d in TermSheet(draft: d, loose: learning.terms.isEmpty ? all.count { $0.term == nil } : 0, moves: learning.words == .year && !learning.terms.isEmpty) }
        .sheet(isPresented: $takes) { ReadyChapters(subject: nil) { await learning.loadSubjects() } }
        .sheet(isPresented: $thinks) { SubjectIdeasSheet { await learning.loadSubjects() } }
        .sheet(item: $goes) { s in DeleteSubject(subject: s, archive: { away(s) }, delete: { remove(s) }) }
        .modifier(UndoFoot(kinds: [.subject]) { await learning.loadSubjects() })
    }
    /// The current semester first, there without a subject too: it is where the next one goes. Those without one come last.
    private func groups(_ all: [OwnSubject]) -> [(id: String, term: StudyTerm?, all: [OwnSubject])] {
        let terms = LearningModel.shared.terms, known = Set(terms.map(\.id))
        let named = terms.map { t in (id: t.id, term: StudyTerm?.some(t), all: all.filter { $0.term == t.id }) }, rest = all.filter { s in s.term.map { !known.contains($0) } ?? true }
        return named.filter { !$0.all.isEmpty || $0.term?.isCurrent == true } + (rest.isEmpty ? [] : [(id: "none", term: nil, all: rest)])
    }
    private var startWords: LocalizedStringResource { LearningModel.shared.words.pick("Start a new semester", year: "Start a new year", block: "Start a new block") }
    private func start() {
        let learning = LearningModel.shared, last = learning.terms.current ?? learning.terms.first
        var name = StudyTerm.next(after: last?.name)
        // The first one is the class or year they are in; after the last class comes another kind of study, so its name stays empty.
        if learning.words == .year { if learning.terms.isEmpty, let y = learning.studies?.year, y > 0 { var first: LocalizedStringResource = learning.studies?.type == .school ? "Class \(y)" : "Year \(y)"; first.locale = model.language.locale; name = String(localized: first) } else if learning.studies?.year != nil, learning.studies?.nextYear == nil { name = "" } }
        term = TermDraft(.start, name: name)
    }
    private func add() { var d = SubjectDraft(new: .subject, course: nil); d.scale = LearningModel.shared.grades.value?.scale; d.colour = SubjectDraft.colours[(LearningModel.shared.subjects.value?.count ?? 0) % SubjectDraft.colours.count]; draft = d }
    private func edit(_ s: OwnSubject) { step = nil; draft = SubjectDraft(s, scale: LearningModel.shared.grades.value?.scale) }
    private func away(_ s: OwnSubject) { trouble = nil; Task { do { try await LearningModel.shared.ask { try await $0.put(.subject, s.id, away: true, token: $1) }; await LearningModel.shared.loadSubjects(); turn += 1 } catch { trouble = SignInTrouble(error, google: false) } } }
    private func remove(_ s: OwnSubject) { trouble = nil; Task { do { try await LearningModel.shared.delete(.subject, s.id, name: s.name); await LearningModel.shared.loadSubjects() } catch { trouble = SignInTrouble(error, google: false) } } }
}

private struct SubjectRow: View {
    let subject: OwnSubject
    var body: some View {
        HStack(spacing: Space.m) {
            Capsule().fill(Subject(written: subject.name).light).frame(width: 6, height: 36).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: [subject.name, subject.code].compactMap { $0 }.joined(separator: " · ")).type(.headline).foregroundStyle(Color.ink)
                Text("\(Text("\(subject.chapters) chapters")), \(Text("\(subject.notes) notes")), \(Text("\(subject.doubts) open doubts"))").type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// What was deleted can be taken back from here, as long as the page is open.
private struct UndoFoot: ViewModifier {
    let kinds: Set<SubjectDraft.Kind>, reload: () async -> Void
    @State private var trouble: SignInTrouble?
    func body(content: Content) -> some View {
        content.foot {
            if let d = LearningModel.shared.deleted, kinds.contains(d.kind) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: Space.m) {
                        Text("Deleted: \(Text(verbatim: d.name))").type(.detail).foregroundStyle(Color.ink).lineLimit(2); Spacer(minLength: 0)
                        Button { trouble = nil; Task { do { try await LearningModel.shared.takeBack(); await reload() } catch { trouble = SignInTrouble(error, google: false) } } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap) }.accessibilityIdentifier("undo")
                        Button { LearningModel.shared.forgetDeleted() } label: { Image(systemName: "xmark").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap) }.accessibilityLabel(Text("Close"))
                    }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).padding(.bottom, Space.s) }
                }
                .buttonStyle(.plain).padding(.leading, Space.l).padding(.trailing, Space.xs).padding(.vertical, Space.xs).glassEffect(in: .rect(cornerRadius: Size.panel)).transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(Motion.settle, value: LearningModel.shared.deleted)
        .onDisappear { if let d = LearningModel.shared.deleted, kinds.contains(d.kind) { LearningModel.shared.forgetDeleted() } }
    }
}

// MARK: One subject

struct SubjectPage: View {
    enum Part: CaseIterable { case notes, doubts, marks, chapters
        var name: LocalizedStringResource { switch self { case .notes: "Notes"; case .doubts: "Doubts"; case .marks: "Marks"; case .chapters: "Chapters" } }
        var kind: SubjectDraft.Kind { switch self { case .notes: .note; case .doubts: .doubt; case .marks: .mark; case .chapters: .chapter } }
        var add: LocalizedStringResource { switch self { case .notes: "Add a note"; case .doubts: "Add a doubt"; case .marks: "Add a mark"; case .chapters: "Add a chapter" } }
    }
    let id: String, name: String
    /// The part one comes for, from the search.
    var first: Part?
    /// Chosen before the subject had its name.
    var step: FirstStep?
    /// Units that stand the other way than they start.
    @State private var turned: Set<String> = []
    @State private var part = Part.notes
    @State private var turn = 0
    @State private var pastes = false
    @State private var hasPasted = false
    @State private var takes = false
    @State private var began = false
    @State private var notes = Loaded<[SubjectNote]>()
    @State private var doubts = Loaded<[SubjectDoubt]>()
    @State private var marks = Loaded<[SubjectMark]>()
    @State private var asks: DraftFrom?
    @State private var chapters = Loaded<[SubjectChapter]>()
    @State private var draft: SubjectDraft?
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let learning = LearningModel.shared, own = learning.subjects.value?.first { $0.id == id }
        SmallPage(title: TypeStyle.own(own?.name ?? name), line: own?.code.map { Text(verbatim: $0) } ?? Text("My subjects")) {
            PocketLine()
            Picker(selection: $part.animation(Motion.quick)) { ForEach(Part.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Part of the subject") }.pickerStyle(.segmented).accessibilityIdentifier("part")
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            switch part {
            case .notes: list(notes, nothing: "No notes yet. Write down the idea in your own words.") { n in
                Button { draft = SubjectDraft(n) } label: { ThingRow(title: Text(verbatim: n.name), line: line(n), mark: nil) }.accessibilityIdentifier("note-\(n.id)").contextMenu { menu(SubjectDraft(n), n.name); Button("Draft questions with AI", systemImage: "sparkles") { asks = DraftFrom(wish: DraftWish(from: .note(n.id), course: id), title: n.name) } } }
            case .doubts: list(doubts.sorted { !$0.isSolved && $1.isSolved }, nothing: "No doubts yet. Write down what you do not understand, and solve it later.") { d in
                NavigationLink { DoubtPage(doubt: d) { await load(.doubts) } } label: { ThingRow(title: Text(verbatim: d.question), line: state(d), mark: d.isSolved ? "checkmark.circle.fill" : nil) }.accessibilityIdentifier("doubt-\(d.id)").contextMenu { menu(SubjectDraft(d), d.question) } }
            case .marks:
                if let g = learning.grades.value, let c = g.courses.first(where: { $0.id == id }) { MarkSummary(course: c, scale: g.scale) }
                list(marks.sorted { $0.date > $1.date }, nothing: "No marks yet. Add a test, a quiz or other work with its mark.") { m in
                    Button { draft = SubjectDraft(m) } label: { ThingRow(title: Text(verbatim: m.name), line: Text("\(Text(SubjectMark.name(of: m.type))), \(day(m.date))"), figure: m.got.map { g in Text("\(Text(g, format: .number)) of \(Text(m.of ?? 0, format: .number))") } ?? Text("No mark yet")) }.accessibilityIdentifier("mark-\(m.id)").contextMenu { menu(SubjectDraft(m), m.name) } }
            case .chapters:
                SyllabusCard(course: id, startsAdding: step == .syllabus) { await load(.chapters); await learning.loadSubjects() }
                if let r = chapters.value?.round { RoundLine(round: r, total: chapters.value?.studied.count ?? 0, exam: marks.value?.filter { $0.got == nil && $0.date >= studyDay(.now, in: model.zone) }.min { $0.date < $1.date }) }
                if let all = chapters.value, all.contains(where: \.isUnit) { units(all) } else { list(chapters, nothing: "No chapters yet. Notes and doubts can belong to a chapter.") { chapter($0) } }
            }
            Button { add() } label: { Label { Text(part.add) } icon: { Image(systemName: "plus") } }.buttonStyle(MainButton()).accessibilityIdentifier("add")
            if part == .chapters {
                Button { pastes = true } label: { Label("Paste a list of chapters", systemImage: "list.clipboard") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("paste-chapters")
                    .sheet(isPresented: $takes) { ReadyChapters(subject: id) { await load(.chapters); await learning.loadSubjects() } }
                Button { takes = true } label: { Label("Add from a chapter list", systemImage: "list.number") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("ready-chapters")
                    .sheet(isPresented: $pastes) { PasteChapters(course: id) { await load(.chapters); await learning.loadSubjects() } }
            }
            if part != .marks { AwayList(kind: part.kind, course: id, turn: "\(turn) \(LearningModel.key(model))") { await load(part); await learning.loadSubjects() } }
            if own?.hasLab == true { NavigationLink { LabPage(course: id, name: own?.name ?? name) } label: { Label("Lab", systemImage: "testtube.2") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-lab") }
            NavigationLink { LecturesPage(course: id, name: own?.name ?? name) } label: { Label("Lectures", systemImage: "person.wave.2") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-lectures")
            NavigationLink { AimsPage(course: id, name: own?.name ?? name) } label: { Label("Learning goals", systemImage: "target") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-aims")
            NavigationLink { WorksheetsPage(course: id) } label: { Label("Worksheets", systemImage: "doc.text") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-worksheets")
            NavigationLink { ReferencesPage(course: id) } label: { Label("References", systemImage: "text.quote") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-references")
            NavigationLink { OwnQuestionsPage(course: id) } label: { Label("Questions of this subject", systemImage: "tray.full") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("subject-questions")
            NavigationLink { PracticePlaceView(place: .start(PracticeSetup(course: id))) } label: { Label("Practise this subject", systemImage: "checklist") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("practise-subject")
        }
        .toolbar { if let own { Button { draft = SubjectDraft(own, scale: learning.grades.value?.scale) } label: { Image(systemName: "slider.horizontal.3") }.accessibilityLabel(Text("Edit the subject")).accessibilityIdentifier("edit-subject") } }
        .refreshable { await load(part) }
        .task(id: LearningModel.key(model)) { learning.follow(model); if learning.subjects.value == nil { await learning.loadSubjects() }; await load(.chapters); if step == .paste, !hasPasted { hasPasted = true; pastes = true } }
        .onAppear { if !began { began = true; if let first { part = first }; if step != nil { part = .chapters } } }
        .task(id: part) { await load(part) }
        .sheet(item: $asks) { DraftQuestionsSheet(from: $0) }
        .sheet(item: $draft) { d in DraftEditor(given: d, chapters: chapters.value?.studied ?? []) { if d.kind == .chapter || d.kind == .subject { await load(.chapters) }; await load(part); await learning.loadSubjects() } deleted: { if d.kind == .subject { dismiss() } } }
        .modifier(UndoFoot(kinds: [.note, .doubt, .mark, .chapter]) { await load(part); await learning.loadSubjects() })
    }

    @ViewBuilder private func chapter(_ c: SubjectChapter) -> some View {
        HStack(spacing: 0) { Button { draft = SubjectDraft(c, course: id) } label: { ThingRow(title: Text(verbatim: c.name), line: c.asked > 0 ? Text("Asked in past papers: \(c.asked)") : nil, mark: nil) }.accessibilityIdentifier("own-chapter-\(c.id)").contextMenu { menu(SubjectDraft(c, course: id), c.name) }; RoundChip(chapter: c) { await load(.chapters) } }
    }
    /// Units with their chapters. A long list starts closed, so the units are seen at a glance.
    private func units(_ all: [SubjectChapter]) -> some View {
        let groups = all.groups, startsOpen = all.studied.count <= 30
        return LazyVStack(spacing: 0) {
            ForEach(groups) { g in
                VStack(spacing: 0) {
                    let isOpen = g.unit.map { startsOpen != turned.contains($0.id) } ?? true
                    if let u = g.unit { UnitHead(unit: u, count: g.chapters.count, isOpen: isOpen) { withAnimation(Motion.settle) { turned.formSymmetricDifference([u.id]) } } actions: { menu(SubjectDraft(u, course: id), u.name) } }
                    if isOpen { ForEach(g.chapters) { c in if g.unit != nil || c.id != g.chapters.first?.id { RowLine(inset: g.unit == nil ? Space.l : 48) }; chapter(c).buttonStyle(.plain).padding(.leading, g.unit == nil ? 0 : Space.xl) } }
                    if g.id != groups.last?.id { RowLine(inset: Space.l) }
                }
            }
        }
        .rows()
    }

    private func add() { draft = SubjectDraft(new: part.kind, course: id, date: studyDay(.now, in: model.zone)) }
    @ViewBuilder private func menu(_ d: SubjectDraft, _ name: String) -> some View {
        Button("Edit", systemImage: "pencil") { draft = d }
        if d.kind != .mark { Button("Put away in the archive", systemImage: "archivebox") { trouble = nil; Task { do { try await LearningModel.shared.ask { try await $0.put(d.kind, d.id, away: true, token: $1) }; await load(part); await LearningModel.shared.loadSubjects(); turn += 1 } catch { trouble = SignInTrouble(error, google: false) } } } }
        Button("Delete", systemImage: "trash", role: .destructive) { trouble = nil; Task { do { try await LearningModel.shared.delete(d.kind, d.id, name: String(name.prefix(60))); await load(part); await LearningModel.shared.loadSubjects() } catch { trouble = SignInTrouble(error, google: false) } } }
    }
    private func line(_ n: SubjectNote) -> Text? { let parts = [n.chapter?.name, n.title == nil ? nil : n.body.split(whereSeparator: \.isNewline).first.map { NoteForm.plain(String($0)) }].compactMap { $0 }; return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · ")) }
    private func state(_ d: SubjectDoubt) -> Text { d.isSolved ? Text("Solved") : d.isBack ? Text("Open again: \(Text(d.priority.name))") : Text("Open: \(Text(d.priority.name))") }
    private func day(_ s: String) -> Text { var f: Date.FormatStyle = .dateTime.day().month(.abbreviated).year(); f.timeZone = model.zone; return studyDate(s, in: model.zone).map { Text($0, format: f) } ?? Text(verbatim: s) }

    @ViewBuilder private func list<T: Identifiable & Equatable>(_ l: Loaded<[T]>, nothing: LocalizedStringResource, @ViewBuilder row: @escaping (T) -> some View) -> some View {
        if let all = l.value {
            if all.isEmpty { Text(nothing).type(.body).foregroundStyle(Color.muted).card() } else {
                LazyVStack(spacing: 0) { ForEach(all) { t in VStack(spacing: 0) { row(t).buttonStyle(.plain); if t.id != all.last?.id { RowLine(inset: Space.l) } } } }.rows()
            }
        } else if l.trouble == nil { WaitingRows() }
        if let t = l.trouble { TroubleCard(trouble: t) { Task { await load(part) } } }
    }
    private func load(_ p: Part) async {
        let learning = LearningModel.shared; learning.follow(model); let id = id
        switch p {
        case .notes: do { notes.take(try await learning.ask { try await $0.notes(of: id, token: $1) }) } catch { notes.fail(error) }
        case .doubts: do { doubts.take(try await learning.ask { try await $0.doubts(of: id, token: $1) }) } catch { doubts.fail(error) }
        case .marks: do { marks.take(try await learning.ask { try await $0.marks(of: id, token: $1) }) } catch { marks.fail(error) }
        case .chapters: do { chapters.take(try await learning.ask { try await $0.chaptersAndUnits(of: id, token: $1) }) } catch { chapters.fail(error) }; if marks.value == nil { await load(.marks) }
        }
    }
}

private extension Loaded {
    func sorted<E: Equatable>(_ first: (E, E) -> Bool) -> Loaded where T == [E] { var l = self; l.value = value?.sorted(by: first); return l }
}

struct ThingRow: View {
    let title: Text, line: Text?
    var mark: String?, figure: Text?
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) { title.type(.headline).foregroundStyle(Color.ink).lineLimit(2); line?.type(.detail).foregroundStyle(Color.muted).lineLimit(1) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let mark { Image(systemName: mark).foregroundStyle(Color.right).accessibilityHidden(true) }
            figure?.type(.headline, digits: true).foregroundStyle(Color.ink)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// How the marked work stands, and what the rest has to bring.
struct MarkSummary: View {
    let course: GradeBook.Course, scale: Int
    @State private var target = "80"
    var body: some View {
        if let m = course.marked, m.count > 0 {
            VStack(alignment: .leading, spacing: Space.s) {
                if let p = m.percent { Text(p / 100, format: .percent.precision(.fractionLength(0...1))).type(.display).foregroundStyle(Color.ink); Text("over the work that is marked").type(.detail).foregroundStyle(Color.muted) }
                if let w = m.weight { Text("Marked so far: \(Text(w / 100, format: .percent.precision(.fractionLength(0...1)))) of the subject").type(.detail).foregroundStyle(Color.muted) }
                if let g = course.grade { Text("Final grade: \(Text(g, format: .number)) of \(scale)").type(.detail).foregroundStyle(Color.muted) }
                HStack(spacing: Space.m) {
                    Text("To end with, in percent").type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0)
                    TextField(text: $target) { Text("To end with, in percent") }.type(.headline, digits: true).foregroundStyle(Color.ink).keyboardType(.decimalPad).multilineTextAlignment(.center).frame(width: 84).frame(minHeight: Size.tap).background(Color.paper, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("target")
                }
                if case .number(let t) = TypedNumber(target), t <= 100 { need(GradeBook.needed(t, m)).type(.headline).foregroundStyle(Color.ink).accessibilityIdentifier("needed") } else { Text("Write a number up to 100.").type(.detail).foregroundStyle(Color.muted) }
            }
            .card()
        }
    }
    private func need(_ n: GradeBook.Needed) -> Text {
        switch n {
        case .noWeights: Text("Give your marks a weight up to 100 in all, and this says what you need in the rest.")
        case .allMarked: Text("Everything in this subject is marked.")
        case .reached: Text("You are there already.")
        case .impossible: Text("That is out of reach with what is left.")
        case .percent(let p): Text("You need \(Text(p / 100, format: .percent.precision(.fractionLength(0...1)))) in the rest.")
        }
    }
}

private struct DoubtPage: View {
    @State private var doubt: SubjectDoubt
    let changed: () async -> Void
    @State private var answer = ""
    @State private var trouble: SignInTrouble?
    @State private var isBusy = false
    @FocusState private var writes: Bool
    init(doubt: SubjectDoubt, changed: @escaping () async -> Void) { _doubt = State(initialValue: doubt); self.changed = changed }
    var body: some View {
        let d = doubt
        SmallPage(title: TypeStyle.own(d.question), line: d.chapter.map { Text(verbatim: $0.name) } ?? Text("Doubt")) {
            if let t = d.thoughts { part("What I think") { Text(verbatim: t) } }
            if let t = d.next { part("Next step") { Text(verbatim: t) } }
            if let t = d.person { part("Whom to ask") { Text(verbatim: t) } }
            if d.isSolved {
                if let a = d.answer { part("What I found out") { Text(verbatim: a) } }
                DoubtQuestionPart(doubt: d.id, course: d.course)
                Button { send(nil) } label: { Text("Open it again") }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isBusy).accessibilityIdentifier("open-again")
            } else {
                WritingBox(title: "What I found out", text: $answer, lines: 4...12).focused($writes)
                Button { writes = false; send(answer) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Mark as solved") } }.buttonStyle(MainButton()).disabled(isBusy || answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("solve")
                Text("Write down what you found out, then mark it as solved.").type(.detail).foregroundStyle(Color.muted)
                AskBooksPart(doubt: d.id) { answer = ""; await look() }
            }
            DoubtLinks(doubt: d) { await look() }
            ReferencesPart(target: .doubts, thing: d.id)
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .onAppear { answer = LearningModel.shared.answer(to: doubt.id) }
        .onChange(of: answer) { LearningModel.shared.keep(answer: answer, to: doubt.id) }
    }
    private func part(_ name: LocalizedStringResource, @ViewBuilder _ words: () -> Text) -> some View { VStack(alignment: .leading, spacing: Space.xs) { Text(name).type(.caption).foregroundStyle(Color.muted); words().type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }.card() }
    private func look() async {
        await changed()
        let id = doubt.id
        if let now = try? await LearningModel.shared.ask({ try await $0.allDoubts(token: $1) }).first(where: { $0.id == id }) { withAnimation(Motion.settle) { doubt = now } }
    }
    private func send(_ words: String?) {
        isBusy = true; trouble = nil; let id = doubt.id
        Task {
            do {
                try await LearningModel.shared.ask { try await $0.solve(doubt: id, words, token: $1) }
                if words != nil { answer = "" }
                await look()
            } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

// MARK: Writing

struct WritingBox: View {
    let title: LocalizedStringResource
    @Binding var text: String
    var lines: ClosedRange<Int> = 1...1
    var keys = UIKeyboardType.default
    @FocusState private var writes: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $text, axis: lines.upperBound > 1 ? .vertical : .horizontal) { Text(title) }.type(.body).foregroundStyle(Color.ink).lineLimit(lines).keyboardType(keys)
                .focused($writes).padding(Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner))
        }
        .contentShape(.rect).onTapGesture { writes = true } // the whole box, its name too, not only the line of text
    }
}

/// Writes or changes one thing. What is typed stays on the phone until the server has it, also when this is closed.
struct DraftEditor: View {
    let given: SubjectDraft
    var chapters: [SubjectChapter] = []
    /// What comes after this is saved.
    var intro: LocalizedStringResource?
    let saved: () async -> Void
    var deleted: () -> Void = {}
    @State private var draft: SubjectDraft
    @State private var isOld = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    init(given: SubjectDraft, chapters: [SubjectChapter] = [], intro: LocalizedStringResource? = nil, saved: @escaping () async -> Void, deleted: @escaping () -> Void = {}) {
        self.given = given; self.chapters = chapters; self.intro = intro; self.saved = saved; self.deleted = deleted
        var d = LearningModel.shared.draft(at: given.place) ?? given; d.scale = given.scale
        _draft = State(initialValue: d); _isOld = State(initialValue: !d.says(sameAs: given))
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if isOld {
                        HStack(spacing: Space.m) { Text("What you wrote before is still here.").type(.detail).foregroundStyle(Color.muted); Spacer(minLength: 0); Button { draft = given; isOld = false } label: { Text("Start over").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.buttonStyle(.plain) }
                    }
                    if let intro { Text(intro).type(.body).foregroundStyle(Color.muted) }
                    fields
                    if let f = draft.fault, f != .empty { words(f).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("fault") }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    if !draft.isNew { Button(role: .destructive) { remove() } label: { Text("Delete") }.buttonStyle(MainButton(fill: .card, text: .wrong)).disabled(isBusy).accessibilityIdentifier("delete") }
                }
                .page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")).accessibilityIdentifier("close-editor") }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { if isBusy { ProgressView() } else { Text("Save") } }.disabled(isBusy || draft.fault != nil).accessibilityIdentifier("save") }
            }
        }
        .onChange(of: draft) { LearningModel.shared.keep(draft.says(sameAs: given) ? nil : draft, at: given.place) }
        .interactiveDismissDisabled(isBusy)
    }
    private var title: LocalizedStringResource {
        switch (draft.kind, draft.isNew) {
        case (.subject, true): "New subject"; case (.subject, false): "Edit the subject"; case (.chapter, true): "New chapter"; case (.chapter, false): "Edit the chapter"; case (.note, true): "New note"; case (.note, false): "Note"
        case (.doubt, true): "New doubt"; case (.doubt, false): "Edit the doubt"; case (.mark, true): "New mark"; case (.mark, false): "Edit the mark"
        }
    }
    @ViewBuilder private var fields: some View {
        switch draft.kind {
        case .subject:
            WritingBox(title: "Name of the subject", text: $draft.name.limited(120)).accessibilityIdentifier("field-name")
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Colour").type(.detail).foregroundStyle(Color.muted)
                HStack(spacing: 0) {
                    ForEach(Subject.byColour, id: \.name) { c in
                        Button { draft.colour = c.name } label: { Circle().fill(c.subject.light).frame(width: 32, height: 32).overlay { if Subject(colour: draft.colour) == c.subject { Image(systemName: "checkmark").font(.footnote.weight(.bold)).foregroundStyle(Color.night) } }.frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }
                            .buttonStyle(PressStyle()).accessibilityLabel(Text(Self.colour(c.name))).accessibilityAddTraits(Subject(colour: draft.colour) == c.subject ? .isSelected : []).accessibilityIdentifier("colour-\(c.name)")
                    }
                }
            }
            TermChoice(term: $draft.term)
            // School has no course codes; one that is there stays.
            if LearningModel.shared.studies?.levels?.flow != .year || !given.code.isEmpty { WritingBox(title: "Code (optional)", text: $draft.code.limited(30)) }
            if given.hasLab == true || LearningModel.shared.studies?.type == .university {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Toggle(isOn: Binding { draft.hasLab ?? false } set: { draft.hasLab = $0 }) { Text("This course has a lab part").type(.body).foregroundStyle(Color.ink) }.tint(Color.brand).frame(minHeight: Size.tap).accessibilityIdentifier("has-lab")
                    Text(given.hasLab == true && draft.hasLab != true ? "The lab tab goes away. Its experiments stay under Assessments, and its grade stops counting until you turn it on again." : "For lab classes, experiments and lab reports. The lab gets its own credits and grade.").type(.detail).foregroundStyle(Color.muted)
                }
            }
            WritingBox(title: "Credits (optional)", text: $draft.credits.limited(6), keys: .decimalPad)
            WritingBox(title: "Final grade (optional)", text: $draft.grade.limited(6), keys: .decimalPad)
            if let s = draft.scale { Text("Your grades are out of \(s). Credits and final grades make your GPA.").type(.detail).foregroundStyle(Color.muted) }
        case .chapter: WritingBox(title: "Name of the chapter", text: $draft.name.limited(160)).accessibilityIdentifier("field-name")
        case .note:
            WritingBox(title: "Title (optional)", text: $draft.name.limited(160))
            NoteField(text: $draft.words.limited(100_000), shows: !draft.isNew); chapter
            if let q = draft.quote { VStack(alignment: .leading, spacing: Space.xs) { (draft.page.map { Text("From page \($0)") } ?? Text("Quotation")).type(.caption).foregroundStyle(Color.muted); Text(verbatim: q).type(.body).foregroundStyle(Color.ink) }.card() }
        case .doubt:
            WritingBox(title: "What do you not understand?", text: $draft.words.limited(2000), lines: 3...12).accessibilityIdentifier("field-words")
            WritingBox(title: "What I think (optional)", text: $draft.thoughts.limited(10_000), lines: 2...12)
            WritingBox(title: "Next step (optional)", text: $draft.next.limited(200)); WritingBox(title: "Whom to ask (optional)", text: $draft.person.limited(120))
            Picker(selection: $draft.priority) { ForEach(SubjectDoubt.Priority.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("How important") }.pickerStyle(.segmented)
            choice("How sure you are of your explanation", draft.sureness.map { Text("\($0) of 5") } ?? Text("Not chosen")) { Picker(selection: $draft.sureness) { Text("Not chosen").tag(Int?.none); ForEach(1..<6, id: \.self) { Text("\($0) of 5").tag(Int?.some($0)) } } label: { Text("How sure you are of your explanation") } }
            chapter
        case .mark:
            WritingBox(title: "Name, for example: first test", text: $draft.name.limited(160)).accessibilityIdentifier("field-name")
            choice("Kind", Text(SubjectMark.name(of: draft.type))) { Picker(selection: $draft.type) { ForEach(SubjectDraft.markTypes, id: \.self) { Text(SubjectMark.name(of: $0)).tag($0) } } label: { Text("Kind") } }
            DatePicker(selection: Binding { studyDate(draft.date, in: model.zone) ?? .now } set: { draft.date = studyDay($0, in: model.zone) }, displayedComponents: .date) { Text("Date").type(.body).foregroundStyle(Color.ink) }.environment(\.timeZone, model.zone).frame(minHeight: Size.tap)
            HStack(alignment: .bottom, spacing: Space.m) { WritingBox(title: "Mark", text: $draft.got.limited(9), keys: .decimalPad).accessibilityIdentifier("field-got"); WritingBox(title: "Out of", text: $draft.of.limited(9), keys: .decimalPad).accessibilityIdentifier("field-of") }
            WritingBox(title: "Weight in the subject, in percent (optional)", text: $draft.weight.limited(6), keys: .decimalPad); WritingBox(title: "Remark (optional)", text: $draft.remark.limited(200))
        }
    }
    @ViewBuilder private var chapter: some View {
        if !chapters.isEmpty {
            choice("Chapter", chapters.first { $0.id == draft.chapter }.map { Text(verbatim: $0.name) } ?? Text("No chapter")) { Picker(selection: $draft.chapter) { Text("No chapter").tag(String?.none); ForEach(chapters) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") } }
        }
    }
    private func choice(_ name: LocalizedStringResource, _ now: Text, @ViewBuilder _ choices: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            Menu(content: choices) { HStack(spacing: Space.m) { now.type(.body).foregroundStyle(Color.ink); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }.padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)) }
        }
    }
    private static func colour(_ name: String) -> LocalizedStringResource { switch name { case "teal": "Teal"; case "blue": "Blue"; case "violet": "Violet"; case "pink": "Pink"; case "orange": "Orange"; case "amber": "Yellow"; default: "Green" } }
    private func words(_ f: SubjectDraft.Fault) -> Text {
        switch f { case .empty: Text(verbatim: ""); case .notANumber: Text("Write numbers only, for example 3.5."); case .tooHigh(let m): Text("No more than \(Text(m, format: .number)) fits here."); case .needsWhole: Text("Write what the mark is out of.") }
    }
    private func send() {
        isBusy = true; trouble = nil; let d = draft
        Task { do { try await LearningModel.shared.save(d); dismiss(); await saved() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    private func remove() {
        isBusy = true; trouble = nil; let name = String((given.name.isEmpty ? given.words : given.name).prefix(60))
        Task { do { try await LearningModel.shared.delete(draft.kind, draft.id, name: name); LearningModel.shared.keep(nil, at: given.place); dismiss(); deleted(); await saved() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

extension Binding<String> {
    /// The server's own limits, kept while typing.
    func limited(_ n: Int) -> Binding<String> { Binding { wrappedValue } set: { wrappedValue = $0.count > n ? String($0.prefix(n)) : $0 } }
}
extension SubjectDoubt.Priority { var name: LocalizedStringResource { switch self { case .high: "Important"; case .medium: "Normal"; case .low: "Can wait" } } }
extension SubjectMark {
    static func name(of type: String) -> LocalizedStringResource {
        switch type {
        case "exam": "Exam"; case "quiz": "Quiz"; case "assignment": "Assignment"; case "practical": "Practical"; case "viva": "Viva"; case "homework": "Homework"; case "mock_test": "Mock test"; case "admission_test": "Admission test"; case "board_exam": "Board exam"
        case "project": "Project"; case "essay": "Essay"; case "lab_report": "Lab report"; case "presentation": "Presentation"; case "thesis": "Thesis"; default: "Other"
        }
    }
}
/// A moment as the server's day, in the student's own zone.
func studyDay(_ d: Date, in zone: TimeZone) -> String { var c = Calendar(identifier: .gregorian); c.timeZone = zone; let p = c.dateComponents([.year, .month, .day], from: d); return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!) }

/// What was put away, with the way back. Nothing stands here as long as nothing was.
struct AwayList: View {
    let turn: String, list: () async throws -> [AwayThing], bring: (String) async throws -> Void, changed: () async -> Void
    @State private var all: [AwayThing] = []
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if !all.isEmpty {
                SectionTitle(title: "Put away")
                VStack(spacing: 0) {
                    ForEach(all) { t in
                        HStack(spacing: Space.s) {
                            Text(verbatim: t.name).type(.headline).foregroundStyle(Color.ink).lineLimit(2); Spacer(minLength: Space.s)
                            Button { back(t) } label: { Text("Bring back").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Bring back: \(t.name)")).accessibilityIdentifier("back-\(t.id)")
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.xs).frame(minHeight: Size.row)
                        if t.id != all.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
            }
        }
        .task(id: turn) { all = []; await load() }
    }
    private func load() async { if let new = try? await list(), !Task.isCancelled { withAnimation(Motion.settle) { all = new } } }
    private func back(_ t: AwayThing) { trouble = nil; Task { do { try await bring(t.id); await load(); await changed() } catch { trouble = SignInTrouble(error, google: false) } } }
}

extension AwayList {
    /// Of one's own subjects, or of what stands in one.
    init(kind: SubjectDraft.Kind, course: String?, turn: String, changed: @escaping () async -> Void) {
        self.init(turn: "\(kind.rawValue) \(turn)", list: { try await LearningModel.shared.ask { try await $0.away(kind, course: course, token: $1) } }, bring: { id in try await LearningModel.shared.ask { try await $0.put(kind, id, away: false, token: $1) } }, changed: changed)
    }
}

// MARK: Of every subject

/// All notes together, newest first, with search in their words.
struct AllNotesPage: View {
    @State private var words = ""
    @State private var all = Loaded<[SubjectNote]>()
    @State private var asks: DraftFrom?
    @State private var draft: SubjectDraft?
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: "All notes", line: Text("Of every subject, newest first")) {
            PocketLine()
            FindField(text: $words, name: "Search in your notes")
            if let notes = all.value {
                if notes.isEmpty { EmptyCard(symbol: "note.text", words: words.isEmpty ? "No notes yet. Write down the idea in your own words." : "No notes match.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(notes) { n in
                            Button { draft = SubjectDraft(n) } label: { ThingRow(title: Text(verbatim: n.name), line: line(n)) }.buttonStyle(.plain).accessibilityIdentifier("note-\(n.id)")
                                .contextMenu { Button("Edit", systemImage: "pencil") { draft = SubjectDraft(n) }; Button("Draft questions with AI", systemImage: "sparkles") { asks = DraftFrom(wish: DraftWish(from: .note(n.id), course: n.course), title: n.name) } }
                            if n.id != notes.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if all.trouble == nil { WaitingRows(hasPicture: false) }
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            Button { draft = SubjectDraft(new: .note, course: nil) } label: { Label("Add a note", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add")
        }
        .refreshable { await load() }
        .task(id: words) { if !words.isEmpty { do { try await Task.sleep(for: .milliseconds(350)) } catch { return } }; await load() }
        .sheet(item: $draft) { d in DraftEditor(given: d) { await load() } }
        .sheet(item: $asks) { DraftQuestionsSheet(from: $0) }
        .modifier(UndoFoot(kinds: [.note]) { await load() })
    }
    private func line(_ n: SubjectNote) -> Text? {
        let own = LearningModel.shared.subjects.value?.first { $0.id == n.course }?.name, parts = [own, n.chapter?.name].compactMap { $0 }
        return parts.isEmpty ? nil : Text(verbatim: parts.joined(separator: " · "))
    }
    private func load() async {
        let l = LearningModel.shared, w = words.trimmingCharacters(in: .whitespaces); l.follow(model); if l.subjects.value == nil { await l.loadSubjects() }
        do { let new = try await l.ask { try await $0.allNotes(w, token: $1) }; if !Task.isCancelled { all.take(new) } } catch { all.fail(error) }
    }
}

/// All doubts together: what is still open first.
struct AllDoubtsPage: View {
    private enum Which: CaseIterable { case open, solved, all }
    @State private var which = Which.open
    @State private var all = Loaded<[SubjectDoubt]>()
    @State private var draft: SubjectDraft?
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: "All doubts", line: Text("What you do not understand yet, in every subject")) {
            PocketLine()
            Picker(selection: $which.animation(Motion.quick)) { Text("Open").tag(Which.open); Text("Solved").tag(Which.solved); Text("All").tag(Which.all) } label: { Text("Which doubts") }.pickerStyle(.segmented).accessibilityIdentifier("which")
            if let every = all.value {
                let shown = every.filter { which == .all || $0.isSolved == (which == .solved) }
                if shown.isEmpty { EmptyCard(symbol: "questionmark.bubble", words: which == .solved ? "None solved yet." : "No doubts here. Write down what you do not understand, and solve it later.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { d in
                            NavigationLink { DoubtPage(doubt: d) { await load() } } label: { ThingRow(title: Text(verbatim: d.question), line: line(d), mark: d.isSolved ? "checkmark.circle.fill" : nil) }.buttonStyle(.plain).accessibilityIdentifier("doubt-\(d.id)")
                                .contextMenu { Button("Edit", systemImage: "pencil") { draft = SubjectDraft(d) } }
                            if d.id != shown.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if all.trouble == nil { WaitingRows(hasPicture: false) }
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            Button { draft = SubjectDraft(new: .doubt, course: nil) } label: { Label("Add a doubt", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add")
        }
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $draft) { d in DraftEditor(given: d) { await load() } }
        .modifier(UndoFoot(kinds: [.doubt]) { await load() })
    }
    private func line(_ d: SubjectDoubt) -> Text {
        let own = LearningModel.shared.subjects.value?.first { $0.id == d.course }?.name
        return own.map { Text("\($0): \(Text(d.priority.name))") } ?? Text(d.priority.name)
    }
    private func load() async {
        let l = LearningModel.shared; l.follow(model); if l.subjects.value == nil { await l.loadSubjects() }
        do { all.take(try await l.ask { try await $0.allDoubts(token: $1) }) } catch { all.fail(error) }
    }
}

/// A whole list of chapters, one in each line.
private struct PasteChapters: View {
    let course: String, saved: () async -> Void
    @State private var text = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    private var names: [String] { var seen = Set<String>(); return text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && seen.insert($0).inserted } }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text("Paste a list of chapters").type(.title).foregroundStyle(Color.ink); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                WritingBox(title: "One chapter in each line", text: $text.limited(40_000), lines: 8...16).accessibilityIdentifier("chapter-lines")
                if names.count > 200 { Text("At most 200 at a time. The first 200 are added.").type(.detail).foregroundStyle(Color.wrong) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(action: send) { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Add \(min(200, names.count)) chapters") } }.buttonStyle(MainButton()).disabled(isBusy || names.isEmpty).accessibilityIdentifier("chapters-save")
            }
            .padding(Space.xl)
        }
        .background(Color.paper).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || !text.isEmpty)
    }
    private func send() {
        isBusy = true; trouble = nil; let all = names
        Task { do { try await LearningModel.shared.ask { try await $0.add(chapters: all, to: course, token: $1) }; await saved(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
