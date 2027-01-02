import SpectreloCore
import SwiftUI

/// The lab part of a course: its classes, its experiments and the reports to hand in. Credits and grade are on Marks and GPA.
struct LabPage: View {
    let course: String, name: String
    @State private var classes = Loaded<[WeeklyClass]>()
    @State private var experiments = Loaded<[Hurdle]>()
    @State private var reports = Loaded<[SubjectMark]>()
    @State private var lesson: Lesson?
    @State private var experiment: Trial?
    @State private var report: SubjectDraft?
    @State private var gone: Gone?
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    private struct Lesson: Identifiable { let id = UUID(); let draft: WeeklyClassDraft }
    private struct Trial: Identifiable { let id = UUID(); let draft: HurdleDraft }

    var body: some View {
        SmallPage(title: "Lab", line: Text(verbatim: name)) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            SectionTitle(title: "Lab classes", isFirst: true)
            part(classes, nothing: "No lab class in your timetable yet. It can be for your group only, and every other week.") { c in
                Button { lesson = Lesson(draft: WeeklyClassDraft(c)) } label: { ThingRow(title: Text(verbatim: c.title), line: line(c)) }.accessibilityIdentifier("lab-class-\(c.id)")
            }
            Button { addClass() } label: { Label("Add lab class", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-lab-class")
            SectionTitle(title: "Experiments")
            part(experiments, nothing: "No experiments yet. Copy the list from your lab manual.") { row($0) }
            AddExperiments(course: course) { await loadExperiments() }
            SectionTitle(title: "Lab reports")
            part(reports, nothing: "No lab reports yet. Add one with its due date, and it also shows in your week.") { m in
                Button { report = SubjectDraft(m) } label: { ThingRow(title: Text(verbatim: m.name), line: day(m.date), figure: m.got.map { g in Text("\(Text(g, format: .number)) of \(Text(m.of ?? 0, format: .number))") }) }.accessibilityIdentifier("lab-report-\(m.id)")
            }
            Button { addReport(nil) } label: { Label("Add lab report", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-lab-report")
        }
        .modifier(TakeBack(gone: $gone) { g in act { try await $0.restore(g.id, in: g.list, token: $1) } })
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { LearningModel.shared.follow(model); await load() }
        .sheet(item: $lesson) { l in ClassForm(draft: l.draft) { _ in await loadClasses() } }
        .sheet(item: $experiment) { HurdleForm(draft: $0.draft, load: loadExperiments) }
        .sheet(item: $report) { d in DraftEditor(given: d) { await loadReports(); await LearningModel.shared.loadSubjects() } }
    }

    private func row(_ x: Hurdle) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                Button { act { try await $0.set(hurdle: x.id, x.state == .cleared ? .pending : .cleared, token: $1) } } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: x.state == .cleared ? "checkmark.circle.fill" : x.state == .retake ? "arrow.counterclockwise.circle" : "circle").font(.title2).foregroundStyle(x.state == .cleared ? Color.right : x.state == .retake ? Color.wrong : Color.muted)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: x.title).type(.headline).foregroundStyle(Color.ink)
                            HStack(spacing: Space.s) { if let d = x.state == .cleared ? x.cleared : x.due { day(d) }; if let s = x.score { Text(verbatim: s) }; if x.state == .retake { Text("To retake") } }.type(.caption).foregroundStyle(Color.muted)
                        }
                        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(minHeight: Size.row).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityAddTraits(x.state == .cleared ? .isSelected : []).accessibilityIdentifier("experiment-\(x.id)")
                RowDots(name: x.title, id: x.id) {
                    Button { addReport(x.title) } label: { Label("Add lab report", systemImage: "doc.text") }
                    if x.state != .retake { Button { act { try await $0.set(hurdle: x.id, .retake, token: $1) } } label: { Label("To retake", systemImage: "arrow.counterclockwise") } }
                    Button { experiment = Trial(draft: HurdleDraft(x)) } label: { Label("Edit", systemImage: "pencil") }
                    Button(role: .destructive) { act({ try await $0.delete(x.id, in: .milestones, token: $1) }) { withAnimation(Motion.quick) { gone = Gone(id: x.id, name: x.title, list: .milestones) } } } label: { Label("Delete", systemImage: "trash") }
                }
            }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.xs)
    }
    private func line(_ c: WeeklyClass) -> Text {
        // The fifth of January 2026 was a Monday.
        var all = [Text(plan: PlanDate.adding(c.weekday - 1, to: "2026-01-05"), .dateTime.weekday(.wide)), Text("\(Text(planTime: c.start)) – \(Text(planTime: c.end))")]
        if let g = c.group { all.append(Text("Group \(g)")) }
        if c.every > 1 { all.append(Text("Every other week")) }
        if let p = c.place { all.append(Text(verbatim: p)) }
        return all.dropFirst().reduce(all[0]) { Text("\($0) · \($1)") }
    }
    private func day(_ d: String) -> Text { Text(plan: d, .dateTime.day().month(.abbreviated).year()) }
    private func said(_ r: LocalizedStringResource) -> String { var r = r; r.locale = locale; return String(localized: r) }

    @ViewBuilder private func part<T: Identifiable & Equatable>(_ l: Loaded<[T]>, nothing: LocalizedStringResource, @ViewBuilder row: @escaping (T) -> some View) -> some View {
        if let all = l.value {
            if all.isEmpty { Text(nothing).type(.body).foregroundStyle(Color.muted) } else {
                VStack(spacing: 0) { ForEach(all) { t in row(t).buttonStyle(.plain); if t.id != all.last?.id { RowLine(inset: Space.l) } } }.rows()
            }
        } else if let t = l.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows(count: 1, hasPicture: false) }
    }

    private func addClass() {
        let today = model.planner.today
        var d = WeeklyClassDraft(weekday: PlanDate.weekday(today), from: today)
        d.title = String(said("\(name) lab").prefix(160)); d.course = course; d.kind = .lab; lesson = Lesson(draft: d)
    }
    private func addReport(_ of: String?) {
        var d = SubjectDraft(new: .mark, course: course, date: studyDay(.now, in: model.zone))
        d.type = "lab_report"; if let of { d.name = String(said("Report: \(of)").prefix(160)) }
        report = d
    }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: @escaping () -> Void = {}) {
        trouble = nil
        Task { do { try await LearningModel.shared.ask(work); await loadExperiments(); then() } catch { trouble = SignInTrouble(error, google: false) } }
    }
    private func load() async { async let a: Void = loadClasses(), b: Void = loadExperiments(), c: Void = loadReports(); _ = await (a, b, c) }
    private func loadClasses() async {
        let day = model.planner.today, course = course
        do { classes.take(try await model.planner.ask { try await $0.timetable(from: day, to: day, token: $1) }.classes.filter { $0.course == course && $0.kind == .lab }) } catch { classes.fail(error) }
    }
    private func loadExperiments() async { let course = course; do { experiments.take(try await LearningModel.shared.ask { try await $0.hurdles(of: course, token: $1) }.filter(\.isExperiment)) } catch { experiments.fail(error) } }
    private func loadReports() async { let course = course; do { reports.take(try await LearningModel.shared.ask { try await $0.marks(of: course, token: $1) }.filter { $0.type == "lab_report" }.sorted { $0.date < $1.date }) } catch { reports.fail(error) } }
}

