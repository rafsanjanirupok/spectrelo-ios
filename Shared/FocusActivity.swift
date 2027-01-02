import ActivityKit
import AppIntents
import Foundation
import os

/// The study timer outside the app: what the Dynamic Island and the Lock Screen show. Compiled into the app and the widget.
nonisolated struct FocusAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable, Sendable {
        /// The count as if it had never been paused; the system draws it without waking the app.
        var start: Date, end: Date
        /// Seconds left, while paused; seconds studied when it counts upwards.
        var left: Double?
        /// Counts upwards, without an end.
        var isOpen: Bool?
        /// The topic, its subject, and the subject's colour.
        var title: String, subject: String, colour: UInt32
        /// The app's words in the student's language, which may not be the phone's.
        var words: [String: String], language: String, isRightToLeft: Bool
        var part: Double { let all = max(1, end.timeIntervalSince(start)); return min(1, max(0, 1 - (left ?? all) / all)) }
    }
}

/// The buttons outside the app. The system runs them inside the app, also when it is closed; the widget only draws them.
struct FocusIntent: LiveActivityIntent {
    enum Act: String { case hold, more, finish }
    static let title: LocalizedStringResource = "Study timer"
    static let isDiscoverable = false
    #if compiler(>=6.4) && !SPECTRELO_OLD_SDK
    /// Only the app holds the clock. Left to the system, iOS 27 may run it in the widget, where nothing happens.
    @available(iOS 27, *) static var allowedExecutionTargets: IntentExecutionTargets { .main }
    #endif
    @Parameter(title: "Action") var act: String

    init() {}
    init(_ act: Act) { self.act = act.rawValue }

    func perform() async throws -> some IntentResult {
        Logger(subsystem: "com.spectrelo.focus", category: "island").notice("pressed \(act, privacy: .public) in \(ProcessInfo.processInfo.processName, privacy: .public)")
        #if !SPECTRELO_WIDGETS
        // The log says when it came and when it was done.
        await StudyModel.shared.press(Act(rawValue: act))
        Logger(subsystem: "com.spectrelo.focus", category: "island").notice("done \(act, privacy: .public)")
        #endif
        return .result()
    }
}
