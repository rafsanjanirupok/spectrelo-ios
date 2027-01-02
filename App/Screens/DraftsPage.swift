import SpectreloCore
import SwiftUI

/// Every question AI wrote, with its answer and the page it comes from. The student takes it, corrects it or refuses it.
struct DraftsPage: View {
    @Environment(AppModel.self) private var model
    @State private var drafts = Loaded<[QuestionDraft]>()
    @State private var trouble: SignInTrouble?
    @State private var busy: String?
    @State private var refuses: QuestionDraft?
    @State private var changes: QuestionDraft?
    @State private var taken = 0
    @State private var paper = ""
    @State private var year = ""
    var body: some View {
        SmallPage(title: "Drafts to check", line: Text("They are not asked anywhere until you accept them. Compare each one with its page.")) {
            if let t = drafts.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if taken > 0 { Label("Added to your questions: \(taken)", systemImage: "checkmark").type(.headline, digits: true).foregroundStyle(Color.right).accessibilityIdentifier("drafts-taken") }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let all = drafts.value {
                if all.isEmpty { EmptyCard(symbol: "checkmark.seal", words: "No drafts to check. Open the menu of one of your files or notes and choose “Draft questions with AI”.") } else {
                    LazyVStack(spacing: Space.l) { ForEach(all) { d in card(d) } }
                    asked
                }
            } else if drafts.trouble == nil { WaitingRows() }
        }
        .confirmationDialog("Refuse this draft?", isPresented: Binding { refuses != nil } set: { if !$0 { refuses = nil } }, titleVisibility: .visible, presenting: refuses) { d in Button("Refuse", role: .destructive) { act(d, false) } } message: { _ in Text("It is deleted for good. Nothing else uses it.") }
        .sheet(item: $changes) { d in OwnQuestionEditor(given: OwnQuestionDraft(d.question), old: d.question) { _ in Task { await load() } } }
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); await PracticeModel.shared.loadCourses(); await load() }
        .sensoryFeedback(.success, trigger: taken) { _, n in n > 0 }
    }
    private func card(_ d: QuestionDraft) -> some View {
        let q = d.question, right = Set(q.key.right ?? [])
        return VStack(alignment: .leading, spacing: Space.m) {
            Text(verbatim: [q.course?.name, q.topic?.name].compactMap { $0 }.joined(separator: " · ")).type(.caption).foregroundStyle(Color.muted)
            Text(verbatim: q.line).type(.headline).foregroundStyle(Color.ink)
            ForEach(q.options) { o in
                let isRight = right.contains(o.id)
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Image(systemName: isRight ? "checkmark.circle.fill" : "circle").foregroundStyle(isRight ? Color.right : .muted).accessibilityLabel(isRight ? Text("Right") : Text("Not right"))
                    practiceOption(q, o).type(.body).foregroundStyle(Color.ink)
                }
                .accessibilityElement(children: .combine)
            }
            if let s = q.key.sum, let a = s.answer { part("Right answer", [OwnNumberText.of(a, model.language), s.unit].compactMap { $0 }.joined(separator: " ")) }
            if let m = q.key.model, !m.isEmpty, q.kind != .blanks { part(q.kind == .card ? "Back of the card" : "Model answer", m) }
            if let e = q.key.explanation, !e.isEmpty { part("Explanation", e) }
            VStack(alignment: .leading, spacing: Space.xs) {
                if let n = q.difficulty { Text("Difficulty \(n) of 5") }
                origin(d.origin)
            }
            .type(.detail, digits: true).foregroundStyle(Color.muted)
            Button { act(d, true) } label: { if busy == d.id { ProgressView().tint(Color.onBrand) } else { Text("Accept") } }.buttonStyle(MainButton()).accessibilityIdentifier("accept-\(d.id)")
            HStack(spacing: Space.s) {
                if q.canEdit { Button { changes = d } label: { Text("Edit") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("change-\(d.id)") }
                Button { refuses = d } label: { Text("Refuse") }.buttonStyle(MainButton(fill: .paper, text: .wrong)).accessibilityIdentifier("refuse-\(d.id)")
            }
            AIFoot(feature: .other, id: "draft:\(d.id)", answer: d.words, hasPages: false)
        }
        .disabled(busy != nil).card().accessibilityElement(children: .contain).accessibilityIdentifier("draft-\(d.id)")
    }
    @ViewBuilder private func origin(_ o: QuestionDraft.Origin?) -> some View {
        switch o {
        case .page(_, let title?, let n): Label { Text("\(Text(verbatim: title)), page \(n)") } icon: { Image(systemName: "doc.text") }
        case .page: Text("The file it came from is gone")
        case .note: Label("From one of your notes", systemImage: "note.text")
        case .recording: Label("From one of your recordings", systemImage: "waveform")
        case nil: EmptyView()
        }
    }
    private func part(_ name: LocalizedStringResource, _ words: String) -> some View { VStack(alignment: .leading, spacing: Space.xs) { Text(name).type(.caption).foregroundStyle(Color.muted); Text(verbatim: words).type(.body).foregroundStyle(Color.ink) } }
    /// One note for a whole lot that comes from the same paper.
    private var asked: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Were these asked in an exam?").type(.headline).foregroundStyle(Color.ink)
            Text("If you fill this in, it is written on every draft you accept from now on.").type(.detail).foregroundStyle(Color.muted)
            WritingBox(title: "Exam, for example Final", text: Binding { paper } set: { paper = String($0.prefix(80)) })
            WritingBox(title: "Year", text: Binding { year } set: { year = String($0.compactMap(\.wholeNumberValue).map(String.init).joined().prefix(4)) }, keys: .numberPad)
        }
    }
    private var from: OwnQuestion.Paper? {
        let p = paper.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !p.isEmpty, let y = Int(year), (1990...2100).contains(y) else { return nil }
        return OwnQuestion.Paper(label: p, year: y)
    }
    private func act(_ d: QuestionDraft, _ accepts: Bool) {
        busy = d.id
        trouble = nil
        let paper = from
        Task {
            do {
                try await model.ai { if accepts { try await $0.accept(draft: d.id, paper: paper, token: $1) } else { try await $0.refuse(draft: d.id, token: $1) } }
                withAnimation(Motion.settle) {
                    drafts.take((drafts.value ?? []).filter { $0.id != d.id })
                    if accepts { taken += 1 }
                }
                if accepts { PracticeModel.shared.changed() }
            } catch { trouble = SignInTrouble(error, google: false) }
            busy = nil
        }
    }
    private func load() async { do { drafts.take(try await model.ai { try await $0.drafts(token: $1) }) } catch { drafts.fail(error) } }
}