/// One experiment on each line, so that a whole list can be pasted. What could not be saved stays in the box.
private struct AddExperiments: View {
    let course: String, saved: () async -> Void
    @State private var text = ""
    @State private var isBusy = false
    @State private var added = 0
    @State private var trouble: SignInTrouble?
    var body: some View {
        let lines = LabLines.read(text)
        VStack(alignment: .leading, spacing: Space.s) {
            WritingBox(title: "Add experiments", text: $text.limited(8000), lines: 2...8).accessibilityIdentifier("experiment-lines")
            Text("One experiment per line.").type(.detail).foregroundStyle(Color.muted)
            if added > 0, lines.isEmpty { Label { Text("\(added) experiments added") } icon: { Image(systemName: "checkmark") }.type(.detail).foregroundStyle(Color.right) }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { send(lines) } label: { if isBusy { ProgressView() } else { Text("Add") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isBusy || lines.isEmpty).accessibilityIdentifier("experiment-add")
        }
    }
    private func send(_ lines: [String]) {
        isBusy = true; trouble = nil; added = 0; let course = course
        Task {
            var done = 0
            do {
                for l in lines { var d = HurdleDraft(course: course); d.kind = Hurdle.experiment; d.title = l; let new = d; try await LearningModel.shared.ask { try await $0.save(hurdle: new, token: $1) }; done += 1 }
            } catch { trouble = SignInTrouble(error, google: false) }
            text = lines.dropFirst(done).joined(separator: "\n"); added = done; await saved(); isBusy = false
        }
    }
}
