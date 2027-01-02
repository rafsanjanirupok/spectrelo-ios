import SpectreloCore
import SwiftUI

/// Tapping a number shows the answers it is made of.
struct AnswersBehindPage: View {
    let title: LocalizedStringResource, asked: AnswersAsked
    @State private var answers = Loaded<[AnswerBehind]>()
    @State private var count = 40
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: title, line: Text("The answers behind this number, from the last \(asked.days) days")) {
            if let all = answers.value {
                if all.isEmpty { EmptyCard(symbol: "circle.dashed", words: "No answers in these days yet.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(all.prefix(count)) { a in
                            AnswerBehindRow(answer: a, zone: model.zone)
                            RowLine(inset: Space.l)
                        }
                    }
                    .rows().accessibilityElement(children: .contain).accessibilityIdentifier("answers-behind")
                    if all.count > count {
                        Button { withAnimation(Motion.settle) { count += 40 } } label: { Text("Show more").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                    }
                }
            } else if answers.trouble == nil { WaitingRows() }
            if let t = answers.trouble { TroubleCard(trouble: t) { Task { await load() } } }
        }
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { await load() }
    }
    private func load() async {
        LearningModel.shared.follow(model)
        do { answers.take(try await LearningModel.shared.ask { try await $0.answers(asked, token: $1) }) } catch { answers.fail(error) }
    }
}

private struct AnswerBehindRow: View {
    let answer: AnswerBehind, zone: TimeZone
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Image(systemName: answer.result.symbol).font(.title3).foregroundStyle(answer.result.tone).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(verbatim: answer.words).type(.body).foregroundStyle(Color.ink).lineLimit(3)
                facts.type(.detail, digits: true).foregroundStyle(Color.muted)
                ForEach(notes, id: \.key) { Text($0).type(.caption).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).accessibilityElement(children: .combine)
    }
    private var facts: Text {
        let when = Text("\(Text(answer.result.words)) · \(day(answer.day, zone))")
        guard let c = answer.course else { return when }
        return Text("\(when) · \(Text(verbatim: c))")
    }
    private var notes: [LocalizedStringResource] {
        var n: [LocalizedStringResource] = []
        if answer.isRepeat { n.append("Asked again, so it does not count as a first try") }
        if answer.sawFirst { n.append("You looked at the solution first") }
        if answer.wasRegraded { n.append("Marked again after the answer key was put right") }
        if answer.isOwnMark { n.append("Marked by you") }
        return n
    }
}
