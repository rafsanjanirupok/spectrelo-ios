import SpectreloCore
import SwiftUI

extension Course { var colour: Subject { Subject(written: subject ?? title) } }

/// "Courses and batches", the second half of the Books tab: the student's own, or every one there is.
struct CoursesList: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Space.s) {
            Chip(name: "courses.mine", isOn: !model.courses.showsAll) { model.courses.showsAll = false }.accessibilityIdentifier("courses-mine")
            Chip(name: "All", isOn: model.courses.showsAll) { model.courses.showsAll = true }.accessibilityIdentifier("courses-all")
        }
        if model.courses.showsAll { AllCoursesList() } else { mine }
    }
    @ViewBuilder private var mine: some View {
        let c = model.courses
        if let t = c.trouble { TroubleCard(trouble: t) { Task { await c.load() } } }
        if let b = c.batches { BatchRows(list: b) } else if c.trouble == nil, let t = c.learning.trouble { TroubleCard(trouble: t) { Task { await c.loadLearning() } } }
        if let all = c.all {
            // Batches that could not be read are not "none".
            if all.isEmpty, c.batches?.isEmpty == true {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("You are not in a course or batch yet. All of them are under All.").type(.body).foregroundStyle(Color.ink)
                    Button { withAnimation(Motion.quick) { c.showsAll = true } } label: { Text("See all courses and batches") }.buttonStyle(MainButton()).accessibilityIdentifier("browse-courses")
                }
                .card()
            }
            if let (course, lesson) = goOn(all) { GoOnCard(course: course, lesson: lesson) }
            let open = all.filter(\.isOpen), closed = all.filter { !$0.isOpen }
            if !open.isEmpty { SectionTitle(title: "My courses", trailing: Text("\(open.count) courses")); rows(open) }
            if !closed.isEmpty { SectionTitle(title: "Not open to you now"); rows(closed) }
            if !all.isEmpty || c.batches?.isEmpty == false {
                Button { withAnimation(Motion.quick) { c.showsAll = true } } label: { LinkRow(symbol: "square.stack.3d.up.fill", subject: .chemistry, title: "Find more courses and batches") { Text("Every one you can take, with search") } }.buttonStyle(.plain).rows().accessibilityIdentifier("all-courses")
            }
        } else if c.trouble == nil { WaitingRows() }
    }
    /// The first lesson that was begun and not finished, in the courses whose lessons are known.
    private func goOn(_ all: [Course]) -> (Course, Lesson)? {
        for c in all where !c.runs { if let l = model.courses.next(in: c.id), l.resumeAt > 0 { return (c, l) } }
        return nil
    }
    private func rows(_ list: [Course]) -> some View {
        VStack(spacing: 0) {
            ForEach(list) { c in
                NavigationLink(value: c) { CourseRow(course: c) }.accessibilityIdentifier("course-\(c.id)")
                if c.id != list.last?.id { RowLine(inset: 72) }
            }
        }
        .buttonStyle(.plain).rows()
    }
}

/// The same rows on Today, where a tap goes over to the course's own place.
struct CourseRows: View {
    let courses: [Course], open: (Course) -> Void
    var body: some View {
        VStack(spacing: 0) {
            ForEach(courses) { c in
                Button { open(c) } label: { CourseRow(course: c) }.accessibilityIdentifier("today-course-\(c.id)")
                if c.id != courses.last?.id { RowLine(inset: 72) }
            }
        }
        .buttonStyle(.plain).rows()
    }
}

private struct CourseRow: View {
    let course: Course
    var body: some View {
        let n = course.lessons.flatMap { $0.total > 0 ? $0 : nil }
        ExamRow(subject: course.colour, percent: course.runs ? nil : n.map { 100 * $0.done / $0.total }, title: Text(verbatim: course.title)) {
            switch course.lock {
            case .comesWith(let b): Text("Comes with \(Text(verbatim: b))")
            case .ended: Text("Your access has ended")
            case .waiting: Text("Waiting for access")
            case nil: if let n, !course.runs { Text("\(n.done) of \(n.total) lessons done") } else { Text("\(course.lessons?.total ?? 0) lessons") }
            }
        }
    }
}

