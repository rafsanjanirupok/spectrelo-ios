import SpectreloCore
import SwiftUI

struct CourseExamPlace: Hashable, Identifiable { let course: String, exam: String; var id: String { exam } }

/// The exams of one course or batch, as rows.
struct CourseExamsPage: View {
    let course: String, name: String, subject: Subject
    @Environment(AppModel.self) private var model
    @State private var trouble: SignInTrouble?
    var body: some View {
        SmallPage(title: "Exams", line: Text(verbatim: name)) {
            if let all = model.courses.exams[course] { if all.isEmpty { EmptyCard(symbol: "checklist", words: "No exams yet. When your tutor sets one, it stands here.") } else { CourseExamRows(course: course, subject: subject) } }
            else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { WaitingRows() }
        }
        .refreshable { await load() }.task { await load() }
    }
    private func load() async { do { try await model.courses.loadExams(of: course); trouble = nil } catch { trouble = SignInTrouble(error, google: false) } }
}

struct CourseExamRows: View {
    let course: String, subject: Subject
    @Environment(AppModel.self) private var model
    var body: some View {
        if let all = model.courses.exams[course], !all.isEmpty {
            VStack(spacing: 0) {
                ForEach(all) { e in
                    NavigationLink(value: CourseExamPlace(course: course, exam: e.id)) {
                        ExamRow(subject: subject, percent: e.best.flatMap { b in b.score.map { Int((100 * $0 / max(1, e.marks)).rounded()) } }, title: Text(verbatim: e.title)) { line(e) }
                    }
                    .accessibilityIdentifier("exam-\(e.id)")
                    if e.id != all.last?.id { RowLine(inset: 72) }
                }
            }
            .buttonStyle(.plain).rows()
        }
    }
    @ViewBuilder private func line(_ e: CourseExam) -> some View {
        if e.running != nil { Text("Your exam is running") } else if e.status == .takenDown { Text("Withdrawn by Spectrelo") } else if e.status == .withdrawn { Text("Withdrawn") }
        else if let b = e.best { if b.provisional { Text("\(Text(b.score ?? 0, format: .number)) of \(Text(e.marks, format: .number)) so far, waiting for marks") } else { Text("\(Text(b.score ?? 0, format: .number)) of \(Text(e.marks, format: .number))") } }
        else if e.status == .scheduled, let at = e.opensAt { Text("Opens \(Text(at, format: .dateTime.day().month().hour().minute()))") } else if e.isOpen, let at = e.closesAt { Text("Open until \(Text(at, format: .dateTime.day().month().hour().minute()))") }
        else if e.isOpen { Text("Open") } else { Text("Closed") }
    }
}

/// Whoever runs the course sets the exam and marks it, and cannot sit it: the same link opens their page of it.
struct CourseExamDoor: View {
    let place: CourseExamPlace
    @Environment(AppModel.self) private var model
    var body: some View {
        if let c = model.courses.course(place.course), c.teaches { ClassesDoor { TaughtExamPage(desk: model.classes.desk(ClassRoom(c)), id: place.exam) } } else { CourseExamPage(place: place) }
    }
}

