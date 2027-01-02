import SpectreloCore
import SwiftUI

/// One press that asks AI for one thing: the same yes, the same cost line and the same words when it does not come, wherever it stands.
struct AIAsk<Answer: Sendable, Shown: View>: View {
    let title: LocalizedStringResource
    let id: String
    var line: Text?
    let ask: (API, String, Bool) async throws -> Answer
    /// What came, and a press that asks anew.
    @ViewBuilder let shown: (Answer, AnyView) -> Shown
    @Environment(AppModel.self) private var model
    @State private var choice: AIChoice?
    @State private var answer: Answer?
    @State private var trouble: AITrouble?
    @State private var isAsking = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let trouble { Text(trouble.words).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("\(id)-trouble") }
            if let answer { shown(answer, AnyView(again)) } else {
                if let line { line.type(.detail).foregroundStyle(Color.muted) }
                if let choice, choice.standing != .ready { AIOff(choice: choice) { self.choice = $0 } } else {
                    Button { go(false) } label: {
                        if isAsking { ProgressView() } else { Label { Text(title) } icon: { Image(systemName: "sparkles") } }
                    }
                    .buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isAsking).accessibilityIdentifier(id)
                    if let choice { AICost(choice: choice, wasSaved: false) }
                }
            }
        }
        .task { if choice == nil { choice = try? await model.aiChoice() } }
    }
    @ViewBuilder private var again: some View {
        if isAsking { ProgressView().frame(minHeight: Size.tap) } else {
            Button { go(true) } label: { Text("Ask again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("\(id)-again")
        }
    }
    private func go(_ fresh: Bool) {
        isAsking = true
        trouble = nil
        Task {
            do { let a = try await model.ai { try await ask($0, $1, fresh) }; withAnimation(Motion.settle) { answer = a } } catch { trouble = AITrouble(error) }
            if let c = try? await model.aiChoice() { choice = c }
            isAsking = false
        }
    }
}

// MARK: Plan my day

/// Up to three pieces of study for the rest of today. The student changes them; only their press puts them into the day.
struct PlanMyDaySheet: View {
    let day: DayModel
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var choice: AIChoice?
    @State private var draft: DayDraft?
    @State private var trouble: AITrouble?
    @State private var refused: SignInTrouble?
    @State private var isAsking = false
    @State private var isAdding = false
    @State private var done: Set<String> = []
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text("Plan my day").type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 0)
                    Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isAdding)
                }
                Text("Up to three pieces of study for the rest of today, from your reviews, weak chapters, next exam and free time. Change them as you like.").type(.body).foregroundStyle(Color.muted)
                if let trouble {
                    Text(trouble.words).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("plan-day-trouble")
                    Button { ask() } label: { Text("Try again") }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isAsking)
                }
                if let choice, choice.standing != .ready { AIOff(choice: choice) { self.choice = $0; if $0.standing == .ready { ask() } } }
                else if draft != nil { blocks }
                else if isAsking { ProgressView("Drafting your day").frame(maxWidth: .infinity, minHeight: 160) }
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .softEdges().background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isAdding)
        .task { await begin() }
    }
    @ViewBuilder private var blocks: some View {
        if let d = draft {
            if !d.slots.isEmpty { FlowRow(spacing: Space.s) { Text("Free today:"); ForEach(d.slots, id: \.self) { s in Text("\(Text(planTime: s.start)) to \(Text(planTime: s.end))") } }.type(.detail, digits: true).foregroundStyle(Color.muted) }
            ForEach(d.blocks) { b in
                if let i = d.blocks.firstIndex(where: { $0.id == b.id }) { block(b, at: i, chapter: b.topic.flatMap { d.topics[$0] }) }
            }
            let n = d.blocks.count(where: \.isReady)
            if let refused { TroubleText(trouble: refused).foregroundStyle(Color.wrong) }
            Button { add() } label: { if isAdding { ProgressView().tint(Color.onBrand) } else { Text("Add to today: \(n)") } }.buttonStyle(MainButton()).disabled(isAdding || isAsking || n == 0).accessibilityIdentifier("plan-day-add")
            Text("Nothing is added until you press this.").type(.detail).foregroundStyle(Color.muted)
            Button { ask() } label: { if isAsking { ProgressView() } else { Text("Draft again") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isAdding || isAsking).accessibilityIdentifier("plan-day-again")
            AIFoot(feature: .other, id: d.made.map { "morning:\($0)" }, answer: d.words, hasPages: false)
            if let choice { AICost(choice: choice, wasSaved: false) }
        }
    }
    private func value<T: Sendable>(_ i: Int, _ path: WritableKeyPath<DayDraft.Block, T> & Sendable, _ given: T) -> Binding<T> {
        Binding { draft.flatMap { $0.blocks.indices.contains(i) ? $0.blocks[i][keyPath: path] : nil } ?? given } set: { new in if draft?.blocks.indices.contains(i) == true { draft?.blocks[i][keyPath: path] = new } }
    }
    private func block(_ b: DayDraft.Block, at i: Int, chapter: String?) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Toggle(isOn: value(i, \.isChosen, b.isChosen)) { b.activity.map { Text(name($0)) } ?? Text("Study") }.type(.headline).tint(Color.brand).accessibilityIdentifier("block-\(i)")
            if b.isChosen {
                TextField(text: Binding { value(i, \.title, b.title).wrappedValue } set: { value(i, \.title, b.title).wrappedValue = String($0.prefix(200)) }, axis: .vertical) { Text("What do you want to do?") }
                    .type(.body).lineLimit(1...3).padding(Space.m).background(Color.paper, in: .rect(cornerRadius: Space.m)).wholeBox().accessibilityIdentifier("block-title-\(i)")
                if let chapter { Text(verbatim: chapter).type(.detail).foregroundStyle(Color.muted) }
                Stepper(value: value(i, \.minutes, b.minutes), in: 5...240, step: 5) { Text("\(b.minutes) min").type(.body, digits: true) }
                Toggle(isOn: Binding { b.start != nil } set: { value(i, \.start, b.start).wrappedValue = $0 ? "17:00" : nil }) { Text("At a set time").type(.body) }.tint(Color.brand)
                if b.start != nil { DatePicker(selection: Binding(planTime: value(i, \.start, b.start)), displayedComponents: .hourAndMinute) { Text("Starts").type(.body) }.planClock() }
            }
        }
        .foregroundStyle(Color.ink).card().accessibilityElement(children: .contain)
    }
    private func name(_ a: DayDraft.Activity) -> LocalizedStringResource { switch a { case .review: "Review"; case .practice: "Practice"; case .read: "Read" } }
    private func begin() async {
        await day.loadSubjects()
        do { choice = try await model.aiChoice() } catch { trouble = AITrouble(error); return }
        if choice?.standing == .ready, draft == nil { ask() }
    }
    private func ask() {
        guard !isAsking else { return }
        isAsking = true
        trouble = nil
        Task {
            do { let d = try await model.ai { try await $0.draftDay(token: $1) }; withAnimation(Motion.settle) { draft = d; done = [] } } catch { trouble = AITrouble(error) }
            if let c = try? await model.aiChoice() { choice = c }
            isAsking = false
        }
    }
    private func add() {
        guard let d = draft else { return }
        isAdding = true
        refused = nil
        let date = day.book?.day.date ?? d.date
        Task {
            do {
                for b in d.blocks where b.isReady && !done.contains(b.id) {
                    let course = day.subjects.first { $0.id == b.course }
                    var t = StudyTask(id: b.id, title: b.title.trimmingCharacters(in: .whitespacesAndNewlines), course: course, minutes: b.minutes, dueDate: date)
                    t.dueTime = b.start
                    if course != nil, let id = b.topic { t.topic = .init(id: id, name: d.topics[id] ?? "") }
                    try await day.add(t)
                    done.insert(b.id)
                }
                dismiss()
            } catch { refused = SignInTrouble(error, google: false) }
            isAdding = false
        }
    }
}

