import SpectreloCore
import SwiftUI

/// The frame of every sheet of the planner: a way out, the fields, what went wrong, one button.
struct PlanSheet<Fields: View>: View {
    let title: LocalizedStringResource, save: LocalizedStringResource, canSave: Bool, isChanged: Bool
    /// Long work can be stopped, and what was done of it stays.
    var canStop = false
    let work: () async throws -> Void
    @ViewBuilder let fields: Fields
    @Environment(\.dismiss) private var dismiss
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var going: Task<Void, Never>?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack {
                    Text(title).type(.heading).accessibilityAddTraits(.isHeader); Spacer()
                    Button { if isBusy { going?.cancel() } else { dismiss() } } label: { Text(isBusy && canStop ? "Stop" : "Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isBusy && !canStop).accessibilityIdentifier("plan-cancel")
                }
                Group { fields }.disabled(isBusy)
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { go() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text(save) } }.buttonStyle(MainButton()).disabled(isBusy || !canSave).accessibilityIdentifier("plan-save")
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || isChanged)
    }
    private func go() {
        isBusy = true; trouble = nil
        going = Task { do { try await work(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// A line of a form: its name before the choice.
struct PlanLine<Pick: View>: View {
    let name: LocalizedStringResource
    @ViewBuilder let pick: Pick
    var body: some View { HStack { Text(name).type(.body); Spacer(minLength: Space.m); pick }.frame(minHeight: Size.tap) }
}
struct PlanField: View {
    let name: LocalizedStringResource, limit: Int
    @Binding var text: String
    var isLong = false, isNumber = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(name).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $text, axis: isNumber ? .horizontal : .vertical) { Text(name) }.type(.body).lineLimit(isLong ? 3...8 : 1...3).keyboardType(isNumber ? .decimalPad : .default).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner))
                .onChange(of: text) { if text.count > limit { text = String(text.prefix(limit)) } }
        }
        .wholeBox()
    }
}
extension Binding where Value == Date {
    /// A day and an hour kept as the server writes them, shown on Greenwich's clock so nothing moves.
    init(planDay b: Binding<String>) { self.init { PlanDate.date(b.wrappedValue) ?? .now } set: { b.wrappedValue = PlanDate.text($0) } }
    init(planTime b: Binding<String?>) { self.init { DayClock(.gmt).moment(b.wrappedValue ?? "09:00", on: "2026-01-01") ?? .now } set: { b.wrappedValue = DayClock(.gmt).time($0) } }
}
extension View { func planClock() -> some View { environment(\.timeZone, .gmt) } }

/// The student's own subjects; the one already chosen stays in the list even when it was put away.
struct PlanSubjectPick: View {
    @Binding var course: PlanCourse?
    @Environment(AppModel.self) private var model
    var body: some View {
        let all = (model.planner.courses ?? []).filter { !$0.isArchived }, extra = course.flatMap { c in all.contains { $0.id == c.id } ? nil : c }
        if !all.isEmpty || extra != nil {
            PlanLine(name: "Subject") {
                Picker(selection: Binding { course?.id } set: { id in course = (all + [extra].compactMap { $0 }).first { $0.id == id } }) {
                    Text("None").tag(String?.none); ForEach(all + [extra].compactMap { $0 }) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
                } label: { Text("Subject") }.accessibilityIdentifier("plan-subject")
            }
        }
    }
}