/// One exam before and after sitting it.
struct CourseExamPage: View {
    let place: CourseExamPlace
    @Environment(AppModel.self) private var model
    @State private var read: CourseExam?
    @State private var trouble: SignInTrouble?
    @State private var isStarting = false
    @State private var paper: CoursePaper?
    @State private var board: CourseBoard?
    private var exam: CourseExam? { model.courses.exams[place.course]?.first { $0.id == place.exam } ?? read }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let e = exam { about(e); if let board { ranks(board) } } else if trouble == nil { WaitingRows() }
                if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
            }
            .page()
        }
        .softEdges().background(Color.paper).navigationTitle(Text("Exam")).navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .tabBar)
        .refreshable { await load() }
        .foot {
            if let e = exam, let r = e.running { Button { open(r, e) } label: { Text("Back to my exam") }.buttonStyle(MainButton()).disabled(isStarting).accessibilityIdentifier("go-on-exam") }
            else if let e = exam, e.isOpen, e.left > 0 { Button { start(e) } label: { if isStarting { ProgressView().tint(Color.onBrand) } else if e.used > 0 { Text("Start another try") } else { Text("Start the exam") } }.buttonStyle(MainButton()).disabled(isStarting).accessibilityIdentifier("sit") }
        }
        .task { await load() }
        .fullScreenCover(item: $paper, onDismiss: { Task { await load() } }) { p in if let e = exam { CourseSittingCover(exam: e, paper: p) } }
    }

    @ViewBuilder private func about(_ e: CourseExam) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: e.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            if let c = model.courses.course(place.course) { Text(verbatim: c.title).type(.detail).foregroundStyle(Color.muted) }
            if let i = e.instructions, !i.isEmpty { Text(verbatim: i).type(.body).foregroundStyle(Color.ink).padding(.top, Space.s) }
        }
        VStack(spacing: 0) {
            fact("list.number", Text("\(Text("\(e.count) questions")), \(marks(e.marks))"))
            RowLine(inset: 56); if let m = e.minutes { fact("clock", Text("\(m) min. The clock does not stop if you leave.")) } else { fact("clock", Text("No time limit")) }
            if e.hasWritten { RowLine(inset: 56); fact("pencil.line", Text("Written questions: type your answer, or write on paper and photograph the pages.")) }
            if e.hasWritten, e.photoMinutes > 0, e.minutes != nil || e.closesAt != nil { RowLine(inset: 56); fact("camera", Text("After the writing time you get \(e.photoMinutes) more minutes, only for photos.")) }
            if let at = e.opensAt, e.status == .scheduled { RowLine(inset: 56); fact("calendar", Text("Opens \(Text(at, format: .dateTime.day().month().hour().minute()))")) }
            if let at = e.closesAt { RowLine(inset: 56); fact("calendar", Text("Closes \(Text(at, format: .dateTime.day().month().hour().minute()))")) }
            RowLine(inset: 56); fact("arrow.counterclockwise", Text("\(e.used) of \(e.tries) tries used"))
        }
        .rows()
        if e.running == nil, !(e.isOpen && e.left > 0) {
            (e.status == .takenDown ? Text("Withdrawn by Spectrelo") : e.status == .scheduled ? Text("This exam is not open yet.") : e.isOpen ? Text("You have used all your tries.") : Text("This exam is not open.")).type(.body).foregroundStyle(Color.muted)
        }
        let done = e.sittings.filter { !$0.isRunning }
        if !done.isEmpty {
            SectionTitle(title: "Your tries")
            VStack(spacing: 0) {
                ForEach(done) { s in
                    Button { open(s.id, e) } label: {
                        HStack { Text("Try \(s.number)").type(.body).foregroundStyle(Color.ink); Spacer(); ScoreText(paper: s).type(.headline, digits: true).foregroundStyle(Color.ink); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
                            .padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(isStarting).accessibilityIdentifier("sitting-\(s.id)")
                    if s.id != done.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
    }
    private func fact(_ symbol: String, _ words: Text) -> some View {
        HStack(spacing: Space.m) { Image(systemName: symbol).foregroundStyle(Color.muted).frame(width: 28).accessibilityHidden(true); words.type(.body, digits: true).foregroundStyle(Color.ink); Spacer(minLength: 0) }.padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap)
    }
    @ViewBuilder private func ranks(_ b: CourseBoard) -> some View {
        SectionTitle(title: "Ranking", trailing: b.me.map { Text("You are number \($0.place)") })
        VStack(spacing: 0) {
            ForEach(Array(b.rows.enumerated()), id: \.offset) { i, r in
                HStack(spacing: Space.m) {
                    Text(r.place, format: .number).type(.headline, digits: true).frame(minWidth: 28)
                    Group { if r.me { Text("You") } else if let n = r.name { Text(verbatim: n) } else { Text("A student") } }.type(r.me ? .headline : .body).lineLimit(1)
                    Spacer(minLength: Space.s); Text("\(Text(r.score, format: .number)) of \(Text(b.marks, format: .number))").type(.detail, digits: true)
                }
                .foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(r.me ? Color.brand.opacity(0.1) : .clear).accessibilityElement(children: .combine)
                if i < b.rows.count - 1 { RowLine(inset: 56) }
            }
        }
        .rows().clipShape(.rect(cornerRadius: Size.panel))
        Text("Names show only for students who chose to show them. You choose in Settings.").type(.caption).foregroundStyle(Color.muted)
    }

    private func load() async {
        do {
            let e = try await model.courses.loadExam(place.exam, of: place.course); read = e; trouble = nil
            if e.hasBoard, e.sittings.contains(where: { !$0.isRunning }) { let b = try? await model.courses.ask { try await $0.courseBoard(of: e, token: $1) }; if let b { withAnimation(Motion.quick) { board = b } } }
        } catch { if !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } }
    }
    private func start(_ e: CourseExam) {
        isStarting = true; trouble = nil
        Task {
            defer { isStarting = false }
            do { paper = try await model.courses.ask { try await $0.sit(e, token: $1) } } catch {
                // Begun on another phone already: on with that one.
                if (error as? APIError)?.problem?.code == "attempt_running", let now = try? await model.courses.loadExam(place.exam, of: place.course), let r = now.running { await show(r, now) } else { trouble = SignInTrouble(error, google: false) }
            }
        }
    }
    private func open(_ id: String, _ e: CourseExam) { isStarting = true; trouble = nil; Task { await show(id, e); isStarting = false } }
    private func show(_ id: String, _ e: CourseExam) async { do { paper = try await model.courses.ask { try await $0.coursePaper(id, of: e, token: $1) } } catch { trouble = SignInTrouble(error, google: false) } }
}

private struct ScoreText: View {
    let paper: CoursePaper
    var body: some View { Text("\(Text(paper.score ?? 0, format: .number)) of \(Text(paper.marks, format: .number))") }
}

// MARK: Sitting it

private struct CourseSittingCover: View {
    let exam: CourseExam, paper: CoursePaper
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var sitting: CourseSitting?
    var body: some View {
        NavigationStack {
            Group {
                if let s = sitting { if s.isGone { gone } else if s.isRunning { CoursePaperPage(exam: exam, sitting: s).transition(.opacity) } else { CourseResult(exam: exam, paper: s.paper, lost: s.lost, notice: s.notice).transition(.opacity) } }
                else if !paper.isRunning { CourseResult(exam: exam, paper: paper, lost: 0, notice: nil) } else { Color.paper }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper).navigationBarTitleDisplayMode(.inline)
            .toolbar { if sitting?.isRunning != true { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("close-exam") } } }
            .animation(Motion.settle, value: sitting?.isRunning)
        }
        .onAppear { if sitting == nil, paper.isRunning { sitting = model.courses.sitting(paper, of: exam) } }
        .environment(\.locale, model.language.locale).environment(\.layoutDirection, model.language.isRightToLeft ? .rightToLeft : .leftToRight).environment(\.calendar, .gregorianHere).tint(.brand)
        .interactiveDismissDisabled()
    }
    private var gone: some View { Text("This exam is not open to you any more.").type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(Space.page) }
}