/// The way to the drafts, wherever questions are listed.
struct DraftsLink: View {
    var body: some View {
        NavigationLink { DraftsPage() } label: { LinkRow(symbol: "sparkles", subject: .biology, title: "AI drafts") { Text("Questions AI wrote from your pages, for you to check") } }.buttonStyle(.plain).rows().accessibilityIdentifier("ai-drafts")
    }
}

/// What the drafts are written from.
struct DraftFrom: Identifiable, Equatable {
    let wish: DraftWish
    let title: String
    var id: String { title }
}

/// Which pages, how many and of what kind. What comes waits under "Drafts to check".
struct DraftQuestionsSheet: View {
    let title: String
    @State private var wish: DraftWish
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    init(from: DraftFrom) { title = from.title; _wish = State(initialValue: from.wish) }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Draft questions with AI", line: Text(verbatim: title)) {
                if case .file(_, let n) = wish.from { pages(of: n) }
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("How many questions?").type(.headline).foregroundStyle(Color.ink)
                    Picker(selection: $wish.count) { ForEach(DraftWish.counts, id: \.self) { Text($0, format: .number).tag($0) } } label: { Text("How many questions?") }.pickerStyle(.segmented)
                }
                Menu {
                    Picker(selection: $wish.kind) { ForEach(DraftWish.kinds, id: \.self) { Text($0.name).tag($0) } } label: { Text("Kind") }
                } label: {
                    HStack { Text("Kind").type(.body).foregroundStyle(Color.muted); Spacer(minLength: Space.m); Text(wish.kind.name).type(.headline).foregroundStyle(Color.ink); Image(systemName: "chevron.up.chevron.down").foregroundStyle(Color.muted) }.frame(minHeight: Size.tap).contentShape(.rect)
                }
                .card().accessibilityIdentifier("draft-kind")
                PracticeCoursePick(course: $wish.course)
                if wish.course == nil { Text("Choose the subject the questions belong to.").type(.detail).foregroundStyle(Color.muted) }
                AIAsk(title: "Write the drafts", id: "write-drafts", line: Text("The chosen words go to AI. What comes back stays a draft until you accept it.")) { [wish] api, key, _ in try await api.draft(wish, token: key) } shown: { made, again in
                    VStack(alignment: .leading, spacing: Space.m) {
                        Label("Drafts saved: \(made.count)", systemImage: "checkmark").type(.headline, digits: true).foregroundStyle(Color.right).accessibilityIdentifier("drafts-saved")
                        if let a = made.leftOut.min(), let b = made.leftOut.max() { Text("These pages were too long to go along: \(a) to \(b). Ask for them separately.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                        NavigationLink { DraftsPage() } label: { Text("Check the drafts") }.buttonStyle(MainButton()).accessibilityIdentifier("check-drafts")
                        again
                    }
                    .card()
                }
                .disabled(!wish.isReady).opacity(wish.isReady ? 1 : 0.5)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")).accessibilityIdentifier("drafts-close") } }
        }
        .task {
            let practice = PracticeModel.shared
            practice.follow(model)
            await practice.loadCourses()
            if wish.course == nil, practice.inUse.count == 1 { wish.course = practice.inUse[0].id }
        }
    }
    private func pages(of n: Int?) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Stepper(value: $wish.first, in: 1...(n ?? 5000)) { Text("From page \(wish.first)").type(.body, digits: true) }.accessibilityIdentifier("draft-first")
            Stepper(value: $wish.last, in: 1...(n ?? 5000)) { Text("To page \(wish.last)").type(.body, digits: true) }.accessibilityIdentifier("draft-last")
            Text("At most 10 pages at a time.").type(.detail).foregroundStyle(wish.hasGoodPages ? Color.muted : .wrong)
        }
        .foregroundStyle(Color.ink).card()
        .onChange(of: wish.first) { _, f in if wish.last < f { wish.last = f } else if wish.last - f >= DraftWish.mostPages { wish.last = f + DraftWish.mostPages - 1 } }
        .onChange(of: wish.last) { _, l in if l < wish.first { wish.first = l } else if l - wish.first >= DraftWish.mostPages { wish.first = l - DraftWish.mostPages + 1 } }
    }
}

