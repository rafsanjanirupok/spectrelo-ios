import AppIntents
import Foundation

/// What the page last told the widgets (web/src/native/widgets.ts), the same fields as on Android.
struct StudySnapshot: Codable {
    struct Next: Codable { var kind: String; var title: String; var dueDate: String?; var dueTime: String? }
    var lang = "en"
    var motivation = "quran"
    var signedIn = false
    var dueReviews: Int?
    var next: Next?
    /// Nil is a stopwatch.
    var focusMinutes: Int? = 25
    var day: String?
    var nextReviewAt: Double?

    static let file = "study.json"

    static func load() -> StudySnapshot {
        if let kept: StudySnapshot = AppGroup.read(file) { return kept }
        let phone = Locale.preferredLanguages.first?.prefix(2).description ?? "en"
        return StudySnapshot(lang: ["ar", "bn"].contains(phone) ? phone : "en")
    }

    /// Counted on an earlier day, or a review fell due since: the number may be wrong now, so it is not shown.
    func reviewsStale(_ now: Date) -> Bool {
        (day != nil && day != Self.localDay(now)) || nextReviewAt.map { now.timeIntervalSince1970 * 1000 >= $0 } ?? false
    }

    static func localDay(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
}

/// The widget's Start Focus button. Only this starts a session: a link to the app opens a screen, never more.
struct StartFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    func perform() async throws -> some IntentResult {
        #if !FOCUS_WIDGET
        await WidgetTaps.shared.startFocus()
        #endif
        return .result()
    }
}
