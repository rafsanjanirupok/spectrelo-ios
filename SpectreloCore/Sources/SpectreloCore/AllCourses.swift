import Foundation

/// One course a student could take: one in the shop, or a free one its tutor listed for everybody.
public struct ListedCourse: Decodable, Identifiable, Hashable, Sendable {
    public let id: String, space: String, title: String, about: String?, teacher: String?, subject: String?, lessons: Int?, seconds: Int, isFree: Bool, isMine: Bool
    /// The shop's own row; a free course has none.
    public let product: Product?
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        id = try r.must("id"); title = try r.must("title"); space = r.words("space_id") ?? id; about = r.words("description"); teacher = r.words("teacher"); subject = r.words("subject")
        lessons = r.may("lesson_count", Int.self).flatMap { $0 > 0 ? $0 : nil }; seconds = r.may("seconds") ?? 0; isFree = r.flag("free"); isMine = r.flag("owned")
        product = isFree ? nil : try Product(from: d)
    }
    public var minutes: Int { Int((Double(seconds) / 60).rounded()) }
    /// By its name, its tutor, its subject or what it is about.
    public func has(_ words: String) -> Bool {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return w.isEmpty || [title, teacher, subject, about].contains { $0?.localizedStandardContains(w) == true }
    }
}

extension API {
    public func allCourses(token: String) async throws -> [ListedCourse] { try await many(request("GET", "store/courses", token: token)) }
    /// Only for a free course that its tutor listed.
    public func joinFree(course space: String, token: String) async throws { _ = try await send(request("POST", "store/courses/\(space)/join", token: token)) }
}
