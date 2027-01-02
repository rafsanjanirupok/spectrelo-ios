import SpectreloCore
import SwiftUI

/// The smaller pages behind the bars' buttons.
enum SidePage: Hashable { case learning, notices, results, items, classes, teaching, cart, orders }

struct TodayView: View {
    let openClock: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Namespace private var space
    @State private var path = NavigationPath()
    @State private var now = Date.now
    @State private var arranges = false
    @State private var hid = false

    var body: some View {
        let shown = model.home.shown, first = shown.first == .motivation
        let hasDay = shown.contains(.today) // it stands before the day is here, so nothing jumps when it comes
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    // The panel is the picture of today's list: it stands first, and goes when the list is hidden.
                    if hasDay { DayPanel(study: model.study, now: now, hasWords: first, isKnown: model.day.shown != nil || model.day.trouble != nil) } else if first { WordsCard(now: now) }
                    if hasDay { PictureLines() }
                    if model.day.isMadeUp, !model.isDemo, shown.contains(where: { $0 != .motivation }) { SampleNote() } // above everything it speaks of
                    if model.saved != nil || model.isDemo { ElsewherePart(); LiveNowPart(now: now); PinnedLine(now: now) }
                    LearningDoor()
                    ForEach(first ? Array(shown.dropFirst()) : shown, id: \.self) { part($0) }
                    if model.saved != nil {
                        Button { arranges = true } label: { Label("Edit home", systemImage: "slider.horizontal.3").type(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule).contentShape(.capsule) }
                            .buttonStyle(PressStyle()).padding(.top, Space.m).accessibilityIdentifier("edit-home")
                    }
                }
                .animation(Motion.settle, value: shown)
                .page()
            }
            .refreshable { now = .now; await model.refresh(); await model.day.load(); await model.classes.loadLive(); await loadGuide() }
            .tabPage("Today", line: Text(now, format: .dateTime.weekday(.wide).day().month(.wide)), hello: Greeting(at: now, in: model.zone).words(model.saved?.user.firstName), count: 2) {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { path.append(SidePage.notices) } label: { Image(systemName: "bell").overlay(alignment: .topTrailing) { if model.hasNews { Circle().fill(Color.wrong).frame(width: 9, height: 9).offset(x: 2, y: -1) } } }
                        .accessibilityLabel(model.hasNews ? Text("Notices, something new") : Text("Notices")).accessibilityIdentifier("notices")
                    Button(action: openClock) { Image(systemName: "timer") }.accessibilityLabel(Text("Focus timer")).accessibilityIdentifier("timer")
                }
            }
            .navigationDestination(for: Book.self) { BookView(book: $0).navigationTransition(.zoom(sourceID: $0.id, in: space)) }
            .navigationDestination(for: Notice.self) { NoticeView(notice: $0) }
            .navigationDestination(for: SidePage.self) { switch $0 { case .learning: LearningPage(space: space); case .notices: NoticesPage(); case .classes: ClassesPage(); case .teaching: TeachingPage(); default: ResultsPage() } }
            .modifier(CoursePlaces(path: $path, tab: .today))
            .navigationDestination(for: LearnPage.self) { $0.page }
            .navigationDestination(for: PracticePlace.self) { PracticePlaceView(place: $0) }
        }
        .onChange(of: phase) { if phase == .active { now = .now } }
        .task(id: model.saved?.user.id) { await model.day.load() }
        .task(id: model.saved?.user.id) { hid = false; await loadGuide() }
        .task(id: phase == .active ? model.saved?.user.id ?? "demo" : nil) { if phase == .active, model.saved != nil || model.isDemo { model.classes.ready(for: model); await model.classes.loadLive(); LearningModel.shared.follow(model); await LearningModel.shared.loadLines() } }
        .onChange(of: path.isEmpty) { if path.isEmpty, model.guide?.next != nil, !hidesGuide { Task { await loadGuide() } } } // back from a step: it may be done now
        .sheet(isPresented: $arranges) { HomeSheet() }
        .onChange(of: model.opensLearning, initial: true) { _, yes in if yes { model.opensLearning = false; path = NavigationPath([SidePage.learning]) } }
        .onAppear {
            model.planner.goes = { kind in
                if kind == .addCourse { return { path.append(LearnPage.subjects) } }
                guard let place = PracticePlace(kind) else { return nil }
                return { path.append(place) }
            }
            guard model.isDemo, path.isEmpty, let screen = UserDefaults.standard.string(forKey: "screen") else { return }
            if screen == "learning" { path.append(SidePage.learning) }
            else if screen.hasPrefix("class") { path.append(SidePage.classes) }
            else if screen == "teaching" || screen == "taught" { path.append(SidePage.teaching) }
            else if let page = LearnPage(rawValue: screen) { path.append(page) }
            else if let place: PlanPlace = ["planner": .planner(), "goal": .goal, "hsc": .hsc, "ready": .ready][screen] { path.append(place) }
            else if let place = PracticePlace.named[screen] { path.append(place) }
        }
    }

    /// Hidden on this phone only, for this account, as on the website.
    private var guideKey: String { "guide-hidden-" + (model.saved?.user.id ?? "") }
    private var hidesGuide: Bool { hid || !model.isDemo && UserDefaults.standard.bool(forKey: guideKey) }
    private func hideGuide() { hid = true; if !model.isDemo { UserDefaults.standard.set(true, forKey: guideKey) } }
    private func begin(_ s: StartGuide.Step) {
        switch s {
        case .subject, .chapters: path.append(LearnPage.subjects)
        case .questions: path.append(model.planner.found?.courses.contains { $0.questions > 0 } == true ? PracticePlace.home : .first(course: nil))
        case .plan: path.append(PlanPlace.new)
        case .group: path.append(SidePage.classes)
        }
    }
    private func loadGuide() async {
        guard model.saved != nil else { return }
        await model.planner.loadSteps(); await model.planner.loadCards(); if model.guide?.next != nil || model.classes.all.value == nil { await model.classes.load() }
    }

    @ViewBuilder private func part(_ s: HomeSection) -> some View {
        switch s {
        case .motivation: WordsCard(now: now)
        case .glance: FourBoxes(study: model.study, openClock: openClock, openResults: { path.append(SidePage.results) })
        case .today: VStack(alignment: .leading, spacing: Space.m) { VStack(alignment: .leading, spacing: 0) { DayList(study: model.study, day: model.day); RecallPart() }; Doors() }
        case .reading: if !model.openBooks.isEmpty { VStack(alignment: .leading, spacing: Space.m) { SectionTitle(title: HomeSection.reading.name); BookShelf(books: model.openBooks, space: space) } }
        case .courses:
            let open = (model.courses.all ?? []).filter(\.isOpen)
            if !open.isEmpty { VStack(alignment: .leading, spacing: Space.m) { SectionTitle(title: s.name); CourseRows(courses: Array(open.prefix(3))) { model.courses.isChosen = true; model.tab = .books; model.courses.opens = $0 } } }
        case .announcements:
            let n = (model.day.notices ?? []).prefix(3)
            if !n.isEmpty { VStack(alignment: .leading, spacing: Space.m) { SectionTitle(title: s.name); NoticeRows(notices: Array(n)) } }
        case .next: if !(model.guide?.isNew == true && !hidesGuide && model.home.shown.contains(.start)) { NextStepCard() } // two cards would say the same
        case .classes: VStack(alignment: .leading, spacing: Space.m) { SectionTitle(title: s.name); MyClassesPart() }
        case .start: if !hidesGuide, let g = model.guide, g.next != nil { StartCard(guide: g, go: begin) { withAnimation(Motion.settle) { hideGuide() } } }
        }
    }
}

