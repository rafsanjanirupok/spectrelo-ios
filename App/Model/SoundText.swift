import AVFoundation
import Speech
import SpectreloCore

/// Turns a long recording into timed lines on the phone itself, with Apple's speech. Nothing is sent.
nonisolated enum SoundText {
    enum Fault: Error { case language, sound }
    enum Step: Equatable, Sendable { case readying, hearing(Double) }
    private static func wish(_ l: String) -> Locale { Locale(identifier: l == "bn" ? "bn_BD" : l == "ar" ? "ar_SA" : "en_US") }
    static func canHear(_ l: String) async -> Bool {
        if await SpeechTranscriber.supportedLocale(equivalentTo: wish(l)) != nil { return true }
        return await DictationTranscriber.supportedLocale(equivalentTo: wish(l)) != nil
    }
    @concurrent static func lines(in file: URL, _ l: String, tell: @escaping @Sendable (Step) -> Void) async throws -> [HeardLine] {
        guard let audio = try? AVAudioFile(forReading: file), audio.length > 0 else { throw Fault.sound }
        let all = Double(audio.length) / audio.processingFormat.sampleRate
        if let place = await SpeechTranscriber.supportedLocale(equivalentTo: wish(l)) {
            let t = SpeechTranscriber(locale: place, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
            let hears = Task { () throws -> [HeardLine] in
                var out: [HeardLine] = []
                for try await r in t.results { out.append(line(r.text, r.range)); tell(.hearing(min(1, r.range.end.seconds / all))) }
                return out
            }
            return try await run(t, audio, hears, tell)
        }
        guard let place = await DictationTranscriber.supportedLocale(equivalentTo: wish(l)) else { throw Fault.language }
        let t = DictationTranscriber(locale: place, contentHints: [], transcriptionOptions: [.punctuation], reportingOptions: [], attributeOptions: [.audioTimeRange, .transcriptionConfidence])
        let hears = Task { () throws -> [HeardLine] in
            var out: [HeardLine] = []
            for try await r in t.results { out.append(line(r.text, r.range)); tell(.hearing(min(1, r.range.end.seconds / all))) }
            return out
        }
        return try await run(t, audio, hears, tell)
    }
    private static func line(_ words: AttributedString, _ at: CMTimeRange) -> HeardLine {
        let sure = words.runs.compactMap { $0.transcriptionConfidence }
        return HeardLine(start: at.start.seconds, end: at.end.seconds, text: String(words.characters), sureness: sure.isEmpty ? nil : sure.reduce(0, +) / Double(sure.count))
    }
    private static func run(_ module: any SpeechModule, _ audio: sending AVAudioFile, _ hears: Task<[HeardLine], any Error>, _ tell: @Sendable (Step) -> Void) async throws -> [HeardLine] {
        tell(.readying)
        if let more = try await AssetInventory.assetInstallationRequest(supporting: [module]) { try await more.downloadAndInstall() }
        try Task.checkCancellation(); tell(.hearing(0))
        let mind = SpeechAnalyzer(modules: [module])
        return try await withTaskCancellationHandler {
            do {
                if let last = try await mind.analyzeSequence(from: audio) { try await mind.finalizeAndFinish(through: last) } else { await mind.cancelAndFinishNow() }
                try Task.checkCancellation(); return HeardLine.tidy(try await hears.value)
            } catch { hears.cancel(); await mind.cancelAndFinishNow(); throw error }
        } onCancel: { hears.cancel(); Task { await mind.cancelAndFinishNow() } }
    }

    /// A piece of the sound as a small plain file, for a server that cannot cut it itself.
    @concurrent static func piece(of file: URL, from: Double, seconds: Double) async throws -> Data {
        let asset = AVURLAsset(url: file)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw Fault.sound }
        let reader = try AVAssetReader(asset: asset), rate = 16_000
        let out = AVAssetReaderTrackOutput(track: track, outputSettings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false])
        reader.timeRange = CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 600), duration: CMTime(seconds: seconds, preferredTimescale: 600)); reader.add(out)
        guard reader.startReading() else { throw Fault.sound }
        var samples = Data()
        while let b = out.copyNextSampleBuffer() { try Task.checkCancellation(); if let d = try b.dataBuffer?.dataBytes() { samples.append(d) } }
        guard reader.status == .completed, !samples.isEmpty else { throw Fault.sound }
        return Wave.file(samples.prefix(Int(seconds) * rate * 2), rate: rate)
    }
    static func seconds(of file: URL) async -> Double? { guard let s = try? await AVURLAsset(url: file).load(.duration).seconds, s.isFinite, s > 0 else { return nil }; return s }
}