/// One step back into the lesson that was begun.
struct GoOnCard: View {
    let course: Course, lesson: Lesson
    var body: some View {
        NavigationLink(value: LessonPlace(course: course.id, lesson: lesson.id)) {
            VStack(alignment: .leading, spacing: 0) {
                LessonPicture(lesson: lesson, subject: course.colour, width: nil)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: course.title).type(.caption).foregroundStyle(course.colour.text)
                    Text(verbatim: lesson.title).type(.heading).foregroundStyle(Color.ink)
                    Text("Go on at \(Text(clock: Int(lesson.resumeAt)))").type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading).padding(.top, Space.m)
            }
            .card(Space.m)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(.isButton).accessibilityIdentifier("go-on")
    }
}

struct CourseView: View {
    let given: Course
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var trouble: SignInTrouble?
    @State private var text = ""
    /// Sections opened or closed by hand; the others follow the rule below.
    @State private var turned: [String: Bool] = [:]
    @State private var leaves = false
    @State private var reports = false
    @State private var say = Say()
    private var course: Course { model.courses.course(given.id) ?? given }
    /// While a lesson is looked for, only what was found stands under the field: nothing covers it.
    private var isFinding: Bool { !text.trimmingCharacters(in: .whitespaces).isEmpty }

    var body: some View {
        let lessons = model.courses.lessons[course.id]
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: course.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                    if let t = course.tutor { Text("With \(Text(verbatim: t))").type(.detail).foregroundStyle(Color.muted) }
                    if let a = course.about { Text(verbatim: a).type(.body).foregroundStyle(Color.ink).padding(.top, Space.s) }
                    if let u = course.until { Text("Open to you until \(Text(u, format: .dateTime.day().month(.wide).year()))").type(.detail).foregroundStyle(Color.muted).padding(.top, Space.xs) }
                }
                if let lock = course.lock { closed(lock) } else {
                    if !isFinding {
                        if !course.runs, course.lessons?.total != 0 { progress(lessons) }
                        CourseDoors(course: course)
                        if course.teaches { NavigationLink { ClassesDoor { TaughtCoursePage(desk: model.classes.desk(ClassRoom(course))) } } label: { LinkRow(symbol: "person.crop.rectangle.stack.fill", subject: .biology, title: "Run this course") { Text("Students, access, price and resources") }.rows() }.buttonStyle(PressStyle()).accessibilityIdentifier("run-course") }
                    }
                    if let lessons { list(lessons) } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else {
                        SectionTitle(title: "Lessons"); WaitingRows(count: min(6, max(2, course.lessons?.total ?? 4)), hasPicture: true)
                    }
                }
            }
            .page().animation(Motion.settle, value: isFinding)
        }
        .scrollDismissesKeyboard(.interactively).refreshable { await model.courses.load(); await load() }
        .softEdges().background(Color.paper).navigationTitle(Text(verbatim: course.title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button("Report this course", systemImage: "exclamationmark.bubble") { reports = true }
                    if !course.runs { Button(course.batch == nil ? "Leave course" : "Leave the classes", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { leaves = true } }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("course-more")
            }
        }
        .confirmationDialog(Text(course.batch == nil ? "Leave this course?" : "Leave the classes of this batch?"), isPresented: $leaves, titleVisibility: .visible) {
            Button(course.batch == nil ? "Leave course" : "Leave the classes", role: .destructive) { leave() }
        } message: {
            if course.batch != nil { Text("The batch stays yours, but its classes, notices and questions close for you. You cannot open them again yourself: write to us to be let back in.") }
            else if course.isPaid { Text("If you leave and join again later, you wait until the tutor gives you access again.") } else { Text("You can join again later with the course code.") }
        }
        .confirmationDialog(Text("What is wrong with it?"), isPresented: $reports, titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { r in Button { Task { do { model.classes.ready(for: model); try await model.classes.desk(ClassRoom(course)).report(.room, r); say("Thank you. We look at it.") } catch { say(error) } } } label: { Text(r.words) } }
        }
        .foot {
            if !isFinding, let l = lessons, !l.isEmpty, !course.runs, let next = model.courses.next(in: course.id) {
                NavigationLink(value: LessonPlace(course: course.id, lesson: next.id)) { Label { l.contains { $0.isDone || $0.resumeAt > 0 } ? Text("Go on with the course") : Text("Start the course") } icon: { Image(systemName: "play.fill") } }.buttonStyle(MainButton()).accessibilityIdentifier("start-course")
            }
        }
        .modifier(Paced(page: "Course"))
        .toolbarVisibility(.hidden, for: .tabBar).says(say)
        .task { await load() }
    }
    private func load() async {
        do { try await model.courses.loadLessons(of: course); trouble = nil } catch { trouble = SignInTrouble(error, google: false) }
        if course.isOpen { try? await model.courses.loadExams(of: course.id) }
    }
    private func leave() { Task { do { try await model.courses.leave(course.id); dismiss() } catch { say(error) } } }

    // MARK: Lessons

    /// A long course opens at the part the student is in; what was typed is looked for in all of it.
    @ViewBuilder private func list(_ lessons: [Lesson]) -> some View {
        if lessons.isEmpty { SectionTitle(title: "Lessons"); Text("The first lesson is not here yet.").type(.body).foregroundStyle(Color.muted).card() }
        let typed = text.trimmingCharacters(in: .whitespaces), groups = lessonsBySection(typed.isEmpty ? lessons : lessons.filter { $0.title.localizedStandardContains(typed) }, course.sections)
        let places = Dictionary(lessons.enumerated().map { ($1.id, $0 + 1) }) { a, _ in a }, isLong = lessons.count > 20 && groups.count > 1, now = model.courses.next(in: course.id)
        if lessons.count > 8 { FindField(text: $text, name: "Find a lesson") }
        if groups.isEmpty, !lessons.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No lessons match.") }
        ForEach(groups, id: \.section) { g in
            let key = g.section?.id ?? "", holds = g.lessons.contains { $0.id == now?.id } || now == nil && g.section == groups.first?.section
            let isOpen = !typed.isEmpty || (turned[key] ?? (!isLong || holds))
            if isLong, typed.isEmpty { SectionDoor(title: g.section.map { TypeStyle.own($0.title) } ?? "Lessons", lessons: g.lessons, isOpen: isOpen) { withAnimation(Motion.settle) { turned[key] = !isOpen } }.accessibilityIdentifier("section-\(key)") }
            else { SectionTitle(title: g.section.map { TypeStyle.own($0.title) } ?? "Lessons", trailing: Text("\(g.lessons.count) lessons")) }
            if isOpen {
                VStack(spacing: 0) {
                    ForEach(g.lessons) { l in
                        HStack(spacing: 0) {
                            NavigationLink(value: LessonPlace(course: course.id, lesson: l.id)) { LessonRow(lesson: l, subject: course.colour, number: places[l.id]) }.accessibilityIdentifier("lesson-\(l.id)")
                            if !course.runs { DoneTick(lesson: l) { try await model.courses.setDone(!l.isDone, l.id, in: course.id) } failed: { say($0) } }
                        }
                        if l.id != g.lessons.last?.id { RowLine(inset: 128) }
                    }
                }
                .buttonStyle(.plain).rows()
            }
        }
    }

    /// How far the student is, and the lesson that comes next: the whole card opens it. It stands before the lessons are here.
    @ViewBuilder private func progress(_ l: [Lesson]?) -> some View {
        let done = l?.count(where: \.isDone) ?? course.lessons?.done ?? 0, total = l?.count ?? course.lessons?.total ?? 0, next = model.courses.next(in: course.id)
        let card = HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.s) {
                (total > 0 && done == total ? Text("Course completed") : Text("\(done) of \(total) lessons done")).type(.headline, digits: true).foregroundStyle(Color.ink)
                ProgressLine(part: total == 0 ? 0 : Double(done) / Double(total))
                Group { if let next { Text("Up next: \(Text(verbatim: next.title))") } else if l == nil { Text(verbatim: " ") } else { Text("Open any lesson to see it again.") } }.type(.detail).foregroundStyle(Color.muted).lineLimit(2).multilineTextAlignment(.leading)
            }
            if next != nil { Image(systemName: "play.circle.fill").font(.largeTitle).foregroundStyle(Color.brand).accessibilityHidden(true) }
        }
        .card().animation(Motion.settle, value: done)
        if total > 0 { if let next { NavigationLink(value: LessonPlace(course: course.id, lesson: next.id)) { card }.buttonStyle(PressStyle()).accessibilityIdentifier("up-next") } else { card } }
    }
    private func closed(_ lock: Course.Lock) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Label("The lessons are closed", systemImage: "lock").type(.heading).foregroundStyle(Color.ink)
            Group {
                switch lock {
                case .comesWith(let b): Text("This course comes with \(Text(verbatim: b)).")
                case .ended: Text("Your time in this course is over. What you watched is kept.")
                case .waiting: Text("Your tutor opens the lessons to you.")
                }
            }
            .type(.body).foregroundStyle(Color.ink)
            if lock != .waiting { Button { if case .comesWith(let b) = lock { model.getIt(course.id, or: b) } else { model.getIt(course.id) } } label: { Text("Get it") }.buttonStyle(MainButton()) }
        }
        .card()
    }
}

