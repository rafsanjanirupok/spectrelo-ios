import SpectreloCore
import SwiftUI

/// What the student's answers say: one sentence, how it went over time, the days studied, and where to look again.
struct ResultsPage: View {
    @State private var days = 30
    @State private var results = Loaded<ResultsOverview>()
    @State private var calendar = Loaded<StudyCalendar>()
    /// Stays empty when the server does not count times yet, and when they could not be read: the rest of the page stands by itself.
    @State private var times: AnswerTimes?
    @Environment(AppModel.self) private var model

    var body: some View {
        SmallPage(title: "My analysis", line: hasTimes ? Text("Where your time goes, what you know well, and how much evidence is behind each number.") : Text("How often you are right at the first try, and when you study")) {
            if model.hasSamples, !model.isDemo { SampleNote() }
            DaysPicker(days: $days)
            if hasTimes || (results.value?.first.count ?? 0) > 0 {
                NavigationLink { ExplainResultsPage(days: days) } label: { LinkRow(symbol: "sparkles", subject: .physics, title: "Explain my results") { Text("AI says in words what the numbers mean") } }.buttonStyle(.plain).rows().accessibilityIdentifier("explain-results")
            }
            WeekNotePart()
            if let t = times { TimesPart(times: t) }
            if let r = results.value {
                if hasTimes { SectionTitle(title: "What you know") }
                if r.first.count > 0 || !hasTimes { MeaningCard(results: r); BehindLink(days: days, count: r.first.count) }
                if r.first.count > 0 { StretchCard(results: r) }
            } else if results.trouble == nil { WaitingRows() }
            if let t = results.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let c = calendar.value { CalendarCard(calendar: c) } else if let t = calendar.trouble, results.trouble == nil { TroubleCard(trouble: t) { Task { await loadCalendar() } } }
            if let r = results.value {
                if !r.courses.isEmpty { SubjectShares(courses: r.courses, days: days) }
                WeakChapters(results: r)
                MoreNumbers(results: r, days: days)
                CountingNote(needed: r.needed)
            }
            NavigationLink { PastFocusPage() } label: { LinkRow(symbol: "timer", subject: .chemistry, title: "Recent sessions") { Text("What the focus timer counted, with corrections") } }.buttonStyle(.plain).rows().accessibilityIdentifier("past-focus")
        }
        .refreshable { await load(); await loadTimes(); await loadCalendar() }
        .task(id: "\(LearningModel.key(model)) \(days)") { await load() }
        .task(id: "times \(LearningModel.key(model)) \(days)") { await loadTimes() }
        .task(id: LearningModel.key(model)) { await loadCalendar() }
    }
    private func load() async {
        LearningModel.shared.follow(model); let asked = days
        do { let r = try await LearningModel.shared.ask { try await $0.results(days: asked, token: $1) }; if asked == days { withAnimation(Motion.settle) { results.take(r) } } } catch { if asked == days { results.fail(error) } }
    }
    private var hasTimes: Bool { times.map { !$0.subjects.isEmpty } ?? false }
    private func loadTimes() async {
        LearningModel.shared.follow(model); let asked = days
        guard let t = try? await LearningModel.shared.ask({ try await $0.answerTimes(days: asked, token: $1) }), asked == days else { return }
        withAnimation(Motion.settle) { times = t }
    }
    private func loadCalendar() async {
        LearningModel.shared.follow(model)
        do { calendar.take(try await LearningModel.shared.ask { try await $0.studyCalendar(token: $1) }) } catch { calendar.fail(error) }
    }
}

/// One subject, chapter by chapter, the weakest first.
private struct SubjectResults: View {
    let id: String, name: String
    @State var days: Int
    @State private var results = Loaded<ResultsOverview>()
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: TypeStyle.own(name), line: Text("My analysis")) {
            DaysPicker(days: $days)
            if let r = results.value {
                MeaningCard(results: r)
                BehindLink(days: days, course: id, count: r.first.count)
                if r.first.count > 0 {
                    StretchCard(results: r)
                    NavigationLink { ExplainResultsPage(days: days, course: id, name: name) } label: { LinkRow(symbol: "sparkles", subject: .physics, title: "Explain my results") { Text("AI says in words what the numbers mean") } }.buttonStyle(.plain).rows().accessibilityIdentifier("explain-subject")
                }
                SectionTitle(title: "By chapter")
                if let all = r.byChapter, !all.isEmpty {
                    VStack(spacing: 0) { ForEach(all) { c in
                        NavigationLink { AnswersBehindPage(title: TypeStyle.own(c.name), asked: AnswersAsked(.first, days: days, course: id, chapter: c.id)) } label: { ShareRow(name: c.name, colour: Subject(written: name), value: c.value, count: c.tries, opens: true) }
                            .buttonStyle(.plain).disabled(c.tries == 0).accessibilityIdentifier("chapter-answers-\(c.id)")
                        if c.id != all.last?.id { RowLine(inset: Space.l) } } }.rows()
                } else { Text("This subject has no chapters yet.").type(.body).foregroundStyle(Color.muted).card() }
                CountingNote(needed: r.needed)
            } else if results.trouble == nil { WaitingRows() }
            if let t = results.trouble { TroubleCard(trouble: t) { Task { await load() } } }
        }
        .task(id: "\(LearningModel.key(model)) \(days)") { await load() }
    }
    private func load() async {
        LearningModel.shared.follow(model); let asked = days
        do { let r = try await LearningModel.shared.ask { try await $0.results(days: asked, course: id, token: $1) }; if asked == days { results.take(r) } } catch { if asked == days { results.fail(error) } }
    }
}

