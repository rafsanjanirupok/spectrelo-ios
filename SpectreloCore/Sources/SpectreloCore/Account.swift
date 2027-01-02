import Foundation

/// The signed-in student. Only what every server version sends is required; the rest may be missing.
public struct User: Codable, Equatable, Sendable {
    public var id: String
    /// The short code on what the student opens: the last six characters of the account's number without its dashes, as the website says it.
    public var code: String { id.replacing("-", with: "").suffix(6).uppercased() }
    public var displayName: String
    public var email: String
    public var emailVerified: Bool
    public var onboardingCompleted: Bool?
    public var googleLinked: Bool?
    public var storeOpen: Bool?
    public var locale: String?
    /// Where the account counts its days, "Asia/Dhaka".
    public var timezone: String?
    /// Minutes a day.
    public var dailyGoal: Int?
    public var suspension: Suspension?
    public var hasPassword: Bool?
    /// 1 is Monday.
    public var weekStart: Int?
    /// "18:30"
    public var reviewTime: String?
    public var recallHours: Int?
    /// How many reviews and new questions a day at most; nil: no limit.
    public var reviewCap: Int?, newCap: Int?
    /// "22:00": reminders wait until the end.
    public var quietStart: String?, quietEnd: String?
    public var morningEmail: Bool?
    public var urgentEmail: Bool?
    public var compares: Bool?
    /// nil: never chosen on the account.
    public var look: Look?
    /// The student's own home screen, nil: never arranged. And the order an admin set for everyone.
    public var home: HomeLayout?
    public var homeDefault: HomeLayout?
    /// Paid themes this account has not got.
    public var lockedThemes: [String]?
    /// What prices are shown in beside taka, and what can be chosen now.
    public var currency: String?, currencies: [String]?
    /// "approved" may run courses; "suspended" only reads their own. And an admin who only needs a longer password first.
    public var tutorStatus: String?, tutorNeedsPassword: Bool?
    public var isTutor: Bool { tutorStatus == "approved" }
    /// Whoever has a page for teaching: also a paused tutor, who is told so there.
    public var mayTeach: Bool { isTutor || tutorStatus == "suspended" || tutorNeedsPassword == true }

    /// How the app and the website look, saved together. The app keeps the reading style for the website's sake.
    public struct Look: Codable, Equatable, Sendable {
        public var theme: String, font: String, textSize: String, highContrast: Bool
        public init(theme: String = "system", font: String = "sans", textSize: String = "default", highContrast: Bool = false) { self.theme = theme; self.font = font; self.textSize = textSize; self.highContrast = highContrast }
        enum CodingKeys: String, CodingKey { case theme, font, textSize = "text_size", highContrast = "high_contrast" }
    }

    public struct Suspension: Codable, Equatable, Sendable {
        public var until: String?
        public var reason: String?
        public init(until: String?, reason: String?) { self.until = until; self.reason = reason }
    }

    public init(id: String, displayName: String, email: String, emailVerified: Bool) {
        self.id = id; self.displayName = displayName; self.email = email; self.emailVerified = emailVerified
    }

    enum CodingKeys: String, CodingKey {
        case id, email, locale, timezone, suspension
        case displayName = "display_name", emailVerified = "email_verified", onboardingCompleted = "onboarding_completed"
        case googleLinked = "google_linked", storeOpen = "store_open", dailyGoal = "daily_goal_minutes"
        case hasPassword = "has_password", weekStart = "week_start_day", reviewTime = "review_time", recallHours = "recall_delay_hours", reviewCap = "review_daily_cap", newCap = "new_daily_cap", quietStart = "quiet_start", quietEnd = "quiet_end"
        case morningEmail = "email_reminders", urgentEmail = "email_notices", compares = "class_groups_enabled", look = "appearance", lockedThemes = "locked_themes", currency, currencies, home = "home_layout", homeDefault = "home_default", tutorStatus = "tutor_status", tutorNeedsPassword = "tutor_needs_password"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        displayName = try c.decode(String.self, forKey: .displayName)
        email = try c.decode(String.self, forKey: .email)
        emailVerified = try c.decode(Bool.self, forKey: .emailVerified)
        // A surprise in a field we can live without must never look like "sign-in does not work".
        onboardingCompleted = try? c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted)
        googleLinked = try? c.decodeIfPresent(Bool.self, forKey: .googleLinked)
        storeOpen = try? c.decodeIfPresent(Bool.self, forKey: .storeOpen)
        dailyGoal = try? c.decodeIfPresent(Int.self, forKey: .dailyGoal)
        locale = try? c.decodeIfPresent(String.self, forKey: .locale)
        timezone = try? c.decodeIfPresent(String.self, forKey: .timezone)
        suspension = try? c.decodeIfPresent(Suspension.self, forKey: .suspension)
        hasPassword = try? c.decodeIfPresent(Bool.self, forKey: .hasPassword)
        weekStart = try? c.decodeIfPresent(Int.self, forKey: .weekStart)
        reviewTime = try? c.decodeIfPresent(String.self, forKey: .reviewTime)
        recallHours = try? c.decodeIfPresent(Int.self, forKey: .recallHours)
        reviewCap = try? c.decodeIfPresent(Int.self, forKey: .reviewCap); newCap = try? c.decodeIfPresent(Int.self, forKey: .newCap)
        quietStart = try? c.decodeIfPresent(String.self, forKey: .quietStart); quietEnd = try? c.decodeIfPresent(String.self, forKey: .quietEnd)
        morningEmail = try? c.decodeIfPresent(Bool.self, forKey: .morningEmail)
        urgentEmail = try? c.decodeIfPresent(Bool.self, forKey: .urgentEmail)
        compares = try? c.decodeIfPresent(Bool.self, forKey: .compares)
        look = try? c.decodeIfPresent(Look.self, forKey: .look)
        home = try? c.decodeIfPresent(HomeLayout.self, forKey: .home)
        homeDefault = try? c.decodeIfPresent(HomeLayout.self, forKey: .homeDefault)
        lockedThemes = try? c.decodeIfPresent([String].self, forKey: .lockedThemes)
        currency = try? c.decodeIfPresent(String.self, forKey: .currency); currencies = try? c.decodeIfPresent([String].self, forKey: .currencies)
        tutorStatus = try? c.decodeIfPresent(String.self, forKey: .tutorStatus); tutorNeedsPassword = try? c.decodeIfPresent(Bool.self, forKey: .tutorNeedsPassword)
    }

    public var zone: TimeZone { timezone.flatMap(TimeZone.init(identifier:)) ?? .current }
    public var firstName: String { displayName.split(whereSeparator: \.isWhitespace).first.map(String.init) ?? displayName }

    /// One or two letters for the round picture when there is no photo.
    public var initials: String {
        let words = displayName.split(whereSeparator: \.isWhitespace)
        return (words.first.map { String($0.prefix(1)) } ?? "").uppercased() + (words.count > 1 ? String(words[words.count - 1].prefix(1)).uppercased() : "")
    }
}