/// Everything of the course that is not a lesson: one tap each, always in the same place.
private struct CourseDoors: View {
    let course: Course
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    var body: some View {
        let exams = model.courses.exams[course.id]
        LazyVGrid(columns: size.isAccessibilitySize ? [GridItem()] : [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible())], spacing: Space.s) {
            door(.files, "folder.fill", .ict, "Resources")
            door(.exams, "checklist", .physics, "Exams", count: exams?.count { $0.status != .draft })
            door(.live, "video.fill", .chemistry, "Live classes")
            door(.notices, "bell.fill", .english, "Notices")
            if course.asksQuestions || course.keepsQuestions || course.runs { door(.questions, "bubble.left.and.bubble.right.fill", .biology, "Questions") }
            door(.chapters, "list.number", .maths, "Chapter lists")
        }
    }
    private func door(_ p: ClassPart, _ symbol: String, _ light: Subject, _ name: LocalizedStringResource, count: Int? = nil) -> some View {
        NavigationLink(value: BatchPlace.part(p, course: course.id, name: course.title)) {
            HStack(spacing: Space.s) {
                Image(systemName: symbol).font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: 30, height: 30).background(light.light, in: .rect(cornerRadius: 8)).accessibilityHidden(true)
                Text(name).type(.headline).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if let count, count > 0 { Text(count, format: .number).type(.detail, digits: true).foregroundStyle(Color.muted).transition(.opacity) }
            }
            .padding(.horizontal, Space.m).frame(maxWidth: .infinity, minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner))
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("open-\(p.rawValue)")
    }
}

