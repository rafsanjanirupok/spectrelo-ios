import SpectreloCore
import SwiftUI

/// A month, back or ahead: what was studied on which day, tasks, exams and classes. Tap a day for the whole of it.
struct MonthPage: View {
    /// Everything, one semester, or one subject.
    private enum Filter: Hashable { case all, term(String), course(String) }
    private enum Sheet: Identifiable { case task(PlanTask, isNew: Bool), exam(PlanExam); var id: String { switch self { case .task(let t, _): "t" + t.id; case .exam(let e): "e" + e.id } } }
    @State private var filter: Filter
    @State private var month: String?
    @State private var day: String?
    @State private var began = false
    @State private var sheet: Sheet?
    @State private var goes: PlanGo?
    @Environment(AppModel.self) private var model
    init(term: String? = nil) { _filter = State(initialValue: term.map { .term($0) } ?? .all) }

    private var start: Int { model.saved?.user.weekStart ?? 1 }
    private func keeps(_ course: String?) -> Bool {
        switch filter { case .all: true; case .course(let id): course == id; case .term(let id): course.map { c in model.planner.allCourses.contains { $0.id == c && $0.term == id } } ?? false }
    }
    var body: some View {
        let plan = model.planner, today = plan.today, month = month ?? String(today.prefix(7)), days = MonthGrid.days(of: month, weekStart: start), all = plan.month(month)
        let week = all.map { PlanWeek(tasks: $0.plan.tasks.filter { keeps($0.course?.id) }, exams: $0.plan.exams.filter { keeps($0.courseID) }, classes: $0.plan.classes.filter { keeps($0.courseID) }, shared: filter == .all ? $0.plan.shared : []) }
        let studied = (all?.studied ?? []).compactMap { filter == .all ? $0 : $0.only { keeps($0) } }, chosen = day ?? (today.hasPrefix(month) ? today : nil)
        SmallPage(title: "Calendar", line: Text("A whole month: what you studied, tasks, exams and classes")) {
            if plan.isMadeUp, !model.isDemo { SampleNote() }
            show
            VStack(alignment: .leading, spacing: Space.m) {
                head(month, today)
                MonthGridView(days: days, month: month, today: today, chosen: chosen, week: week ?? PlanWeek(), studied: studied) { d in withAnimation(Motion.quick) { day = d } }
                keys
                if week != nil { summary(studied.filter { $0.date.hasPrefix(month) }).type(.body, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("month-sum") }
            }
            .card()
            PlanStatus()
            if let week { if let chosen { one(chosen, today, week, studied.first { $0.date == chosen }) } else { Text("Tap a day to see what you did.").type(.body).foregroundStyle(Color.muted).card() } } else if plan.trouble == nil { WaitingRows() }
        }
        .refreshable { await plan.load(month: month, days: days) }
        .task(id: "\(month) \(plan.round)") {
            if !began { LearningModel.shared.follow(model); if LearningModel.shared.terms.isEmpty { await LearningModel.shared.loadSubjects() }; began = true; if case .term(let id) = filter { open(id, month) } }
            await plan.load(month: self.month ?? month, days: MonthGrid.days(of: self.month ?? month, weekStart: start))
        }
        .navigationDestination(item: $goes) { $0.page }
        .sheet(item: $sheet, onDismiss: { Task { await plan.load(month: month, days: days) } }) { s in switch s { case .task(let t, let isNew): PlanTaskSheet(task: t, isNew: isNew); case .exam(let e): PlanExamSheet(exam: e) } }
        .onChange(of: plan.undo?.id) { Task { await plan.load(month: month, days: days) } }
    }
    /// The month on the page stays, unless it lies outside the semester.
    private func open(_ id: String, _ shown: String) { let m = MonthGrid.month(for: LearningModel.shared.terms.first { $0.id == id }, shown: shown); if m != shown { withAnimation(Motion.settle) { month = m; day = nil } } }

    private var show: some View {
        let learning = LearningModel.shared, courses = model.planner.allCourses, w = learning.words
        return Menu {
            Picker(selection: $filter) { Text("Everything").tag(Filter.all) } label: { Text("Show") }
            if !learning.terms.isEmpty { Picker(selection: $filter) { ForEach(learning.terms) { Text(verbatim: $0.name).tag(Filter.term($0.id)) } } label: { Text(w.pick("Semesters", year: "School years", block: "Blocks")) } }
            if !courses.isEmpty { Picker(selection: $filter) { ForEach(courses) { Text(verbatim: $0.name).tag(Filter.course($0.id)) } } label: { Text(w.pick("Own courses", year: "Subjects")) } }
        } label: {
            HStack(spacing: Space.s) { Text("Show").foregroundStyle(Color.muted); chosenName.foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted) }.type(.body).padding(.horizontal, Space.l).frame(minHeight: 52).background(Color.card, in: .rect(cornerRadius: Size.inner))
        }
        .accessibilityIdentifier("month-show")
        .onChange(of: filter) { if case .term(let id) = filter { open(id, month ?? String(model.planner.today.prefix(7))) } }
    }
    private var chosenName: Text {
        switch filter { case .all: Text("Everything"); case .term(let id): Text(verbatim: LearningModel.shared.terms.first { $0.id == id }?.name ?? "…"); case .course(let id): Text(verbatim: model.planner.allCourses.first { $0.id == id }?.name ?? "…") }
    }
    private func head(_ month: String, _ today: String) -> some View {
        HStack(spacing: 0) {
            turn("chevron.backward", "Previous month", -1, month)
            VStack(spacing: 0) {
                Text(plan: month + "-01", .dateTime.month(.wide).year()).type(.headline).foregroundStyle(Color.ink).contentTransition(.opacity)
                if !today.hasPrefix(month) { Button { go(nil) } label: { Text("This month").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("month-now") }
            }
            .frame(maxWidth: .infinity)
            turn("chevron.forward", "Next month", 1, month)
        }
    }
    private func turn(_ symbol: String, _ name: LocalizedStringKey, _ by: Int, _ month: String) -> some View {
        Button { go(MonthGrid.adding(by, to: month)) } label: { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text(name)).accessibilityIdentifier(by < 0 ? "month-before" : "month-after")
    }
    private func go(_ m: String?) { withAnimation(Motion.settle) { month = m; day = nil } }
    private var keys: some View {
        FlowRow(spacing: Space.m) {
            key(Text("Studied")) { RoundedRectangle(cornerRadius: 3).fill(Color.brand.opacity(0.4)).frame(width: 12, height: 12) }
            key(Text("Exam or test")) { DayMark.exam }; key(Text("Task open")) { DayMark.open }; key(Text("Tasks done")) { DayMark.done }; key(Text("Class")) { DayMark.lesson }
        }
        .accessibilityHidden(true)
    }
    private func key(_ t: Text, @ViewBuilder _ mark: () -> some View) -> some View { HStack(spacing: Space.xs) { mark(); t.type(.caption).foregroundStyle(Color.muted) } }
    private func summary(_ d: [StudiedDay]) -> Text {
        d.isEmpty ? Text("No study recorded this month.") : Text("\(Text("\(d.count) study days")) · \(Text("\(d.reduce(0) { $0 + $1.minutes }) min")) · \(Text("\(d.reduce(0) { $0 + $1.answers }) answers"))")
    }

    // MARK: One day

    @ViewBuilder private func one(_ d: String, _ today: String, _ week: PlanWeek, _ studied: StudiedDay?) -> some View {
        let rows = week.rows(on: d), exams = rows.filter { if case .exam = $0 { true } else { false } }, lessons = rows.filter { switch $0 { case .lesson: true; case .shared(let s): s.notice == nil; default: false } }, dues = rows.filter { if case .shared(let s) = $0 { s.notice != nil } else { false } }
        let done = rows.filter { if case .task(let t) = $0 { t.isDone } else { false } }, open = rows.filter { if case .task(let t) = $0 { !t.isDone } else { false } }
        HStack(alignment: .firstTextBaseline) {
            Text(plan: d, .dateTime.weekday(.wide).day().month(.wide)).type(.heading).foregroundStyle(d == today ? Color.brand : .ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("month-day"); Spacer(minLength: 0)
            if d >= today { Button { var t = model.planner.taskDraft ?? PlanTask(); t.due = d; sheet = .task(t, isNew: true) } label: { Text("Add a task").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("month-add") }
        }
        if let studied { SectionTitle(title: "What you studied"); StudiedRows(parts: studied.parts) }
        part("Exams and tests", exams + dues, today); part("Classes", lessons, today); part("Done", done, today); part(d < today ? "Not done" : "To do", open, today)
        if rows.isEmpty, studied == nil { Text(d > today ? "Nothing planned for this day yet." : "Nothing recorded on this day.").type(.body).foregroundStyle(Color.muted).card() }
    }
    @ViewBuilder private func part(_ title: LocalizedStringResource, _ rows: [PlanWeek.Row], _ today: String) -> some View {
        if !rows.isEmpty { SectionTitle(title: title); PlanRowList(rows: rows, today: today, go: { goes = $0 }) { r in switch r { case .task(let t): sheet = .task(t, isNew: false); case .exam(let e): sheet = .exam(e); case .lesson, .shared: break } } }
    }
}

/// The small marks under a day's number: a shape for each, so colour alone never says it.
private enum DayMark {
    static var exam: some View { Rectangle().fill(Color.wrong).frame(width: 6, height: 6).rotationEffect(.degrees(45)) }
    static var open: some View { Circle().strokeBorder(Color.ink.opacity(0.7)).frame(width: 6, height: 6) }
    static var done: some View { Circle().fill(Color.ink.opacity(0.7)).frame(width: 6, height: 6) }
    static var lesson: some View { Capsule().fill(Color.ink.opacity(0.5)).frame(width: 9, height: 2) }
}

private struct MonthGridView: View {
    let days: [String], month: String, today: String, chosen: String?, week: PlanWeek, studied: [StudiedDay], choose: (String) -> Void
    var body: some View {
        let byDay = Dictionary(studied.map { ($0.date, $0) }) { a, _ in a }
        Grid(horizontalSpacing: 2, verticalSpacing: 2) {
            GridRow { ForEach(days.prefix(7), id: \.self) { Text(plan: $0, .dateTime.weekday(.narrow)).type(.caption).foregroundStyle(Color.muted).frame(maxWidth: .infinity) } }.accessibilityHidden(true)
            ForEach(0..<days.count / 7, id: \.self) { r in
                GridRow { ForEach(days[r * 7..<r * 7 + 7], id: \.self) { d in if d.hasPrefix(month) { cell(d, byDay[d]) } else { Color.clear.frame(maxWidth: .infinity).frame(height: 1).accessibilityHidden(true) } } }
            }
        }
    }
    private func cell(_ d: String, _ s: StudiedDay?) -> some View {
        let tasks = week.tasks.filter { $0.due == d }, open = tasks.count { !$0.isDone }, shared = week.shared.filter { $0.date == d }, exams = week.exams.count { $0.date == d } + shared.count { $0.notice != nil }
        let lessons = week.classes.contains { $0.date == d && !$0.isOff } || shared.contains { $0.notice == nil && !$0.isOff }
        return Button { choose(d) } label: {
            VStack(spacing: 3) {
                Text(plan: d, .dateTime.day()).type(d == today ? .headline : .body, digits: true).foregroundStyle(d == today ? Color.brand : .ink).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 2) { if exams > 0 { DayMark.exam }; if !tasks.isEmpty { if open > 0 { DayMark.open } else { DayMark.done } }; if lessons { DayMark.lesson } }.frame(height: 8)
            }
            .frame(maxWidth: .infinity, minHeight: 50).background(Color.brand.opacity([0, 0.1, 0.22, 0.38][s?.depth ?? 0]), in: .rect(cornerRadius: 10))
            .overlay { if d == chosen { RoundedRectangle(cornerRadius: 10).strokeBorder(Color.brand, lineWidth: 2) } }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityLabel(Text(plan: d, .dateTime.weekday(.wide).day().month(.wide))).accessibilityValue(value(s, exams, tasks.count, open, lessons)).accessibilityAddTraits(d == chosen ? .isSelected : []).accessibilityIdentifier("month-\(d)")
    }
    private func value(_ s: StudiedDay?, _ exams: Int, _ tasks: Int, _ open: Int, _ lessons: Bool) -> Text {
        var all: [Text] = []
        if let s { all.append(Text("studied \(s.minutes) min, \(Text("\(s.answers) answers"))")) }
        if exams > 0 { all.append(Text("\(exams) exams or tests")) }
        if tasks > 0 { all.append(Text("\(tasks - open) of \(tasks) tasks done")) }
        if lessons { all.append(Text("Class")) }
        return all.dropFirst().reduce(all.first ?? Text(verbatim: "")) { Text("\($0), \($1)") }
    }
}

private struct StudiedRows: View {
    let parts: [StudiedDay.Part]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(parts) { p in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.m) {
                        Capsule().fill(Subject(written: p.course?.name ?? "").light).frame(width: 6, height: 24).accessibilityHidden(true)
                        (p.course.map { Text(verbatim: $0.name) } ?? Text("No course chosen")).type(.headline).foregroundStyle(p.course == nil ? Color.muted : .ink); Spacer(minLength: 0)
                        HStack(spacing: Space.s) { if p.minutes > 0 { Text("\(p.minutes) min") }; if p.answers > 0 { Text("\(p.answers) answers") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                    }
                    ForEach(p.topics) { t in HStack { Text(verbatim: t.name).foregroundStyle(Color.ink); Spacer(minLength: Space.s); Text("\(t.answers) answers").foregroundStyle(Color.muted) }.type(.detail, digits: true).padding(.leading, 18) }
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
                if p.id != parts.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}
