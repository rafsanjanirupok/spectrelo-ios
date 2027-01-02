import SpectreloCore
import SwiftUI

extension FileMark.Colour {
    var name: LocalizedStringResource { switch self { case .yellow: "Yellow"; case .green: "Green"; case .blue: "Blue"; case .pink: "Pink" } }
    var ink: UIColor { switch self { case .yellow: UIColor(hex: 0xFACC15); case .green: UIColor(hex: 0x4ADE80); case .blue: UIColor(hex: 0x60A5FA); case .pink: UIColor(hex: 0xF472B6) } }
}
extension ReaderModel {
    /// The colours over a page: what is marked there, and what the finger holds now.
    func paint(on p: Int) -> [PagePaint] {
        let shown = lights(on: p).flatMap { m in m.places.map { PagePaint(place: $0, colour: m.colour.ink.withAlphaComponent(0.38)) } }
        guard let picked, picked.page == p else { return shown }
        return shown + picked.places.map { PagePaint(place: $0, colour: UIColor(Color.brand).withAlphaComponent(chosen == nil ? 0.3 : 0.22)) }
    }
}

/// A book whose words can be marked: one with pages, or one whose words flow.
protocol MarkDesk: AnyObject, Observable {
    var book: Book { get }
    /// The page, or the numbered part of an EPUB; 0 while it is not known.
    var page: Int { get }
    var lights: [FileMark] { get }
    var picked: PickedWords? { get }
    var chosen: FileMark? { get }
    var byArea: Bool { get set }
    var isFindingWords: Bool { get }
    var markTrouble: LocalizedStringResource? { get }
    var isSearchable: Bool { get }
    func marking(_ on: Bool)
    func forgetPicked()
    func light(_ colour: FileMark.Colour, note: String?, doubt: String?) async -> Bool
    func unlight(_ m: FileMark) async -> Bool
    func relight(_ m: FileMark) async -> Bool
    func moveOldLights() async -> MarksMoved?
    func write(_ text: String, isDoubt: Bool, id: String) async throws
}
extension ReaderModel: MarkDesk {}

/// What can be done with the marked words. It opens over the page.
enum MarkWork: String, Identifiable { case note, doubt, gaps, look, explain, draft; var id: String { rawValue } }

