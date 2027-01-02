import SpectreloCore
import SwiftUI

/// Every page of practising and of the own questions. One destination in a stack opens them all.
enum PracticePlace: Hashable {
    case home, setup(PracticeSetup), session(String), start(PracticeSetup), review(beforeExam: Bool, anyway: Bool), mistakes, first(course: String?), bank(course: String?), question(String), mocks, mock(String)

    /// Where a next step leads; nil: it is no matter of practice.
    init?(_ k: PlanStep.Kind) {
        switch k {
        case .review: self = .review(beforeExam: false, anyway: false)
        case .mistakes: self = .mistakes
        case .weakTopic(let id, _, _, _, _, _): self = .start(PracticeSetup(topics: [id]))
        case .weakCourse(let id, _, _, _, _, _): self = .start(PracticeSetup(course: id))
        case .practise: self = .start(PracticeSetup())
        case .unfinished(let s, _, _, _): self = .session(s)
        case .noQuestions(let c, _, _), .firstQuestions(let c, _): self = .first(course: c)
        case .replan, .deadline, .doubt, .addCourse: return nil
        }
    }
    /// For the pictures: `-screen practice` and so on.
    static let named: [String: PracticePlace] = ["practice": .home, "questions": .bank(course: nil), "first-questions": .first(course: nil), "mistakes": .mistakes, "mocks": .mocks]
}

struct PracticePlaceView: View {
    let place: PracticePlace
    var body: some View {
        switch place {
        case .home: PracticePage(); case .setup(let s): PracticeSetupPage(setup: s); case .session(let id): PracticeSessionPage(.open(id)); case .start(let s): PracticeSessionPage(.new(s))
        case .review(let e, let a): PracticeSessionPage(.review(beforeExam: e, anyway: a)); case .mistakes: MistakesPage(); case .first(let c): FirstQuestionsPage(course: c)
        case .bank(let c): OwnQuestionsPage(course: c); case .question(let id): OwnQuestionPage(id: id); case .mocks: MocksPage(); case .mock(let id): MockPage(id: id)
        }
    }
}

