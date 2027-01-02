import SpectreloCore
import SwiftUI

extension Text {
    init(planMinutes m: Int) { self.init(Duration.seconds(m * 60), format: .units(allowed: [.hours, .minutes], width: .abbreviated)) }
    /// 1 is Monday.
    init(planWeekday w: Int) { self.init(plan: PlanDate.adding(w - 1, to: "2026-01-05"), .dateTime.weekday(.wide)) }
}

/// Runs something once, shows that it runs, and what went wrong.
struct PlanButton: View {
    let title: LocalizedStringResource
    var isMain = true, isOff = false
    let work: () async throws -> Void
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Button { isBusy = true; trouble = nil; Task { do { try await work() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } } label: { if isBusy { ProgressView().tint(isMain ? Color.onBrand : .brand) } else { Text(title) } }
                .buttonStyle(isMain ? MainButton() : MainButton(fill: .track, text: .ink)).disabled(isBusy || isOff)
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
    }
}

/// The student's plans, and the three ways to a new one. Stands at the foot of the study plan.
struct MyPlansPart: View {
    @Environment(AppModel.self) private var model
    @State private var past = false
    var body: some View {
        let plan = model.planner, all = (plan.cards ?? []).filter { !$0.isReady }, coming = all.filter(\.isComing).sorted { $0.end < $1.end }, over = all.filter { !$0.isComing }, ready = plan.ready?.mine ?? []
        SectionTitle(title: "My plans")
        if !coming.isEmpty || !ready.isEmpty {
            VStack(spacing: 0) {
                ForEach(coming) { c in card(c); if c.id != coming.last?.id || !ready.isEmpty { RowLine(inset: Space.l) } }
                ForEach(ready) { r in
                    NavigationLink(value: PlanPlace.readyPlan(r.id)) { PlanProgressRow(name: r.name, part: r.part, line: ReadyRow.line(r)) }.buttonStyle(.plain).accessibilityIdentifier("plan-ready-\(r.id)")
                    if r.id != ready.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
        VStack(spacing: 0) {
            NavigationLink(value: PlanPlace.goal) { LinkRow(symbol: "sparkles", subject: .chemistry, title: "Plan with AI") { Text("Say what you want to learn and by when") } }.accessibilityIdentifier("plan-goal")
            RowLine(inset: 72)
            NavigationLink(value: PlanPlace.new) { LinkRow(symbol: "calendar.badge.plus", subject: .physics, title: "Plan for an exam") { Text("Your topics, shared over the days you have") } }.accessibilityIdentifier("plan-new")
            RowLine(inset: 72)
            if hscFirst { hsc; RowLine(inset: 72) }
            NavigationLink(value: PlanPlace.ready) { LinkRow(symbol: "sparkles.rectangle.stack", subject: .maths, title: "Ready study plans") { Text("Plans we made, for you to follow") } }.accessibilityIdentifier("plan-ready")
        }
        .buttonStyle(.plain).rows()
        if !over.isEmpty {
            Button { withAnimation(Motion.settle) { past.toggle() } } label: { Text("Finished plans: \(over.count)").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityValue(past ? Text("Open") : Text("Closed"))
            if past { VStack(spacing: 0) { ForEach(over) { c in card(c); if c.id != over.last?.id { RowLine(inset: Space.l) } } }.rows() }
        }
        if model.planner.cards != nil { OtherDoors() }
    }
    /// In front for who sits the HSC, and for whoever has a plan for it.
    private var hscFirst: Bool { LearningModel.shared.isInFront("hsc_planner") || model.planner.hscPlan != nil }
    private var hsc: some View { NavigationLink(value: PlanPlace.hsc) { LinkRow(symbol: "books.vertical", subject: .biology, title: "HSC planner") { Text("Choose chapters and hours, get a plan for each day") } }.accessibilityIdentifier("plan-hsc") }
    private func card(_ c: PlanCard) -> some View {
        NavigationLink(value: c.isHsc && c.id == model.planner.hscPlan?.id ? PlanPlace.hsc : .plan(c.id)) {
            PlanProgressRow(name: c.name, part: c.tasks == 0 ? 0 : Double(c.done) / Double(c.tasks), line: Text("\(Text("\(c.done) of \(c.tasks) done")) · \(Text(plan: c.end, .dateTime.day().month(.abbreviated)))"))
        }
        .buttonStyle(.plain).accessibilityIdentifier("plan-card-\(c.id)")
    }
}
struct PlanProgressRow: View {
    let name: String, part: Double, line: Text
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) { Text(verbatim: name).type(.headline).foregroundStyle(Color.ink); line.type(.detail, digits: true).foregroundStyle(Color.muted); ProgressLine(part: part) }.multilineTextAlignment(.leading)
            Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// A plan that stands in the student's days: how far it is, what was missed, every day with its sessions.
struct SavedPlanPage: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var preview: PlanPreview?
    @State private var renames = false
    @State private var adjusts = false
    @State private var name = ""
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let plan = model.planner, p = plan.saved[id]
        SmallPage(title: p.map { TypeStyle.own($0.name) } ?? "Study plan", line: p.map { p in p.end < plan.today ? Text("Ended \(Text(plan: p.end, .dateTime.day().month(.wide)))") : p.kind == "exam" ? Text("Exam on \(Text(plan: p.end, .dateTime.weekday(.wide).day().month(.wide)))") : Text("Until \(Text(plan: p.end, .dateTime.day().month(.wide)))") } ?? Text(verbatim: "")) {
            PlanStatus()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let p {
                PlanHead(plan: p)
                if p.missed > 0, p.suggestsReplan { missed(p) }
                PlanDays(plan: p)
            } else if let t = plan.trouble { Button { Task { await plan.loadSaved(id) } } label: { Text("Try again") }.buttonStyle(MainButton()).accessibilityHint(Text(verbatim: t.step)) } else { WaitingRows() }
        }
        .toolbar {
            if let p {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button { name = p.name; renames = true } label: { Label("Change the name", systemImage: "pencil") }
                        if p.kind == "goal", p.end >= plan.today { Button { adjusts = true } label: { Label("Change it with AI", systemImage: "sparkles") }.accessibilityIdentifier("plan-adjust") }
                        Button { PlanPaper.print(p, language: model.language, isDone: { plan.isDone($0.id, $0.isDone) }) } label: { Label("Print", systemImage: "printer") }.accessibilityIdentifier("plan-print")
                        Button(role: .destructive) { asks = true } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More for \(p.name)")).accessibilityIdentifier("plan-menu")
                }
            }
        }
        .alert(Text("Change the name"), isPresented: $renames) {
            TextField(text: $name) { Text("Name") }; Button("Cancel", role: .cancel) {}
            Button("Save") { let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)); if !n.isEmpty { act { try await plan.rename(id, to: n) } } }
        }
        .confirmationDialog(Text("Delete this plan?"), isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { act { try await plan.delete(plan: id); await model.day.load(); dismiss() } } } message: { Text("Its unfinished sessions leave your days too. What you finished stays.") }
        .sheet(item: $preview) { v in ReplanSheet(id: id, preview: v) { try await plan.replan(id, refined: $0); await model.day.load() } }
        .sheet(isPresented: $adjusts) { AdjustPlanSheet(id: id, missed: p?.missed ?? 0) }
        .refreshable { await model.day.load(); await plan.loadSaved(id) }
        .task(id: plan.changes) { await plan.loadSaved(id) }
    }
    private func act(_ work: @escaping () async throws -> Void) { trouble = nil; Task { do { try await work() } catch { trouble = SignInTrouble(error, google: false) } } }
    private func missed(_ p: PlanSaved) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Sessions you missed: \(p.missed)").type(.headline).foregroundStyle(Color.ink)
            Text(p.canCatchUp ? "That is fine. Move only these to the coming days, or plan everything that is left again." : "That is fine. Plan what is left again over the days you still have.").type(.body).foregroundStyle(Color.muted)
            if p.canCatchUp { PlanButton(title: "Move what I missed") { try await model.planner.catchUp(id); await model.day.load() }.accessibilityIdentifier("plan-catch-up") }
            if p.kind == "goal" { Button { adjusts = true } label: { Text("Change it with AI") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("plan-adjust-missed") }
            if p.kind != "goal" { PlanButton(title: "Plan again from today", isMain: !p.canCatchUp) { await model.day.load(); preview = try await model.planner.replanPreview(id) }.accessibilityIdentifier("plan-replan") }
        }
        .card()
    }
}
extension PlanPreview: @retroactive Identifiable { public var id: String { plan.start + plan.examDate } }

