import SpectreloCore
import SwiftUI

/// Practising: one question, its answer, the next. What was answered is with the server at once, so leaving loses nothing.
struct PracticeSessionPage: View {
    @State private var desk: PracticeDesk
    @Environment(AppModel.self) private var model
    init(_ way: PracticeDesk.Way) { _desk = State(initialValue: PracticeDesk(way)) }

    var body: some View {
        Group {
            if let run = desk.run {
                if let item = run.item { PracticeQuestionPage(desk: desk, item: item, number: run.at + 1, count: run.session.items.count).id(item.id).transition(.opacity) } else { PracticeEnd(desk: desk, run: run).transition(.opacity) }
            } else if let t = desk.trouble {
                VStack { TroubleCard(trouble: t) { Task { await desk.open() } } }.padding(Space.page).frame(maxWidth: 480)
            } else { ProgressView().controlSize(.large).accessibilityLabel(Text("Opening the questions")) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
        .navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline).toolbar(.hidden, for: .tabBar)
        .toolbar {
            if let q = desk.run?.item?.question {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { Task { await desk.flag(q) } } label: { Image(systemName: q.flaggedAt == nil ? "flag" : "flag.fill") }
                        .accessibilityLabel(q.flaggedAt == nil ? Text("Flag for later") : Text("Remove the flag")).accessibilityIdentifier("practice-flag")
                }
            }
        }
        .animation(Motion.settle, value: desk.run?.at)
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); await desk.open() }
        .onDisappear { desk.leave() }
    }
    private var title: LocalizedStringResource { if case .review = desk.way { "Review" } else { desk.run?.session.isReview == true ? "Review" : "Practice" } }
}

extension OwnQuestion.Kind {
    var name: LocalizedStringResource {
        switch self {
        case .choice: "One right answer"; case .several: "Several right answers"; case .trueFalse: "True or false"; case .card: "Flashcard"; case .blanks: "Fill in the blanks"; case .short: "Short answer"
        case .sum: "Calculation"; case .statements: "True and false statements"; case .written: "Written, in parts"; case .covered: "Covered picture"; case .compared: "Compare pictures"
        }
    }
}
extension PracticeRating { var name: LocalizedStringResource { switch self { case .again: "Not at all"; case .hard: "With effort"; case .good: "Well"; case .easy: "Easily" } } }
extension PracticeAttempt.Result {
    var words: LocalizedStringResource {
        switch self {
        case .correct: "Right"; case .partial: "Partly right"; case .incorrect: "Not right"
        case .again: "Not remembered. It comes back soon"; case .hard: "Remembered with effort"; case .good: "Remembered"; case .easy: "Remembered easily"
        }
    }
    var symbol: String { switch self { case .correct, .good, .easy: "checkmark.circle.fill"; case .partial, .hard: "circle.lefthalf.filled"; case .incorrect, .again: "xmark.circle.fill" } }
    var tone: Color { switch self { case .correct, .good, .easy: .right; case .partial, .hard: .ink; case .incorrect, .again: .wrong } }
}

// MARK: One question

private struct PracticeQuestionPage: View {
    let desk: PracticeDesk, item: PracticeItem, number: Int, count: Int
    var body: some View {
        let q = item.question
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Question \(number) of \(count)").type(.detail, digits: true).foregroundStyle(Color.muted)
                    PracticeBar(part: Double(desk.run?.answered ?? 0) / Double(max(1, count)))
                }
                if desk.hasSkipped { Label("The question before this one is no longer there. It was passed over.", systemImage: "info.circle").type(.detail).foregroundStyle(Color.muted) }
                if let s = q.story { PracticeStory(story: s) }
                PracticeStem(question: q, isOpen: item.isOpen)
                PracticeAnswerPart(desk: desk, item: item)
                if item.isOpen { PracticeFeedback(item: item) }
            }
            .page()
        }
        .scrollDismissesKeyboard(.interactively).softEdges()
        .foot { PracticeFoot(desk: desk, item: item, isLast: number == count) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) } }
    }
}