private struct CoursePaperPage: View {
    let exam: CourseExam, sitting: CourseSitting
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var place: String?
    @State private var asksToHandIn = false
    @State private var asksToLeave = false
    @State private var asksWithout = false
    @State private var showsMap = false
    @FocusState private var writes: String?
    private var questions: [CourseQuestion] { sitting.paper.questions }
    private var index: Int { questions.firstIndex { $0.id == place } ?? 0 }
    private var isLast: Bool { index == questions.count - 1 }

    var body: some View {
        VStack(spacing: 0) {
            if sitting.isPhotosOnly {
                VStack(alignment: .leading, spacing: 0) { Text("The writing time is over. Now only photos.").type(.headline); Text("Add the photos of your pages. What you sent is handed in by itself when the time is over.").type(.detail) }
                    .foregroundStyle(Color.ink).card(Space.m).padding(.horizontal, Space.page).padding(.bottom, Space.s).accessibilityIdentifier("only-photos")
            }
            if questions.isEmpty { Text("This exam has no questions.").type(.body).foregroundStyle(Color.muted).frame(maxHeight: .infinity) }
            ScrollView(.horizontal) {
                LazyHStack(spacing: 0) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        CourseQuestionPage(sitting: sitting, question: q, number: i + 1, writes: $writes).containerRelativeFrame(.horizontal)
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
            if let c = sitting.shown { ToolbarItem(placement: .topBarTrailing) { LeftPill(clock: c, isPhotos: sitting.isPhotosOnly) } }
            ToolbarItemGroup(placement: .keyboard) { Spacer(); Button { writes = nil } label: { Text("Done") } }
        }
        .overlay { if sitting.work != .none { busy } }
        .modifier(NobodyWatches())
        .sheet(isPresented: $showsMap) { CourseMap(sitting: sitting, here: index) { i in showsMap = false; go(to: i) } }
        .examWindow("Leave this exam?", isPresented: $asksToLeave, words: Text("The clock does not stop. Your answers are kept, and you can come back until the time is over."), stay: ExamChoice(name: "Keep going"), go: [ExamChoice(name: "Leave, the clock goes on") { Task { sitting.look(at: nil); await sitting.flush(); dismiss() } }])
        .examWindow("Some photos are not sent", isPresented: $asksWithout, words: Text("Your teacher will not see these pages, and you cannot add them later."), stay: ExamChoice(name: "Back to the photos") { if let q = sitting.pages.missing.first?.question, let i = questions.firstIndex(where: { $0.id == q }) { go(to: i) } }, go: [ExamChoice(name: "Hand in without them") { Task { _ = await sitting.handIn(withoutPages: true) } }])
        .examWindow("Hand in now?", isPresented: $asksToHandIn, words: handingIn, stay: staying, go: [ExamChoice(name: "Hand in") { Task { if await sitting.handIn() == .missing { asksWithout = true } } }], isReady: open == nil)
        .onAppear { if place == nil { place = questions.first { !sitting.isAnswered($0) }?.id ?? questions.first?.id }; UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .onChange(of: phase) { if phase == .active { Task { await sitting.readAgain(); sitting.pages.send() } } else { Task { let hold = UIApplication.shared.beginBackgroundTask(); await sitting.flush(); await sitting.pages.settle(.seconds(20)); UIApplication.shared.endBackgroundTask(hold) } } }
        .onChange(of: place) { writes = nil }
        .onChange(of: phase == .active ? place : nil, initial: true) { _, now in sitting.look(at: now) }
        .task(id: sitting.notice) { if sitting.notice != nil { try? await Task.sleep(for: .seconds(7)); if !Task.isCancelled { withAnimation(Motion.quick) { sitting.notice = nil } } } }
    }
    private var open: Int? { questions.firstIndex { !sitting.isAnswered($0) } }
    private var staying: ExamChoice { if let open { ExamChoice(name: "Go to an open question") { go(to: open) } } else { ExamChoice(name: "Keep going") } }
    private var handingIn: Text { Text("\(open == nil ? Text("Every question is answered.") : Text("Not answered yet: \(questions.count - sitting.answered).")) \(Text("You cannot change anything after you hand in."))") }
    private func go(to i: Int) { withAnimation(Motion.settle) { place = questions[min(max(i, 0), questions.count - 1)].id } }

    @ViewBuilder private var words: some View {
        let line: Text? = switch sitting.notice {
        case .notSaved: Text("Your last answer is not saved yet. Check the internet, then hand in again.")
        case .textLate: Text("The writing time had ended, so your last change was not saved. You can still add photos.")
        case .notHandedIn: Text("Not handed in yet. Check the internet and try again. Your answers are kept.")
        case .refused(let w): w.map { Text(verbatim: $0) } ?? Text("That did not work. Try again.")
        case .closed, .timeOver, nil: sitting.saving == .again ? Text("Some answers are not saved yet. They are sent by themselves when the internet is back.") : nil
        }
        if let line {
            line.type(.detail).foregroundStyle(Color.ink).padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(maxWidth: .infinity)
                .glassEffect(.regular, in: .rect(cornerRadius: Size.inner)).transition(.move(edge: .bottom).combined(with: .opacity)).accessibilityIdentifier("exam-words")
        }
    }
    @ViewBuilder private var bar: some View {
        if writes == nil {
            HStack(spacing: Space.s) {
                Button { showsMap = true } label: { HStack(spacing: Space.xs) { Image(systemName: "square.grid.2x2").font(.headline); Text("\(sitting.answered)/\(questions.count)").type(.headline, digits: true).environment(\.layoutDirection, .leftToRight) }.padding(.horizontal, Space.m).frame(minHeight: Size.button).contentShape(.rect) }
                    .foregroundStyle(Color.ink).glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel(Text("All questions, \(sitting.answered) of \(questions.count) answered")).accessibilityIdentifier("map")
                Button { if isLast { asksToHandIn = true } else { go(to: index + 1) } } label: { Text(isLast ? "Hand in" : "Next").contentTransition(.opacity) }
                    .buttonStyle(MainButton()).accessibilityIdentifier("next")
            }
            .buttonStyle(.plain).dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
    }
    private var busy: some View {
        VStack(spacing: Space.m) {
            ProgressView().controlSize(.large)
            Group {
                switch sitting.work {
                case .waitingForInternet: Text("The time is over. Your exam is handed in as soon as the internet is back. Keep this page open.")
                case .lastPhotos: Text("The time is over. Your last photos are collected, up to half a minute.")
                default: Text("Handing in")
                }
            }
            .type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
        }
        .padding(Space.xl).frame(maxWidth: 340).glassEffect(.regular, in: .rect(cornerRadius: Size.panel)).padding(Space.page)
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper.opacity(0.7)).contentShape(.rect).accessibilityAddTraits(.isModal)
    }
}

/// The time left. This clock cannot be paused, so it is no button.
private struct LeftPill: View {
    let clock: ExamClock, isPhotos: Bool
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            let left = clock.seconds()
            HStack(spacing: Space.xs) { if isPhotos { Image(systemName: "camera").font(.footnote) }; Text(clock: left).type(.headline, digits: true) }.foregroundStyle(left <= 60 ? Color.wrong : .ink).padding(.horizontal, Space.m)
                .accessibilityElement(children: .ignore).accessibilityLabel(isPhotos ? Text("Time left for photos") : Text("Time left")).accessibilityValue(Text(Duration.seconds(left), format: .units(allowed: [.hours, .minutes, .seconds], width: .wide))).accessibilityIdentifier("time-left")
                .onChange(of: left) { was, now in
                    if was > 300, now <= 300, now > 60 { AccessibilityNotification.Announcement(String(localized: "5 minutes left")).post() } else if was > 60, now <= 60, now > 0 { AccessibilityNotification.Announcement(String(localized: "1 minute left")).post() }
                }
        }
    }
}

