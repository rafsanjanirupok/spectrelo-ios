import SpectreloCore
import SwiftUI

// A tutor's exams: started as a draft, filled from their own questions, published, and marked.

struct TaughtExamsPage: View {
    let desk: ClassDesk
    struct Opened: Hashable, Identifiable { let id: String }
    @State private var starts = false
    @State private var opened: Opened?
    var body: some View {
        SmallPage(title: "Exams", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: desk.exams, again: desk.loadExams) { all in
                Button { starts = true } label: { Label("New exam", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("new-exam")
                if all.isEmpty { EmptyCard(symbol: "checklist", words: "No exams yet. Start one, add questions, then publish it.") } else {
                    VStack(spacing: 0) {
                        ForEach(all) { e in
                            Button { opened = Opened(id: e.id) } label: { LinkRow(symbol: "checklist", subject: .maths, title: TypeStyle.own(e.exam.title)) { line(e) } }.accessibilityIdentifier("taught-exam-\(e.id)")
                            if e.id != all.last?.id { RowLine(inset: 72) }
                        }
                    }
                    .buttonStyle(.plain).rows()
                }
            }
        }
        .navigationDestination(item: $opened) { TaughtExamPage(desk: desk, id: $0.id) }
        .sheet(isPresented: $starts) { NewExamSheet(desk: desk) { opened = Opened(id: $0) } }
        .refreshable { await desk.loadExams() }.task { await desk.loadExams() }.accessibilityIdentifier("taught-exams")
    }
    private func line(_ e: TaughtExam) -> Text {
        if let n = e.counts?.to_mark, n > 0 { return Text("Papers to mark: \(n)") }
        let how = examState(e.exam.status), count = Text("\(e.exam.count) questions")
        if let n = e.counts?.students, n > 0 { return Text("\(how), \(count), students: \(n)") }
        return Text("\(how), \(count)")
    }
}
private func examState(_ s: CourseExam.Status) -> Text {
    switch s { case .draft: Text("Draft"); case .scheduled: Text("Opens later"); case .open: Text("Open"); case .withdrawn: Text("Withdrawn"); case .takenDown: Text("Withdrawn by Spectrelo"); case .closed, .other: Text("Closed") }
}
private struct NewExamSheet: View {
    let desk: ClassDesk, made: (String) -> Void
    @State private var title = ""
    var body: some View {
        PlanSheet(title: "New exam", save: "Start a draft", canSave: !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isChanged: !title.isEmpty) { made(try await desk.start(exam: title).id) } fields: {
            PlanField(name: "Title", limit: 160, text: $title).accessibilityIdentifier("exam-title")
            Text("Only you see a draft. Your students are told when you publish it.").type(.detail).foregroundStyle(Color.muted)
        }
    }
}

struct TaughtExamPage: View {
    let desk: ClassDesk, id: String
    private enum Sheet: String, Identifiable { case settings, add, order; var id: String { rawValue } }
    private enum Ask: String, Identifiable { case publish, withdraw, delete; var id: String { rawValue } }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var part = Fetched<TaughtExam>()
    @State private var sheet: Sheet?
    @State private var question: CourseQuestion?
    @State private var ask: Ask?
    @State private var results = false
    @State private var isBusy = false
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Exam", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: part, again: load) { e in
                VStack(alignment: .leading, spacing: Space.xs) { Text(verbatim: e.exam.title).type(.heading).foregroundStyle(Color.ink).accessibilityIdentifier("exam-name"); examState(e.exam.status).type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("exam-state") }
                if let r = e.reason { Text(verbatim: r).type(.body).foregroundStyle(Color.ink).card() }
                if e.isDraft, !e.exam.isKeyOut, e.exam.status != .takenDown {
                    Button { ask = .publish } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Publish and tell the course") } }.buttonStyle(MainButton()).disabled(!e.canPublish || isBusy).accessibilityIdentifier("publish-exam")
                    if e.exam.count == 0 { Text("Add a question before you publish it.").type(.detail).foregroundStyle(Color.muted) }
                }
                VStack(spacing: 0) {
                    if !e.isDraft {
                        Button { results = true } label: { LinkRow(symbol: "chart.bar.doc.horizontal", subject: .biology, title: "Results") { if let n = e.counts?.to_mark, n > 0 { Text("Papers to mark: \(n)") } else { Text("Students who sat it: \(e.counts?.students ?? 0)") } } }.accessibilityIdentifier("exam-results"); RowLine(inset: 72)
                    }
                    Button { sheet = .settings } label: { LinkRow(symbol: "slider.horizontal.3", subject: .ict, title: "Time and rules") { rules(e.exam) } }.disabled(e.exam.status == .takenDown).accessibilityIdentifier("exam-settings")
                }
                .buttonStyle(.plain).rows()
                questions(e)
            }
        }
        .toolbar {
            if let e = part.value, e.canWithdraw || e.canDelete {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        if e.canWithdraw { Button("Withdraw", systemImage: "arrow.uturn.backward", role: .destructive) { ask = .withdraw }.accessibilityIdentifier("withdraw-exam") }
                        if e.canDelete { Button("Delete", systemImage: "trash", role: .destructive) { ask = .delete }.accessibilityIdentifier("delete-exam") }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("exam-more")
                }
            }
        }
        .confirmationDialog(asked, isPresented: Binding { ask != nil } set: { if !$0 { ask = nil } }, titleVisibility: .visible, presenting: ask) { a in
            switch a {
            case .publish: Button("Publish") { act { try await desk.publish(exam: id) } }
            case .withdraw: Button("Withdraw", role: .destructive) { act { try await desk.withdraw(exam: id) } }
            case .delete: Button("Delete", role: .destructive) { Task { do { try await desk.delete(exam: id); dismiss() } catch { say(error) } } }
            }
        } message: { a in
            switch a {
            case .publish: Text("Students in this course will see it and get a notice. Once someone has sat it, its questions and time are fixed.")
            case .withdraw: Text("This ends the exam for everyone now: tries in progress are handed in, and students can see the answers. It cannot be published again.")
            case .delete: Text("Nobody has sat it yet, so it goes with its questions. Your own questions stay as they are.")
            }
        }
        .sheet(item: $sheet) { s in
            if let e = part.value {
                switch s {
                case .settings: ExamRulesSheet(desk: desk, exam: e) { put($0); say("Saved") }
                case .add: AddExamQuestions(desk: desk, exam: e) { put($0) }
                case .order: ExamOrderSheet(desk: desk, exam: e) { put($0); say("Order saved") }
                }
            }
        }
        .sheet(item: $question) { q in if let e = part.value { ExamQuestionSheet(desk: desk, exam: e, question: q) { put($0) } } }
        .navigationDestination(isPresented: $results) { ExamResultsPage(desk: desk, exam: id, name: part.value?.exam.title ?? "") }
        .refreshable { await load() }.task { await load() }.says(say).accessibilityIdentifier("taught-exam")
    }
    private var asked: Text { switch ask { case .publish: Text("Publish this exam?"); case .withdraw: Text("Withdraw this exam?"); case .delete, nil: Text("Delete this exam?") } }
    private func rules(_ e: CourseExam) -> Text {
        let time = e.minutes.map { Text("\($0) min") } ?? Text("No time limit")
        if let c = e.closesAt { return Text("\(time), closes \(Text(c, format: .dateTime.day().month().hour().minute().in(model.zone)))") }
        return Text("\(time), tries: \(e.tries)")
    }
    @ViewBuilder private func questions(_ e: TaughtExam) -> some View {
        let all = e.questions ?? []
        SectionTitle(title: "Questions", trailing: all.isEmpty ? nil : examMarks(e.exam.marks))
        if e.isSat, e.exam.status != .takenDown { Text("Students have sat this exam, so its questions are fixed.").type(.detail).foregroundStyle(Color.muted) }
        if !e.isFixed {
            HStack(spacing: Space.s) {
                small("Add questions", "plus", "add-questions") { sheet = .add }
                if all.count > 1 { small("Order", "arrow.up.arrow.down", "exam-order") { sheet = .order } }
            }
        }
        if all.isEmpty { EmptyCard(symbol: "questionmark.circle", words: "No questions yet.") } else {
            LazyVStack(spacing: 0) {
                ForEach(all.indices, id: \.self) { i in
                    Button { question = all[i] } label: {
                        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                            Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(Color.muted).frame(minWidth: 24)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                Text(verbatim: all[i].stem).type(.body).foregroundStyle(Color.ink).lineLimit(3).multilineTextAlignment(.leading)
                                Text("\(Text(all[i].kind.name)), \(examMarks(all[i].marks))").type(.detail, digits: true).foregroundStyle(Color.muted)
                            }
                            Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.m).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("exam-question-\(i + 1)")
                    if i < all.count - 1 { RowLine(inset: 56) }
                }
            }
            .rows()
        }
    }
    private func small(_ name: LocalizedStringResource, _ symbol: String, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label { Text(name) } icon: { Image(systemName: symbol) } }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier(id)
    }
    private func put(_ e: TaughtExam) { withAnimation(Motion.settle) { part = Fetched(value: e) } }
    private func load() async { do { put(try await desk.exam(id)) } catch { if let t = SignInTrouble(error, google: false) { part.trouble = t } } }
    private func act(_ work: @escaping () async throws -> TaughtExam) { isBusy = true; Task { do { put(try await work()) } catch { say(error) }; isBusy = false } }
}
extension CourseQuestion.Kind {
    var name: LocalizedStringResource { own.name }
    private var own: OwnQuestion.Kind { switch self { case .one: .choice; case .several: .several; case .trueFalse: .trueFalse; case .written: .short } }
}

