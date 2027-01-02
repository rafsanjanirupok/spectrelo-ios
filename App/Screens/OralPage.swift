import AVFoundation
import SpectreloCore
import SwiftUI

extension OralRating {
    var name: LocalizedStringResource { switch self { case .got: "I had it"; case .partly: "Partly had it"; case .missed: "I did not have it" } }
    var symbol: String { switch self { case .got: "checkmark.circle"; case .partly: "circle.lefthalf.filled"; case .missed: "xmark.circle" } }
}
private struct SelfRatedNote: View {
    var body: some View { Text("You judge your own answers. It changes neither your practice numbers nor your reviews, and there is no total mark.").type(.detail).foregroundStyle(Color.muted) }
}
private struct OralCounts: View {
    let got: Int, partly: Int, missed: Int, unrated: Int
    var body: some View {
        FlowRow(spacing: Space.m) {
            Label { Text("Had it: \(got)") } icon: { Image(systemName: "checkmark.circle") }.foregroundStyle(Color.right)
            Label { Text("Partly: \(partly)") } icon: { Image(systemName: "circle.lefthalf.filled") }.foregroundStyle(Color.ink)
            Label { Text("Missed: \(missed)") } icon: { Image(systemName: "xmark.circle") }.foregroundStyle(Color.wrong)
            if unrated > 0 { Text("Not judged: \(unrated)").foregroundStyle(Color.muted) }
        }
        .type(.detail, digits: true)
    }
}