struct PlanHead: View {
    let plan: PlanSaved
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) { Text(plan.part, format: .percent.precision(.fractionLength(0))).type(.title, digits: true).foregroundStyle(Color.ink); Spacer(); Text("\(plan.done) of \(plan.tasks.count) done").type(.detail, digits: true).foregroundStyle(Color.muted) }
            ProgressLine(part: plan.part)
        }
        .card()
    }
}

/// The days of a saved plan. From today on they stand open; what is over is behind one press.
struct PlanDays: View {
    let plan: PlanSaved
    @Environment(AppModel.self) private var model
    @State private var earlier = false
    @State private var count = 7
    var body: some View {
        let today = model.planner.today, all = plan.byDay, coming = all.filter { $0.day >= today }, over = all.filter { $0.day < today }
        if all.isEmpty { PlanEmpty(title: "Nothing planned", line: "This plan has no sessions left in your days.") }
        ForEach(coming.prefix(count), id: \.day) { d in PlanOneDay(plan: plan, day: d.day, rows: d.rows, today: today) }
        if coming.count > count { more(Text("Show more days")) { count += 14 } }
        if !over.isEmpty {
            more(earlier ? Text("Show less") : Text("Earlier days: \(over.count)")) { earlier.toggle() }.accessibilityIdentifier("plan-earlier")
            if earlier { ForEach(over.reversed(), id: \.day) { d in PlanOneDay(plan: plan, day: d.day, rows: d.rows, today: today) } }
        }
    }
    private func more(_ t: Text, _ act: @escaping () -> Void) -> some View { Button { withAnimation(Motion.settle) { act() } } label: { t.type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
}
private struct PlanOneDay: View {
    let plan: PlanSaved, day: String, rows: [PlanSaved.Row], today: String
    @Environment(AppModel.self) private var model
    var body: some View {
        let planner = model.planner, open = rows.filter { !planner.isDone($0.id, $0.isDone) }
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                (day == today ? Text("Today, \(Text(plan: day, .dateTime.day().month(.wide)))") : Text(plan: day, .dateTime.weekday(.wide).day().month(.wide))).type(.heading).foregroundStyle(day == today ? Color.brand : .ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Text(planMinutes: rows.reduce(0) { $0 + ($1.minutes ?? 0) }).type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            VStack(spacing: 0) {
                ForEach(rows) { r in
                    let b = plan.block(of: r)
                    PlanTaskRow(task: task(r), today: today)
                    if let b { PlanWhy(block: b, topic: r.title) }
                    if r.id != rows.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
            if open.count > 1, day <= today { Button { for r in open { planner.tick(r.id, true) } } label: { Label("Mark the whole day as done", systemImage: "checkmark.circle").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
        }
        .padding(.top, Space.s)
    }
    private func task(_ r: PlanSaved.Row) -> PlanTask { var t = PlanTask(id: r.id, title: r.title, due: r.due); t.minutes = r.minutes; t.isDone = model.planner.isDone(r.id, r.isDone); t.course = plan.courses.first { $0.id == r.course }; return t }
}

/// "Why?" opens the rule's own words; words of the AI are marked as such.
struct PlanWhy: View {
    let block: PlanBlock, topic: String
    @State private var isOpen = false
    var body: some View {
        if let words {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(Motion.quick) { isOpen.toggle() } } label: { Label("Why?", systemImage: isOpen ? "chevron.up" : "chevron.down").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Why \(topic)?"))
                if isOpen { words.type(.detail).foregroundStyle(Color.muted).padding(.bottom, Space.m) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.trailing, Space.l).safeAreaInset(edge: .leading, spacing: 0) { Color.clear.frame(width: 56, height: 1) }
        }
    }
    private var words: Text? {
        if let t = block.reasonText, !t.isEmpty { return block.isAI ? Text("AI: \(t)") : Text(verbatim: t) }
        guard let r = block.reason else { return nil }
        func n(_ k: String) -> Int { Int((r.numbers[k] ?? 0).rounded()) }
        return switch r.key {
        case "review_day": Text("The last day: a short review of your topics.")
        case "not_covered": Text("Not covered yet, so it starts with reading.")
        case "due_reviews": Text("Reviews are due on this topic: \(n("count"))")
        case "untested": Text("Not practised yet. It counts as half known until you have answers.")
        case "few_answers": Text("Only \(n("n")) of \(n("min")) answers needed to judge, so it gets steady practice.")
        case "weak": Text("\(n("accuracy"))% right on the first try: one of your weaker topics, so it gets more time.")
        case "doubts": Text("Questions you marked as important are still open here: \(n("count"))")
        case "strong_refresh": Text("Strong at \(n("accuracy"))%: a short look keeps it fresh.")
        case "practice": Text("Practice to lift your \(n("accuracy"))%.")
        case "extra_practice": Text("Its planned work is done, so this is extra practice.")
        case "hsc": Text("Your HSC plan gives this chapter \(n("hours")) hours in all, by its length and importance.")
        default: nil
        }
    }
}

private struct ReplanSheet: View {
    let id: String, preview: PlanPreview, work: (PlanDraft?) async throws -> Void
    @State private var refined: PlanDraft?
    var body: some View {
        PlanSheet(title: "Plan again from today", save: "Use this plan", canSave: preview.plan.tasks > 0, isChanged: refined != nil, work: { try await work(refined) }) {
            Text("Unfinished sessions from today on: \(preview.removes ?? 0). New ones in their place: \(preview.adds ?? preview.plan.tasks).").type(.body)
            Text("What is done stays. Replaced sessions go to the trash.").type(.detail).foregroundStyle(Color.muted)
            RefinePart(plan: id, refined: $refined)
            PlanDraftView(draft: refined ?? preview.plan)
        }
    }
}

// MARK: A new plan

/// Step 1: for which exam, or for which subjects and how long.
struct NewPlanPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var plan = model.planner
        let exams = (plan.ahead ?? []).filter { $0.kind.isSat && $0.date > plan.today }, own = plan.inputs.exam == nil, subjects = (plan.courses ?? []).filter { !$0.isArchived }
        SmallPage(title: "What are you planning for?", line: Text("Step \(1) of 4")) {
            PlanStatus()
            ForEach(exams) { e in
                Button { withAnimation(Motion.quick) { plan.inputs.exam = e.id } } label: { PlanPick(isOn: plan.inputs.exam == e.id) { PlanExamRow(exam: e, today: plan.today, showsDay: true) } }.buttonStyle(PressStyle()).accessibilityAddTraits(plan.inputs.exam == e.id ? .isSelected : []).accessibilityIdentifier("plan-for-\(e.id)")
            }
            if !exams.isEmpty { Button { withAnimation(Motion.quick) { plan.inputs.exam = nil } } label: { PlanPick(isOn: own) { Text("Plan my subjects").type(.headline).foregroundStyle(Color.ink).padding(Space.l).frame(maxWidth: .infinity, alignment: .leading) } }.buttonStyle(PressStyle()).accessibilityAddTraits(own ? .isSelected : []).accessibilityIdentifier("plan-for-subjects") }
            if own {
                if subjects.isEmpty, plan.courses != nil { PlanEmpty(title: "You have no subjects yet", line: "The planner shares your time over the topics of your subjects. Your HSC chapters have a planner of their own.") }
                SectionTitle(title: "Subjects in this plan")
                FlowRow(spacing: Space.s) { ForEach(subjects) { c in Choice(text: Text(verbatim: c.name), isOn: plan.inputs.courses.contains(c.id)) { if let i = plan.inputs.courses.firstIndex(of: c.id) { plan.inputs.courses.remove(at: i) } else if plan.inputs.courses.count < 20 { plan.inputs.courses.append(c.id) } }.accessibilityIdentifier("plan-course-\(c.id)") } }
                PlanField(name: "Name (optional)", limit: 160, text: $plan.inputs.name)
                VStack(spacing: Space.s) {
                    Toggle(isOn: Binding { plan.inputs.date != nil } set: { plan.inputs.date = $0 ? PlanDate.adding(28, to: plan.today) : nil }) { Text("There is an exam on a day").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                    if let date = Binding($plan.inputs.date) { DatePicker(selection: Binding(planDay: date), in: PlanDate.date(PlanDate.adding(1, to: plan.today))!..., displayedComponents: .date) { Text("Date").type(.body) }.planClock() }
                    else { Stepper(value: $plan.inputs.weeks, in: 1...12) { Text("Weeks: \(plan.inputs.weeks)").type(.body, digits: true) }.frame(minHeight: Size.tap) }
                }
                .card()
            }
        }
        .foot { NavigationLink(value: PlanPlace.newTopics) { Text("Next") }.buttonStyle(MainButton()).disabled(own && plan.inputs.courses.isEmpty).accessibilityIdentifier("plan-next") }
        .task { await plan.loadAhead(); await plan.loadCourses() }
    }
}
struct PlanPick<Row: View>: View {
    let isOn: Bool
    @ViewBuilder let row: Row
    var body: some View { HStack(spacing: 0) { row; Image(systemName: isOn ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isOn ? Color.brand : .muted).padding(.trailing, Space.l).accessibilityHidden(true) }.rows().contentShape(.rect) }
}

/// Step 2: which topics, how important, in which order.
struct NewPlanTopics: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var plan = model.planner
        let facts = Dictionary((plan.syllabus?.topics ?? []).map { ($0.id, $0) }) { $1 }, on = plan.inputs.topics.count(where: \.isOn)
        SmallPage(title: "What is on the syllabus?", line: Text("Step \(2) of 4")) {
            if let t = plan.trouble { TroubleCard(trouble: t) { Task { await plan.loadSyllabus() } } }
            else if plan.syllabus == nil { WaitingRows() }
            else if plan.inputs.topics.isEmpty { PlanEmpty(title: "No topics here yet", line: "Add topics to the subject first, then the planner can share your time over them.") }
            else {
                PlanLine(name: "Which come first?") { Picker(selection: $plan.inputs.order) { Text("Weakest first").tag(PlanInputs.Order.need); Text("As in the book").tag(PlanInputs.Order.book); Text("My order").tag(PlanInputs.Order.mine) } label: { Text("Which come first?") } }.card()
                HStack { Text("\(on) of \(plan.inputs.topics.count) chosen").type(.detail, digits: true).foregroundStyle(Color.muted); Spacer(); let all = on == plan.inputs.topics.count; Button { for i in plan.inputs.topics.indices { plan.inputs.topics[i].isOn = !all } } label: { (all ? Text("Clear") : Text("Choose all")).type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                VStack(spacing: 0) {
                    ForEach($plan.inputs.topics) { $t in
                        NewPlanTopicRow(topic: $t, fact: facts[t.id], place: plan.inputs.order == .mine ? plan.inputs.topics.firstIndex { $0.id == t.id } : nil, count: plan.inputs.topics.count) { by in withAnimation(Motion.settle) { plan.inputs.move(t.id, by: by) } }
                        if t.id != plan.inputs.topics.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
                Text("High gets about twice the time, low about half. Weak and new topics get more by themselves.").type(.detail).foregroundStyle(Color.muted)
                if on > 200 { Text("A plan holds up to 200 topics. Take some out.").type(.detail).foregroundStyle(Color.wrong) }
            }
        }
        .foot { NavigationLink(value: PlanPlace.newHours) { Text("Next") }.buttonStyle(MainButton()).disabled(on == 0 || on > 200).accessibilityIdentifier("plan-next") }
        .task { if plan.syllabus == nil || plan.inputs.topics.isEmpty { await plan.loadSyllabus() } }
    }
}
private struct NewPlanTopicRow: View {
    @Binding var topic: PlanInputs.Topic
    let fact: PlanSyllabus.Topic?, place: Int?, count: Int, move: (Int) -> Void
    var body: some View {
        HStack(spacing: Space.s) {
            Button { topic.isOn.toggle() } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: topic.isOn ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(topic.isOn ? Color.brand : .muted)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: fact?.name ?? "").type(.headline).foregroundStyle(Color.ink)
                        if let f = fact { (f.accuracy.map { Text("\(Text($0, format: .percent.precision(.fractionLength(0)))) right") } ?? (f.attempts == 0 ? Text("Not practised yet") : Text("Too few answers to judge"))).type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(topic.isOn ? .isSelected : []).accessibilityIdentifier("plan-topic-\(topic.id)")
            if let place {
                Button { move(-1) } label: { Image(systemName: "arrow.up").frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.disabled(place == 0).accessibilityLabel(Text("Move up"))
                Button { move(1) } label: { Image(systemName: "arrow.down").frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.disabled(place == count - 1).accessibilityLabel(Text("Move down"))
            } else if topic.isOn {
                Picker(selection: $topic.weight) { Text("Low").tag(0.5); Text("Normal").tag(1.0); Text("High").tag(2.0) } label: { Text("Importance") }.accessibilityLabel(Text("Importance"))
            }
        }
        .buttonStyle(.plain).foregroundStyle(Color.brand).padding(.horizontal, Space.l)
    }
}

/// Step 3: the hours of a usual week.
struct NewPlanHours: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        @Bindable var plan = model.planner
        let first = model.saved?.user.weekStart ?? 1
        SmallPage(title: "How much time can you study?", line: Text("Step \(3) of 4")) {
            Text("Classes, tasks and other exams already in your days are taken off by themselves. The last day is kept for review.").type(.body).foregroundStyle(Color.muted)
            WeekHours(hours: $plan.inputs.hours, first: first)
        }
        .foot { NavigationLink(value: PlanPlace.newPreview) { Text("See my plan") }.buttonStyle(MainButton()).disabled(plan.inputs.weekHours == 0).accessibilityIdentifier("plan-next") }
    }
}

/// Step 4: the plan before it is kept, and what can be done about too little time.
struct NewPlanPreview: View {
    @Environment(AppModel.self) private var model
    @State private var shown: PlanPreview?
    @State private var refined: PlanDraft?
    @State private var trouble: SignInTrouble?
    @State private var saved: PlanSaved?
    var body: some View {
        let plan = model.planner
        SmallPage(title: saved == nil ? "Your plan" : "Your plan is ready", line: saved == nil ? Text("Step \(4) of 4") : Text("It stands in your days now.")) {
            if let saved {
                Label { Text("Sessions added to your days: \(saved.tasks.count)") } icon: { Image(systemName: "checkmark.circle.fill") }.type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("plan-made")
                NavigationLink(value: PlanPlace.plan(saved.id)) { Text("Open the plan") }.buttonStyle(MainButton()).accessibilityIdentifier("plan-open-made")
            } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
            else if let p = shown?.plan {
                if let s = p.short { ShortCard(short: s, topics: p.topics) { change in var i = plan.inputs; change(&i); plan.inputs = i } }
                if p.tasks > 0 { RefinePart(plan: nil, refined: $refined).id(plan.inputs) }
                PlanDraftView(draft: refined ?? p)
            } else { WaitingRows() }
        }
        .foot {
            if saved == nil { PlanButton(title: "Put it in my days", isOff: (shown?.plan.tasks ?? 0) == 0) { let s = try await plan.savePlan(refined: refined); withAnimation(Motion.settle) { saved = s }; await model.day.load() }.accessibilityIdentifier("plan-keep") }
        }
        .task(id: plan.inputs) { if saved == nil { await load() } }
    }
    private func load() async { trouble = nil; refined = nil; do { let v = try await model.planner.preview(); withAnimation(Motion.settle) { shown = v } } catch { trouble = SignInTrouble(error, google: false) } }
}
private struct ShortCard: View {
    let short: PlanShort, topics: [PlanTopicRef], change: ((inout PlanInputs) -> Void) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("About \(Text(planMinutes: short.missing)) short").type(.headline).foregroundStyle(Color.ink)
            Text("The time you have does not cover everything. Choose a way out, or keep the plan as it is.").type(.body).foregroundStyle(Color.muted)
            if let m = short.everyDay { way(Text("\(Text(planMinutes: m)) more every day")) { $0.add(minutes: m, on: nil) } }
            ForEach(short.onDays.prefix(2), id: \.weekday) { d in way(Text("\(Text(planMinutes: d.minutes)) more on each \(Text(planWeekday: d.weekday))")) { $0.add(minutes: d.minutes, on: d.weekday) } }
            if !short.drop.isEmpty {
                let names = short.drop.compactMap { id in topics.first { $0.id == id }?.name }.joined(separator: ", ")
                way(Text("Leave out \(names)")) { i in for k in i.topics.indices where short.drop.contains(i.topics[k].id) { i.topics[k].isOn = false } }
                if !short.dropIsEnough { Text("Leaving topics out does not close the whole gap.").type(.detail).foregroundStyle(Color.muted) }
            }
            if let e = short.earlier { way(Text("Start on \(Text(plan: e, .dateTime.day().month(.wide)))")) { $0.start = e } }
        }
        .card()
    }
    private func way(_ t: Text, _ c: @escaping (inout PlanInputs) -> Void) -> some View { Button { change(c) } label: { t.type(.headline).foregroundStyle(Color.brand).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain) }
}
/// The days of a plan that is not kept yet, a week at first.
struct PlanDraftDays: View {
    let days: [PlanDayBlocks], topics: [PlanTopicRef]
    @State private var count = 7
    var body: some View {
        let names = Dictionary(topics.map { ($0.id, $0.name) }) { $1 }
        let days = self.days.filter { !$0.blocks.isEmpty }
        ForEach(days.prefix(count)) { d in
            VStack(alignment: .leading, spacing: Space.s) {
                HStack(alignment: .firstTextBaseline) { Text(plan: d.date, .dateTime.weekday(.wide).day().month(.wide)).type(.headline).foregroundStyle(Color.ink); Spacer(); Text(planMinutes: d.minutes).type(.detail, digits: true).foregroundStyle(Color.muted) }.accessibilityElement(children: .combine)
                if d.isReview { Text("Review day").type(.detail).foregroundStyle(Color.brand) }
                ForEach(Array(d.blocks.enumerated()), id: \.offset) { _, b in HStack(alignment: .firstTextBaseline) { Text("\(Text(PlanDraftView.activity(b.activity))): \(b.words ?? names[b.topic] ?? "")").type(.body).foregroundStyle(Color.ink); Spacer(minLength: Space.m); Text(planMinutes: b.minutes).type(.detail, digits: true).foregroundStyle(Color.muted) }.accessibilityElement(children: .combine)
                    if b.isAI, let r = b.reasonText, !r.isEmpty { Text("AI: \(r)").type(.detail).foregroundStyle(Color.muted) }
                }
            }
            .card()
        }
        if days.count > count { Button { withAnimation(Motion.settle) { count += 14 } } label: { Text("Show more days").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
    }
}
struct PlanDraftView: View {
    let draft: PlanDraft
    var body: some View {
        HStack(spacing: Space.l) { number(Text("Planned"), draft.planned); number(Text("Needed"), draft.needed); VStack(alignment: .leading, spacing: 0) { Text("Sessions").type(.detail).foregroundStyle(Color.muted); Text(draft.tasks, format: .number).type(.heading, digits: true).foregroundStyle(Color.ink) } }.card()
        ForEach(draft.warnings, id: \.self) { w in if let t = Self.warning(w) { Label { Text(t) } icon: { Image(systemName: "info.circle") }.type(.detail).foregroundStyle(Color.muted) } }
        PlanDraftDays(days: draft.days, topics: draft.topics)
    }
    private func number(_ name: Text, _ m: Int) -> some View { VStack(alignment: .leading, spacing: 0) { name.type(.detail).foregroundStyle(Color.muted); Text(planMinutes: m).type(.heading, digits: true).foregroundStyle(Color.ink) } }
    static func activity(_ a: String) -> LocalizedStringResource { switch a { case "practice": "Practise"; case "review": "Review"; case "mock": "Mock test"; default: "Read" } }
    static func warning(_ w: String) -> LocalizedStringResource? {
        switch w {
        case "exam_passed": "This exam has passed."
        case "exam_today": "Your exam is today, so there is nothing left to plan. Good luck!"
        case "range_capped": "The plan covers the last 120 days before the exam."
        case "no_topics": "Go back and choose at least one topic."
        case "no_hours": "No day has free time yet. Add some hours, or look at what already stands in your days."
        case "all_strong": "You do well on every topic, so the plan keeps short refreshers."
        case "spare_time": "You have more time than this needs, so each day is lighter."
        default: nil
        }
    }
}