private struct CourseQuestionPage: View {
    let sitting: CourseSitting, question: CourseQuestion, number: Int
    @FocusState.Binding var writes: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack { Text("Question \(number) of \(sitting.paper.questions.count)"); Spacer(); marks(question.marks) }.type(.detail, digits: true).foregroundStyle(Color.muted)
                Text(verbatim: question.stem).type(.heading).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                if let p = question.picture { ExamPictureView(picture: p, exams: model.exams) }
                if question.kind == .several { Text("Choose all that are right").type(.detail).foregroundStyle(Color.muted) }
                if question.kind == .written { written } else { VStack(spacing: Space.s) { ForEach(question.options) { option($0) } }.disabled(sitting.isPhotosOnly) }
            }
            .padding(.horizontal, Space.page).padding(.vertical, Space.s).readable()
        }
        .scrollDismissesKeyboard(.interactively)
        .onScrollPhaseChange { _, now in if now == .interacting { sitting.touched() } }
    }
    private func option(_ o: CourseQuestion.Option) -> some View {
        let on = sitting.answers[question.id]?.selected.contains(o.id) == true, many = question.kind == .several
        return Button { withAnimation(Motion.quick) { sitting.choose(o.id, in: question) } } label: {
            HStack(spacing: Space.m) {
                Image(systemName: many ? on ? "checkmark.square.fill" : "square" : on ? "largecircle.fill.circle" : "circle").font(.title3).foregroundStyle(on ? Color.onBrand : .muted)
                VStack(alignment: .leading, spacing: Space.s) { optionText(question, o).type(.body); if let p = question.optionPictures[o.id] { ExamPictureView(picture: p, exams: model.exams, opens: false).frame(maxHeight: 140) } }.foregroundStyle(on ? Color.onBrand : .ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: 56).background(on ? Color.brand : .card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("\(question.id)-\(o.id)")
    }
    @ViewBuilder private var written: some View {
        let isFixed = sitting.isPhotosOnly
        TextField(text: Binding { sitting.answers[question.id]?.text ?? "" } set: { sitting.write($0, in: question) }, axis: .vertical) { Text("Type your answer") }
            .type(.body).foregroundStyle(Color.ink).lineLimit(5...16).focused($writes, equals: question.id).disabled(isFixed)
            .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("write-\(question.id)")
        Text("Or write on paper and photograph each page").type(.detail).foregroundStyle(Color.muted)
        AnswerPhotos(pages: sitting.pages, question: question.id, isFixed: sitting.pages.isClosed) { await model.courses.page($0) }
    }
}
/// True and false stand in the reader's language; every other option is the tutor's own words.
/// "1 mark", "2 marks", "2.5 marks".
private func marks(_ n: Double) -> Text { n == n.rounded() ? Text("\(Int(n)) marks") : Text("\(Text(n, format: .number)) marks") }
func examMarks(_ n: Double) -> Text { marks(n) }
func examOption(_ q: CourseQuestion, _ o: CourseQuestion.Option) -> Text { optionText(q, o) }
private func optionText(_ q: CourseQuestion, _ o: CourseQuestion.Option) -> Text { q.kind == .trueFalse && o.id == "true" ? Text("True") : q.kind == .trueFalse && o.id == "false" ? Text("False") : Text(verbatim: o.text) }

private struct CourseMap: View {
    let sitting: CourseSitting, here: Int, open: (Int) -> Void
    var body: some View {
        let questions = sitting.paper.questions
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                VStack(alignment: .leading, spacing: 0) { Text("All questions").type(.heading).foregroundStyle(Color.ink); Text("\(sitting.answered) of \(questions.count) answered").type(.detail, digits: true).foregroundStyle(Color.muted) }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: Space.s)], spacing: Space.s) {
                    ForEach(Array(questions.enumerated()), id: \.element.id) { i, q in
                        let did = sitting.isAnswered(q)
                        Button { open(i) } label: { Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(did ? Color.onBrand : .ink).frame(maxWidth: .infinity, minHeight: 48).background(did ? Color.brand : .card, in: .rect(cornerRadius: 14)).overlay { if i == here { RoundedRectangle(cornerRadius: 14).strokeBorder(Color.ink, lineWidth: 2) } } }
                            .buttonStyle(PressStyle()).accessibilityLabel(Text("Question \(i + 1)")).accessibilityValue(did ? Text("Answered") : Text("Open"))
                    }
                }
            }
            .padding(Space.page).padding(.top, Space.s)
        }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}

