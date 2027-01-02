import SpectreloCore
import SwiftUI

/// The hours of a usual week, one weekday under the other. They can be kept, so the next plan begins with them.
struct WeekHours: View {
    @Binding var hours: [Int: Double]
    let first: Int
    @Environment(AppModel.self) private var model
    @State private var kept: [Int: Double]?
    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<7, id: \.self) { i in
                day((first - 1 + i) % 7 + 1)
                if i < 6 { RowLine(inset: Space.l) }
            }
        }
        .rows()
        Text("In a week: \(Text(planMinutes: Int(hours.values.reduce(0, +) * 60)))").type(.headline, digits: true).foregroundStyle(Color.ink)
        if let kept, kept == hours {
            Label("Kept as your study week", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right).accessibilityIdentifier("hours-kept")
        } else {
            PlanButton(title: "Remember these hours", isMain: false, isOff: hours.isEmpty) {
                let now = hours
                try await model.planner.keep(week: now)
                withAnimation(Motion.quick) { kept = now }
            }
            .accessibilityIdentifier("hours-keep")
        }
    }
    private func day(_ w: Int) -> some View {
        let h = hours[w] ?? 0
        return Stepper {
            HStack {
                Text(planWeekday: w).type(.body)
                Spacer()
                (h == 0 ? Text("Free day") : Text(planMinutes: Int(h * 60))).type(.headline, digits: true).foregroundStyle(h == 0 ? Color.muted : .ink)
            }
        } onIncrement: {
            hours[w] = PlanInputs.clamp(h + 0.5)
        } onDecrement: {
            hours[w] = PlanInputs.clamp(h - 0.5)
        }
        .padding(.horizontal, Space.l).frame(minHeight: Size.row).accessibilityIdentifier("plan-hours-\(w)")
    }
}

