import Foundation

/// One value of a setting, as the server writes it.
public enum SettingValue: Codable, Equatable, Sendable {
    case nothing, flag(Bool), number(Int), text(String), look(User.Look), home(HomeLayout)

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .nothing } else if let v = try? c.decode(Bool.self) { self = .flag(v) } else if let v = try? c.decode(Int.self) { self = .number(v) }
        else if let v = try? c.decode(String.self) { self = .text(v) } else if let v = try? c.decode(User.Look.self) { self = .look(v) } else { self = .home(try c.decode(HomeLayout.self)) }
    }
    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self { case .nothing: try c.encodeNil(); case .flag(let v): try c.encode(v); case .number(let v): try c.encode(v); case .text(let v): try c.encode(v); case .look(let v): try c.encode(v); case .home(let v): try c.encode(v) }
    }
    var body: any Sendable {
        switch self {
        case .nothing: NSNull(); case .flag(let v): v; case .number(let v): v; case .text(let v): v
        case .look(let l): ["theme": l.theme, "font": l.font, "text_size": l.textSize, "high_contrast": l.highContrast] as [String: any Sendable]
        case .home(let h): ["order": h.order.map(\.rawValue), "hidden": h.hidden.map(\.rawValue)]
        }
    }
}

/// The settings kept on the account, by the server's names.
public enum Setting: String, CaseIterable, Sendable {
    case name = "display_name", timezone, language = "locale", goal = "daily_goal_minutes", weekStart = "week_start_day", reviewTime = "review_time"
    case recallHours = "recall_delay_hours", morningEmail = "email_reminders", urgentEmail = "email_notices", compares = "class_groups_enabled", look = "appearance", home = "home_layout", currency
    /// Reviews and new questions a day; nothing: no limit. Quiet hours are one choice ("22:00-07:00") that travels as two values.
    case reviewCap = "review_daily_cap", newCap = "new_daily_cap", quiet
}

extension User {
    public subscript(_ s: Setting) -> SettingValue {
        get {
            func t(_ v: String?) -> SettingValue { v.map(SettingValue.text) ?? .nothing }
            func n(_ v: Int?) -> SettingValue { v.map(SettingValue.number) ?? .nothing }
            func f(_ v: Bool?) -> SettingValue { v.map(SettingValue.flag) ?? .nothing }
            return switch s {
            case .name: .text(displayName); case .timezone: t(timezone); case .language: t(locale); case .goal: n(dailyGoal); case .weekStart: n(weekStart); case .reviewTime: t(reviewTime)
            case .recallHours: n(recallHours); case .morningEmail: f(morningEmail); case .urgentEmail: f(urgentEmail); case .compares: f(compares); case .look: look.map(SettingValue.look) ?? .nothing; case .home: home.map(SettingValue.home) ?? .nothing; case .currency: t(currency)
            case .reviewCap: n(reviewCap); case .newCap: n(newCap); case .quiet: quietStart.flatMap { a in quietEnd.map { .text("\(a.prefix(5))-\($0.prefix(5))") } } ?? .nothing
            }
        }
        set {
            switch (s, newValue) {
            case (.name, .text(let v)): displayName = v; case (.timezone, .text(let v)): timezone = v; case (.language, .text(let v)): locale = v; case (.reviewTime, .text(let v)): reviewTime = v
            case (.goal, .number(let v)): dailyGoal = v; case (.weekStart, .number(let v)): weekStart = v; case (.recallHours, .number(let v)): recallHours = v
            case (.morningEmail, .flag(let v)): morningEmail = v; case (.urgentEmail, .flag(let v)): urgentEmail = v; case (.compares, .flag(let v)): compares = v
            case (.look, .look(let v)): look = v; case (.currency, .text(let v)): currency = v
            case (.home, .home(let v)): home = v; case (.home, .nothing): home = nil
            case (.reviewCap, .number(let v)): reviewCap = v; case (.reviewCap, .nothing): reviewCap = nil; case (.newCap, .number(let v)): newCap = v; case (.newCap, .nothing): newCap = nil
            case (.quiet, .text(let v)): let p = v.split(separator: "-").map(String.init); if p.count == 2 { quietStart = p[0]; quietEnd = p[1] }
            case (.quiet, .nothing): quietStart = nil; quietEnd = nil
            default: break
            }
        }
    }
}

/// Settings changed on this phone and not yet on the account. The server is the one truth: a setting that changed there
/// since this phone last knew it wins over the choice waiting here, the rule the website and the Android app follow.
public struct Unsent: Codable, Equatable, Sendable {
    public struct Change: Codable, Equatable, Sendable { var value, known: SettingValue }
    private(set) var changes: [String: Change] = [:]
    public init() {}
    public var isEmpty: Bool { changes.isEmpty }
    public var settings: [Setting] { changes.keys.compactMap(Setting.init) }

    /// `server`: the account as it last came from there.
    public mutating func change(_ s: Setting, to value: SettingValue, server: User) {
        let known = changes[s.rawValue]?.known ?? server[s]
        // While an older choice may be on its way, going back to the known value must be sent too: so it is kept.
        changes[s.rawValue] = Change(value: value, known: known)
    }
    /// The account as the student sees it here.
    public func shown(on server: User) -> User {
        var u = server
        for (k, c) in changes { if let s = Setting(rawValue: k) { u[s] = c.value } }
        return u
    }
    /// A fresh account has come: drop what was changed elsewhere meanwhile, and what is the same by now.
    public mutating func settle(with server: User) {
        changes = changes.filter { k, c in Setting(rawValue: k).map { server[$0] == c.known && server[$0] != c.value } ?? false }
    }
    /// These have arrived or were refused. A newer choice of the same setting stays.
    public mutating func forget(_ sent: Unsent, server: User) {
        for (k, c) in sent.changes {
            if changes[k]?.value == c.value { changes[k] = nil } else if let s = Setting(rawValue: k) { changes[k]?.known = server[s] }
        }
    }
    var body: [String: any Sendable] {
        var b = changes.mapValues(\.value.body)
        if let q = b.removeValue(forKey: Setting.quiet.rawValue) { let p = (q as? String)?.split(separator: "-").map(String.init) ?? []; b["quiet_start"] = p.first ?? NSNull() as any Sendable; b["quiet_end"] = p.last ?? NSNull() as any Sendable }
        return b
    }
}

