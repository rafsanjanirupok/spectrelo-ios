import SpectreloCore
import SwiftUI

/// The student's own bank: every question they wrote, found by subject, kind and words.
struct OwnQuestionsPage: View {
    @State private var filter: OwnQuestionFilter
    @State private var questions = Loaded<[OwnQuestion]>()
    @State private var writes = false
    @State private var made: String?
    @State private var takes = false
    @State private var covers: CoveredStart?
    @State private var saves = false
    @Environment(AppModel.self) private var model
    init(course: String?) { _filter = State(initialValue: OwnQuestionFilter(course: course)) }

    var body: some View {
        let practice = PracticeModel.shared, shown = questions.value.map { $0.filter { filter.shows($0) } }
        SmallPage(title: "My questions", line: shown.map { Text("Questions: \($0.count)") } ?? Text("Everything you wrote, in all subjects")) {
            PocketLine()
            if practice.isMadeUp, !model.isDemo { SampleNote() }
            HStack(spacing: Space.m) {
                Image(systemName: "magnifyingglass").foregroundStyle(Color.muted).accessibilityHidden(true)
                TextField(text: $filter.words) { Text("Search your questions") }.type(.body).foregroundStyle(Color.ink).submitLabel(.search).autocorrectionDisabled().accessibilityIdentifier("own-search")
                if !filter.words.isEmpty { Button { filter.words = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Clear")) }
            }
            .padding(.leading, Space.l).padding(.trailing, Space.xs).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
            filters
            DraftsLink()
            NavigationLink { QuestionSetsPage() } label: { LinkRow(symbol: "rectangle.stack", subject: .maths, title: "Question sets") { Text("One story, several questions") } }.buttonStyle(PressStyle()).accessibilityIdentifier("own-sets")
            Button { covers = CoveredStart() } label: { LinkRow(symbol: "rectangle.dashed", subject: .biology, title: "Covered labels") { Text("Cover the labels of a picture and name them") } }.buttonStyle(PressStyle()).disabled(practice.inUse.isEmpty).accessibilityIdentifier("own-cover")
            if let t = questions.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let shown {
                if shown.isEmpty { nothing } else {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { q in
                            Button { made = q.id } label: { PracticeQuestionRow(question: q, line: line(q)) }.buttonStyle(.plain).accessibilityIdentifier("own-\(q.id)")
                            if q.id != shown.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if questions.trouble == nil { WaitingRows() }
        }
        .foot {
            VStack(spacing: Space.s) {
                PracticeUndo()
                Button { writes = true } label: { Label("Write a question", systemImage: "plus") }.buttonStyle(MainButton()).disabled(practice.inUse.isEmpty).accessibilityIdentifier("own-add")
            }
        }
        .sheet(isPresented: $writes) { OwnQuestionEditor(given: OwnQuestionDraft(course: filter.course ?? (practice.inUse.count == 1 ? practice.inUse[0].id : nil), topic: filter.topic)) { made = $0.id } }
        .navigationDestination(item: $made) { OwnQuestionPage(id: $0) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { takes = true } label: { Label("Add from a file", systemImage: "square.and.arrow.down") }.disabled(practice.inUse.isEmpty)
                    Button { saves = true } label: { Label("Save as a file", systemImage: "square.and.arrow.up") }.disabled(shown?.isEmpty != false)
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("own-files")
            }
        }
        .sheet(item: $covers) { CoveredEditor(start: $0) { Task { await load() } } }
        .sheet(isPresented: $takes) { DeckInSheet(course: filter.course, topic: filter.topic) }
        .sheet(isPresented: $saves) { DeckOutSheet(filter: filter) }
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { practice.follow(model); await practice.loadCourses() }
        .task(id: filter.course) { practice.follow(model); await practice.loadTopics(of: filter.course) }
        .task(id: "\(LearningModel.key(model)) \(practice.changes) \(asked)") {
            if !filter.words.isEmpty { do { try await Task.sleep(for: .milliseconds(300)) } catch { return } } // not at every letter
            await load()
        }
    }
    /// The kind is sorted out on the phone, so it asks for nothing new.
    private var asked: String { [filter.course ?? "", filter.topic ?? "", filter.status.rawValue, filter.onlyFlagged ? "1" : "", filter.words].joined(separator: "|") }
    private func line(_ q: OwnQuestion) -> Text {
        let place = [q.course?.name, q.topic?.name].compactMap { $0 }.joined(separator: " · "), kind = q.kind.map { Text($0.name) } ?? Text("Question")
        let state: Text? = q.isRetired ? Text("Taken out") : q.isArchived ? Text("Put away") : nil
        return state.map { Text("\($0), \(kind)") } ?? (place.isEmpty ? kind : Text("\(kind), \(place)"))
    }
    private var filters: some View {
        let practice = PracticeModel.shared, topics = filter.course.flatMap { practice.topics[$0] } ?? []
        return ScrollView(.horizontal) {
            HStack(spacing: Space.s) {
                chip(practice.inUse.first { $0.id == filter.course }.map { Text(verbatim: $0.name) } ?? Text("All subjects"), filter.course != nil) {
                    Picker(selection: Binding { filter.course } set: { filter.course = $0; filter.topic = nil }) { Text("All subjects").tag(String?.none); ForEach(practice.inUse) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") }
                }
                .accessibilityIdentifier("own-course")
                if !topics.isEmpty {
                    chip(topics.first { $0.id == filter.topic }.map { Text(verbatim: $0.name) } ?? Text("All chapters"), filter.topic != nil) {
                        Picker(selection: $filter.topic) { Text("All chapters").tag(String?.none); ForEach(topics, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") }
                    }
                }
                chip(filter.kind.map { Text($0.name) } ?? Text("All kinds"), filter.kind != nil) {
                    Picker(selection: $filter.kind) { Text("All kinds").tag(OwnQuestion.Kind?.none); ForEach(OwnQuestion.Kind.allCases, id: \.self) { Text($0.name).tag(OwnQuestion.Kind?.some($0)) } } label: { Text("Kind") }
                }
                .accessibilityIdentifier("own-kind")
                chip(Text(name(filter.status)), filter.status != .active) {
                    Picker(selection: $filter.status) { ForEach(OwnQuestionFilter.Status.allCases, id: \.self) { Text(name($0)).tag($0) } } label: { Text("State") }
                }
                Choice(text: Text("Flagged"), isOn: filter.onlyFlagged) { filter.onlyFlagged.toggle() }.accessibilityIdentifier("own-flagged")
            }
        }
        .scrollIndicators(.hidden).scrollClipDisabled()
    }
    private func chip(_ text: Text, _ on: Bool, @ViewBuilder _ choices: () -> some View) -> some View {
        Menu(content: choices) { HStack(spacing: Space.xs) { text.type(.headline); Image(systemName: "chevron.down").font(.caption.bold()).accessibilityHidden(true) }.foregroundStyle(on ? Color.onBrand : .ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(on ? Color.brand : .card, in: .capsule).contentShape(.capsule) }
    }
    private func name(_ s: OwnQuestionFilter.Status) -> LocalizedStringResource { switch s { case .active: "In use"; case .retired: "Taken out"; case .all: "All states" } }
    @ViewBuilder private var nothing: some View {
        if !filter.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No question fits. Try another subject, kind or word.") }
        else if PracticeModel.shared.inUse.isEmpty { EmptyCard(symbol: "tray", words: "Add a subject first, then write questions for it.") }
        else {
            EmptyCard(symbol: "tray", words: "You have no questions yet. Write the first one, or begin with checked ones.")
            NavigationLink { FirstQuestionsPage(course: nil) } label: { Text("My first questions") }.buttonStyle(MainButton(fill: .card, text: .ink))
        }
    }
    private func load() async {
        let practice = PracticeModel.shared, f = filter; practice.follow(model)
        do { questions.take(try await practice.ask { try await $0.ownQuestions(f, token: $1) }) } catch { questions.fail(error) }
    }
}

/// What was deleted last can be taken back from here.
struct PracticeUndo: View {
    @State private var trouble: SignInTrouble?
    var body: some View {
        let practice = PracticeModel.shared
        if let q = practice.deleted {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.m) {
                    Text("Deleted: \(Text(verbatim: String(q.line.prefix(60))))").type(.detail).foregroundStyle(Color.ink).lineLimit(2); Spacer(minLength: 0)
                    Button { trouble = nil; Task { do { try await practice.takeBack() } catch { trouble = SignInTrouble(error, google: false) } } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("own-undo")
                    Button { practice.forgetDeleted() } label: { Image(systemName: "xmark").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Close"))
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).padding(.bottom, Space.s) }
            }
            .buttonStyle(.plain).padding(.leading, Space.l).padding(.trailing, Space.xs).padding(.vertical, Space.xs).glassEffect(in: .rect(cornerRadius: Size.panel))
        }
    }
}

// MARK: One question

struct OwnQuestionPage: View {
    let id: String
    @State private var question = Loaded<OwnQuestion>()
    @State private var trouble: SignInTrouble?
    @State private var draft: OwnQuestionDraft?
    @State private var covers: CoveredStart?
    @State private var asksOut = false
    @State private var tells = false
    @State private var isBusy = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SmallPage(title: "Question", line: question.value.map { line($0) } ?? Text("My questions")) {
            if let t = question.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let q = question.value { content(q) } else if question.trouble == nil { WaitingRows() }
        }
        .toolbar {
            if let q = question.value {
                Button { Task { await flag(q) } } label: { Image(systemName: q.flaggedAt == nil ? "flag" : "flag.fill") }.accessibilityLabel(q.flaggedAt == nil ? Text("Flag for later") : Text("Remove the flag")).accessibilityIdentifier("own-flag")
                Menu {
                    Button("What is wrong with it?", systemImage: "exclamationmark.bubble") { tells = true }.accessibilityIdentifier("own-wrong")
                    if q.isRetired { Button("Take it in again", systemImage: "arrow.uturn.backward") { step(.reinstate) } } else { Button("Take it out", systemImage: "nosign") { asksOut = true } }
                    if q.isArchived { Button("Bring it back to the list", systemImage: "tray.and.arrow.up") { step(.unarchive) } } else { Button("Put it away", systemImage: "archivebox") { step(.archive) } }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(q) }
                } label: { Image(systemName: "ellipsis") }.disabled(isBusy).accessibilityLabel(Text("More")).accessibilityIdentifier("own-more")
            }
        }
        .foot {
            if let q = question.value {
                HStack(spacing: Space.s) {
                    if q.canEdit { Button { draft = OwnQuestionDraft(q) } label: { Text("Edit") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("own-edit") }
                    if let s = q.coveredSet { Button { covers = CoveredStart(set: s) } label: { Text("Edit the picture") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("own-covers") }
                    if !q.isRetired, !q.isArchived { NavigationLink { PracticeSessionPage(.new(PracticeSetup(count: 1, questions: [q.id]))) } label: { Text("Practise it") }.buttonStyle(MainButton()).accessibilityIdentifier("own-practise") }
                }
            }
        }
        .sheet(isPresented: $tells) { WhatIsWrongSheet(question: id) { await load() } }
        .sheet(item: $covers) { CoveredEditor(start: $0) { Task { await load() } } }
        .confirmationDialog("Take this question out?", isPresented: $asksOut, titleVisibility: .visible) { Button("Take it out", role: .destructive) { step(.retire) } } message: { Text("For a question that is wrong or out of date. Its answers leave all your numbers. You can take it in again later.") }
        .sheet(isPresented: Binding { draft != nil } set: { if !$0 { draft = nil } }) { if let d = draft { OwnQuestionEditor(given: d, old: question.value) { question.take($0) } } }
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { await load() }
    }
    private func line(_ q: OwnQuestion) -> Text { let t = [q.course?.name, q.topic?.name].compactMap { $0 }.joined(separator: " · "); return t.isEmpty ? Text("My questions") : Text(verbatim: t) }
    @ViewBuilder private func content(_ q: OwnQuestion) -> some View {
        if q.isRetired { Label("Taken out. It is not asked and counts for nothing.", systemImage: "nosign").type(.detail).foregroundStyle(Color.muted) }
        if q.isArchived { Label("Put away. It does not stand in your list.", systemImage: "archivebox").type(.detail).foregroundStyle(Color.muted) }
        PracticeStem(question: q, isOpen: true)
        if !q.options.isEmpty {
            VStack(spacing: 0) {
                ForEach(q.options) { o in
                    let isRight = q.key.right?.contains(o.id) == true
                    HStack(spacing: Space.m) {
                        Image(systemName: isRight ? "checkmark.circle.fill" : "circle").foregroundStyle(isRight ? Color.right : .muted).accessibilityLabel(isRight ? Text("Right") : Text("Not right"))
                        VStack(alignment: .leading, spacing: Space.s) { practiceOption(q, o).type(.body).foregroundStyle(Color.ink); if let p = q.optionPictures[o.id] { ExamPictureView(picture: p, exams: model.exams).frame(maxHeight: 140) } }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
                    if o.id != q.options.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
        if let s = q.key.sum, let a = s.answer { part("Right answer", [OwnNumberText.of(a, model.language), s.unit].compactMap { $0 }.joined(separator: " ")) }
        ForEach(q.key.parts ?? q.parts) { p in
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline, spacing: Space.m) { Text(verbatim: "(\(p.id)) \(p.prompt)").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0); Text("Marks: \(Text(p.marks, format: .number))").type(.caption, digits: true).foregroundStyle(Color.muted) }
                ForEach(Array(p.points.enumerated()), id: \.offset) { _, x in Label { Text(verbatim: x) } icon: { Image(systemName: "checkmark") }.type(.body).foregroundStyle(Color.ink) }
                if let m = p.model, !m.isEmpty { Text(verbatim: m).type(.body).foregroundStyle(Color.muted) }
            }
            .card()
        }
        if let m = q.key.model, !m.isEmpty, q.kind != .blanks { part(q.kind == .card ? "Back of the card" : "Model answer", m) }
        if let e = q.key.explanation, !e.isEmpty { part("Explanation", e) }
        if let p = q.key.picture { ExamPictureView(picture: p, exams: model.exams) }
        if let m = q.key.mnemonic, !m.isEmpty { part("To remember it", m) }
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Times answered: \(q.attempts)")
            if let d = q.difficulty { Text("Difficulty \(d) of 5") }
            if !q.tags.isEmpty { Text("Tags: \(tags(q))") }
            if !q.papers.isEmpty { Text("Asked in: \(papers(q))") }
            if !q.canEdit, q.coveredSet == nil { if q.isInSet { Text("Change it with its set, under “Question sets”.") } else { Text("This question cannot be changed in the app yet.") } }
        }
        .type(.detail, digits: true).foregroundStyle(Color.muted)
        ReferencesPart(target: .questions, thing: q.id)
    }
    private func tags(_ q: OwnQuestion) -> String { q.tags.joined(separator: ", ") }
    private func papers(_ q: OwnQuestion) -> String { q.papers.map { $0.label + " " + String($0.year) }.joined(separator: ", ") }
    private func part(_ name: LocalizedStringResource, _ words: String) -> some View { VStack(alignment: .leading, spacing: Space.xs) { Text(name).type(.caption).foregroundStyle(Color.muted); Text(verbatim: words).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }.card() }
    private func load() async {
        let practice = PracticeModel.shared, id = id; practice.follow(model)
        do { question.take(try await practice.ask { try await $0.ownQuestion(id, token: $1) }) } catch { question.fail(error) }
    }
    private func flag(_ q: OwnQuestion) async {
        trouble = nil; let on = q.flaggedAt == nil; var new = q; new.flaggedAt = on ? "now" : nil; question.take(new)
        do { new.flaggedAt = try await PracticeModel.shared.ask { try await $0.flag(q.id, on, token: $1) }; question.take(new); PracticeModel.shared.changed() } catch { question.take(q); trouble = SignInTrouble(error, google: false) }
    }
    private func step(_ s: API.QuestionStep) {
        isBusy = true; trouble = nil; let id = id
        Task { do { try await PracticeModel.shared.ask { try await $0.stepQuestion(id, s, token: $1) }; PracticeModel.shared.changed(); await load() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    /// The list behind this page offers to take it back.
    private func delete(_ q: OwnQuestion) {
        isBusy = true; trouble = nil
        Task { do { try await PracticeModel.shared.delete(q); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The student's own question has a fault: the way to put it right.
struct WhatIsWrongSheet: View {
    enum Fault: String, CaseIterable { case key, unclear, old, twice
        var name: LocalizedStringResource { switch self { case .key: "The right answer is wrong"; case .unclear: "The words are not clear"; case .old: "It is out of date"; case .twice: "It is there twice" } }
        var isCorrected: Bool { self == .key || self == .unclear }
        var help: LocalizedStringResource {
            switch self {
            case .key: "Correct the answer, then switch on “The old answer was wrong”. What you answered before is marked anew."
            case .unclear: "Write it in better words. What you answered before stays as it was."
            case .old, .twice: "Take it out. Its answers leave your numbers, and you can take it in again later."
            }
        }
    }
    let question: String, changed: () async -> Void
    @State private var now: OwnQuestion?
    @State private var fault: Fault?
    @State private var draft: OwnQuestionDraft?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "What is wrong with it?", line: Text("It is your own question. Nothing is sent to anyone.")) {
                VStack(spacing: Space.s) { ForEach(Fault.allCases, id: \.self) { row($0) } }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if let f = fault, let q = now {
                    if f.isCorrected {
                        if q.canEdit { Button { draft = OwnQuestionDraft(q) } label: { Text("Correct it") }.buttonStyle(MainButton()).accessibilityIdentifier("wrong-edit") } else { Text("This question cannot be changed in the app yet.").type(.detail).foregroundStyle(Color.muted) }
                    } else if q.isRetired { Text("This question is taken out already.").type(.detail).foregroundStyle(Color.muted) }
                    else { Button { takeOut() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Take it out") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("wrong-out") }
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
        .sheet(isPresented: Binding { draft != nil } set: { if !$0 { draft = nil } }) { if let d = draft { OwnQuestionEditor(given: d, old: now) { new in now = new; Task { await changed(); dismiss() } } } }
        .task { do { now = try await PracticeModel.shared.ask { try await $0.ownQuestion(question, token: $1) } } catch { trouble = SignInTrouble(error, google: false) } }
    }
    private func row(_ f: Fault) -> some View {
        let isOn = fault == f
        return Button { withAnimation(Motion.quick) { fault = f } } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Image(systemName: isOn ? "largecircle.fill.circle" : "circle").foregroundStyle(isOn ? Color.brand : .muted)
                VStack(alignment: .leading, spacing: Space.xs) { Text(f.name).type(.headline).foregroundStyle(Color.ink); if isOn { Text(f.help).type(.detail).foregroundStyle(Color.muted) } }.multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: Size.tap).card(Space.m).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("wrong-\(f.rawValue)")
    }
    private func takeOut() {
        isBusy = true; trouble = nil
        Task {
            do { try await PracticeModel.shared.ask { try await $0.stepQuestion(question, .retire, token: $1) }; PracticeModel.shared.changed(); await changed(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

enum OwnNumberText {
    /// A small answer keeps all its places: 0.0005 stays 0.0005.
    static func of(_ d: Double, _ l: AppLanguage) -> String { d.formatted(.number.precision(.significantDigits(1...10)).grouping(.never).locale(l.locale)) }
}

// MARK: Writing one

/// Writes or changes a question. What is typed stays on the phone until the server has it, also when this is closed.
struct OwnQuestionEditor: View {
    let given: OwnQuestionDraft, old: OwnQuestion?, saved: (OwnQuestion) -> Void
    /// An exam of a course takes only some.
    let kinds: [OwnQuestion.Kind]
    @State private var draft: OwnQuestionDraft
    @State private var isOld: Bool
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var tag = ""
    @State private var paper = ""
    @State private var year = ""
    @State private var showsMore = false
    @Environment(\.dismiss) private var dismiss

    init(given: OwnQuestionDraft, old: OwnQuestion? = nil, kinds: [OwnQuestion.Kind] = OwnQuestion.Kind.typed, saved: @escaping (OwnQuestion) -> Void) {
        self.given = given; self.old = old; self.kinds = kinds; self.saved = saved
        let kept = PracticeModel.shared.draft(at: given.place).flatMap { old != nil || kinds.contains($0.kind) ? $0 : nil }
        _draft = State(initialValue: kept ?? given); _isOld = State(initialValue: kept != nil && kept != given)
    }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    if isOld { HStack(spacing: Space.m) { Text("What you wrote before is still here.").type(.detail).foregroundStyle(Color.muted); Spacer(minLength: 0); Button { draft = given; isOld = false } label: { Text("Start over").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) } }
                    place
                    PracticeText(title: stemName, text: limited($draft.stem, 5000), lines: 2...12).accessibilityIdentifier("edit-stem")
                    if draft.kind != .compared { QuestionPicturePart(draft: $draft, place: .question) }
                    answer
                    more
                    if let old, draft.changesKey(of: old) {
                        Toggle(isOn: $draft.corrects) { VStack(alignment: .leading, spacing: 0) { Text("The old answer was wrong").type(.headline).foregroundStyle(Color.ink); Text("What you answered before is marked again with the new answer.").type(.detail).foregroundStyle(Color.muted) } }.card()
                    }
                    if let f = draft.fault, !f.isQuiet { words(f).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("edit-fault") }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                }
                .disabled(isBusy).page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text(given.id == nil ? "New question" : "Edit the question")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.disabled(isBusy).accessibilityLabel(Text("Close")).accessibilityIdentifier("edit-close") }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { if isBusy { ProgressView() } else { Text("Save") } }.disabled(isBusy || draft.fault != nil).accessibilityIdentifier("edit-save") }
            }
        }
        .onChange(of: draft) { PracticeModel.shared.keep(draft == given ? nil : draft, at: given.place) }
        .task(id: draft.course) { await PracticeModel.shared.loadTopics(of: draft.course) }
        .interactiveDismissDisabled(isBusy)
    }

    @ViewBuilder private var place: some View {
        if draft.id == nil { PracticeCoursePick(course: Binding { draft.course } set: { draft.course = $0; draft.topic = nil }) }
        let topics = draft.course.flatMap { PracticeModel.shared.topics[$0] } ?? []
        if !topics.isEmpty {
            choice("Chapter", topics.first { $0.id == draft.topic }.map { Text(verbatim: $0.name) } ?? Text("No chapter")) {
                Picker(selection: $draft.topic) { Text("No chapter").tag(String?.none); ForEach(topics, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") }
            }
        }
        // A question that is saved keeps its kind: the server changes only its words.
        if draft.id != nil { Text(draft.kind.name).type(.headline).foregroundStyle(Color.ink) } else { choice("Kind", Text(draft.kind.name)) {
            Picker(selection: Binding { draft.kind } set: { draft.setKind($0) }) { ForEach(kinds, id: \.self) { Text($0.name).tag($0) } } label: { Text("Kind") }
        }
        .accessibilityIdentifier("edit-kind") }
        Text(hint).type(.detail).foregroundStyle(Color.muted)
    }
    private var stemName: LocalizedStringResource { switch draft.kind { case .card: "Front of the card"; case .trueFalse: "Statement"; case .blanks: "Sentence with blanks"; case .written: "What it is about"; default: "Question" } }
    private var hint: LocalizedStringResource {
        switch draft.kind {
        case .choice: "One answer is right. It is marked for you."; case .several: "More than one answer is right. Partly right earns half."; case .trueFalse: "One statement that is true or false."
        case .card: "A front and a back. You say yourself how well you remembered it."; case .short: "You write an answer and compare it with the model answer."; case .sum: "A number with its unit. It is marked for you."
        case .blanks: "The words you hide open together, then you say how well you remembered them."; case .statements: "One question with several statements, each true or false."; case .compared: "Two pictures and one question about them, for example before and after."; default: "Parts with marks, and the points an examiner looks for. You write, then tick what you had."
        }
    }

    @ViewBuilder private var answer: some View {
        switch draft.kind {
        case .choice, .several, .statements: OwnOptionsEditor(draft: $draft)
        case .trueFalse:
            HStack(spacing: Space.s) { ForEach(["true", "false"], id: \.self) { v in Choice(text: v == "true" ? Text("True") : Text("False"), isOn: draft.right == [v]) { draft.mark(v) }.accessibilityIdentifier("edit-\(v)") } }
        case .card: PracticeText(title: "Back of the card", text: limited($draft.model, 5000), lines: 2...12).accessibilityIdentifier("edit-model")
        case .short: PracticeText(title: "Model answer", text: limited($draft.model, 5000), lines: 2...12).accessibilityIdentifier("edit-model")
        case .blanks:
            VStack(alignment: .leading, spacing: Space.s) {
                Text(verbatim: "{{c1::…}}   {{c2::…::…}}").type(.headline).foregroundStyle(Color.ink).environment(\.layoutDirection, .leftToRight)
                Text("Write each hidden word like the first sample. After two more colons you can give a hint, as in the second.").type(.detail).foregroundStyle(Color.muted)
                Button { draft.addBlank() } label: { Text("Add a blank") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("edit-blank")
            }
        case .sum:
            HStack(alignment: .bottom, spacing: Space.m) { field("Right answer", $draft.answer, 60, id: "edit-answer"); field("Unit (optional)", $draft.unit, 30, keys: .default, id: "edit-unit") }
            field("Counts as right within (optional)", $draft.tolerance, 20, id: "edit-tolerance")
            Picker(selection: $draft.isPercent) { Text("In the unit").tag(false); Text("In percent").tag(true) } label: { Text("Counts as right within (optional)") }.pickerStyle(.segmented)
        case .written: OwnPartsEditor(draft: $draft)
        case .compared: ComparedPart(draft: $draft)
        default: EmptyView()
        }
    }

    /// What a question can do without, behind one press.
    @ViewBuilder private var more: some View {
        PracticeText(title: "Explanation (optional)", text: limited($draft.explanation, 10_000), lines: 2...12)
        if draft.kind != .compared { QuestionPicturePart(draft: $draft, place: .explanation) }
        Button { withAnimation(Motion.settle) { showsMore.toggle() } } label: { HStack { Text("More details").type(.headline).foregroundStyle(Color.brand); Spacer(minLength: 0); Image(systemName: showsMore ? "chevron.up" : "chevron.down").font(.footnote.bold()).foregroundStyle(Color.brand).accessibilityHidden(true) }.frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("edit-more")
        if showsMore {
            PracticeText(title: "To remember it (optional)", text: limited($draft.mnemonic, 1000), lines: 1...6)
            Text("How hard").type(.detail).foregroundStyle(Color.muted)
            FlowRow(spacing: Space.s) { ForEach(1...5, id: \.self) { n in Choice(text: Text(n, format: .number), isOn: draft.difficulty == n) { draft.difficulty = draft.difficulty == n ? nil : n }.accessibilityLabel(Text("Difficulty \(n) of 5")) } }
            Text("Tags").type(.detail).foregroundStyle(Color.muted)
            if !draft.tags.isEmpty { FlowRow(spacing: Space.s) { ForEach(draft.tags, id: \.self) { t in gone(Text(verbatim: t)) { draft.tags.removeAll { $0 == t } } } } }
            HintsPart(draft: $draft)
            if draft.tags.count < OwnQuestionDraft.mostTags { HStack(alignment: .bottom, spacing: Space.s) { field("New tag", $tag, 40, keys: .default, id: "edit-tag"); plus(tag) { let t = tag.trimmingCharacters(in: .whitespacesAndNewlines); if !draft.tags.contains(t) { draft.tags.append(t) }; tag = "" } } }
            Text("Asked in these exams").type(.detail).foregroundStyle(Color.muted)
            if !draft.papers.isEmpty { FlowRow(spacing: Space.s) { ForEach(draft.papers, id: \.self) { p in gone(Text(verbatim: "\(p.label) \(String(p.year))")) { draft.papers.removeAll { $0 == p } } } } }
            if draft.papers.count < OwnQuestionDraft.mostPapers {
                HStack(alignment: .bottom, spacing: Space.s) {
                    field("Exam", $paper, 80, keys: .default, id: "edit-paper"); field("Year", $year, 4, id: "edit-year").frame(maxWidth: 96)
                    plus(paper, isReady: paperYear != nil) { if let y = paperYear { let p = OwnQuestion.Paper(label: paper.trimmingCharacters(in: .whitespacesAndNewlines), year: y); if !draft.papers.contains(p) { draft.papers.append(p) }; paper = ""; year = "" } }
                }
            }
        }
    }
    private var paperYear: Int? { OwnNumber.read(year).flatMap { Int(exactly: $0) }.flatMap { (1990...2100).contains($0) ? $0 : nil } }
    private func gone(_ words: Text, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { HStack(spacing: Space.s) { words.type(.detail); Image(systemName: "xmark").font(.caption.bold()).accessibilityHidden(true) }.foregroundStyle(Color.ink).padding(.horizontal, Space.m).frame(minHeight: Size.tap).background(Color.card, in: .capsule).contentShape(.capsule) }.buttonStyle(PressStyle()).accessibilityHint(Text("Takes it away"))
    }
    private func plus(_ words: String, isReady: Bool = true, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: "plus").font(.headline).foregroundStyle(Color.onBrand).frame(width: 56, height: 56).background(Color.brand, in: .circle).contentShape(.circle) }
            .buttonStyle(PressStyle()).disabled(!isReady || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityLabel(Text("Add"))
    }
    private func field(_ name: LocalizedStringResource, _ text: Binding<String>, _ most: Int, keys: UIKeyboardType = .numbersAndPunctuation, id: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: limited(text, most)) { Text(name) }.type(.body).foregroundStyle(Color.ink).keyboardType(keys).padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier(id)
        }
    }
    private func choice(_ name: LocalizedStringResource, _ now: Text, @ViewBuilder _ choices: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            Menu(content: choices) { HStack(spacing: Space.m) { now.type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }.padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect) }
        }
    }
    private func words(_ f: OwnQuestionDraft.Fault) -> Text {
        switch f {
        case .noCourse, .noWords, .noAnswer, .noPrompt: Text("Something is still missing.")
        case .fewOptions: Text(draft.kind == .statements ? "Write at least two statements." : "Write at least two answers to choose from.")
        case .noRight: Text(draft.kind == .compared && draft.compared.differs ? "Something is still missing." : "Mark the right answer.")
        case .noPictures: Text("Choose both pictures.")
        case .blanks(let b): switch b { case .noBlank: Text("Hide at least one word."); case .empty: Text("Every blank needs its word."); case .unbalanced: Text("The braces do not match. Write each blank like the sample."); case .tooMany: Text("No more than 20 blanks fit in one card.") }
        case .notANumber: Text("The answer must be a number, for example 12.5.")
        case .unclearNumber: Text("A number like 1,500 can mean two things. Write 1500 or 1.5.")
        case .badTolerance: Text("The difference must be a number, 0 or more.")
        case .badMarks: Text("Each part has marks from 1 to 50.")
        case .noPoints: Text("Each part needs 1 to 12 points, one on each line.")
        case .badMinutes: Text("The time is 1 to 180 minutes, or empty.")
        }
    }
    private func send() {
        isBusy = true; trouble = nil; var d = draft; if let old, !d.changesKey(of: old) { d.corrects = false }
        Task { do { let q = try await PracticeModel.shared.save(d); dismiss(); saved(q) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The server's own limits, kept while typing.
private func limited(_ b: Binding<String>, _ n: Int) -> Binding<String> { Binding { b.wrappedValue } set: { b.wrappedValue = $0.count > n ? String($0.prefix(n)) : $0 } }

struct OwnOptionsEditor: View {
    @Binding var draft: OwnQuestionDraft
    var hasPictures = true
    var body: some View {
        let isStatements = draft.kind == .statements
        VStack(alignment: .leading, spacing: Space.s) {
            Text(isStatements ? "Tick every statement that is true. Empty lines are left out." : draft.kind == .choice ? "Tick the one right answer. Empty lines are left out." : "Tick every right answer. Empty lines are left out.").type(.detail).foregroundStyle(Color.muted)
            ForEach(draft.options) { o in
                let on = draft.right.contains(o.id), n = (draft.options.firstIndex { $0.id == o.id } ?? 0) + 1
                HStack(spacing: Space.s) {
                    Button { withAnimation(Motion.quick) { draft.mark(o.id) } } label: { Image(systemName: draft.kind == .choice ? on ? "largecircle.fill.circle" : "circle" : on ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(on ? Color.right : .muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .accessibilityLabel(isStatements ? Text("Statement \(n) is true") : Text("Answer \(n) is right")).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("edit-right-\(o.id)")
                    TextField(text: limited(text(o.id), 1000), axis: .vertical) { isStatements ? Text("Statement \(n)") : Text("Answer \(n)") }.type(.body).foregroundStyle(Color.ink).lineLimit(1...5).accessibilityIdentifier("edit-option-\(o.id)")
                    if draft.options.count > 2 { Button { withAnimation(Motion.quick) { draft.removeOption(o.id) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Take away line \(n)")) }
                }
                .buttonStyle(.plain).padding(.vertical, Space.xs).padding(.horizontal, Space.xs).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
                // A picture goes with words: a line without words is left out, and its picture with it.
                if hasPictures, draft.picture(at: .option(o.id)) != nil || !o.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { QuestionPicturePart(draft: $draft, place: .option(o.id)).padding(.leading, Space.l) }
            }
            if draft.options.count < 8 { Button { withAnimation(Motion.quick) { draft.addOption() } } label: { Label("Add a line", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("edit-add-option") }
            if isStatements {
                Text("Marks off for a wrong statement").type(.detail).foregroundStyle(Color.muted)
                Picker(selection: $draft.penalty) { ForEach(OwnQuestionDraft.penalties, id: \.self) { Text($0, format: .number).tag($0) } } label: { Text("Marks off for a wrong statement") }.pickerStyle(.segmented)
            }
        }
    }
    private func text(_ id: String) -> Binding<String> { Binding { draft.options.first { $0.id == id }?.text ?? "" } set: { t in if let i = draft.options.firstIndex(where: { $0.id == id }) { draft.options[i].text = t } } }
}

private struct OwnPartsEditor: View {
    @Binding var draft: OwnQuestionDraft
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(draft.parts.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack {
                        Text("Part \(OwnQuestionDraft.letters[min(i, 7)])").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                        if draft.parts.count > 1 { Button { withAnimation(Motion.quick) { _ = draft.parts.remove(at: i) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Take away this part")) }
                    }
                    PracticeText(title: "What is asked", text: limited(part(i, \.prompt), 2000), lines: 1...8).accessibilityIdentifier("edit-prompt-\(i)")
                    PracticeText(title: "Marks", text: limited(part(i, \.marks), 4), lines: 1...1)
                    PracticeText(title: "Points, one on each line", text: part(i, \.points), lines: 2...12).accessibilityIdentifier("edit-points-\(i)")
                    PracticeText(title: "Model answer (optional)", text: limited(part(i, \.model), 5000), lines: 1...10)
                }
                .padding(.bottom, Space.s)
            }
            if draft.parts.count < OwnQuestionDraft.mostParts { Button { withAnimation(Motion.quick) { draft.parts.append(.init()) } } label: { Label("Add a part", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)) }
            PracticeText(title: "Time in minutes (optional)", text: limited($draft.minutes, 4), lines: 1...1)
        }
    }
    /// Safe also in the moment a part is taken away.
    private func part(_ i: Int, _ k: WritableKeyPath<OwnQuestionDraft.PartDraft, String>) -> Binding<String> { Binding { draft.parts.indices.contains(i) ? draft.parts[i][keyPath: k] : "" } set: { if draft.parts.indices.contains(i) { draft.parts[i][keyPath: k] = $0 } } }
}