/// What the phone keeps so the first screen opens before the network answers. The token is not in here.
public struct SavedAccount: Codable, Equatable, Sendable {
    public var user: User
    /// From Google's answer on this phone; the server keeps no picture.
    public var picture: URL?
    public init(user: User, picture: URL? = nil) { self.user = user; self.picture = picture }
}

struct Wrapped<T: Decodable>: Decodable { let data: T }

struct TokenAnswer: Decodable {
    let token: String
    let user: User
}

/// The server's way of saying no (RFC 9457), in the student's language.
public struct Problem: Decodable, Equatable, Sendable {
    public var code: String?
    public var title: String?
    public var detail: String?
    public var message: String?
    public var email: String?
    public var name: String?
    public var errors: [String: [String]]?
    /// Seconds to wait, when the server says "too many".
    public var retryAfter: Int?
    /// Paying: what it costs now, and the order that could not be paid.
    public var totalMinor: Int?, orderNumber: String?
    /// A new grade scale: how many grades it would clear.
    public var clears: Int?

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        func text(_ k: Key) -> String? { try? c.decodeIfPresent(String.self, forKey: k) }
        code = text(.code); title = text(.title); detail = text(.detail); message = text(.message)
        email = text(.email); name = text(.name)
        errors = try? c.decodeIfPresent([String: [String]].self, forKey: .errors)
        retryAfter = (try? c.decodeIfPresent(Int.self, forKey: .retry_after)) ?? text(.retry_after).flatMap(Int.init)
        totalMinor = try? c.decodeIfPresent(Int.self, forKey: .total_minor); orderNumber = text(.order_number)
        clears = try? c.decodeIfPresent(Int.self, forKey: .clears)
    }
    enum Key: String, CodingKey { case code, title, detail, message, email, name, errors, retry_after, total_minor, order_number, clears }

    /// The one sentence to show.
    public var words: String? {
        if let first = errors?.sorted(by: { $0.key < $1.key }).first?.value.first { return first }
        guard let t = title?.nonEmpty, let d = detail?.nonEmpty else { return detail?.nonEmpty ?? title?.nonEmpty ?? message }
        // As the website says it (`problemWords` in web/src/lib/api.ts): what went wrong, then what to do; never the same thing twice.
        func has(_ s: String, _ r: ClosedRange<UInt32>...) -> Bool { s.unicodeScalars.contains { c in r.contains { $0.contains(c.value) } } }
        if Self.detailOnly.contains(code ?? "") || d.contains(t.last.map { ".।".contains($0) } == true ? String(t.dropLast()) : t) { return d }
        if has(d, 0x600...0x6FF, 0x980...0x9FF), !has(t, 0x600...0x6FF, 0x980...0x9FF) { return d } // a title nobody has translated yet
        return t + (".!?…।؟".contains(t.last!) ? "" : has(t, 0x980...0x9FF) ? "।" : ".") + " " + d
    }
    private static let detailOnly: Set = ["validation_failed", "not_found", "mail_unavailable", "needs_mapping", "no_study_days", "scale_changed", "ai_all_busy", "ai_invalid_answer", "ai_key_invalid", "ai_paused", "ai_provider_error",
        "ai_provider_quota", "ai_unavailable", "chunk_invalid", "chunk_out_of_order", "chunk_required", "id_conflict", "invalid_cursor", "not_a_device_token", "google_other_account"]
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}