struct PracticeBar: View {
    let part: Double
    var body: some View {
        GeometryReader { g in Capsule().fill(Color.track).overlay(alignment: .leading) { Capsule().fill(Color.brand).frame(width: g.size.width * min(1, max(0, part))) } }
            .frame(height: 6).accessibilityElement().accessibilityLabel(Text("Answered")).accessibilityValue(Text(part, format: .percent.precision(.fractionLength(0))))
    }
}

private struct PracticeStory: View {
    let story: OwnQuestion.Case
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let t = story.title { Text(verbatim: t).type(.headline).foregroundStyle(Color.ink) }
            if let s = story.stem { Text(verbatim: s).type(.body).foregroundStyle(Color.ink) }
        }
        .card()
    }
}

/// The question itself, with its pictures.
struct PracticeStem: View {
    let question: OwnQuestion, isOpen: Bool
    @Environment(AppModel.self) private var model
    /// The question and its choices; a gap is not given away.
    private var aloud: String {
        let stem = question.kind == .blanks ? OwnBlanks.pieces(question.stem).map { p in if case .words(let w) = p { w } else { "…" } }.joined() : question.stem
        return ([stem] + question.options.map(\.text)).filter { !$0.isEmpty }.joined(separator: ".\n")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let k = question.kind { Text(k.name).type(.caption).foregroundStyle(Color.muted) }
                words.type(.heading).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("practice-stem")
                ReadAloudButton(words: aloud)
            }
            if let p = question.picture { ExamPictureView(picture: p, exams: model.exams) }
            switch question.media {
            case .covered(let image?, let boxes, let target, let hidesAll): PracticeCovered(picture: image, boxes: boxes, target: target, hidesAll: hidesAll, isOpen: isOpen, answer: question.key.model)
            case .compared(let panels, let slides): if slides, panels.count == 2, let a = panels[0].image, let b = panels[1].image { PracticeSlider(panels: panels, left: a, right: b) } else { ForEach(panels) { p in PracticePanel(panel: p) } }
            default: EmptyView()
            }
        }
    }
    private var words: Text {
        guard question.kind == .blanks else { return Text(verbatim: question.stem) }
        var all = AttributedString()
        for piece in OwnBlanks.pieces(isOpen ? question.key.model ?? question.stem : question.stem) {
            switch piece {
            case .words(let w): all += AttributedString(w)
            case .blank(let answer, let hint):
                let isKnown = isOpen && !answer.isEmpty
                var part = AttributedString(isKnown ? answer : hint.map { "[… " + $0 + "]" } ?? "[…]")
                part.swiftUI.foregroundColor = Color.brand
                if isKnown { part.swiftUI.underlineStyle = .single }
                all += part
            }
        }
        return Text(all)
    }
}

private struct PracticePanel: View {
    let panel: OwnQuestion.Panel
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(verbatim: [panel.id.uppercased(), panel.label].compactMap { $0 }.joined(separator: " · ")).type(.headline).foregroundStyle(Color.ink)
            if let p = panel.image { ExamPictureView(picture: p, exams: model.exams) }
        }
    }
}

/// Two pictures on top of each other: the slider uncovers one or the other.
private struct PracticeSlider: View {
    let panels: [OwnQuestion.Panel], left: ExamPicture, right: ExamPicture
    @Environment(AppModel.self) private var model
    @State private var images: [UIImage] = []
    @State private var part = 0.5
    @State private var hasFailed = false
    var body: some View {
        if hasFailed { ForEach(panels) { PracticePanel(panel: $0) } } else {
            VStack(alignment: .leading, spacing: Space.s) {
                ZStack {
                    Color.white
                    if images.count == 2 {
                        Image(uiImage: images[1]).resizable().scaledToFit()
                        // Picture A lies on top, open as far as the slider stands.
                        ZStack { Color.white; Image(uiImage: images[0]).resizable().scaledToFit() }.mask(alignment: .leading) { GeometryReader { g in Rectangle().frame(width: g.size.width * part) } }
                        GeometryReader { g in Rectangle().fill(Color.brand).frame(width: 3).offset(x: g.size.width * part - 1.5) }.accessibilityHidden(true)
                    } else { ProgressView().tint(Color.night) }
                }
                .aspectRatio(left.width > 0 && left.height > 0 ? left.width / left.height : 1.6, contentMode: .fit).clipShape(.rect(cornerRadius: Size.inner))
                .accessibilityElement(children: .ignore).accessibilityLabel(Text(verbatim: name(0) + ", " + name(1)))
                Slider(value: $part) { Text("Slide between picture A and picture B") }.tint(Color.brand).accessibilityIdentifier("compare-slider")
                HStack { Text(verbatim: name(0)); Spacer(minLength: Space.m); Text(verbatim: name(1)) }.type(.headline).foregroundStyle(Color.ink)
            }
            .environment(\.layoutDirection, .leftToRight) // A stays on the left, as in the slider
            .task { if let a = await model.exams.picture(left), let b = await model.exams.picture(right) { images = [a, b] } else if !Task.isCancelled { hasFailed = true } }
        }
    }
    private func name(_ i: Int) -> String { [panels[i].id.uppercased(), panels[i].label].compactMap { $0 }.joined(separator: " · ") }
}

