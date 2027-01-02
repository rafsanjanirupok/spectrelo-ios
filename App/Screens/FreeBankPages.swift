import SpectreloCore
import SwiftUI

// The free question bank. Its name and the line under it come from the server; while the server sends no banks, no way leads here.

extension PaperLabel {
    /// The name has its year in it already.
    var words: Text { if let name { Text(verbatim: name) } else if let year { Text("Paper \(number) · \(Text(verbatim: String(year)))") } else { Text("Paper \(number)") } }
}
extension Exam {
    /// A row of the past exams: the paper, or what the exam was about.
    func freeName(_ l: AppLanguage) -> Text {
        guard let b = bank else { return name }
        if let p = b.paper { return Text("\(p.words) · \(Text("No. \(p.number)"))") }
        if b.chapters.count == 1 { return Text(verbatim: b.chapters[0].name(l)) }
        return b.chapters.count > 3 ? Text("\(Text("\(b.chapters.count) chapters")) · \(Text(subject.name))") : Text(verbatim: b.chapters.map { $0.name(l) }.joined(separator: " · "))
    }
}

/// Subject, first or second paper, and the number: many papers share a name.
struct FreeLine: View {
    let paper: PaperLabel
    var hasSubject = true
    var body: some View {
        let half = paper.paper.map { $0 == 1 ? Text("First paper") : Text("Second paper") }, number = Text("No. \(paper.number)"), subject = Text(Subject(free: paper.subject).name)
        switch (hasSubject, half) {
        case (true, let h?): Text("\(subject) · \(h) · \(number)")
        case (true, nil): Text("\(subject) · \(number)")
        case (false, let h?): Text("\(h) · \(number)")
        case (false, nil): number
        }
    }
}

struct FreeBankView: View {
    @Environment(AppModel.self) private var model
    @State private var chosen: String?
    @State private var desk: ExamDesk?
    init(first: String? = nil) { _chosen = State(initialValue: first) }
    var body: some View {
        let exams = model.exams, free = exams.free, banks = free?.banks ?? [], l = model.language.rawValue
        SmallPage(title: TypeStyle.own(free?.name(l) ?? ""), line: Text(verbatim: free?.about(l) ?? "")) {
            if let r = free?.running { GoingCard(exam: r, clock: free?.clock) { desk = ExamDesk(.going(r.id, .free), exams: exams) } }
            if free == nil { if let t = exams.trouble { TroubleCard(trouble: t) { Task { await exams.load() } } } else { WaitingRows() } }
            else if banks.isEmpty { Text("This is closed at the moment. Your past exams are kept. You can open them again when it is open.").type(.body).foregroundStyle(Color.ink).card() }
            if let bank = banks.first(where: { $0.id == chosen ?? free?.startWith }) ?? banks.first {
                if banks.count > 1 {
                    Picker(selection: Binding { bank.id } set: { chosen = $0 }.animation(Motion.quick)) { ForEach(banks) { b in (b.language == "bn" ? Text("Bangla version") : Text("English version")).tag(b.id) } } label: { Text("Version") }.pickerStyle(.segmented).accessibilityIdentifier("free-version")
                    Text("The two versions have different questions. An exam is always from one of them.").type(.detail).foregroundStyle(Color.muted)
                }
                SectionTitle(title: "Subjects")
                VStack(spacing: 0) {
                    ForEach(bank.subjects) { s in
                        let chapters = s.papers.flatMap(\.chapters)
                        NavigationLink(value: BankPage.freeSubject(bank: bank.id, s.subject)) {
                            LinkRow(symbol: s.subject.symbol, subject: s.subject, title: s.subject.name) { Text("Tried \(chapters.count { $0.best != nil }) of \(chapters.count) chapters") }
                        }
                        .accessibilityIdentifier("free-\(s.subject.free)")
                        if s.id != bank.subjects.last?.id { RowLine(inset: 72) }
                    }
                }
                .buttonStyle(.plain).rows()
                SectionTitle(title: "Yours")
                VStack(spacing: 0) {
                    NavigationLink(value: BankPage.freeResults) { LinkRow(symbol: "chart.bar.fill", subject: .chemistry, title: "Past exams") { Text("Every exam you handed in") } }.accessibilityIdentifier("free-results")
                    RowLine(inset: 72)
                    NavigationLink(value: BankPage.freeSaved) { LinkRow(symbol: "bookmark.fill", subject: .physics, title: "Bookmarks") { Text("Questions you kept") } }.accessibilityIdentifier("free-saved")
                    if exams.boards?.boards.contains(where: { $0.id == bank.id }) == true { RowLine(inset: 72); BoardDoor(key: bank.id) }
                }
                .buttonStyle(.plain).rows()
            }
        }
        .refreshable { await exams.load() }
        .modifier(DeskCover(desk: $desk))
    }
}

