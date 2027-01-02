import AVFoundation
import MediaPlayer
import SpectreloCore
import SwiftUI

/// Plays one recording: with speed, from where one stopped, and from the lock screen.
@Observable
final class SoundPlayer {
    private(set) static weak var current: SoundPlayer?
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var isPlaying = false
    private(set) var isLoading = false
    private(set) var trouble: SignInTrouble?
    /// Told once: playing cannot begin while a lecture is being recorded.
    private(set) var refusals = 0
    var speed = UserDefaults.standard.object(forKey: "sound-speed") as? Double ?? 1 { didSet { UserDefaults.standard.set(speed, forKey: "sound-speed"); player?.defaultRate = Float(speed); if isPlaying { player?.rate = Float(speed) }; tell() } }
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var player: AVPlayer?
    @ObservationIgnored private var ticks: Any?
    @ObservationIgnored private var watch: [Task<Void, Never>] = []
    @ObservationIgnored private var keys: [(MPRemoteCommand, Any)] = []
    @ObservationIgnored private var said = -100.0
    @ObservationIgnored private var renewals = 0

    func show(_ r: Recording) {
        if recording == nil { time = r.goesOn; said = r.goesOn }
        recording = r; if length == 0 { length = r.seconds ?? 0 }
    }
    func toggle() { isPlaying ? pause() : play() }
    func play() {
        guard !LectureRecorder.shared.isBusy else { refusals += 1; return }
        if player == nil { Task { await open() }; return }
        if length > 0, time > length - 0.5 { go(to: 0) }
        if let other = Self.current, other !== self { other.pause() }
        ReadsAloud.shared.stop(); Self.current = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio); try? AVAudioSession.sharedInstance().setActive(true)
        player?.defaultRate = Float(speed); player?.play(); isPlaying = true; listen(); tell()
    }
    func pause() { player?.pause(); isPlaying = false; keep(); tell() }
    func skip(_ s: Double) { go(to: time + s) }
    func go(to t: Double) {
        let t = max(0, length > 0 ? min(t, length) : t); time = t
        player?.seek(to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero); keep(); tell()
    }
    func play(from t: Double) { go(to: t); if !isPlaying { play() } }

    /// From the phone when the sound is here; else as it comes in.
    private func open() async {
        guard let r = recording, !isLoading else { return }
        isLoading = true; trouble = nil; defer { isLoading = false }
        do {
            let url: URL
            if let k = SoundFiles.kept(r) { url = k } else if PracticeModel.shared.isMadeUp { url = try await SoundFiles.bring(r) } else { url = try await PracticeModel.shared.ask { try await $0.sound(of: r.id, token: $1) } }
            guard recording != nil else { return }
            let item = AVPlayerItem(asset: AVURLAsset(url: url)); item.audioTimePitchAlgorithm = .timeDomain
            let p = AVPlayer(playerItem: item); player = p
            await p.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            ticks = p.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 4), queue: .main) { [weak self] t in MainActor.assumeIsolated { self?.tick(t.seconds) } }
            watch.append(Task { [weak self] in for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item).map({ _ in () }) { self?.isPlaying = false; self?.keep(); self?.tell() } })
            // The way to the sound ends after ten minutes: a new one is fetched, and it goes on from here.
            watch.append(Task { [weak self] in for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.failedToPlayToEndTimeNotification, object: item).map({ _ in () }) { await self?.renew() } })
            watch.append(Task { [weak self] in
                for await isBegun in NotificationCenter.default.notifications(named: AVAudioSession.interruptionNotification).map({ $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue }) where isBegun { if self?.isPlaying == true { self?.pause() } }
            })
            watch.append(Task { [weak self] in
                while let status = self?.player?.currentItem?.status, !Task.isCancelled {
                    if status == .failed { await self?.renew(); return }
                    if status == .readyToPlay { if let s = try? await item.asset.load(.duration).seconds, s.isFinite, s > 0 { self?.length = s; self?.tell() }; return }
                    try? await Task.sleep(for: .milliseconds(200))
                }
            })
            play()
        } catch { trouble = SignInTrouble(error, google: false) }
    }
    private func renew() async {
        let wasOn = isPlaying; shut(); isPlaying = false; renewals += 1
        guard renewals < 4, wasOn else { trouble = SignInTrouble(APIError.unreadable(status: 0), google: false); return }
        await open()
    }
    private func tick(_ t: Double) {
        guard isPlaying, t.isFinite else { return }
        time = t; if renewals > 0, player?.timeControlStatus == .playing { renewals = 0 }
        if abs(t - said) > 15 { keep() }
    }
    /// The place is kept on the server, so another device goes on from here.
    private func keep() {
        guard let r = recording, abs(time - said) > 0.5 else { return }
        said = time; let t = time, l = length > 0 ? length : nil
        Task { try? await PracticeModel.shared.ask { try await $0.heard(recording: r.id, at: t, of: l, token: $1) } }
    }
    private func shut() { if let ticks { player?.removeTimeObserver(ticks) }; ticks = nil; watch.forEach { $0.cancel() }; watch = []; player?.pause(); player = nil }
    func close() {
        if isPlaying { pause() } else { keep() }
        shut(); for (c, k) in keys { c.removeTarget(k) }; keys = []
        if Self.current === self { Self.current = nil; MPNowPlayingInfoCenter.default().nowPlayingInfo = nil; try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        recording = nil
    }

    private func tell() {
        guard Self.current === self, let r = recording else { return }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [MPMediaItemPropertyTitle: r.title, MPMediaItemPropertyArtist: r.courseName ?? "Spectrelo", MPMediaItemPropertyPlaybackDuration: length, MPNowPlayingInfoPropertyElapsedPlaybackTime: time, MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? speed : 0, MPNowPlayingInfoPropertyDefaultPlaybackRate: speed]
    }
    private func listen() {
        guard keys.isEmpty else { return }
        let c = MPRemoteCommandCenter.shared(); c.skipForwardCommand.preferredIntervals = [10]; c.skipBackwardCommand.preferredIntervals = [10]
        func on(_ k: MPRemoteCommand, _ act: @escaping @MainActor (SoundPlayer) -> Void) { keys.append((k, k.addTarget { [weak self] _ in Task { @MainActor in if let self { act(self) } }; return .success })) }
        on(c.playCommand) { $0.play() }; on(c.pauseCommand) { $0.pause() }; on(c.togglePlayPauseCommand) { $0.toggle() }; on(c.skipForwardCommand) { $0.skip(10) }; on(c.skipBackwardCommand) { $0.skip(-10) }
    }
}