/// The first things to do: the next one stands open for somebody new, later it is one slim row; both open the whole list.
private struct StartCard: View {
    let guide: StartGuide, go: (StartGuide.Step) -> Void, hide: () -> Void
    @State private var all = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Space.s) {
                Button { withAnimation(Motion.settle) { all.toggle() } } label: {
                    HStack(spacing: Space.m) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Get started").type(.headline).foregroundStyle(Color.ink)
                            Text("\(guide.done.count) of \(StartGuide.Step.allCases.count) done").type(.detail, digits: true).foregroundStyle(Color.muted)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down").font(.footnote.bold()).foregroundStyle(Color.muted).rotationEffect(.degrees(all ? 180 : 0)).accessibilityHidden(true)
                    }
                    .frame(minHeight: Size.row).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityValue(all ? Text("Open") : Text("Closed")).accessibilityIdentifier("guide")
                Button(action: hide) { Image(systemName: "xmark").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Hide this guide")).accessibilityIdentifier("guide-hide")
            }
            .padding(.leading, Space.l).padding(.trailing, Space.xs)
            if guide.isNew, !all, let n = guide.next {
                VStack(alignment: .leading, spacing: Space.m) {
                    words(n)
                    Button { go(n) } label: { Text("Start") }.buttonStyle(MainButton()).accessibilityIdentifier("guide-next")
                }
                .padding([.horizontal, .bottom], Space.l)
            }
            if all {
                ForEach(StartGuide.Step.allCases, id: \.self) { s in
                    let isDone = guide.done.contains(s)
                    RowLine(inset: Space.l)
                    Button { go(s) } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: isDone ? "checkmark.circle.fill" : "circle").foregroundStyle(isDone ? Color.right : Color.muted).accessibilityHidden(true)
                            words(s, isDone: isDone); Spacer(minLength: 0)
                            Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true)
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityValue(isDone ? Text("Done") : Text(verbatim: "")).accessibilityIdentifier("guide-\(s.rawValue)")
                }
            }
        }
        .rows()
    }
    private func words(_ s: StartGuide.Step, isDone: Bool = false) -> some View {
        let w: (LocalizedStringResource, LocalizedStringResource) = switch s {
        case .subject: ("Add a subject", "Something you are studying now.")
        case .chapters: ("Add your chapters", "Write down the chapters you have to learn.")
        case .questions: ("Practise questions", "Write your own, or take a ready first set.")
        case .plan: ("Plan your exam", "Study days from today to the exam.")
        case .group: ("Join a class", "Enter the code or link you were given.")
        }
        return VStack(alignment: .leading, spacing: 0) {
            Text(w.0).type(.headline).foregroundStyle(isDone ? Color.muted : .ink)
            if !isDone { Text(w.1).type(.detail).foregroundStyle(Color.muted) }
        }
        .multilineTextAlignment(.leading)
    }
}

