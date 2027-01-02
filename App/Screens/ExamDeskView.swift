import PhotosUI
import SpectreloCore
import SwiftUI

/// One exam over the whole screen: its rules, the paper, and the marked paper.
struct ExamDeskView: View {
    let desk: ExamDesk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        NavigationStack {
            Group {
                switch desk.stage {
                case .rules: RulesPage(desk: desk).transition(.opacity)
                case .opening: Late { ProgressView().controlSize(.large) }.accessibilityLabel(Text("Opening the exam"))
                case .sitting(let s):
                    if s.isGone, s.exam.home == .free { message("This is closed at the moment. Your past exams are kept. You can open them again when it is open.") } else if s.isGone { message("This exam is not open to you any more.") } else if s.exam.isRunning { PaperPage(desk: desk, sitting: s).transition(.opacity) } else { ResultPage(desk: desk, sitting: s).transition(.opacity) }
                case .mustGet: MustGet()
                case .closed: message("This paper is closed. When your access ends, your results stay, but the papers, answers and bookmarks close. They open again when you have access again.")
                case .resting: message("This is closed at the moment. Your past exams are kept. You can open them again when it is open.")
                case .gone: message("This exam is not open to you any more.")
                case .stopped(let t): VStack { if let t { TroubleCard(trouble: t) { Task { await desk.open() } } } }.padding(Space.page).frame(maxWidth: 480)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { if desk.sitting?.exam.isRunning != true || desk.sitting?.isGone == true { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } } }
        }
        .interactiveDismissDisabled(desk.sitting?.exam.isRunning == true)
        .task { await desk.begin(em: TypeStyle.body.em(at: size)) }
        .onDisappear { desk.leave() }
    }

    private func message(_ words: LocalizedStringResource) -> some View {
        VStack(spacing: Space.l) {
            Text(words).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            Button { dismiss() } label: { Text("Close") }.buttonStyle(MainButton())
        }
        .frame(maxWidth: 360).padding(Space.page)
    }
}

private struct MustGet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: Space.l) {
            Image(systemName: "lock").font(.largeTitle).foregroundStyle(Color.brand).accessibilityHidden(true)
            Text("This chapter is for those who have the question bank.").type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
            Button { model.getIt(nil); dismiss() } label: { Text("Get it") }.buttonStyle(MainButton())
        }
        .frame(maxWidth: 360).padding(Space.page)
    }
}

// MARK: Before the clock starts

private struct RulesPage: View {
    @Bindable var desk: ExamDesk
    @Environment(AppModel.self) private var model

    private var count: Int { switch desk.way { case .chapter(let c): c.count ?? 0; case .retry(_, let n): n; case .bank(let b): b.count; default: 0 } }
    private var subject: Subject { switch desk.way { case .chapter(let c): c.subject; case .retry(let r, _): r.subject ?? .physics; case .bank(let b): b.subject; default: .physics } }
    private var bank: BankChoice? { if case .bank(let b) = desk.way { b } else { nil } }
    private var isRetry: Bool { if case .retry = desk.way { true } else { false } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                wall
                VStack(alignment: .leading, spacing: Space.xs) {
                    title.type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    if let b = bank {
                        if let p = b.paper { FreeLine(paper: p).type(.detail, digits: true).foregroundStyle(Color.muted) } else { PlaceLine(place: b.place, countsMany: b.isFree).type(.detail).foregroundStyle(Color.muted) }
                        Group { if b.set == nil, !b.isFree { Text("Up to \(count) questions, \(count) min") } else if let m = b.minutes { Text("\(Text("\(count) questions")), \(m) min") } else { Text("\(count) questions") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                    } else { Text("\(Text("\(count) questions")), \(count * 2) min").type(.detail, digits: true).foregroundStyle(Color.muted) }
                }
                if let t = bank?.teacher { WhoMarks(rule: t, toTeacher: $desk.toTeacher) }
                VStack(spacing: 0) {
                    if let b = bank, b.isWritten {
                        rule("pencil.line", "Write your answers on paper"); RowLine(inset: 56)
                        rule("clock", "You can pause at any time. The clock waits"); RowLine(inset: 56)
                        if desk.toTeacher { rule("doc.viewfinder", "After you hand in, you photograph your pages, and a teacher marks them"); RowLine(inset: 56); rule("checkmark", "The model answers come with the marks") }
                        else if b.isFree { rule("checkmark", "After you hand in, you check your answers against the model answers") }
                        else { rule("checkmark", "After you hand in, you see the model answers and give your own marks") }
                    } else if isRetry {
                        rule("arrow.counterclockwise", "Only what was wrong or skipped"); RowLine(inset: 56)
                        rule("clock", "You can pause at any time. The clock waits"); RowLine(inset: 56)
                        rule("trophy", "Earns no points")
                    } else {
                        rule("clock", "You can pause at any time. The clock waits"); RowLine(inset: 56)
                        rule("checkmark", "No marks off for a wrong answer"); RowLine(inset: 56)
                        rule("lock", "Answers come after you hand in")
                    }
                }
                .rows()
                if let r = bank == nil ? model.exams.list?.running : bank?.isFree == true ? model.exams.free?.running : model.exams.bank?.running { Text("You have another exam open. Starting brings you back to it: \(r.name)").type(.detail).foregroundStyle(Color.muted) }
                if case .chapter(let c) = desk.way, let by = c.credit { Text("Questions prepared by \(by)").type(.detail).foregroundStyle(Color.muted) }
            }
            .page()
        }
        .foot { Button { Task { await desk.open() } } label: { Label("Start the exam", systemImage: "play.fill") }.buttonStyle(MainButton()).disabled(count == 0 || desk.toTeacher && bank?.teacher?.next.map { $0 > .now } == true).accessibilityIdentifier("start-exam") }
    }
    private var title: Text {
        switch desk.way {
        case .chapter(let c): Text(verbatim: c.title)
        case .retry(let r, _): if let s = r.subject { Text("Again: \(Text(s.name))") } else { Text("Again: all chapters") }
        case .bank(let b): b.title
        default: Text(verbatim: "")
        }
    }
    private var wall: some View {
        let geometry = PrismGeometry(size: .zero, x: 0.38, y: 0.5, reach: 0.3, top: 0.12, bottom: 0.88)
        return PrismView(bands: [Band(subject: subject, minutes: 1, lit: 1, start: 0, end: 1)], geometry: geometry, hasNames: false)
            .overlay { GemWords(geometry: geometry) { Text(count, format: .number).type(.title, digits: true); Text("questions").type(.caption) } }
            .frame(height: 200).background(Color.field).clipShape(.rect(cornerRadius: Size.panel))
    }
    private func rule(_ symbol: String, _ words: LocalizedStringResource) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: symbol).foregroundStyle(Color.muted).frame(width: 28).accessibilityHidden(true)
            Text(words).type(.body).foregroundStyle(Color.ink)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap)
    }
}