/// The heading of one part of a long course. It opens and closes that part.
private struct SectionDoor: View {
    let title: LocalizedStringResource, lessons: [Lesson], isOpen: Bool, turn: () -> Void
    var body: some View {
        Button(action: turn) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(title).type(.heading).foregroundStyle(Color.ink)
                    Text("\(lessons.count(where: \.isDone)) of \(lessons.count) lessons done").type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
            }
            .padding(.top, Space.s).frame(minHeight: Size.row).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader).accessibilityValue(isOpen ? Text("Open") : Text("Closed"))
    }
}

/// The circle beside a lesson: done or not, without opening it.
private struct DoneTick: View {
    let lesson: Lesson, turn: () async throws -> Void, failed: (any Error) -> Void
    @State private var isBusy = false
    var body: some View {
        Button { isBusy = true; Task { do { try await turn() } catch { failed(error) }; isBusy = false } } label: {
            Image(systemName: lesson.isDone ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(lesson.isDone ? Color.right : Color.muted).contentTransition(.symbolEffect(.replace)).opacity(isBusy ? 0.5 : 1)
                .frame(width: Size.tap, height: Size.row).contentShape(.rect)
        }
        .disabled(isBusy).padding(.trailing, Space.xs).sensoryFeedback(.success, trigger: lesson.isDone) { _, new in new }
        .accessibilityLabel(Text("Mark as done: \(Text(verbatim: lesson.title.alone))")).accessibilityAddTraits(lesson.isDone ? .isSelected : []).accessibilityIdentifier("tick-\(lesson.id)")
    }
}

/// Rows without words while the real ones are on their way: the page keeps its shape when they come.
struct WaitingRows: View {
    var count = 3
    var hasPicture = false
    /// A quick answer comes before anything was drawn; the room for it is kept from the start.
    @State private var isSeen = false
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: Space.m) {
                    RoundedRectangle(cornerRadius: hasPicture ? Space.s : Size.tap / 2).fill(Color.track).frame(width: hasPicture ? 100 : Size.tap, height: hasPicture ? 56 : Size.tap)
                    VStack(alignment: .leading, spacing: Space.s) {
                        Capsule().fill(Color.track).frame(maxWidth: i.isMultiple(of: 2) ? 190 : 150).frame(height: 12)
                        Capsule().fill(Color.track).frame(width: 90, height: 10)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row)
                if i < count - 1 { RowLine(inset: hasPicture ? 128 : 72) }
            }
        }
        .rows().opacity(isSeen ? 1 : 0).task { try? await Task.sleep(for: .milliseconds(180)); withAnimation(.easeOut(duration: 0.2)) { isSeen = true } }
        .accessibilityElement(children: .ignore).accessibilityLabel(Text("Loading")).accessibilityIdentifier("waiting")
    }
}

