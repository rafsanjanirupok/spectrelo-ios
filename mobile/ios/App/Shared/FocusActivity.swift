import ActivityKit
import AppIntents
import Foundation

/// The Focus timer on the Lock Screen and in the Dynamic Island: what it shows. Compiled into the app and the widget.
struct FocusAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// Start of the count, moved later by every pause, so the time shown never includes one.
        var start: Date
        /// Nil for a stopwatch.
        var end: Date?
        /// Set while paused: the clock stands still there.
        var pausedAt: Date?
        var course: String?
        var labels: [String: String]
        var rtl: Bool
    }
}

/// The buttons. The system runs these inside the app, even when it is closed; the widget only draws them.
struct FocusIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Focus"
    static let isDiscoverable = false
    @Parameter(title: "Action") var action: String

    init() {}
    init(_ action: String) { self.action = action }

    func perform() async throws -> some IntentResult {
        #if !FOCUS_WIDGET
        await FocusCenter.shared.press(action)
        #endif
        return .result()
    }
}