// MARK: The forms

private struct ExamRulesSheet: View {
    let desk: ClassDesk, exam: TaughtExam, saved: (TaughtExam) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var d: ExamDraft
    private let first: ExamDraft
    init(desk: ClassDesk, exam: TaughtExam, saved: @escaping (TaughtExam) -> Void) { self.desk = desk; self.exam = exam; self.saved = saved; first = ExamDraft(exam.exam); _d = State(initialValue: first) }
    var body: some View {
        PlanSheet(title: "Time and rules", save: "Save", canSave: d.isReady && d != first, isChanged: d != first) { saved(try await desk.change(exam: exam.id, from: first, to: d)) } fields: {
            PlanField(name: "Title", limit: 160, text: $d.title).accessibilityIdentifier("exam-title")
            PlanField(name: "Instructions (optional)", limit: 5000, text: $d.instructions, isLong: true).accessibilityIdentifier("exam-instructions")
            if exam.isSat { (exam.exam.isKeyOut ? Text("The answers to this exam have been shown, so only the title, the instructions and the tries can change.") : Text("Students have sat this exam, so its questions, time limit and opening time are fixed. You can still change the title, the instructions, a later closing time and more tries.")).type(.detail).foregroundStyle(Color.ink).card(Space.m).accessibilityIdentifier("exam-locked") }
            if !exam.isSat {
                PlanField(name: "Time limit in minutes (empty: none)", limit: 3, text: $d.minutes, isNumber: true).accessibilityIdentifier("exam-minutes")
                times
            }
            closing
            tries
            Toggle(isOn: $d.hasBoard) { Text("Show a ranking").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("exam-board")
            Text("Students who finish see the best scores. With an opening and a closing time this makes a live practice exam.").type(.detail).foregroundStyle(Color.muted)
        }
    }
    private var tries: some View { Stepper(value: $d.tries, in: (exam.isSat ? first.tries : 1)...max(first.tries, ExamDraft.mostTries)) { Text("Tries allowed: \(d.tries)").type(.body, digits: true) }.frame(minHeight: Size.tap).accessibilityIdentifier("exam-tries") }
    @ViewBuilder private var times: some View {
        Stepper(value: $d.photoMinutes, in: 0...ExamDraft.mostPhotoMinutes) { Text("Minutes for photos after the writing time: \(d.photoMinutes)").type(.body, digits: true) }.frame(minHeight: Size.tap).accessibilityIdentifier("exam-photos")
        Text("For photos of answers written by hand. When the writing time is over, students can only add photos for this long. It counts only in an exam with a written question.").type(.detail).foregroundStyle(Color.muted)
        VStack(spacing: Space.s) {
            Toggle(isOn: Binding { d.opens != nil } set: { d.opens = $0 ? soon(1) : nil }) { Text("Opens at a time").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("exam-opens")
            if let o = Binding($d.opens) { DatePicker(selection: o) { Text("Opens").type(.body) }.environment(\.timeZone, model.zone) }
        }
        .card()
    }
    /// Once someone sat it the close only moves later, and none can be set where there was none. Once the answers are out it stands.
    @ViewBuilder private var closing: some View {
        if !exam.exam.isKeyOut, !exam.isSat || first.closes != nil {
            VStack(alignment: .leading, spacing: Space.s) {
                if !exam.isSat { Toggle(isOn: Binding { d.closes != nil } set: { d.closes = $0 ? (d.opens ?? soon(0)).addingTimeInterval(86_400) : nil }) { Text("Closes at a time").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("exam-closes") }
                if let c = Binding($d.closes) { DatePicker(selection: c, in: (exam.isSat ? first.closes ?? .distantPast : .distantPast)...) { Text("Closes").type(.body) }.environment(\.timeZone, model.zone) }
                if let o = d.opens, let c = d.closes, c <= o { Text("It must close after it opens.").type(.detail).foregroundStyle(Color.wrong) }
                Text("Times are those of your account: \(Text(verbatim: (model.zone.localizedName(for: .generic, locale: locale) ?? model.zone.identifier).alone))").type(.caption).foregroundStyle(Color.muted)
            }
            .card()
        }
    }
    private func soon(_ hours: Double) -> Date { Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / 3600).rounded(.up) * 3600 + hours * 3600) }
}

/// One question as it stands in the exam: its marks, and the way out of it.
private struct ExamQuestionSheet: View {
    let desk: ClassDesk, exam: TaughtExam, question: CourseQuestion, changed: (TaughtExam) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var marks: String
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    private let first: String
    init(desk: ClassDesk, exam: TaughtExam, question: CourseQuestion, changed: @escaping (TaughtExam) -> Void) { self.desk = desk; self.exam = exam; self.question = question; self.changed = changed; first = TypedNumber.text(question.marks); _marks = State(initialValue: first) }
    var body: some View {
        let new = ExamStep.half(marks)
        PlanSheet(title: "Question", save: "Save", canSave: !exam.isFixed && new != nil && new != question.marks, isChanged: marks != first) {
            if let new { changed(try await desk.change(exam: exam.id, .marks(question.id, new))) }
        } fields: {
            Text(verbatim: question.stem).type(.body).textSelection(.enabled)
            if let p = question.picture { ExamPictureView(picture: p, exams: model.exams) }
            ForEach(question.options) { ExamOptionLine(question: question, option: $0, isPicked: false) }
            if let m = question.model { VStack(alignment: .leading, spacing: Space.xs) { Text("Model answer").type(.caption).foregroundStyle(Color.muted); Text(verbatim: m).type(.body) } }
            if let w = question.why { Text(verbatim: w).type(.detail).foregroundStyle(Color.muted) }
            if !exam.isFixed {
                PlanField(name: "Marks, from 0.5 to 100 by halves", limit: 5, text: $marks, isNumber: true).accessibilityIdentifier("question-marks")
                if exam.exam.count > 1 || exam.isDraft {
                    Button(role: .destructive) { remove() } label: { if isBusy { ProgressView() } else { Label("Take it out of the exam", systemImage: "minus.circle").type(.headline).foregroundStyle(Color.wrong) } }.frame(minHeight: Size.tap).buttonStyle(.plain).disabled(isBusy).accessibilityIdentifier("remove-question")
                } else { Text("A published exam keeps at least one question.").type(.detail).foregroundStyle(Color.muted) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            }
        }
    }
    private func remove() { isBusy = true; trouble = nil; Task { do { changed(try await desk.change(exam: exam.id, .remove(question.id))); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}
private struct ExamOptionLine: View {
    let question: CourseQuestion, option: CourseQuestion.Option, isPicked: Bool
    @Environment(AppModel.self) private var model
    var body: some View {
        let right = question.right.contains(option.id)
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: right ? "checkmark.circle.fill" : isPicked ? "xmark.circle.fill" : "circle").foregroundStyle(right ? Color.right : isPicked ? .wrong : .muted).accessibilityLabel(right ? Text("Right") : isPicked ? Text("Wrong") : Text(verbatim: ""))
            VStack(alignment: .leading, spacing: Space.xs) {
                examOption(question, option).type(right ? .headline : .body).foregroundStyle(Color.ink)
                if let p = question.optionPictures[option.id] { ExamPictureView(picture: p, exams: model.exams).frame(maxHeight: 140) }
                if isPicked { Text("Chosen by the student").type(.caption).foregroundStyle(Color.muted) }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ExamOrderSheet: View {
    let desk: ClassDesk, exam: TaughtExam, saved: (TaughtExam) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var all: [CourseQuestion]
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    init(desk: ClassDesk, exam: TaughtExam, saved: @escaping (TaughtExam) -> Void) { self.desk = desk; self.exam = exam; self.saved = saved; _all = State(initialValue: exam.questions ?? []) }
    private var isMoved: Bool { all.map(\.id) != (exam.questions ?? []).map(\.id) }
    var body: some View {
        NavigationStack {
            List {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).listRowBackground(Color.card) }
                ForEach(all) { q in
                    Text(verbatim: q.stem).type(.body).foregroundStyle(Color.ink).lineLimit(2).frame(minHeight: Size.tap).accessibilityIdentifier("sort-\(q.id)").accessibilityActions {
                        let i = all.firstIndex(of: q) ?? 0
                        if i > 0 { Button("Move up") { all.swapAt(i, i - 1) } }
                        if i < all.count - 1 { Button("Move down") { all.swapAt(i, i + 1) } }
                    }
                }
                .onMove { all.move(fromOffsets: $0, toOffset: $1) }.listRowBackground(Color.card)
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden).background(Color.paper).disabled(isBusy)
            .navigationTitle(Text("Order")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isBusy) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(isBusy || !isMoved).accessibilityIdentifier("order-save") }
            }
        }
        .interactiveDismissDisabled(isBusy || isMoved)
    }
    private func save() { isBusy = true; trouble = nil; Task { do { saved(try await desk.change(exam: exam.id, .order(all.map(\.id)))); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}

/// The tutor's own questions of the kinds an exam takes, to tick; or a new one, written here.
private struct AddExamQuestions: View {
    let desk: ClassDesk, changed: (TaughtExam) -> Void
    static let kinds: [OwnQuestion.Kind] = [.choice, .several, .trueFalse, .short]
    @State private var exam: TaughtExam
    @State private var bank = Fetched<[OwnQuestion]>()
    @State private var picked: [String] = []
    @State private var words = ""
    @State private var writes: Written?
    @State private var isOpening = false
    @State private var say = Say()
    private struct Written: Identifiable { let id = UUID(); let draft: OwnQuestionDraft }
    init(desk: ClassDesk, exam: TaughtExam, changed: @escaping (TaughtExam) -> Void) { self.desk = desk; self.changed = changed; _exam = State(initialValue: exam) }
    var body: some View {
        PlanSheet(title: "Add questions", save: "Add the chosen questions", canSave: !picked.isEmpty, isChanged: !picked.isEmpty) { changed(try await desk.add(questions: picked, toExam: exam.id)) } fields: {
            Text("Questions are copied into the exam as they are now. It takes questions with one or several right answers, true or false, and short answers.").type(.detail).foregroundStyle(Color.muted)
            Button { write() } label: { if isOpening { ProgressView() } else { Label("Write a question", systemImage: "square.and.pencil") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isOpening).accessibilityIdentifier("write-question")
            Text("It goes into this exam and stays in your own questions.").type(.detail).foregroundStyle(Color.muted)
            FetchedPart(part: bank, again: load) { all in
                let free = all.filter { !exam.taken.contains($0.id) }, shown = words.isEmpty ? free : free.filter { $0.stem.localizedStandardContains(words) }
                if free.isEmpty { EmptyCard(symbol: "tray", words: "None of your own questions fit here yet. Write one.") } else {
                    if free.count > 6 { FindField(text: $words, name: "Find a question") }
                    if shown.isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted) } else { LazyVStack(spacing: 0) { ForEach(shown) { row($0); if $0.id != shown.last?.id { RowLine(inset: 56) } } }.rows() }
                }
            }
        }
        .task { await load() }.says(say)
        .sheet(item: $writes) { w in OwnQuestionEditor(given: w.draft, kinds: Self.kinds) { q in Task { await put(q) } } }
    }
    private func row(_ q: OwnQuestion) -> some View {
        let isOn = picked.contains(q.id)
        return Button { withAnimation(Motion.quick) { if isOn { picked.removeAll { $0 == q.id } } else { picked.append(q.id) } } } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(isOn ? Color.brand : .muted).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Space.xs) { Text(verbatim: q.stem).type(.body).foregroundStyle(Color.ink).lineLimit(3).multilineTextAlignment(.leading); if let k = q.kind { Text(k.name).type(.caption).foregroundStyle(Color.muted) } }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.m).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("bank-\(q.id)")
    }
    private func load() async {
        do { let all = try await PracticeModel.shared.ask { try await $0.ownQuestions(OwnQuestionFilter(), token: $1) }; bank = .init(value: all.filter { q in q.kind.map(Self.kinds.contains) == true && q.caseID == nil && !q.isInSet && !q.isArchived }) }
        catch { bank.trouble = SignInTrouble(error, google: false) }
    }
    /// Questions stand under a subject. The one named after this course is chosen, and made when the tutor has none at all.
    private func write() {
        isOpening = true
        Task {
            do {
                exam = try await desk.exam(exam.id) // with no way out nothing is begun: an exam takes only what the server has
                let practice = PracticeModel.shared, name = desk.room.name
                await practice.loadCourses()
                if practice.courses.value != nil, practice.inUse.isEmpty {
                    var s = SubjectDraft(new: .subject, course: nil); s.name = name; let made = s
                    try await practice.ask { try await $0.save(made, token: $1) }; await practice.loadCourses()
                }
                writes = Written(draft: OwnQuestionDraft(course: practice.inUse.first { $0.name == name }?.id))
            } catch { say(error) }
            isOpening = false
        }
    }
    private func put(_ q: OwnQuestion) async {
        do { exam = try await desk.add(questions: [q.id], toExam: exam.id); changed(exam); say("Added to the exam") } catch { say(error) }
        await load()
    }
}

// MARK: Results and marking

private struct ExamResultsPage: View {
    let desk: ClassDesk, exam: String, name: String
    @Environment(AppModel.self) private var model
    @State private var part = Fetched<ExamResults>()
    @State private var opened: TaughtExamsPage.Opened?
    var body: some View {
        SmallPage(title: "Results", line: Text(verbatim: name)) {
            FetchedPart(part: part, again: load) { all in
                if all.toMark > 0 { Text("Papers to mark: \(all.toMark)").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("papers-to-mark") }
                if all.rows.isEmpty { EmptyCard(symbol: "person.2", words: "Nobody has sat this exam yet.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(all.rows) { r in
                            Button { opened = .init(id: r.id) } label: { row(r) }.buttonStyle(.plain).disabled(r.paper.isRunning).accessibilityIdentifier("result-\(r.id)")
                            if r.id != all.rows.last?.id { RowLine(inset: 72) }
                        }
                    }
                    .rows()
                }
            }
        }
        .navigationDestination(item: $opened) { MarkPaperPage(desk: desk, exam: exam, id: $0.id) }
        .refreshable { await load() }.task { await load() }.accessibilityIdentifier("exam-results-page")
    }
    private func row(_ r: TaughtSitting) -> some View {
        HStack(spacing: Space.m) {
            NameMark(name: r.student ?? "")
            VStack(alignment: .leading, spacing: 0) {
                studentName(r).type(.body).foregroundStyle(Color.ink)
                state(r).type(.detail, digits: true).foregroundStyle(r.paper.isProvisional ? Color.brand : .muted)
                if let at = r.paper.handedIn { Text(at, format: .dateTime.day().month().hour().minute().in(model.zone)).type(.caption, digits: true).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: Space.s)
            if !r.paper.isRunning {
                VStack(alignment: .trailing, spacing: 0) {
                    Text("\(Text(r.paper.score ?? 0, format: .number)) of \(Text(r.paper.marks, format: .number))").type(.headline, digits: true).foregroundStyle(Color.ink)
                    if r.isBest { Text("Counts").type(.caption).foregroundStyle(Color.muted) }
                }
                Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private func state(_ r: TaughtSitting) -> Text {
        let how = r.paper.isRunning ? Text("In progress") : r.paper.isProvisional ? Text("Waits for your marks") : Text("Marked")
        return r.paper.number > 1 ? Text("\(Text("Try \(r.paper.number)")), \(how)") : how
    }
    private func load() async { do { part = .init(value: try await desk.results(of: exam)) } catch { if let t = SignInTrouble(error, google: false) { part.trouble = t } } }
}
private func studentName(_ s: TaughtSitting) -> Text { s.student.map { Text(verbatim: $0) } ?? Text("Former member") }

private struct MarkPaperPage: View {
    let desk: ClassDesk, exam: String, id: String
    @State private var part = Fetched<TaughtSitting>()
    @State private var d: MarkDraft?
    @State private var tried = false
    @State private var isBusy = false
    @State private var say = Say()
    var body: some View {
        let paper = part.value?.paper, first = paper.map { MarkDraft($0) }, wrong = paper.flatMap { p in d?.wrong(in: p) } ?? []
        SmallPage(title: "Marks", line: part.value.map(studentName) ?? Text(verbatim: "")) {
            FetchedPart(part: part, again: load) { s in
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(Text(s.paper.score ?? 0, format: .number)) of \(Text(s.paper.marks, format: .number))").type(.title, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("paper-score")
                    (s.paper.isProvisional ? Text("Waits for your marks") : Text("Marked")).type(.detail).foregroundStyle(Color.muted)
                }
                .card()
                ForEach(Array(s.paper.questions.enumerated()), id: \.element.id) { i, q in MarkCard(paper: s.paper, question: q, number: i + 1, draft: Binding { d ?? MarkDraft(s.paper) } set: { d = $0; desk.marking[id] = $0 }, isWrong: tried && wrong.contains(q.id)) }
            }
        }
        .foot {
            if d != nil, d != first {
                VStack(spacing: Space.s) {
                    if tried, !wrong.isEmpty { Text("One mark is not right yet. Look for the red line.").type(.detail).foregroundStyle(Color.wrong).padding(Space.m).glassEffect(.regular, in: .rect(cornerRadius: Size.inner)) }
                    Button { save(wrong) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save the marks") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("save-marks")
                }
            }
        }
        .scrollDismissesKeyboard(.interactively).disabled(isBusy).task { await load() }.says(say)
    }
    private func load() async {
        do { let s = try await desk.sitting(id, of: exam); part = .init(value: s); if d == nil { d = desk.marking[id] ?? MarkDraft(s.paper) } } catch { if let t = SignInTrouble(error, google: false) { part.trouble = t } }
    }
    private func save(_ wrong: [String]) {
        tried = true; guard wrong.isEmpty, let new = d, let p = part.value?.paper else { return }
        isBusy = true
        Task { do { let s = try await desk.mark(id, from: MarkDraft(p), to: new, of: exam); part = .init(value: s); d = MarkDraft(s.paper); tried = false; say("Marks saved") } catch { say(error) }; isBusy = false }
    }
}
private struct MarkCard: View {
    let paper: CoursePaper, question: CourseQuestion, number: Int
    @Binding var draft: MarkDraft
    let isWrong: Bool
    @Environment(AppModel.self) private var model
    var body: some View {
        let answer = paper.answers[question.id], pages = paper.photos[question.id] ?? []
        VStack(alignment: .leading, spacing: Space.s) {
            HStack { Text("Question \(number)").type(.headline, digits: true).foregroundStyle(Color.ink); Spacer(); if question.kind != .written, let s = paper.given[question.id]?.score { Text("\(Text(s, format: .number)) of \(Text(question.marks, format: .number))").type(.headline, digits: true).foregroundStyle(Color.ink) } else { examMarks(question.marks).type(.detail, digits: true).foregroundStyle(Color.muted) } }
            Text(verbatim: question.stem).type(.body).foregroundStyle(Color.ink)
            if let p = question.picture { ExamPictureView(picture: p, exams: model.exams) }
            if question.kind == .written { written(answer, pages) } else {
                ForEach(question.options) { ExamOptionLine(question: question, option: $0, isPicked: answer?.selected.contains($0.id) == true) }
                if answer?.selected.isEmpty ?? true { Text("Not answered").type(.detail).foregroundStyle(Color.muted) }
            }
            PlanField(name: "Your comment (optional)", limit: 2000, text: Binding { draft.comments[question.id] ?? "" } set: { draft.comments[question.id] = $0 }, isLong: true).accessibilityIdentifier("comment-\(question.id)")
        }
        .card().accessibilityElement(children: .contain).accessibilityIdentifier("mark-\(question.id)")
    }
    @ViewBuilder private func written(_ answer: CourseAnswer?, _ pages: [AnswerPage]) -> some View {
        Text("The student's answer").type(.caption).foregroundStyle(Color.muted)
        if let t = answer?.text, !t.isEmpty { Text(verbatim: t).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) } else if pages.isEmpty { Text("Not answered").type(.body).foregroundStyle(Color.muted) }
        if !pages.isEmpty { AnswerPageRow(pages: pages) { await model.courses.page($0) } }
        if let m = question.model { VStack(alignment: .leading, spacing: Space.xs) { Text("Model answer").type(.caption).foregroundStyle(Color.muted); Text(verbatim: m).type(.body).foregroundStyle(Color.ink) }.padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.track, in: .rect(cornerRadius: Space.m)) }
        PlanField(name: "Marks, by halves", limit: 5, text: Binding { draft.scores[question.id] ?? "" } set: { draft.scores[question.id] = $0 }, isNumber: true).accessibilityIdentifier("score-\(question.id)")
        Text("From 0 to \(Text(question.marks, format: .number)), by halves").type(.detail, digits: true).foregroundStyle(isWrong ? Color.wrong : .muted)
    }
}
