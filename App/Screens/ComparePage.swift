import SpectreloCore
import SwiftUI

/// The student's own place, and nobody else's. While the switch is off nothing is asked of the server and nothing is shown.
struct ComparePage: View {
    @State private var result = Loaded<Comparison>()
    @Environment(AppModel.self) private var model
    private var isOn: Bool { model.saved?.user.compares == true }
    var body: some View {
        SmallPage(title: "Comparing your progress", line: Text("Students with the same institution, programme and year as you")) {
            if model.saved == nil { Text("Sign in to see your own things").type(.body).foregroundStyle(Color.muted).card() } else {
                Toggle(isOn: Binding { isOn } set: { model.change(.compares, to: .flag($0)) }) { Text("Compare me anonymously").type(.headline).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap).card().accessibilityIdentifier("compare-switch")
                if let t = model.settingsTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
                if !isOn { Text("Comparing is switched off. You are not compared with anyone.").type(.body).foregroundStyle(Color.muted).accessibilityIdentifier("compare-off") }
                else if let c = result.value { PlaceCard(comparison: c) }
                else if let t = result.trouble { TroubleCard(trouble: t) { Task { await load() } } }
                else { ProgressView().frame(maxWidth: .infinity, minHeight: 160) }
                Text("You see only your own place, never a name, a score or a count of anyone else, and others see only theirs.").type(.detail).foregroundStyle(Color.muted)
            }
        }
        .task(id: "\(LearningModel.key(model)) \(isOn)") { await load() }
    }
    private func load() async {
        LearningModel.shared.follow(model); result = .init(); guard isOn else { return }
        do {
            // The switch goes to the account a moment after it was turned on: until it is there the server still says off.
            for wait in [0, 1, 2, 3] {
                try await Task.sleep(for: .seconds(wait))
                let c = try await LearningModel.shared.ask { try await $0.comparison(isOn: isOn, token: $1) }
                guard !Task.isCancelled, isOn else { return }
                if c != .off || wait == 3 { withAnimation(Motion.settle) { result.take(c) }; return }
            }
        } catch { result.fail(error) }
    }
}

private struct PlaceCard: View {
    let comparison: Comparison
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            switch comparison {
            case .place(let v, let days):
                Text(Double(v) / 100, format: .percent.precision(.fractionLength(0))).type(.display).foregroundStyle(Color.ink).accessibilityHidden(true)
                GeometryReader { b in
                    let x = max(8, min(b.size.width - 8, b.size.width * Double(v) / 100))
                    ZStack(alignment: .leading) { Capsule().fill(Color.track).frame(height: 8); Capsule().fill(Color.brand).frame(width: x, height: 8); Circle().fill(Color.brand).stroke(Color.card, lineWidth: 2).frame(width: 18, height: 18).offset(x: x - 9) }.frame(maxHeight: .infinity)
                }
                .frame(height: 20).accessibilityHidden(true)
                Text("Right at the first try, you do better than \(Text(Double(v) / 100, format: .percent.precision(.fractionLength(0)))) of the students on your programme, over the last \(days) days.").type(.body).foregroundStyle(Color.ink).accessibilityIdentifier("place")
            case .needsAnswers(let n, let days): words("Not enough yet", Text("You need at least \(n) first answers in the last \(days) days."))
            case .needsStudents(let n, let days): words("Not enough yet", Text("A place appears once at least \(n) students on your programme each have enough first answers in the last \(days) days."))
            case .needsProgramme: words("Not enough yet", Text("Choose a listed institution, your programme and your year under “Your studies” in Settings."))
            case .notYet: words("Not enough yet", Text("Look again in a few days."))
            case .off: words("Not switched on yet", Text("Your account does not have the change yet. Open this page again in a moment."))
            }
        }
        .card()
    }
    @ViewBuilder private func words(_ title: LocalizedStringResource, _ why: Text) -> some View { Text(title).type(.headline).foregroundStyle(Color.ink); why.type(.body).foregroundStyle(Color.muted) }
}