/// One subject: an exam from its chapters, or its papers as they were held.
struct FreeSubjectView: View {
    let bankID: String, subject: Subject
    private enum Part: Hashable { case chapters, papers }
    @Environment(AppModel.self) private var model
    @State private var part = Part.chapters
    @State private var isWritten = false
    @State private var ticked: Set<String> = []
    @State private var wanted: Int?
    @State private var desk: ExamDesk?
    @State private var papers: [FreePaper]?
    @State private var trouble: SignInTrouble?
    @State private var isShort = false
    @State private var opened: String?

    private var bank: FreeBank? { model.exams.free?.banks.first { $0.id == bankID } }
    private var halves: [ExamBank.Paper] { bank?.subjects.first { $0.subject == subject }?.papers ?? [] }
    private func there(_ c: ExamBank.Chapter) -> Int { isWritten ? c.cq : c.mcq }
    private var picked: [(ExamBank.Chapter, ExamBank.Paper)] { halves.flatMap { p in p.chapters.filter { ticked.contains($0.id) && there($0) > 0 }.map { ($0, p) } } }
    private var sizes: [Int] { FreeBank.sizes(isWritten: isWritten, there: picked.reduce(0) { $0 + there($1.0) }, most: (isWritten ? model.exams.free?.mostCQ : model.exams.free?.mostMCQ) ?? (isWritten ? 10 : 100)) }
    private var count: Int { if let wanted, sizes.contains(wanted) { wanted } else { FreeBank.usual(isWritten: isWritten, of: sizes) } }

    var body: some View {
        SmallPage(title: subject.name, line: bank.map { $0.language == "bn" ? Text("Bangla version") : Text("English version") } ?? Text(verbatim: "")) {
            if bank == nil, model.exams.free != nil { Text("This is closed at the moment. Your past exams are kept. You can open them again when it is open.").type(.body).foregroundStyle(Color.ink).card() } else {
            Picker(selection: $part.animation(Motion.quick)) { Text("Chapters").tag(Part.chapters); Text("Question papers").tag(Part.papers) } label: { Text("Kind of exam") }.pickerStyle(.segmented).accessibilityIdentifier("free-part")
            switch part { case .chapters: chapters; case .papers: whole }
            }
        }
        .foot { if part == .chapters, bank != nil, !picked.isEmpty { go } }
        .task(id: part) { if part == .papers, papers == nil { await load() } }
        .modifier(DeskCover(desk: $desk)).onChange(of: desk == nil) { if desk == nil, papers != nil { Task { await load() } } }
        .sensoryFeedback(.selection, trigger: ticked)
    }

    // MARK: Chapters