private struct DaysPicker: View {
    @Binding var days: Int
    var body: some View { Picker(selection: $days) { ForEach([7, 30, 90], id: \.self) { n in Text("\(n) days").tag(n) } } label: { Text("Days shown") }.pickerStyle(.segmented).accessibilityIdentifier("days") }
}

private struct MeaningCard: View {
    let results: ResultsOverview
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let v = results.first.value {
                Text(v, format: .percent.precision(.fractionLength(0))).type(.display).foregroundStyle(Color.ink).contentTransition(.numericText())
                Text("right at the first try").type(.detail).foregroundStyle(Color.muted)
            }
            sentence.type(.headline).foregroundStyle(Color.ink).accessibilityIdentifier("meaning")
            if results.first.count > 0 { Text("\(results.first.right) right, \(results.first.partly) partly right, \(results.first.wrong) wrong").type(.detail, digits: true).foregroundStyle(Color.muted) }
        }
        .card()
    }
    private var sentence: Text {
        switch results.meaning {
        case .nothing(let n): Text("Answer \(n) questions to see your first numbers.")
        case .few(let n): Text("Answer \(n) more new questions, and your first number stands here.")
        case .about(let n, .none), .about(let n, .same): Text("Of 10 new questions you get about \(n) right.")
        case .about(let n, .better): Text("Of 10 new questions you get about \(n) right, and the last week went better.")
        case .about(let n, .lower): Text("Of 10 new questions you get about \(n) right, but the last week was harder for you.")
        }
    }
}

/// A day of the student's own calendar, written short.
func day(_ date: String, _ zone: TimeZone, week: Bool = false) -> Text {
    guard let d = studyDate(date, in: zone) else { return Text(verbatim: date) }
    var f: Date.FormatStyle = week ? .dateTime.weekday(.wide).day().month(.wide) : .dateTime.day().month(.abbreviated); f.timeZone = zone
    return Text(d, format: f)
}

/// The share of right first tries, one column for a day or a week. A column with too few answers stays empty and says so.
private struct StretchCard: View {
    let results: ResultsOverview
    @State private var chosen: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        let all = results.stretches, now = all.first { $0.id == chosen } ?? all.last { $0.share != nil } ?? all.last
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Right at the first try, over time").type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                if let now { VStack(alignment: .leading, spacing: 0) { span(now); share(now) }.type(.detail, digits: true).foregroundStyle(Color.muted).accessibilityHidden(true) }
            }
            ZStack(alignment: .bottom) {
                VStack(spacing: 0) { ForEach(0..<3) { i in Rectangle().fill(Color.track).frame(height: 1); if i < 2 { Spacer(minLength: 0) } } }.accessibilityHidden(true)
                HStack(alignment: .bottom, spacing: Space.xs) {
                    ForEach(all) { s in
                        Button { chosen = s.id } label: {
                            GeometryReader { box in
                                UnevenRoundedRectangle(topLeadingRadius: 4, topTrailingRadius: 4).fill(s.share == nil ? Color.track : s.id == now?.id ? Color.brand : Color.brand.opacity(0.45))
                                    .frame(width: min(24, box.size.width), height: max(3, box.size.height * (s.share ?? 0))).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                            }
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityLabel(span(s)).accessibilityValue(share(s)).accessibilityAddTraits(s.id == now?.id ? .isSelected : [])
                    }
                }
            }
            .frame(height: 120)
            HStack { if let f = all.first { day(f.from, model.zone) }; Spacer(); Text("Today") }.type(.caption).foregroundStyle(Color.muted).accessibilityHidden(true)
            Text("The lines stand for none, half and all.").type(.caption).foregroundStyle(Color.muted)
        }
        .card().accessibilityElement(children: .contain).accessibilityIdentifier("over-time")
    }
    private func span(_ s: ResultsOverview.Stretch) -> Text { s.from == s.to ? day(s.from, model.zone) : Text("\(day(s.from, model.zone)) to \(day(s.to, model.zone))") }
    private func share(_ s: ResultsOverview.Stretch) -> Text { s.share.map { Text("\(Text($0, format: .percent.precision(.fractionLength(0)))), \(s.right) of \(s.first) right") } ?? Text("\(s.first) first tries, too few for a number") }
}