/// A picture with parts of it under covers. The one that is asked for opens with the answer.
private struct PracticeCovered: View {
    let picture: ExamPicture, boxes: [OwnQuestion.Box], target: String?, hidesAll: Bool, isOpen: Bool, answer: String?
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    @State private var hasFailed = false
    private var shape: CGFloat { picture.width > 0 && picture.height > 0 ? picture.width / picture.height : 1.6 }
    var body: some View {
        ZStack {
            Color.white // drawings are made for white paper
            if let image {
                Image(uiImage: image).resizable()
                GeometryReader { g in ForEach(boxes) { b in cover(b, in: g.size) } }
            } else if hasFailed {
                Button { Task { await load() } } label: { Label("Load the picture again", systemImage: "arrow.clockwise").type(.detail).foregroundStyle(Color.night).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
            } else { ProgressView().tint(Color.night) }
        }
        .aspectRatio(shape, contentMode: .fit).clipShape(.rect(cornerRadius: Space.m)).environment(\.layoutDirection, .leftToRight)
        .accessibilityElement(children: hasFailed ? .contain : .ignore).accessibilityLabel(picture.alt.map { Text(verbatim: $0) } ?? Text("Picture for the question")).accessibilityValue(isOpen ? Text(verbatim: answer ?? "") : Text("One part is covered"))
        .task { await load() }
    }
    @ViewBuilder private func cover(_ b: OwnQuestion.Box, in size: CGSize) -> some View {
        let isTarget = b.id == target
        if isTarget || hidesAll {
            let shape = b.isRound ? AnyShape(Ellipse()) : AnyShape(RoundedRectangle(cornerRadius: 4)), tone: Color = isTarget ? isOpen ? .clear : .brand : .muted
            ZStack {
                shape.fill(tone)
                if isTarget { if isOpen { shape.stroke(Color.right, lineWidth: 3) } else { Text(verbatim: "?").type(.headline).foregroundStyle(Color.onBrand) } }
            }
            .frame(width: b.w * size.width, height: b.h * size.height).position(x: (b.x + b.w / 2) * size.width, y: (b.y + b.h / 2) * size.height)
        }
    }
    private func load() async { hasFailed = false; image = await model.exams.picture(picture); hasFailed = image == nil && !Task.isCancelled }
}

// MARK: Giving an answer

private struct PracticeAnswerPart: View {
    let desk: PracticeDesk, item: PracticeItem
    var body: some View {
        switch item.question.kind {
        case .choice, .several, .trueFalse: PracticeOptions(desk: desk, item: item)
        case .compared where item.question.isMarked: PracticeOptions(desk: desk, item: item)
        case .statements: PracticeStatements(question: item.question, response: item.attempt?.response ?? desk.response(item.id), isOpen: item.isOpen, isFixed: item.attempt != nil || desk.isSending) { desk.give($0) }
        case .sum: PracticeSum(question: item.question, response: item.attempt?.response ?? desk.response(item.id), isFixed: item.attempt != nil || desk.isSending) { desk.give($0) }
        case .written: PracticeWritten(desk: desk, item: item)
        case .short:
            let words = item.attempt?.response.text ?? desk.response(item.id).text
            if !item.isOpen || !words.isEmpty { PracticeText(title: item.isOpen ? "What you wrote" : "Your answer, if you like to write it", text: Binding { words } set: { t in desk.give { $0.text = String(t.prefix(10_000)) } }, isFixed: item.isOpen).accessibilityIdentifier("practice-text") }
        case nil: Text("This kind of question cannot be shown in the app yet. You can go on to the next one.").type(.body).foregroundStyle(Color.muted).card()
        default: EmptyView()
        }
    }
}

struct PracticeText: View {
    let title: LocalizedStringResource
    @Binding var text: String
    var lines: ClosedRange<Int> = 3...12
    var isFixed = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $text, axis: .vertical) { Text(title) }.type(.body).foregroundStyle(Color.ink).lineLimit(lines).disabled(isFixed)
                .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
        }
    }
}

