import SpectreloCore
import SwiftUI

/// Mock exams made of the student's own questions: the list, and the way to a new one.
struct MocksPage: View {
    @State private var makes = false
    @State private var opened: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        let practice = PracticeModel.shared
        SmallPage(title: "Mock exams", line: Text("A paper from your own questions, against the clock. You see the answers only at the end.")) {
            if practice.isMadeUp, !model.isDemo { SampleNote() }
            if let t = practice.mocks.trouble { TroubleCard(trouble: t) { Task { await practice.loadMocks() } } }
            if let all = practice.mocks.value {
                if all.isEmpty { EmptyCard(symbol: "timer", words: "No mock exam yet. You need at least 10 questions the app can mark.") } else {
                    VStack(spacing: 0) {
                        ForEach(all) { m in
                            Button { opened = m.id } label: { MockRowLine(row: m) }.buttonStyle(.plain).accessibilityIdentifier("mock-\(m.id)")
                            if m.id != all.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if practice.mocks.trouble == nil { WaitingRows() }
        }
        .foot { Button { makes = true } label: { Label("New mock exam", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("mock-new") }
        .sheet(isPresented: $makes) { MockSetupSheet { opened = $0 } }
        .navigationDestination(item: $opened) { MockPage(id: $0) }
        .refreshable { await practice.loadMocks() }
        .task(id: "\(LearningModel.key(model)) \(practice.changes)") { practice.follow(model); await practice.loadMocks() }
    }
}

private struct MockRowLine: View {
    let row: MockRow
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: row.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2)
                Text("Questions: \(row.count), minutes: \(row.minutes)").type(.detail, digits: true).foregroundStyle(Color.muted)
                state.type(.detail, digits: true).foregroundStyle(row.status == .running ? Color.brand : .muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let s = row.score { Text("\(Text(s.marks, format: .number)) of \(Text(s.most, format: .number))").type(.headline, digits: true).foregroundStyle(Color.ink) }
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private var state: Text {
        switch row.status {
        case .draft: Text("Not started")
        case .running: Text("Running now")
        case .submitted: row.handedIn.map { Text("Handed in \(Text($0, format: .relative(presentation: .named)))") } ?? Text("Handed in")
        }
    }
}

extension MockPaper.Kind { var name: LocalizedStringResource { question?.name ?? "Any kind" } }
extension MockSure { var name: LocalizedStringResource { switch self { case .sure: "Sure"; case .unsure: "Not sure"; case .guess: "A guess" } } }
/// A part has the name the student gave it, or its number.
private func mockPart(_ p: MockPaper.Part?, _ i: Int) -> Text { p.flatMap { $0.title.isEmpty ? nil : Text(verbatim: $0.title) } ?? Text("Part \(i + 1)") }

// MARK: Setting one up

private struct MockSetupSheet: View {
    let made: (String) -> Void
    @State private var count: Int?
    @State private var trouble: SignInTrouble?
    @State private var isBusy = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        @Bindable var practice = PracticeModel.shared
        let setup = practice.mock, topics = setup.from.course.flatMap { practice.topics[$0] } ?? []
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    PracticeText(title: "Name (optional)", text: $practice.mock.title, lines: 1...2).accessibilityIdentifier("mock-title")
                    part("Subject") { PracticeCoursePick(course: Binding { practice.mock.from.course } set: { practice.mock.from.course = $0; practice.mock.from.topics = [] }, none: "All subjects") }
                    if !topics.isEmpty {
                        part("Chapters") { FlowRow(spacing: Space.s) { ForEach(topics, id: \.id) { t in Choice(text: Text(verbatim: t.name), isOn: setup.from.topics.contains(t.id)) { toggle(t.id) } } } }
                    }
                    Toggle(isOn: $practice.mock.from.onlyFlagged) { Text("Flagged questions only").type(.body).foregroundStyle(Color.ink) }.padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner))
                    part("Shape of the paper") {
                        Picker(selection: Binding { practice.mock.paper != nil } set: { practice.mock.paper = $0 ? MockPaper() : nil }) { Text("One part").tag(false); Text("Several parts").tag(true) } label: { Text("Shape of the paper") }.pickerStyle(.segmented).accessibilityIdentifier("mock-shape")
                    }
                    if setup.paper != nil { MockPaperEditor(paper: Binding { practice.mock.paper ?? MockPaper() } set: { practice.mock.paper = $0 }) } else {
                        part("How many") {
                            FlowRow(spacing: Space.s) { ForEach(MockSetup.counts, id: \.self) { n in Choice(text: Text(n, format: .number), isOn: setup.count == n) { practice.mock.count = n }.accessibilityIdentifier("mock-count-\(n)") } }
                            Stepper(value: $practice.mock.count, in: MockSetup.countRange, step: 5) { Text("Questions: \(setup.count)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap)
                        }
                        part("Time in minutes") {
                            FlowRow(spacing: Space.s) { ForEach(MockSetup.times, id: \.self) { n in Choice(text: Text(n, format: .number), isOn: setup.minutes == n) { practice.mock.minutes = n }.accessibilityIdentifier("mock-time-\(n)") } }
                            Stepper(value: $practice.mock.minutes, in: MockSetup.timeRange, step: 5) { Text("Minutes: \(setup.minutes)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap)
                            Text("Seconds for each question, about: \(setup.minutes * 60 / max(1, setup.count))").type(.detail, digits: true).foregroundStyle(Color.muted)
                        }
                    }
                    if let count { found(count).type(.detail, digits: true).foregroundStyle(count < MockPaper.least ? Color.wrong : .muted).accessibilityIdentifier("mock-found") }
                    Text("Flashcards, blanks and written answers are left out, because you rate those yourself. Results of mock exams stand apart and do not change your accuracy.").type(.detail).foregroundStyle(Color.muted)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                }
                .disabled(isBusy).page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text("New mock exam")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.disabled(isBusy).accessibilityLabel(Text("Close")).accessibilityIdentifier("mock-close") } }
            .foot { Button { make() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Make the exam") } }.buttonStyle(MainButton()).disabled(isBusy || !isReady).accessibilityIdentifier("mock-make") }
        }
        .interactiveDismissDisabled(isBusy)
        .task(id: setup.from.course) { if practice.courses.value == nil { await practice.loadCourses() }; await practice.loadTopics(of: practice.mock.from.course) }
        .task(id: setup.from) { await look() }
    }
    private var isReady: Bool { let s = PracticeModel.shared.mock; return (count ?? MockPaper.least) >= MockPaper.least && (s.paper == nil || s.paper?.fault == nil) }
    private func found(_ n: Int) -> Text {
        let s = PracticeModel.shared.mock
        if n < MockPaper.least { return Text("Questions that fit: \(n). A mock exam needs at least \(MockPaper.least). Add more, or choose more chapters.") }
        return s.paper == nil && n < s.count ? Text("Questions that fit: \(n). You get all of them.") : Text("Questions that fit: \(n)")
    }
    private func toggle(_ id: String) { let p = PracticeModel.shared; if let i = p.mock.from.topics.firstIndex(of: id) { p.mock.from.topics.remove(at: i) } else { p.mock.from.topics.append(id) } }
    private func part(_ name: LocalizedStringResource, @ViewBuilder _ content: () -> some View) -> some View { VStack(alignment: .leading, spacing: Space.s) { Text(name).type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader); content() } }
    private func look() async {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return }
        let practice = PracticeModel.shared, s = practice.mock
        do { count = try await practice.ask { try await $0.mockCount(s, token: $1) }; trouble = nil } catch { if !Task.isCancelled { count = nil; trouble = SignInTrouble(error, google: false) } }
    }
    private func make() {
        let practice = PracticeModel.shared, zone = practice.zone; var s = practice.mock; if let count { s.count = min(s.count, count) }
        let wanted = s; isBusy = true; trouble = nil
        Task { do { let e = try await practice.ask { try await $0.makeMock(wanted, zone: zone, token: $1) }; practice.mock = MockSetup(); practice.changed(); dismiss(); made(e.id) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// Parts with their own time, as in a real paper.
private struct MockPaperEditor: View {
    @Binding var paper: MockPaper
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("The parts run one after another. A part that is over stays closed.").type(.detail).foregroundStyle(Color.muted)
            ForEach(paper.parts.indices, id: \.self) { i in
                VStack(alignment: .leading, spacing: Space.s) {
                    HStack {
                        Text("Part \(i + 1)").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                        if paper.parts.count > 1 { Button { withAnimation(Motion.quick) { _ = paper.parts.remove(at: i) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Take away this part")) }
                    }
                    PracticeText(title: "Name (optional)", text: Binding { part(i).title } set: { t in change(i) { $0.title = String(t.prefix(60)) } }, lines: 1...2)
                    ForEach(MockPaper.Kind.allCases, id: \.self) { k in
                        Stepper(value: Binding { part(i).counts[k] ?? 0 } set: { n in change(i) { $0.counts[k] = n } }, in: 0...200, step: 5) { Text("\(Text(k.name)): \(part(i).counts[k] ?? 0)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap)
                    }
                    Stepper(value: Binding { part(i).minutes } set: { n in change(i) { $0.minutes = n } }, in: 5...300, step: 5) { Text("Minutes: \(part(i).minutes)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap)
                    if i < paper.parts.count - 1 { Stepper(value: Binding { part(i).pause } set: { n in change(i) { $0.pause = n } }, in: 0...60, step: 5) { Text("Break after it, in minutes: \(part(i).pause)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap) }
                }
                .card()
            }
            if paper.parts.count < MockPaper.mostParts { Button { withAnimation(Motion.quick) { paper.parts.append(.init()) } } label: { Label("Add a part", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("mock-add-part") }
            Text("Marks off for a wrong answer").type(.headline).foregroundStyle(Color.ink)
            Picker(selection: $paper.penalty) { ForEach(MockPaper.penalties, id: \.self) { Text($0, format: .number).tag($0) } } label: { Text("Marks off for a wrong answer") }.pickerStyle(.segmented)
            sum.type(.detail, digits: true).foregroundStyle(paper.fault == nil ? Color.muted : .wrong)
        }
    }
    private var sum: Text {
        switch paper.fault {
        case .emptyPart?: Text("Every part needs at least one question.")
        case .size?: Text("A paper has from \(MockPaper.least) to \(MockPaper.most) questions.")
        case nil: Text("Questions: \(paper.total), minutes: \(paper.minutes)")
        }
    }
    /// Safe also in the moment a part is taken away.
    private func part(_ i: Int) -> MockPaper.Part { paper.parts.indices.contains(i) ? paper.parts[i] : MockPaper.Part() }
    private func change(_ i: Int, _ c: (inout MockPaper.Part) -> Void) { if paper.parts.indices.contains(i) { c(&paper.parts[i]) } }
}

// MARK: Sitting it

struct MockPage: View {
    @State private var desk: MockDesk
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    init(id: String) { _desk = State(initialValue: MockDesk(id)) }
    var body: some View {
        Group {
            if let t = desk.trouble { VStack { TroubleCard(trouble: t) { Task { await desk.open(); await desk.loadResult() } } }.padding(Space.page).frame(maxWidth: 480) }
            else if let e = desk.exam {
                switch e.row.status {
                case .draft: MockRules(desk: desk, exam: e)
                case .running: if e.now?.isBreak == true { MockBreak(desk: desk, exam: e) } else { MockSitting(desk: desk, exam: e) }
                case .submitted: if let r = desk.result { MockResultPage(result: r) } else { ProgressView().controlSize(.large).accessibilityLabel(Text("Marking your exam")) }
                }
            } else { ProgressView().controlSize(.large).accessibilityLabel(Text("Opening the exam")) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
        .navigationTitle(Text(verbatim: desk.exam?.row.title ?? "")).navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); await desk.open() }
        .task(id: desk.exam?.clock) { await desk.watch() }
        .task(id: desk.exam?.row.status) { await desk.loadResult() }
        .onChange(of: phase) { _, p in if p == .active { desk.back() } else if p == .background { desk.away() } }
        .onDisappear { desk.away() }
    }
}

private struct MockRules: View {
    let desk: MockDesk, exam: MockExam
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(verbatim: exam.row.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text("Questions: \(exam.row.count), minutes: \(exam.row.minutes)").type(.headline, digits: true).foregroundStyle(Color.muted)
                if let p = exam.row.paper {
                    VStack(alignment: .leading, spacing: Space.s) {
                        ForEach(p.parts.indices, id: \.self) { i in
                            VStack(alignment: .leading, spacing: 0) {
                                mockPart(p.parts[i], i).type(.headline).foregroundStyle(Color.ink)
                                Text("Questions: \(p.parts[i].total), minutes: \(p.parts[i].minutes)").type(.detail, digits: true).foregroundStyle(Color.muted)
                                if p.parts[i].pause > 0, i < p.parts.count - 1 { Text("Break after it, in minutes: \(p.parts[i].pause)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                            }
                        }
                        if p.penalty > 0 { Text("A wrong answer costs \(Text(p.penalty, format: .number)). The whole paper never falls below zero.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    .card()
                }
                VStack(alignment: .leading, spacing: Space.m) {
                    rule("timer", "The time starts when you press Start. It goes on when you close the app.")
                    rule("checkmark.icloud", "Every answer is saved at once. You can change it until you hand in.")
                    rule("eye.slash", "You see what was right only after handing in.")
                    rule("hourglass", "When the time is over, your saved answers are handed in for you.")
                }
                .card()
                if let t = desk.stepTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
            }
            .page()
        }
        .softEdges().foot { Button { Task { await desk.begin() } } label: { if desk.isBusy { ProgressView().tint(Color.onBrand) } else { Text("Start the exam") } }.buttonStyle(MainButton()).disabled(desk.isBusy).accessibilityIdentifier("mock-start") }
    }
    private func rule(_ symbol: String, _ words: LocalizedStringResource) -> some View {
        Label { Text(words).type(.body).foregroundStyle(Color.ink) } icon: { Image(systemName: symbol).foregroundStyle(Color.brand) }
    }
}

private struct MockTime: View {
    let clock: ExamClock
    @Environment(\.locale) private var locale
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let left = clock.seconds()
            Text(clock: left).type(.headline, digits: true).foregroundStyle(left <= 60 ? Color.wrong : .ink).padding(.horizontal, Space.s).fixedSize()
                .accessibilityLabel(Text("Time left")).accessibilityValue(Text(Duration.seconds(left), format: .units(allowed: [.hours, .minutes], width: .wide))).accessibilityIdentifier("mock-time")
                .onChange(of: left) { before, now in if before > 300, now <= 300, now > 60 { tell("5 minutes left") } else if before > 60, now <= 60, now > 0 { tell("1 minute left") } }
        }
    }
    private func tell(_ w: LocalizedStringResource) { var w = w; w.locale = locale; AccessibilityNotification.Announcement(String(localized: w)).post() }
}

private struct MockBreak: View {
    let desk: MockDesk, exam: MockExam
    var body: some View {
        VStack(spacing: Space.l) {
            Text("Break").type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("mock-break")
            if let c = exam.clock { TimelineView(.periodic(from: .now, by: 0.5)) { _ in Text(clock: c.seconds()).type(.display, digits: true).foregroundStyle(Color.brand) } }
            if let n = exam.nextPart { VStack(spacing: 0) { mockPart(n, (exam.now?.part ?? 0) + 1).type(.headline).foregroundStyle(Color.ink); Text("Questions: \(n.total), minutes: \(n.minutes)").type(.detail, digits: true).foregroundStyle(Color.muted) } }
            Text("The next part starts by itself when the break is over. The part before is closed.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center)
            if let t = desk.stepTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
        }
        .padding(Space.page).frame(maxWidth: 480).frame(maxWidth: .infinity, maxHeight: .infinity)
        .foot { Button { Task { await desk.moveOn() } } label: { if desk.isBusy { ProgressView().tint(Color.onBrand) } else { Text("Start the next part now") } }.buttonStyle(MainButton()).disabled(desk.isBusy).accessibilityIdentifier("mock-next-part") }
    }
}

private struct MockSitting: View {
    let desk: MockDesk, exam: MockExam
    @State private var showsMap = false
    @State private var asks = false
    @State private var leaves = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let all = exam.open
        Group {
            if let i = desk.item {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.m) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            if exam.row.paper != nil { mockPart(exam.part, exam.now?.part ?? 0).type(.headline).foregroundStyle(Color.ink) }
                            HStack(spacing: Space.m) { Text("Question \(desk.at + 1) of \(all.count)").type(.detail, digits: true).foregroundStyle(Color.muted); Spacer(minLength: 0); saving }
                            PracticeBar(part: Double(all.count { !$0.selected.isEmpty }) / Double(max(1, all.count)))
                        }
                        PracticeStem(question: i.question, isOpen: false)
                        MockAnswer(item: i, isFixed: desk.isBusy || desk.isOver) { desk.give($0) }
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("How sure are you?").type(.detail).foregroundStyle(Color.muted)
                            FlowRow(spacing: Space.s) { ForEach(MockSure.allCases, id: \.self) { s in Choice(text: Text(s.name), isOn: i.sure == s) { desk.say(s) }.accessibilityIdentifier("mock-\(s.rawValue)") } }
                            if !i.selected.isEmpty { Button { desk.give { $0.selected = [] } } label: { Text("Take my answer back").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                        }
                    }
                    .page()
                }
                .id(i.id).scrollDismissesKeyboard(.interactively).softEdges()
            } else { EmptyCard(symbol: "tray", words: "These questions are no longer there.").padding(Space.page) }
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Leave the exam", systemImage: "xmark") { leaves = true }.accessibilityIdentifier("mock-leave") }
            if let c = exam.clock { ToolbarItem(placement: .principal) { MockTime(clock: c) } }
            ToolbarItemGroup(placement: .topBarTrailing) {
                if let i = desk.item { Button { desk.flag() } label: { Image(systemName: i.isFlagged ? "flag.fill" : "flag") }.accessibilityLabel(i.isFlagged ? Text("Remove the mark") : Text("Mark to look at again")).accessibilityIdentifier("mock-flag") }
                Button { showsMap = true } label: { Image(systemName: "square.grid.3x3") }.accessibilityLabel(Text("All questions")).accessibilityIdentifier("mock-map")
            }
        }
        .foot {
            VStack(spacing: Space.s) {
                if let t = desk.stepTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong).padding(Space.m).background(Color.card, in: .rect(cornerRadius: Space.m)) }
                HStack(spacing: Space.s) {
                    if desk.at > 0 {
                        Button { desk.go(to: desk.at - 1) } label: { Image(systemName: "chevron.backward").font(.headline).foregroundStyle(Color.ink).frame(width: Size.button, height: Size.button).contentShape(.circle) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Previous question")).accessibilityIdentifier("mock-previous")
                    }
                    if desk.at < all.count - 1 { Button { desk.go(to: desk.at + 1) } label: { Text("Next question") }.buttonStyle(MainButton()).accessibilityIdentifier("mock-next") }
                    else { Button { asks = true } label: { if desk.isBusy { ProgressView().tint(Color.onBrand) } else { Text(exam.isLastPart ? "Hand in" : "End this part") } }.buttonStyle(MainButton()).disabled(desk.isBusy || desk.isOver).accessibilityIdentifier("mock-hand-in") }
                }
            }
        }
        .overlay { if desk.isOver { VStack(spacing: Space.m) { ProgressView().controlSize(.large); Text("Time is up. Your answers are being handed in.").type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.center); if let t = desk.stepTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) } }.padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper) } }
        .examWindow(exam.isLastPart ? "Hand in the exam?" : "End this part?", isPresented: $asks, words: warning(all), stay: staying(all), go: [ending], isReady: all.allSatisfy { !$0.selected.isEmpty })
        .examWindow("Leave this exam?", isPresented: $leaves, words: Text("The clock does not stop. Your answers are kept, and you can come back until the time is over."), stay: ExamChoice(name: "Keep going"), go: [ExamChoice(name: "Leave, the clock goes on") { dismiss() }])
        .navigationBarBackButtonHidden()
        .sheet(isPresented: $showsMap) { MockMap(items: all, at: desk.at, isLast: exam.isLastPart) { showsMap = false; desk.go(to: $0) } handIn: { showsMap = false; Task { try? await Task.sleep(for: .milliseconds(450)); asks = true } } }
    }
    private func staying(_ all: [MockItem]) -> ExamChoice {
        guard let i = all.firstIndex(where: { $0.selected.isEmpty }) else { return ExamChoice(name: "Keep checking") }
        return ExamChoice(name: "Go to an open question") { desk.go(to: i) }
    }
    private var ending: ExamChoice { ExamChoice(name: exam.isLastPart ? "Hand in" : "End this part") { Task { await desk.moveOn() } } }
    private func warning(_ all: [MockItem]) -> Text {
        let open = all.count { $0.selected.isEmpty }, marked = all.count { $0.isFlagged }
        if open == 0, marked == 0 { return Text("You have answered every question.") }
        return Text("Without an answer: \(open). Marked to look at again: \(marked).")
    }
    @ViewBuilder private var saving: some View {
        switch desk.saving {
        case .idle: EmptyView()
        case .saving: Text("Saving").type(.caption).foregroundStyle(Color.muted)
        case .saved: Text("Saved").type(.caption).foregroundStyle(Color.muted).accessibilityIdentifier("mock-saved")
        case .waiting: Text("Not saved yet. Trying again").type(.caption).foregroundStyle(Color.wrong)
        }
    }
}

private struct MockAnswer: View {
    let item: MockItem, isFixed: Bool, give: ((inout PracticeResponse) -> Void) -> Void
    var body: some View {
        let q = item.question, r = PracticeResponse(selected: item.selected)
        switch q.kind {
        case .statements: PracticeStatements(question: q, response: r, isOpen: false, isFixed: isFixed, give: give)
        case .sum: PracticeSum(question: q, response: r, isFixed: isFixed, give: give)
        case .choice, .several, .trueFalse, .compared:
            VStack(alignment: .leading, spacing: Space.s) {
                if q.kind == .several { Text("Choose all that are right").type(.detail).foregroundStyle(Color.muted) }
                ForEach(q.options) { o in PracticeOption(question: q, option: o, mark: item.selected.contains(o.id) ? .picked : .idle, isShown: false) { give { $0.pick(o.id, in: q) } }.disabled(isFixed) }
            }
        default: Text("This kind of question cannot be shown in the app yet. You can go on to the next one.").type(.body).foregroundStyle(Color.muted).card()
        }
    }
}

private struct MockMap: View {
    let items: [MockItem], at: Int, isLast: Bool, go: (Int) -> Void, handIn: () -> Void
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Answered: \(items.count { !$0.selected.isEmpty }) of \(items.count)").type(.detail, digits: true).foregroundStyle(Color.muted)
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 56), spacing: Space.s)], spacing: Space.s) {
                        ForEach(Array(items.enumerated()), id: \.element.id) { i, x in cell(i, x) }
                    }
                    Button(action: handIn) { Text(isLast ? "Hand in" : "End this part") }.buttonStyle(MainButton()).accessibilityIdentifier("mock-map-hand-in")
                }
                .page()
            }
            .background(Color.paper).navigationTitle(Text("All questions")).navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large])
    }
    private func cell(_ i: Int, _ x: MockItem) -> some View {
        let isDone = !x.selected.isEmpty
        return Button { go(i) } label: {
            Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(isDone ? Color.onBrand : .ink).frame(maxWidth: .infinity, minHeight: 56).background(isDone ? Color.brand : .card, in: .rect(cornerRadius: Size.inner))
                .overlay { if i == at { RoundedRectangle(cornerRadius: Size.inner).strokeBorder(Color.ink, lineWidth: 2) } }
                .overlay(alignment: .topTrailing) { if x.isFlagged { Image(systemName: "flag.fill").font(.caption2).foregroundStyle(isDone ? Color.onBrand : .brand).padding(Space.xs) } }
        }
        .buttonStyle(PressStyle()).accessibilityLabel(Text("Question \(i + 1)")).accessibilityValue(isDone ? Text("Answered") : Text("Not answered")).accessibilityHint(x.isFlagged ? Text("Marked to look at again") : Text(verbatim: "")).accessibilityIdentifier("mock-cell-\(i + 1)")
    }
}

// MARK: The result

private struct MockResultPage: View {
    let result: MockResult
    @State private var line: MockLine?
    @State private var makes = false
    @State private var opened: String?
    var body: some View {
        let s = result.score, shown = result.items(of: line)
        ScrollViewReader { reader in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Your result").type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("mock-result")
                        Text("\(Text(s.marks, format: .number)) of \(Text(s.most, format: .number))").type(.display, digits: true).foregroundStyle(Color.brand).accessibilityLabel(Text("Marks: \(Text(s.marks, format: .number)) of \(Text(s.most, format: .number))"))
                        Text("Time used: \(Text(clock: result.used)) of \(Text(clock: result.allowed))").type(.detail, digits: true).foregroundStyle(Color.muted)
                        if result.row.byClock { Text("Handed in when the time was over.").type(.detail).foregroundStyle(Color.muted) }
                        if result.penalty > 0 { Text("A wrong answer costs \(Text(result.penalty, format: .number)). The whole paper never falls below zero.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    VStack(spacing: 0) { number("Right", s.correct); number("Partly right", s.partial); number("Not right", s.wrong); number("Not answered", s.blank) }.rows()
                    if s.withdrawn > 0 { Text("Taken out since then and not counted: \(s.withdrawn)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    if !result.lines.isEmpty {
                        SectionTitle(title: "What to learn from it")
                        VStack(spacing: 0) {
                            ForEach(result.lines) { l in
                                Button { withAnimation(Motion.settle) { line = line == l ? nil : l; if line != nil { reader.scrollTo("mock-answers", anchor: .top) } } } label: { debrief(l) }.buttonStyle(.plain).accessibilityAddTraits(line == l ? .isSelected : []).accessibilityHint(Text("Shows these questions")).accessibilityIdentifier("mock-line-\(l.id)")
                                if l.id != result.lines.last?.id { RowLine(inset: Space.l) }
                            }
                        }
                        .rows()
                        MockWordsPart(exam: result.row.id)
                    }
                    if result.topics.count > 1 {
                        SectionTitle(title: "By chapter")
                        VStack(spacing: 0) {
                            ForEach(result.topics) { t in
                                HStack(spacing: Space.m) { (t.name.map { Text(verbatim: $0) } ?? Text("No chapter")).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Text("\(Text(t.score.marks, format: .number)) of \(Text(t.score.most, format: .number))").type(.headline, digits: true).foregroundStyle(Color.ink) }
                                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
                                if t.id != result.topics.last?.id { RowLine(inset: Space.l) }
                            }
                        }
                        .rows()
                    }
                    SectionTitle(title: "Answers and explanations", trailing: Text(shown.count, format: .number)).id("mock-answers")
                    if line != nil { Button { withAnimation(Motion.settle) { line = nil } } label: { Text("Show all questions").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("mock-all") }
                    LazyVStack(spacing: Space.m) { ForEach(shown) { i in MockAnswered(item: i) } }
                }
                .page()
            }
        }
        .softEdges()
        .foot { Button { again() } label: { Text("Make one like it") }.buttonStyle(MainButton()).accessibilityIdentifier("mock-again") }
        .sheet(isPresented: $makes) { MockSetupSheet { opened = $0 } }
        .navigationDestination(item: $opened) { MockPage(id: $0) }
    }
    private func again() {
        var s = MockSetup(); s.from.course = result.row.course?.id; s.paper = result.row.paper; s.minutes = result.row.minutes
        s.count = min(MockSetup.countRange.upperBound, max(MockSetup.countRange.lowerBound, result.row.count)); PracticeModel.shared.mock = s; makes = true
    }
    private func number(_ name: LocalizedStringResource, _ n: Int) -> some View {
        HStack { Text(name).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Text(n, format: .number).type(.headline, digits: true).foregroundStyle(Color.ink) }.padding(.horizontal, Space.l).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
    }
    private func debrief(_ l: MockLine) -> some View {
        HStack(spacing: Space.m) {
            words(l).type(.body, digits: true).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0)
            Image(systemName: line == l ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease.circle").foregroundStyle(Color.brand).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(minHeight: Size.row).contentShape(.rect)
    }
    private func words(_ l: MockLine) -> Text {
        switch l.kind {
        case .topic(let name?, let lost): Text("\(name), marks lost: \(Text(lost, format: .number))")
        case .topic(.none, let lost): Text("Questions without a chapter, marks lost: \(Text(lost, format: .number))")
        case .penalty(let marks, let guesses): Text("Marks taken off for wrong answers: \(Text(marks, format: .number)). Guesses among them: \(guesses)")
        case .fast(let usual): Text("Answered fast and wrong: \(l.questions.count). Your usual time, in seconds: \(usual)")
        case .sureWrong: Text("You were sure, but it was wrong: \(l.questions.count)")
        case .luckyGuess: Text("Guessed and right, worth learning well: \(l.questions.count)")
        }
    }
}

/// One question of a handed-in exam, with what was given and why.
private struct MockAnswered: View {
    let item: MockItem
    var body: some View {
        let q = item.question
        VStack(alignment: .leading, spacing: Space.m) {
            if item.isWithdrawn { Text("Taken out since then, so it does not count.").type(.detail).foregroundStyle(Color.muted) }
            else if let r = item.result { Label { Text(r.words) } icon: { Image(systemName: r.symbol) }.type(.headline).foregroundStyle(r.tone) } else { Label("Not answered", systemImage: "minus.circle").type(.headline).foregroundStyle(Color.muted) }
            PracticeStem(question: q, isOpen: true)
            switch q.kind {
            case .statements: PracticeStatements(question: q, response: PracticeResponse(selected: item.selected), isOpen: true, isFixed: true) { _ in }
            case .sum: if let n = item.selected.first { Text("Your answer: \(n)").type(.body, digits: true).foregroundStyle(Color.ink) }
            default: ForEach(q.options) { o in PracticeOption(question: q, option: o, mark: PracticeMark(o.id, picked: item.selected.contains(o.id), key: q.key.right, isAnswered: true), isShown: false) {}.disabled(true) }
            }
            PracticeKey(question: q)
            if let s = item.sure { Text("You said: \(Text(s.name))").type(.detail).foregroundStyle(Color.muted) }
            if let s = item.seconds, s > 0 { Text("Time on it: \(Text(clock: s))").type(.detail, digits: true).foregroundStyle(Color.muted) }
        }
        .card()
    }
}
