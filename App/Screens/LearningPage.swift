import SpectreloCore
import SwiftUI

/// The pages of courses, batches and their exams. My learning is reached from Today and from Search, the courses from the Books
/// tab: every one of these stacks opens them in place, so that Back is one step and never another tab.
struct CoursePlaces: ViewModifier {
    @Binding var path: NavigationPath
    let tab: AppTab
    @Environment(AppModel.self) private var model
    func body(content: Content) -> some View {
        content
            .navigationDestination(for: Course.self) { CourseView(given: $0) }
            .navigationDestination(for: BatchPlace.self) { BatchPlaceView(place: $0) }
            .navigationDestination(for: PlanPlace.self) { PlanPlaceView(place: $0) }
            .navigationDestination(for: BankPage.self) { BankPageView(page: $0).task { if model.exams.bank == nil { await model.exams.load() } } }
            .navigationDestination(for: CourseExamPlace.self) { CourseExamDoor(place: $0) }
            .navigationDestination(for: LessonPlace.self) { LessonView(place: $0) { next in path.removeLast(); path.append(next) }.id($0) }
            .onChange(of: model.courses.pushes) { _, c in if let c, model.tab == tab { model.courses.pushes = nil; path.append(c) } }
    }
}

/// Always on Today, whatever is hidden there: the student's batches, and the way to everything they learn from.
struct LearningDoor: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let batches = (model.courses.batches?.mine ?? []).filter { $0.state != .over }.prefix(3)
        let go = model.courses.learning.value?.goOn
        VStack(spacing: 0) {
            if let c = go, let n = c.next {
                NavigationLink(value: LessonPlace(course: c.id, lesson: n.id)) { LinkRow(symbol: "play.fill", subject: .chemistry, title: TypeStyle.own(n.title)) { if n.resumeAt > 0 { Text("Go on with \(Text(verbatim: c.name.alone))") } else { Text("Next in \(Text(verbatim: c.name.alone))") } } }.accessibilityIdentifier("today-lesson")
                RowLine(inset: 72)
            }
            ForEach(batches) { b in
                NavigationLink(value: BatchPlace.home(b.id)) { BatchLink(batch: b) }.accessibilityIdentifier("today-batch-\(b.id)")
                RowLine(inset: 72)
            }
            NavigationLink(value: SidePage.learning) { LinkRow(symbol: "graduationcap.fill", subject: .maths, title: "My learning") { Text("Your courses and books, and where you stopped") } }.accessibilityIdentifier("my-learning")
        }
        .buttonStyle(.plain).rows()
    }
}

/// The website's "My learning": where the student stopped, what comes next, and all that is theirs.
struct LearningPage: View {
    let space: Namespace.ID
    @Environment(AppModel.self) private var model
    var body: some View {
        let l = model.courses.learning
        SmallPage(title: "My learning", line: Text("Your courses, books and batches, and where you stopped.")) {
            if let t = l.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let v = l.value { if v.isEmpty { nothing } else { all(v) } } else if l.trouble == nil { WaitingRows() }
        }
        .refreshable { await load() }
        .task { await load() } // also on the way back from a lesson: it went further
        .accessibilityIdentifier("learning-page")
    }
    private func load() async {
        await model.courses.loadLearning()
        if model.courses.all == nil { await model.courses.load() }
        if model.hasOwnBooks, !model.shelf.isLoaded { await model.loadShelf() }
    }

