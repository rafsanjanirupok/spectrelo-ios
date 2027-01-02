import SpectreloCore
import SwiftUI

/// Every page of the planner. One destination in a stack opens them all.
enum PlanPlace: Hashable { case planner(day: String? = nil), plan(String), new, newTopics, newHours, newPreview, goal, hsc, hscChapters, hscTime, hscAll, hscChapter(String), ready, readyPlan(String) }

struct PlanPlaceView: View {
    let place: PlanPlace
    var body: some View {
        switch place {
        case .planner(let d): PlannerPage(day: d); case .plan(let id): SavedPlanPage(id: id)
        case .new: NewPlanPage(); case .newTopics: NewPlanTopics(); case .newHours: NewPlanHours(); case .newPreview: NewPlanPreview(); case .goal: GoalPlanPage()
        case .hsc: HscPlannerPage(); case .hscChapters: HscPickPage(); case .hscTime: HscTimePage(); case .hscAll: HscAllPage(); case .hscChapter(let k): HscChapterPage(key: k)
        case .ready: ReadyPlansPage(); case .readyPlan(let id): ReadyPlanDetail(id: id)
        }
    }
}

extension Text {
    /// A calendar day, never moved by a time zone.
    init(plan day: String, _ style: Date.FormatStyle) { var s = style; s.timeZone = .gmt; if let d = PlanDate.date(day) { self.init(d, format: s) } else { self.init(verbatim: day) } }
    /// "17:00" as the phone writes hours.
    init(planTime t: String) { var s = Date.FormatStyle.dateTime.hour().minute(); s.timeZone = .gmt; if let d = DayClock(.gmt).moment(t, on: "2026-01-01") { self.init(d, format: s) } else { self.init(verbatim: t) } }
    init(planDaysLeft n: Int) { self = n < 0 ? Text("Over") : n == 0 ? Text("Today") : Text("\(n) days left") }
}
extension PlanExam.Kind {
    /// Business has cases, and the arts have a portfolio.
    func name(for e: Enrollment?) -> LocalizedStringResource {
        switch (self, e?.type == .university ? e?.knownField : nil) { case (.assignment, .business): "Case or assignment"; case (.project, .arts): "Project or portfolio"; default: name(for: e?.type) }
    }
    func name(for t: StudyType?) -> LocalizedStringResource {
        switch self {
        case .exam: t == .admission || t == .professional ? "Main exam" : "Exam"; case .quiz: t == .school ? "Class test" : "Quiz"
        case .assignment: "Assignment"; case .practical: "Practical"; case .viva: "Viva"; case .other: "Other"; case .project: "Project"; case .essay: "Essay"; case .lab_report: "Lab report"
        case .presentation: "Presentation"; case .thesis: "Thesis"; case .homework: "Homework"; case .mock_test: "Mock test"; case .admission_test: "Admission test"; case .board_exam: "Board exam"
        }
    }
}
extension PlanPriority { var name: LocalizedStringResource { switch self { case .high: "High"; case .medium: "Medium"; case .low: "Low" } } }

