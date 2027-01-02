import SpectreloCore
import SwiftUI

/// Under today's list after a session: a few questions on what was just studied, and the thoughts put down meanwhile.
struct RecallPart: View {
    @Environment(AppModel.self) private var model
    @State private var count = 0
    @State private var isAway = false
    /// Once there it stays, also when the words are taken out again.
    @State private var hasPad = false
    var body: some View {
        let plan = model.planner, study = model.study, last = study.waiting.focus.last
        VStack(alignment: .leading, spacing: 0) {
            // Offered only where the questions can be opened.
            if study.clock == nil, plan.studied != nil, !isAway, Recall.offers(count, isOn: plan.offersQuiz), plan.goes?(.unfinished(session: "", done: 0, of: Recall.least, course: nil)) != nil {
                VStack(alignment: .leading, spacing: Space.m) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: Space.xs) { Text("Test what you just studied").type(.headline).foregroundStyle(Color.ink); Text("3 short questions. Those due for review or not answered yet come first.").type(.detail).foregroundStyle(Color.muted) }
                        Spacer(minLength: 0)
                        Button { withAnimation(Motion.quick) { isAway = true } } label: { Image(systemName: "xmark").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Not now"))
                    }
                    PlanButton(title: "Start 3 questions") { try await plan.startQuiz() }.accessibilityIdentifier("recall-start")
                }
                .card().padding(.top, Space.m)
            }
            if study.clock == nil, plan.studied != nil || study.rest != nil { RestCard().padding(.top, Space.m) }
            if hasPad { ThoughtPad().padding(.top, Space.m) }
        }
        .onChange(of: plan.thoughts.isEmpty, initial: true) { if !plan.thoughts.isEmpty { hasPad = true } }
        .onChange(of: last?.id, initial: true) { if let last { plan.studied(last); isAway = false } }
        .task(id: plan.studied?.id) { count = plan.studied == nil ? 0 : await plan.quizCount() }
    }
}

/// A place for stray thoughts: kept on the phone at once, and with the study session when it is over.
struct ThoughtPad: View {
    @Environment(AppModel.self) private var model
    @State private var isNoted = false
    @FocusState private var writes: Bool
    var body: some View {
        @Bindable var plan = model.planner
        VStack(alignment: .leading, spacing: Space.s) {
            Label("Thought pad", systemImage: "square.and.pencil").type(.headline).foregroundStyle(Color.ink)
            TextField(text: $plan.thoughts, axis: .vertical) { Text("Put stray thoughts here and go on studying.") }.type(.body).foregroundStyle(Color.ink).lineLimit(3...10).focused($writes).accessibilityLabel(Text("Thought pad")).accessibilityIdentifier("thoughts")
                .onChange(of: plan.thoughts) { if plan.thoughts.count > Recall.longest { plan.thoughts = String(plan.thoughts.prefix(Recall.longest)) }; if !plan.thoughts.isEmpty { isNoted = false } }
            if isNoted { Label("Saved as a note", systemImage: "checkmark.circle.fill").type(.detail).foregroundStyle(Color.right) }
            else if !plan.thoughts.isEmpty {
                Text(plan.isMadeUp || plan.thoughts != plan.thoughtsSent ? "Saved on this phone" : "Saved with your study session").type(.detail).foregroundStyle(Color.muted)
                if !plan.isMadeUp { PlanButton(title: "Keep as a note", isMain: false) { writes = false; try await plan.noteThoughts(); isNoted = true }.accessibilityIdentifier("thoughts-note") }
            }
        }
        .card()
        .task(id: "\(plan.studied?.id ?? "") \(model.study.waiting.focus.isEmpty) \(plan.thoughts)") { do { try await Task.sleep(for: .seconds(1)) } catch { return }; await plan.sendThoughts() }
    }
}

/// For Settings, beside the sound of the timer.
struct QuizOfferToggle: View {
    @Environment(AppModel.self) private var model
    var body: some View { @Bindable var plan = model.planner; Toggle(isOn: $plan.offersQuiz) { VStack(alignment: .leading, spacing: 0) { Text("Offer a short quiz after studying").type(.body).foregroundStyle(Color.ink); Text("This choice stays on this phone.").type(.detail).foregroundStyle(Color.muted) } }.tint(Color.brand).frame(minHeight: Size.tap) }
}

/// Five minutes away from the books, offered when a session is over. It ends by itself.
private struct RestCard: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let study = model.study
        VStack(alignment: .leading, spacing: Space.s) {
            if let end = study.rest {
                TimelineView(.explicit([end])) { t in
                    VStack(alignment: .leading, spacing: Space.s) {
                        HStack { Label("Break", systemImage: "cup.and.saucer.fill").type(.headline).foregroundStyle(Color.ink); Spacer(); if t.date < end { Text(timerInterval: Date.now...max(end, .now), countsDown: true).type(.headline, digits: true).foregroundStyle(Color.ink).fixedSize() } }
                        Text(t.date < end ? "Stand up, drink some water, rest your eyes. A break does not count as study time." : "The break is over.").type(.detail).foregroundStyle(Color.muted)
                        Button { withAnimation(Motion.quick) { study.rest = nil } } label: { Text(t.date < end ? "End the break" : "Close").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("rest-end")
                    }
                }
            } else {
                Button { withAnimation(Motion.quick) { study.rest = .now + 300 } } label: { Label("Take a 5-minute break", systemImage: "cup.and.saucer.fill").type(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("rest-start")
            }
        }
        .card()
    }
}
