import SpectreloCore
import SwiftUI

/// The pages of the exam bank, by the ids of what they show: their numbers stay fresh when an exam closes.
enum BankPage: Hashable { case bank, bankOf(String), freeOf(String), paper(bank: String, paper: String), chapter(bank: String, paper: String, chapter: String), results, saved, free, freeSubject(bank: String, Subject), freeResults, freeSaved }

struct BankPageView: View {
    let page: BankPage
    var body: some View {
        switch page {
        case .bank: BankView()
        case .bankOf(let id): BankView(first: id)
        case .freeOf(let id): FreeBankView(first: id)
        case .paper(let b, let p): BankPaperView(bankID: b, paperID: p)
        case .chapter(let b, let p, let c): BankChapterView(bankID: b, paperID: p, chapterID: c)
        case .results: ResultsView(home: .bank)
        case .saved: SavedQuestionsView(home: .bank)
        case .free: FreeBankView()
        case .freeSubject(let b, let s): FreeSubjectView(bankID: b, subject: s)
        case .freeResults: ResultsView(home: .free)
        case .freeSaved: SavedQuestionsView(home: .free)
        }
    }
}

// MARK: Names

private func pick(_ title: String, _ english: String?, _ language: AppLanguage) -> String { language == .bangla ? title : english.flatMap { $0.isEmpty ? nil : $0 } ?? title }
extension ExamBank.Paper { func name(_ l: AppLanguage) -> String { pick(title, titleEn, l) } }
extension ExamBank.Chapter {
    func name(_ l: AppLanguage) -> String { pick(title, titleEn, l) }
    func line(_ l: AppLanguage) -> String { [number.formatted(.number.locale(l.locale)), name(l)].joined(separator: ". ") }
}
extension BankOf {
    func name(_ l: AppLanguage) -> String { pick(title, titleEn, l) }
    func paperName(_ l: AppLanguage) -> String { pick(paper, paperEn, l) }
}
extension BankChoice {
    var title: Text {
        if let paper { return paper.words }
        if set == nil { return isWritten ? Text("A new written exam") : Text("A new mixed exam") }
        if number == 0 { return isWritten ? Text("The same written set") : Text("The same MCQ set") }
        return Self.name(isWritten: isWritten, number: number, kind: kind)
    }
    static func name(isWritten: Bool, number: Int, kind: ExamBank.Kind?) -> Text { !isWritten ? Text("MCQ set \(number)") : kind == .engineering ? Text("Written set \(number)") : Text("CQ set \(number)") }
}

/// Which chapter an exam is from, or the chapters of a mixed one.
struct PlaceLine: View {
    let place: [BankOf]
    var countsMany = false
    @Environment(AppModel.self) private var model
    var body: some View {
        // A whole subject is twenty chapters and more: those are counted.
        if countsMany, place.count > 5 { Text("\(Text("\(place.count) chapters")) · \(Text(place[0].subject.name))") } else if place.count == 1 { Text(verbatim: "\(place[0].name(model.language)) · \(place[0].paperName(model.language))") } else { Text(verbatim: place.map { $0.name(model.language) }.formatted(.list(type: .and).locale(model.language.locale))).lineLimit(3) }
    }
}

// MARK: Questions

/// What a question says: its passage, its words, its picture and its statements.
struct QuestionWords: View {
    let question: ExamQuestion, exams: ExamsModel
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if question.isRich {
                if question.passage != nil || question.passagePicture != nil {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Passage").type(.caption).opacity(0.8)
                        if let p = question.passage { BankText(p, question.figures) }
                        if let p = question.passagePicture { ExamPictureView(picture: p, exams: exams) }
                    }
                    .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(.primary.opacity(0.07), in: .rect(cornerRadius: Space.m))
                }
                BankText(question.stem, question.figures)
            } else { MathText(question.stem) }
            if let p = question.picture { ExamPictureView(picture: p, exams: exams) }
            if !question.statements.isEmpty {
                ForEach(Array(question.statements.enumerated()), id: \.offset) { i, s in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text(verbatim: ExamQuestion.roman(i)).type(.body).frame(minWidth: 22, alignment: .trailing); BankText(s, question.figures) }
                }
                if !question.stem.contains(ExamQuestion.which) { Text(verbatim: ExamQuestion.which).type(.body) }
            }
        }
    }
}