/// What stands on the prism itself.
private struct GemWords<Content: View>: View {
    let geometry: PrismGeometry
    @ViewBuilder let content: Content
    var body: some View {
        GeometryReader { box in
            let side = box.size.height * geometry.reach * 1.62
            VStack(spacing: 0) { content }.foregroundStyle(Color.night).lineLimit(1).minimumScaleFactor(0.5).frame(width: side, height: side)
                .position(x: box.size.width * geometry.x, y: box.size.height * geometry.y).accessibilityElement(children: .combine)
        }
        .allowsHitTesting(false)
    }
}

// MARK: The paper

private struct PaperPage: View {
    let desk: ExamDesk, sitting: ExamSitting
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var place: String?
    @State private var asksToHandIn = false
    @State private var asksToLeave = false
    @State private var cannotPause = false
    @State private var showsMap = false
    @State private var told: LocalizedStringResource?

    private var questions: [ExamQuestion] { sitting.exam.questions }
    private var index: Int { questions.firstIndex { $0.id == place } ?? 0 }
    private var isWritten: Bool { sitting.exam.bank?.isWritten == true }
    private var isLast: Bool { index == questions.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            ProgressStrip(count: questions.count, here: index, answered: Set(questions.indices.filter { sitting.picks[questions[$0].id] != nil }), later: Set(questions.indices.filter { sitting.later.contains(questions[$0].id) }))
                .padding(.horizontal, Space.page).padding(.vertical, Space.s)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        QuestionPage(desk: desk, question: q, subject: sitting.exam.subject, number: i + 1, of: questions.count, pick: sitting.picks[q.id]) { o in withAnimation(Motion.quick) { sitting.pick(o, for: q) } }
                            .containerRelativeFrame(.horizontal)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging).scrollIndicators(.hidden).scrollPosition(id: $place)
            .overlay { OwnMark() }
        }
        .foot { VStack(spacing: Space.s) { words; bar } }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Leave the exam", systemImage: "xmark") { asksToLeave = true }.accessibilityIdentifier("leave-exam")
            }
            ToolbarItem(placement: .topBarTrailing) { TimePill(clock: sitting.clock, isBusy: sitting.work != .none) { Task { await sitting.pause() } } tell: { say($0) } }
        }
        .accessibilityHidden(isCovered).allowsHitTesting(!isCovered) // covered for VoiceOver and for fingers too
        .overlay { if isCovered { rest.transition(.opacity) } }
        .overlay { if [.sending, .waitingForInternet, .tryingAgain].contains(sitting.work) { sending } }
        .modifier(NobodyWatches())
        .animation(Motion.settle, value: sitting.isPaused)
        .sheet(isPresented: $showsMap) {
            QuestionMap(sitting: sitting, here: index) { i in showsMap = false; go(to: i) } handIn: { showsMap = false; Task { try? await Task.sleep(for: .milliseconds(450)); asksToHandIn = true } }
        }
        .examWindow("Leave this exam?", isPresented: $asksToLeave, words: leaving, stay: ExamChoice(name: "Keep going"), go: [ExamChoice(name: "Pause and leave") { pauseAndLeave() }, ExamChoice(name: "Leave, the clock goes on") { leaveAnyway() }])
        .examWindow("The exam could not be paused", isPresented: $cannotPause, words: sitting.hasUnsaved ? Text("If you leave now, the clock goes on. The last answers are not saved yet and may be lost.") : Text("If you leave now, the clock goes on. Your answers are kept."), stay: ExamChoice(name: "Keep going"), go: [ExamChoice(name: "Leave anyway") { leaveAnyway() }])
        .examWindow("Hand in now?", isPresented: $asksToHandIn, words: handingIn, stay: staying, go: [ExamChoice(name: "Hand in") { Task { await sitting.handIn() } }], isReady: isWritten || open == nil)
        .sensoryFeedback(.selection, trigger: sitting.picks)
        .onAppear { if place == nil { place = firstPlace }; if let n = desk.note { say(n) }; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: sitting.isPaused) { UIApplication.shared.isIdleTimerDisabled = !sitting.isPaused }
        .onChange(of: phase) { if phase == .active { Task { await sitting.readAgain() } } }
        .onChange(of: phase == .active ? place : nil, initial: true) { _, now in sitting.look(at: now) }
        .task(id: told?.key) { if told != nil { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { withAnimation(Motion.quick) { told = nil } } } }
    }

    /// The question after the last answered one, as on the website.
    private var firstPlace: String? {
        guard let last = questions.lastIndex(where: { sitting.picks[$0.id] != nil }) else { return questions.first?.id }
        return questions[min(last + 1, questions.count - 1)].id
    }
    private func say(_ w: LocalizedStringResource) { withAnimation(Motion.quick) { told = w }; AccessibilityNotification.Announcement(String(localized: w)).post() }
    private func go(to i: Int) { withAnimation(Motion.settle) { place = questions[min(max(i, 0), questions.count - 1)].id } }
    private var leaving: Text {
        let clock = Text("Pause it and the clock stops until you come back. If you leave without pausing, the clock keeps running, and the exam is handed in by itself when the time is up.")
        return sitting.hasUnsaved ? Text("\(clock) \(Text("Your last answers are not saved yet and will be lost if you leave now."))") : clock
    }
    /// The first question without an answer.
    private var open: Int? { isWritten ? nil : questions.firstIndex { sitting.picks[$0.id] == nil } }
    private var staying: ExamChoice {
        if let open { return ExamChoice(name: "Go to an open question") { go(to: open) } }
        if let l = questions.firstIndex(where: { sitting.later.contains($0.id) }) { return ExamChoice(name: "Go to one marked for later") { go(to: l) } }
        return ExamChoice(name: "Keep going")
    }
    private var handingIn: Text {
        if sitting.exam.bank?.isForTeacher == true { return Text("The clock stops, and you go on to the photos of your pages. The model answers open when the teacher has marked them.") }
        if isWritten { return Text("The clock stops, and you see the model answers.") }
        return Text("\(open == nil ? Text("Every question is answered.") : Text("Not answered yet: \(questions.count - sitting.answered).")) \(Text("You cannot change anything after you hand in."))")
    }
    private func leaveAnyway() { Task { await sitting.finishSaving(within: .seconds(3)); dismiss() } }
    private func pauseAndLeave() { Task { if await sitting.pause() { dismiss() } else if sitting.exam.isRunning { cannotPause = true } } }

    /// One line above the buttons: what went wrong, or how much time is left.
    @ViewBuilder private var words: some View {
        let line: Text? = switch sitting.notice {
        case .notHandedIn: Text("Not handed in yet. Check the internet and try again. Your answers are kept.")
        case .notPaused: Text("The exam could not be paused. The clock goes on.")
        case .refused(let w) where !w.isEmpty: Text(verbatim: w)
        default: sitting.isLate ? Text("Some answers are not saved yet. They are sent by themselves when the internet is back.") : told.map { Text($0) }
        }
        if let line {
            line.type(.detail).foregroundStyle(Color.ink).padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(maxWidth: .infinity)
                .glassEffect(.regular, in: .rect(cornerRadius: Size.inner)).transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityIdentifier("exam-words")
        }
    }

    private var bar: some View {
        HStack(spacing: Space.s) {
            HStack(spacing: 0) {
                let q = questions.indices.contains(index) ? questions[index] : nil, on = q.map { sitting.later.contains($0.id) } ?? false
                Button { if let q { withAnimation(Motion.quick) { sitting.putOff(q) } } } label: { Image(systemName: on ? "flag.fill" : "flag").font(.headline).foregroundStyle(on ? Color.brand : .ink).frame(width: Size.button, height: Size.button).contentShape(.rect) }
                    .accessibilityLabel(on ? Text("Marked for later") : Text("Mark for later")).accessibilityIdentifier("later")
                Button { showsMap = true } label: {
                    HStack(spacing: Space.xs) { Image(systemName: "square.grid.2x2").font(.headline); if !isWritten { Text("\(sitting.answered)/\(questions.count)").type(.headline, digits: true).environment(\.layoutDirection, .leftToRight) } }
                        .padding(.trailing, Space.m).frame(minHeight: Size.button).contentShape(.rect)
                }
                .accessibilityLabel(isWritten ? Text("All questions") : Text("All questions, \(sitting.answered) of \(questions.count) answered")).accessibilityIdentifier("map")
            }
            .foregroundStyle(Color.ink).fixedSize().glassEffect(.regular.interactive(), in: .capsule)
            Button { if isLast { asksToHandIn = true } else { go(to: index + 1) } } label: { Text(isLast ? "Hand in" : "Next").contentTransition(.opacity) }
                .buttonStyle(MainButton()).accessibilityIdentifier("next")
        }
        .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }

    private var isCovered: Bool { sitting.isPaused || sitting.work == .resuming }
    private var rest: some View {
        VStack(spacing: Space.m) {
            Text(clock: sitting.clock.seconds()).type(.display, digits: true, scale: 1.6)
            Text("Paused").type(.title)
            Text("The clock waits, and the questions are covered.").type(.body).opacity(0.85).multilineTextAlignment(.center)
            if sitting.notice == .notResumed { Text("The exam did not open. Check the internet and try again.").type(.detail).multilineTextAlignment(.center) }
            Button { Task { await sitting.resume() } } label: { if sitting.work == .resuming { ProgressView().tint(Color.night) } else { Label("Go on", systemImage: "play.fill") } }
                .buttonStyle(MainButton(fill: .white, text: .night)).padding(.top, Space.m).accessibilityIdentifier("resume")
            Button { dismiss() } label: { Text("Leave and go on later").type(.headline).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("leave-paused")
        }
        .foregroundStyle(.white).frame(maxWidth: 360).padding(Space.xl).frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { Color.field.ignoresSafeArea() }.accessibilityAddTraits(.isModal)
    }

    private var sending: some View {
        VStack(spacing: Space.m) {
            ProgressView().controlSize(.large)
            Group {
                switch sitting.work {
                case .waitingForInternet: Text("The time is over. Your exam is handed in as soon as the internet is back. Keep this page open.")
                case .tryingAgain: Text("The time is over. The server is busy, and your exam is sent again by itself. Keep this page open.")
                default: Text("Handing in")
                }
            }
            .type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
        }
        .padding(Space.xl).frame(maxWidth: 340).glassEffect(.regular, in: .rect(cornerRadius: Size.panel)).padding(Space.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper.opacity(0.7)).contentShape(.rect).accessibilityAddTraits(.isModal)
    }
}

