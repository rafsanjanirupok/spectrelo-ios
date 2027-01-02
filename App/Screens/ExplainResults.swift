import SpectreloCore
import SwiftUI

/// "Explain my results": what AI reads in the numbers of My analysis, and the numbers behind each sentence. It changes nothing.
struct ExplainResultsPage: View {
    let days: Int
    /// One subject only, by its id and name.
    var course: String?
    var name: String?
    @Environment(AppModel.self) private var model
    @State private var choice: AIChoice?
    @State private var isAsking = false
    @State private var reading: ResultsReading?
    @State private var trouble: AITrouble?
    /// Kept here, not handed to the stack: this page is reached from several places, and only Today's stack knows the way to practice.
    @State private var place: PracticePlace?
    var body: some View {
        SmallPage(title: "Explain my results", line: name.map { Text(verbatim: $0) } ?? Text("What AI reads in your last \(days) days, with the numbers behind each point.")) {
            if let trouble { Text(trouble.words).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("reading-trouble") }
            if let choice {
                if choice.standing != .ready { AIOff(choice: choice) { self.choice = $0 } }
                else if let r = reading { if r.isTooEarly { early(r) } else { read(r) } }
                else {
                    Text("AI gets your study numbers, the names of your subjects and topics, and the first words of questions you often miss. It does not get your name.").type(.body).foregroundStyle(Color.ink).card()
                    askButton("Explain my results")
                }
            } else if trouble == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
            else { Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
        }
        .navigationDestination(item: $place) { PracticePlaceView(place: $0) }
        .task { if choice == nil { await load() } }
    }

    @ViewBuilder private func askButton(_ title: LocalizedStringResource, fresh: Bool = false) -> some View {
        Button { ask(fresh: fresh) } label: { if isAsking { ProgressView().tint(Color.onBrand) } else { Text(title) } }.buttonStyle(MainButton()).disabled(isAsking).accessibilityIdentifier(fresh ? "reading-again" : "reading-ask")
        if let choice { AICost(choice: choice, wasSaved: false) }
    }
    private func early(_ r: ResultsReading) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Not enough answers yet").type(.headline).foregroundStyle(Color.ink)
            Text("Answers in the last \(days) days: \(r.answers). From \(r.needed) on there is something real to explain.").type(.body, digits: true).foregroundStyle(Color.muted)
        }
        .card().accessibilityElement(children: .combine).accessibilityIdentifier("reading-early")
    }
    @ViewBuilder private func read(_ r: ResultsReading) -> some View {
        if let s = r.summary { Text(verbatim: s).type(.body).foregroundStyle(Color.ink).textSelection(.enabled).card().accessibilityIdentifier("reading") }
        ForEach(Array(r.findings.enumerated()), id: \.offset) { i, f in
            VStack(alignment: .leading, spacing: Space.m) {
                Text(verbatim: f.text).type(.body).foregroundStyle(Color.ink).textSelection(.enabled)
                let behind = f.metrics.compactMap { r.metrics[$0] }
                if !behind.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Based on").type(.caption).foregroundStyle(Color.muted)
                        ForEach(Array(behind.enumerated()), id: \.offset) { _, m in MetricLine(metric: m) }
                    }
                }
                if let (next, words) = step(f, r) { Button { place = next } label: { words.type(.headline).foregroundStyle(Color.brand).multilineTextAlignment(.leading).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("reading-step-\(i)") }
            }
            .card().accessibilityElement(children: .contain).accessibilityIdentifier("finding-\(i)")
        }
        if let d = r.doubt { Text("How sure: \(Text(verbatim: d.alone))").type(.detail).foregroundStyle(Color.muted) }
        Text("This explanation cannot change your marks, answers or plans.").type(.caption).foregroundStyle(Color.muted)
        AIFoot(feature: .analysis, id: r.made.map { "\(course ?? "all"):\(days)d:\($0)" }, answer: r.words, hasPages: false)
        if !isAsking { Button { ask(fresh: true) } label: { Text("Ask again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("reading-again") } else { ProgressView() }
        if let choice { AICost(choice: choice, wasSaved: false) }
    }
    /// Reading and planning have no single place to lead to: the sentence itself says what to do.
    private func step(_ f: ResultsReading.Finding, _ r: ResultsReading) -> (PracticePlace, Text)? {
        switch f.step {
        case .practice:
            if let t = f.topic, let name = r.topics[t] { (.start(PracticeSetup(topics: [t])), Text("Practise \(Text(verbatim: name.alone))")) } else { (.home, Text("Start practice")) }
        case .review: (.review(beforeExam: false, anyway: false), Text("Start review"))
        case .read, .plan, nil: nil
        }
    }
    private func load() async { trouble = nil; do { choice = try await model.aiChoice() } catch { trouble = AITrouble(error) } }
    private func ask(fresh: Bool) {
        isAsking = true; trouble = nil; let d = days
        Task {
            do { let r = try await model.ai { try await $0.explainResults(days: d, course: course, fresh: fresh, token: $1) }; withAnimation(Motion.settle) { reading = r } } catch { trouble = AITrouble(error) }
            if let c = try? await model.aiChoice() { choice = c }
            isAsking = false
        }
    }
}

/// One number behind a sentence: its name and what it is.
private struct MetricLine: View {
    let metric: ResultsReading.Metric
    @Environment(\.locale) private var locale
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            name.foregroundStyle(Color.muted).multilineTextAlignment(.leading); Spacer(minLength: 0); value.foregroundStyle(Color.ink).multilineTextAlignment(.trailing)
        }
        .type(.detail, digits: true).accessibilityElement(children: .combine)
    }
    private var name: Text {
        let of = Text(verbatim: (metric.of ?? "").alone)
        return switch metric.key {
        case "accOverall": Text("Right at the first try, all subjects")
        case "recallSelf": Text("Remembered, by your own rating")
        case "activityDays": Text("Days with answers")
        case "courseAccuracy": Text("Right at the first try: \(of)")
        case "courseCoverage": Text("Topics practised: \(of)")
        case "dueBacklog": Text("Reviews due now")
        case "timeWeek": Text("Study time, last 7 days")
        case "doubtsOpen": Text("Open doubts")
        case "courseOther": Text("Repeats and flashcards: \(of)")
        case "pace_quick_right": Text("Quick and right: \(of)")
        case "pace_slow_right": Text("Slow but right: \(of)")
        case "pace_quick_wrong": Text("Quick but wrong: \(of)")
        case "pace_slow_wrong": Text("Slow and wrong: \(of)")
        default: Text(verbatim: metric.label)
        }
    }
    private func number(_ n: Int) -> String { n.formatted(.number.locale(locale)) }
    private var value: Text {
        let part = metric.value.map { $0.formatted(.percent.precision(.fractionLength(0)).locale(locale)) }
        switch metric.kind {
        case .accuracy, .recall:
            guard let part else { return Text("Answers: \(metric.answers ?? 0)") }
            return Text("\(Text(verbatim: part)), answers: \(metric.answers ?? 0)")
        case .pace:
            guard let s = metric.seconds else { return Text(verbatim: part ?? "–") }
            return part.map { Text("\(Text(verbatim: $0)), \(Text(took: s)) each") } ?? Text(took: s)
        case .coverage: return Text("\(metric.covered ?? 0) of \(metric.total ?? 0)")
        case .mistake: return Text(verbatim: number(Int(metric.value ?? 0)) + "×")
        case .minutes: return Text("\(Int(metric.value ?? 0)) min")
        case .count, .unknown: return Text(verbatim: number(Int(metric.value ?? 0)))
        }
    }
}
