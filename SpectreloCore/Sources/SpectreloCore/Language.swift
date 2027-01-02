import Foundation

public enum AppLanguage: String, CaseIterable, Codable, Sendable, Identifiable {
    case english = "en", bangla = "bn", arabic = "ar"
    public var id: String { rawValue }

    /// Digits as on the website: Bangla ones in Bangla, Latin ones in Arabic. The system's own choice differs.
    public var locale: Locale {
        switch self {
        case .english: Locale(identifier: "en_US")
        case .bangla: Locale(identifier: "bn_BD@numbers=beng")
        case .arabic: Locale(identifier: "ar@numbers=latn")
        }
    }
    public var isRightToLeft: Bool { self == .arabic }
    /// Its own name, for the language list everyone sees.
    public var ownName: String { switch self { case .english: "English"; case .bangla: "বাংলা"; case .arabic: "العربية" } }

    public init(preferred: [String]) {
        self = preferred.lazy.compactMap { AppLanguage(rawValue: String($0.prefix(2))) }.first ?? .english
    }
}

public enum Digits {
    /// A code as the server knows it: Bangla and Arabic keyboards type their own digits, and a paste may hold spaces.
    public static func latin(_ text: String, atMost limit: Int) -> String {
        String(text.compactMap { $0.wholeNumberValue.flatMap { (0...9).contains($0) ? Character(String($0)) : nil } }.prefix(limit))
    }
}