// MARK: My analysis

/// This week next to the last one, in a few sentences and the numbers behind them.
struct WeekNotePart: View {
    @Environment(\.locale) private var locale
    var body: some View {
        AIAsk(title: "Weekly note", id: "week-note", line: Text("This week next to last week, in a few words.")) { api, key, fresh in try await api.weekNote(fresh: fresh, token: key) } shown: { n, again in
            VStack(alignment: .leading, spacing: Space.m) {
                Text("This week and last week").type(.headline).foregroundStyle(Color.ink)
                if n.isTooEarly { Text("There is nothing to compare yet. Study on a day of this week first.").type(.body).foregroundStyle(Color.muted) } else {
                    if let w = n.note { Text(verbatim: w).type(.body).foregroundStyle(Color.ink).textSelection(.enabled).accessibilityIdentifier("week-note-words") }
                    if let f = n.focus { Text("To look at: \(Text(verbatim: f))").type(.body).foregroundStyle(Color.ink) }
                    ForEach(rows(n), id: \.self) { k in if let m = n.numbers[k] { row(k, m) } }
                    Text("This note cannot change your marks, answers or plans.").type(.caption).foregroundStyle(Color.muted)
                    AIFoot(feature: .analysis, id: n.made.map { "week:\($0)" }, answer: n.words, hasPages: false)
                    again
                }
            }
            .card()
        }
    }
    private func rows(_ n: WeekNote) -> [String] {
        let always = ["week.active_days", "week.minutes", "week.answers", "week.fresh_accuracy"]
        return always + n.behind.filter { !always.contains($0) }
    }
    private func name(_ key: String, _ label: String) -> Text {
        switch key {
        case "week.active_days": Text("Days you studied")
        case "week.minutes": Text("Minutes")
        case "week.answers": Text("Answers")
        case "week.fresh_accuracy": Text("Right at the first try")
        case "due.backlog": Text("Reviews due now")
        default: Text(verbatim: label)
        }
    }
    private func write(_ v: Double?, _ isShare: Bool) -> Text {
        guard let v else { return Text(verbatim: "–") }
        return isShare ? Text(v, format: .percent.precision(.fractionLength(0))) : Text(v, format: .number.precision(.fractionLength(0)))
    }
    private func row(_ key: String, _ m: WeekNote.Number) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            name(key, m.label).foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            if m.value != nil { write(m.value, m.isShare).foregroundStyle(Color.ink) } else { Text("\(write(m.now, m.isShare)), last week \(write(m.before, m.isShare))").foregroundStyle(Color.ink) }
        }
        .type(.detail, digits: true).accessibilityElement(children: .combine)
    }
}

