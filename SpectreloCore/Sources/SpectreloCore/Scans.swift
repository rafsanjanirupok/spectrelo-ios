import Foundation

/// A language printed in a scan, by the name the reading engine has for it.
public enum ScanTongue: String, CaseIterable, Codable, Sendable { case eng, ben, ara
    /// In one fixed order, so that the same choice is always the same words.
    public static func words(_ s: Set<Self>) -> String { [Self.eng, .ara, .ben].filter(s.contains).map(\.rawValue).joined(separator: "+") }
    /// Books in Bangla and Arabic mix in English words.
    public static func first(_ language: String) -> Set<Self> { language == "bn" ? [.eng, .ben] : language == "ar" ? [.eng, .ara] : [.eng] }
}

/// The words read from a page's picture. They stay on the phone until the student looked at them and saves them.
public struct ScanPage: Codable, Identifiable, Equatable, Sendable {
    public struct Doubt: Codable, Equatable, Hashable, Sendable {
        public let word: String, sure: Int
        /// Its corners in the picture, from 0 to 1.
        public let place: CGRect
        public init(word: String, sure: Int, place: CGRect) { self.word = word; self.sure = sure; self.place = place }
    }
    public static let longest = 60_000
    public let page: Int
    public var text: String, sure: Double?, doubts: [Doubt], isChecked = false, isSaved = false
    public var id: Int { page }
    public init(page: Int, text: String, sure: Double?, doubts: [Doubt], isChecked: Bool = false, isSaved: Bool = false) { self.page = page; self.text = text; self.sure = sure; self.doubts = doubts; self.isChecked = isChecked; self.isSaved = isSaved }
}

/// What the server has of a file's words.
public struct ScanState: Decodable, Equatable, Sendable {
    public struct Page: Decodable, Equatable, Sendable {
        public let page: Int, isRead: Bool, letters: Int
        public init(from d: any Decoder) throws { let c = try d.plan(); page = try c.must("page"); isRead = c.get("origin") == "ocr"; letters = c.get("chars") ?? 0 }
        /// A scanner's stamp is not the text of a page.
        public var hasWords: Bool { isRead || letters > 20 }
    }
    public let pages: [Page], count: Int?, isEligible: Bool
    public init(from d: any Decoder) throws { let c = try d.plan(); pages = c.list("pages"); count = c.get("page_count"); isEligible = c.get("eligible") ?? false }
}

extension API {
    private func place(_ f: OwnFile) -> String { "sources/\(f.id)/versions/\(f.version)/ocr" }
    public func scan(of f: OwnFile, token: String) async throws -> ScanState { try await one(request("GET", place(f), token: token)) }
    public func scanned(_ page: Int, of f: OwnFile, token: String) async throws -> String {
        struct Words: Decodable, Sendable { let text: String? }
        return try await read(Wrapped<Words>.self, request("GET", place(f) + "/pages/\(page)", token: token)).data.text ?? ""
    }
    /// At most twenty pages in one go.
    public func save(scans: [ScanPage], in tongues: Set<ScanTongue>, of f: OwnFile, token: String) async throws {
        let pages = scans.map { p -> [String: any Sendable] in ["page": p.page, "text": String(p.text.prefix(ScanPage.longest)), "confidence": orNull(p.text.isEmpty ? nil : p.sure), "reviewed": p.isChecked] }
        _ = try await send(request("PUT", place(f) + "/pages", token: token, body: ["language": ScanTongue.words(tongues), "pages": pages]))
    }
    public func remove(scan page: Int, of f: OwnFile, token: String) async throws { _ = try await send(request("DELETE", place(f) + "/pages/\(page)", token: token)) }
}