// MARK: Afterwards

private struct CourseResult: View {
    let exam: CourseExam, paper: CoursePaper, lost: Int, notice: CourseSitting.Notice?
    var body: some View {
        let photos = paper.photos.values.reduce(0) { $0 + $1.count }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: exam.title).type(.detail).foregroundStyle(Color.muted)
                    ScoreText(paper: paper).type(.display, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("score")
                    if paper.isProvisional { Text("So far. Your teacher still marks the written answers.").type(.body).foregroundStyle(Color.ink) }
                    if photos > 0 { Text("\(photos) photographed pages were handed in.").type(.detail).foregroundStyle(Color.muted) }
                    if lost > 0 { Text("\(lost) photos did not arrive in time and are not in your exam.").type(.detail).foregroundStyle(Color.wrong) }
                    if paper.isAuto { Text("Handed in by itself when the time was over.").type(.detail).foregroundStyle(Color.muted) } else if notice == .closed { Text("This exam has ended, and your answers were handed in.").type(.detail).foregroundStyle(Color.muted) }
                }
                .card()
                if paper.isTakenDown { Text("Withdrawn by Spectrelo").type(.body).foregroundStyle(Color.ink).card() } else {
                    if !paper.isKeyOut { Label("The answers and the marks of each question appear once the exam has closed for everyone.", systemImage: "lock").type(.body).foregroundStyle(Color.ink).card() }
                    TimeWent(seconds: paper.times, questions: paper.questions.map(\.id))
                    ForEach(Array(paper.questions.enumerated()), id: \.element.id) { i, q in CourseReview(paper: paper, question: q, number: i + 1) }
                    AnalysisLink()
                }
            }
            .page()
        }
        .modifier(NobodyWatches()).navigationTitle(Text("Try \(paper.number)"))
    }
}