/// From the day's list to the whole plan, and to the student's own questions.
private struct Doors: View {
    var body: some View {
        VStack(spacing: Space.s) {
            door("Study plan", "calendar", to: PlanPlace.planner()).accessibilityIdentifier("study-plan")
            door("Practice", "checklist", to: PracticePlace.home).accessibilityIdentifier("practice")
        }
    }
    private func door(_ title: LocalizedStringResource, _ symbol: String, to place: some Hashable) -> some View {
        NavigationLink(value: place) {
            HStack(spacing: Space.m) { Label { Text(title) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true) }
                .padding(.horizontal, Space.l).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner))
        }
        .buttonStyle(PressStyle())
    }
}

/// The words of the day alone, when they do not lead into the prism.
private struct WordsCard: View {
    let now: Date
    var body: some View { DailyWords(now: now).background(Color.field, in: .rect(cornerRadius: Size.panel)) }
}

/// The day as light. The words gather, fall into the prism and come out as the day's subjects, one level row for each.
/// A row shines to the edge when it is done; the next one is its own start button.
struct DayPanel: View {
    let study: StudyModel, now: Date, hasWords: Bool
    /// The day itself is here. Until then the light stands without words: a free day is said only when it is one.
    var isKnown = true
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.locale) private var locale

    private var count: Int { Day.bands(study.lit).count }
    private var isLarge: Bool { size.isAccessibilitySize }
    /// One subject still needs the prism's own height; seven need seven rows a finger can hit.
    private var tall: CGFloat { max(isLarge ? 248 : 180, CGFloat(count) * (isLarge ? 72 : 45)) }
    private var geometry: PrismGeometry { PrismGeometry(size: .zero, x: 0.24, y: 0.5, reach: (isLarge ? 74 : 54) / tall, top: 0, bottom: 1, level: 0.46, room: 0.36) }

    var body: some View {
        let hasWords = hasWords && model.motivation != .off
        VStack(spacing: 0) {
            if hasWords { DailyWords(now: now) }
            TimelineView(.animation(minimumInterval: 1, paused: study.clock?.isRunning != true)) { time in
                let bands = study.bands(at: time.date).level
                PrismView(bands: bands, geometry: geometry, hasBeam: !hasWords).overlay { rows(bands).opacity(isKnown || study.running != nil ? 1 : 0).allowsHitTesting(isKnown || study.running != nil).accessibilityHidden(!isKnown && study.running == nil) }.overlay { gem }
            }
            .frame(height: tall)
        }
        .background { if hasWords { Ray(prism: tall, x: geometry.x) } }
        .background(Color.field).clipShape(.rect(cornerRadius: Size.panel))
        .sensoryFeedback(.impact(weight: .medium), trigger: study.clock?.sessionID) { _, new in new != nil }
        .accessibilityElement(children: .contain).accessibilityIdentifier("day")
    }

    private var gem: some View {
        GeometryReader { box in
            let left = Day.minutesLeft(study.sessions), open = study.sessions.count { !$0.isDone }, side = tall * geometry.reach * 1.62
            VStack(spacing: 0) {
                if left > 0 {
                    Text(Duration.seconds(left * 60), format: .time(pattern: .hourMinute)).type(.title, digits: true).contentTransition(.numericText(countsDown: true))
                    Text("left today").type(.caption)
                } else if open > 0 {
                    Text(open, format: .number).type(.title, digits: true).contentTransition(.numericText(countsDown: true))
                    Text("left to do").type(.caption)
                } else if study.sessions.isEmpty {
                    Image(systemName: "timer").font(.title.bold())
                    if isKnown, model.day.shown != nil { Text("Free day").type(.caption) }
                } else {
                    Image(systemName: "checkmark").font(.title.bold())
                    Text("All done").type(.caption)
                }
            }
            .foregroundStyle(Color.night).lineLimit(1).minimumScaleFactor(0.5).frame(width: side, height: side)
            .position(x: box.size.width * geometry.x, y: box.size.height * geometry.y).accessibilityElement(children: .combine)
        }
        .allowsHitTesting(false)
    }

    private func rows(_ bands: [Band]) -> some View {
        GeometryReader { box in
            VStack(spacing: 0) {
                ForEach(bands) { band in
                    row(band).padding(.leading, box.size.width * 0.48).padding(.trailing, Space.l).frame(maxHeight: .infinity).modifier(SubjectMenu(band: band, study: study))
                }
            }
            .lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    @ViewBuilder private func row(_ band: Band) -> some View {
        let session = study.running ?? study.next ?? (study.sessions.isEmpty ? study.free : nil)
        if let s = session, (s.course ?? s.subject.rawValue) == band.id, band.lit < 1 {
            let runs = study.running != nil
            Button { if runs { study.finish() } else { study.start(s) } } label: {
                HStack(spacing: Space.s) {
                    VStack(alignment: .leading, spacing: 0) {
                        band.words.type(.headline)
                        Group { if runs { Text("Studying now") } else { Text("\(s.minutes) min") } }.type(.caption, digits: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: runs ? "checkmark" : "play.fill").font(.footnote.bold()).foregroundStyle(Color.night).frame(width: 36, height: 36).background(.white, in: .circle).contentTransition(.symbolEffect(.replace))
                }
                .foregroundStyle(.white).frame(maxHeight: .infinity).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityLabel(runs ? Text("I am done") : Text("Start \(s.minutes) minutes")).accessibilityValue(band.words).accessibilityIdentifier(runs ? "row-done" : "start")
        } else {
            let done = band.lit >= 1, layout = isLarge && !done ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0)) : AnyLayout(HStackLayout(spacing: Space.s))
            layout {
                band.words.type(.headline)
                if !isLarge || done { Spacer(minLength: 0) }
                if done { Image(systemName: "checkmark").font(.footnote.bold()).accessibilityLabel(Text("Done")) } else if band.minutes > 0 { Text("\(band.minutes) min").type(isLarge ? .caption : .detail, digits: true) }
            }
            .foregroundStyle(done ? Color.night : .white).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
        }
    }
}

/// Press and hold: another place in the picture, another day, or not today. A tap still starts the subject.
private struct SubjectMenu: ViewModifier {
    let band: Band, study: StudyModel
    @Environment(AppModel.self) private var model
    @AppStorage("knows-subject-menu") private var knows = false
    func body(content: Content) -> some View {
        let places = study.places
        if let i = places.firstIndex(of: band.id) {
            let isOpen = study.running?.band != band.id && study.sessions.contains { $0.band == band.id && !$0.isDone }
            if places.count > 1 || isOpen {
                content.contentShape(.rect).contextMenu {
                    if i > 0 { Button("Move up", systemImage: "arrow.up") { shift(-1) } }
                    if i < places.count - 1 { Button("Move down", systemImage: "arrow.down") { shift(1) } }
                    if isOpen, let today = model.day.shown?.day.date {
                        Menu { ForEach(1..<8) { n in let d = PlanDate.adding(n, to: today); Button { move(d) } label: { Text(plan: d, .dateTime.weekday(.wide).day().month(.abbreviated)) } } } label: { Label("Move to another day", systemImage: "calendar") }
                        Button("Remove from today", systemImage: "minus.circle") { move(nil) }
                    }
                } preview: { band.words.type(.headline).foregroundStyle(.white).padding(.horizontal, Space.xl).frame(minHeight: Size.row).background(Color.field) }
            } else { content }
        } else { content }
    }
    private func shift(_ step: Int) { knows = true; model.day.shift(band.id, by: step) }
    private func move(_ day: String?) { knows = true; Task { await model.day.move(band.id, to: day) } }
}

/// Under the picture: what was just moved and how to take it back, and once, that a subject can be held.
private struct PictureLines: View {
    @Environment(AppModel.self) private var model
    @AppStorage("knows-subject-menu") private var knows = false
    var body: some View {
        if let t = model.day.moveTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
        UndoLine()
        if !knows, model.planner.undo == nil, !model.study.sessions.isEmpty { Label("Press and hold a subject to move or remove it.", systemImage: "hand.tap").type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("subject-hint") }
    }
}

extension Band { var words: Text { name.map { Text(verbatim: $0) } ?? Text(subject.name) } }

extension [Band] {
    /// Rows of one height, in the same order.
    var level: [Band] { enumerated().map { i, b in Band(subject: b.subject, name: b.name, minutes: b.minutes, lit: b.lit, start: Double(i) / Double(count), end: Double(i + 1) / Double(count)) } }
}

/// Light that gathers from the whole width of the words down into the prism.
private struct Ray: View {
    let prism: CGFloat, x: CGFloat
    var body: some View {
        GeometryReader { box in
            let foot = box.size.height - prism / 2, mid = box.size.width * x
            Path { p in p.addLines([.zero, CGPoint(x: box.size.width, y: 0), CGPoint(x: mid + 16, y: foot), CGPoint(x: mid - 16, y: foot)]); p.closeSubpath() }
                .fill(LinearGradient(stops: [.init(color: .white.opacity(0), location: 0), .init(color: .white.opacity(0.1), location: 0.55), .init(color: .white.opacity(0.17), location: max(0.56, 1 - prism / 2 / max(foot, 1))), .init(color: .white, location: 1)], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: foot / max(box.size.height, 1))))
        }
        .environment(\.layoutDirection, .leftToRight).flipsForRightToLeftLayoutDirection(true).accessibilityHidden(true)
    }
}