struct OptionWords: View {
    let question: ExamQuestion, i: Int
    var body: some View { if question.isRich { BankText(question.options[i], question.figures, opensPictures: false) } else { MathText(question.options[i]) } }
}

/// One part of a written question, with the marks it is worth.
struct PartLine: View {
    let part: ExamPart, question: ExamQuestion
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            if !part.label.isEmpty { Text(verbatim: "\(part.label).").type(.headline) }
            if !part.question.isEmpty { BankText(part.question, question.figures).frame(maxWidth: .infinity, alignment: .leading) } else { Spacer(minLength: 0) }
            // The free bank's papers often give no marks; then none are made up.
            if let m = part.marks { Text("\(Int(m)) marks").type(.caption, digits: true).opacity(0.8) } else { Text("no marks given").type(.caption).opacity(0.8) }
        }
        .environment(\.layoutDirection, .leftToRight)
    }
}

struct ModelAnswer: View {
    let text: String, question: ExamQuestion
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Model answer").type(.caption).foregroundStyle(Color.right)
            BankText(text, question.figures).foregroundStyle(Color.ink)
        }
        .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.right.opacity(0.1), in: .rect(cornerRadius: Space.m))
    }
}

// MARK: A written exam after it was handed in

/// The model answers, and a mark for each part: the student's own, or the teacher's.
struct WrittenResult: View {
    let desk: ExamDesk, exam: Exam
    private var given: [GivenMark] { desk.marks.values.flatMap(\.self).compactMap(\.self) }
    private var sum: Double { given.reduce(0) { if case .number(let n) = $1 { $0 + n } else { $0 } } }
    private var hasWords: Bool { exam.questions.contains { $0.parts.contains { $0.marks == nil } } }
    private func said(_ w: OwnCheck) -> Int { given.count { $0 == .word(w) } }
    private var parts: Int { exam.questions.reduce(0) { $0 + $1.parts.count } }