// MARK: Practice

/// The student's own words next to the marking points: what is there and what is missing. No marks.
struct ComparePart: View {
    let question: String
    let answers: [String: String]
    var body: some View {
        AIAsk(title: "Compare with the marking points", id: "compare", line: Text("AI reads what you wrote for each part. It gives no marks.")) { api, key, _ in try await api.compare(question, answers: answers, token: key) } shown: { parts, _ in
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Your answer and the marking points").type(.headline).foregroundStyle(Color.ink)
                ForEach(parts) { p in
                    if p.isAnswered {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("Part \(p.id)").type(.headline).foregroundStyle(Color.ink)
                            points("In your answer", p.has, "checkmark.circle.fill", .right)
                            points("Missing", p.misses, "minus.circle", .wrong)
                            points("Not clear", p.unsure, "questionmark.circle", .muted)
                        }
                    }
                }
                AIFoot(feature: .other, id: "compare:\(question)", answer: parts.map { ($0.has + $0.misses + $0.unsure).joined(separator: "\n") }.joined(separator: "\n"), hasPages: false)
            }
            .card().accessibilityElement(children: .contain).accessibilityIdentifier("compared")
        }
    }
    @ViewBuilder private func points(_ name: LocalizedStringResource, _ all: [String], _ symbol: String, _ colour: Color) -> some View {
        if !all.isEmpty {
            Text(name).type(.caption).foregroundStyle(Color.muted)
            ForEach(all, id: \.self) { w in Label { Text(verbatim: w).type(.body).foregroundStyle(Color.ink) } icon: { Image(systemName: symbol).foregroundStyle(colour) } }
        }
    }
}