/// How long until the exam, how far today, how many days in a row, how often right.
private struct FourBoxes: View {
    let study: StudyModel, openClock: () -> Void, openResults: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let goal = max(model.saved?.user.dailyGoal ?? 90, 1), day = model.day.shown, done = day?.day.goal.minutes ?? 0, part = min(Double(done) / Double(goal), 1)
        let boxes = Group {
            Box(note: day?.day.ahead.map { Text(verbatim: $0.name) } ?? Text("No exam date")) { if let a = day?.day.ahead { if a.daysLeft == 0 { Text("Today") } else { Text("\(a.daysLeft) days") } } else { Text(verbatim: "–") } }.accessibilityElement(children: .combine)
            Button(action: openClock) {
                Box(note: part < 1 ? Text("of \(goal) min") : Text("Goal reached")) {
                    ZStack {
                        Circle().stroke(Color.track, lineWidth: 5)
                        Circle().trim(from: 0, to: part).stroke(part < 1 ? Color.brand : .right, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
                        Text(done, format: .number).type(.headline, digits: true).minimumScaleFactor(0.6).padding(.horizontal, Space.s).contentTransition(.numericText())
                    }
                    .frame(width: 42, height: 42).overlay { if !still { Burst(reached: part >= 1) } }
                }
            }
            .buttonStyle(PressStyle()).accessibilityIdentifier("goal")
            Button(action: openResults) { Box(note: Text("day streak")) { HStack(spacing: Space.xs) { Image(systemName: "flame.fill").font(.headline).foregroundStyle(Subject.physics.text); Text(day?.day.streak.current ?? 0, format: .number) } } }.buttonStyle(PressStyle())
            Button(action: openResults) { Box(note: day?.accuracy == nil ? Text("accuracy, too few answers") : Text("accuracy")) { if let a = day?.accuracy { Text(a, format: .percent.precision(.fractionLength(0))) } else { Text(verbatim: "–") } } }.buttonStyle(PressStyle())
        }
        VStack(spacing: Space.s) {
            if size.isAccessibilitySize { LazyVGrid(columns: [GridItem(spacing: Space.s), GridItem()], spacing: Space.s) { boxes } } else { WideFirst(spacing: Space.s) { boxes } }
            // Where the minutes come from, until the goal is reached, as on the website.
            if part < 1, done > 0, let g = day?.day.goal, let f = g.focus, let r = g.reading {
                Text("\(Text("\(f) min Focus")) · \(Text("\(r) min reading"))").type(.caption, digits: true).foregroundStyle(Color.muted).multilineTextAlignment(.center).accessibilityIdentifier("goal-parts")
            }
        }
        .accessibilityElement(children: .contain).accessibilityIdentifier("four")
    }

