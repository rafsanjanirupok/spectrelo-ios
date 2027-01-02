import Foundation

/// One finished session of the focus timer, as the account has it.
public struct PastFocus: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, start: Date, end: Date, seconds: Int, isCorrected: Bool, subject: String?
    public init(from d: any Decoder) throws {
        struct Course: Decodable { let name: String }
        let r = try RowReader(d)
        id = try r.must("id"); seconds = r.may("active_seconds") ?? 0; isCorrected = r.flag("edited"); subject = r.may("course", Course.self)?.name
        guard let s = r.date("started_at"), let e = r.date("ended_at") else { throw APIError.unreadable(status: 200) }
        start = s; end = e
    }
    public var minutes: Int { Int((Double(seconds) / 60).rounded()) }
    /// The end comes after the start, and neither lies ahead.
    public static func fits(_ start: Date, _ end: Date, now: Date = .now) -> Bool { end > start && end <= now.addingTimeInterval(60) }
}

extension API {
    /// The newest first; the server gives up to a hundred.
    public func pastFocus(token: String) async throws -> [PastFocus] { try await many(request("GET", "focus/history", token: token)) }
    public func correct(_ s: PastFocus, start: Date, end: Date, token: String) async throws {
        _ = try await send(request("PATCH", "focus/\(s.id)", token: token, body: ["started_at": start.formatted(.iso8601), "ended_at": end.formatted(.iso8601)]))
    }
}

/// Which language some words are in, by their letters: Arabic or Bangla letters win over Latin ones.
public enum Script {
    public static func language(of words: String) -> String {
        var ar = 0, bn = 0, latin = 0
        for c in words.unicodeScalars {
            switch c.value {
            case 0x0600...0x06FF, 0x0750...0x077F, 0xFB50...0xFDFF, 0xFE70...0xFEFF: ar += 1
            case 0x0980...0x09FF: bn += 1
            case 0x41...0x5A, 0x61...0x7A: latin += 1
            default: break
            }
        }
        if ar > 0, ar >= bn, ar * 2 >= latin { return "ar" }
        return bn > 0 && bn * 2 >= latin ? "bn" : "en"
    }
}