private struct CourseReview: View {
    let paper: CoursePaper, question: CourseQuestion, number: Int
    @Environment(AppModel.self) private var model
    var body: some View {
        let mark = paper.given[question.id], answer = paper.answers[question.id], pages = paper.photos[question.id] ?? []
        VStack(alignment: .leading, spacing: Space.s) {
            HStack {
                Text("Question \(number)").type(.headline, digits: true).foregroundStyle(Color.ink); Spacer()
                if let mark { if let s = mark.score { Text("\(Text(s, format: .number)) of \(Text(question.marks, format: .number))").type(.headline, digits: true).foregroundStyle(s >= question.marks ? Color.right : s > 0 ? .ink : .wrong) } else { Text("Waiting for marks").type(.detail).foregroundStyle(Color.muted) } }
                else { marks(question.marks).type(.detail, digits: true).foregroundStyle(Color.muted) }
            }
            Text(verbatim: question.stem).type(.body).foregroundStyle(Color.ink)
            if let p = question.picture { ExamPictureView(picture: p, exams: model.exams) }
            if question.kind == .written {
                Text("Your answer").type(.caption).foregroundStyle(Color.muted)
                if let t = answer?.text, !t.isEmpty { Text(verbatim: t).type(.body).foregroundStyle(Color.ink) } else if pages.isEmpty { Text("Not answered").type(.body).foregroundStyle(Color.muted) }
                if !pages.isEmpty { AnswerPageRow(pages: pages) { await model.courses.page($0) } }
                if let m = question.model { Text("Model answer").type(.caption).foregroundStyle(Color.muted).padding(.top, Space.xs); Text(verbatim: m).type(.body).foregroundStyle(Color.ink) }
            } else {
                ForEach(question.options) { option($0, picked: answer?.selected.contains($0.id) == true) }
                if answer?.selected.isEmpty ?? true { Text("Not answered").type(.detail).foregroundStyle(Color.muted) }
                if let s = paper.times?[question.id] { YourTime(seconds: s) }
            }
            if let w = question.why { Text(verbatim: w).type(.body).foregroundStyle(Color.ink).padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.track, in: .rect(cornerRadius: Space.m)) }
            if let p = question.whyPicture { ExamPictureView(picture: p, exams: model.exams) }
            if let c = paper.comments[question.id] { VStack(alignment: .leading, spacing: 0) { Text("Your teacher says").type(.caption).foregroundStyle(Color.muted); Text(verbatim: c).type(.body).foregroundStyle(Color.ink) } }
        }
        .card().accessibilityElement(children: .contain).accessibilityIdentifier("review-\(question.id)")
    }
    private func option(_ o: CourseQuestion.Option, picked: Bool) -> some View {
        let right = paper.isKeyOut && question.right.contains(o.id)
        return HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: right ? "checkmark.circle.fill" : picked ? paper.isKeyOut ? "xmark.circle.fill" : "largecircle.fill.circle" : "circle").foregroundStyle(right ? Color.right : picked && paper.isKeyOut ? .wrong : .muted).accessibilityLabel(right ? Text("Right") : picked && paper.isKeyOut ? Text("Wrong") : Text(verbatim: ""))
            VStack(alignment: .leading, spacing: Space.xs) { optionText(question, o).type(right ? .headline : .body).foregroundStyle(Color.ink); if let p = question.optionPictures[o.id] { ExamPictureView(picture: p, exams: model.exams).frame(maxHeight: 140) }; if picked { Text("Your choice").type(.caption).foregroundStyle(Color.muted) } }
        }
        .accessibilityElement(children: .combine)
    }
}