    private struct Box<Content: View>: View {
        let note: Text
        @ViewBuilder let content: Content
        var body: some View {
            VStack(spacing: Space.xs) {
                content.type(.heading, digits: true).foregroundStyle(Color.ink).frame(height: Size.tap)
                note.type(.caption).foregroundStyle(Color.muted).multilineTextAlignment(.center).lineLimit(2)
            }
            .minimumScaleFactor(0.6).lineLimit(1).padding(.vertical, Space.m).padding(.horizontal, Space.xs)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Color.card, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
    }

    /// Seven rays, once, when the day's goal is reached by minutes that were really studied.
    private struct Burst: View {
        let reached: Bool
        var body: some View {
            ZStack { ForEach(Array(Subject.allCases.enumerated()), id: \.element) { i, s in Capsule().fill(s.light).frame(width: 5, height: 14).offset(y: -22).rotationEffect(.degrees(Double(i) * 360 / 7)) } }
                .phaseAnimator([0, 1, 2], trigger: reached) { view, step in view.scaleEffect(step == 0 ? 0.4 : step == 1 ? 1.3 : 1.7).opacity(reached && step == 1 ? 1 : 0) } animation: { $0 == 1 ? .easeOut(duration: 0.3) : .easeOut(duration: 0.55) }
                .allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}

/// Four in a row, all as tall as the tallest; the first is a third wider.
private struct WideFirst: Layout {
    let spacing: CGFloat
    private func widths(_ total: CGFloat, _ n: Int) -> [CGFloat] { let one = (total - spacing * CGFloat(n - 1)) / (CGFloat(n) + 0.32); return (0..<n).map { $0 == 0 ? one * 1.32 : one } }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 360
        return CGSize(width: w, height: zip(subviews, widths(w, subviews.count)).map { $0.sizeThatFits(ProposedViewSize(width: $1, height: nil)).height }.max() ?? 0)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX
        for (view, w) in zip(subviews, widths(b.width, subviews.count)) { view.place(at: CGPoint(x: x, y: b.minY), proposal: ProposedViewSize(width: w, height: b.height)); x += w + spacing }
    }
}

struct SampleNote: View {
    var body: some View {
        Label("These are samples. Your own plan comes in the next builds.", systemImage: "wand.and.stars")
            .type(.detail).foregroundStyle(Color.muted)
    }
}

// MARK: Timer

extension Session { var words: Text { title.map { Text(verbatim: $0) } ?? Text(subject.name) } }

struct ClockText: View {
    let clock: StudyClock
    var body: some View {
        if clock.isRunning {
            if clock.isOpen { Text(timerInterval: Date.now.addingTimeInterval(-clock.elapsed(at: .now))...max(clock.end(at: .now), .now), countsDown: false) }
            else { Text(timerInterval: Date.now...max(clock.end(at: .now), .now), countsDown: true) }
        } else {
            Text(Duration.seconds(clock.isOpen ? clock.elapsed(at: .now) : clock.length - clock.elapsed(at: .now)), format: .time(pattern: .minuteSecond))
        }
    }
}

struct RunningStrip: View {
    let open: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        if let clock = model.study.clock, let s = model.study.running {
            HStack(spacing: Space.m) {
                Button(action: open) {
                    HStack(spacing: Space.m) {
                        Circle().fill(s.subject.light).frame(width: 12, height: 12)
                        s.words.type(.detail).lineLimit(1)
                        Spacer(minLength: Space.xs)
                        ClockText(clock: clock).type(.headline, digits: true).fixedSize()
                    }
                    .frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("strip")
                Button { model.study.toggle() } label: {
                    Image(systemName: clock.isRunning ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)).frame(width: Size.tap, height: Size.tap).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityLabel(clock.isRunning ? Text("Pause") : Text("Go on"))
            }
            .foregroundStyle(Color.ink).padding(.leading, Space.l).padding(.trailing, Space.xs)
        }
    }
}

/// The timer on the whole screen: the light of one subject grows until the time is over. Before that, it waits for the start.
struct ClockView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var writes = false
    /// A book beside the timer: it opens when the list has closed.
    @State private var chooses = false
    @State private var chosen: Book?
    @State private var reads: Book?
    @Namespace private var shelf
    /// Chosen before the start; nil: as long as the task says, or as last time.
    @State private var length: Int?
    @State private var subject: String?
    @State private var asksLength = false
    @State private var asksAway = false
    private let geometry = PrismGeometry(size: .zero, x: 0.4, y: 0.5, reach: 0.27, top: 0.1, bottom: 0.9)

