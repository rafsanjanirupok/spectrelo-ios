import AVFoundation
import PhotosUI
import SpectreloCore
import SwiftUI

/// Records one voice note, three minutes at most.
@Observable
final class VoiceRecorder: NSObject, AVAudioRecorderDelegate {
    private(set) var isOn = false
    private(set) var began = Date.now
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var done: ((PostNote?) -> Void)?
    static let most: TimeInterval = 180

    /// Asks for the microphone the first time. False: it may not be used.
    func start(most: TimeInterval = VoiceRecorder.most, _ done: @escaping (PostNote?) -> Void) async -> Bool {
        guard await AVAudioApplication.requestRecordPermission() else { return false }
        let file = URL.temporaryDirectory.appending(path: "voice-\(UUID().uuidString).m4a")
        do {
            ReadsAloud.shared.stop()
            try AVAudioSession.sharedInstance().setCategory(.playAndRecord, options: [.defaultToSpeaker]); try AVAudioSession.sharedInstance().setActive(true)
            let r = try AVAudioRecorder(url: file, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
            r.delegate = self
            guard r.record(forDuration: most) else { return false }
            recorder = r; self.done = done; began = .now; isOn = true
            return true
        } catch { return false }
    }
    func stop() { recorder?.stop() }
    /// Thrown away without being kept.
    func drop() { done = nil; recorder?.stop() }
    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully ok: Bool) {
        let file = r.url
        Task { @MainActor in self.ended(file, ok) }
    }
    private func ended(_ file: URL, _ ok: Bool) {
        let seconds = Int(Date.now.timeIntervalSince(began).rounded()), say = done
        recorder = nil; done = nil; isOn = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        defer { try? FileManager.default.removeItem(at: file) }
        guard let say else { return }
        say(ok ? (try? Data(contentsOf: file)).map { PostNote(voice: $0, seconds: max(1, seconds)) } : nil)
    }
}

/// One photo or one voice note beside the words of a question or an answer.
struct PostNotePicker: View {
    @Binding var note: PostNote?
    @State private var voice = VoiceRecorder()
    @State private var scans = false
    @State private var chooses = false
    @State private var chosen: [PhotosPickerItem] = []
    @State private var isReading = false
    @State private var player: AVAudioPlayer?
    @State private var says: LocalizedStringResource?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let note { shown(note) } else if voice.isOn {
                HStack(spacing: Space.m) {
                    Image(systemName: "waveform").foregroundStyle(Color.wrong).symbolEffect(.variableColor.iterative).accessibilityHidden(true)
                    Text(timerInterval: voice.began...voice.began.addingTimeInterval(VoiceRecorder.most), countsDown: false).type(.headline, digits: true).foregroundStyle(Color.ink)
                    Spacer(minLength: 0)
                    Button { voice.stop() } label: { Label("Stop recording", systemImage: "stop.fill").type(.headline).foregroundStyle(Color.wrong).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("voice-stop")
                }
                .card(Space.m)
            } else {
                FlowRow(spacing: Space.s) {
                    if PageScanner.isHere { way("Take a photo", "camera", "note-camera") { scans = true } }
                    way("Choose a photo", "photo", "note-photo") { if UserDefaults.standard.string(forKey: "camera") == "made-up" { read([UIImage(data: MadeUpPaper.page(0))].compactMap { $0 }) } else { chooses = true } }
                    way("Record your voice", "mic", "note-voice") { record() }
                    if isReading { ProgressView() }
                }
            }
            if let says { Text(says).type(.detail).foregroundStyle(Color.wrong) }
        }
        .fullScreenCover(isPresented: $scans) { PageScanner { read(Array($0.prefix(1))) }.ignoresSafeArea() }
        .photosPicker(isPresented: $chooses, selection: $chosen, maxSelectionCount: 1, matching: .images)
        .onChange(of: chosen) { _, c in guard !c.isEmpty else { return }; chosen = []; isReading = true; Task { read(await Pages.pictures(c)) } }
        .onDisappear { voice.drop(); player?.stop() }
    }
    private func way(_ words: LocalizedStringResource, _ symbol: String, _ id: String, _ act: @escaping () -> Void) -> some View {
        Button { says = nil; act() } label: { Label { Text(words) } icon: { Image(systemName: symbol) }.type(.detail).foregroundStyle(Color.brand).padding(.horizontal, Space.m).frame(minHeight: Size.tap).background(Color.track, in: .capsule) }
            .buttonStyle(PressStyle()).disabled(isReading).accessibilityIdentifier(id)
    }
    private func shown(_ n: PostNote) -> some View {
        HStack(spacing: Space.m) {
            if let s = n.seconds {
                Button { play(n) } label: { Label { Text("Voice note, \(Text(clock: s))") } icon: { Image(systemName: player == nil ? "play.fill" : "stop.fill") }.type(.headline, digits: true).foregroundStyle(Color.ink).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("voice-play")
            } else if let p = UIImage(data: n.data) { Image(uiImage: p).resizable().scaledToFit().frame(maxHeight: 120).clipShape(.rect(cornerRadius: Size.inner)).accessibilityLabel(Text("Photo")) }
            Spacer(minLength: 0)
            Button { player?.stop(); player = nil; withAnimation(Motion.quick) { note = nil } } label: { Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Remove")).accessibilityIdentifier("note-remove")
        }
        .card(Space.m)
    }
    private func read(_ all: [UIImage]) {
        isReading = true
        Task { if let d = await Pages.jpegs(all).first, d.count <= PostNote.mostBytes { withAnimation(Motion.settle) { note = PostNote(photo: d) } } else if !all.isEmpty { says = "This photo cannot be used. Choose another one." }; isReading = false }
    }
    private func record() {
        Task { if await voice.start({ n in withAnimation(Motion.settle) { note = n }; if n == nil { says = "The recording did not work. Try again." } }) == false { says = "The microphone cannot be used. You can allow it in the phone's Settings." } }
    }
    private func play(_ n: PostNote) {
        if let player { player.stop(); self.player = nil; return }
        guard let p = try? AVAudioPlayer(data: n.data) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); player = p; p.play()
        Task { try? await Task.sleep(for: .seconds(p.duration)); if player === p { player = nil } }
    }
}
