import SpectreloCore
import SwiftUI

/// Sets of the own bank: one story with several questions, or one list of answers for many.
struct QuestionSetsPage: View {
    private struct Writes: Identifiable { let id = UUID(); let draft: QuestionSetDraft; let old: QuestionSet? }
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[QuestionSet]>()
    @State private var writes: Writes?
    @State private var opening: String?
    @State private var gone: QuestionSet?
    @State private var say = Say()
    var body: some View {
        let practice = PracticeModel.shared
        SmallPage(title: "Question sets", line: Text("Several questions about one story, or one list of answers for many questions.")) {
            Text("Write made-up stories. Leave out real people's names and details.").type(.detail).foregroundStyle(Color.muted)
            HStack(spacing: Space.s) {
                Button { begin(.story) } label: { Label("New story", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("set-story")
                Button { begin(.matching) } label: { Label("New matching set", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("set-matching")
            }
            .disabled(practice.inUse.isEmpty)
            if practice.courses.value != nil, practice.inUse.isEmpty { EmptyCard(symbol: "tray", words: "Add a subject first, then write questions for it.") }
            if let gone {
                HStack(spacing: Space.m) {
                    Text("“\(Text(verbatim: gone.title))” is in the trash").type(.detail).foregroundStyle(Color.ink); Spacer(minLength: 0)
                    Button { Task { do { try await practice.ask { try await $0.restore(set: gone.id, token: $1) }; withAnimation(Motion.settle) { self.gone = nil }; practice.changed(); await load() } catch { say(error) } } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("set-undo")
                }
                .card(Space.m)
            }
            if let v = all.value {
                if v.isEmpty { EmptyCard(symbol: "rectangle.stack", words: "No sets yet. In a story, every question is about the same text. In a matching set, all questions share one list of answers.") }
                ForEach(v) { s in row(s) }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
        }
        .task { practice.follow(model); await practice.loadCourses(); await load() }.refreshable { await load() }.says(say)
        .sheet(item: $writes) { w in QuestionSetEditor(given: w.draft, old: w.old) { practice.changed(); say("Saved"); Task { await load() } } }
    }
    private func begin(_ k: QuestionSet.Kind) { let c = PracticeModel.shared.inUse; writes = .init(draft: QuestionSetDraft(k, course: c.count == 1 ? c[0].id : nil), old: nil) }
    private func load() async { do { all.take(try await PracticeModel.shared.ask { try await $0.questionSets(token: $1) }) } catch { all.fail(error) } }
    private func row(_ s: QuestionSet) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            Button { open(s) } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: s.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2)
                    Text(verbatim: s.stem).type(.detail).foregroundStyle(Color.muted).lineLimit(2)
                    HStack(spacing: Space.s) { Text(s.kind == .story ? "Story" : "Matching set"); Text("Questions: \(s.count)"); if let c = s.course { Text(verbatim: c.name).lineLimit(1) } }.type(.caption, digits: true).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).disabled(opening != nil).accessibilityIdentifier("set-\(s.id)")
            if opening == s.id { ProgressView().frame(width: Size.tap, height: Size.tap) } else {
                Menu {
                    Button { open(s) } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) { delete(s) } label: { Label("Move to the trash", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for \(Text(verbatim: s.title))")).accessibilityIdentifier("set-more-\(s.id)")
            }
        }
        .card(Space.m)
    }
    private func open(_ s: QuestionSet) {
        opening = s.id
        Task { do { let whole = try await PracticeModel.shared.ask { try await $0.questionSet(s.id, token: $1) }; writes = .init(draft: QuestionSetDraft(whole), old: whole) } catch { say(error) }; opening = nil }
    }
    private func delete(_ s: QuestionSet) {
        Task { do { try await PracticeModel.shared.ask { try await $0.delete(set: s.id, token: $1) }; PracticeModel.shared.changed(); withAnimation(Motion.settle) { gone = s; all.value?.removeAll { $0.id == s.id } } } catch { say(error) } }
    }
}

private struct QuestionSetEditor: View {
    let given: QuestionSetDraft, old: QuestionSet?, saved: () -> Void
    @State private var draft: QuestionSetDraft
    @State private var isBusy = false
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    init(given: QuestionSetDraft, old: QuestionSet?, saved: @escaping () -> Void) { self.given = given; self.old = old; self.saved = saved; _draft = State(initialValue: given) }
    private var isStory: Bool { draft.kind == .story }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    PlanField(name: "Title", limit: 160, text: $draft.title).accessibilityIdentifier("set-title")
                    if draft.id == nil { PracticeCoursePick(course: Binding { draft.course } set: { draft.course = $0; draft.topic = nil }) }
                    let topics = draft.course.flatMap { PracticeModel.shared.topics[$0] } ?? []
                    if !topics.isEmpty { PlanLine(name: "Chapter") { Picker(selection: $draft.topic) { Text("No chapter").tag(String?.none); ForEach(topics, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") } } }
                    PracticeText(title: isStory ? "The story, shown above every question" : "Theme or instruction, shown above every question", text: $draft.stem, lines: 3...14).accessibilityIdentifier("set-stem")
                    if !isStory { shared }
                    SectionTitle(title: "Questions")
                    ForEach($draft.items) { $item in part($item) }
                    if draft.canAdd { Button { withAnimation(Motion.settle) { draft.add() } } label: { Label("Add a question", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("set-add") }
                    if draft.id != nil { Text(isStory ? "A question you take out stays in your questions." : "A question you take out goes to the trash.").type(.detail).foregroundStyle(Color.muted) }
                    if let old, draft.changesKey(of: old) {
                        Toggle(isOn: $draft.corrects) { VStack(alignment: .leading, spacing: 0) { Text("The old answer was wrong").type(.headline).foregroundStyle(Color.ink); Text("What you answered before is marked again with the new answer.").type(.detail).foregroundStyle(Color.muted) } }.card()
                    }
                    if draft != given, let f = draft.fault { words(f).type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("set-fault") }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                }
                .disabled(isBusy).page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text(isStory ? "Story" : "Matching set")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { if draft == given { dismiss() } else { asks = true } } label: { Image(systemName: "xmark") }.disabled(isBusy).accessibilityLabel(Text("Close")).accessibilityIdentifier("set-close")
                        .confirmationDialog(Text("Throw away what you wrote?"), isPresented: $asks, titleVisibility: .visible) { Button("Throw it away", role: .destructive) { dismiss() } }
                }
                ToolbarItem(placement: .confirmationAction) { Button { send() } label: { if isBusy { ProgressView() } else { Text("Save") } }.disabled(isBusy || draft.fault != nil || draft == given).accessibilityIdentifier("set-save") }
            }
        }
        .task(id: draft.course) { await PracticeModel.shared.loadTopics(of: draft.course) }
        .interactiveDismissDisabled(isBusy || draft != given)
    }
    private var shared: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Answers to choose from").type(.headline).foregroundStyle(Color.ink)
            Text("At least three. Every question takes its answer from this list.").type(.detail).foregroundStyle(Color.muted)
            ForEach(Array(draft.options.enumerated()), id: \.element.id) { i, o in
                HStack(spacing: Space.s) {
                    TextField(text: Binding { draft.options.first { $0.id == o.id }?.text ?? "" } set: { t in if let n = draft.options.firstIndex(where: { $0.id == o.id }) { draft.options[n].text = String(t.prefix(1000)) } }, axis: .vertical) { Text("Answer \(i + 1)") }.type(.body).lineLimit(1...4).accessibilityIdentifier("set-option-\(o.id)")
                    if draft.options.count > QuestionSetDraft.fewestOptions { Button { withAnimation(Motion.quick) { draft.removeOption(o.id) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Take away line \(i + 1)")) }
                }
                .padding(.leading, Space.l).padding(.trailing, Space.xs).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
            }
            if draft.options.count < QuestionSetDraft.letters.count { Button { withAnimation(Motion.quick) { draft.addOption() } } label: { Label("Add a line", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("set-add-option") }
        }
    }
    private func part(_ item: Binding<QuestionSetDraft.Item>) -> some View {
        let i = item.wrappedValue, n = (draft.items.firstIndex { $0.id == i.id } ?? 0) + 1, q = item.question
        return VStack(alignment: .leading, spacing: Space.m) {
            HStack {
                Text("Question \(n)").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                if draft.items.count > QuestionSet.Kind.fewest { Button { withAnimation(Motion.settle) { draft.remove(i.id) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Take away question \(n)")) }
            }
            if isStory {
                if i.question.id == nil { PlanLine(name: "Kind") { Picker(selection: Binding { i.question.kind } set: { q.wrappedValue.setKind($0) }) { ForEach(QuestionSetDraft.kinds, id: \.self) { Text($0.name).tag($0) } } label: { Text("Kind") } } }
                else { Text(i.question.kind.name).type(.detail).foregroundStyle(Color.muted) }
            }
            PracticeText(title: "Question", text: q.stem, lines: 1...8).accessibilityIdentifier("set-question-\(n)")
            if !isStory {
                PlanLine(name: "Right answer") {
                    Picker(selection: Binding { i.question.right.first } set: { q.wrappedValue.right = $0.map { [$0] } ?? [] }) { Text("Choose").tag(String?.none); ForEach(draft.choices) { Text(verbatim: $0.text).tag(String?.some($0.id)) } } label: { Text("Right answer") }.accessibilityIdentifier("set-right-\(n)")
                }
            } else if i.question.kind == .trueFalse {
                HStack(spacing: Space.s) { ForEach(["true", "false"], id: \.self) { v in Choice(text: v == "true" ? Text("True") : Text("False"), isOn: i.question.right == [v]) { q.wrappedValue.mark(v) } } }
            } else { OwnOptionsEditor(draft: q, hasPictures: false) }
            PracticeText(title: "Explanation (optional)", text: q.explanation, lines: 1...8)
        }
        .padding(.vertical, Space.s)
    }
    private func words(_ f: QuestionSetDraft.Fault) -> Text {
        switch f {
        case .noTitle: Text("A title is missing.")
        case .noStory: Text(isStory ? "The story is missing." : "The theme is missing.")
        case .noCourse: Text("Choose a subject.")
        case .fewQuestions: Text("A set has at least two questions.")
        case .fewOptions: Text(isStory ? "Write at least two answers to choose from." : "Write at least three answers to choose from.")
        case .noRight: Text("Mark the right answer of every question.")
        case .noWords: Text("Every question needs its words.")
        }
    }
    private func send() {
        isBusy = true; trouble = nil; var d = draft; if let old, !d.changesKey(of: old) { d.corrects = false }
        Task { do { _ = try await PracticeModel.shared.ask { [d] in try await $0.save(set: d, token: $1) }; dismiss(); saved() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