struct PracticePage: View {
    @Environment(AppModel.self) private var model
    @State private var trouble: SignInTrouble?
    /// Kept by the page, not by the row: a row may go while its page is open.
    @State private var place: PracticePlace?
    var body: some View {
        let practice = PracticeModel.shared, rows = practice.rows.value ?? [], open = rows.filter(\.isOpen), over = rows.filter { $0.finished != nil && $0.closed != "discarded" }
        SmallPage(title: "Practice", line: Text("Test yourself, then see what stayed with you.")) {
            PocketLine()
            if practice.isMadeUp, !model.isDemo { SampleNote() }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let t = practice.courses.trouble ?? practice.rows.trouble { TroubleCard(trouble: t) { Task { await practice.load() } } }
            if practice.courses.value == nil {
                if practice.courses.trouble == nil { WaitingRows() }
            } else if practice.questions == 0 { PracticeNothing { place = .first(course: nil) } } else {
                if let r = practice.review.value { PracticeReviewCard(review: r) { place = $0 } }
                if !open.isEmpty {
                    SectionTitle(title: "Go on where you stopped")
                    VStack(spacing: 0) {
                        ForEach(open.prefix(3)) { r in
                            HStack(spacing: 0) {
                                Button { place = .session(r.id) } label: { PracticeRowLine(row: r) }.buttonStyle(.plain).accessibilityIdentifier("practice-open-\(r.id)")
                                Menu { Button("Close this practice", systemImage: "xmark", role: .destructive) { discard(r) } } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More")).padding(.trailing, Space.s)
                            }
                            if r.id != open.prefix(3).last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                    Text("Your answers stay, also when you put a practice away. After 14 days without an answer it closes by itself.").type(.detail).foregroundStyle(Color.muted)
                }
            }
            VStack(spacing: 0) {
                NavigationLink { OwnQuestionsPage(course: nil) } label: { LinkRow(symbol: "tray.full", subject: .physics, title: "My questions") { Text("Questions: \(practice.questions)") } }.accessibilityIdentifier("practice-bank"); RowLine(inset: 72)
                NavigationLink { MistakesPage() } label: { LinkRow(symbol: "arrow.counterclockwise", subject: .chemistry, title: "My mistakes") { Text("What went wrong more than once") } }.accessibilityIdentifier("practice-mistakes"); RowLine(inset: 72)
                NavigationLink { MocksPage() } label: { LinkRow(symbol: "timer", subject: .maths, title: "Mock exams") { Text("From your own questions, against the clock") } }.accessibilityIdentifier("practice-mocks"); RowLine(inset: 72)
                NavigationLink { OralPage() } label: { LinkRow(symbol: "person.wave.2", subject: .biology, title: "Viva practice") { Text("Answer aloud, then judge yourself") } }.accessibilityIdentifier("practice-oral"); RowLine(inset: 72)
                NavigationLink { QuestionSetsPage() } label: { LinkRow(symbol: "rectangle.stack", subject: .maths, title: "Question sets") { Text("One story, several questions") } }.accessibilityIdentifier("practice-sets")
                if let b = model.exams.boards?.first { RowLine(inset: 72); NavigationLink { LeaderboardPage() } label: { LinkRow(symbol: "trophy.fill", subject: .bangla, title: "Leaderboard") { b.standing(model.language.rawValue) ?? Text("See who has the most points, and your own place.") } }.accessibilityIdentifier("practice-board") }
            }
            .buttonStyle(.plain).rows()
            if !over.isEmpty {
                SectionTitle(title: "Finished lately")
                VStack(spacing: 0) { ForEach(over.prefix(5)) { r in Button { place = .session(r.id) } label: { PracticeRowLine(row: r) }.buttonStyle(.plain); if r.id != over.prefix(5).last?.id { RowLine(inset: Space.l) } } }.rows()
            }
            OtherDoors()
        }
        .foot { if practice.questions > 0 { Button { place = .setup(PracticeSetup()) } label: { Label("Start a practice", systemImage: "play.fill") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-setup") } }
        .navigationDestination(item: $place) { PracticePlaceView(place: $0) }
        .refreshable { await practice.load() }
        .task(id: "\(LearningModel.key(model)) \(practice.changes)") { practice.follow(model); await practice.load() }
    }
    private func discard(_ r: PracticeRow) { trouble = nil; Task { do { try await PracticeModel.shared.discard(r.id) } catch { trouble = SignInTrouble(error, google: false) } } }
}

private struct PracticeRowLine: View {
    let row: PracticeRow
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                name.type(.headline).foregroundStyle(Color.ink).lineLimit(2)
                Group { if let d = row.finished ?? row.started { Text("\(row.answered) of \(row.total) answered, \(Text(d, format: .relative(presentation: .named)))") } else { Text("\(row.answered) of \(row.total) answered") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private var name: Text {
        if row.isReview { return Text("Review") }
        let kind = row.type.flatMap { OwnQuestion.Kind(rawValue: $0) }
        if let t = row.topic { return row.moreTopics > 0 ? Text("\(t) and more") : Text(verbatim: t) }
        if let c = row.course { return Text(verbatim: c.name) }
        return kind.map { Text($0.name) } ?? Text("Mixed questions")
    }
}

/// Nothing to practise yet: the first step, by what is missing.
private struct PracticeNothing: View {
    let first: () -> Void
    var body: some View {
        let has = !PracticeModel.shared.inUse.isEmpty
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Nothing to practise yet").type(.heading).foregroundStyle(Color.ink)
            (has ? Text("Write a few questions in your own words. Five answers are enough to see your first accuracy.") : Text("Here you answer questions and see what to look at again. Begin with a subject, then give it questions.")).type(.body).foregroundStyle(Color.muted)
            if has { Button(action: first) { Text("My first questions") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-first") }
            else { NavigationLink { SubjectsPage() } label: { Text("Add a subject") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-subject") }
        }
        .card()
    }
}

// MARK: Review

private struct PracticeReviewCard: View {
    let review: PracticeReview, go: (PracticePlace) -> Void
    @Environment(AppModel.self) private var model
    @State private var isSet = false
    var body: some View {
        let r = review
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Review").type(.caption).foregroundStyle(Color.muted)
                if r.due > 0 {
                    Text("Due today: \(r.due)").type(.title, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("practice-due")
                    if let d = r.oldest { Text("A question comes back just as you begin to forget it. The oldest was due \(Text(d, format: .relative(presentation: .named))).").type(.detail).foregroundStyle(Color.muted) }
                } else {
                    Text("Nothing is due now").type(.heading).foregroundStyle(Color.ink)
                    if let d = r.next { Text("The next one comes back \(Text(d, format: .relative(presentation: .named))).").type(.detail).foregroundStyle(Color.muted) } else { Text("Answer some questions first. Each comes back after a day, then after three days, then after a week.").type(.detail).foregroundStyle(Color.muted) }
                }
                if let c = r.cap { Text("Reviewed today: \(r.done) of \(c)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                if let c = r.newCap { Text("New ones today: \(r.newDone) of \(c)").type(.detail, digits: true).foregroundStyle(Color.muted) }
            }
            if let c = r.catchUp { catchUp(c).type(.detail, digits: true).foregroundStyle(Color.muted) }
            if let c = r.catchUp, !c.isChosen, model.saved != nil {
                Button { model.change(.reviewCap, to: .number(c.suggested)); isSet = true } label: { Text("Use \(c.suggested) a day") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("practice-use-cap")
            }
            if model.saved != nil { NavigationLink { DailyLimits() } label: { Label("Daily limits", systemImage: "gauge.with.needle").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("practice-limits") }
            if r.isCapped {
                Text("You have done what you set for today. The rest waits until tomorrow.").type(.body).foregroundStyle(Color.ink)
                Button { go(.review(beforeExam: false, anyway: true)) } label: { Text("Review more all the same") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("practice-review-more")
            } else if r.due > 0 {
                Button { go(.review(beforeExam: false, anyway: false)) } label: { Text("Start the review") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-review")
            }
            if r.beforeExam > 0, let e = r.exam {
                Text("Days until \(e): \(r.examIn). Questions that would come back only after it: \(r.beforeExam)").type(.detail, digits: true).foregroundStyle(Color.muted)
                Button { go(.review(beforeExam: true, anyway: false)) } label: { Text("Review them before the exam") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("practice-review-exam")
            }
        }
        .card().sensoryFeedback(.success, trigger: isSet)
    }
    private func catchUp(_ c: PracticeReview.CatchUp) -> Text {
        if let d = c.days { return Text("Overdue: \(c.behind). With \(c.perDay) a day you are even again in days: \(d).") }
        return Text("With \(c.perDay) a day the pile does not shrink: about \(c.incoming) come back every day.")
    }
}

// MARK: Setting one up

struct PracticeSetupPage: View {
    @State private var setup: PracticeSetup
    @State private var count: Int?
    @State private var trouble: SignInTrouble?
    @State private var tags: [String] = []
    @State private var years: [PaperYear] = []
    @Environment(AppModel.self) private var model
    init(setup: PracticeSetup) { _setup = State(initialValue: setup) }

    var body: some View {
        let practice = PracticeModel.shared, topics = setup.course.flatMap { practice.topics[$0] } ?? []
        SmallPage(title: "Start a practice", line: Text("Answer without help first. That keeps your numbers honest.")) {
            part("Subject") { PracticeCoursePick(course: Binding { setup.course } set: { setup.course = $0; setup.topics = [] }, none: "All subjects") }
            if !topics.isEmpty {
                part("Chapters") { FlowRow(spacing: Space.s) { ForEach(topics, id: \.id) { t in Choice(text: Text(verbatim: t.name), isOn: setup.topics.contains(t.id)) { toggle(t.id, in: \.topics) }.accessibilityIdentifier("practice-topic-\(t.id)") } } }
            }
            part("Which questions") {
                FlowRow(spacing: Space.s) { ForEach(PracticeSetup.Focus.allCases, id: \.self) { f in Choice(text: Text(name(f)), isOn: setup.focus == f) { setup.focus = f }.accessibilityIdentifier("practice-focus-\(f.rawValue)") } }
            }
            part("How many") {
                FlowRow(spacing: Space.s) { ForEach(PracticeSetup.counts, id: \.self) { n in Choice(text: Text(n, format: .number), isOn: setup.count == n) { setup.count = n }.accessibilityIdentifier("practice-count-\(n)") } }
                Stepper(value: $setup.count, in: 1...PracticeSetup.most) { Text("Questions: \(setup.count)").type(.body, digits: true).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap)
            }
            part("Kinds of question") {
                FlowRow(spacing: Space.s) { ForEach(OwnQuestion.Kind.allCases, id: \.self) { k in Choice(text: Text(k.name), isOn: setup.kinds.contains(k)) { toggle(k, in: \.kinds) } } }
            }
            part("Only some of them") {
                VStack(spacing: 0) {
                    Toggle(isOn: $setup.onlyFlagged) { Text("Flagged questions only").type(.body).foregroundStyle(Color.ink) }.padding(.horizontal, Space.l).frame(minHeight: 56).accessibilityIdentifier("practice-flagged"); RowLine(inset: Space.l)
                    Toggle(isOn: $setup.onlyPapers) { Text("Asked in an exam before").type(.body).foregroundStyle(Color.ink) }.padding(.horizontal, Space.l).frame(minHeight: 56)
                }
                .rows()
                if setup.onlyPapers, !years.isEmpty {
                    Text("Year of the exam").type(.detail).foregroundStyle(Color.muted)
                    FlowRow(spacing: Space.s) {
                        Choice(text: Text("Every year"), isOn: setup.year == nil) { setup.year = nil }
                        ForEach(years, id: \.self) { y in Choice(text: Text(verbatim: y.year.formatted(.number.grouping(.never).locale(model.language.locale))), isOn: setup.year == y.year) { setup.year = y.year }.accessibilityIdentifier("practice-year-\(y.year)") }
                    }
                }
                Text("How hard").type(.detail).foregroundStyle(Color.muted)
                FlowRow(spacing: Space.s) { ForEach(1...5, id: \.self) { n in Choice(text: Text(n, format: .number), isOn: setup.difficulty.contains(n)) { toggle(n, in: \.difficulty) }.accessibilityLabel(Text("Difficulty \(n) of 5")) } }
                if !tags.isEmpty { Text("Tags").type(.detail).foregroundStyle(Color.muted); FlowRow(spacing: Space.s) { ForEach(tags, id: \.self) { t in Choice(text: Text(verbatim: t), isOn: setup.tags.contains(t)) { toggle(t, in: \.tags) } } } }
            }
        }
        .foot {
            VStack(spacing: Space.s) {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).padding(Space.m).background(Color.card, in: .rect(cornerRadius: Space.m)) }
                else if let count { found(count).type(.detail, digits: true).foregroundStyle(Color.ink).padding(.horizontal, Space.m).padding(.vertical, Space.xs).background(Color.card, in: .capsule).accessibilityIdentifier("practice-found") }
                NavigationLink { PracticeSessionPage(.new(setup)) } label: { Text("Start") }.buttonStyle(MainButton()).disabled(count == 0).accessibilityIdentifier("practice-start")
            }
        }
        .task(id: "\(LearningModel.key(model)) \(setup.course ?? "")") { practice.follow(model); if practice.courses.value == nil { await practice.loadCourses() }; await practice.loadTopics(of: setup.course) }
        .task(id: LearningModel.key(model)) { practice.follow(model); tags = (try? await practice.ask { try await $0.ownTags(token: $1) }) ?? [] }
        .task(id: "\(setup.onlyPapers) \(setup.course ?? "")") {
            guard setup.onlyPapers else { setup.year = nil; return }
            years = (try? await practice.ask { [course = setup.course] in try await $0.paperYears(course: course, token: $1) }) ?? []
            if let y = setup.year, !years.contains(where: { $0.year == y }) { setup.year = nil }
        }
        .task(id: setup) { await look() }
    }
    private func found(_ n: Int) -> Text { n == 0 ? Text("No question fits this. Choose more, or all questions.") : n < setup.count ? Text("Questions that fit: \(n). You get all of them.") : Text("Questions that fit: \(n)") }
    private func name(_ f: PracticeSetup.Focus) -> LocalizedStringResource { switch f { case .all: "All"; case .unanswered: "Not answered yet"; case .missed: "Missed before" } }
    private func toggle<T: Equatable>(_ x: T, in list: WritableKeyPath<PracticeSetup, [T]>) { if let i = setup[keyPath: list].firstIndex(of: x) { setup[keyPath: list].remove(at: i) } else { setup[keyPath: list].append(x) } }
    private func part(_ name: LocalizedStringResource, @ViewBuilder _ content: () -> some View) -> some View { VStack(alignment: .leading, spacing: Space.s) { Text(name).type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader); content() }.padding(.top, Space.xs) }
    private func look() async {
        do { try await Task.sleep(for: .milliseconds(250)) } catch { return } // not at every touch
        PracticeModel.shared.follow(model); let s = setup
        do { count = try await PracticeModel.shared.ask { try await $0.practiceCount(s, token: $1) }; trouble = nil } catch { if !Task.isCancelled { count = nil; trouble = SignInTrouble(error, google: false) } }
    }
}

/// The student's own subjects behind one row.
struct PracticeCoursePick: View {
    @Binding var course: String?
    /// What no subject means here; nil: one must be chosen.
    var none: LocalizedStringResource?
    var body: some View {
        let all = PracticeModel.shared.inUse
        Menu {
            Picker(selection: $course) {
                if let none { Text(none).tag(String?.none) }
                ForEach(all) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
            } label: { Text("Subject") }
        } label: {
            HStack(spacing: Space.m) {
                (all.first { $0.id == course }.map { Text(verbatim: $0.name) } ?? none.map { Text($0) } ?? Text("Choose a subject")).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0)
                Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted)
            }
            .padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .accessibilityIdentifier("practice-course")
    }
}

// MARK: Mistakes

struct MistakesPage: View {
    @State private var days = 30
    @State private var missed = Loaded<[PracticeTrouble]>()
    @State private var forgotten = Loaded<[PracticeTrouble]>()
    @State private var eases: OwnQuestion?
    @State private var place: PracticePlace?
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: "My mistakes", line: Text("Questions you got wrong at least twice. Try them until they stay.")) {
            Picker(selection: $days) { ForEach([7, 30, 90], id: \.self) { n in Text("\(n) days").tag(n) } } label: { Text("How far back") }.pickerStyle(.segmented)
            list(missed, nothing: "Nothing went wrong twice in this time. A question stands here once you have missed it two times.", count: { Text("Times missed: \($0)") }, all: "Try all again", id: "mistake")
            if forgotten.value?.isEmpty == false || forgotten.trouble != nil {
                SectionTitle(title: "What you keep forgetting")
                Text("Forgotten three times or more. Often it helps to say the question in other words, or to make two of it. Hold a question for that.").type(.detail).foregroundStyle(Color.muted)
                list(forgotten, nothing: "Nothing here", count: { Text("Times forgotten: \($0)") }, all: "Practise all of these", id: "forgotten")
            }
        }
        .foot { PracticeUndo() }
        .sheet(item: $eases) { ReworkSheet(question: $0) }
        .navigationDestination(item: $place) { PracticePlaceView(place: $0) }
        .refreshable { await load() }
        .task(id: "\(LearningModel.key(model)) \(days) \(PracticeModel.shared.changes)") { await load() }
    }
    @ViewBuilder private func list(_ l: Loaded<[PracticeTrouble]>, nothing: LocalizedStringResource, count: @escaping (Int) -> Text, all: LocalizedStringResource, id: String) -> some View {
        if let t = l.trouble { TroubleCard(trouble: t) { Task { await load() } } }
        if let rows = l.value {
            if rows.isEmpty { EmptyCard(symbol: "checkmark.seal", words: nothing) } else {
                VStack(spacing: 0) {
                    ForEach(rows) { r in
                        Button { place = .start(PracticeSetup(count: 1, questions: [r.id])) } label: { PracticeQuestionRow(question: r.question, line: count(r.count)) }.buttonStyle(.plain).accessibilityHint(Text("Try it again")).accessibilityIdentifier("\(id)-\(r.id)")
                            .contextMenu { Button("Open the question", systemImage: "doc.text") { place = .question(r.id) }; if id == "forgotten" { Button("Make it easier to keep", systemImage: "sparkles") { eases = r.question } } }
                        if r.id != rows.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
                let some = Array(rows.map(\.id).prefix(PracticeSetup.most))
                Button { place = .start(PracticeSetup(count: some.count, questions: some)) } label: { Text(all) }.buttonStyle(MainButton(fill: id == "mistake" ? .brand : .card, text: id == "mistake" ? .onBrand : .ink)).accessibilityIdentifier("\(id)-all")
            }
        } else if l.trouble == nil { WaitingRows() }
    }
    private func load() async {
        let practice = PracticeModel.shared, d = days; practice.follow(model)
        do { missed.take(try await practice.ask { try await $0.mistakes(days: d, token: $1) }) } catch { missed.fail(error) }
        do { forgotten.take(try await practice.ask { try await $0.forgotten(token: $1) }) } catch { forgotten.fail(error) }
    }
}

// MARK: First questions

/// For somebody who has none: checked questions to copy, or one of their own.
struct FirstQuestionsPage: View {
    @State private var course: String?
    @State private var packs = Loaded<[StarterPack]>()
    @State private var adding: String?
    @State private var trouble: SignInTrouble?
    @State private var writes = false
    @Environment(AppModel.self) private var model
    private let showsOthers: Bool
    init(course: String?, showsOthers: Bool = false) { _course = State(initialValue: course); self.showsOthers = showsOthers }
    var body: some View {
        let practice = PracticeModel.shared
        SmallPage(title: "My first questions", line: Text("Write your own, or begin with checked ones.")) {
            if practice.isMadeUp, !model.isDemo { SampleNote() }
            if let t = practice.courses.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if practice.courses.value == nil { if practice.courses.trouble == nil { WaitingRows() } }
            else if practice.inUse.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Every question belongs to a subject. Add one first, then come back here.").type(.body).foregroundStyle(Color.ink)
                    NavigationLink { SubjectsPage() } label: { Text("Add a subject") }.buttonStyle(MainButton()).accessibilityIdentifier("first-subject")
                }
                .card()
            } else {
                Text("For which subject?").type(.headline).foregroundStyle(Color.ink)
                PracticeCoursePick(course: $course)
                Button { writes = true } label: { Label("Write a question", systemImage: "square.and.pencil") }.buttonStyle(MainButton()).disabled(course == nil).accessibilityIdentifier("first-write")
                FileQuestionsPart(course: course)
                if let t = packs.trouble { TroubleCard(trouble: t) { Task { await load() } } }
                if let all = packs.value, !all.isEmpty {
                    let front = all.filter(\.isFront), others = all.filter { !$0.isFront }
                    if !front.isEmpty {
                    SectionTitle(title: "Ready-made questions")
                    Text("Checked by the Spectrelo team, from openly licensed books. Adding copies them into your own questions.").type(.detail).foregroundStyle(Color.muted)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    ForEach(front) { p in pack(p) }
                    }
                    if !others.isEmpty { OtherLevels(levels: others.map(\.levels), names: others.map(\.title), isOpen: showsOthers) { ForEach(others) { p in pack(p) } } }
                }
                if practice.questions > 0 { NavigationLink { OwnQuestionsPage(course: course) } label: { Text("See my questions") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("first-bank") }
            }
        }
        .sheet(isPresented: $writes) { OwnQuestionEditor(given: OwnQuestionDraft(course: course)) { _ in } }
        .task(id: "\(LearningModel.key(model)) \(practice.changes)") { await load() }
    }
    private func pack(_ p: StarterPack) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(verbatim: p.title).type(.headline).foregroundStyle(Color.ink)
            Text(verbatim: [p.course, p.about].compactMap { $0 }.joined(separator: " · ")).type(.body).foregroundStyle(Color.ink)
            Text("Questions: \(p.questions)").type(.detail, digits: true).foregroundStyle(Color.muted)
            if !p.isFront { LevelMark(levels: p.levels) }
            if let s = p.source { Text(verbatim: [s, p.licence].compactMap { $0 }.joined(separator: ", ")).type(.caption).foregroundStyle(Color.muted) }
            if p.isAdded { Label("Added", systemImage: "checkmark.circle.fill").type(.headline).foregroundStyle(Color.right).frame(minHeight: Size.tap).accessibilityIdentifier("pack-added-\(p.id)") }
            else { Button { add(p) } label: { if adding == p.id { ProgressView() } else { Text("Add to my questions") } }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(adding != nil || course == nil).accessibilityIdentifier("pack-\(p.id)") }
        }
        .card()
    }
    private func add(_ p: StarterPack) {
        guard let course else { return }; adding = p.id; trouble = nil
        Task { do { try await PracticeModel.shared.ask { try await $0.addStarterPack(p.id, to: course, token: $1) }; PracticeModel.shared.changed() } catch { trouble = SignInTrouble(error, google: false) }; adding = nil }
    }
    private func load() async {
        let practice = PracticeModel.shared; practice.follow(model); await practice.loadCourses()
        if course == nil { course = practice.inUse.first { $0.questions == 0 }?.id ?? practice.inUse.first?.id }
        do { packs.take(try await practice.ask { try await $0.starterPacks(token: $1) }) } catch { packs.fail(error) }
    }
}