/// Practice for an oral exam: what to be asked, and the runs that were kept.
struct OralPage: View {
    private struct Runs: Identifiable { let id = UUID(); let run: OralRun }
    @Environment(AppModel.self) private var model
    @State private var setup = OralSetup()
    @State private var pool: OralPool?
    @State private var past = Loaded<[OralSession]>()
    @State private var runs: Runs?
    @State private var writes = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var gone: OralSession?
    var body: some View {
        let practice = PracticeModel.shared, chapters = setup.course.flatMap { practice.topics[$0] } ?? []
        SmallPage(title: "Viva practice", line: Text("Questions from your own bank. Answer aloud against the time, then judge yourself.")) {
            if practice.courses.value != nil, practice.inUse.isEmpty { EmptyCard(symbol: "tray", words: "Add a subject first, then write questions for it.") } else {
                VStack(alignment: .leading, spacing: Space.m) {
                    PracticeCoursePick(course: Binding { setup.course } set: { setup.course = $0; setup.chapters = []; pool = nil })
                    if !chapters.isEmpty {
                        Text("Chapters (optional)").type(.headline).foregroundStyle(Color.ink)
                        FlowRow(spacing: Space.s) { ForEach(chapters, id: \.id) { c in Choice(text: Text(verbatim: c.name), isOn: setup.chapters.contains(c.id)) { setup.pick(c.id) } } }
                    }
                    Stepper(value: $setup.count, in: OralSetup.counts) { Text("Questions: \(setup.count)").type(.body, digits: true) }.accessibilityIdentifier("oral-count")
                    PlanLine(name: "Time for each") { Picker(selection: $setup.seconds) { ForEach(OralSetup.times, id: \.self) { Text(clock: $0).tag($0) } } label: { Text("Time for each") } }
                    Toggle(isOn: $setup.records) { VStack(alignment: .leading, spacing: 0) { Text("Record my answers").type(.headline).foregroundStyle(Color.ink); Text("To hear yourself again. The recording stays on this phone and is gone when you move on.").type(.detail).foregroundStyle(Color.muted) } }.accessibilityIdentifier("oral-record")
                    if let pool {
                        if pool.available == 0 { Text("No questions for this choice. Write questions for the subject first, or your own exam question.").type(.detail).foregroundStyle(Color.wrong) }
                        else { Text("Questions to draw from: \(pool.available)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { begin() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Label("Start", systemImage: "play.fill") } }.buttonStyle(MainButton()).disabled(setup.course == nil || isBusy || pool?.available == 0).accessibilityIdentifier("oral-start")
                }
                .foregroundStyle(Color.ink).card()
                Button { writes = true } label: { Label("Write an exam question", systemImage: "square.and.pencil") }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(practice.inUse.isEmpty).accessibilityIdentifier("oral-write")
            }
            SelfRatedNote()
            if let gone {
                HStack(spacing: Space.m) {
                    Text("“\(Text(verbatim: gone.title))” is in the trash").type(.detail).foregroundStyle(Color.ink); Spacer(minLength: 0)
                    Button { act { try await $0.restore(oral: gone.id, token: $1) } then: { self.gone = nil } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                }
                .card(Space.m)
            }
            if let all = past.value, !all.isEmpty {
                SectionTitle(title: "Earlier runs")
                ForEach(all) { s in
                    NavigationLink { OralSessionPage(id: s.id) } label: {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(verbatim: s.title).type(.headline).foregroundStyle(Color.ink)
                            if let d = s.began { Text(d, format: .dateTime.day().month(.wide).year()).type(.detail).foregroundStyle(Color.muted) }
                            OralCounts(got: s.got, partly: s.partly, missed: s.missed, unrated: s.unrated)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading).card(Space.m)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("oral-\(s.id)")
                    .contextMenu { Button("Move to the trash", systemImage: "trash", role: .destructive) { act { try await $0.delete(oral: s.id, token: $1) } then: { gone = s } } }
                }
            } else if let t = past.trouble { TroubleCard(trouble: t) { Task { await load() } } }
        }
        .task(id: LearningModel.key(model)) { practice.follow(model); await practice.loadCourses(); if setup.course == nil, practice.inUse.count == 1 { setup.course = practice.inUse[0].id }; await load() }
        .task(id: "\(setup.course ?? "") \(setup.chapters) \(practice.changes)") {
            guard setup.course != nil else { return }
            await practice.loadTopics(of: setup.course); let s = setup
            if let p = try? await practice.ask({ try await $0.oralPool(s, token: $1) }), !Task.isCancelled { pool = p }
        }
        .refreshable { await load() }
        .fullScreenCover(item: $runs) { r in OralRunPage(run: r.run) { await load() } }
        .sheet(isPresented: $writes) { OwnQuestionEditor(given: Self.draft(setup)) { _ in } }
    }
    /// An exam question is a short answer with the mark the server knows it by.
    private static func draft(_ s: OralSetup) -> OwnQuestionDraft { var d = OwnQuestionDraft(course: s.course, topic: s.chapters.first, kind: .short); d.tags = ["viva"]; return d }
    private func load() async { do { past.take(try await PracticeModel.shared.ask { try await $0.orals(token: $1) }) } catch { past.fail(error) } }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: @escaping () -> Void) {
        trouble = nil; Task { do { try await PracticeModel.shared.ask(work); withAnimation(Motion.settle) { then() }; await load() } catch { trouble = SignInTrouble(error, google: false) } }
    }
    private func begin() {
        isBusy = true; trouble = nil; let s = setup
        Task { do { runs = .init(run: try await PracticeModel.shared.ask { try await $0.beginOral(s, token: $1) }) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// One question at a time.
private struct OralRunPage: View {
    let kept: () async -> Void
    @State private var run: OralRun
    @State private var voice = VoiceRecorder()
    @State private var recording: PostNote?
    @State private var noVoice = false
    @State private var asks = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    init(run: OralRun, kept: @escaping () async -> Void) { self.kept = kept; _run = State(initialValue: run) }
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    switch run.phase { case .ready: ready; case .answer: question; answering; case .review: question; review; case .over: over }
                }
                .page()
            }
            .softEdges().background(Color.paper).navigationTitle(run.phase == .answer || run.phase == .review ? Text("Question \(run.index + 1) of \(run.questions.count)") : Text("Viva practice")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) {
                Button { if run.phase == .ready { dismiss() } else { asks = true } } label: { Image(systemName: "xmark") }.disabled(isBusy).accessibilityLabel(Text("Close")).accessibilityIdentifier("oral-close")
            } }
        }
        .task(id: run.ends) {
            guard let e = run.ends else { return }
            try? await Task.sleep(for: .seconds(max(0, e.timeIntervalSinceNow))); guard !Task.isCancelled else { return }
            if run.tick(.now) { EndSounds.play(EndSounds.chosen); voice.stop() }
        }
        .sensoryFeedback(.warning, trigger: run.isTimeUp) { _, new in new }
        .onDisappear { voice.drop() }
        .examWindow(run.phase == .over ? "Leave without keeping this run?" : "Stop here?", isPresented: $asks, words: run.phase == .over ? Text("Your answers of this run are then gone.") : Text("The questions you reached can still be kept."), stay: ExamChoice(name: run.phase == .over ? "Stay" : "Keep going"), go: [run.phase == .over ? ExamChoice(name: "Throw it away") { dismiss() } : ExamChoice(name: "Stop here") { voice.drop(); recording = nil; withAnimation(Motion.settle) { run.stop(.now) } }])
        .interactiveDismissDisabled()
    }
    private var ready: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Ready?").type(.title).foregroundStyle(Color.ink)
            Text("Questions: \(run.questions.count). Time for each: \(Text(clock: run.setup.seconds)).").type(.body, digits: true).foregroundStyle(Color.ink)
            ForEach([LocalizedStringResource("Answer aloud, as if the examiner sat before you."), "A sound tells you when the time is over. You can also finish earlier.", "Then you see the answer and judge yourself."], id: \.key) { r in Label { Text(r) } icon: { Image(systemName: "checkmark").foregroundStyle(Color.brand) }.type(.body).foregroundStyle(Color.ink) }
            Button { start(first: true) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Begin") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("oral-begin")
        }
    }
    private var question: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if run.now.isOwn { Text("Your own exam question").type(.caption).foregroundStyle(Color.brand) }
            MathText(run.now.words, .heading).foregroundStyle(Color.ink).accessibilityIdentifier("oral-question")
            if let c = run.now.chapter { Text(verbatim: c.name).type(.detail).foregroundStyle(Color.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
    private var answering: some View {
        VStack(spacing: Space.l) {
            Group { if let left = run.left { Text(clock: Int(left.rounded(.up))).foregroundStyle(Color.muted) } else if let e = run.ends { Text(timerInterval: min(.now, e)...e, countsDown: true).foregroundStyle(Color.ink) } }
                .type(.display, digits: true).frame(maxWidth: .infinity).multilineTextAlignment(.center).accessibilityLabel(Text("Time left"))
            if voice.isOn { Label("This answer is being recorded", systemImage: "waveform").type(.detail).foregroundStyle(Color.wrong) }
            else if noVoice { Text("The microphone cannot be used, so this answer is not recorded. You can still answer aloud.").type(.detail).foregroundStyle(Color.muted) }
            Button { run.done(); voice.stop() } label: { Text("My answer is done") }.buttonStyle(MainButton()).accessibilityIdentifier("oral-done")
            if !voice.isOn { Button { if run.isPaused { run.resume(.now) } else { run.pause(.now) } } label: { run.isPaused ? Label("Go on", systemImage: "play.fill") : Label("Pause", systemImage: "pause.fill") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("oral-pause") }
            Text("Answer aloud. The answer is shown after you finish.").type(.detail).foregroundStyle(Color.muted)
        }
    }
    private var review: some View {
        let q = run.now
        return VStack(alignment: .leading, spacing: Space.l) {
            Text(run.isTimeUp ? "The time is over" : "Done before the time").type(.headline).foregroundStyle(Color.muted)
            OralAnswerPart(question: q, answer: Binding { run.answers[q.id] ?? OralAnswer() } set: { run.answers[q.id] = $0 }, recording: recording).id(q.id)
            Button { recording = nil; if run.isLast { withAnimation(Motion.settle) { run.next(.now) } } else { start(first: false) } } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text(run.isLast ? "Finish" : "Next question") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("oral-next")
        }
    }
    private var over: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            Text(run.wasStopped ? "You stopped early" : "You went through every question").type(.title).foregroundStyle(Color.ink)
            OralCounts(got: run.count(.got), partly: run.count(.partly), missed: run.count(.missed), unrated: run.count(nil)).card()
            SelfRatedNote()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { keep() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Keep this run") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("oral-keep")
        }
    }
    /// The time waits for the microphone: the phone may ask for it first.
    private func start(first: Bool) {
        isBusy = true; noVoice = false; let place = first ? 0 : run.index + 1
        Task {
            if run.setup.records { noVoice = await !voice.start(most: Double(run.setup.seconds) + 5) { n in if run.index == place, run.phase == .review { recording = n } } }
            withAnimation(Motion.settle) { if first { run.begin(.now) } else { run.next(.now) } }; isBusy = false
        }
    }
    private func keep() {
        isBusy = true; trouble = nil; let r = run
        Task { do { _ = try await PracticeModel.shared.ask { try await $0.keep(oral: r, token: $1) }; await kept(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The answer to hold one's own against, and one's own judgement.
private struct OralAnswerPart: View {
    let question: OralQuestion
    @Binding var answer: OralAnswer
    let recording: PostNote?
    @Environment(AppModel.self) private var model
    @State private var player: AVAudioPlayer?
    @State private var isWriting = false
    @State private var says: LocalizedStringResource?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("The answer to compare with").type(.headline).foregroundStyle(Color.ink)
                if question.points.isEmpty {
                    if let m = question.model { MathText(m, .body).foregroundStyle(Color.ink) }
                    ForEach(question.right, id: \.self) { MathText($0, .body).foregroundStyle(Color.ink) }
                    if question.model == nil, question.right.isEmpty { Text("No answer was written for this question. Judge yourself by what you know.").type(.detail).foregroundStyle(Color.muted) }
                } else {
                    Text("Tick what you said: \(answer.ticked.count) of \(question.points.count)").type(.detail, digits: true).foregroundStyle(Color.muted)
                    ForEach(Array(question.points.enumerated()), id: \.offset) { i, p in Choice(text: Text(verbatim: p), isOn: answer.ticked.contains(i)) { if answer.ticked.contains(i) { answer.ticked.remove(i) } else { answer.ticked.insert(i) } }.accessibilityIdentifier("oral-point-\(i)") }
                }
                if let e = question.explanation { MathText(e, .detail).foregroundStyle(Color.muted) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).card()
            Text("How did it go?").type(.headline).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) { ForEach(OralRating.allCases, id: \.self) { r in Choice(text: Text(r.name), isOn: answer.rating == r) { answer.rating = answer.rating == r ? nil : r }.accessibilityIdentifier("oral-\(r.rawValue)") } }
            if let recording {
                VStack(alignment: .leading, spacing: Space.s) {
                    Button { play(recording) } label: { Label(player == nil ? "Hear my answer" : "Stop", systemImage: player == nil ? "play.fill" : "stop.fill").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                    if SpeechWords.helper(model.language.rawValue) != nil, answer.words.isEmpty { Button { write(recording) } label: { if isWriting { ProgressView() } else { Label("Turn it into words on this phone", systemImage: "text.quote").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) } }.buttonStyle(.plain).disabled(isWriting) }
                }
            }
            if let says { Text(says).type(.detail).foregroundStyle(Color.wrong) }
            PracticeText(title: "What I said, in words (optional)", text: $answer.words, lines: 2...10).accessibilityIdentifier("oral-words")
            if !answer.words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Toggle(isOn: $answer.keepsWords) { Text("Keep these words with the run").type(.body).foregroundStyle(Color.ink) }
                let q = question, said = answer.words
                if q.model != nil || !q.right.isEmpty {
                    AIAsk(title: "Compare with the model answer", id: "oral-compare", line: Text("Your words and the model answer go to AI. It gives no mark, and it can be wrong.")) { api, key, _ in try await api.compare(oral: q.id, version: q.version, words: said, token: key) } shown: { r, again in
                        VStack(alignment: .leading, spacing: Space.m) {
                            points("You covered", r.covered, "checkmark.circle", .right); points("You left out", r.missed, "xmark.circle", .wrong); points("AI is not sure", r.unsure, "questionmark.circle", .muted)
                            AIFoot(feature: .other, id: "viva:\(q.id)", answer: (r.covered.map { "✓ " + $0 } + r.missed.map { "✗ " + $0 } + r.unsure.map { "? " + $0 }).joined(separator: "\n"), hasPages: false)
                            again
                        }
                        .card()
                    }
                }
            }
        }
        .onDisappear { player?.stop() }
    }
    @ViewBuilder private func points(_ t: LocalizedStringResource, _ all: [String], _ symbol: String, _ c: Color) -> some View {
        if !all.isEmpty { VStack(alignment: .leading, spacing: Space.xs) { Label { Text(t) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(c); ForEach(all, id: \.self) { Text(verbatim: $0).type(.body).foregroundStyle(Color.ink) } } }
    }
    private func play(_ n: PostNote) {
        if let player { player.stop(); self.player = nil; return }
        guard let p = try? AVAudioPlayer(data: n.data) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); player = p; p.play()
        Task { try? await Task.sleep(for: .seconds(p.duration)); if player === p { player = nil } }
    }
    private func write(_ n: PostNote) {
        isWriting = true; says = nil; let language = model.language.rawValue
        Task {
            if await SpeechWords.isAllowed() {
                let w = (try? await SpeechWords.words(in: n.data, language)) ?? ""
                if w.isEmpty { says = "No words were heard. You can write them yourself." } else { answer.words = w }
            } else { says = "The phone may not turn speech into words. You can allow it in the phone's settings." }
            isWriting = false
        }
    }
}

struct OralSessionPage: View {
    let id: String
    @State private var session = Loaded<OralSession>()
    var body: some View {
        SmallPage(title: "Viva practice", line: session.value.map { Text(verbatim: $0.title) } ?? Text("Earlier runs")) {
            if let s = session.value {
                OralCounts(got: s.got, partly: s.partly, missed: s.missed, unrated: s.unrated).card()
                ForEach(Array(s.items.enumerated()), id: \.offset) { i, x in
                    VStack(alignment: .leading, spacing: Space.s) {
                        MathText(x.words, .headline).foregroundStyle(Color.ink)
                        if let r = x.rating { Label { Text(r.name) } icon: { Image(systemName: r.symbol) }.type(.detail).foregroundStyle(r == .got ? Color.right : r == .missed ? .wrong : .ink) } else { Text("Not judged").type(.detail).foregroundStyle(Color.muted) }
                        if x.points.isEmpty {
                            if let m = x.model { MathText(m, .body).foregroundStyle(Color.ink) }
                            ForEach(x.right, id: \.self) { MathText($0, .body).foregroundStyle(Color.ink) }
                        } else { ForEach(Array(x.points.enumerated()), id: \.offset) { n, p in let on = x.ticked.contains(n); Label { Text(verbatim: p) } icon: { Image(systemName: on ? "checkmark.circle.fill" : "circle") }.type(.body).foregroundStyle(on ? Color.right : .muted).accessibilityAddTraits(on ? .isSelected : []) } }
                        if let w = x.said { Text("What I said").type(.headline).foregroundStyle(Color.ink); Text(verbatim: w).type(.body).foregroundStyle(Color.ink) }
                        if x.isGone { Text("This question was deleted since. Only its words are kept here.").type(.detail).foregroundStyle(Color.muted) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).card()
                }
            } else if let t = session.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
        }
        .task { await load() }
    }
    private func load() async { do { session.take(try await PracticeModel.shared.ask { [id] in try await $0.oral(id, token: $1) }) } catch { session.fail(error) } }
}
