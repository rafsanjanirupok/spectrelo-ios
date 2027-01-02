import Foundation

/// The study timer as it runs on another device or on the website.
public struct FocusElsewhere: Decodable, Equatable, Identifiable, Sendable {
    public enum Press: String, Sendable { case pause, resume, extend, stop, cancel }
    public let id: String, course: String?, isRunning: Bool
    /// Seconds studied, and seconds left (nil: it counts upwards), at the moment of the answer.
    public let studied: Int, left: Int?, asked: Date
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); course = r.words("course_id"); isRunning = r.words("status") == "running"
        studied = r.may("elapsed_seconds", Int.self) ?? 0; left = r.may("remaining_seconds", Int.self); asked = .now // the server's own clock may differ from the phone's
    }
    public var end: Date? { left.map { asked.addingTimeInterval(Double($0)) } }
    public var began: Date { asked.addingTimeInterval(-Double(studied)) }
}

extension API {
    public func focusElsewhere(token: String) async throws -> FocusElsewhere? {
        struct Answer: Decodable { let data: FocusElsewhere? }
        return try await read(Answer.self, request("GET", "focus/current", token: token)).data
    }
    public func press(_ p: FocusElsewhere.Press, focus: String, token: String) async throws { _ = try await send(request("PATCH", "focus/\(focus)", token: token, body: ["action": p.rawValue, "at": Date.now.formatted(.iso8601)])) }
}

/// The two sounds of the website at the end of a study time, made here as a small file: three soft notes.
public enum EndSound: String, CaseIterable, Sendable {
    case chime, bell
    public var file: String { "focus-\(rawValue).wav" }
    /// 16 bits, one channel.
    public func wave(rate: Int = 22_050) -> Data {
        let notes = self == .bell ? [880.0, 660, 880] : [659.25, 783.99, 1046.5], step = self == .bell ? 0.45 : 0.22, long = self == .bell ? 1.2 : 0.8
        var all = [Double](repeating: 0, count: Int((step * 2 + long) * Double(rate)))
        for (n, pitch) in notes.enumerated() {
            let first = Int(Double(n) * step * Double(rate))
            for i in 0..<min(Int(long * Double(rate)), all.count - first) {
                let t = Double(i) / Double(rate), turn = (t * pitch).truncatingRemainder(dividingBy: 1)
                let tone = self == .bell ? 4 * abs(turn - 0.5) - 1 : sin(2 * .pi * turn)
                all[first + i] += tone * 0.25 * min(1, t / 0.02) * pow(0.0004, t / long) // up at once, then dying away
            }
        }
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: "RIFF".utf8); put(UInt32(36 + all.count * 2)); d.append(contentsOf: "WAVEfmt ".utf8)
        put(UInt32(16)); put(UInt16(1)); put(UInt16(1)); put(UInt32(rate)); put(UInt32(rate * 2)); put(UInt16(2)); put(UInt16(16))
        d.append(contentsOf: "data".utf8); put(UInt32(all.count * 2))
        for v in all { put(Int16(max(-1, min(1, v)) * 32_000)) }
        return d
    }
}