/// What the student took for one question.
struct YourTime: View {
    let seconds: Int
    var body: some View { Text("Your time: \(Text(took: seconds))").type(.detail, digits: true).foregroundStyle(Color.muted) }
}
extension Text { init(took s: Int) { self.init(Duration.seconds(s), format: .units(allowed: [.minutes, .seconds], width: .abbreviated)) } }

/// The three questions that took longest; nothing at all when fewer than five were timed.
struct TimeWent: View {
    let seconds: [String: Int]?, questions: [String]
    var body: some View {
        let rows = QuestionTimes.slowest(seconds, of: questions)
        if !rows.isEmpty {
            SectionTitle(title: "Where your time went")
            VStack(spacing: 0) {
                ForEach(rows, id: \.number) { r in
                    HStack { Text("Question \(r.number)").type(.body); Spacer(); Text(took: r.seconds).type(.headline, digits: true) }
                        .foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
                    if r.number != rows.last?.number { RowLine(inset: Space.l) }
                }
            }
            .rows().accessibilityElement(children: .contain).accessibilityIdentifier("time-went")
            Text("Times are close, not exact.").type(.caption).foregroundStyle(Color.muted)
        }
    }
}

/// Under every result: the way to what all answers together say.
struct AnalysisLink: View {
    var body: some View {
        NavigationLink { ResultsPage() } label: { Label("See My analysis", systemImage: "chart.bar").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule).contentShape(.capsule) }
            .buttonStyle(PressStyle()).accessibilityIdentifier("see-analysis")
    }
}