struct PlanTaskSheet: View {
    let isNew: Bool
    @State private var task: PlanTask
    @State private var topics: [PlanTask.Topic] = []
    @State private var first: PlanTask
    @State private var isSaved = false
    @Environment(AppModel.self) private var model
    init(task: PlanTask, isNew: Bool) { self.isNew = isNew; _task = State(initialValue: task); _first = State(initialValue: task) }
    var body: some View {
        PlanSheet(title: isNew ? "New task" : "Change the task", save: isNew ? "Add" : "Save", canSave: !task.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isChanged: task != first) {
            try await model.planner.save(task, isNew: isNew); isSaved = true; Task { await model.day.load() }
        } fields: {
            PlanField(name: "What do you want to do?", limit: 200, text: $task.title).accessibilityIdentifier("plan-title")
            VStack(spacing: Space.s) {
                Toggle(isOn: Binding { task.due != nil } set: { task.due = $0 ? model.planner.today : nil; if !$0 { task.time = nil } }) { Text("On a day").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                if let due = Binding($task.due) {
                    DatePicker(selection: Binding(planDay: due), displayedComponents: .date) { Text("Date").type(.body) }.planClock()
                    Toggle(isOn: Binding { task.time != nil } set: { task.time = $0 ? "17:00" : nil }) { Text("At a set time").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                    if task.time != nil { DatePicker(selection: Binding(planTime: $task.time), displayedComponents: .hourAndMinute) { Text("Time").type(.body) }.planClock() }
                }
            }
            .card()
            VStack(spacing: Space.s) {
                PlanLine(name: "How long") {
                    Picker(selection: $task.minutes) { Text("Not sure").tag(Int?.none); ForEach(Set([15, 25, 30, 40, 45, 60, 90, 120, 180] + [task.minutes].compactMap { $0 }).sorted(), id: \.self) { Text("\($0) min").tag(Int?.some($0)) } } label: { Text("How long") }
                }
                PlanSubjectPick(course: $task.course)
                if !topics.isEmpty || task.topic != nil {
                    PlanLine(name: "Topic") {
                        let all = topics + (task.topic.map { t in topics.contains { $0.id == t.id } ? [] : [t] } ?? [])
                        Picker(selection: Binding { task.topic?.id } set: { id in task.topic = all.first { $0.id == id } }) { Text("None").tag(String?.none); ForEach(all, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Topic") }
                    }
                }
                PlanLine(name: "Priority") { Picker(selection: $task.priority) { ForEach(PlanPriority.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Priority") } }
            }
            .card()
            PlanField(name: "Notes", limit: 5000, text: Binding { task.notes ?? "" } set: { task.notes = $0.isEmpty ? nil : $0 }, isLong: true)
            if !isNew { PlanDelete { await model.planner.delete(first); await model.day.load() } }
        }
        .onChange(of: task.course?.id) { task.topic = nil }
        .task(id: task.course?.id) { topics = await model.planner.topics(of: task.course?.id) }
        .onDisappear { if isNew { model.planner.taskDraft = isSaved || task.title.isEmpty ? nil : task } }
    }
}

/// Gone at once, and back with one press on the page behind.
private struct PlanDelete: View {
    let work: () async -> Void
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        Button(role: .destructive) { dismiss(); Task { await work() } } label: { Label("Delete", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("plan-delete")
    }
}

/// The exams every school has, by name.
private struct SchoolExams: View {
    let take: (String) -> Void
    @Environment(\.locale) private var locale
    private let names: [LocalizedStringResource] = ["Half-yearly exam", "Annual exam", "Pre-test exam", "Test exam"]
    var body: some View {
        FlowRow(spacing: Space.s) { ForEach(Array(names.enumerated()), id: \.offset) { i, n in Choice(text: Text(n), isOn: false) { var r = n; r.locale = locale; take(String(localized: r)) }.accessibilityIdentifier("school-exam-\(i)") } }
            .accessibilityElement(children: .contain).accessibilityLabel(Text("Common exams"))
    }
}

struct PlanExamSheet: View {
    @State private var exam: PlanExam
    @State private var first: PlanExam
    @State private var course: PlanCourse?
    @State private var topics: [PlanTask.Topic] = []
    @State private var bells: Set<Int> = []
    @State private var weight: String
    @State private var mark: String
    @State private var full: String
    @State private var wasTried = false
    @State private var isSaved = false
    @Environment(AppModel.self) private var model
    init(exam: PlanExam) {
        _exam = State(initialValue: exam); _first = State(initialValue: exam); _course = State(initialValue: exam.course)
        _weight = State(initialValue: PlanNumber.text(exam.weight)); _mark = State(initialValue: PlanNumber.text(exam.mark)); _full = State(initialValue: PlanNumber.text(exam.full))
    }
    private var isNew: Bool { first.id.isEmpty }
    private var numbers: LocalizedStringResource? {
        if !weight.isEmpty, !(PlanNumber.read(weight).map { $0 <= 100 } ?? false) { return "The share of the final mark is a number from 0 to 100." }
        if !mark.isEmpty || !full.isEmpty, PlanNumber.read(mark) == nil || (PlanNumber.read(full) ?? 0) <= 0 { return "Write both your mark and what it is out of, in numbers." }
        return nil
    }
    private var isChanged: Bool { exam != first || course?.id != first.courseID || weight != PlanNumber.text(first.weight) || mark != PlanNumber.text(first.mark) || full != PlanNumber.text(first.full) }
    var body: some View {
        let plan = model.planner, rungs = isNew ? exam.rungs(for: plan.studyType, now: .now, zone: plan.zone) : []
        PlanSheet(title: isNew ? "New exam or deadline" : "Change the exam", save: isNew ? "Add" : "Save", canSave: !exam.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && numbers == nil, isChanged: isChanged) {
            var e = exam; e.courseID = course?.id; e.course = course; e.weight = PlanNumber.read(weight); e.mark = PlanNumber.read(mark); e.full = PlanNumber.read(full)
            let again = wasTried; wasTried = true
            let rang = try await plan.save(e, rungs: rungs.filter(bells.contains), isAgain: again); isSaved = true
            if !rang { plan.say("Saved, but not every reminder could be added.") } else if !bells.isEmpty, Knocks.shared.status == .notDetermined { await Knocks.shared.ask() }
            Task { await model.day.load() }
        } fields: {
            PlanField(name: "Name", limit: 160, text: $exam.name).accessibilityIdentifier("plan-title")
            if isNew, exam.name.isEmpty, plan.studies?.levels?.flow == .year { SchoolExams { exam.name = $0; exam.kind = .exam } }
            VStack(spacing: Space.s) {
                PlanLine(name: "Kind of exam") { Picker(selection: $exam.kind) { ForEach(PlanExam.Kind.order(for: plan.studies, chosen: exam.kind), id: \.self) { Text($0.name(for: plan.studies)).tag($0) } } label: { Text("Kind of exam") } }
                DatePicker(selection: Binding(planDay: $exam.date), displayedComponents: .date) { Text("Date").type(.body) }.planClock()
                Toggle(isOn: Binding { exam.time != nil } set: { exam.time = $0 ? "10:00" : nil }) { Text("At a set time").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                if exam.time != nil { DatePicker(selection: Binding(planTime: $exam.time), displayedComponents: .hourAndMinute) { Text("Time").type(.body) }.planClock() }
                PlanSubjectPick(course: $course)
            }
            .card()
            if !topics.isEmpty {
                SectionTitle(title: "What it covers", trailing: exam.topics.isEmpty ? nil : Text("\(exam.topics.count) of \(topics.count)"))
                FlowRow(spacing: Space.s) { ForEach(topics, id: \.id) { t in Choice(text: Text(verbatim: t.name), isOn: exam.topics.contains(t.id)) { if let i = exam.topics.firstIndex(of: t.id) { exam.topics.remove(at: i) } else { exam.topics.append(t.id) } } } }
            }
            if !rungs.isEmpty {
                SectionTitle(title: "Remind me")
                FlowRow(spacing: Space.s) { ForEach(rungs, id: \.self) { r in Choice(text: rung(r), isOn: bells.contains(r)) { bells.formSymmetricDifference([r]) }.accessibilityIdentifier("plan-bell-\(r)") } }
            }
            PlanField(name: "Share of the final mark in percent (optional)", limit: 6, text: $weight, isNumber: true)
            if !isNew, exam.date <= plan.today {
                SectionTitle(title: "My mark")
                HStack(spacing: Space.m) { PlanField(name: "Mark", limit: 9, text: $mark, isNumber: true); PlanField(name: "Out of", limit: 9, text: $full, isNumber: true) }
                PlanField(name: "Note", limit: 200, text: Binding { exam.markNote ?? "" } set: { exam.markNote = $0.isEmpty ? nil : $0 })
            }
            if let numbers { Text(numbers).type(.detail).foregroundStyle(Color.wrong) }
            if !isNew { PlanDelete { await plan.delete(first); await model.day.load() } }
        }
        .onChange(of: course?.id) { exam.topics = course?.id == first.courseID ? first.topics : [] }
        .task(id: course?.id) { topics = await plan.topics(of: course?.id) }
        .onDisappear { if isNew { var e = exam; e.course = course; e.courseID = course?.id; plan.examDraft = isSaved || exam.name.isEmpty ? nil : e } }
    }
    private func rung(_ m: Int) -> Text {
        if exam.kind == .homework { return Text("The evening before") }
        return switch m { case 43200: Text("30 days before"); case 10080: Text("7 days before"); case 1440: Text("1 day before"); default: Text("2 hours before") }
    }
}