/// For one question that is always forgotten: other words, or two easier ones. Both come as drafts.
struct ReworkSheet: View {
    let question: OwnQuestion
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Make it easier to keep", line: Text(verbatim: question.line)) {
                ask("Say it in other words", "rework-reword", .reword)
                ask("Make two easier questions of it", "rework-split", .split)
                Text("The old question stays as it is. Take it out yourself when the new one is better.").type(.detail).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")) } }
        }
    }
    private func ask(_ title: LocalizedStringResource, _ id: String, _ way: API.Rework) -> some View {
        AIAsk(title: title, id: id) { [question] api, key, _ in try await api.rework(question: question.id, way, token: key) } shown: { made, _ in
            VStack(alignment: .leading, spacing: Space.m) {
                Label("Drafts saved: \(made.count)", systemImage: "checkmark").type(.headline, digits: true).foregroundStyle(Color.right)
                NavigationLink { DraftsPage() } label: { Text("Check the drafts") }.buttonStyle(MainButton()).accessibilityIdentifier("\(id)-check")
            }
            .card()
        }
    }
}

/// On a solved doubt: its question and answer become a draft, so that it comes back in reviews.
struct DoubtQuestionPart: View {
    let doubt: String
    let course: String?
    @Environment(AppModel.self) private var model
    @State private var chosen: String?
    @State private var isMade = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if isMade {
                Label("The question waits among your drafts.", systemImage: "checkmark").type(.headline).foregroundStyle(Color.right)
                NavigationLink { DraftsPage() } label: { Text("Check the drafts") }.buttonStyle(MainButton()).accessibilityIdentifier("doubt-check")
            } else {
                Text("Make a question of it, and it comes back in your reviews until you know it.").type(.detail).foregroundStyle(Color.muted)
                if course == nil { PracticeCoursePick(course: $chosen) }
                Button { make() } label: { if isBusy { ProgressView() } else { Text("Make a question of it") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isBusy || (course ?? chosen) == nil).accessibilityIdentifier("doubt-question")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .task { if course == nil { PracticeModel.shared.follow(model); await PracticeModel.shared.loadCourses() } }
    }
    private func make() {
        isBusy = true
        trouble = nil
        let c = course == nil ? chosen : nil
        Task {
            do { try await model.ai { try await $0.draftQuestion(from: doubt, course: c, token: $1) }; withAnimation(Motion.settle) { isMade = true } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}