/// A recording or a shared screen shows this in place of the questions.
struct NobodyWatches: ViewModifier {
    @Environment(\.isSceneCaptured) private var isWatched
    func body(content: Content) -> some View {
        content.overlay { if isWatched { Color.paper.ignoresSafeArea().overlay { Text("The questions are hidden while the screen is recorded or shared.").type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(Space.xl) } } }
    }
}

/// The time left is the pause button.
private struct TimePill: View {
    let clock: ExamClock, isBusy: Bool, pause: () -> Void, tell: (LocalizedStringResource) -> Void
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let left = clock.seconds()
            Button(action: pause) {
                HStack(spacing: Space.s) { Text(clock: left).type(.headline, digits: true).foregroundStyle(left <= 60 ? Color.wrong : .ink); Image(systemName: "pause.fill").font(.footnote).accessibilityHidden(true) }.padding(.horizontal, Space.xs).fixedSize()
            }
            .disabled(isBusy).accessibilityLabel(Text("Pause")).accessibilityValue(Text(Duration.seconds(left), format: .units(allowed: [.hours, .minutes], width: .wide))).accessibilityIdentifier("pause")
            .onChange(of: left) { before, now in if before > 300, now <= 300, now > 60 { tell("5 minutes left") } else if before > 60, now <= 60, now > 0 { tell("1 minute left") } }
        }
    }
}

/// Every question as a small piece of one line, up to two hundred of them.
private struct ProgressStrip: View {
    let count: Int, here: Int, answered: Set<Int>, later: Set<Int>
    var body: some View {
        Canvas { c, size in
            let w = size.width / CGFloat(max(count, 1)), gap = w > 6 ? 3 : w > 3 ? 1 : 0
            for i in 0..<count {
                let on = i == here, r = CGRect(x: CGFloat(i) * w, y: on ? 0 : 2, width: max(w - CGFloat(gap), on ? 4 : 1), height: on ? 8 : 4)
                c.fill(Path(roundedRect: r, cornerRadius: gap > 0 ? r.height / 2 : 0), with: .color(on ? .ink : later.contains(i) ? Subject.physics.light : answered.contains(i) ? .brand : .track))
            }
        }
        .frame(height: 8).flipsForRightToLeftLayoutDirection(true).accessibilityHidden(true)
    }
}

/// The question takes the room that is left; the answers stand low, under the thumb.
private struct QuestionPage: View {
    let desk: ExamDesk, question: ExamQuestion, subject: Subject, number: Int, of: Int, pick: Int?, choose: (Int) -> Void