    @ViewBuilder private var chapters: some View {
        HStack(spacing: Space.s) {
            Choice(text: Text("MCQ"), isOn: !isWritten) { isWritten = false; wanted = nil }.accessibilityIdentifier("free-mcq")
            Choice(text: Text("Written"), isOn: isWritten) { isWritten = true; wanted = nil }.accessibilityIdentifier("free-cq")
        }
        if picked.isEmpty { Text("Tick the chapters for one mixed exam.").type(.detail).foregroundStyle(Color.muted) }
        let filled = halves.flatMap(\.chapters).filter { there($0) > 0 }
        if halves.count > 1, filled.count <= ExamBank.most { all(filled, "The whole subject, both papers", "free-whole") }
        ForEach(halves) { p in
            SectionTitle(title: TypeStyle.own(p.name(model.language)))
            VStack(spacing: 0) {
                all(p.chapters.filter { there($0) > 0 }, "The whole paper", "free-half-\(p.id)")
                ForEach(p.chapters) { c in
                    let on = ticked.contains(c.id) && there(c) > 0
                    if c.id != p.chapters.first?.id || p.chapters.contains(where: { there($0) > 0 }) { RowLine(inset: 72) }
                    Button { withAnimation(Motion.quick) { if ticked.contains(c.id) { ticked.remove(c.id) } else if picked.count < ExamBank.most { ticked.insert(c.id) } } } label: {
                        HStack(spacing: 0) {
                            ExamRow(subject: subject, percent: c.best, title: Text(verbatim: c.line(model.language))) { Text("\(there(c)) questions") }
                            tick(on)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(there(c) == 0).opacity(there(c) == 0 ? 0.5 : 1).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("chapter-\(c.id)")
                }
            }
            .rows()
        }
        if picked.count >= ExamBank.most { Text("One exam holds up to \(ExamBank.most) chapters.").type(.detail, digits: true).foregroundStyle(Color.muted) }
    }
    /// Every chapter of a paper, or of the subject, with one tap; a second tap takes them off.
    @ViewBuilder private func all(_ list: [ExamBank.Chapter], _ words: LocalizedStringResource, _ id: String) -> some View {
        let ids = Set(list.map(\.id)), on = !ids.isEmpty && ids.isSubset(of: ticked)
        if !ids.isEmpty {
            Button { withAnimation(Motion.quick) { if on { ticked.subtract(ids) } else if ids.union(picked.map(\.0.id)).count <= ExamBank.most { ticked.formUnion(ids) } else { ticked = ids } } } label: {
                HStack(spacing: Space.m) { Text(words).type(.headline).foregroundStyle(Color.brand).multilineTextAlignment(.leading); Spacer(minLength: 0) }
                    .padding(.leading, Space.l).frame(minHeight: Size.row).overlay(alignment: .trailing) { tick(on) }.contentShape(.rect)
            }
            .buttonStyle(.plain).background(id == "free-whole" ? Color.card : .clear, in: .rect(cornerRadius: Size.panel)).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier(id)
        }
    }
    private func tick(_ on: Bool) -> some View { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(on ? Color.brand : .muted).padding(.trailing, Space.l).accessibilityHidden(true) }

    private var go: some View {
        let sizes = sizes, count = count
        return HStack(spacing: Space.s) {
            if sizes.count > 1 {
                Menu {
                    Picker(selection: Binding { count } set: { wanted = $0 }) { ForEach(sizes, id: \.self) { n in (n == sizes.last ? Text("All that fit: \(n)") : Text("\(n) questions")).tag(n) } } label: { Text("How many questions") }
                } label: {
                    HStack(spacing: Space.xs) { Text(count, format: .number).type(.headline, digits: true); Image(systemName: "chevron.up.chevron.down").font(.caption.bold()).accessibilityHidden(true) }.foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.track, in: .capsule)
                }
                .accessibilityLabel(Text("How many questions")).accessibilityValue(Text(count, format: .number)).accessibilityIdentifier("free-count")
            }
            Button { desk = ExamDesk(.bank(BankChoice(free: picked, isWritten: isWritten, count: count)), exams: model.exams) } label: { Text("Go on with \(count) questions") }
                .buttonStyle(MainButton()).accessibilityIdentifier("free-go")
        }
    }

    // MARK: Whole papers

    @ViewBuilder private var whole: some View {
        if let papers {
            let full = papers.count(where: \.isFull), rows = papers.filter { $0.isFull != isShort }
            Picker(selection: $isShort.animation(Motion.quick)) { Text("Full (\(full))").tag(false); Text("Short (\(papers.count - full))").tag(true) } label: { Text("Size of the paper") }.pickerStyle(.segmented).accessibilityIdentifier("free-size")
            (isShort ? Text("Smaller papers, with fewer than 20 MCQs.") : Text("Papers with 20 MCQs or more. The questions stand as they did on the paper.")).type(.detail).foregroundStyle(Color.muted)
            if rows.isEmpty { Text("No papers here yet.").type(.body).foregroundStyle(Color.muted).card() } else {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { p in
                        paper(p)
                        if p.id != rows.last?.id { RowLine(inset: 72) }
                    }
                }
                .rows()
            }
        } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { WaitingRows() }
    }
    @ViewBuilder private func paper(_ p: FreePaper) -> some View {
        let isOpen = opened == p.id
        Button { withAnimation(Motion.quick) { opened = isOpen ? nil : p.id } } label: {
            HStack(spacing: 0) {
                ExamRow(subject: subject, percent: p.mcq?.best.map { Int($0.rounded()) }, title: p.label.words) { FreeLine(paper: p.label, hasSubject: false) }
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).padding(.trailing, Space.l).accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed")).accessibilityIdentifier("free-paper-\(p.id)")
        if isOpen {
            VStack(spacing: Space.s) {
                if let h = p.mcq { half(h, p, isWritten: false) }
                if let h = p.cq { half(h, p, isWritten: true) }
            }
            .padding(.horizontal, Space.l).padding(.bottom, Space.l)
        }
    }
    private func half(_ h: FreePaper.Half, _ p: FreePaper, isWritten: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(isWritten ? "Written" : "MCQ").type(.headline).foregroundStyle(Color.ink)
                    Text("\(Text("\(h.questions) questions")), \(h.minutes) min").type(.detail, digits: true).foregroundStyle(Color.muted)
                    if h.hidden > 0 { Text("Questions left out: \(h.hidden)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                }
                Spacer(minLength: 0)
                Button { if let c = BankChoice(free: p, isWritten: isWritten) { desk = ExamDesk(.bank(c), exams: model.exams) } } label: { Text("Take it").type(.headline).foregroundStyle(Color.onBrand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.brand, in: .capsule) }
                    .buttonStyle(PressStyle()).disabled(h.questions == 0).accessibilityIdentifier("take-\(p.id)-\(isWritten ? "cq" : "mcq")")
            }
            if let last = h.last { Button { desk = ExamDesk(.past(last, .free), exams: model.exams) } label: { Text("See the last result").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("last-\(p.id)-\(isWritten ? "cq" : "mcq")") }
        }
        .padding(Space.m).background(Color.track, in: .rect(cornerRadius: Size.inner))
    }
    private func load() async {
        do { let p = try await model.exams.ask { try await $0.freePapers(of: bankID, subject, token: $1) }; withAnimation(papers == nil ? nil : Motion.quick) { papers = p; if p.allSatisfy({ !$0.isFull }) { isShort = true } }; trouble = nil } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
}