/// Another place this account is signed in.
public struct SignedInDevice: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, device: String, current: Bool
    public let lastActive: Date?
    enum CodingKeys: String, CodingKey { case id, device, current, lastActive = "last_active_at" }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id); device = try c.decode(String.self, forKey: .device); current = try c.decode(Bool.self, forKey: .current)
        lastActive = (try? c.decodeIfPresent(String.self, forKey: .lastActive)).flatMap { try? Date($0, strategy: .iso8601) }
    }
}

/// Whether AI may be used, and who answers.
public struct AIChoice: Decodable, Equatable, Sendable {
    public struct Provider: Decodable, Equatable, Sendable, Identifiable {
        public let key: String, label: String
        /// "no", or anything else: it may learn from what it is sent.
        let trains: String, router: Bool?
        public var id: String { key }
        public var isPrivate: Bool { trains == "no" }
        public var passesOn: Bool { router == true }
        enum CodingKeys: String, CodingKey { case key, label, router, trains = "trains_on_data" }
    }
    struct Consent: Decodable, Equatable, Sendable { let given: Bool }
    struct Usage: Decodable, Equatable, Sendable { let used: Int, limit: Int, own: Bool?; enum CodingKeys: String, CodingKey { case used, limit, own = "own_key" } }
    public let available: Bool, enabled: Bool, providers: [Provider], needsBackup: Bool, backup: [String]
    var paused: Bool? = nil, byDefault: Bool? = nil, consent: Consent? = nil, usage: Usage? = nil
    /// For looking around without an account.
    public static func shown(on: Bool) -> AIChoice { AIChoice(available: true, enabled: on, providers: [], needsBackup: false, backup: [], consent: Consent(given: on), usage: Usage(used: 3, limit: 20, own: false)) }
    enum CodingKeys: String, CodingKey { case available, enabled, providers, paused, consent, usage, needsBackup = "auto_needs_backup", backup = "backup_providers", byDefault = "by_default" }
}

/// Words about paying that the owner approved, by language.
struct ApprovedText: Decodable { let body: [String: String] }

extension API {
    public func save(_ u: Unsent, token: String) async throws -> User { try await read(Wrapped<User>.self, request("PATCH", "me", token: token, body: u.body)).data }

    public func devices(token: String) async throws -> [SignedInDevice] { try await read(Wrapped<[SignedInDevice]>.self, request("GET", "devices", token: token)).data }
    /// nil: every other device.
    public func signOut(device: String?, token: String) async throws {
        _ = try await send(device.map { try request("DELETE", "devices/\($0)", token: token) } ?? request("POST", "devices/revoke-others", token: token))
    }

    public func ai(token: String) async throws -> AIChoice { try await read(AIChoice.self, request("GET", "ai", token: token)) }
    /// Turning it on always carries the student's yes to what the screen said.
    public func setAI(_ on: Bool, backup: Bool = false, token: String) async throws -> AIChoice {
        try await read(AIChoice.self, request("PUT", "ai", token: token, body: on ? ["enabled": true, "provider": "auto", "consent": true, "backup": backup] : ["enabled": false]))
    }

    struct Switch: Decodable { let enabled: Bool }
    public func usage(token: String) async throws -> Bool { try await read(Switch.self, request("GET", "me/analytics", token: token)).enabled }
    public func setUsage(_ on: Bool, token: String) async throws -> Bool { try await read(Switch.self, request("PUT", "me/analytics", token: token, body: ["enabled": on])).enabled }

    // MARK: Password, new account, leaving

    public enum CodeFor: String, Sendable { case password, delete }
    /// An account made with Google proves itself by a code sent to its email.
    public func sendCode(for use: CodeFor, token: String) async throws { _ = try await send(request("POST", "account/reauth-code", token: token, body: ["for": use.rawValue])) }
    public func setPassword(_ new: String, current: String?, code: String?, token: String) async throws {
        var b = ["password": new]; b["current_password"] = current; b["reauth_code"] = code
        _ = try await send(request("PUT", "account/password", token: token, body: b))
    }
    public func deleteAccount(password: String?, code: String?, token: String) async throws {
        var b = ["confirmation": "DELETE"]; b["password"] = password; b["reauth_code"] = code
        _ = try await send(request("DELETE", "account", token: token, body: b))
    }
    /// Makes the account; signing in is the next step. The student has said that they are old enough.
    public func register(name: String, email: String, password: String, timeZone: String = TimeZone.current.identifier) async throws {
        _ = try await send(request("POST", "auth/register", body: ["display_name": name, "email": email, "password": password, "age_confirmed": true, "timezone": timeZone, "locale": language]))
    }
    public func forgot(email: String) async throws { _ = try await send(request("POST", "auth/password/forgot", body: ["email": email])) }
    public func reset(email: String, code: String, password: String) async throws { _ = try await send(request("POST", "auth/password/reset", body: ["email": email, "code": code, "password": password])) }

    /// nil until the owner has approved one.
    public func approvedText(_ key: String) async throws -> [String: String]? {
        do { return try await read(Wrapped<ApprovedText>.self, request("GET", "legal/\(key)")).data.body } catch APIError.refused(404, _) { return nil }
    }
}