struct LessonRow: View {
    let lesson: Lesson, subject: Subject
    /// Its place in the whole course.
    var number: Int?
    var body: some View {
        HStack(spacing: Space.m) {
            LessonPicture(lesson: lesson, subject: subject, width: 100)
            VStack(alignment: .leading, spacing: 0) {
                Group { if let number { Text("\(number). \(Text(verbatim: lesson.title))") } else { Text(verbatim: lesson.title) } }.type(.headline, digits: true).foregroundStyle(Color.ink).lineLimit(3)
                Group {
                    if lesson.isDone { Text("Done") } else if let p = lesson.percent, p > 0 { Text("\(Text(Double(p) / 100, format: .percent.precision(.fractionLength(0)))) watched") }
                    else if lesson.video == .none { Text("To read") } else { Text("Video") }
                    if lesson.files > 0 { Label { Text("\(lesson.files) resources") } icon: { Image(systemName: "paperclip") } }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.leading, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

// MARK: One lesson

struct LessonView: View {
    let place: LessonPlace, follow: (LessonPlace) -> Void
    @Environment(AppModel.self) private var model
    @State private var desk: LessonDesk?
    var body: some View {
        ZStack { if let desk { LessonPage(desk: desk, follow: follow) } else { Color.paper.ignoresSafeArea() } }
            .navigationTitle(Text(verbatim: "")).navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .tabBar)
            .task {
                if desk == nil {
                    let c = model.courses
                    if let s = c.small, s.place == place { desk = s } else { c.small?.stop(); c.small = nil; desk = LessonDesk(place, courses: c) }
                }
                desk?.isSeen = true
                if let c = desk?.course, model.courses.lessons[c.id] == nil { Task { try? await model.courses.loadLessons(of: c) } }
                await desk?.open()
            }
            .onDisappear { guard let desk else { return }; if case .youtube(let f) = desk.film, f.isFull { return }; desk.isSeen = false; if model.courses.small !== desk { desk.stop(); self.desk = nil } }
    }
}

private struct LessonPage: View {
    let desk: LessonDesk, follow: (LessonPlace) -> Void
    @Environment(AppModel.self) private var model
    @State private var opener = FileOpener()
    /// Questions about this lesson, over it: the video keeps its place.
    @State private var asks = false
    /// Over a YouTube lesson, while it does not play.
    @State private var cover: UIImage?
    @Namespace private var space

    var body: some View {
        GeometryReader { box in
            VStack(spacing: 0) {
                film.frame(maxWidth: .infinity).frame(height: showsFilm ? min(box.size.width * 9 / 16, box.size.height * 0.62) : nil).background(showsFilm ? Color.black : .clear)
                ScrollView { words.page() }.scrollDismissesKeyboard(.interactively)
            }
        }
        .background(Color.paper).toolbarColorScheme(showsFilm ? .dark : nil, for: .navigationBar) // the film's black goes up behind the clock
        .opens(opener, in: space)
        .onChange(of: opener.film?.id) { if opener.film != nil { desk.pause() } }.onChange(of: opener.paper?.id) { if opener.paper != nil { desk.pause() } }
        .sheet(isPresented: $asks) { if let c = desk.course { NavigationStack { ClassesDoor { QuestionsPage(desk: model.classes.desk(ClassRoom(c)), lesson: .init(id: desk.place.lesson, title: desk.lesson?.title ?? "")) }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { asks = false } } } } } }
    }
    private var hasStopped: Bool { if case .stopped = desk.state { true } else { false } }
    private var showsFilm: Bool { if case .cannot = desk.film { return false }; return hasFilm || !hasStopped && ((desk.lesson ?? desk.listed)?.video ?? .none) != .none }
    private var hasFilm: Bool { switch desk.film { case .none: false; default: true } }

    private var ownMark: FilmMark? { if desk.lesson?.watermark == true || model.isDemo && UserDefaults.standard.bool(forKey: "mark"), let u = model.saved?.user { FilmMark(user: u) } else { nil } }
    @ViewBuilder private var film: some View {
        switch desk.film {
        case .none: if let v = (desk.lesson ?? desk.listed)?.video, v != .none, !hasStopped { Color.black.aspectRatio(16 / 9, contentMode: .fit).overlay { ProgressView().tint(.white) } }
        case .playing(let p):
            LessonFilm(desk: desk, player: p, mark: ownMark).aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if desk.isOver, let n = desk.next { NextCard(lesson: n) { follow(LessonPlace(course: desk.place.course, lesson: n.id)) } } }
        case .youtube(let f):
            YouTubeStage(film: f, picture: cover, mark: ownMark) { if let n = desk.next { NextCard(lesson: n) { follow(LessonPlace(course: desk.place.course, lesson: n.id)) } } }
                .task(id: desk.lesson?.picture) { if let l = desk.lesson { cover = await model.courses.picture(l) } }
        case .theirs(let h, let u):
            TheirPlayer(host: h, url: u, title: desk.lesson?.title ?? "", start: desk.lesson?.resumeAt ?? 0) { t, d, r, over in desk.at(t, of: d, rate: r); if over { desk.over() } }.aspectRatio(16 / 9, contentMode: .fit).overlay { ownMark }
        case .cannot(let w):
            VStack(spacing: Space.m) {
                Text(w).type(.body).multilineTextAlignment(.center)
                Button { Task { await desk.again() } } label: { Text("Try again").type(.headline).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(.white.opacity(0.2), in: .capsule) }
            }
            .foregroundStyle(.white).padding(Space.l).frame(maxWidth: .infinity).aspectRatio(16 / 9, contentMode: .fit)
        }
    }

    @ViewBuilder private var words: some View {
        LazyVStack(alignment: .leading, spacing: Space.m) {
            switch desk.state {
            case .opening:
                if let l = desk.listed { head(l) }
                WaitingRows()
            case .stopped(let t): if let t { TroubleCard(trouble: t) { Task { await desk.open() } } }
            case .ready: if let l = desk.lesson { lesson(l) }
            }
        }
    }
    /// Known from the list, so it stands before the lesson itself is here.
    private func head(_ l: Lesson) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let c = desk.course { Text(verbatim: c.title).type(.caption).foregroundStyle(c.colour.text) }
            Text(verbatim: l.title).type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("lesson-title")
        }
    }
    @ViewBuilder private func lesson(_ l: Lesson) -> some View {
        head(l)
        if let t = desk.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
        HStack(spacing: Space.s) {
            if desk.course?.runs != true {
                Button { desk.setDone(!l.isDone) } label: { Label(l.isDone ? "Done" : "Mark as done", systemImage: l.isDone ? "checkmark.circle.fill" : "circle").type(.headline).foregroundStyle(l.isDone ? Color.right : .ink).contentTransition(.symbolEffect(.replace)).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule) }
                    .disabled(desk.isMarking).accessibilityAddTraits(l.isDone ? .isSelected : []).accessibilityIdentifier("done").sensoryFeedback(.success, trigger: l.isDone) { _, new in new }
            }
            if let t = desk.talk { Heart(on: t.isLiked, count: t.likes, what: t.isLiked ? Text("Take back your like") : Text("Like this lesson")) { desk.like(!t.isLiked) }.background(Color.card, in: .capsule).accessibilityIdentifier("like") }
        }
        .buttonStyle(PressStyle())
        if let b = l.body { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }
        if !l.resources.isEmpty { SectionTitle(title: "Resources", trailing: Text(l.resources.count, format: .number)); files(l.resources) }
        if let c = desk.course {
            VStack(spacing: Space.s) {
                if c.asksQuestions || c.keepsQuestions { way(c.asksQuestions ? "Ask about this lesson" : "Questions about this lesson", "bubble.left.and.bubble.right") { desk.pause(); asks = true }.accessibilityIdentifier("ask-lesson") }
                if c.maySave, case .own = l.video { way("Save the video", "square.and.arrow.down", isBusy: opener.busy == l.id) { opener.save(film: l, in: c.id, door: door) }.accessibilityIdentifier("save-video") }
            }
        }
        if let n = desk.next {
            SectionTitle(title: "Next lesson")
            Button { follow(LessonPlace(course: desk.place.course, lesson: n.id)) } label: { LessonRow(lesson: n, subject: desk.course?.colour ?? .physics).padding(.trailing, Space.l) }.buttonStyle(.plain).rows().accessibilityIdentifier("next-lesson")
        }
        if let t = desk.talk { TalkPart(desk: desk, talk: t) { opener.say("Thank you. We look at it.") } }
    }

    private var door: FileOpener.Door { { try await model.courses.ask { ($0, $1) } } }
    private func way(_ title: LocalizedStringResource, _ symbol: String, isBusy: Bool = false, _ go: @escaping () -> Void) -> some View {
        Button(action: go) {
            HStack(spacing: Space.m) { Label { Text(title) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0); if isBusy { ProgressView() } else { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true) } }
                .padding(.horizontal, Space.l).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner))
        }
        .buttonStyle(PressStyle()).disabled(isBusy)
    }
    private func files(_ all: [Lesson.File]) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { f in
                FileRow(file: f, opener: opener, space: space, maySave: desk.course?.maySave == true) { opener.open(f, in: desk.place.course, subject: desk.course?.colour ?? .physics, door: door) } save: { opener.save(f, in: desk.place.course, door: door) } more: { EmptyView() }
                if f.id != all.last?.id { RowLine(inset: 60) }
            }
        }
        .rows()
    }
}