/// Half a year of days, one square each. A tap names a day; VoiceOver goes week by week.
private struct CalendarCard: View {
    let calendar: StudyCalendar
    @State private var chosen: StudyCalendar.Day?
    @State private var width: CGFloat = 0
    @Environment(AppModel.self) private var model
    @Environment(\.layoutDirection) private var direction
    private static let gap = Space.xs / 2
    private static func colour(_ level: Int) -> Color { level == 0 ? .track.opacity(0.6) : .brand.opacity([0.3, 0.5, 0.75, 1][level - 1]) }
    var body: some View {
        let weeks = calendar.weeks, step = max(1, width / CGFloat(max(1, weeks.count))), side = max(1, step - Self.gap)
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text("Your study days").type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Text("\(calendar.activeDays) study days, \(calendar.minutes) minutes in the last \(weeks.count) weeks").type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            Canvas { c, _ in
                for (x, week) in weeks.enumerated() {
                    let left = direction == .rightToLeft ? width - CGFloat(x + 1) * step + Self.gap : CGFloat(x) * step
                    for (y, d) in week.enumerated() {
                        let r = CGRect(x: left, y: CGFloat(y) * step, width: side, height: side), p = Path(roundedRect: r, cornerRadius: side * 0.25)
                        c.fill(p, with: .color(Self.colour(d.level)))
                        if d.id == chosen?.id { c.stroke(p, with: .color(.ink), lineWidth: 1.5) }
                    }
                }
            }
            .frame(height: step * 7).frame(maxWidth: .infinity).contentShape(.rect)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .onTapGesture { p in
                let x = Int((direction == .rightToLeft ? width - p.x : p.x) / step), y = Int(p.y / step)
                chosen = weeks.indices.contains(x) && weeks[x].indices.contains(y) ? weeks[x][y] : nil
            }
            .accessibilityChildren {
                ForEach(Array(weeks.enumerated()), id: \.element.first?.id) { _, w in
                    if let f = w.first { Rectangle().accessibilityLabel(Text("Week from \(day(f.date, model.zone))")).accessibilityValue(Text("\(w.count(where: \.isActive)) study days, \(w.reduce(0) { $0 + $1.minutes }) minutes")) }
                }
            }
            .accessibilityLabel(Text("Your study days")).accessibilityIdentifier("study-days")
            HStack(spacing: Space.xs) {
                if let d = chosen { d.isActive ? Text("\(day(d.date, model.zone, week: true)): \(d.minutes) minutes, \(d.answers) answers") : Text("\(day(d.date, model.zone, week: true)): no study") } else { Text("Tap a square to see its day.") }
                Spacer(minLength: Space.s)
                Text("Less"); ForEach(0..<5) { Color.clear.frame(width: 10, height: 10).overlay(Self.colour($0), in: .rect(cornerRadius: 3)) }; Text("More studied")
            }
            .type(.caption, digits: true).foregroundStyle(Color.muted).accessibilityElement(children: .combine)
            if calendar.streak > 0 { Label { Text("\(calendar.streak) days in a row") } icon: { Image(systemName: "flame.fill").foregroundStyle(Subject.physics.text) }.type(.headline).foregroundStyle(Color.ink) }
            Text("A day counts when you answer a question or study for at least a minute. A darker square means more minutes.").type(.caption).foregroundStyle(Color.muted)
        }
        .card()
    }
}