    var body: some View {
        let study = model.study, clock = study.clock
        ZStack {
            Color.field.ignoresSafeArea()
            let s = study.running ?? planned
            VStack(spacing: 0) {
                TimelineView(.animation(minimumInterval: 1, paused: clock?.isRunning != true)) { time in
                    PrismView(bands: [Band(subject: s.subject, minutes: s.minutes, lit: clock?.part(at: time.date) ?? 0, start: 0, end: 1)], geometry: geometry, hasNames: false)
                }
                .overlay {
                    GeometryReader { box in
                        Group { if let clock { ClockText(clock: clock) } else if s.minutes == 0 { Text(Duration.zero, format: .time(pattern: .minuteSecond)) } else { Text(Duration.seconds(s.minutes * 60), format: .time(pattern: .minuteSecond)) } }
                            .type(.display, digits: true).foregroundStyle(Color.night).lineLimit(1).minimumScaleFactor(0.5).frame(width: box.size.height * 0.42)
                            .position(x: box.size.width * geometry.x, y: box.size.height * geometry.y)
                    }
                }
                .frame(maxHeight: 440).ignoresSafeArea(edges: .horizontal)
                VStack(spacing: Space.xs) {
                    s.words.type(.title)
                    Group { if clock == nil { Text("Ready when you are") } else { Text(verbatim: s.course == s.title ? "" : s.course ?? "") } }.type(.body).opacity(0.85)
                }
                .multilineTextAlignment(.center).padding(.horizontal, Space.xl)
                Spacer(minLength: Space.xl)
                VStack(spacing: Space.xs) {
                    if let clock {
                        Button { study.finish(); dismiss() } label: { Text("I am done") }.buttonStyle(MainButton(fill: .white, text: .night)).accessibilityIdentifier("finish")
                        HStack(spacing: Space.s) {
                            quiet(clock.isRunning ? "Pause" : "Go on") { study.toggle() }
                            if !clock.isOpen { quiet("+5 min") { study.more() } }
                            if s.id != StudyModel.free { quiet("Not finished") { study.putDown(); dismiss() } }
                        }
                        if Knocks.shared.status == .notDetermined {
                            Button { Task { await Knocks.shared.ask(); study.follow() } } label: { Label("Tell me when the time is over", systemImage: "bell").type(.detail).frame(minHeight: Size.tap).contentShape(.rect) }
                                .buttonStyle(.plain).accessibilityIdentifier("ask-knock")
                        }
                    } else {
                        choices(s)
                        Button { if s.id == StudyModel.free { study.lastLength = s.minutes }; study.start(s) } label: { if s.minutes == 0 { Label("Start", systemImage: "play.fill") } else { Label("Start \(s.minutes) minutes", systemImage: "play.fill") } }.buttonStyle(MainButton(fill: .white, text: .night)).accessibilityIdentifier("start-clock")
                        quiet("Close") { dismiss() }
                    }
                }
                .padding(.horizontal, Space.page).padding(.bottom, Space.m).frame(maxWidth: 480)
            }
        }
        .foregroundStyle(.white)
        .task { await Knocks.shared.look() }
        .task { await model.day.loadSubjects() }
        .confirmationDialog("Throw this session away?", isPresented: $asksAway, titleVisibility: .visible) { Button("Throw away", role: .destructive) { study.throwAway(); dismiss() }; Button("Go on", role: .cancel) {} } message: { Text("Its minutes do not count as study time.") }
        .sheet(isPresented: $asksLength) { LengthSheet(minutes: length ?? study.lastLength) { length = $0 } }
        .overlay(alignment: .topTrailing) {
            if clock != nil {
              HStack(spacing: Space.xs) {
                Menu { Button("Throw this session away", systemImage: "trash", role: .destructive) { asksAway = true } } label: { Image(systemName: "ellipsis").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                    .accessibilityLabel(Text("More")).accessibilityIdentifier("clock-more")
                Button { chooses = true } label: { Image(systemName: "book").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }.buttonStyle(.plain).accessibilityLabel(Text("Read beside the timer")).accessibilityIdentifier("beside")
                Button { writes = true } label: { Image(systemName: "square.and.pencil").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle) }
                    .buttonStyle(.plain).padding(.horizontal, Space.page).accessibilityLabel(Text("Thought pad")).accessibilityIdentifier("pad")
              }
            }
        }
        .sheet(isPresented: $chooses, onDismiss: { reads = chosen; chosen = nil }) { BesidePicker { chosen = $0; chooses = false } }
        .reader($reads, in: shelf, besideTimer: true)
        .sheet(isPresented: $writes) { ScrollView { ThoughtPad().padding(Space.page) }.softEdges().background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).tint(.brand) }
        .overlay(alignment: .topLeading) {
            Button("Close", systemImage: "chevron.down") { dismiss() }.labelStyle(.iconOnly).font(.headline).frame(width: 24, height: 28)
                .buttonStyle(.glass).buttonBorderShape(.circle).padding(.horizontal, Space.page)
        }
        .preferredColorScheme(.dark)
    }