/// Keeps the help to remember that AI suggested beside the student's own question.
struct KeepMemory: View {
    let words: String
    let question: String
    @State private var isKept = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if isKept { Label("Saved with this question", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right).frame(minHeight: Size.tap).accessibilityIdentifier("memory-kept") } else {
                Button { keep() } label: { if isBusy { ProgressView() } else { Text("Save with this question").type(.headline).foregroundStyle(Color.brand) } }
                    .frame(minHeight: Size.tap).contentShape(.rect).buttonStyle(PressStyle()).disabled(isBusy).accessibilityIdentifier("keep-memory")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
    }
    private func keep() {
        isBusy = true
        trouble = nil
        Task {
            do { try await LearningModel.shared.ask { try await $0.keep(memory: words, with: question, token: $1) }; withAnimation(Motion.settle) { isKept = true } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

/// The lines of a debrief in words, under the numbers they come from.
struct MockWordsPart: View {
    let exam: String
    var body: some View {
        AIAsk(title: "Say it in words", id: "mock-words", line: Text("AI writes one line for each point above, with a next step.")) { api, key, _ in try await api.word(mock: exam, token: key) } shown: { lines, _ in
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(lines, id: \.self) { l in Text(verbatim: l.text).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }
                AIFoot(feature: .other, id: "debrief:\(exam)", answer: lines.map(\.text).joined(separator: "\n"), hasPages: false)
            }
            .card().accessibilityElement(children: .contain).accessibilityIdentifier("mock-words-lines")
        }
    }
}

/// Tags, how hard, and the chapter for a question that is being written. Each is taken with its own press.
struct HintsPart: View {
    @Binding var draft: OwnQuestionDraft
    var body: some View {
        if let course = draft.course, draft.cleanStem.count >= 3 {
            AIAsk(title: "Suggest tags and difficulty", id: "hints") { [words = draft.cleanStem, right = draft.model] api, key, _ in try await api.hints(for: words, answer: right.isEmpty ? nil : right, course: course, token: key) } shown: { h, again in
                VStack(alignment: .leading, spacing: Space.s) {
                    let tags = h.tags.filter { !draft.tags.contains($0) }, level = h.difficulty.flatMap { $0 == draft.difficulty ? nil : $0 }, chapter = h.chapter.flatMap { $0 == draft.topic ? nil : $0 }
                    if tags.isEmpty, level == nil, chapter == nil { Text("Nothing more to add.").type(.detail).foregroundStyle(Color.muted) } else {
                        Text("Suggested by AI. Press what fits.").type(.detail).foregroundStyle(Color.muted)
                        FlowRow(spacing: Space.s) {
                            ForEach(tags, id: \.self) { t in Choice(text: Text(verbatim: t), isOn: false) { if draft.tags.count < OwnQuestionDraft.mostTags { draft.tags.append(t) } } }
                            if let level { Choice(text: Text("Difficulty \(level) of 5"), isOn: false) { draft.difficulty = level } }
                            if let chapter, let name = h.chapterName { Choice(text: Text(verbatim: name), isOn: false) { draft.topic = chapter } }
                        }
                    }
                    again
                }
            }
            .id(course)
        }
    }
}

// MARK: Dictionary

/// A word in simple words, written by AI. The student can keep it in their own glossary.
struct ExplainWordPart: View {
    let slug: String
    @Environment(AppModel.self) private var model
    @State private var isKept = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        AIAsk(title: "Explain with AI", id: "explain-word") { [l = model.language.rawValue] api, key, _ in try await api.explain(word: slug, language: l, token: key) } shown: { w, again in
            VStack(alignment: .leading, spacing: Space.m) {
                Text(verbatim: w.text).type(.body).foregroundStyle(Color.ink).textSelection(.enabled).accessibilityIdentifier("word-explained")
                if isKept { Label("Saved in your glossary", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right).frame(minHeight: Size.tap) } else {
                    Button { keep(w) } label: { if isBusy { ProgressView() } else { Text("Save in my glossary") } }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(isBusy).accessibilityIdentifier("keep-word")
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                AIFoot(feature: .dictionary, id: "\(slug):\(w.language)", answer: w.text, hasPages: false)
                again
            }
            .card()
        }
    }
    private func keep(_ w: WordExplained) {
        isBusy = true
        trouble = nil
        Task {
            do { try await model.ai { try await $0.keep(word: slug, w, token: $1) }; withAnimation(Motion.settle) { isKept = true } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

// MARK: Doubts

/// What the student's own files say about their doubt. It becomes their answer only when they take it, changed or not.
struct AskBooksPart: View {
    let doubt: String
    let solved: () async -> Void
    @State private var words: String?
    @State private var turn = 0
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        AIAsk(title: "Ask my books", id: "ask-books", line: Text("Looks for an answer in your own files and names the pages. You decide whether to use it.")) { api, key, _ in try await api.askBooks(about: doubt, token: key) } shown: { r, again in
            VStack(alignment: .leading, spacing: Space.m) {
                if let a = r.answer {
                    Text("A proposal, not your answer yet").type(.headline).foregroundStyle(Color.ink)
                    CitedView(answer: a)
                    WritingBox(title: "Your answer, change it as you like", text: Binding { words ?? a.draft } set: { words = $0 }, lines: 4...16)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { take(words ?? a.draft) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Use as my answer") } }.buttonStyle(MainButton()).disabled(isBusy || (words ?? a.draft).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("take-answer")
                    Button { drop() } label: { Text("Do not use it") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(isBusy).accessibilityIdentifier("drop-answer")
                    AIFoot(feature: .other, id: "doubt:\(doubt)", answer: a.claims.map(\.text).joined(separator: "\n"))
                } else {
                    Text(nothing(r.missing)).type(.body).foregroundStyle(Color.ink)
                    again
                }
            }
            .card()
        }
        .id(turn)
    }
    private func nothing(_ m: DoubtAnswer.Missing?) -> LocalizedStringResource {
        switch m {
        case .notReadable: "None of your files can be searched yet. Files with text can."
        case .notAnswered: "Your pages speak of this but do not answer it. Look in your textbook, or ask someone."
        case .nothing, nil: "Nothing in your files answers this yet. Look in your textbook, or ask someone."
        }
    }
    private func take(_ answer: String) {
        isBusy = true
        trouble = nil
        Task {
            do { try await LearningModel.shared.ask { try await $0.take(answer: answer, to: doubt, token: $1) }; await solved() } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
    private func drop() {
        isBusy = true
        trouble = nil
        Task {
            do { try await LearningModel.shared.ask { try await $0.dropAnswer(to: doubt, token: $1) }; words = nil; withAnimation(Motion.settle) { turn += 1 } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}