/// AI looks over the minutes of a plan and says why. The usual plan stays one press away.
struct RefinePart: View {
    /// A running plan; nil: the new one that is being made.
    let plan: String?
    @Binding var refined: PlanDraft?
    @Environment(AppModel.self) private var model
    @State private var round = 0
    var body: some View {
        AIAsk(title: "Improve with AI", id: "plan-refine", line: Text("AI adjusts the minutes and gives a reason. It gets only numbers: no topic names, notes or files.")) { [plan] _, _, _ in
            let r: RefinedPlan
            if let plan { r = try await model.planner.refined(plan) } else { r = try await model.planner.refined() }
            withAnimation(Motion.settle) { refined = r.isBetter ? r.preview.plan : nil }
            return r.isBetter
        } shown: { isBetter, again in
            VStack(alignment: .leading, spacing: Space.s) {
                if isBetter {
                    Text("AI changed the plan below. Each change says why.").type(.headline).foregroundStyle(Color.ink).accessibilityIdentifier("plan-refined")
                    Text("Written by AI. It can be wrong: check it in your books.").type(.caption).foregroundStyle(Color.muted)
                    Button { withAnimation(Motion.settle) { refined = nil; round += 1 } } label: { Text("Back to the usual plan").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("plan-usual")
                } else {
                    Text("The AI's answer could not be used, so this is still the usual plan.").type(.body).foregroundStyle(Color.muted)
                    again
                }
            }
            .card()
        }
        .id(round)
    }
}

/// "Plan with AI": what to learn, by when, how many hours; then the days, and only a press keeps them.
struct GoalPlanPage: View {
    private struct Made: Sendable { let wish: GoalWish, days: GoalDays }
    @Environment(AppModel.self) private var model
    @State private var files: [AskFile] = []
    @State private var saved: PlanSaved?
    var body: some View {
        @Bindable var plan = model.planner
        SmallPage(title: saved == nil ? "Plan with AI" : "Your plan is ready", line: saved == nil ? Text("You see the plan before anything is kept.") : Text("It stands in your days now.")) {
            if let saved {
                Label { Text("Sessions added to your days: \(saved.tasks.count)") } icon: { Image(systemName: "checkmark.circle.fill") }.type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("plan-made")
                NavigationLink(value: PlanPlace.plan(saved.id)) { Text("Open the plan") }.buttonStyle(MainButton()).accessibilityIdentifier("plan-open-made")
            } else {
                PlanField(name: "What do you want to learn?", limit: 1000, text: $plan.goal.goal, isLong: true).accessibilityIdentifier("goal-words")
                until
                SectionTitle(title: "How long can you study each day?")
                WeekHours(hours: $plan.goal.hours, first: model.saved?.user.weekStart ?? 1)
                subjects
                titles
                ask
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            if plan.goal.end == nil { plan.goal.end = PlanDate.adding(14, to: plan.today) }
            await plan.loadGoalHours()
            await plan.loadCourses()
            files = (try? await model.ai { try await $0.askFiles(token: $1) }) ?? []
        }
    }
    @ViewBuilder private var until: some View {
        @Bindable var plan = model.planner
        if let end = Binding($plan.goal.end), let from = PlanDate.date(PlanDate.adding(1, to: plan.today)), let to = PlanDate.date(PlanDate.adding(GoalWish.mostDays, to: plan.today)) {
            VStack(alignment: .leading, spacing: Space.xs) {
                DatePicker(selection: Binding(planDay: end), in: from...to, displayedComponents: .date) { Text("By when?").type(.body) }.planClock().accessibilityIdentifier("goal-end")
                Text("At most \(GoalWish.mostDays) days ahead.").type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .card()
        }
    }
    @ViewBuilder private var subjects: some View {
        let plan = model.planner, all = (plan.courses ?? []).filter { !$0.isArchived }
        if !all.isEmpty {
            SectionTitle(title: "Your subjects (optional)")
            Text("Their topics and your results help AI. Up to \(GoalWish.most).").type(.detail, digits: true).foregroundStyle(Color.muted)
            FlowRow(spacing: Space.s) {
                ForEach(all) { c in Choice(text: Text(verbatim: c.name), isOn: plan.goal.courses.contains(c.id)) { plan.goal.courses = turned(c.id, in: plan.goal.courses) } }
            }
        }
    }
    @ViewBuilder private var titles: some View {
        let plan = model.planner
        if !files.isEmpty {
            SectionTitle(title: "Your files (optional)")
            Text("Only their titles are sent, not what is inside. Up to \(GoalWish.most).").type(.detail, digits: true).foregroundStyle(Color.muted)
            FlowRow(spacing: Space.s) {
                ForEach(files) { f in Choice(text: Text(verbatim: f.title), isOn: plan.goal.files.contains(f.id)) { plan.goal.files = turned(f.id, in: plan.goal.files) } }
            }
        }
    }
    private func turned(_ id: String, in all: [String]) -> [String] {
        if all.contains(id) { return all.filter { $0 != id } }
        return all.count < GoalWish.most ? all + [id] : all
    }
    @ViewBuilder private var ask: some View {
        let plan = model.planner, isReady = plan.goal.isReady(today: plan.today)
        AIAsk(title: "Build my plan", id: "goal-build", line: Text("AI gets what you wrote, the day, your hours, the chosen subjects with their topics and your results, and the titles of the chosen files.")) { _, _, _ in
            let wish = plan.goal
            return Made(wish: wish, days: try await plan.goalDays(wish))
        } shown: { made, again in
            GoalDaysView(days: made.days)
            if made.wish == plan.goal {
                PlanButton(title: "Put it in my days") {
                    let p = try await plan.saveGoal(made.wish, made.days)
                    withAnimation(Motion.settle) { saved = p }
                    await model.day.load()
                }
                .accessibilityIdentifier("goal-keep")
            } else {
                Text("You changed something above. Ask again, so the plan fits.").type(.body).foregroundStyle(Color.muted)
            }
            again
        }
        .disabled(!isReady).opacity(isReady ? 1 : 0.5)
        if !isReady { Text("Write what you want to learn, and give at least one day some time.").type(.detail).foregroundStyle(Color.muted) }
    }
}

/// What AI proposes: how much in all, then day by day.
private struct GoalDaysView: View {
    let days: GoalDays
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Sessions: \(days.sessions)").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("goal-sessions")
            Text("\(Text(planMinutes: days.minutes)) in all").type(.body, digits: true).foregroundStyle(Color.muted)
            AIFoot(feature: .planner, id: nil, answer: days.words, hasPages: false)
        }
        .card()
        PlanDraftDays(days: days.shown, topics: days.topics)
    }
}

/// The rest of a plan written anew from what was done and missed, with a word from the student.
struct AdjustPlanSheet: View {
    private struct Made: Sendable { let note: String, days: GoalDays }
    let id: String, missed: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var note = ""
    var body: some View {
        let plan = model.planner
        NavigationStack {
            SmallPage(title: "Change the rest of the plan", line: missed > 0 ? Text("Sessions you missed: \(missed)") : Text("You see the plan before anything is kept.")) {
                Text("AI writes the days from today anew, from what you did, what you missed and your weak topics. What is done stays.").type(.body).foregroundStyle(Color.muted)
                PlanField(name: "Anything AI should know? (optional)", limit: 500, text: $note, isLong: true).accessibilityIdentifier("adjust-note")
                AIAsk(title: "Write the days anew", id: "adjust-build", line: Text("AI gets your goal, this note, your hours, the sessions done and missed, your subjects with your results, and the titles of your files.")) { [id] _, _, _ in
                    let now = note.trimmingCharacters(in: .whitespacesAndNewlines)
                    return Made(note: now, days: try await plan.adjusted(id, note: now))
                } shown: { made, again in
                    Text("Unfinished sessions from today on: \(made.days.removes ?? 0). New ones in their place: \(made.days.adds ?? made.days.sessions).").type(.body, digits: true).foregroundStyle(Color.ink)
                    Text("What is done stays. Replaced sessions go to the trash.").type(.detail).foregroundStyle(Color.muted)
                    GoalDaysView(days: made.days)
                    PlanButton(title: "Use this plan") {
                        try await plan.saveAdjusted(id, note: made.note, made.days)
                        await model.day.load()
                        dismiss()
                    }
                    .accessibilityIdentifier("adjust-keep")
                    again
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")) } }
        }
    }
}

/// A plan on paper: every day with boxes to tick by pen, the ones already done ticked.
enum PlanPaper {
    static func print(_ p: PlanSaved, language: AppLanguage, isDone: (PlanSaved.Row) -> Bool) {
        let info = UIPrintInfo(dictionary: nil), paper = UISimpleTextPrintFormatter(attributedText: words(p, language: language, isDone: isDone)), press = UIPrintInteractionController.shared
        info.jobName = p.name
        info.outputType = .general
        paper.perPageContentInsets = UIEdgeInsets(top: 48, left: 48, bottom: 48, right: 48)
        press.printInfo = info
        press.printFormatter = paper
        press.present(animated: true)
    }
    static func words(_ p: PlanSaved, language: AppLanguage, isDone: (PlanSaved.Row) -> Bool) -> NSAttributedString {
        let out = NSMutableAttributedString(), line = NSMutableParagraphStyle()
        line.baseWritingDirection = language == .arabic ? .rightToLeft : .leftToRight
        line.alignment = .natural
        line.paragraphSpacing = 4
        func add(_ s: String, _ size: CGFloat, _ weight: String) { out.append(NSAttributedString(string: s + "\n", attributes: [.font: TypeStyle.font(size, weight), .paragraphStyle: line, .foregroundColor: UIColor.black])) }
        func date(_ d: String) -> String { var f = Date.FormatStyle(locale: language.locale).weekday(.wide).day().month(.wide); f.timeZone = .gmt; return PlanDate.date(d)?.formatted(f) ?? d }
        add(p.name, 20, "Bold")
        add(date(p.end) + (p.courses.isEmpty ? "" : " · " + p.courses.map(\.name).joined(separator: " · ")), 11, "Regular")
        for d in p.byDay {
            add("\n" + date(d.day), 13, "Bold")
            for r in d.rows {
                let time = r.minutes.map { " · " + Duration.seconds($0 * 60).formatted(.units(allowed: [.hours, .minutes], width: .abbreviated).locale(language.locale)) } ?? ""
                add((isDone(r) ? "☑ " : "☐ ") + r.title + time, 11, "Regular")
            }
        }
        add("\nSpectrelo", 9, "Regular")
        return out
    }
}