    var body: some View {
        let b = exam.bank!, waits = b.isForTeacher && !b.isMarked
        if let sending = desk.sending { AddPagesCard(sending: sending) } else if waits {
            VStack(alignment: .leading, spacing: Space.s) {
                Label("Sent, waiting for the teacher", systemImage: "clock").type(.heading).foregroundStyle(Color.ink).accessibilityIdentifier("with-teacher")
                Text("The marks and the model answers stand here when the teacher is done.").type(.body).foregroundStyle(Color.ink)
                if desk.lost > 0 { Text("Photos that did not arrive in time: \(desk.lost)").type(.detail).foregroundStyle(Color.wrong) }
            }
            .card()
        } else {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(b.isForTeacher ? "The teacher's marks" : b.total == 0 ? "Your own check" : "Your own marks").type(.detail).foregroundStyle(Color.muted)
                if b.total > 0 { Text("\(Text(sum, format: .number)) of \(Text(b.total, format: .number))").type(.title, digits: true).foregroundStyle(Color.ink).contentTransition(.numericText()).accessibilityIdentifier("own-marks") }
                if hasWords { Text("Right: \(said(.right)), partly: \(said(.partly)), wrong: \(said(.wrong))").type(b.total == 0 ? .heading : .headline, digits: true).foregroundStyle(Color.ink).contentTransition(.numericText()).accessibilityIdentifier("own-checks") }
                if !b.isForTeacher {
                    (hasWords ? Text("\(given.count) of \(parts) parts checked") : Text("\(given.count) of \(parts) parts marked")).type(.detail, digits: true).foregroundStyle(Color.muted)
                    (!hasWords ? Text("Compare your paper with the model answer, and give each part a mark.") : b.total == 0 ? Text("Compare your answer with the model answer and say how it was. The paper gives no marks here, so there is no score. Nobody else checks it.") : Text("Compare your answer with the model answer and give each part a mark. Where the paper gives no marks, say right, partly or wrong.")).type(.body).foregroundStyle(Color.ink).padding(.top, Space.s)
                }
                if let t = desk.markTrouble { Text("Your mark was not saved. Choose it again.").type(.detail).foregroundStyle(Color.wrong); TroubleText(trouble: t).foregroundStyle(Color.muted) }
            }
            .card().animation(Motion.quick, value: given.count)
        }
        if b.nothingSent { Text("No photo reached the teacher, so nothing was sent. You give the marks yourself, and it does not count as a set you sent.").type(.body).foregroundStyle(Color.ink).card().accessibilityIdentifier("nothing-sent") }
        ForEach(Array(exam.questions.enumerated()), id: \.element.id) { i, q in
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: 0) { Text("Question \(i + 1)").type(.headline, digits: true).frame(maxWidth: .infinity, alignment: .leading); QuestionTools(desk: desk, question: q) }.padding(.top, -Space.s).padding(.trailing, -Space.m)
                QuestionWords(question: q, exams: desk.exams)
                ForEach(Array(q.parts.enumerated()), id: \.offset) { n, p in
                    PartLine(part: p, question: q).padding(.top, Space.s)
                    if let a = p.answer { ModelAnswer(text: a, question: q) }
                    if !waits {
                        let mine = desk.marks[q.id].flatMap { $0.indices.contains(n) ? $0[n] : nil }
                        if let most = p.marks { MarkRow(label: p.label, most: most, value: mine?.number, isFixed: b.isForTeacher) { desk.mark(q.id, part: n, $0.map(GivenMark.number)) }.accessibilityIdentifier("mark-\(q.id)-\(n)") }
                        else { CheckRow(number: i + 1, label: p.label, value: mine?.word, id: "check-\(q.id)-\(n)") { desk.mark(q.id, part: n, $0.map(GivenMark.word)) } }
                    }
                }
                if !waits { NoteCard(question: q) }
                if let sending = desk.sending { AnswerPhotos(pages: sending.pages, question: q.id, isFixed: false, load: desk.exams.page) } else if b.isForTeacher { SentPages(pages: b.photos[q.id] ?? [], load: desk.exams.page) }
                if let c = b.comments[q.id] { Text("The teacher says: \(Text(verbatim: c))").type(.body) }
                if let s = q.source { Text(verbatim: s).type(.caption).foregroundStyle(Color.muted) }
            }
            .foregroundStyle(Color.ink).card()
        }
    }
}

/// For a part the paper gives no marks for. A second tap takes the word back.
private struct CheckRow: View {
    let number: Int, label: String, value: OwnCheck?, id: String, set: (OwnCheck?) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("How was your answer?").type(.body).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) {
                ForEach(OwnCheck.allCases, id: \.self) { w in
                    let on = value == w
                    Button { withAnimation(Motion.quick) { set(on ? nil : w) } } label: {
                        Label { Text(w.name) } icon: { Image(systemName: w.symbol).accessibilityHidden(true) }.type(.headline).foregroundStyle(on ? Color.onBrand : .ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(on ? Color.brand : .track, in: .capsule)
                    }
                    .buttonStyle(PressStyle()).accessibilityLabel(Text("\(Text(w.name)), \(Text("Question \(number)")) \(Text(verbatim: label))")).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("\(id)-\(w.rawValue)")
                }
            }
        }
        .sensoryFeedback(.selection, trigger: value)
    }
}
extension OwnCheck {
    var name: LocalizedStringResource { switch self { case .right: "Right"; case .partly: "Partly"; case .wrong: "Wrong" } }
    var symbol: String { switch self { case .right: "checkmark"; case .partly: "circle.lefthalf.filled"; case .wrong: "xmark" } }
}

/// What a solution leaves open, said beside it.
struct NoteCard: View {
    let question: ExamQuestion
    var body: some View {
        if let n = question.note {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Note").type(.caption).foregroundStyle(Color.muted)
                BankText(n, question.figures).foregroundStyle(Color.ink)
            }
            .padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.track, in: .rect(cornerRadius: Space.m)).accessibilityElement(children: .contain).accessibilityIdentifier("note-\(question.id)")
        }
    }
}