    /// The next task, or free study in the chosen subject, with the chosen length.
    private var planned: Session {
        let study = model.study
        var s = study.next ?? study.free
        if s.id == StudyModel.free {
            s.minutes = study.lastLength
            if let c = model.day.subjects.first(where: { $0.id == subject }) { s.courseID = c.id; s.course = c.name; s.title = c.name; s.subject = Subject(written: c.name) }
        }
        if let length { s.minutes = length }
        return s
    }
    /// How long, and for free study in which subject. One line that scrolls, so the light keeps its place.
    private func choices(_ s: Session) -> some View {
        VStack(spacing: Space.xs) {
            if s.id == StudyModel.free, !model.day.subjects.isEmpty {
                Menu {
                    Picker(selection: $subject) { Text("No subject").tag(String?.none); ForEach(model.day.subjects, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") }
                } label: { Label { if s.course != nil, subject != nil { Text(verbatim: s.course ?? "") } else { Text("Choose a subject") } } icon: { Image(systemName: "chevron.up.chevron.down") }.type(.detail).frame(minHeight: Size.tap).contentShape(.rect) }
                .accessibilityIdentifier("clock-subject")
            }
            ScrollView(.horizontal) {
                HStack(spacing: Space.s) {
                    ForEach([15, 25, 40, 60, 90], id: \.self) { n in chip(Text("\(n) min"), s.minutes == n, "length-\(n)") { length = n } }
                    chip([0, 15, 25, 40, 60, 90].contains(s.minutes) ? Text("Own length") : Text("\(s.minutes) min"), ![0, 15, 25, 40, 60, 90].contains(s.minutes), "length-own") { asksLength = true }
                    chip(Text("Stopwatch"), s.minutes == 0, "length-open") { length = 0 }
                }
            }
            .scrollIndicators(.hidden).scrollClipDisabled()
        }
    }
    private func chip(_ name: Text, _ isOn: Bool, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { name.type(.detail, digits: true).foregroundStyle(isOn ? Color.night : .white).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(isOn ? Color.white : .white.opacity(0.16), in: .capsule) }
            .buttonStyle(PressStyle()).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier(id)
    }

    private func quiet(_ name: LocalizedStringResource, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Text(name).type(.headline).frame(maxWidth: .infinity, minHeight: Size.button).contentShape(.rect) }.buttonStyle(.plain)
    }
}

/// A length of one's own, turned on a wheel.
private struct LengthSheet: View {
    @State var minutes: Int
    let choose: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(spacing: Space.l) {
            Text("How long").type(.title).foregroundStyle(Color.ink)
            Picker(selection: $minutes) { ForEach(Array(1...60) + Array(stride(from: 65, through: 600, by: 5)), id: \.self) { Text("\($0) min").tag($0) } } label: { Text("How long") }.pickerStyle(.wheel).accessibilityIdentifier("length-wheel")
            Button { choose(minutes); dismiss() } label: { Text("Use this length") }.buttonStyle(MainButton()).accessibilityIdentifier("length-use")
        }
        .padding(Space.xl).frame(maxWidth: 480).onAppear { if minutes == 0 { minutes = 45 } }
        .presentationDetents([.medium]).presentationDragIndicator(.visible).presentationBackground(Color.paper).environment(\.colorScheme, .light).tint(.brand)
    }
}
