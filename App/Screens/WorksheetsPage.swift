import SpectreloCore
import SwiftUI

extension Worksheet.Block.Kind {
    var name: LocalizedStringResource { switch self { case .aims: "Learning goals"; case .question: "Question"; case .lines: "Lines to write on"; case .box: "Answer box"; case .picture: "Picture" } }
    var symbol: String { switch self { case .aims: "target"; case .question: "checklist"; case .lines: "text.alignleft"; case .box: "square"; case .picture: "photo" } }
}

/// The student's worksheets, of every subject or of one.
struct WorksheetsPage: View {
    var course: String?
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[Worksheet]>()
    @State private var only: String?
    @State private var makes = false
    @State private var place: String?
    @State private var gone: TakenOut?
    @State private var say = Say()
    var body: some View {
        let whole = all.value ?? [], mine = whole.filter { !$0.isAway && (course == nil || $0.courseID == course) }, shown = mine.filter { only == nil || $0.courseID == only }
        let subjects = Dictionary(mine.compactMap(\.course).map { ($0.id, $0.name) }) { a, _ in a }.sorted { $0.value < $1.value }
        SmallPage(title: "Worksheets", line: Text("Make a sheet for a chapter, fill it in here or on paper, then check your answers.")) {
            if let gone { TakenOutRow(thing: gone) { back(gone) } }
            Button { makes = true } label: { Label("New worksheet", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("worksheet-add")
            if subjects.count > 1 { FlowRow(spacing: Space.s) { ForEach(subjects, id: \.key) { s in Choice(text: Text(verbatim: s.value), isOn: only == s.key) { only = only == s.key ? nil : s.key } } } }
            if all.value != nil {
                if mine.isEmpty { EmptyCard(symbol: "doc.text", words: "No worksheets yet. Choose a chapter and some of your questions, add space to write, then print it or fill it in here.") }
                ForEach(shown) { row($0) }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            let away = whole.filter { $0.isAway && (course == nil || $0.courseID == course) }.map { AwayThing($0) }
            AwayList(turn: "\(away.map(\.id)) \(LearningModel.key(model))") { away } bring: { id in try await PracticeModel.shared.ask { try await $0.put(id, in: .worksheets, away: false, token: $1) } } changed: { await load() }
        }
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); await load() }.refreshable { await load() }.says(say)
        .onChange(of: place) { if place == nil { Task { await load() } } }
        .navigationDestination(item: $place) { WorksheetPage(id: $0) { t in withAnimation(Motion.settle) { gone = t } } }
        .sheet(isPresented: $makes) { WorksheetEditor(given: WorksheetDraft(course: course ?? only)) { w in place = w.id; await load() } }
    }
    private func load() async { do { all.take(try await PracticeModel.shared.ask { try await $0.worksheets(token: $1) }) } catch { all.fail(error) } }
    private func back(_ t: TakenOut) { Task { do { try await PracticeModel.shared.ask { try await $0.restore(t.id, in: .worksheets, token: $1) }; withAnimation(Motion.settle) { gone = nil }; await load() } catch { say(error) } } }
    private func row(_ w: Worksheet) -> some View {
        Button { place = w.id } label: {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(verbatim: w.title).type(.headline).foregroundStyle(Color.ink)
                if let c = w.course { Text(verbatim: [c.name, w.topic?.name].compactMap { $0 }.joined(separator: " · ")).type(.detail).foregroundStyle(Color.muted) }
                if w.toAnswer > 0 {
                    ProgressLine(part: Double(w.done) / Double(w.toAnswer)).accessibilityHidden(true)
                    Text("Answered: \(w.done) of \(w.toAnswer)").type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                FlowRow(spacing: Space.m) {
                    Text("Questions: \(w.asked)")
                    if let at = w.changed { Text("Changed \(Text(at, format: .relative(presentation: .named)))") }
                    if w.isShown { Label("Answers shown", systemImage: "eye") }
                }
                .type(.caption, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).card().contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("worksheet-\(w.id)")
    }
}

/// Fill it in, see the answers, print it.
struct WorksheetPage: View {
    let gone: (TakenOut) -> Void
    @State private var desk: WorksheetDesk
    @State private var edits = false
    @State private var picks = false
    @State private var isBusy = false
    @State private var paper: URL?
    @State private var say = Say()
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    init(id: String, gone: @escaping (TakenOut) -> Void) { self.gone = gone; _desk = State(initialValue: WorksheetDesk(id)) }
    var body: some View {
        let w = desk.sheet.value
        SmallPage(title: w.map { TypeStyle.own($0.title) } ?? "Worksheet", line: Text(verbatim: [w?.course?.name, w?.topic?.name].compactMap { $0 }.joined(separator: " · "))) {
            if let w { sheet(w) } else if let t = desk.sheet.trouble { TroubleCard(trouble: t) { Task { await desk.load() } } } else { WaitingRows() }
        }
        .toolbar { if let w { ToolbarItemGroup { print(w); menu(w) } } }
        .task { await desk.load() }.refreshable { await desk.load() }.says(say)
        .onDisappear { desk.flush() }.onChange(of: phase) { desk.flush() }
        .onChange(of: desk.merges) { if desk.both > 0 { say("Another device changed \(desk.both) of these answers too. Both versions are kept, so check them.") } else { say("Answers from another device were added to yours.") } }
        .sheet(isPresented: $edits) { if let w { WorksheetEditor(given: WorksheetDraft(w), known: w.questions, hasPicture: w.picture != nil || w.hasOldPicture) { desk.take($0); desk.write(); say("Saved") } } }
        .sheet(isPresented: $picks) { PicturePickSheet { p in act { try await $0.put(picture: p.id, on: desk.id, token: $1) } } }
    }
    @ViewBuilder private func sheet(_ w: Worksheet) -> some View {
        HStack(spacing: Space.s) {
            switch desk.state {
            case .saved: Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.right); Text("All answers are saved")
            case .saving: ProgressView(); Text("Saving…")
            case .offline: Image(systemName: "wifi.slash"); Text("No internet. Your answers stay on this phone and are saved later.")
            case .failed: Image(systemName: "exclamationmark.circle").foregroundStyle(Color.wrong); Text("Not saved yet. Your answers stay on this phone.")
            }
            Spacer(minLength: 0)
            if desk.state == .failed || desk.state == .offline { Button { desk.flush() } label: { Text("Try again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
        }
        .type(.detail).foregroundStyle(Color.muted).frame(minHeight: Size.tap).accessibilityElement(children: .contain).accessibilityIdentifier("worksheet-state")
        if let paper {
            HStack(spacing: Space.l) {
                Button { PaperPress.print(paper, name: w.title) } label: { Label("Print", systemImage: "printer") }.accessibilityIdentifier("paper-print")
                ShareLink(item: paper) { Label("Save or share the file", systemImage: "square.and.arrow.up") }.accessibilityIdentifier("paper-file")
            }
            .type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).card(Space.m)
        }
        if !w.instructions.isEmpty { Text(verbatim: w.instructions).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) }
        if w.isShown {
            let s = w.score(desk.answers)
            if s.of > 0 { Text("Right: \(s.right) of \(s.of) that can be marked").type(.headline, digits: true).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).card(Space.m).accessibilityIdentifier("worksheet-score") }
        }
        if w.blocks.isEmpty {
            EmptyCard(symbol: "doc.text", words: "This sheet is empty. Add goals, questions or space to write.")
            Button { edits = true } label: { Text("Edit the sheet") }.buttonStyle(MainButton())
        }
        let numbers = w.numbers
        ForEach(w.blocks) { part($0, w, numbers[$0.id] ?? 0) }
        if w.blocks.contains(where: { $0.kind == .question }) {
            Button { act { try await $0.show(worksheet: desk.id, !w.isShown, token: $1) } } label: { Label(w.isShown ? "Hide the answers" : "Show the answers", systemImage: w.isShown ? "eye.slash" : "eye") }
                .buttonStyle(MainButton(fill: w.isShown ? .card : .brand, text: w.isShown ? .ink : .onBrand)).disabled(isBusy).accessibilityIdentifier("worksheet-show")
        }
        Text("Answers here stay with the sheet. They do not change your practice results or your reviews.").type(.detail).foregroundStyle(Color.muted)
    }
    @ViewBuilder private func part(_ b: Worksheet.Block, _ w: Worksheet, _ number: Int) -> some View {
        switch b.kind {
        case .aims:
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Learning goals").type(.headline).foregroundStyle(Color.ink)
                ForEach(w.goals) { g in Label { Text(verbatim: g.text).foregroundStyle(Color.ink) } icon: { Image(systemName: "target").foregroundStyle(Color.brand) }.type(.body) }
                if w.goals.isEmpty { Text(w.courseID == nil && w.topicID == nil ? "Choose a subject for this sheet to see its learning goals." : "No learning goals yet. Add them on the page of the subject.").type(.detail).foregroundStyle(Color.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).card()
        case .question:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Question \(number)").type(.headline, digits: true).foregroundStyle(Color.brand)
                if let q = w.question(b) { question(q, b, w) } else { Text("This question was deleted or cannot be shown any more.").type(.detail).foregroundStyle(Color.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .contain).accessibilityIdentifier("sheet-question-\(number)")
        case .lines, .box:
            let rows = b.kind == .lines ? b.lines : b.room.rows
            PracticeText(title: b.label.isEmpty ? "Write here" : TypeStyle.own(b.label), text: words(b.id), lines: min(rows, 12)...40).accessibilityIdentifier("sheet-\(b.kind.rawValue)")
        case .picture:
            if let p = w.picture {
                VStack(alignment: .leading, spacing: Space.xs) { ExamPictureView(picture: p.picture, exams: model.exams).id(p.id); Text(verbatim: [p.credit, p.licence].filter { !$0.isEmpty }.joined(separator: " · ")).type(.caption).foregroundStyle(Color.muted) }
            } else {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text(w.hasOldPicture ? "The picture of this sheet does not say where it is from. Choose it again to add that." : "No picture yet. Add a drawing to label or describe.").type(.detail).foregroundStyle(Color.muted)
                    Button { picks = true } label: { Label("Add a picture", systemImage: "photo") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(isBusy).accessibilityIdentifier("sheet-picture")
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }
    @ViewBuilder private func question(_ q: OwnQuestion, _ b: Worksheet.Block, _ w: Worksheet) -> some View {
        let a = desk.answers[b.id] ?? .init(), isShown = w.isShown
        PracticeStem(question: q, isOpen: isShown)
        ForEach(q.parts) { p in
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(verbatim: "(\(p.id)) \(p.prompt)").type(.headline).foregroundStyle(Color.ink)
                Text("Marks: \(Text(p.marks, format: .number))").type(.caption, digits: true).foregroundStyle(Color.muted)
                if isShown {
                    ForEach(Array(p.points.enumerated()), id: \.offset) { Text(verbatim: "• " + $1).type(.body).foregroundStyle(Color.ink) }
                    if let m = p.model, !m.isEmpty { Text("Model answer").type(.caption).foregroundStyle(Color.muted); Text(verbatim: m).type(.body).foregroundStyle(Color.ink) }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        if q.kind == .statements, !q.options.isEmpty {
            PracticeStatements(question: q, response: PracticeResponse(selected: a.options), isOpen: isShown, isFixed: isShown) { change in give(b.id, change) { $0.options } put: { $0.options = $1 } }
        } else if !q.options.isEmpty {
            if q.kind == .several, !isShown { Text("Choose all that are right").type(.detail).foregroundStyle(Color.muted) }
            ForEach(q.options) { o in
                PracticeOption(question: q, option: o, mark: PracticeMark(o.id, picked: a.options.contains(o.id), key: q.key.right, isAnswered: isShown), isShown: false) {
                    // On a sheet a choice can also be taken back.
                    withAnimation(Motion.quick) { desk.give(b.id) { x in if x.options == [o.id] { x.options = [] } else { var r = PracticeResponse(selected: x.options); r.pick(o.id, in: q); x.options = r.selected } } }
                }
                .disabled(isShown)
            }
        } else if q.kind == .sum {
            PracticeSum(question: q, response: PracticeResponse(selected: a.text.isEmpty ? [] : [a.text]), isFixed: isShown) { change in give(b.id, change) { $0.text.isEmpty ? [] : [$0.text] } put: { $0.text = $1.first ?? "" } }
        } else {
            PracticeText(title: "Write your answer", text: words(b.id), lines: (q.kind == .written ? 6 : 3)...30, isFixed: isShown).accessibilityIdentifier("sheet-answer")
        }
        if isShown {
            switch Worksheet.mark(q, a) {
            case .right: result("Right", "checkmark.circle.fill", .right)
            case .wrong: result("Not right yet", "xmark.circle.fill", .wrong)
            case .empty: result("Not answered", "minus.circle", .muted)
            case nil: EmptyView()
            }
            PracticeKey(question: q)
        }
    }
    private func result(_ words: LocalizedStringResource, _ symbol: String, _ tone: Color) -> some View { Label { Text(words) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(tone) }
    /// The answer parts of practice speak of one list of choices; the sheet keeps words and choices.
    private func give(_ id: String, _ change: (inout PracticeResponse) -> Void, from: (Worksheet.Answer) -> [String], put: (inout Worksheet.Answer, [String]) -> Void) {
        desk.give(id) { a in var r = PracticeResponse(selected: from(a)); change(&r); put(&a, r.selected) }
    }
    private func words(_ id: String) -> Binding<String> { Binding { desk.answers[id]?.text ?? "" } set: { t in desk.give(id) { $0.text = String(t.prefix(Worksheet.Answer.most)) } } }

    private func print(_ w: Worksheet) -> some View {
        Menu {
            Button("Blank copy", systemImage: "doc") { make(w, .blank) }.accessibilityIdentifier("paper-blank")
            Button("With my answers", systemImage: "doc.text") { make(w, .mine) }
            if w.isShown { Button("With my answers and the right ones", systemImage: "doc.text.magnifyingglass") { make(w, .key) }.accessibilityIdentifier("paper-key") }
        } label: { if isBusy { ProgressView() } else { Image(systemName: "printer") } }.disabled(isBusy).accessibilityLabel(Text("On paper")).accessibilityIdentifier("worksheet-paper")
    }
    private func menu(_ w: Worksheet) -> some View {
        Menu {
            Button("Edit the sheet", systemImage: "pencil") { edits = true }.accessibilityIdentifier("worksheet-edit")
            Button(w.picture == nil ? "Add a picture" : "Change the picture", systemImage: "photo") { picks = true }
            if w.picture != nil || w.hasOldPicture { Button("Remove the picture", systemImage: "xmark") { act { try await $0.put(picture: nil, on: desk.id, token: $1) } } }
            Divider()
            Button(w.isAway ? "Bring it back to the list" : "Put it away", systemImage: w.isAway ? "tray.and.arrow.up" : "archivebox") { leave(w, away: !w.isAway) }
            Button("Move to the trash", systemImage: "trash", role: .destructive) { leave(w, away: nil) }
        } label: { Image(systemName: "ellipsis") }.disabled(isBusy).accessibilityLabel(Text("More")).accessibilityIdentifier("worksheet-more")
    }
    private func act(_ work: @escaping (API, String) async throws -> Worksheet) {
        isBusy = true
        Task { do { let new = try await PracticeModel.shared.ask(work); withAnimation(Motion.settle) { desk.take(new) }; desk.write(); paper = nil } catch { say(error) }; isBusy = false }
    }
    private func leave(_ w: Worksheet, away: Bool?) {
        isBusy = true
        Task {
            do {
                try await PracticeModel.shared.ask { if let away { try await $0.put(w.id, in: .worksheets, away: away, token: $1) } else { try await $0.delete(w.id, in: .worksheets, token: $1) } }
                if away == nil { gone(TakenOut(id: w.id, name: w.title)) }
                dismiss()
            } catch { say(error) }
            isBusy = false
        }
    }
    private func make(_ w: Worksheet, _ copy: WorksheetPaper.Copy) {
        isBusy = true
        Task {
            if let u = await WorksheetPaper.file(w, answers: desk.answers, copy: copy, language: model.language, exams: model.exams) { withAnimation(Motion.settle) { paper = u }; PaperPress.print(u, name: w.title) } else { say("The file could not be made. Please try again.") }
            isBusy = false
        }
    }
}

/// What goes on the sheet, in which order.
struct WorksheetEditor: View {
    let given: WorksheetDraft, known: [String: OwnQuestion], hasPicture: Bool, saved: (Worksheet) async -> Void
    @State private var draft: WorksheetDraft
    @State private var pool = Loaded<[OwnQuestion]>()
    @State private var find = ""
    @State private var most = 20
    init(given: WorksheetDraft, known: [String: OwnQuestion] = [:], hasPicture: Bool = false, saved: @escaping (Worksheet) async -> Void) {
        self.given = given; self.known = known; self.hasPicture = hasPicture; self.saved = saved; _draft = State(initialValue: given)
    }
    var body: some View {
        let practice = PracticeModel.shared, topics = draft.course.flatMap { practice.topics[$0] } ?? []
        PlanSheet(title: given.id == nil ? "New worksheet" : "Edit the sheet", save: given.id == nil ? "Make the sheet" : "Save", canSave: draft.isReady, isChanged: draft != given) {
            let d = draft; await saved(try await PracticeModel.shared.ask { try await $0.save(worksheet: d, token: $1) })
        } fields: {
            PlanField(name: "Title, for example: Algebra, week 3", limit: 200, text: $draft.title).accessibilityIdentifier("worksheet-title")
            PracticeCoursePick(course: Binding { draft.course } set: { draft.course = $0; draft.topic = nil }, none: "No subject")
            if !topics.isEmpty { PlanLine(name: "Chapter") { Picker(selection: $draft.topic) { Text("The whole subject").tag(String?.none); ForEach(topics, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") } } }
            PlanField(name: "Instructions (optional), for example a time limit", limit: 2000, text: $draft.instructions, isLong: true)
            Text("Parts, in order").type(.headline)
            if draft.blocks.isEmpty { Text("No parts yet. Add some below.").type(.detail).foregroundStyle(Color.muted) }
            ForEach(Array(draft.blocks.enumerated()), id: \.element.id) { i, b in part(b, i) }
            let isFull = draft.blocks.count >= WorksheetDraft.most
            FlowRow(spacing: Space.s) {
                ForEach([Worksheet.Block.Kind.aims, .lines, .box, .picture], id: \.self) { k in
                    Button { withAnimation(Motion.settle) { draft.blocks.append(.init(k)) } } label: { Label { Text(k.name) } icon: { Image(systemName: "plus") }.type(.detail).foregroundStyle(Color.brand) }
                        .buttonStyle(.bordered).disabled(isFull || (k == .aims || k == .picture) && draft.blocks.contains { $0.kind == k }).accessibilityIdentifier("part-add-\(k.rawValue)")
                }
            }
            questions(isFull)
        }
        .task { if practice.courses.value == nil { await practice.loadCourses() } }
        .task(id: "\(draft.course ?? "") \(draft.topic ?? "") \(practice.changes)") {
            guard let c = draft.course else { pool = Loaded(); return }
            await practice.loadTopics(of: c); let f = OwnQuestionFilter(course: c, topic: draft.topic)
            do { let v = try await practice.ask { try await $0.ownQuestions(f, token: $1) }; if !Task.isCancelled { pool.take(v) } } catch { if !Task.isCancelled { pool.fail(error) } }
        }
    }
    private func part(_ b: Worksheet.Block, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 0) {
                Label { (b.kind == .question ? Text(verbatim: line(b.question) ?? String(localized: "Question")) : Text(b.kind.name)).type(.headline).lineLimit(2) } icon: { Image(systemName: b.kind.symbol).foregroundStyle(Color.brand) }
                Spacer(minLength: Space.s)
                small("arrow.up", "Move part \(i + 1) up", i > 0) { draft.move(i, by: -1) }
                small("arrow.down", "Move part \(i + 1) down", i < draft.blocks.count - 1) { draft.move(i, by: 1) }
                small("minus.circle", "Take part \(i + 1) out", true) { draft.blocks.removeAll { $0.id == b.id } }
            }
            if b.kind == .lines || b.kind == .box { PlanField(name: "Heading (optional)", limit: 300, text: at(b.id, \.label)) }
            if b.kind == .lines { Stepper(value: at(b.id, \.lines), in: 1...30) { Text("Lines: \(b.lines)").type(.body, digits: true) } }
            if b.kind == .box { Picker(selection: at(b.id, \.room)) { Text("Small").tag(Worksheet.Block.Room.s); Text("Medium").tag(Worksheet.Block.Room.m); Text("Large").tag(Worksheet.Block.Room.l) } label: { Text("Size of the box") }.pickerStyle(.segmented) }
            if b.kind == .picture, !hasPicture { Text("Add the picture on the sheet itself, after saving.").type(.detail).foregroundStyle(Color.muted) }
        }
        .card(Space.m)
    }
    private func small(_ symbol: String, _ name: LocalizedStringResource, _ can: Bool, _ act: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.settle) { act() } } label: { Image(systemName: symbol).foregroundStyle(can ? Color.brand : .muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(!can).accessibilityLabel(Text(name))
    }
    /// A part that was just taken out may still be asked once.
    private func at<T: Sendable>(_ id: String, _ k: WritableKeyPath<Worksheet.Block, T> & Sendable) -> Binding<T> {
        Binding { (draft.blocks.first { $0.id == id } ?? .init(.lines))[keyPath: k] } set: { v in if let i = draft.blocks.firstIndex(where: { $0.id == id }) { draft.blocks[i][keyPath: k] = v } }
    }
    private func line(_ q: String?) -> String? { q.flatMap { id in (pool.value?.first { $0.id == id } ?? known[id])?.line } }
    @ViewBuilder private func questions(_ isFull: Bool) -> some View {
        let words = find.trimmingCharacters(in: .whitespaces), all = pool.value ?? [], shown = words.isEmpty ? all : all.filter { $0.line.localizedStandardContains(words) }, chosen = draft.chosen
        Text("Questions").type(.headline)
        if draft.course == nil { Text("Choose a subject to take questions from your own bank.").type(.detail).foregroundStyle(Color.muted) } else if pool.value == nil {
            if let t = pool.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) } else { ProgressView().frame(maxWidth: .infinity) }
        } else {
            if all.isEmpty { Text("No questions here yet. Add some to your own questions first.").type(.detail).foregroundStyle(Color.muted) } else {
                if all.count > 5 { FindField(text: $find, name: "Find a question") }
                Text("Chosen: \(chosen.count)").type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            ForEach(shown.prefix(most)) { q in
                let on = chosen.contains(q.id)
                Button { withAnimation(Motion.settle) { draft.toggle(question: q.id) } } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: on ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(on ? Color.brand : .muted)
                        VStack(alignment: .leading, spacing: 0) { Text(verbatim: q.line).type(.body).foregroundStyle(Color.ink).lineLimit(3); if let k = q.kind { Text(k.name).type(.caption).foregroundStyle(Color.muted) } }.multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .card(Space.m).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).disabled(isFull && !on).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("sheet-pick-\(q.id)")
            }
            if shown.count > most { Button { most += 20 } label: { Text("Show more").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
            if all.count < 5 { FileQuestionsPart(course: draft.course) }
        }
    }
}