/// True and false stand in the reader's language; every other option is the student's own words.
func practiceOption(_ q: OwnQuestion, _ o: OwnQuestion.Option) -> Text {
    if q.kind == .trueFalse { return o.id == "true" ? Text("True") : Text("False") }
    if q.kind == .compared, case .compared(let panels, _) = q.media { return Text(verbatim: [o.id.uppercased(), panels.first { $0.id == o.id }?.label].compactMap { $0 }.joined(separator: " · ")) }
    return Text(verbatim: o.text)
}

private struct PracticeOptions: View {
    let desk: PracticeDesk, item: PracticeItem
    var body: some View {
        let q = item.question, given = item.attempt?.response ?? desk.response(q.id)
        VStack(alignment: .leading, spacing: Space.s) {
            if q.kind == .several, item.attempt == nil { Text("Choose all that are right").type(.detail).foregroundStyle(Color.muted) }
            ForEach(q.options) { o in
                PracticeOption(question: q, option: o, mark: PracticeMark(o.id, picked: given.selected.contains(o.id), key: q.key.right, isAnswered: item.attempt != nil), isShown: item.isOpen && item.attempt == nil && q.key.right?.contains(o.id) == true) {
                    withAnimation(Motion.quick) { desk.give { $0.pick(o.id, in: q) } }
                }
                .disabled(item.attempt != nil || desk.isSending)
            }
        }
    }
}
struct PracticeOption: View {
    let question: OwnQuestion, option: OwnQuestion.Option, mark: PracticeMark
    /// Shown before answering: this is a right one.
    let isShown: Bool
    let pick: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        let on = mark == .picked, ink: Color = on ? .onBrand : .ink
        Button(action: pick) {
            HStack(spacing: Space.m) {
                Image(systemName: symbol).font(.title3).foregroundStyle(on ? Color.onBrand : tone)
                VStack(alignment: .leading, spacing: Space.s) {
                    practiceOption(question, option).type(.body).foregroundStyle(ink)
                    if let p = question.optionPictures[option.id] { ExamPictureView(picture: p, exams: model.exams, opens: false).frame(maxHeight: 140) }
                    if let note { Text(note).type(.caption).foregroundStyle(tone) }
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: 56).background(on ? Color.brand : .card, in: .rect(cornerRadius: Size.inner))
            .overlay { if tone != .muted { RoundedRectangle(cornerRadius: Size.inner).strokeBorder(tone, lineWidth: 2) } }.contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityElement(children: .combine).accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton).accessibilityIdentifier("practice-option-\(option.id)")
    }
    private var isMany: Bool { question.kind == .several }
    private var symbol: String {
        switch mark {
        case .right, .missed: "checkmark.circle.fill"; case .wrong: "xmark.circle.fill"
        case .picked: isMany ? "checkmark.square.fill" : "largecircle.fill.circle"
        case .idle, .other: isMany ? "square" : "circle"
        }
    }
    private var tone: Color { switch mark { case .right, .missed: .right; case .wrong: .wrong; default: isShown ? .right : .muted } }
    private var note: LocalizedStringResource? { switch mark { case .right: "Your answer, right"; case .missed: "Right answer"; case .wrong: "Your answer"; default: isShown ? "Right answer" : nil } }
}

