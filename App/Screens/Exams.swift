import SpectreloCore
import SwiftUI

/// The pages behind the exam tab's rows.
enum ExamPage: Hashable { case again, saved, ranking }

struct ExamsView: View {
    @Environment(AppModel.self) private var model
    @State private var subject = Subject.physics
    @State private var paper = 1
    @State private var desk: ExamDesk?
    @State private var path = NavigationPath()
    @Namespace private var space

    private var exams: ExamsModel { model.exams }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let running = exams.list?.running { GoingCard(exam: running, clock: exams.list?.clock) { desk = ExamDesk(.going(running.id, .chapters), exams: exams) }.matchedTransitionSource(id: "going", in: space) }
                    if let t = exams.trouble { TroubleCard(trouble: t) { Task { await exams.load() } } }
                    chooser
                    bank
                    if let list = exams.list { chapters(list) } else if exams.trouble == nil { WaitingRows().accessibilityLabel(Text("Loading the chapters")) }
                    if exams.list != nil { yours }
                    OtherDoors()
                }
                .page()
            }
            .refreshable { await exams.load() }
            .tabPage("Exams", line: Text("One exam at a time"), count: 1) {
                ToolbarItem(placement: .topBarTrailing) { NavigationLink(value: SidePage.results) { Image(systemName: "chart.bar") }.accessibilityLabel(Text("My results")).accessibilityIdentifier("results") }
            }
            .navigationDestination(for: SidePage.self) { _ in ResultsView() }
            .navigationDestination(for: PlanPlace.self) { PlanPlaceView(place: $0) }
            .navigationDestination(for: BankPage.self) { BankPageView(page: $0) }
            .navigationDestination(for: ExamPage.self) { switch $0 { case .again: AgainView(); case .saved: SavedQuestionsView(); case .ranking: LeaderboardPage(first: BoardLine.chapters) } }
        }
        .modifier(DeskCover(desk: $desk, space: space))
        .onChange(of: exams.wants, initial: true) { _, s in if let s { exams.wants = nil; path = NavigationPath(); if let l = exams.list, l.subjects().contains(s) { subject = s; if !l.papers(of: s).contains(paper) { paper = l.papers(of: s).first ?? 1 } } else { subject = s } } }
        .onChange(of: exams.opens, initial: true) { _, p in
            guard let p else { return }; exams.opens = nil; path = NavigationPath(exams.path(to: p))
            // Found before the banks were here: once more when they are.
            if exams.free == nil || exams.bank == nil { Task { await exams.load(); if path.count <= 1 { path = NavigationPath(exams.path(to: p)) } } }
        }
        .task { LearningModel.shared.follow(model); if LearningModel.shared.studies == nil { await LearningModel.shared.loadStudies() } }
        .task { await exams.load(); openForPictures() }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Engineering MCQ").type(.heading)
                Text("The whole chapter, 2 minutes for each question").type(.detail).opacity(0.85)
            }
            FlowRow(spacing: Space.s) {
                ForEach(exams.list?.subjects() ?? [], id: \.self) { s in
                    let on = subject == s
                    Button { withAnimation(Motion.quick) { subject = s; if let l = exams.list, !l.papers(of: s).contains(paper) { paper = l.papers(of: s).first ?? 1 } } } label: {
                        Text(s.name).type(.headline).foregroundStyle(on ? Color.night : .white)
                            .padding(.horizontal, Space.l).frame(minHeight: Size.tap)
                            .background { Capsule().fill(on ? s.light : .white.opacity(0.14)) }
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("subject-\(s.rawValue)")
                }
            }
            Picker(selection: $paper.animation(Motion.quick)) { Text("First paper").tag(1); Text("Second paper").tag(2) } label: { Text("Paper") }
                .pickerStyle(.segmented).environment(\.colorScheme, .dark).accessibilityIdentifier("paper")
        }
        .foregroundStyle(.white).padding(Space.l).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.field, in: .rect(cornerRadius: Size.panel))
        .sensoryFeedback(.selection, trigger: subject)
    }

    /// The bank of the student's batch, or that there is one. Nothing stands here until it is known.
    @ViewBuilder private var bank: some View {
        if let b = exams.bank, !b.banks.isEmpty || b.comesWith != nil {
            NavigationLink(value: BankPage.bank) {
                LinkRow(symbol: b.banks.isEmpty ? "lock.fill" : "square.stack.3d.up.fill", subject: .maths, title: "Exam bank") {
                    if b.running != nil { Text("An exam is open") } else if let c = b.comesWith, b.banks.isEmpty { Text("Comes with \(Text(verbatim: c.title))") } else { Text("MCQ and CQ sets of your batch") }
                }
            }
            .buttonStyle(.plain).rows().accessibilityIdentifier("bank")
        }
        if LearningModel.shared.isInFront("free_bank") { free }
    }
    /// The papers open to everybody, by the name the server gives them. Nothing of it while it is closed.
    @ViewBuilder private var free: some View {
        if let f = exams.free, f.isOpen {
            NavigationLink(value: BankPage.free) {
                LinkRow(symbol: "doc.on.doc.fill", subject: .physics, title: TypeStyle.own(f.name(model.language.rawValue))) { f.running != nil ? Text("An exam is open") : Text("Whole papers, or an exam from the chapters you choose. Free.") }
            }
            .buttonStyle(.plain).rows().accessibilityIdentifier("free-bank")
        }
    }

    @ViewBuilder private func chapters(_ list: ExamList) -> some View {
        let rows = list.chapters(of: subject, paper: paper)
        if rows.isEmpty { Text("No chapters here yet.").type(.body).foregroundStyle(Color.muted).card() } else {
            VStack(spacing: 0) {
                ForEach(rows) { c in
                    Button { desk = ExamDesk(.chapter(c), exams: exams) } label: {
                        ExamRow(subject: c.subject, percent: c.best, title: Text(verbatim: c.title)) {
                            if let b = c.best { Text("Best \(Text(percent: b)), \(Text("\(c.count ?? 0) questions"))") } else { Text("Not tried yet, \(Text("\(c.count ?? 0) questions"))") }
                        }
                    }
                    .buttonStyle(.plain).matchedTransitionSource(id: c.id, in: space).accessibilityIdentifier("chapter-\(c.id)")
                    if c.id != rows.last?.id { RowLine(inset: 72) }
                }
            }
            .rows()
        }
    }

    @ViewBuilder private var yours: some View {
        SectionTitle(title: "Yours")
        VStack(spacing: 0) {
            NavigationLink(value: ExamPage.again) {
                LinkRow(symbol: "arrow.counterclockwise", subject: .chemistry, title: "Try again") { if let c = exams.counts { c.wrong + c.skipped > 0 ? Text("\(c.wrong + c.skipped) questions wrong or skipped") : Text("Nothing left here. Well done.") } }
            }
            .accessibilityIdentifier("again-page")
            RowLine(inset: 72)
            NavigationLink(value: ExamPage.saved) { LinkRow(symbol: "bookmark.fill", subject: .physics, title: "Bookmarks") { Text("Questions you kept") } }.accessibilityIdentifier("saved-page")
            if exams.boards?.boards.contains(where: { $0.id == BoardLine.chapters }) == true { RowLine(inset: 72); BoardDoor(key: BoardLine.chapters) }
        }
        .buttonStyle(.plain).rows()
    }

    /// The pictures open a page straight away.
    private func openForPictures() {
        guard model.isDemo, desk == nil, path.isEmpty else { return }
        switch UserDefaults.standard.string(forKey: "screen") {
        case "exam-rules": desk = exams.list?.chapters.first.map { ExamDesk(.chapter($0), exams: exams) }
        case "exam": desk = exams.list?.chapters.first.map { ExamDesk(.chapter($0), exams: exams) }; Task { await desk?.open() }
        case "result": desk = ExamDesk(.past("past1", .chapters), exams: exams)
        case "bank": path.append(BankPage.bank)
        case "bank-chapter": path.append(BankPage.bank); path.append(BankPage.paper(bank: "bank1", paper: "phy1")); path.append(BankPage.chapter(bank: "bank1", paper: "phy1", chapter: "b1"))
        case "bank-result": desk = ExamDesk(.past("bpast0", .bank), exams: exams)
        case "exam-again": path.append(ExamPage.again)
        case "exam-saved": path.append(ExamPage.saved)
        case "exam-ranking": path.append(ExamPage.ranking)
        default: break
        }
    }
}

