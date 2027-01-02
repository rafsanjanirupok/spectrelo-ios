import AVFoundation
import CryptoKit
import SpectreloCore
import SwiftUI

/// Records a lecture, also with the screen locked and while other pages are open. What was recorded lies on the phone from the first second: a closed app loses nothing.
@Observable
@MainActor final class LectureRecorder: NSObject, AVAudioRecorderDelegate {
    static let shared = LectureRecorder()
    enum State: Equatable { case idle, on, paused, done }
    private(set) var state = State.idle
    private(set) var began = Date.now
    /// How long the finished one is.
    private(set) var seconds = 0.0
    private(set) var stopped = false
    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var owner = ""
    @ObservationIgnored private var watch: Task<Void, Never>?
    var isBusy: Bool { state == .on || state == .paused }
    var elapsed: Double { recorder?.currentTime ?? seconds }
    /// 0 to 1, how loud it is right now.
    var level: Double { guard state == .on, let r = recorder else { return 0 }; r.updateMeters(); return min(1, max(0, Double(r.averagePower(forChannel: 0) + 50) / 50)) }

    /// One place for every account: nobody finds what another one recorded on the same phone.
    private static func place(_ owner: String) -> URL {
        let name = SHA256.hash(data: Data(owner.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return URL.applicationSupportDirectory.appending(path: "recording-\(name).aac")
    }
    var file: URL { Self.place(owner) }

    /// Offers what was left behind unsaved.
    func look(for owner: String) {
        guard !isBusy, state != .done || owner != self.owner else { return }
        self.owner = owner; state = .idle
        guard let f = try? AVAudioFile(forReading: file), f.length > 0 else { return }
        seconds = Double(f.length) / f.processingFormat.sampleRate; began = (try? file.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .now
        if seconds >= 1 { state = .done } else { drop() }
    }
    /// Asks for the microphone the first time. False: it may not be used.
    func start() async -> Bool {
        guard state == .idle, await AVAudioApplication.requestRecordPermission() else { return false }
        do {
            ReadsAloud.shared.stop(); SoundPlayer.current?.pause()
            let s = AVAudioSession.sharedInstance(); try s.setCategory(.playAndRecord, options: [.defaultToSpeaker]); try s.setActive(true)
            try FileManager.default.createDirectory(at: .applicationSupportDirectory, withIntermediateDirectories: true)
            // A stream of small parts: what is there can be heard even when the app is ended in the middle.
            let r = try AVAudioRecorder(url: file, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000])
            r.delegate = self; r.isMeteringEnabled = true
            guard r.record() else { return false }
            var u = file, v = URLResourceValues(); v.isExcludedFromBackup = true; try? u.setResourceValues(v)
            try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: file.path)
            recorder = r; began = .now; stopped = false; state = .on; listen()
            return true
        } catch { return false }
    }
    func pause() { guard state == .on else { return }; recorder?.pause(); state = .paused }
    func goOn() { guard state == .paused, let r = recorder else { return }; try? AVAudioSession.sharedInstance().setActive(true); if r.record() { state = .on } }
    func stop() { guard isBusy, let r = recorder else { return }; seconds = r.currentTime; r.stop() }
    func drop() { recorder?.delegate = nil; recorder?.stop(); try? FileManager.default.removeItem(at: file); end(.idle) }

    /// A phone call stops the microphone: it is a pause, and it goes on by itself when the phone says so.
    private func listen() {
        watch?.cancel()
        watch = Task { [weak self] in
            for await n in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification).map({ n -> (Bool, Bool) in
                let kind = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, more = n.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
                return (kind == AVAudioSession.InterruptionType.began.rawValue, AVAudioSession.InterruptionOptions(rawValue: more).contains(.shouldResume))
            }) {
                if n.0 { self?.pause() } else if n.1 { self?.goOn() }
            }
        }
    }
    nonisolated func audioRecorderDidFinishRecording(_ r: AVAudioRecorder, successfully ok: Bool) { Task { @MainActor in self.finished() } }
    nonisolated func audioRecorderEncodeErrorDidOccur(_ r: AVAudioRecorder, error: (any Error)?) { Task { @MainActor in self.stopped = true; self.finished() } }
    private func finished() {
        guard isBusy else { return }
        let s = seconds; end(.idle); look(for: owner)
        if state == .idle, s >= 1 { seconds = s; state = .done }
    }
    private func end(_ s: State) {
        watch?.cancel(); recorder = nil; state = s; if s == .idle { seconds = 0 }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
    /// The same sound in the form players know best. Where that fails, the recording as it is.
    func ready() async -> (file: URL, type: String, ending: String) {
        let out = URL.temporaryDirectory.appending(path: "lecture-\(UUID().uuidString).m4a")
        if let e = AVAssetExportSession(asset: AVURLAsset(url: file), presetName: AVAssetExportPresetPassthrough), (try? await e.export(to: out, as: .m4a)) != nil { return (out, "audio/mp4", "m4a") }
        return (file, "audio/aac", "aac")
    }
}

/// Sounds that were heard, recorded or worked on here are kept for the next time; the phone may clear them when it needs room.
enum SoundFiles {
    private static var folder: URL { URL.cachesDirectory.appending(path: "recordings") }
    static func kept(_ r: Recording) -> URL? { let u = place(r); return FileManager.default.fileExists(atPath: u.path) ? u : nil }
    private static func place(_ r: Recording) -> URL { folder.appending(path: "\(r.id).\(r.ending)") }
    static func keep(_ f: URL, as r: Recording) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); let to = place(r)
        if FileManager.default.fileExists(atPath: to.path) { try FileManager.default.removeItem(at: f); return to }
        try FileManager.default.moveItem(at: f, to: to); try? FileManager.default.setAttributes([.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: to.path)
        return to
    }
    static func bring(_ r: Recording) async throws -> URL {
        if let u = kept(r) { return u }
        return try keep(try await PracticeModel.shared.ask { api, token in try await api.fetchSound(api.sound(of: r.id, token: token)) }, as: r)
    }
    static func forget(_ id: String) { for f in (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? [] where f.lastPathComponent.hasPrefix(id) { try? FileManager.default.removeItem(at: f) } }
    static func forgetAll() { try? FileManager.default.removeItem(at: folder) }
}
