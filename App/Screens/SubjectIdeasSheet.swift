import SpectreloCore
import SwiftUI

/// AI names the subjects that are usual for what one studies; the student ticks what fits.
struct SubjectIdeasSheet: View {
    let added: () async -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Subjects from AI", line: Text("Usual subjects and chapters for what you study. Nothing is added until you say so.")) {
                AIAsk(title: "Suggest my subjects", id: "ideas", line: Text("AI is told what you study and which subjects you have. It does not know your name.")) { api, key, _ in try await api.subjectIdeas(token: key) } shown: { found, again in
                    IdeaPicks(found: found) { dismiss(); Task { await added() } }.id(found.ideas.map(\.name))
                    again
                }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
    }
}

private struct IdeaPicks: View {
    let found: SubjectIdeas, done: () -> Void
    @State private var choice: IdeaChoice
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    init(found: SubjectIdeas, done: @escaping () -> Void) { self.found = found; self.done = done; _choice = State(initialValue: IdeaChoice(found.ideas)) }
    var body: some View {
        let basis = [found.school, found.programme].compactMap { $0 }.joined(separator: " · ")
        VStack(alignment: .leading, spacing: Space.m) {
            if !basis.isEmpty { Text("Made for: \(Text(verbatim: basis))").type(.detail).foregroundStyle(Color.muted) }
            Text("This is not the official list of your school or university. Compare it with your syllabus first.").type(.body).foregroundStyle(Color.ink)
            HStack(spacing: Space.l) {
                Button { choice.all(true) } label: { Text("Choose all").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("ideas-all")
                Button { choice.all(false) } label: { Text("Choose none").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("ideas-none")
            }
            .buttonStyle(PressStyle())
            ForEach(found.ideas.indices, id: \.self) { i in idea(i) }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { add() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else if choice.count == 0 { Text("Choose what to add") } else { Text("Add the chosen: \(choice.count)") } }
                .buttonStyle(MainButton()).disabled(isBusy || choice.count == 0).accessibilityIdentifier("ideas-add")
            AIFoot(feature: .other, id: "courses", answer: found.ideas.map { ([$0.name] + $0.chapters).joined(separator: "\n- ") }.joined(separator: "\n"), hasPages: false)
        }
    }
    @ViewBuilder private func idea(_ i: Int) -> some View {
        let one = found.ideas[i]
        VStack(alignment: .leading, spacing: 0) {
            if one.own == nil {
                tick(Text(verbatim: one.name), isOn: choice.has(i), isMain: true) { choice.turn(i) }.accessibilityIdentifier("idea-\(i)")
            } else {
                Text(verbatim: one.name).type(.headline).foregroundStyle(Color.ink)
                Text("You have this subject. Only new chapters stand here.").type(.detail).foregroundStyle(Color.muted)
            }
            Text(sureness(one.sureness)).type(.detail).foregroundStyle(Color.muted).padding(.bottom, Space.xs)
            ForEach(one.chapters.indices, id: \.self) { n in tick(Text(verbatim: one.chapters[n]), isOn: choice.has(i, chapter: n), isMain: false) { choice.turn(i, chapter: n) }.accessibilityIdentifier("idea-\(i)-\(n)") }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
    private func tick(_ words: Text, isOn: Bool, isMain: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: Space.m) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(isOn ? Color.brand : .muted).accessibilityHidden(true)
                words.type(isMain ? .headline : .body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0)
            }
            .frame(minHeight: Size.tap).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func sureness(_ s: SubjectIdeas.Sureness) -> LocalizedStringResource {
        switch s { case .high: "Taught almost everywhere in this year"; case .medium: "Common, but it differs from place to place"; case .low: "Depends on your school or university" }
    }
    private func add() {
        isBusy = true; trouble = nil; let c = choice
        Task { do { try await LearningModel.shared.ask { try await $0.add(c, token: $1) }; done() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

// MARK: A note with form

/// A note as it looks: headings, lists and bold words.
struct NoteText: View {
    let text: String
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(Array(NoteForm.lines(text).enumerated()), id: \.offset) { _, l in
                switch l {
                case .heading(let s, let level): Text(Self.inline(s)).type(level < 3 ? .heading : .headline).foregroundStyle(Color.ink).padding(.top, Space.s).accessibilityAddTraits(.isHeader)
                case .bullet(let s): row("•", s)
                case .numbered(let n, let s): row("\(n).", s)
                case .quote(let s): words(s).foregroundStyle(Color.muted).padding(.leading, Space.m).overlay(alignment: .leading) { Capsule().fill(Color.brand.opacity(0.4)).frame(width: 3) }
                case .words(let s): words(s)
                }
            }
        }
        .foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).textSelection(.enabled)
    }
    private func words(_ s: String) -> some View { Text(Self.inline(s)).type(.body).multilineTextAlignment(.leading) }
    private func row(_ sign: String, _ s: String) -> some View { HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text(verbatim: sign).type(.body, digits: true).foregroundStyle(Color.muted); words(s) } }
    private static func inline(_ s: String) -> AttributedString { (try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s) }
}

/// The field of a note, with buttons for its form, and a look at how it will be.
struct NoteField: View {
    @Binding var text: String
    @State private var chosen: TextSelection?
    @State private var shows: Bool
    init(text: Binding<String>, shows: Bool) { _text = text; _shows = State(initialValue: shows) }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Picker(selection: $shows.animation(Motion.quick)) { Text("Write").tag(false); Text("How it looks").tag(true) } label: { Text("Note") }.pickerStyle(.segmented).accessibilityIdentifier("note-look")
            if shows {
                Group { if text.isEmpty { Text("Nothing written yet.").type(.body).foregroundStyle(Color.muted) } else { NoteText(text: text) } }.frame(maxWidth: .infinity, alignment: .leading).card().accessibilityElement(children: .contain).accessibilityIdentifier("note-shown")
            } else {
                HStack(spacing: Space.xs) {
                    form(.heading, "textformat.size", "Heading"); form(.bold, "bold", "Bold words"); form(.list, "list.bullet", "List")
                }
                TextField(text: $text, selection: $chosen, axis: .vertical) { Text("Note") }.type(.body).foregroundStyle(Color.ink).lineLimit(8...40)
                    .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier("field-words")
            }
        }
    }
    private func form(_ f: NoteForm, _ symbol: String, _ name: LocalizedStringResource) -> some View {
        Button { turn(f) } label: { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.ink).frame(width: 52, height: Size.tap).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect) }
            .buttonStyle(PressStyle()).accessibilityLabel(Text(name)).accessibilityIdentifier("form-\(symbol)")
    }
    private func turn(_ f: NoteForm) {
        var at = text.count..<text.count
        if case .selection(let r)? = chosen?.indices, r.upperBound <= text.endIndex { at = text.distance(from: text.startIndex, to: r.lowerBound)..<text.distance(from: text.startIndex, to: r.upperBound) }
        let new = f.turned(text, at)
        text = new.text
        let from = text.index(text.startIndex, offsetBy: min(new.chosen.lowerBound, text.count)), to = text.index(text.startIndex, offsetBy: min(new.chosen.upperBound, text.count))
        chosen = from == to ? TextSelection(insertionPoint: from) : TextSelection(range: from..<to)
    }
}