/// Over the finished video: the next lesson follows after five seconds, unless it is stopped.
private struct NextCard: View {
    let lesson: Lesson, go: () -> Void
    @State private var left = 5
    @State private var isOff = false
    var body: some View {
        if !isOff {
            VStack(spacing: Space.s) {
                Text("Next lesson in \(left)").type(.detail, digits: true).contentTransition(.numericText(countsDown: true))
                Text(verbatim: lesson.title).type(.headline).multilineTextAlignment(.center).lineLimit(2)
                HStack(spacing: Space.s) {
                    Button { isOff = true } label: { Text("Cancel").type(.headline).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(.white.opacity(0.2), in: .capsule) }.accessibilityIdentifier("stay")
                    Button(action: go) { Text("Play now").type(.headline).foregroundStyle(Color.onBrand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.brand, in: .capsule) }.accessibilityIdentifier("play-next")
                }
            }
            .foregroundStyle(.white).padding(Space.l).frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.8)).buttonStyle(PressStyle()).dynamicTypeSize(...DynamicTypeSize.xLarge)
            .task {
                // Someone who listens to the screen gets no countdown: the button waits for them.
                guard !UIAccessibility.isVoiceOverRunning else { return }
                while left > 0 { try? await Task.sleep(for: .seconds(1)); if Task.isCancelled || isOff { return }; withAnimation(Motion.quick) { left -= 1 } }
                if UIApplication.shared.applicationState == .active { go() }
            }
        }
    }
}

