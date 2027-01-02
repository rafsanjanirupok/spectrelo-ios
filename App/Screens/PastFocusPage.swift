import AVFoundation
import SpectreloCore
import SwiftUI

/// The finished sessions of the focus timer, and a way to put a wrong start or end right.
struct PastFocusPage: View {
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[PastFocus]>()
    @State private var changes: PastFocus?
    var body: some View {
        SmallPage(title: "Recent sessions", line: Text("What the focus timer counted. Correct a session if the timer ran on by mistake.")) {
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let rows = all.value {
                if rows.isEmpty { EmptyCard(symbol: "timer", words: "Your finished sessions stand here.") } else {
                    Text("In total: \(rows.reduce(0) { $0 + $1.minutes }) min").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("focus-total")
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { s in
                            Button { changes = s } label: { row(s) }.buttonStyle(.plain).accessibilityHint(Text("Correct the times")).accessibilityIdentifier("session-\(s.id)")
                            if s.id != rows.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if all.trouble == nil { WaitingRows() }
        }
        .environment(\.timeZone, model.zone)
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { await load() }
        .sheet(item: $changes) { s in CorrectFocusSheet(session: s) { await load() } }
    }
    private func row(_ s: PastFocus) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("\(s.minutes) min").type(.headline, digits: true).foregroundStyle(Color.ink)
                Text(s.start, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()).type(.detail, digits: true).foregroundStyle(Color.muted)
                if let n = s.subject { Text(verbatim: n).type(.detail).foregroundStyle(Color.muted) }
                if s.isCorrected { Text("Corrected by you").type(.caption).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0)
            Image(systemName: "pencil").foregroundStyle(Color.brand).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private func load() async {
        LearningModel.shared.follow(model)
        do { all.take(try await LearningModel.shared.ask { try await $0.pastFocus(token: $1) }) } catch { all.fail(error) }
    }
}

private struct CorrectFocusSheet: View {
    let session: PastFocus
    let done: () async -> Void
    @State private var start: Date
    @State private var end: Date
    @Environment(AppModel.self) private var model
    init(session s: PastFocus, done: @escaping () async -> Void) {
        session = s
        self.done = done
        _start = State(initialValue: s.start)
        _end = State(initialValue: s.end)
    }
    var body: some View {
        let fits = PastFocus.fits(start, end), isNew = start != session.start || end != session.end
        PlanSheet(title: "Correct this session", save: "Save", canSave: fits && isNew, isChanged: isNew, work: {
            try await LearningModel.shared.ask { try await $0.correct(session, start: start, end: end, token: $1) }
            await done()
        }) {
            DatePicker(selection: $start, in: ...Date.now) { Text("Start").type(.body) }
            DatePicker(selection: $end, in: ...Date.now) { Text("End").type(.body) }
            if !fits { Text("The end must come after the start.").type(.detail).foregroundStyle(Color.wrong) }
            Text("A corrected session says so in the list.").type(.detail).foregroundStyle(Color.muted)
        }
        .environment(\.timeZone, model.zone)
    }
}

// MARK: Reading aloud

/// The phone's own voices: nothing leaves the phone, and no AI has a part in it.
@Observable
final class ReadsAloud: NSObject, AVSpeechSynthesizerDelegate {
    static let shared = ReadsAloud()
    private(set) var now: String?
    @ObservationIgnored private let voice = AVSpeechSynthesizer()
    override private init() { super.init(); voice.delegate = self }
    static func voice(for words: String) -> AVSpeechSynthesisVoice? {
        let language = Script.language(of: words)
        return AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(language + "-") }
    }
    func toggle(_ words: String) {
        let was = now
        stop()
        guard was != words, let v = Self.voice(for: words) else { return }
        let u = AVSpeechUtterance(string: words)
        u.voice = v
        now = words
        voice.speak(u)
    }
    func stop() { voice.stopSpeaking(at: .immediate); now = nil }
    nonisolated func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
        let said = u.speechString
        Task { @MainActor in if self.now == said { self.now = nil } }
    }
}

/// Reads some words aloud, or stops. Not there when the phone has no voice for their language.
struct ReadAloudButton: View {
    let words: String
    @State private var hasVoice = false
    var body: some View {
        let on = ReadsAloud.shared.now == words
        Group {
            if hasVoice {
                Button { ReadsAloud.shared.toggle(words) } label: { Label { on ? Text("Stop") : Text("Read aloud") } icon: { Image(systemName: on ? "stop.fill" : "speaker.wave.2") }.type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("read-aloud")
            }
        }
        .task(id: words) { hasVoice = !words.isEmpty && ReadsAloud.voice(for: words) != nil }
        .onDisappear { if ReadsAloud.shared.now == words { ReadsAloud.shared.stop() } }
    }
}