/// Every statement is true or false, or left out.
struct PracticeStatements: View {
    let question: OwnQuestion, response: PracticeResponse, isOpen: Bool, isFixed: Bool, give: ((inout PracticeResponse) -> Void) -> Void
    var body: some View {
        let q = question, r = response
        VStack(alignment: .leading, spacing: Space.s) {
            if !isFixed { hint(q).type(.detail).foregroundStyle(Color.muted) }
            ForEach(q.options) { o in
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(verbatim: o.text).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: Space.s) {
                        side(true, o, q, r); side(false, o, q, r)
                    }
                    if isOpen, let key = q.key.right { result(o, key: key, said: r.says(o.id)) }
                }
                .card()
            }
        }
    }
    private func hint(_ q: OwnQuestion) -> Text { q.penalty > 0 ? Text("A wrong one costs \(Text(q.penalty, format: .number)). Leave out what you are not sure of.") : Text("Say of each whether it is true or false.") }
    private func side(_ v: Bool, _ o: OwnQuestion.Option, _ q: OwnQuestion, _ r: PracticeResponse) -> some View {
        let on = r.says(o.id) == v
        return Button { withAnimation(Motion.quick) { give { $0.say(on ? nil : v, about: o.id, in: q) } } } label: {
            Text(v ? "True" : "False").type(.headline).foregroundStyle(on ? Color.onBrand : .ink).frame(maxWidth: .infinity, minHeight: Size.tap).background(on ? Color.brand : .track, in: .capsule).contentShape(.capsule)
        }
        .buttonStyle(PressStyle()).disabled(isFixed).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("practice-\(o.id)-\(v ? "true" : "false")")
    }
    private func result(_ o: OwnQuestion.Option, key: [String], said: Bool?) -> some View {
        let truth = key.contains(o.id), isRight = said == truth
        return Label { truth ? Text("This is true") : Text("This is false") } icon: { Image(systemName: said == nil ? "minus.circle" : isRight ? "checkmark.circle.fill" : "xmark.circle.fill") }
            .type(.detail).foregroundStyle(said == nil ? Color.muted : isRight ? .right : .wrong)
    }
}

struct PracticeSum: View {
    let question: OwnQuestion, response: PracticeResponse, isFixed: Bool, give: ((inout PracticeResponse) -> Void) -> Void
    var body: some View {
        let q = question, typed = response.selected.first ?? ""
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                TextField(text: Binding { typed } set: { t in give { $0.selected = t.isEmpty ? [] : [String(t.prefix(60))] } }) { Text("Your answer") }
                    .type(.title, digits: true).foregroundStyle(Color.ink).keyboardType(.numbersAndPunctuation).autocorrectionDisabled().submitLabel(.done).disabled(isFixed)
                    .environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("practice-number")
                if let u = q.sum?.unit, !u.isEmpty { Text(verbatim: u).type(.headline).foregroundStyle(Color.muted) }
            }
            .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner))
            if !isFixed {
                if !typed.isEmpty, OwnNumber.read(typed, unit: q.sum?.unit) == nil { Text("Write a number, for example 12.5.").type(.detail).foregroundStyle(Color.wrong) } else { Text("A comma, a point and your own digits all work.").type(.detail).foregroundStyle(Color.muted) }
            }
        }
    }
}