private struct Heart: View {
    let on: Bool, count: Int, what: Text, tap: () -> Void
    var body: some View {
        Button(action: tap) {
            HStack(spacing: Space.xs) { Image(systemName: on ? "heart.fill" : "heart").contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on); Text(count, format: .number).type(.headline, digits: true).contentTransition(.numericText()) }
                .foregroundStyle(on ? Color.wrong : .ink).padding(.horizontal, Space.l).frame(minHeight: Size.button).contentShape(.capsule)
        }
        .buttonStyle(PressStyle()).accessibilityLabel(what).accessibilityValue(Text(count, format: .number)).accessibilityAddTraits(on ? .isSelected : []).sensoryFeedback(.selection, trigger: on)
    }
}

private struct TalkPart: View {
    let desk: LessonDesk, talk: Talk, thanked: () -> Void
    @State private var text = ""
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var reported: Talk.Comment?
    @State private var leaving: Talk.Comment?
    @FocusState private var writes: Bool
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        SectionTitle(title: "Comments", trailing: Text(talk.total, format: .number))
        VStack(alignment: .leading, spacing: Space.s) {
            TextField(text: $text, axis: .vertical) { Text("Write a comment") }.type(.body).lineLimit(1...6).focused($writes).padding(Space.m).background(Color.track, in: .rect(cornerRadius: Size.inner))
                .onChange(of: text) { if text.count > 1000 { text = String(text.prefix(1000)) } }.accessibilityIdentifier("comment")
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if !words.isEmpty || isBusy {
                Button { send() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Send") } }.buttonStyle(MainButton()).disabled(isBusy || words.isEmpty).accessibilityIdentifier("send-comment")
            }
        }
        .card(Space.m).animation(Motion.quick, value: words.isEmpty)
        if talk.comments.isEmpty { Text("No comments yet.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 60) }
        ForEach(talk.comments) { c in
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.xs) {
                    Text(verbatim: c.author ?? "—").type(.detail).foregroundStyle(Color.ink)
                    if let at = c.at { Text(at, format: .relative(presentation: .named)).type(.detail).foregroundStyle(Color.muted) }
                    Spacer(minLength: 0)
                    Menu {
                        if c.mayRemove { Button("Remove", systemImage: "trash", role: .destructive) { leaving = c } }
                        if !c.isMine { Button("Report", systemImage: "exclamationmark.bubble") { reported = c } }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More about this comment")).accessibilityIdentifier("more-\(c.id)")
                }
                Text(verbatim: c.body).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                Heart(on: c.isLiked, count: c.likes, what: c.isLiked ? Text("Take back your like") : Text("Like this comment")) { desk.like(!c.isLiked, comment: c.id) }.padding(.leading, -Space.l)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).background(Color.card, in: .rect(cornerRadius: Size.panel)).transition(.opacity)
        }
        .confirmationDialog(Text("What is wrong with it?"), isPresented: Binding { reported != nil } set: { if !$0 { reported = nil } }, titleVisibility: .visible, presenting: reported) { c in
            ForEach(ReportReason.allCases, id: \.self) { r in Button { report(c, r) } label: { Text(r.words) } }
        }
        .confirmationDialog(Text("Remove this comment?"), isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, titleVisibility: .visible, presenting: leaving) { c in
            Button("Remove", role: .destructive) { desk.unsay(c.id) }
        }
    }
    private func send() {
        isBusy = true; trouble = nil; let w = words
        Task { do { try await desk.say(w); text = ""; writes = false } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    private func report(_ c: Talk.Comment, _ r: ReportReason) { Task { do { try await desk.report(c.id, r, note: ""); thanked() } catch { trouble = SignInTrouble(error, google: false) } } }
}

extension ReportReason { var words: LocalizedStringResource { switch self { case .spam: "Advertising or spam"; case .abuse: "Rude or hurtful"; case .wrong: "Wrong or misleading"; case .other: "Something else" } } }