    var body: some View {
        GeometryReader { box in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.s) {
                    card.frame(maxHeight: .infinity, alignment: .top)
                    ForEach(question.options.indices, id: \.self) { answer($0) }
                    if question.options.isEmpty { Label("Write your answers on paper", systemImage: "pencil.line").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 56) }
                }
                .padding(.horizontal, Space.page).padding(.vertical, Space.xs).frame(minHeight: box.size.height).readable()
            }
            .scrollBounceBehavior(.basedOnSize)
            .onScrollPhaseChange { _, now in if now == .interacting { desk.sitting?.touched() } }
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: 0) {
                Text("Question \(number) of \(of)").type(.detail, digits: true).frame(maxWidth: .infinity, alignment: .leading)
                QuestionTools(desk: desk, question: question)
            }
            .padding(.top, -Space.s).padding(.trailing, -Space.m)
            QuestionWords(question: question, exams: desk.exams)
            if !question.parts.isEmpty {
                ForEach(Array(question.parts.enumerated()), id: \.offset) { _, p in Rectangle().fill(Color.night.opacity(0.15)).frame(height: 1); PartLine(part: p, question: question) }
            }
            Spacer(minLength: 0)
            if let s = question.source { Text(verbatim: s).type(.caption).frame(maxWidth: .infinity, alignment: .trailing) }
        }
        .foregroundStyle(Color.night).padding(Space.l).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(subject.light, in: .rect(cornerRadius: Size.panel))
    }

    private func answer(_ i: Int) -> some View {
        let on = pick == i, picture = question.optionPictures.indices.contains(i) ? question.optionPictures[i] : nil
        return Button { choose(i) } label: {
            HStack(spacing: Space.m) {
                Text(verbatim: ExamQuestion.letter(i)).type(.headline).foregroundStyle(on ? Color.brand : .ink).frame(width: 32, height: 32).background(on ? Color.onBrand : .track, in: .circle)
                VStack(alignment: .leading, spacing: Space.s) {
                    if !question.options[i].isEmpty { OptionWords(question: question, i: i) }
                    if let picture { ExamPictureView(picture: picture, exams: desk.exams, opens: false).frame(maxHeight: 140) }
                }
                .foregroundStyle(on ? Color.onBrand : .ink)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.m).padding(.vertical, Space.s).frame(minHeight: 56).background(on ? Color.brand : .card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("\(question.id)-\(i)")
    }
}

/// Keep a question, or say that something is wrong with it.
struct QuestionTools: View {
    let isOn: Bool, keep: (Bool) -> Void, question: ExamQuestion
    @State private var reports = false
    init(desk: ExamDesk, question: ExamQuestion) { self.question = question; isOn = question.isBookmarked; keep = { desk.bookmark(question, $0) } }
    init(question: ExamQuestion, isOn: Bool, keep: @escaping (Bool) -> Void) { self.question = question; self.isOn = isOn; self.keep = keep }
    var body: some View {
        HStack(spacing: 0) {
            Button { withAnimation(Motion.quick) { keep(!isOn) } } label: { Image(systemName: isOn ? "bookmark.fill" : "bookmark").contentTransition(.symbolEffect(.replace)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(isOn ? Text("Remove the bookmark") : Text("Bookmark this question")).accessibilityIdentifier("keep-\(question.id)")
            Menu { Button("Report a problem", systemImage: "exclamationmark.bubble") { reports = true } } label: { Image(systemName: "ellipsis").frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for this question")).accessibilityIdentifier("more-\(question.id)")
        }
        .font(.headline).buttonStyle(.plain).sensoryFeedback(.selection, trigger: isOn)
        .sheet(isPresented: $reports) { ReportSheet(question: question) }
    }
}

/// Every question as a number: answered, open, or marked for later.
private struct QuestionMap: View {
    let sitting: ExamSitting, here: Int, open: (Int) -> Void, handIn: () -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let questions = sitting.exam.questions
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("All questions").type(.heading).foregroundStyle(Color.ink)
                        if sitting.exam.bank?.isWritten != true { Text("\(sitting.answered) of \(questions.count) answered").type(.detail, digits: true).foregroundStyle(Color.muted) }
                        if !sitting.later.isEmpty { Text("\(sitting.later.count) for later").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    Spacer()
                    Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(Color.ink).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel(Text("Close"))
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: Space.s)], spacing: Space.s) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        let did = sitting.picks[q.id] != nil, later = sitting.later.contains(q.id)
                        Button { open(i) } label: {
                            Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(did ? Color.onBrand : .ink).minimumScaleFactor(0.6)
                                .frame(maxWidth: .infinity, minHeight: 48).background(did ? Color.brand : .card, in: .rect(cornerRadius: 14))
                                .overlay { if i == here { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ink, lineWidth: 2) } }
                                .overlay(alignment: .topTrailing) { if later { Image(systemName: "flag.fill").font(.caption2).foregroundStyle(did ? Color.onBrand : .brand).padding(Space.xs) } }
                        }
                        .buttonStyle(PressStyle()).accessibilityLabel(Text("Question \(i + 1)")).accessibilityValue(later ? Text("Marked for later") : did ? Text("Answered") : Text("Open")).accessibilityIdentifier("to-\(i + 1)")
                    }
                }
            }
            .padding(Space.page).padding(.top, Space.s)
        }
        .foot { Button(action: handIn) { Text("Hand in") }.buttonStyle(MainButton()).accessibilityIdentifier("map-hand-in") }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

// MARK: Pictures and reports