/// At the foot while a finger marks: how it is done, then what to do with the words.
struct MarkBar: View {
    let reader: any MarkDesk, open: (MarkWork) -> Void
    @State private var isBusy = false
    @State private var kept = 0
    @Environment(\.dynamicTypeSize) private var letters
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                head.frame(maxWidth: .infinity, alignment: .leading)
                Button { withAnimation(Motion.quick) { reader.marking(false) } } label: { Text("Done").type(.headline).foregroundStyle(Color.brand).padding(.horizontal, Space.s).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("mark-done")
            }
            if let t = reader.markTrouble { Text(t).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("mark-trouble") }
            if let p = reader.picked {
                HStack(spacing: Space.s) {
                    ForEach(FileMark.Colour.allCases, id: \.self) { c in dot(c) }
                    Spacer(minLength: 0)
                    if let m = reader.chosen { Button { work { await reader.unlight(m) } } label: { Label("Remove", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("mark-remove") }
                }
                .disabled(isBusy)
                // All of them in sight: a tool past the edge is one nobody finds. Very large letters keep the one row, or the page would be gone.
                if letters.isAccessibilitySize { ScrollView(.horizontal) { HStack(spacing: Space.s) { tools(p) } }.scrollIndicators(.hidden) } else { FlowRow(spacing: Space.s) { tools(p) } }
            } else {
                Picker(selection: Binding { reader.byArea } set: { reader.byArea = $0; reader.forgetPicked() }) { Text("Words").tag(false); Text("An area").tag(true) } label: { Text("What to mark") }.pickerStyle(.segmented).accessibilityIdentifier("mark-kind")
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).glassEffect(.regular, in: .rect(cornerRadius: 26)).frame(maxWidth: 640)
        .sensoryFeedback(.success, trigger: kept)
        .accessibilityElement(children: .contain).accessibilityIdentifier("mark-bar")
    }
    @ViewBuilder private var head: some View {
        if let p = reader.picked {
            if p.words.isEmpty { Text("An area on page \(p.page)").type(.detail, digits: true).foregroundStyle(Color.ink) } else { Text(verbatim: p.words).type(.detail).foregroundStyle(Color.ink).lineLimit(2).accessibilityIdentifier("marked-words") }
        } else if reader.isFindingWords { HStack(spacing: Space.s) { ProgressView(); Text("Getting the words of this file…").type(.detail).foregroundStyle(Color.ink) } }
        else { (reader.byArea ? Text("Draw a box over what you want to mark.") : Text("Draw a finger over the words.")).type(.detail).foregroundStyle(Color.ink) }
    }
    private func dot(_ c: FileMark.Colour) -> some View {
        let isOn = reader.chosen?.colour == c
        return Button { work { await reader.light(c, note: nil, doubt: nil) } } label: {
            Circle().fill(Color(uiColor: c.ink)).frame(width: 28, height: 28).overlay { if isOn { Image(systemName: "checkmark").font(.footnote.bold()).foregroundStyle(.black) } }.frame(width: Size.tap, height: Size.tap).contentShape(.rect)
        }
        .accessibilityLabel(Text("Mark in \(Text(c.name))")).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("mark-\(c.rawValue)")
    }
    @ViewBuilder private func tools(_ p: PickedWords) -> some View {
        tool("Note", "note.text", .note)
        tool("Doubt", "questionmark.circle", .doubt)
        if !p.words.isEmpty {
            tool("Card with gaps", "rectangle.dashed", .gaps)
            tool("Look up", "character.book.closed", .look)
            tool("Explain", "sparkles", .explain)
            ReadAloudButton(words: p.words)
        }
        if reader.isSearchable { tool("Draft questions", "wand.and.stars", .draft) }
    }
    private func tool(_ name: LocalizedStringResource, _ symbol: String, _ w: MarkWork) -> some View {
        Button { open(w) } label: { Label { Text(name) } icon: { Image(systemName: symbol) }.type(.detail).foregroundStyle(Color.ink).padding(.horizontal, Space.m).frame(minHeight: Size.tap).background(Color.track, in: .capsule).contentShape(.capsule) }.accessibilityIdentifier("tool-\(w.rawValue)")
    }
    private func work(_ job: @escaping () async -> Bool) {
        isBusy = true
        Task { if await job() { kept += 1 }; isBusy = false }
    }
}

/// The sheet for each of them.
struct MarkSheet: View {
    let work: MarkWork, reader: any MarkDesk, file: OwnFile
    /// As it was when the sheet opened: the page below may let go of it.
    let picked: PickedWords
    var body: some View {
        switch work {
        case .note, .doubt: MarkWriting(isDoubt: work == .doubt, reader: reader, picked: picked)
        case .gaps: GapCardSheet(file: file, picked: picked)
        case .look: LookUpSheet(picked: picked)
        case .explain: ExplainSheet(file: file, page: picked.page > 0 ? picked.page : reader.page, given: picked.words)
        case .draft: DraftQuestionsSheet(from: DraftFrom(wish: DraftWish(from: .file(file.id, pages: file.pages), course: file.course?.id, page: picked.page > 0 ? picked.page : reader.page), title: file.title))
        }
    }
}

private struct MarkedQuote: View {
    let words: String
    var body: some View {
        if !words.isEmpty { Text(verbatim: words).type(.body).foregroundStyle(Color.muted).lineLimit(6).padding(.leading, Space.m).overlay(alignment: .leading) { Capsule().fill(Color.brand).frame(width: 3) }.accessibilityIdentifier("quote") }
    }
}

/// A note or a doubt about a place in the file.
private struct MarkWriting: View {
    let isDoubt: Bool, reader: any MarkDesk, picked: PickedWords
    @State private var text = ""
    @State private var id = UUID().uuidString.lowercased()
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    private var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var body: some View {
        NavigationStack {
            SmallPage(title: isDoubt ? "A doubt about this" : "A note about this", line: picked.page > 0 ? Text("Page \(picked.page)") : Text(reader.book.title)) {
                MarkedQuote(words: picked.words)
                WritingBox(title: isDoubt ? "What is not clear?" : "Your note", text: $text, lines: 4...12).accessibilityIdentifier("mark-text")
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isEmpty || isBusy).accessibilityIdentifier("mark-save")
                Text(isDoubt ? "It goes to your doubts, with the page and the words." : "It goes to your notes, with the page and the words.").type(.detail).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand).interactiveDismissDisabled(!isEmpty)
    }
    private func save() {
        isBusy = true; trouble = nil
        Task {
            do { try await reader.write(text.trimmingCharacters(in: .whitespacesAndNewlines), isDoubt: isDoubt, id: id); dismiss() } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

/// The marked sentence as a card: the words that are touched become its gaps.
private struct GapCardSheet: View {
    let file: OwnFile, picked: PickedWords
    @State private var sentence: GapSentence
    @State private var course: String?
    @State private var chapter: String?
    @State private var isBusy = false
    @State private var isSaved = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    init(file: OwnFile, picked: PickedWords) {
        self.file = file; self.picked = picked
        _sentence = State(initialValue: GapSentence(picked.words)); _course = State(initialValue: file.course?.id); _chapter = State(initialValue: file.chapter?.id)
    }
    private var isReady: Bool { sentence.count > 0 && sentence.count <= OwnBlanks.most && course != nil }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Card with gaps", line: Text("Touch the words to hide.")) {
                if isSaved {
                    Label("The card is in your questions", systemImage: "checkmark").type(.headline).foregroundStyle(Color.right).card().accessibilityIdentifier("gap-saved")
                    Button { dismiss() } label: { Text("Back to the page") }.buttonStyle(MainButton())
                } else { making }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
        .task {
            let p = PracticeModel.shared
            p.follow(model); await p.loadCourses()
            if course == nil, p.inUse.count == 1 { course = p.inUse[0].id }
        }
        .task(id: course) { await PracticeModel.shared.loadTopics(of: course) }
    }
    @ViewBuilder private var making: some View {
        FlowRow(spacing: Space.xs) {
            ForEach(sentence.words.indices, id: \.self) { i in
                let isOn = sentence.hidden.contains(i)
                Button { withAnimation(Motion.quick) { if isOn { sentence.hidden.remove(i) } else { sentence.hidden.insert(i) } } } label: {
                    Text(verbatim: sentence.words[i]).type(isOn ? .headline : .body).foregroundStyle(isOn ? Color.onBrand : Color.ink).padding(.horizontal, Space.s).frame(minHeight: Size.tap).background(isOn ? Color.brand : Color.track, in: .rect(cornerRadius: 10))
                }
                .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("gap-word-\(i)")
            }
        }
        .card()
        if sentence.count > OwnBlanks.most { Text("At most \(OwnBlanks.most) gaps.").type(.detail).foregroundStyle(Color.wrong) }
        AIAsk(title: "Suggest words to hide", id: "gap-suggest", line: Text("Only this sentence goes to AI. You decide what is hidden.")) { [words = sentence.words.joined(separator: " ")] api, key, _ in try await api.gaps(for: words, token: key) } shown: { found, again in
            Suggested(found: found, sentence: $sentence); again
        }
        PracticeCoursePick(course: Binding { course } set: { course = $0; chapter = nil })
        if let all = course.flatMap({ PracticeModel.shared.topics[$0] }), !all.isEmpty {
            Menu {
                Picker(selection: $chapter) { Text("No chapter").tag(String?.none); ForEach(all, id: \.id) { t in Text(verbatim: t.name).tag(String?.some(t.id)) } } label: { Text("Chapter") }
            } label: {
                HStack { (all.first { $0.id == chapter }.map { Text(verbatim: $0.name) } ?? Text("No chapter")).type(.body).foregroundStyle(Color.ink).lineLimit(1); Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }
                    .padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
            }
        }
        if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save the card") } }.buttonStyle(MainButton()).disabled(!isReady || isBusy).accessibilityIdentifier("gap-save")
    }
    private func save() {
        guard let course else { return }
        isBusy = true; trouble = nil
        Task {
            do {
                try await PracticeModel.shared.ask { [sentence, chapter] in try await $0.gapCard(sentence, course: course, chapter: chapter, file: file.id, page: picked.page, token: $1) }
                PracticeModel.shared.changed(); withAnimation(Motion.settle) { isSaved = true }
            } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}
private struct Suggested: View {
    let found: [String]
    @Binding var sentence: GapSentence
    @State private var none = false
    var body: some View {
        Text(none ? "AI found nothing to hide here." : "AI chose the coloured words. Touch one to change it.").type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("gap-suggested")
            .onChange(of: found, initial: true) { var s = sentence; none = s.hide(found) == 0; withAnimation(Motion.quick) { sentence = s } }
    }
}

/// The marked word in the dictionary and in the student's own glossary.
private struct LookUpSheet: View {
    let picked: PickedWords
    @State private var term: String
    @State private var words = Loaded<WordOrder>()
    @State private var own: [OwnTerm] = []
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    init(picked: PickedWords) { self.picked = picked; _term = State(initialValue: picked.term) }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Look up", line: Text(verbatim: term)) {
                let singles = picked.singles
                if !singles.isEmpty {
                    FlowRow(spacing: Space.s) {
                        ForEach(Set(singles + [picked.term]).sorted { $0.count > $1.count }, id: \.self) { w in Choice(text: Text(verbatim: w), isOn: w == term) { term = w } }
                    }
                }
                SectionTitle(title: "Dictionary")
                if let order = words.value {
                    if order.isEmpty { NoMeaning(words: term).card() } else { OrderedWords(order: order) }
                } else if words.trouble == nil { WaitingRows(hasPicture: false) }
                if let t = words.trouble { TroubleCard(trouble: t) { Task { await load() } } }
                if !own.isEmpty {
                    SectionTitle(title: "My glossary")
                    ForEach(own) { t in VStack(alignment: .leading, spacing: Space.xs) { Text(verbatim: t.term).type(.headline).foregroundStyle(Color.ink); Text(verbatim: t.meaning).type(.body).foregroundStyle(Color.ink) }.frame(maxWidth: .infinity, alignment: .leading).card() }
                }
                Text("For study. Check important facts against your course sources.").type(.detail).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand).task(id: term) { await load() }
    }
    private func load() async {
        let l = LearningModel.shared, now = term; l.follow(model); words = .init()
        do { let f = try await l.lookUp(DictionaryQuery(words: now)); if now == term { words.take(WordOrder(Array(f.list.words.prefix(8)), f.plain)) } } catch { if now == term { words.fail(error) } }
        if let all = try? await l.ask({ try await $0.ownTerms(token: $1) }), now == term { own = Array(all.filter { $0.has(now) }.prefix(5)) }
    }
}

/// Every mark in the file, page by page. One taken away stays in its row until the list is closed.
struct MarksList: View {
    let reader: any MarkDesk, go: (FileMark) -> Void
    @State private var gone: [FileMark] = []
    @State private var isBusy = false
    @State private var moved: MarksMoved?
    var body: some View {
        let now = (reader.lights.filter { !$0.isOld } + gone).sorted { ($0.page ?? 0, $0.places.first?.minY ?? 0) < ($1.page ?? 0, $1.places.first?.minY ?? 0) }, old = reader.lights.filter(\.isOld)
        if now.isEmpty, old.isEmpty {
            Text(reader.book.own?.kind == .epub ? "Nothing is marked yet. Hold a finger on a word, then choose a colour." : "Nothing is marked yet. Touch the pen under the page and draw a finger over the words.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center).padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityIdentifier("no-marks")
        } else {
            List {
                if let t = reader.markTrouble { Text(t).type(.detail).foregroundStyle(Color.wrong).listRowBackground(Color.card) }
                Section { ForEach(now) { m in row(m, isGone: gone.contains(m)) } }
                if let moved { Text("Moved: \(moved.moved). Not found again: \(moved.left).").type(.detail, digits: true).foregroundStyle(Color.muted).listRowBackground(Color.card) }
                if !old.isEmpty {
                    Section {
                        ForEach(old) { m in row(m, isGone: false) }
                        if reader.book.own?.kind != .epub { Button { move() } label: { if isBusy { ProgressView() } else { Text("Move them to this version").type(.headline).foregroundStyle(Color.brand) } }.disabled(isBusy).listRowBackground(Color.card).accessibilityIdentifier("marks-move") }
                    } header: { Text("From an older version of this file").type(.caption) }
                }
            }
            .scrollContentBackground(.hidden)
        }
    }
    private func row(_ m: FileMark, isGone: Bool) -> some View {
        HStack(spacing: Space.m) {
            Button { go(m) } label: {
                HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                    Circle().fill(Color(uiColor: m.colour.ink)).frame(width: 12, height: 12).accessibilityLabel(Text(m.colour.name))
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(spacing: Space.s) {
                            (m.page.map { Text("Page \($0)") } ?? Text("In this book")).type(.caption, digits: true).foregroundStyle(Color.muted)
                            if m.note != nil { Image(systemName: "note.text").accessibilityLabel(Text("Has a note")) }
                            if m.doubt != nil { Image(systemName: "questionmark.circle").accessibilityLabel(Text("Has a doubt")) }
                        }
                        .font(.caption).foregroundStyle(Color.muted)
                        (m.quote.map { Text(verbatim: $0) } ?? Text("An area on page \(m.page ?? 1)")).type(.body, digits: m.quote == nil).foregroundStyle(Color.ink).lineLimit(3)
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .disabled(m.isOld).accessibilityIdentifier("light-row")
            Button { change(m, isGone) } label: { Image(systemName: isGone ? "arrow.uturn.backward" : "trash").foregroundStyle(isGone ? Color.brand : Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(isGone ? Text("Put it back") : Text("Remove")).disabled(isBusy).accessibilityIdentifier(isGone ? "light-back" : "light-remove")
        }
        .buttonStyle(.plain).opacity(isGone ? 0.5 : 1).listRowBackground(Color.card)
    }
    private func change(_ m: FileMark, _ isGone: Bool) {
        isBusy = true
        Task {
            if isGone { if await reader.relight(m) { gone.removeAll { $0.id == m.id } } } else if await reader.unlight(m), !m.isOld { gone.append(m) }
            isBusy = false
        }
    }
    private func move() { isBusy = true; Task { moved = await reader.moveOldLights(); isBusy = false } }
}