extension Text {
    init(percent: Int) { self.init(Double(percent) / 100, format: .percent.precision(.fractionLength(0))) }
}

extension Exam {
    /// A chapter's own title, or what was tried again.
    var name: Text {
        if let bank, bank.isFree { return bank.paper?.words ?? (bank.isWritten ? Text("Written") : Text("Mixed exam")) }
        if let bank { return bank.title.map { Text(verbatim: $0) } ?? Text("Mixed exam") }
        guard let retry else { return Text(verbatim: chapter.title) }
        if retry.chapter != nil, !chapter.title.isEmpty { return Text("Again: \(chapter.title)") }
        if let s = retry.subject { return Text("Again: \(Text(s.name))") }
        return Text("Again: all chapters")
    }
    var subject: Subject { retry?.subject ?? chapter.subject }
}

/// Opens an exam over the page, out of the row that was tapped, and brings the page up to date when it closes.
struct DeskCover: ViewModifier {
    @Binding var desk: ExamDesk?
    var space: Namespace.ID?
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $desk) { d in
            if let space, let id = d.source { ExamDeskView(desk: d).navigationTransition(.zoom(sourceID: id, in: space)) } else { ExamDeskView(desk: d) }
        }
    }
}

/// A ring with the best result, a title and a line.
struct ExamRow<Line: View>: View {
    let subject: Subject, percent: Int?, title: Text
    @ViewBuilder let line: Line
    var body: some View {
        HStack(spacing: Space.m) {
            ZStack {
                Circle().stroke(subject.light.opacity(0.35), lineWidth: 5)
                if let percent {
                    Circle().trim(from: 0, to: Double(percent) / 100).stroke(subject.light, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                    Text(percent, format: .number).type(.caption, digits: true).foregroundStyle(Color.ink).minimumScaleFactor(0.6).padding(.horizontal, Space.xs)
                } else { Image(systemName: "play.fill").font(.footnote).foregroundStyle(subject.text) }
            }
            .frame(width: Size.tap, height: Size.tap).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                title.type(.headline).foregroundStyle(Color.ink)
                line.type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

struct LinkRow<Line: View>: View {
    let symbol: String, subject: Subject, title: LocalizedStringResource
    @ViewBuilder let line: Line
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.night).frame(width: Size.tap, height: Size.tap).background(subject.light, in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).type(.headline).foregroundStyle(Color.ink)
                line.type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// The exam that is open already, first on the page.
struct GoingCard: View {
    let exam: Exam, clock: ExamClock?, open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.m) {
                Image(systemName: exam.pausedAt != nil ? "pause.circle.fill" : "timer").font(.title).foregroundStyle(exam.subject.text).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    (exam.pausedAt != nil ? Text("You have a paused exam") : Text("Your exam is running")).type(.headline).foregroundStyle(Color.ink)
                    exam.name.type(.detail).foregroundStyle(Color.muted)
                    if let clock { TimelineView(.periodic(from: .now, by: 1)) { _ in Text("\(Text(clock: clock.seconds())) left").type(.detail, digits: true).foregroundStyle(Color.muted) } }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("Go on").type(.headline).foregroundStyle(Color.onBrand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.brand, in: .capsule)
            }
            .card()
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("going")
    }
}

struct TroubleCard: View {
    let trouble: SignInTrouble, again: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            TroubleText(trouble: trouble).foregroundStyle(Color.ink)
            Button(action: again) { Text("Try again") }.buttonStyle(MainButton()).accessibilityIdentifier("again")
        }
        .card()
    }
}