struct ExamPictureView: View {
    let picture: ExamPicture, exams: ExamsModel
    var opens = true
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    @State private var failed = false
    @State private var isLarge = false
    private var shape: CGFloat { picture.width > 0 && picture.height > 0 ? picture.width / picture.height : 1.6 }
    private var words: Text { picture.alt.map { Text(verbatim: $0) } ?? Text("Picture for the question") }

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Space.m).fill(.white) // scans and drawings are made for white paper
            if let image { Image(uiImage: image).resizable().scaledToFit().padding(Space.s).accessibilityHidden(true) } else if failed {
                Button { Task { await load() } } label: { Label("Load the picture again", systemImage: "arrow.clockwise").type(.detail).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(Color.night)
            } else { ProgressView().tint(Color.night) }
        }
        .aspectRatio(shape, contentMode: .fit).frame(maxHeight: 320)
        .overlay(alignment: .bottomTrailing) { if opens, image != nil { Image(systemName: "arrow.up.left.and.arrow.down.right").font(.caption2.bold()).foregroundStyle(Color.night).frame(width: 26, height: 26).background(.white.opacity(0.92), in: .circle).offset(x: 5, y: 5).accessibilityHidden(true) } }
        .contentShape(.rect).modifier(Opens(isOn: opens && image != nil) { isLarge = true })
        .accessibilityElement(children: failed ? .contain : .ignore).accessibilityLabel(words).accessibilityAddTraits(opens ? [.isImage, .isButton] : .isImage).accessibilityHint(opens ? Text("Enlarge the picture") : Text(verbatim: ""))
        .task { await load() }
        .fullScreenCover(isPresented: $isLarge) {
            PageZoom(image: image, shape: 1 / shape, tapped: { _ in }, sharp: { _, _ in nil }).ignoresSafeArea().background(Color.white.ignoresSafeArea()).accessibilityLabel(words)
                .overlay(alignment: .topLeading) { Button { isLarge = false } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(Color.night).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).padding(Space.page).accessibilityLabel(Text("Close")) }
                .overlay { OwnMark() }.modifier(NobodyWatches())
                .preferredColorScheme(.light)
        }
    }
    private func load() async { failed = false; image = await exams.picture(picture); failed = image == nil && !Task.isCancelled }
    private struct Opens: ViewModifier { let isOn: Bool, act: () -> Void; func body(content: Content) -> some View { if isOn { content.onTapGesture(perform: act) } else { content } } }
}