private struct SubjectShares: View {
    let courses: [ResultsOverview.Course], days: Int
    var body: some View {
        SectionTitle(title: "By subject")
        VStack(spacing: 0) {
            ForEach(courses) { c in
                NavigationLink { SubjectResults(id: c.id, name: c.name, days: days) } label: { ShareRow(name: c.name, colour: Subject(written: c.name), value: c.first.value, count: c.first.count, opens: true) }
                    .buttonStyle(.plain).accessibilityIdentifier("results-\(c.id)")
                if c.id != courses.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

/// A name, a bar and a figure. Too few answers: no bar and no figure, but how many there are.
private struct ShareRow: View {
    let name: String, colour: Subject, value: Double?, count: Int
    var opens = false
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: name).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: Space.s)
                    if let value { Text(value, format: .percent.precision(.fractionLength(0))).type(.headline, digits: true).foregroundStyle(Color.ink) }
                }
                if let value { Capsule().fill(Color.track).frame(height: 8).overlay { GeometryReader { b in Capsule().fill(colour.light).frame(width: max(8, b.size.width * value)) } }.accessibilityHidden(true) }
                (value == nil ? Text("\(count) first tries, too few for a number") : Text("\(count) first tries")).type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            if opens { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}

/// From the first number to the answers it is made of.
private struct BehindLink: View {
    let days: Int
    var course: String?
    let count: Int
    var body: some View {
        if count > 0 {
            NavigationLink { AnswersBehindPage(title: "First tries", asked: AnswersAsked(.first, days: days, course: course)) } label: {
                LinkRow(symbol: "list.bullet.rectangle", subject: .biology, title: "See the answers") { Text("Every answer behind this number") }
            }
            .buttonStyle(.plain).rows().accessibilityIdentifier("answers-first")
        }
    }
}

private struct WeakChapters: View {
    let results: ResultsOverview
    var body: some View {
        let courses = Dictionary(results.courses.map { ($0.id, $0.name) }) { a, _ in a }
        if !results.weak.isEmpty {
            SectionTitle(title: "Look at these again")
            VStack(spacing: 0) {
                ForEach(results.weak) { c in
                    NavigationLink { PracticePlaceView(place: .start(PracticeSetup(topics: [c.id]))) } label: {
                        VStack(alignment: .leading, spacing: 0) {
                            ShareRow(name: c.name, colour: Subject(written: c.course.flatMap { courses[$0] } ?? c.name), value: c.value, count: c.tries)
                            Label("Practise this chapter", systemImage: "checklist").type(.detail).foregroundStyle(Color.brand).padding(.horizontal, Space.l).padding(.bottom, Space.m)
                        }
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("practise-\(c.id)")
                    if c.id != results.weak.last?.id { RowLine(inset: Space.l) } }
            }
            .rows().accessibilityIdentifier("weak-chapters")
        }
        if !results.tooFew.isEmpty {
            Text("Too few answers to say anything yet: \(Text(verbatim: results.tooFew.prefix(8).map(\.name).joined(separator: ", ")))").type(.detail).foregroundStyle(Color.muted)
        }
    }
}

private struct MoreNumbers: View {
    let results: ResultsOverview, days: Int
    var body: some View {
        let r = results
        SectionTitle(title: "More numbers")
        VStack(spacing: 0) {
            link("All your answers", .all, "answers-all") { row(Text("Answers given"), Text(r.answers, format: .number), opens: true) }; RowLine(inset: Space.l)
            row(Text("Focus time"), Text("\(r.minutes) min")); RowLine(inset: Space.l)
            row(Text("Reading time"), Text("\(r.readingMinutes) min")); RowLine(inset: Space.l)
            row(Text("Waiting for review"), Text(r.due, format: .number)); RowLine(inset: Space.l)
            row(Text("Questions wrong more than once"), Text(r.repeated, format: .number))
            if let l = r.later, let v = l.value { RowLine(inset: Space.l); row(Text("Still right after \(r.laterHours) hours"), Text(v, format: .percent.precision(.fractionLength(0)))) }
            if let v = r.selfMarked?.value { RowLine(inset: Space.l); link("Remembered, by your own mark", .ownMark, "answers-own") { row(Text("Remembered, by your own mark"), Text(v, format: .percent.precision(.fractionLength(0))), opens: true) } }
            if r.chapters > 0 { RowLine(inset: Space.l); row(Text("Chapters begun"), Text("\(r.practised) / \(r.chapters)")) }
        }
        .rows()
    }
    private func link(_ title: LocalizedStringResource, _ number: AnswersAsked.Number, _ id: String, @ViewBuilder _ row: () -> some View) -> some View {
        NavigationLink { AnswersBehindPage(title: title, asked: AnswersAsked(number, days: days)) } label: { row() }.buttonStyle(.plain).accessibilityIdentifier(id)
    }
    private func row(_ name: Text, _ value: Text, opens: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            name.type(.body).foregroundStyle(Color.ink)
            Spacer(minLength: 0)
            value.type(.headline, digits: true).foregroundStyle(Color.ink)
            if opens { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
        }
        .contentShape(.rect)
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
    }
}

private struct CountingNote: View {
    let needed: Int
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("How this is counted").type(.headline).foregroundStyle(Color.ink)
            Text("Only the first time you answer a question counts. An answer given after you looked at the solution does not count. A partly right answer counts as half. A number appears once there are \(needed) such answers.").type(.detail).foregroundStyle(Color.muted)
        }
        .card()
    }
}
