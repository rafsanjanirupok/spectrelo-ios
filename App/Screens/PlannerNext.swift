import SpectreloCore
import SwiftUI

extension PlanStep.Kind {
    var title: Text {
        switch self {
        case .replan(_, let n): Text("Study sessions of your plan that slipped past: \(n)")
        case .deadline(_, let name, _, let d): switch d { case 0: Text("\(name) is due today"); case 1: Text("\(name) is due tomorrow"); case 2: Text("\(name) is due in 2 days"); default: Text("\(name) is due in 3 days") }
        case .review(let n, _): Text("Cards to review: \(n)")
        case .weakTopic(_, let t, _, let c, let n, _): Text("Practise \(t): \(c) of \(n) right")
        case .mistakes(let n, _): Text("Try again what you missed twice, questions: \(n)")
        case .unfinished(_, let d, let n, _): Text("Go on with your practice, \(d) of \(n) done")
        case .doubt(_, let t, _): Text("Clear up: “\(t)”")
        case .weakCourse(_, let c, let r, let n, _, _): Text("Practise \(c): \(PlanNumber.text(r)) of \(n) right")
        case .noQuestions(_, let c, _): Text("Add questions to \(c)")
        case .addCourse: Text("Add your first subject")
        case .practise: Text("Practise 10 questions")
        case .firstQuestions(_, let c): Text("Write your first questions for \(c)")
        }
    }
    var why: Text {
        switch self {
        case .replan: Text("They were due before today and are not ticked. Planning again spreads what is left over the days you still have.")
        case .deadline: Text("A little time on it today keeps it from becoming a last-night rush.")
        case .review(_, let old): old.map { Text("Review brings a question back just as you begin to forget it. The oldest was due \(Text($0, format: .relative(presentation: .named))).") } ?? Text("Review brings a question back just as you begin to forget it.")
        case .weakTopic(_, _, _, _, _, let d): Text("Of the topics with enough answers in the last \(d) days, this one is your weakest.")
        case .mistakes(_, let d): Text("You answered them wrong at least twice in the last \(d) days.")
        case .unfinished: Text("You stopped partway. Your answers so far are saved.")
        case .doubt(_, _, let d): Text("You marked it as important, and it has been open for \(d) days.")
        case .weakCourse(_, _, _, _, _, let p): Text("Your lowest first-try accuracy: \(Text(p, format: .percent.precision(.fractionLength(0)))).")
        case .noQuestions: Text("It has topics, but no questions to practise yet.")
        case .addCourse: Text("A subject holds your topics, questions and notes.")
        case .practise: Text("A short mixed practice keeps everything fresh.")
        case .firstQuestions: Text("Even 5 questions are enough to see your first accuracy.")
        }
    }
    /// A page of the planner, when the step leads to one.
    var place: PlanPlace? { switch self { case .replan(let p, _): .plan(p); case .deadline(_, _, let d, _): .planner(day: d); default: nil } }
}

/// For the home screen: the first step stands open, the others behind one press.
struct NextStepCard: View {
    @Environment(AppModel.self) private var model
    @State private var all = false
    var body: some View {
        let plan = model.planner
        Group {
            if let steps = plan.steps, let first = steps.first {
                SectionTitle(title: "Next step")
                VStack(alignment: .leading, spacing: 0) {
                    row(first, isFirst: true)
                    if all { ForEach(steps.dropFirst()) { s in RowLine(inset: Space.l); row(s, isFirst: false) } }
                    if steps.count > 1 {
                        RowLine(inset: 0)
                        Button { withAnimation(Motion.settle) { all.toggle() } } label: { (all ? Text("Show less") : Text("Show \(steps.count - 1) more")).type(.detail).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("next-more")
                    }
                }
                .rows()
            } else if plan.steps == nil, let t = plan.stepTrouble { SectionTitle(title: "Next step"); TroubleCard(trouble: t) { Task { await plan.loadSteps() } } }
        }
        .task(id: "\(plan.round) \(plan.today) \(model.study.finished)") { await plan.loadSteps() }
    }
    @ViewBuilder private func row(_ s: PlanStep, isFirst: Bool) -> some View {
        let go = s.kind.place == nil ? model.planner.goes?(s.kind) : nil
        let words = VStack(alignment: .leading, spacing: Space.xs) { s.kind.title.type(.headline).foregroundStyle(Color.ink); s.kind.why.type(.detail).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
        Group {
            if let place = s.kind.place { NavigationLink(value: place) { line(words, goes: true) }.buttonStyle(.plain) }
            else if let go { Button(action: go) { line(words, goes: true) }.buttonStyle(.plain) }
            else { line(words, goes: false).accessibilityElement(children: .combine) }
        }
        .accessibilityIdentifier(isFirst ? "next-first" : "next-\(s.id)")
    }
    private func line(_ words: some View, goes: Bool) -> some View {
        HStack(spacing: Space.m) { words; if goes { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true) } }.padding(Space.l).frame(minHeight: Size.row).contentShape(.rect)
    }
}