private struct MarkRow: View {
    let label: String, most: Double, value: Double?, isFixed: Bool, set: (Double?) -> Void
    private func words(_ v: Double) -> Text { Text("\(Text(v, format: .number)) of \(Text(most, format: .number))") }
    var body: some View {
        HStack {
            Text(isFixed ? "The teacher's mark" : "My mark").type(.body).foregroundStyle(Color.ink)
            Spacer(minLength: Space.s)
            if isFixed { (value.map(words) ?? Text("Not marked")).type(.headline, digits: true) } else {
                Menu {
                    Picker(selection: Binding { value } set: { set($0) }) {
                        ForEach(Array(stride(from: most, through: 0, by: -0.5)), id: \.self) { words($0).tag(Double?.some($0)) }
                        Text("Not marked").tag(Double?.none)
                    } label: { Text("My mark") }
                } label: {
                    HStack(spacing: Space.xs) { (value.map(words) ?? Text("Give a mark")).type(.headline, digits: true); Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).accessibilityHidden(true) }
                        .foregroundStyle(value == nil ? Color.onBrand : .brand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(value == nil ? Color.brand : .track, in: .capsule)
                }
                .accessibilityLabel(Text("My mark \(Text(verbatim: label))")).accessibilityValue(value.map(words) ?? Text("Not marked"))
            }
        }
    }
}

// MARK: The bank

/// Papers of the chosen bank. Without a batch the page says what it comes with.
private struct BankView: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: String?
    @State private var desk: ExamDesk?
    init(first: String? = nil) { _chosen = State(initialValue: first) }
    var body: some View {
        let exams = model.exams, banks = exams.bank?.banks ?? []
        SmallPage(title: "Exam bank", line: Text("Exams for the members of your batch, chapter by chapter")) {
            if let r = exams.bank?.running { GoingCard(exam: r, clock: exams.bank?.clock) { desk = ExamDesk(.going(r.id, .bank), exams: exams) } }
            if let a = exams.bank?.adding { PhotosWaitCard(exam: a) { desk = ExamDesk(.past(a.id, .bank), exams: exams) } }
            if exams.bank == nil { if let t = exams.trouble { TroubleCard(trouble: t) { Task { await exams.load() } } } else { WaitingRows() } }
            if banks.count > 1 {
                Picker(selection: Binding { chosen ?? banks[0].id } set: { chosen = $0 }.animation(Motion.quick)) { ForEach(banks) { b in (b.kind == .engineering ? Text("Engineering") : Text("HSC")).tag(b.id) } } label: { Text("Which exams") }.pickerStyle(.segmented).accessibilityIdentifier("which-bank")
            }
            if let bank = banks.first(where: { $0.id == chosen }) ?? banks.first {
                SectionTitle(title: "Papers", isFirst: true)
                VStack(spacing: 0) {
                    ForEach(bank.papers) { p in
                        NavigationLink(value: BankPage.paper(bank: bank.id, paper: p.id)) {
                            LinkRow(symbol: p.subject.symbol, subject: p.subject, title: TypeStyle.own(p.name(model.language))) { Text("Tried \(p.chapters.count { $0.best != nil }) of \(p.chapters.count) chapters") }
                        }
                        .accessibilityIdentifier("paper-\(p.id)")
                        if p.id != bank.papers.last?.id { RowLine(inset: 72) }
                    }
                }
                .buttonStyle(.plain).rows()
            } else if exams.bank != nil {
                VStack(alignment: .leading, spacing: Space.m) {
                    Label("For members of the batch", systemImage: "lock").type(.heading).foregroundStyle(Color.ink)
                    (exams.bank?.comesWith.map { Text("These exams come with \(Text(verbatim: $0.title)).") } ?? Text("You have no exam bank at the moment.")).type(.body).foregroundStyle(Color.ink)
                    if exams.bank?.comesWith != nil { Button { model.getIt(nil, or: exams.bank?.comesWith?.title) } label: { Text("Get it") }.buttonStyle(MainButton()) }
                }
                .card()
            }
            if exams.bank != nil {
                SectionTitle(title: "Yours")
                VStack(spacing: 0) {
                    NavigationLink(value: BankPage.results) { LinkRow(symbol: "chart.bar.fill", subject: .chemistry, title: "Past exams") { Text("Every exam you handed in") } }.accessibilityIdentifier("bank-results")
                    if !banks.isEmpty {
                        RowLine(inset: 72)
                        NavigationLink(value: BankPage.saved) { LinkRow(symbol: "bookmark.fill", subject: .physics, title: "Bookmarks") { Text("Questions you kept") } }.accessibilityIdentifier("bank-saved")
                    }
                    if let id = chosen ?? banks.first?.id, exams.boards?.boards.contains(where: { $0.id == id }) == true { RowLine(inset: 72); BoardDoor(key: id) }
                }
                .buttonStyle(.plain).rows()
            }
        }
        .refreshable { await exams.load() }
        .modifier(DeskCover(desk: $desk))
    }
}