/// A written question: each part in words, then the points an examiner looks for, ticked by the student.
private struct PracticeWritten: View {
    let desk: PracticeDesk, item: PracticeItem
    var body: some View {
        let q = item.question, r = item.attempt?.response ?? desk.response(q.id), key = item.isOpen ? q.key.parts : nil
        VStack(alignment: .leading, spacing: Space.m) {
            if item.attempt == nil { PracticeTime(began: desk.began(q.id), took: desk.wrote(q.id), limit: q.minutes, marks: q.marks) }
            ForEach(q.parts) { p in part(p, key?.first { $0.id == p.id }, r) }
            if let key {
                let m = PracticeSelfMarks(key, ticked: r.ticked)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Your own marking: \(Text(m.earned, format: .number)) of \(Text(m.most, format: .number))").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("practice-own-marks")
                    Text("It comes from the points you ticked and is for you alone.").type(.detail).foregroundStyle(Color.muted)
                    if item.attempt == nil { Text("By your ticks this fits: \(Text(PracticeRating.suggested(m.earned, of: m.most).name)). You choose.").type(.detail).foregroundStyle(Color.muted) }
                }
                .card()
                if r.answers.values.contains(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) { ComparePart(question: q.id, answers: r.answers).id(q.id) }
            }
        }
    }
    private func part(_ p: OwnQuestion.Part, _ key: OwnQuestion.Part?, _ r: PracticeResponse) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(verbatim: "(\(p.id)) \(p.prompt)").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                Text("Marks: \(Text(p.marks, format: .number))").type(.caption, digits: true).foregroundStyle(Color.muted)
            }
            TextField(text: Binding { r.answers[p.id] ?? "" } set: { t in desk.give { $0.answers[p.id] = t.isEmpty ? nil : String(t.prefix(10_000)) } }, axis: .vertical) { Text("Write your answer to this part") }
                .type(.body).foregroundStyle(Color.ink).lineLimit(3...16).disabled(item.isOpen).padding(Space.m).background(Color.paper, in: .rect(cornerRadius: Space.m)).wholeBox().accessibilityIdentifier("practice-part-\(p.id)")
            if let key {
                Text("Tick what your answer has").type(.caption).foregroundStyle(Color.muted)
                ForEach(Array(key.points.enumerated()), id: \.offset) { i, words in tick("\(p.id).\(i)", words, r) }
                if let m = key.model, !m.isEmpty { Text("Model answer").type(.caption).foregroundStyle(Color.muted); Text(verbatim: m).type(.body).foregroundStyle(Color.ink); ReadAloudButton(words: m) }
            }
        }
        .card()
    }
    private func tick(_ id: String, _ words: String, _ r: PracticeResponse) -> some View {
        let on = r.ticked.contains(id)
        return Button { withAnimation(Motion.quick) { desk.give { x in if on { x.ticked.removeAll { $0 == id } } else { x.ticked.append(id) } } } } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) { Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Color.brand : .muted); Text(verbatim: words).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0) }.frame(minHeight: Size.tap).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(item.attempt != nil).accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("practice-tick-\(id)")
    }
}
private struct PracticeTime: View {
    let began: Date, took: Int?, limit: Int?, marks: Double
    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { c in
            let gone = took ?? max(0, Int(c.date.timeIntervalSince(began))), left = limit.map { $0 * 60 - gone }
            HStack(spacing: Space.s) {
                Image(systemName: "clock").accessibilityHidden(true)
                if let left { if left > 0 { Text("Left: \(Text(clock: left))") } else { Text("Time is up, over by: \(Text(clock: -left))") } } else { Text("Writing for: \(Text(clock: gone))") }
                Spacer(minLength: 0)
                Text("Marks in all: \(Text(marks, format: .number))").foregroundStyle(Color.muted)
            }
            .type(.detail, digits: true).foregroundStyle((left ?? 1) <= 0 ? Color.wrong : .ink)
        }
    }
}

// MARK: After the answer