private struct ReportSheet: View {
    let question: ExamQuestion
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var chosen: PhotosPickerItem?
    @State private var picks = false
    @State private var picture: Data?
    @State private var isBusy = false
    @State private var isSent = false
    @State private var trouble: SignInTrouble?
    @FocusState private var writes: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("What is wrong here?").type(.title).foregroundStyle(Color.ink)
            if isSent { Label("Thank you. We look at it.", systemImage: "checkmark.circle.fill").type(.body).foregroundStyle(Color.right).accessibilityIdentifier("report-sent"); Spacer(minLength: 0) } else {
                TextField(text: $words, axis: .vertical) { Text("For example: two answers are right") }.type(.body).lineLimit(4...8).focused($writes).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("report-words")
                    .onChange(of: words) { if words.count > 2000 { words = String(words.prefix(2000)) } }
                if let picture, let i = UIImage(data: picture) {
                    HStack(spacing: Space.m) {
                        Image(uiImage: i).resizable().scaledToFill().frame(width: 64, height: 64).clipShape(.rect(cornerRadius: 12)).accessibilityLabel(Text("Your picture"))
                        Button { withAnimation(Motion.quick) { self.picture = nil; chosen = nil } } label: { Text("Remove").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                    }
                } else {
                    Button { picks = true } label: { Label("Add a picture", systemImage: "photo").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.photosPicker(isPresented: $picks, selection: $chosen, matching: .images).accessibilityIdentifier("report-picture")
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Spacer(minLength: 0)
                Button { send() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Send") } }.buttonStyle(MainButton()).disabled(isBusy || words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("send-report")
            }
        }
        .padding(Space.xl).padding(.top, Space.s).frame(maxWidth: .infinity, alignment: .leading).background(Color.paper)
        .onChange(of: chosen) { _, c in guard let c else { return }; Task { let all = await Pages.jpegs(await Pages.pictures([c])); withAnimation(Motion.quick) { picture = all.first } } }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy).onAppear { writes = true }.sensoryFeedback(.success, trigger: isSent) { $1 }
    }
    private func send() {
        isBusy = true; trouble = nil
        Task {
            do {
                let said = words.trimmingCharacters(in: .whitespacesAndNewlines), picture = picture
                try await model.exams.ask { api, token in
                    if let picture { try await api.report(question.id, words: said, picture: picture, of: question.home, token: token) } else { try await api.report(question.id, words: said, of: question.home, token: token) }
                }
                writes = false; withAnimation(Motion.settle) { isSent = true }; try? await Task.sleep(for: .seconds(1.6)); dismiss()
            } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

// MARK: The marked paper

/// The light splits into right, wrong and left out.
private struct ResultPage: View {
    let desk: ExamDesk, sitting: ExamSitting
    enum Show: Hashable { case all, wrong, open }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var size
    @State private var show = Show.all
    @State private var next: ExamDesk?

    private var exam: Exam { sitting.exam }
    private var parts: [(mark: Exam.Mark, count: Int)] { [.right, .wrong, .open].map { m in (m, exam.questions.count { exam.mark($0) == m }) } }
    private func count(_ m: Exam.Mark) -> Int { exam.questions.count { exam.mark($0) == m } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    exam.name.type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    if let p = exam.bank?.paper { FreeLine(paper: p).type(.detail, digits: true).foregroundStyle(Color.muted) } else if let b = exam.bank { PlaceLine(place: b.chapters, countsMany: b.isFree).type(.detail).foregroundStyle(Color.muted) }
                    if let r = exam.result {
                        Group { if r.isAutomatic { Text("Time is over. Your answers are handed in.") } else { Text("Handed in after \(Text(Duration.seconds(r.seconds), format: .units(allowed: [.hours, .minutes, .seconds], width: .wide, maximumUnitCount: 2)))") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                    }
                }
                if exam.bank?.isWritten == true { WrittenResult(desk: desk, exam: exam) } else { picked }
                AnalysisLink()
                if let b = BankChoice(again: exam), exam.bank?.isForTeacher != true || exam.bank?.isMarked == true {
                    Button { next = ExamDesk(.bank(b), exams: desk.exams) } label: { Label(b.set != nil || b.paper != nil ? "Take it again" : b.isWritten ? "A new written exam" : "A new mixed exam", systemImage: b.set == nil && b.paper == nil ? "shuffle" : "arrow.counterclockwise").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("bank-again")
                }
            }
            .page()
        }
        .overlay { OwnMark() }.modifier(NobodyWatches())
        .foot { if let s = desk.sending { SendPaperFoot(sending: s) } else { Button { dismiss() } label: { Text("Done") }.buttonStyle(MainButton()).accessibilityIdentifier("done") } }
        .task { await desk.follow() }
        .sensoryFeedback(.success, trigger: exam.id, condition: { _, _ in sitting.notice == .timeOver })
        .task { await model.exams.load() }
        .task { await Maths.shared.prepare(exam.questions.flatMap(\.texts), em: TypeStyle.body.em(at: size), isRich: exam.bank != nil) }
        .modifier(DeskCover(desk: $next))
    }

    /// An exam with answers to pick.
    @ViewBuilder private var picked: some View {
        wall
        if let r = exam.result { Text("\(Int(r.score ?? 0)) of \(exam.count) right").type(.heading, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("score") }
        if exam.bank == nil { facts }
        if count(.wrong) + count(.open) > 0, exam.retry == nil, exam.bank == nil {
            Button { next = ExamDesk(.retry(ExamRetry(.both, chapter: exam.chapter.id), count: model.exams.counts?.count(ExamRetry(.both, chapter: exam.chapter.id)) ?? count(.wrong) + count(.open)), exams: desk.exams) } label: { Label("Try the wrong ones again", systemImage: "arrow.counterclockwise").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule) }
                .buttonStyle(PressStyle()).accessibilityIdentifier("retry-now")
        }
        if exam.bank == nil, exam.retry == nil, model.exams.boards?.boards.contains(where: { $0.id == BoardLine.chapters }) == true { BoardDoor(key: BoardLine.chapters, chapter: exam.chapter.id).card(0) }
        TimeWent(seconds: exam.times, questions: exam.questions.map(\.id))
        SectionTitle(title: "All questions", trailing: exam.chapter.credit.map { by in Text("Questions prepared by \(by)") })
        Picker(selection: $show) { Text("All").tag(Show.all); Text("Wrong \(count(.wrong))").tag(Show.wrong); Text("Left out \(count(.open))").tag(Show.open) } label: { Text("All questions") }.pickerStyle(.segmented)
        let rows = Array(exam.questions.enumerated()).filter { show == .all || exam.mark($0.element) == (show == .wrong ? .wrong : .open) }
        if rows.isEmpty { Text("Nothing left here. Well done.").type(.body).foregroundStyle(Color.muted).card() }
        ForEach(rows, id: \.element.id) { i, q in
            ReviewCard(question: q, number: i + 1, pick: exam.answers[q.id], exams: desk.exams, seconds: exam.times?[q.id]) { QuestionTools(desk: desk, question: q) }
        }
    }

    private var wall: some View {
        // Each part gets room for its word, and the rest of the height by its share.
        let shown = parts.filter { $0.count > 0 }, total = Double(max(exam.questions.count, 1)), least = 0.18, free = 1 - least * Double(shown.count)
        var at = 0.0
        let bands = shown.map { p in let h = least + free * Double(p.count) / total; defer { at += h }; return Band(subject: Self.colour(p.mark), minutes: p.count, lit: 1, start: at, end: at + h) }
        let g = PrismGeometry(size: .zero, x: 0.25, y: 0.5, reach: 0.27, top: 0, bottom: 1, level: 0.5)
        return PrismView(bands: bands, geometry: g)
            .overlay { GemWords(geometry: g) { Text(percent: exam.result?.percent ?? 0).type(.title, digits: true) } }
            .overlay {
                GeometryReader { box in
                    ForEach(Array(zip(bands, shown)), id: \.0.id) { band, p in
                        HStack { Self.name(p.mark); Spacer(minLength: Space.s); Text(p.count, format: .number) }.type(.headline, digits: true).foregroundStyle(Color.night).lineLimit(1).minimumScaleFactor(0.5)
                            .padding(.horizontal, Space.l).frame(width: box.size.width * 0.5, height: box.size.height * (band.end - band.start)).padding(.top, box.size.height * band.start).frame(maxWidth: .infinity, alignment: .trailing)
                    }
                }
            }
            .frame(height: 240).background(Color.field).clipShape(.rect(cornerRadius: Size.panel)).accessibilityElement(children: .combine)
    }
    private static func colour(_ m: Exam.Mark) -> Subject { switch m { case .right: .biology; case .wrong: .chemistry; case .open: .ict } }
    private static func name(_ m: Exam.Mark) -> Text { switch m { case .right: Text("Right"); case .wrong: Text("Wrong"); case .open: Text("Left out") } }

    @ViewBuilder private var facts: some View {
        VStack(spacing: 0) {
            if exam.retry != nil { Fact(title: Text("Off your list"), note: nil, value: Text(count(.right), format: .number), isGood: count(.right) > 0) } else if let r = exam.result {
                let before = desk.bestBefore, percent = r.percent ?? 0, isBest = percent > (before ?? -1)
                Fact(title: isBest ? Text("New best in this chapter") : Text("Best in this chapter"), note: isBest ? before.map { Text("Before: \(Text(percent: $0))") } : nil, value: Text(percent: max(percent, before ?? 0)), isGood: isBest)
                RowLine(inset: Space.l)
                Fact(title: Text("Points earned"), note: Text("One for each question right the first time you meet it"), value: Text(r.points, format: .number.sign(strategy: .always(includingZero: false))), isGood: false)
            }
        }
        .rows()
    }
    private struct Fact: View {
        let title: Text, note: Text?, value: Text, isGood: Bool
        var body: some View {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) { title.type(.body).foregroundStyle(Color.ink); note?.type(.detail, digits: true).foregroundStyle(Color.muted) }
                Spacer(minLength: 0)
                value.type(.headline, digits: true).foregroundStyle(isGood ? Color.right : .ink)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
        }
    }
}

/// A question with its answer, after the exam: what was right, what was picked, and how it is solved.
struct ReviewCard<Tools: View>: View {
    let question: ExamQuestion, number: Int?, pick: Int?, exams: ExamsModel
    var seconds: Int?
    @ViewBuilder let tools: Tools
    @Environment(AppModel.self) private var model
    @State private var isOpen = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.s) {
                if let number {
                    mark
                    Text("Question \(number)").type(.headline, digits: true).foregroundStyle(Color.ink)
                } else if let c = question.chapter { (question.from.map { Text(verbatim: $0.name(model.language)) } ?? Text(verbatim: c.title)).type(.detail).foregroundStyle(c.subject.text).lineLimit(1) }
                Spacer(minLength: 0)
                tools.foregroundStyle(Color.ink)
            }
            .padding(.top, -Space.s).padding(.trailing, -Space.m)
            QuestionWords(question: question, exams: exams).foregroundStyle(Color.ink)
            ForEach(Array(question.parts.enumerated()), id: \.offset) { _, p in PartLine(part: p, question: question).foregroundStyle(Color.ink); if let a = p.answer { ModelAnswer(text: a, question: question) } }
            VStack(alignment: .leading, spacing: Space.xs) { ForEach(question.options.indices, id: \.self) { option($0) } }.environment(\.layoutDirection, .leftToRight)
            if let seconds { YourTime(seconds: seconds) }
            HStack {
                if question.solution != nil || question.solutionPicture != nil || question.note != nil {
                    Button { withAnimation(Motion.settle) { isOpen.toggle() } } label: { Label("How it is solved", systemImage: isOpen ? "chevron.up" : "chevron.down").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("solution-\(question.id)").accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
                }
                Spacer(minLength: 0)
                if let s = question.source { Text(verbatim: s).type(.caption).foregroundStyle(Color.muted) }
            }
            if isOpen {
                if let s = question.solution { Group { if question.isRich { BankText(s, question.figures) } else { MathText(s) } }.foregroundStyle(Color.ink) }
                if let p = question.solutionPicture { ExamPictureView(picture: p, exams: exams) }
                NoteCard(question: question)
            }
            if question.answer == nil, !question.parts.contains(where: { $0.answer != nil }) { Text("The answer comes after you hand in an exam with this question.").type(.detail).foregroundStyle(Color.muted) }
        }
        .card()
    }
    private var mark: some View {
        let isRight = question.isRight == true
        return Image(systemName: pick == nil ? "minus.circle.fill" : isRight ? "checkmark.circle.fill" : "xmark.circle.fill").font(.title2).foregroundStyle(pick == nil ? Color.muted : isRight ? .right : .wrong)
            .accessibilityLabel(pick == nil ? Text("Left out") : isRight ? Text("Right") : Text("Wrong"))
    }
    private func option(_ i: Int) -> some View {
        let isKey = question.answer == i, isMine = pick == i, isRight = isKey || (isMine && question.isRight == true), picture = question.optionPictures.indices.contains(i) ? question.optionPictures[i] : nil
        return HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(verbatim: ExamQuestion.letter(i)).type(.headline).foregroundStyle(isRight ? Color.right : isMine ? .wrong : .muted).frame(width: 24)
            VStack(alignment: .leading, spacing: Space.xs) {
                if !question.options[i].isEmpty { OptionWords(question: question, i: i).foregroundStyle(Color.ink) }
                if let picture { ExamPictureView(picture: picture, exams: exams).frame(maxHeight: 140) }
                if isMine { Text("Your answer").type(.caption).foregroundStyle(isRight ? Color.right : .wrong) }
            }
            Spacer(minLength: 0)
            if isRight { Image(systemName: "checkmark").font(.headline).foregroundStyle(Color.right).accessibilityLabel(Text("Right")) } else if isMine { Image(systemName: "xmark").font(.headline).foregroundStyle(Color.wrong).accessibilityLabel(Text("Wrong")) }
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.s).background { if isRight || isMine { RoundedRectangle(cornerRadius: 14).fill((isRight ? Color.right : .wrong).opacity(0.12)) } }
        .accessibilityElement(children: .combine)
    }
}
