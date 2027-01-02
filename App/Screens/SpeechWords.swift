import Foundation
import Speech

/// Turns a recording into words on the phone itself. Nothing is sent anywhere; without that, it is not offered.
nonisolated enum SpeechWords {
    /// The languages an answer may be spoken in, with the voices of the phone that can do it alone.
    static func helper(_ language: String) -> SFSpeechRecognizer? {
        let names = switch language { case "bn": ["bn-BD", "bn-IN"]; case "ar": ["ar-SA", "ar-AE"]; default: ["en-US", "en-GB"] }
        return names.lazy.compactMap { SFSpeechRecognizer(locale: Locale(identifier: $0)) }.first { $0.supportsOnDeviceRecognition }
    }
    static func isAllowed() async -> Bool {
        await withCheckedContinuation { c in SFSpeechRecognizer.requestAuthorization { @Sendable s in c.resume(returning: s == .authorized) } }
    }
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var parts: [String] = []
        private var isOver = false
        /// The phone hands long recordings over in pieces; the last one closes it. nil: go on listening.
        func take(_ words: String?, closes: Bool, isLast: Bool) -> String? {
            lock.withLock {
                guard !isOver else { return nil }
                if let words, !words.isEmpty, closes || (isLast && parts.isEmpty) { parts.append(words) }
                guard isLast else { return nil }
                isOver = true; return parts.joined(separator: " ")
            }
        }
    }
    static func words(in recording: Data, _ language: String) async throws -> String {
        guard let helper = helper(language) else { throw CocoaError(.featureUnsupported) }
        let file = URL.temporaryDirectory.appending(path: "words-\(UUID().uuidString).m4a"); try recording.write(to: file, options: .completeFileProtection)
        defer { try? FileManager.default.removeItem(at: file) }
        let ask = SFSpeechURLRecognitionRequest(url: file); ask.requiresOnDeviceRecognition = true; ask.addsPunctuation = true
        let heard = Heard()
        let all: String = await withCheckedContinuation { c in
            _ = helper.recognitionTask(with: ask) { @Sendable result, error in
                let words = result?.bestTranscription.formattedString, closes = result?.speechRecognitionMetadata != nil, isLast = result?.isFinal == true || error != nil
                if let all = heard.take(words, closes: closes, isLast: isLast) { c.resume(returning: all) }
            }
        }
        return withExtendedLifetime(helper) { all }
    }
}