// MARK: Questions of a doubt

/// The student's own questions a doubt is about.
struct DoubtLinks: View {
    let doubt: SubjectDoubt, changed: () async -> Void
    @State private var picks = false
    @State private var all: [OwnQuestion] = []
    @Environment(AppModel.self) private var model
    var body: some View {
        if let course = doubt.course {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Questions about this").type(.headline).foregroundStyle(Color.ink)
                ForEach(all.filter { doubt.questions.contains($0.id) }) { q in
                    NavigationLink { OwnQuestionPage(id: q.id) } label: {
                        HStack(spacing: Space.m) { Text(verbatim: q.line).type(.body).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading); Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }.frame(minHeight: Size.tap).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                }
                Button { picks = true } label: { Text(doubt.questions.isEmpty ? "Link questions" : "Change the linked questions") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("doubt-link")
            }
            .task(id: course) { PracticeModel.shared.follow(model); all = (try? await PracticeModel.shared.ask { try await $0.ownQuestions(OwnQuestionFilter(course: course, status: .all), token: $1) }) ?? [] }
            .sheet(isPresented: $picks) { LinkPicks(doubt: doubt, course: course, chosen: Set(doubt.questions), saved: changed) }
        }
    }
}

private struct LinkPicks: View {
    let doubt: SubjectDoubt, course: String
    @State var chosen: Set<String>
    let saved: () async -> Void
    @State private var all = Loaded<[OwnQuestion]>()
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Link questions", line: Text(verbatim: doubt.question)) {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if let l = all.value {
                    if l.isEmpty { EmptyCard(symbol: "tray", words: "You have no questions in this subject yet.") }
                    LazyVStack(spacing: Space.s) { ForEach(l) { row($0) } }
                } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button { save() } label: { if isBusy { ProgressView() } else { Text("Save") } }.disabled(isBusy || chosen == Set(doubt.questions)).accessibilityIdentifier("link-save") }
            }
        }
        .tint(.brand).task { await load() }
    }
    private func row(_ q: OwnQuestion) -> some View {
        let isOn = chosen.contains(q.id)
        return Button { if isOn { chosen.remove(q.id) } else if chosen.count < 50 { chosen.insert(q.id) } } label: {
            HStack(spacing: Space.m) { Image(systemName: isOn ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(isOn ? Color.brand : .muted).accessibilityHidden(true); Text(verbatim: q.line).type(.body).foregroundStyle(Color.ink).lineLimit(3).multilineTextAlignment(.leading); Spacer(minLength: 0) }.frame(minHeight: Size.tap).card(Space.m).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("link-\(q.id)")
    }
    private func load() async { let course = course; do { all.take(try await PracticeModel.shared.ask { try await $0.ownQuestions(OwnQuestionFilter(course: course), token: $1) }) } catch { all.fail(error) } }
    private func save() {
        isBusy = true; trouble = nil; let ids = chosen.sorted(), id = doubt.id
        Task { do { try await LearningModel.shared.ask { try await $0.link(questions: ids, to: id, token: $1) }; dismiss(); await saved() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