/// The student's week: what to do on which day, what has no day, and the exams that come.
struct PlannerPage: View {
    @Environment(AppModel.self) private var model
    @State private var day: String?
    @State private var isWeek = false
    @State private var sheet: Sheet?
    @State private var goes: PlanGo?
    init(day: String? = nil) { _day = State(initialValue: day) }
    private enum Sheet: Identifiable { case task(PlanTask, isNew: Bool), exam(PlanExam); var id: String { switch self { case .task(let t, _): "t" + t.id; case .exam(let e): "e" + e.id } } }
    var body: some View {
        let plan = model.planner, start = model.saved?.user.weekStart ?? 1, today = plan.today, day = day ?? today, days = PlanDate.week(of: day, from: start), week = plan.week(days[0])
        SmallPage(title: "Study plan", line: Text("\(Text(plan: days[0], .dateTime.day().month(.wide))) – \(Text(plan: days[6], .dateTime.day().month(.wide)))")) {
            if plan.isMadeUp, !model.isDemo { SampleNote() }
            WeekStrip(days: days, chosen: day, today: today, week: week) { d in withAnimation(Motion.settle) { self.day = d } }
            Picker(selection: $isWeek.animation(Motion.quick)) { Text("Day").tag(false); Text("Week").tag(true) } label: { Text("Day or week") }.pickerStyle(.segmented)
            PlanStatus(undoIsBelow: true)
            if let week {
                if isWeek {
                    let full = days.filter { !week.rows(on: $0).isEmpty }
                    if full.isEmpty { PlanEmpty(title: "Nothing planned this week", line: "Add a task or an exam with the button below.") }
                    ForEach(full, id: \.self) { d in PlanDayRows(day: d, rows: week.rows(on: d), today: today, title: true, go: { goes = $0 }, edit: edit) }
                } else {
                    let rows = week.rows(on: day)
                    if rows.isEmpty { PlanEmpty(title: "Nothing planned for this day", line: "Add a task or an exam with the button below.") } else { PlanDayRows(day: day, rows: rows, today: today, title: false, go: { goes = $0 }, edit: edit) }
                }
                if !week.undated.isEmpty { SectionTitle(title: "No date"); PlanRowList(rows: week.undated.map(PlanWeek.Row.task), today: today, go: { goes = $0 }, edit: edit) }
                PlanAhead(edit: { sheet = .exam($0) })
            } else if plan.trouble == nil { WaitingRows() }
            MyPlansPart()
            NavigationLink { MonthPage() } label: { LinkRow(symbol: "calendar", subject: .physics, title: "Calendar") { Text("A whole month: what you studied, tasks, exams and classes") }.rows() }.buttonStyle(.plain).accessibilityIdentifier("open-month")
            NavigationLink { TimetablePage() } label: { LinkRow(symbol: "calendar.day.timeline.left", subject: .chemistry, title: "My timetable") { Text("Your weekly classes and labs") }.rows() }.buttonStyle(.plain).accessibilityIdentifier("open-timetable")
        }
        .foot { VStack(spacing: Space.s) { UndoLine(); foot(day) } }
        .refreshable { await model.day.load(); await load(days[0]) }
        .task(id: days[0]) { await load(days[0]) }
        .task(id: plan.round) { LearningModel.shared.follow(model); await plan.loadCourses(); await plan.loadStudyType() }
        .task(id: plan.changes) { await plan.loadCards(); await plan.arrive { await model.day.load() } }
        .navigationDestination(item: $goes) { $0.page }
        .sheet(item: $sheet) { s in
            switch s { case .task(let t, let isNew): PlanTaskSheet(task: t, isNew: isNew); case .exam(let e): PlanExamSheet(exam: e) }
        }
    }
    private func foot(_ day: String) -> some View {
        Menu {
            Button { var t = model.planner.taskDraft ?? PlanTask(); if t.title.isEmpty || t.due == nil { t.due = day }; sheet = .task(t, isNew: true) } label: { Label("Task", systemImage: "checkmark.circle") }.accessibilityIdentifier("plan-add-task")
            Button { sheet = .exam(model.planner.examDraft ?? PlanExam(kind: PlanExam.Kind.order(for: model.planner.studies)[0], date: day)) } label: { Label("Exam or deadline", systemImage: "calendar") }.accessibilityIdentifier("plan-add-exam")
        } label: { Label("Add", systemImage: "plus").type(.headline).foregroundStyle(Color.onBrand).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.brand, in: .capsule) }
            .accessibilityIdentifier("plan-add")
    }
    private func load(_ first: String) async { async let a: Void = model.planner.load(week: first), b: Void = model.planner.loadAhead(); _ = await (a, b) }
    private func edit(_ r: PlanWeek.Row) { switch r { case .task(let t): sheet = .task(t, isNew: false); case .exam(let e): sheet = .exam(e); case .lesson, .shared: break } }
}

struct UndoLine: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let plan = model.planner
        if let u = plan.undo {
            HStack(spacing: Space.m) {
                Text(u.words).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0)
                Button { Task { await plan.takeBack(); await model.day.load() } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("plan-undo")
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.xs).background(Color.card, in: .rect(cornerRadius: Size.inner)).transition(.opacity)
        }
    }
}

/// Trouble, no internet, and what was just taken away: the same three lines on every page of the planner.
struct PlanStatus: View {
    /// The planner's own page keeps Undo above its button, in reach wherever the list stands.
    var undoIsBelow = false
    @Environment(AppModel.self) private var model
    var body: some View {
        let plan = model.planner
        if let t = plan.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
        if plan.isOld { Label("No internet. This is what was saved on this phone.", systemImage: "wifi.slash").type(.detail).foregroundStyle(Color.muted) } else { PocketLine() }
        if let s = plan.said { Text(s).type(.detail).foregroundStyle(Color.muted).transition(.opacity) }
        if !undoIsBelow { UndoLine() }
    }
}