    private var nothing: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("You have no courses yet").type(.heading).foregroundStyle(Color.ink)
            Text("See what you can enroll in: courses with lessons and exams, books, and batches.").type(.body).foregroundStyle(Color.muted)
            Button { model.tab = .shop } label: { Text("See what you can enroll in") }.buttonStyle(MainButton()).accessibilityIdentifier("to-shop")
            AllCoursesLink()
        }
        .card()
    }

    @ViewBuilder private func all(_ l: Learning) -> some View {
        if let c = l.goOn, let n = c.next { goOn(c, n) }
        if l.live != nil || !l.exams.isEmpty { coming(l) }
        BatchRows(list: l.batches, isFirst: false)
        if !l.courses.isEmpty { SectionTitle(title: "My courses"); courses(l.courses) }
        AllCoursesLink()
        if !l.books.isEmpty { SectionTitle(title: "My books"); books(l.books) }
    }

    private func goOn(_ c: Learning.Course, _ n: Learning.Next) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Continue where you stopped").type(.caption).foregroundStyle(Color.brand)
                Text(verbatim: c.name).type(.heading).foregroundStyle(Color.ink)
                Text(verbatim: n.title).type(.body).foregroundStyle(Color.muted)
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                ProgressLine(part: c.part)
                Text("\(c.done) of \(c.lessons) lessons done").type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            NavigationLink(value: LessonPlace(course: c.id, lesson: n.id)) { Label { n.resumeAt > 0 ? Text("Resume") : Text("Start the lesson") } icon: { Image(systemName: "play.fill") } }
                .buttonStyle(MainButton()).accessibilityIdentifier("resume")
        }
        .card()
    }

    private func coming(_ l: Learning) -> some View {
        VStack(spacing: 0) {
            if let v = l.live {
                let row = LinkRow(symbol: "video.fill", subject: .chemistry, title: TypeStyle.own(v.title)) { if let s = v.starts { Text("Next live class: \(when(s))") } else { Text("Next live class") } }
                // Its door stands on the course's page, and opens there shortly before the class.
                if let c = model.courses.course(v.course) { NavigationLink(value: c) { row }.accessibilityIdentifier("next-live") } else { row }
                if !l.exams.isEmpty { RowLine(inset: 72) }
            }
            ForEach(l.exams) { e in
                NavigationLink(value: CourseExamPlace(course: e.course, exam: e.id)) {
                    LinkRow(symbol: "checklist", subject: .physics, title: TypeStyle.own(e.title)) { if e.isOpen { Text("Open now").foregroundStyle(Color.right) } else if let o = e.opens { Text("Exam: \(when(o))") } else { Text(verbatim: e.courseName) } }
                }
                .accessibilityIdentifier("next-exam-\(e.id)")
                if e.id != l.exams.last?.id { RowLine(inset: 72) }
            }
        }
        .buttonStyle(.plain).rows()
    }
    /// "in 2 days", "in 3 hours", "now", as on the website.
    private func when(_ d: Date) -> Text { d <= .now ? Text("now") : Text(d, format: .relative(presentation: .named)) }

    private func courses(_ all: [Learning.Course]) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { c in
                let known = model.courses.course(c.id)
                let row = ExamRow(subject: known?.colour ?? Subject(written: c.name), percent: c.lessons > 0 ? Int((100 * c.part).rounded()) : nil, title: Text(verbatim: c.name)) {
                    if c.isDone { Text("Course completed").foregroundStyle(Color.right) } else if c.lessons > 0 { Text("\(c.done) of \(c.lessons) lessons done") } else { Text("No lessons yet") }
                    if let t = c.tutor { Text(verbatim: t) }
                }
                if let known { NavigationLink(value: known) { row }.accessibilityIdentifier("my-course-\(c.id)") } else { row }
                if c.id != all.last?.id { RowLine(inset: 72) }
            }
        }
        .buttonStyle(.plain).rows()
    }

    private func books(_ all: [Learning.Read]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Space.m, alignment: .top)], spacing: Space.l) {
            ForEach(all) { r in
                let known = model.books.first { $0.id == r.id }
                if let known { NavigationLink(value: known) { book(r, known) }.buttonStyle(PressStyle()).accessibilityIdentifier("my-book-\(r.id)") }
                // Not on the shelf yet: it is still being read from the server.
                else { Button { model.courses.isChosen = false; model.tab = .books } label: { book(r, nil) }.buttonStyle(PressStyle()) }
            }
        }
    }
    private func book(_ r: Learning.Read, _ known: Book?) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            GeometryReader { box in
                if let known { BookCover(book: known, width: box.size.width).matchedTransitionSource(id: known.id, in: space) } else { let s = Subject(written: r.title); Cover(title: TypeStyle.own(r.title), subject: s, motif: s.motif, width: box.size.width) }
            }
            .aspectRatio(1 / 1.42, contentMode: .fit)
            if let p = r.percent { ProgressLine(part: Double(p) / 100); Text("\(Text(percent: p)) read").type(.caption, digits: true).foregroundStyle(Color.muted) } else { Text("Not started").type(.caption).foregroundStyle(Color.muted) }
        }
        .accessibilityElement(children: .combine)
    }
}