extension Text {
    /// Minutes and seconds, with hours only when there are some.
    init(clock seconds: Int) { self.init(Duration.seconds(seconds), format: .time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond)) }
}

extension Subject {
    /// The drawing that stands for the subject where there is no book cover.
    var motif: Cover.Motif { switch self { case .physics: .waves; case .chemistry: .lattice; case .maths: .field; case .biology: .orbit; case .ict: .lattice; case .bangla: .waves; case .english: .field } }
}

/// Lays chips in lines, as many in each as fit.
struct FlowRow: Layout {
    var spacing: CGFloat
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity, lines = place(subviews, width)
        return CGSize(width: proposal.width ?? lines.map(\.x).max() ?? 0, height: lines.last.map { $0.y + $0.height } ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, spot) in zip(subviews, place(subviews, b.width)) { view.place(at: CGPoint(x: b.minX + spot.x, y: b.minY + spot.y), proposal: .unspecified) }
    }
    private func place(_ subviews: Subviews, _ width: CGFloat) -> [(x: CGFloat, y: CGFloat, height: CGFloat)] {
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0
        return subviews.map { v in
            let s = v.sizeThatFits(.unspecified)
            if x > 0, x + s.width > width { x = 0; y += line + spacing; line = 0 }
            defer { x += s.width + spacing; line = max(line, s.height) }
            return (x, y, s.height)
        }
    }
}