struct PlanEmpty: View {
    let title: LocalizedStringResource, line: LocalizedStringResource
    var body: some View { VStack(alignment: .leading, spacing: Space.xs) { Text(title).type(.headline).foregroundStyle(Color.ink); Text(line).type(.body).foregroundStyle(Color.muted) }.card() }
}

/// Seven days side by side. A dot: something is still open on that day.
private struct WeekStrip: View {
    let days: [String], chosen: String, today: String, week: PlanWeek?, choose: (String) -> Void
    var body: some View {
        VStack(spacing: Space.s) {
            HStack(spacing: 0) {
                step("chevron.backward", "Previous week", -7, "plan-before")
                Spacer(minLength: 0)
                if !days.contains(today) { Button { choose(today) } label: { Text("Back to this week").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("plan-now") }
                Spacer(minLength: 0)
                step("chevron.forward", "Next week", 7, "plan-after")
            }
            HStack(spacing: 0) {
                ForEach(days, id: \.self) { d in
                    let on = d == chosen, open = week?.isOpen(on: d) == true
                    Button { choose(d) } label: {
                        VStack(spacing: Space.xs) {
                            Text(plan: d, .dateTime.weekday(.narrow)).type(.caption).foregroundStyle(on ? Color.onBrand : .muted)
                            Text(plan: d, .dateTime.day()).type(.headline, digits: true).foregroundStyle(on ? Color.onBrand : d == today ? .brand : .ink).minimumScaleFactor(0.7).lineLimit(1)
                            Circle().fill(open ? (on ? Color.onBrand : .brand) : .clear).frame(width: 5, height: 5)
                        }
                        .frame(maxWidth: .infinity, minHeight: Size.row).background(on ? Color.brand : .clear, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityLabel(Text(plan: d, .dateTime.weekday(.wide).day().month(.wide))).accessibilityValue(open ? Text("Something to do") : Text("Nothing to do")).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("plan-day-\(d)")
                }
            }
        }
        .card(Space.s)
    }
    private func step(_ symbol: String, _ name: LocalizedStringKey, _ by: Int, _ id: String) -> some View {
        Button { choose(PlanDate.adding(by, to: chosen)) } label: { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text(name)).accessibilityIdentifier(id)
    }
}

private struct PlanDayRows: View {
    let day: String, rows: [PlanWeek.Row], today: String, title: Bool, go: (PlanGo) -> Void, edit: (PlanWeek.Row) -> Void
    var body: some View {
        if title { Text(plan: day, .dateTime.weekday(.wide).day().month(.wide)).type(.heading).foregroundStyle(day == today ? Color.brand : .ink).padding(.top, Space.m).accessibilityAddTraits(.isHeader) }
        PlanRowList(rows: rows, today: today, go: go, edit: edit)
    }
}
/// Where a planned session leads: its questions, or the files of its chapter.
enum PlanGo: Hashable {
    case practise(PracticeSetup), files(String, String), shared(SharedItem)
    @ViewBuilder var page: some View {
        switch self { case .practise(let s): PracticePlaceView(place: .start(s)); case .files(let id, let name): OwnFilesPage(chapter: id, chapterName: name); case .shared(let i): SharedItemPage(item: i) }
    }
}

/// The class an hour or a deadline comes from: its routine, or the notice itself.
private struct SharedItemPage: View {
    let item: SharedItem
    @Environment(AppModel.self) private var model
    var body: some View {
        ClassesDoor {
            if let room = model.classes.all.value?.first(where: { $0.id == item.space }) { inside(model.classes.desk(room)) } else if let t = model.classes.all.trouble { SmallPage(title: TypeStyle.own(item.home), line: Text("My classes")) { TroubleCard(trouble: t) { Task { await model.classes.load() } } } } else {
                SmallPage(title: TypeStyle.own(item.home), line: Text("My classes")) { WaitingRows() }.task { await model.classes.load() }
            }
        }
    }
    @ViewBuilder private func inside(_ desk: ClassDesk) -> some View {
        if let n = item.notice {
            Group { if desk.notices.value == nil { SmallPage(title: TypeStyle.own(item.title), line: Text(verbatim: item.home)) { if let t = desk.notices.trouble { TroubleCard(trouble: t) { Task { await desk.loadNotices() } } } else { WaitingRows() } } } else { ClassNoticeView(id: n, desk: desk) } }
                .task { if desk.notices.value == nil { await desk.loadNotices() } }
        } else { RoutinePage(desk: desk).task { if desk.hours.value == nil { await desk.loadHours() } } }
    }
}

/// One of them in a day of the plan. Nothing of it can be changed here.
private struct SharedItemRow: View {
    let item: SharedItem, go: (PlanGo) -> Void
    var body: some View {
        if item.isCourse { words } else { Button { go(.shared(item)) } label: { words }.buttonStyle(.plain).accessibilityIdentifier("shared-\(item.id)") }
    }
    private var words: some View {
        HStack(spacing: Space.m) {
            Image(systemName: item.notice == nil ? "person.3" : "calendar.badge.exclamationmark").font(.headline).foregroundStyle(item.notice == nil ? Color.brand : .wrong).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: item.title).type(.headline).foregroundStyle(Color.ink).strikethrough(item.isOff).multilineTextAlignment(.leading)
                HStack(spacing: Space.s) {
                    if item.isOff { Text("Cancelled").foregroundStyle(Color.wrong) } else if let s = item.start { if let e = item.end { Text("\(Text(planTime: s)) – \(Text(planTime: e))") } else { Text("Until \(Text(planTime: s))") } }
                    Text(verbatim: [item.room, item.home].compactMap { $0 }.joined(separator: " · ")).lineLimit(1)
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            if !item.isCourse { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

struct PlanRowList: View {
    let rows: [PlanWeek.Row], today: String, go: (PlanGo) -> Void, edit: (PlanWeek.Row) -> Void
    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                switch r {
                case .task(let t): PlanTaskRow(task: t, today: today, go: go) { edit(r) }
                case .exam(let e): Button { edit(r) } label: { PlanExamRow(exam: e, today: today) }.buttonStyle(.plain).accessibilityIdentifier("plan-exam-\(e.id)").contextMenu { Button { edit(r) } label: { Label("Change", systemImage: "pencil") }; Button { Task { await PlannerModel.shared.putAway(e) } } label: { Label("Put away in the archive", systemImage: "archivebox") } }
                case .lesson(let c): PlanClassRow(lesson: c)
                case .shared(let i): SharedItemRow(item: i, go: go)
                }
                if r.id != rows.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

/// Tick, what it is, and what can be done with it.
struct PlanTaskRow: View {
    let task: PlanTask, today: String
    var go: ((PlanGo) -> Void)?
    var edit: (() -> Void)?
    @Environment(AppModel.self) private var model
    var body: some View {
        let plan = model.planner, s = plan.session(task), isLate = !task.isDone && (task.due ?? "9") < today
        HStack(spacing: 0) {
            Button { plan.tick(task.id, !task.isDone) } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle").font(.title2).symbolRenderingMode(.palette).foregroundStyle(task.isDone ? Color.night : .muted, s.subject.light).contentTransition(.symbolEffect(.replace))
                    .frame(width: 56).frame(minHeight: Size.row).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityLabel(Text(verbatim: task.title)).accessibilityAddTraits(task.isDone ? .isSelected : []).accessibilityIdentifier("plan-tick-\(task.id)")
            Button { edit?() } label: {
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: task.title).type(.headline).foregroundStyle(task.isDone ? Color.muted : .ink)
                    FlowRow(spacing: Space.s) {
                        if isLate { Text("Late").foregroundStyle(Color.wrong) }
                        if let t = task.time { Text(planTime: t) }
                        if let c = task.course { Text(verbatim: c.name).foregroundStyle(s.subject.text) }
                        if let m = task.minutes { Text("\(m) min") }
                        if task.priority == .high, !task.isDone { Label("High", systemImage: "exclamationmark").labelStyle(.titleAndIcon) }
                    }
                    .type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading).padding(.vertical, Space.s).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(edit == nil).accessibilityHint(edit == nil ? Text(verbatim: "") : Text("Opens it to change")).accessibilityIdentifier("plan-task-\(task.id)")
            if task.isStep, !task.isDone, let k = task.stepKind, k != "note" { OpenStep(id: task.id, title: task.title) }
            Menu {
                if !task.isDone, model.study.running?.id != task.id { Button { model.study.start(s) } label: { Label("Study this now", systemImage: "play.circle") } }
                if let go, let t = task.topic {
                    Button { go(.practise(PracticeSetup(topics: [t.id]))) } label: { Label("Practise this chapter", systemImage: "checklist") }
                    Button { go(.files(t.id, t.name)) } label: { Label("Files of this chapter", systemImage: "doc") }
                } else if let go, let c = task.course { Button { go(.practise(PracticeSetup(course: c.id))) } label: { Label("Practise this subject", systemImage: "checklist") } }
                if let edit { Button(action: edit) { Label("Change", systemImage: "pencil") } }
                Menu {
                    ForEach((0..<7).map { PlanDate.adding($0, to: today) }.filter { $0 != task.due }, id: \.self) { d in Button { move(d) } label: { d == today ? Text("Today") : Text(plan: d, .dateTime.weekday(.wide).day().month(.abbreviated)) } }
                    if task.due != nil { Button { move(nil) } label: { Text("No date") } }
                } label: { Label("Move to another day", systemImage: "calendar") }
                Button { Task { await plan.putAway(task); await model.day.load() } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                Button(role: .destructive) { Task { await plan.delete(task); await model.day.load() } } label: { Label("Delete", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for \(task.title)")).accessibilityIdentifier("plan-more-\(task.id)").padding(.trailing, Space.xs)
        }
    }
    private func move(_ d: String?) { Task { await model.planner.move(task, to: d); await model.day.load() } }
}

struct PlanExamRow: View {
    let exam: PlanExam, today: String
    var showsDay = false
    @Environment(AppModel.self) private var model
    var body: some View {
        let left = PlanDate.days(from: today, to: exam.date)
        HStack(spacing: Space.m) {
            Image(systemName: exam.kind.isSat ? "pencil.and.list.clipboard" : "tray.and.arrow.up").font(.headline).foregroundStyle(Color.brand).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: exam.name).type(.headline).foregroundStyle(Color.ink)
                FlowRow(spacing: Space.s) {
                    Text(exam.kind.name(for: model.planner.studies))
                    if let c = exam.course { Text(verbatim: c.name).foregroundStyle(Subject(written: c.name).text) }
                    if showsDay { Text(plan: exam.date, .dateTime.day().month(.abbreviated)) }
                    if let t = exam.time { Text(planTime: t) }
                    if let m = exam.mark, let f = exam.full { Text("My mark \(PlanNumber.text(m) + " / " + PlanNumber.text(f))") }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Text(planDaysLeft: left).type(.detail, digits: true).foregroundStyle((0...3).contains(left) ? Color.wrong : .muted).fixedSize()
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
private struct PlanClassRow: View {
    let lesson: PlanClass
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "person.2").font(.headline).foregroundStyle(Color.brand).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: lesson.title).type(.headline).foregroundStyle(Color.ink).strikethrough(lesson.isOff)
                HStack(spacing: Space.s) {
                    if lesson.isOff { Text("Cancelled").foregroundStyle(Color.wrong) } else if let s = lesson.start { if let e = lesson.end { Text("\(Text(planTime: s)) – \(Text(planTime: e))") } else { Text(planTime: s) } }
                    if let p = lesson.place, !p.isEmpty { Text(verbatim: p).lineLimit(1) }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
    }
}

/// The exams and deadlines that come, the nearest first.
private struct PlanAhead: View {
    let edit: (PlanExam) -> Void
    @Environment(AppModel.self) private var model
    @State private var all = false
    var body: some View {
        let plan = model.planner
        if let e = plan.ahead {
            SectionTitle(title: "Exams and deadlines")
            if e.isEmpty { Text("No exams coming up.").type(.body).foregroundStyle(Color.muted).card() } else {
                let shown = all ? e : Array(e.prefix(6))
                VStack(spacing: 0) {
                    ForEach(shown) { x in
                        Button { edit(x) } label: { PlanExamRow(exam: x, today: plan.today, showsDay: true) }.buttonStyle(.plain).accessibilityIdentifier("plan-ahead-\(x.id)")
                        if x.id != shown.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
                if e.count > 6, !all { Button { withAnimation(Motion.settle) { all = true } } label: { Text("Show all, \(e.count)").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
            }
        }
    }
}
