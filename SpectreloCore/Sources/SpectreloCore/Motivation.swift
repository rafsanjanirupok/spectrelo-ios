import Foundation

/// The website's reviewed verses and quotations (scripts/motivation.mjs copies them) and its rule for which one is shown.
public struct Motivation: Decodable, Sendable {
    public struct Verse: Decodable, Equatable, Sendable {
        public struct Surah: Decodable, Equatable, Sendable { public let en: String, ar: String }
        public let surah: Surah, ref: String, ar: String, en: String, bn: String
        /// Layout only: a pause mark stays with the word before it, on the same line.
        public var arabicForLines: String {
            var out = "", last: Unicode.Scalar?
            for s in ar.unicodeScalars {
                if let l = last, l == " ", (0x06D6...0x06DC).contains(s.value) { out.unicodeScalars.removeLast(); out.unicodeScalars.append("\u{00A0}") }
                out.unicodeScalars.append(s); last = s
            }
            return out
        }
    }
    public struct Quote: Decodable, Sendable {
        public let id: String, lang: String, by: String, text: String
        /// The languages whose translation is ours.
        public let own: [String]
        public let en: String?, ar: String?, bn: String?
        public func translation(_ language: String) -> String? { language == lang ? nil : ["en": en, "ar": ar, "bn": bn][language] ?? nil }
    }
    public enum Mode: String, CaseIterable, Sendable { case quran, general, off }

    public let verses: [Verse], quotes: [Quote]
    public let by: [String: [String: String]]

    public static let perDay = 4

    /// Changes at 0, 6, 12 and 18 o'clock where the student is, like the website. `extra` counts "Show another".
    public static func index(of length: Int, at date: Date, in zone: TimeZone, extra: Int = 0) -> Int {
        var here = Calendar(identifier: .gregorian); here.timeZone = zone
        let d = here.dateComponents([.year, .month, .day, .hour], from: date)
        var utc = Calendar(identifier: .gregorian); utc.timeZone = TimeZone(identifier: "UTC")!
        let days = Int((utc.date(from: DateComponents(year: d.year, month: d.month, day: d.day))!.timeIntervalSince1970 / 86_400).rounded(.down))
        // A prime step spreads neighbours across the list.
        let n = (days * perDay + d.hour! / (24 / perDay)) * 7 + extra
        return ((n % length) + length) % length
    }
}

public enum Greeting: Sendable {
    case morning, afternoon, evening
    public init(at date: Date, in zone: TimeZone) {
        var c = Calendar(identifier: .gregorian); c.timeZone = zone
        switch c.component(.hour, from: date) { case ..<5: self = .evening; case ..<12: self = .morning; case ..<17: self = .afternoon; default: self = .evening }
    }
}
