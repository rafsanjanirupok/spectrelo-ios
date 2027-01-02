import SpectreloCore
import SwiftUI

/// Where the time goes: one subject at a time, its four kinds of answers, its chapters and topics, and the last eight weeks.
struct TimesPart: View {
    let times: AnswerTimes
    @State private var chosen: String?
    private var now: AnswerTimes.InSubject? { times.subjects.first { $0.id == chosen } ?? times.subjects.first }
    var body: some View {
        if let s = now {
            SectionTitle(title: "Where your time goes")
            Text("From everything you answered: practice, mock exams, exam banks, Engineering MCQ and course exams.").type(.detail).foregroundStyle(Color.muted)
            if times.subjects.count > 1 {
                FlowRow(spacing: Space.s) { ForEach(times.subjects) { o in Choice(text: name(o), isOn: o.id == s.id) { chosen = o.id }.accessibilityIdentifier("times-\(o.id)") } }
            }
            UsualTime(subject: s, name: name(s))
            if !s.groups.isEmpty { KindsCard(subject: s) }
            if !s.chapters.isEmpty { ChaptersCard(subject: s, needed: times.needed).id(s.id) }
            if !s.weeks.isEmpty { WeeksCard(subject: s) }
            Text("Times are close, not exact. The usual time is the middle one of all your answers, so one long question does not change it. Nothing is said about fewer than \(times.needed) answers.").type(.caption).foregroundStyle(Color.muted)
        }
    }
    private func name(_ s: AnswerTimes.InSubject) -> Text { s.known.map { Text($0.name) } ?? Text(verbatim: s.title) }
}

private struct UsualTime: View {
    let subject: AnswerTimes.InSubject, name: Text
    var body: some View {
        let s = subject.stat
        VStack(alignment: .leading, spacing: Space.s) {
            Text("\(name): your usual time per question").type(.detail).foregroundStyle(Color.muted)
            if let n = s.seconds { Text(took: n).type(.display, digits: true).foregroundStyle(Color.ink) } else { TooFew().type(.heading) }
            if let p = s.percent { Text("\(Text(percent: p)) right").type(.headline, digits: true).foregroundStyle(Color.ink) }
            Text("Answers: \(s.answers), timed: \(s.timed)").type(.detail, digits: true).foregroundStyle(Color.muted)
        }
        .card().accessibilityElement(children: .combine).accessibilityIdentifier("usual-time")
    }
}
private struct TooFew: View { var body: some View { Text("Too few answers yet").foregroundStyle(Color.muted) } }

// MARK: Four kinds

private struct KindsCard: View {
    let subject: AnswerTimes.InSubject
    var body: some View {
        SectionTitle(title: "Four kinds of answers")
        Text("Slow means clearly longer than your own usual time in this subject.").type(.detail).foregroundStyle(Color.muted)
        VStack(spacing: 0) { ForEach(subject.groups) { g in KindRow(group: g, share: subject.share(g), most: most(g)); if g.id != subject.groups.last?.id { RowLine(inset: 56) } } }
            .rows().accessibilityElement(children: .contain).accessibilityIdentifier("four-kinds")
    }
    /// The chapters it happens most in, with how often.
    private func most(_ g: AnswerTimes.Group) -> String? {
        let all = g.most.prefix(2).compactMap { m in subject.chapters.first { $0.id == m.key }?.title.map { "\($0) (\(m.answers.formatted()))" } }
        return all.isEmpty ? nil : all.joined(separator: " · ")
    }
}
private struct KindRow: View {
    let group: AnswerTimes.Group, share: Double, most: String?
    var body: some View {
        HStack(alignment: .top, spacing: Space.m) {
            Image(systemName: look.symbol).font(.headline).foregroundStyle(look.colour).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) { Text(look.name).type(.headline); Spacer(minLength: Space.s); Text(share, format: .percent.precision(.fractionLength(0))).type(.headline, digits: true) }.foregroundStyle(Color.ink)
                Text(look.act).type(.detail).foregroundStyle(Color.muted)
                Bar(share: share, colour: look.colour)
                Text("Answers: \(group.answers)").type(.caption, digits: true).foregroundStyle(Color.muted)
                if let most { Text("Most in: \(Text(verbatim: most))").type(.caption).foregroundStyle(Color.muted) }
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).accessibilityElement(children: .combine)
    }
    private var look: (symbol: String, colour: Color, name: LocalizedStringResource, act: LocalizedStringResource) {
        switch group.kind {
        case .quickRight: ("checkmark", .right, "Quick and right", "Your strong part. A short look now and then is enough.")
        case .slowRight: ("hourglass", .brand, "Slow but right", "You know it. Practise it for speed.")
        case .quickWrong: ("bolt", Subject.physics.text, "Quick but wrong", "Read again before you choose. Was it a guess?")
        case .slowWrong: ("arrow.counterclockwise", .wrong, "Slow and wrong", "Learn this part again, then practise.")
        }
    }
}
private struct Bar: View {
    let share: Double, colour: Color
    var body: some View { Capsule().fill(Color.track).frame(height: 6).overlay { GeometryReader { b in Capsule().fill(colour).frame(width: share > 0 ? max(6, b.size.width * min(1, share)) : 0) } }.accessibilityHidden(true) }
}