/// The chapters of one paper: one opens its page, several together make one mixed exam.
private struct BankPaperView: View {
    let bankID: String, paperID: String
    @Environment(AppModel.self) private var model
    @State private var isSeveral = false
    @State private var ticked: [String] = []
    @State private var desk: ExamDesk?
    var body: some View {
        let bank = model.exams.bank?.banks.first { $0.id == bankID }, paper = bank?.papers.first { $0.id == paperID }
        SmallPage(title: TypeStyle.own(paper?.name(model.language) ?? ""), line: isSeveral ? Text("Tick the chapters for one mixed exam.") : Text("Choose a chapter")) {
            if let bank, let paper {
                VStack(spacing: 0) {
                    ForEach(paper.chapters) { c in
                        Group {
                            if isSeveral {
                                let on = ticked.contains(c.id)
                                Button { withAnimation(Motion.quick) { if on { ticked.removeAll { $0 == c.id } } else if ticked.count < ExamBank.most { ticked.append(c.id) } } } label: {
                                    HStack(spacing: 0) { row(c, bank); Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.brand : .muted).padding(.trailing, Space.l).accessibilityHidden(true) }.contentShape(.rect)
                                }
                                .disabled(c.mcq == 0).accessibilityAddTraits(on ? .isSelected : [])
                            } else {
                                NavigationLink(value: BankPage.chapter(bank: bank.id, paper: paper.id, chapter: c.id)) { HStack(spacing: 0) { row(c, bank); Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).padding(.trailing, Space.l).accessibilityHidden(true) } }
                            }
                        }
                        .accessibilityIdentifier("chapter-\(c.id)")
                        if c.id != paper.chapters.last?.id { RowLine(inset: 72) }
                    }
                }
                .buttonStyle(.plain).rows().sensoryFeedback(.selection, trigger: ticked)
            }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Button { withAnimation(Motion.quick) { isSeveral.toggle(); ticked = [] } } label: { Text(isSeveral ? "Done" : "Choose several") }.accessibilityLabel(isSeveral ? Text("One chapter at a time") : Text("Several chapters together")).accessibilityIdentifier("several") } }
        .foot {
            if isSeveral, let bank, let paper {
                Button { desk = ExamDesk(.bank(BankChoice(mixed: paper.chapters.filter { ticked.contains($0.id) }.map { ($0, paper) }, kind: bank.kind)), exams: model.exams) } label: { ticked.isEmpty ? Text("Tick a chapter first") : Text("Go on with \(ticked.count) chapters") }
                    .buttonStyle(MainButton()).disabled(ticked.isEmpty).accessibilityIdentifier("go-several")
            }
        }
        .modifier(DeskCover(desk: $desk))
    }
    private func row(_ c: ExamBank.Chapter, _ bank: ExamBank) -> some View {
        ExamRow(subject: bank.papers.first { $0.id == paperID }?.subject ?? .physics, percent: c.best, title: Text(verbatim: c.line(model.language))) {
            c.cqSets == 0 ? Text("\(c.mcqSets) MCQ sets") : bank.kind == .engineering ? Text("\(c.mcqSets) MCQ sets, \(c.cqSets) written") : Text("\(c.mcqSets) MCQ sets, \(c.cqSets) CQ sets")
        }
    }
}