private struct PracticeFeedback: View {
    let item: PracticeItem
    @State private var tells = false
    var body: some View {
        let q = item.question
        VStack(alignment: .leading, spacing: Space.m) {
            if let a = item.attempt {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Label { Text(a.result.words) } icon: { Image(systemName: a.result.symbol) }.type(.headline).foregroundStyle(a.result.tone).accessibilityIdentifier("practice-result")
                    if q.kind == .statements { let m = PracticeStatementMarks(q, a.response); Text("Marks: \(Text(m.earned, format: .number)) of \(q.options.count)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    if let n = note(a) { Text(n).type(.detail).foregroundStyle(Color.muted) }
                }
            } else if q.isMarked { Text("The answer is shown. Choose it to go on. This question does not count towards your accuracy.").type(.detail).foregroundStyle(Color.muted) }
            PracticeKey(question: q)
            if let a = item.attempt, !a.isRated, a.result != .correct, !a.response.selected.isEmpty, [.choice, .several, .trueFalse].contains(q.kind) { WhyWrongPart(attempt: a.id, question: q.id).id(a.id) }
            Button { tells = true } label: { Label("What is wrong with this question?", systemImage: "exclamationmark.bubble").type(.detail).foregroundStyle(Color.muted).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("practice-wrong")
                .sheet(isPresented: $tells) { WhatIsWrongSheet(question: q.id) {} }
        }
        .foregroundStyle(Color.ink).card()
    }
    private func note(_ a: PracticeAttempt) -> LocalizedStringResource? {
        if a.sawFirst { return "You saw the answer first, so this one does not count towards your accuracy." }
        if a.isRepeat { return "You answered this one before. Only first tries count towards your accuracy." }
        return nil
    }
}

/// What belongs to the answer: the right number, the model answer, why, and how to remember it.
struct PracticeKey: View {
    let question: OwnQuestion
    @Environment(AppModel.self) private var model
    var body: some View {
        let q = question, k = q.key
        Group {
            if q.kind == .sum, let s = k.sum, let right = s.answer {
                part("Right answer") {
                    Text(verbatim: [right.formatted(.number.precision(.significantDigits(1...10)).grouping(.never).locale(model.language.locale)), s.unit].compactMap { $0 }.joined(separator: " ")).type(.heading, digits: true)
                    if let r = s.range { Text("Counts as right: \(Text(r.lowerBound, format: .number.precision(.significantDigits(1...10)))) to \(Text(r.upperBound, format: .number.precision(.significantDigits(1...10))))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                }
            }
            if let m = k.model, !m.isEmpty, q.kind != .blanks, q.kind != .written { part(q.kind == .card ? "Back of the card" : "Model answer") { Text(verbatim: m).type(.body); ReadAloudButton(words: m) } }
            if k.explanation?.isEmpty == false || k.picture != nil {
                part("Explanation") { if let e = k.explanation, !e.isEmpty { Text(verbatim: e).type(.body) }; if let p = k.picture { ExamPictureView(picture: p, exams: model.exams) } }
            }
            if let m = k.mnemonic, !m.isEmpty { part("To remember it") { Text(verbatim: m).type(.body) } }
        }
        .foregroundStyle(Color.ink)
    }
    private func part(_ name: LocalizedStringResource, @ViewBuilder _ words: () -> some View) -> some View { VStack(alignment: .leading, spacing: Space.xs) { Text(name).type(.caption).foregroundStyle(Color.muted); words() }.textSelection(.enabled) }
}

private struct PracticeFoot: View {
    let desk: PracticeDesk, item: PracticeItem, isLast: Bool, rest: () -> Void
    var body: some View {
        let q = item.question
        VStack(spacing: Space.s) {
            if let t = desk.sendTrouble { TroubleText(trouble: t).foregroundStyle(Color.wrong).padding(Space.m).background(Color.card, in: .rect(cornerRadius: Space.m)) }
            if item.attempt == nil, item.isOpen, !q.isMarked, q.kind != nil { ratings }
            HStack(spacing: Space.s) {
                if (desk.run?.at ?? 0) > 0 {
                    Button { rest(); desk.go(to: (desk.run?.at ?? 1) - 1) } label: { Image(systemName: "chevron.backward").font(.headline).foregroundStyle(Color.ink).frame(width: Size.button, height: Size.button).contentShape(.circle) }
                        .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).disabled(desk.isSending).accessibilityLabel(Text("Previous question")).accessibilityIdentifier("practice-previous")
                }
                main(q)
            }
            if q.isMarked, item.attempt == nil, !item.isOpen {
                Button { rest(); Task { await desk.show() } } label: { Text("Show the answer (it will not count)").type(.detail).foregroundStyle(Color.brand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).contentShape(.capsule) }
                    .buttonStyle(.plain).glassEffect().disabled(desk.isShowing || desk.isSending).accessibilityIdentifier("practice-show")
            }
        }
    }
    @ViewBuilder private func main(_ q: OwnQuestion) -> some View {
        if item.attempt != nil {
            Button { rest(); desk.next() } label: { Text(isLast ? "See the result" : "Next question") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-next")
        } else if q.kind == nil {
            Button { desk.next() } label: { Text("Skip") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-next")
        } else if q.isMarked {
            Button { rest(); Task { await desk.send() } } label: { if desk.isSending { ProgressView().tint(Color.onBrand) } else { Text("Check my answer") } }
                .buttonStyle(MainButton()).disabled(desk.isSending || !desk.response(q.id).answers(q)).accessibilityIdentifier("practice-check")
        } else if !item.isOpen {
            Button { rest(); Task { await desk.show() } } label: { if desk.isShowing { ProgressView().tint(Color.onBrand) } else { Text(q.kind == .written ? "Done writing, show the points" : "Show the answer") } }
                .buttonStyle(MainButton()).disabled(desk.isShowing).accessibilityIdentifier("practice-show")
        }
    }
    private var ratings: some View {
        VStack(spacing: Space.s) {
            Text("How well did you remember it?").type(.headline).foregroundStyle(Color.ink)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Space.s), GridItem(.flexible(), spacing: Space.s)], spacing: Space.s) {
                ForEach(PracticeRating.allCases, id: \.self) { r in
                    Button { rest(); Task { await desk.rate(r) } } label: { Text(r.name) }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(desk.isSending).accessibilityIdentifier("practice-rate-\(r.rawValue)")
                }
            }
        }
        .padding(Space.m).background(Color.card, in: .rect(cornerRadius: Size.panel))
    }
}

// MARK: The end

private struct PracticeEnd: View {
    let desk: PracticeDesk, run: PracticeRun
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let s = run.score, again = run.session.items.enumerated().filter { $0.element.attempt?.isGood != true }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(run.session.isReview ? "Review finished" : "Practice finished").type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader).accessibilityIdentifier("practice-end")
                    if s.marked > 0 { Text("Right: \(Text(s.points, format: .number)) of \(s.marked)").type(.display, digits: true).foregroundStyle(Color.brand).accessibilityIdentifier("practice-score") } else { Text("Questions answered: \(s.answered)").type(.heading, digits: true).foregroundStyle(Color.brand) }
                }
                VStack(spacing: 0) {
                    line("Right", s.right, "checkmark.circle.fill", .right)
                    if s.partly > 0 { line("Partly right", s.partly, "circle.lefthalf.filled", .ink) }
                    line("Not right", s.wrong, "xmark.circle.fill", .wrong)
                    if s.rated > 0 { line("Rated by yourself", s.rated, "hand.thumbsup.fill", .brand) }
                    if s.shown > 0 { line("Answer seen first, not counted", s.shown, "eye", .muted) }
                }
                .rows()
                if run.session.isReview { Text("Every answer sets the day on which its question comes back.").type(.detail).foregroundStyle(Color.muted) } else if s.firstTries > 0 { Text("First tries that count towards your accuracy: \(s.firstTries)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                if !again.isEmpty {
                    SectionTitle(title: "Look at these again")
                    VStack(spacing: 0) {
                        ForEach(again, id: \.element.id) { i, x in
                            Button { desk.go(to: i) } label: { PracticeQuestionRow(question: x.question, line: x.attempt.map { Text($0.result.words) } ?? Text("Not answered")) }.buttonStyle(.plain).accessibilityIdentifier("practice-again-\(x.id)")
                            if i != again.last?.offset { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                    if s.wrong + s.partly > 0 {
                        NavigationLink { PracticeSessionPage(.new(PracticeSetup(course: run.session.course, focus: .missed))) } label: { Text("Practise what you missed") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("practice-missed")
                    }
                }
            }
            .page()
        }
        .softEdges().foot { Button { dismiss() } label: { Text("Done") }.buttonStyle(MainButton()).accessibilityIdentifier("practice-done") }
    }
    private func line(_ name: LocalizedStringResource, _ n: Int, _ symbol: String, _ tone: Color) -> some View {
        HStack(spacing: Space.m) { Image(systemName: symbol).foregroundStyle(tone).frame(width: 28).accessibilityHidden(true); Text(name).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Text(n, format: .number).type(.headline, digits: true).foregroundStyle(Color.ink) }
            .padding(.horizontal, Space.l).frame(minHeight: Size.tap).accessibilityElement(children: .combine)
    }
}

/// A question as a line of a list.
struct PracticeQuestionRow: View {
    let question: OwnQuestion, line: Text
    var body: some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) { Text(verbatim: question.line).type(.headline).foregroundStyle(Color.ink).lineLimit(2); line.type(.detail, digits: true).foregroundStyle(Color.muted).lineLimit(1) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if question.flaggedAt != nil { Image(systemName: "flag.fill").font(.footnote).foregroundStyle(Color.brand).accessibilityLabel(Text("Flagged")) }
            Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