// MARK: Chapters and topics

private struct ChaptersCard: View {
    let subject: AnswerTimes.InSubject, needed: Int
    @State private var showsAll = false
    @State private var open: Set<String> = []
    var body: some View {
        let all = subject.chapters, shown = showsAll ? all : Array(all.prefix(6)), longest = all.compactMap(\.stat.seconds).max() ?? 1
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "Time per question, by chapter")
            Text("The chapters that take you longest come first.").type(.detail).foregroundStyle(Color.muted)
            list(shown, longest: longest, hasMore: all.count > 6, count: all.count)
        }
    }
    private func list(_ shown: [AnswerTimes.Chapter], longest: Int, hasMore: Bool, count: Int) -> some View {
        VStack(spacing: 0) {
            ForEach(shown) { c in
                ChapterTime(chapter: c, longest: longest, needed: needed, isOpen: open.contains(c.id)) { withAnimation(Motion.settle) { open.formSymmetricDifference([c.id]) } }
                if c.id != shown.last?.id { RowLine(inset: Space.l) }
            }
            if hasMore {
                RowLine(inset: Space.l)
                Button { withAnimation(Motion.settle) { showsAll.toggle() } } label: { (showsAll ? Text("Show fewer") : Text("Show all \(count) chapters")).type(.headline, digits: true).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.row).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityIdentifier("times-all")
            }
        }
        .rows()
    }
}
private struct ChapterTime: View {
    let chapter: AnswerTimes.Chapter, longest: Int, needed: Int, isOpen: Bool, toggle: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if chapter.topics.isEmpty { row.accessibilityElement(children: .combine) } else {
                Button(action: toggle) { row }.buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text(verbatim: "")).accessibilityIdentifier("times-chapter-\(chapter.id)")
                if isOpen { TopicTiles(topics: chapter.topics, needed: needed).padding([.horizontal, .bottom], Space.l) }
            }
        }
    }
    private var row: some View {
        HStack(alignment: .top, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) { title.type(.headline).multilineTextAlignment(.leading); Spacer(minLength: Space.s); if let s = chapter.stat.seconds { Text(took: s).type(.headline, digits: true) } }.foregroundStyle(Color.ink)
                HStack(alignment: .firstTextBaseline) { place; Spacer(minLength: Space.s); if let p = chapter.stat.percent { Text("\(Text(percent: p)) right") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                if chapter.stat.isSlow { SlowMark() }
                if let s = chapter.stat.seconds { Bar(share: Double(s) / Double(max(longest, 1)), colour: .brand) } else { TooFew().type(.detail) }
            }
            if !chapter.topics.isEmpty { Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).padding(.top, Space.xs).accessibilityHidden(true) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).contentShape(.rect)
    }
    private var title: Text { chapter.title.map { Text(verbatim: $0) } ?? Text("Without a chapter") }
    private var place: Text {
        let n = Text("Answers: \(chapter.stat.answers)")
        guard let p = chapter.paper, p == 1 || p == 2 else { return n }
        return Text("\(p == 1 ? Text("First paper") : Text("Second paper")) · \(n)")
    }
}
private struct SlowMark: View {
    var body: some View { Label("slow", systemImage: "hourglass").type(.caption).foregroundStyle(Color.ink).padding(.horizontal, Space.s).padding(.vertical, 2).background(Color.track, in: .capsule) }
}