/// One chapter: new questions, or the ready sets with their best results.
private struct BankChapterView: View {
    let bankID: String, paperID: String, chapterID: String
    @Environment(AppModel.self) private var model
    @State private var sets: [ReadySet]?
    @State private var teacher: TeacherRule?
    @State private var trouble: SignInTrouble?
    @State private var desk: ExamDesk?
    var body: some View {
        let bank = model.exams.bank?.banks.first { $0.id == bankID }, paper = bank?.papers.first { $0.id == paperID }, chapter = paper?.chapters.first { $0.id == chapterID }
        SmallPage(title: TypeStyle.own(chapter?.name(model.language) ?? ""), line: Text(verbatim: paper?.name(model.language) ?? "")) {
            if let bank, let paper, let chapter {
                if let r = model.exams.bank?.running { GoingCard(exam: r, clock: model.exams.bank?.clock) { desk = ExamDesk(.going(r.id, .bank), exams: model.exams) } }
                if chapter.mcq > 0 {
                    Button { desk = ExamDesk(.bank(BankChoice(mixed: [(chapter, paper)], kind: bank.kind)), exams: model.exams) } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: "shuffle").font(.title2).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 0) { Text("A new mixed exam").type(.headline); Text("Up to \(min(25, chapter.mcq)) questions, different every time").type(.detail, digits: true).opacity(0.85) }.multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").font(.footnote.bold()).accessibilityHidden(true)
                        }
                        .foregroundStyle(Color.night).padding(Space.l).frame(minHeight: 76).background(paper.subject.light, in: .rect(cornerRadius: Size.panel)).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("mixed")
                }
                if let sets {
                    group("MCQ sets", sets.filter { !$0.isWritten }, bank, paper, chapter)
                    group(bank.kind == .engineering ? "Written sets" : "CQ sets", sets.filter(\.isWritten), bank, paper, chapter)
                } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { WaitingRows() }
            }
        }
        .task(id: chapter?.best) { await load() }
        .modifier(DeskCover(desk: $desk)).onChange(of: desk == nil) { if desk == nil { Task { await load() } } }
    }
    @ViewBuilder private func group(_ title: LocalizedStringResource, _ rows: [ReadySet], _ bank: ExamBank, _ paper: ExamBank.Paper, _ chapter: ExamBank.Chapter) -> some View {
        if !rows.isEmpty {
            SectionTitle(title: title)
            VStack(spacing: 0) {
                ForEach(rows) { s in
                    Button { desk = ExamDesk(.bank(BankChoice(s, in: chapter, of: paper, kind: bank.kind, teacher: teacher)), exams: model.exams) } label: {
                        ExamRow(subject: paper.subject, percent: s.best, title: BankChoice.name(isWritten: s.isWritten, number: s.number, kind: bank.kind)) { Text("\(Text("\(s.questions) questions")), \(s.minutes) min") }
                    }
                    .accessibilityIdentifier("set-\(s.id)")
                    .contextMenu { if let l = s.last { Button("See the last result", systemImage: "chart.bar") { desk = ExamDesk(.past(l, .bank), exams: model.exams) } } }
                    if s.id != rows.last?.id { RowLine(inset: 72) }
                }
            }
            .buttonStyle(.plain).rows()
        }
    }
    private func load() async {
        do { let s = try await model.exams.ask { try await $0.bankSets(chapter: chapterID, token: $1) }; teacher = s.teacher; withAnimation(sets == nil ? nil : Motion.quick) { sets = s.sets }; trouble = nil } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
}

extension Subject {
    /// A sign for the subject where there is no drawing of it.
    var symbol: String { switch self { case .physics: "atom"; case .chemistry: "flask.fill"; case .maths: "function"; case .biology: "leaf.fill"; case .ict: "desktopcomputer"; case .bangla: "character.book.closed.fill"; case .english: "textformat" } }
}