private struct TopicTiles: View {
    let topics: [AnswerTimes.Topic], needed: Int
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 136), spacing: Space.s, alignment: .top)], spacing: Space.s) { ForEach(topics) { TopicTile(topic: $0, needed: needed) } }
            Text("Green: \(Text(percent: 75)) or more right. Amber: \(Text(percent: 50)) to \(Text(percent: 74)). Red: less than \(Text(percent: 50)). The hourglass marks a topic that is slow for you.").type(.caption).foregroundStyle(Color.muted)
        }
    }
}
private struct TopicTile: View {
    let topic: AnswerTimes.Topic, needed: Int
    var body: some View {
        let s = topic.stat
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: topic.title).type(.detail).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if let p = s.percent { Text(percent: p).type(.headline, digits: true).foregroundStyle(Color.ink) }
            else if s.answers == 0 { Text("No answers yet").type(.caption).foregroundStyle(Color.muted) } else if s.answers < needed { Text("\(s.answers) of \(needed) answers").type(.caption, digits: true).foregroundStyle(Color.muted) } else { TooFew().type(.caption) }
            if let n = s.seconds { Text(took: n).type(.caption, digits: true).foregroundStyle(Color.ink) }
            if s.isSlow { SlowMark() }
        }
        .padding(Space.m).frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .background { RoundedRectangle(cornerRadius: 14).fill((colour ?? .clear).opacity(0.14)) }
        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder((colour ?? .muted).opacity(0.45), style: StrokeStyle(lineWidth: 1, dash: colour == nil ? [4, 3] : [])) }
        .accessibilityElement(children: .combine)
    }
    private var colour: Color? { topic.stat.percent.map { $0 >= 75 ? .right : $0 >= 50 ? Subject.physics.text : .wrong } }
}

// MARK: Week by week

private struct WeeksCard: View {
    let subject: AnswerTimes.InSubject
    @Environment(AppModel.self) private var model
    var body: some View {
        let most = Double(max(1, subject.weeks.compactMap(\.stat.seconds).max() ?? 1))
        SectionTitle(title: "Faster or slower?")
        VStack(alignment: .leading, spacing: Space.m) {
            sentence.type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("times-change")
            HStack(alignment: .bottom, spacing: Space.xs) { ForEach(subject.weeks) { w in WeekBar(week: w, share: Double(w.stat.seconds ?? 0) / most) } }.frame(height: 140)
            HStack { if let f = subject.weeks.first { start(f) }; Spacer(); Text("This week") }.type(.caption).foregroundStyle(Color.muted).accessibilityHidden(true)
            Text("Your usual time per question in each of the last 8 weeks.").type(.caption).foregroundStyle(Color.muted)
        }
        .card()
    }
    private var sentence: Text {
        switch subject.change {
        case .tooFew: Text("Too few weeks with answers yet to compare.")
        case .same: Text("About as fast as before.")
        case .faster(let n): Text("You are faster now: \(Text(took: n)) less per question.")
        case .slower(let n): Text("You take longer now: \(Text(took: n)) more per question.")
        }
    }
    private func start(_ w: AnswerTimes.Week) -> Text { day(w.from, model.zone) }
}
private struct WeekBar: View {
    let week: AnswerTimes.Week, share: Double
    @Environment(AppModel.self) private var model
    var body: some View {
        GeometryReader { box in
            VStack(spacing: 2) {
                Spacer(minLength: 0)
                if let s = week.stat.seconds { Text(clock: s).type(.caption, digits: true).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.6) }
                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(week.stat.seconds == nil ? Color.track : .brand).frame(height: max(3, (box.size.height - 24) * share))
            }
        }
        .accessibilityElement(children: .ignore).accessibilityLabel(Text("Week from \(day(week.from, model.zone))")).accessibilityValue(week.stat.seconds.map { Text(took: $0) } ?? Text("Too few answers yet"))
    }
}
