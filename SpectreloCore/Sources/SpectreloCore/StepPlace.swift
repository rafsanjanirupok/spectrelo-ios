import Foundation

/// Where a step of a ready plan leads. The server answers with an address of the website; the app has a page of its own for each.
public enum StepPlace: Hashable, Sendable {
    case book(String, page: Int?), bankChapter(String), practice, exam(course: String, exam: String), live(course: String), lesson(course: String, lesson: String)
    public init?(_ to: String) {
        guard to.hasPrefix("/"), let c = URLComponents(string: to) else { return nil }
        let p = c.path.split(separator: "/").map(String.init)
        switch (p.first, p.count) {
        case ("ebooks", 3) where p[2] == "read": self = .book(p[1], page: c.queryItems?.first { $0.name == "page" }?.value.flatMap { Int($0) })
        case ("exam-bank", 3) where p[1] == "chapters": self = .bankChapter(p[2])
        case ("practice", 2): self = .practice
        case ("classes", 3) where p[2] == "live": self = .live(course: p[1])
        case ("classes", 4) where p[2] == "exams": self = .exam(course: p[1], exam: p[3])
        case ("classes", 4) where p[2] == "lessons": self = .lesson(course: p[1], lesson: p[3])
        default: return nil
        }
    }
}
extension API {
    /// Asked at the moment it is opened: what is open to the student may have changed since the plan was read. nil: this app has no page for it.
    public func place(ofStep task: String, token: String) async throws -> StepPlace? {
        struct To: Decodable, Sendable { let to: String }
        return StepPlace(try await read(Wrapped<To>.self, request("GET", "tasks/\(task)/open", token: token)).data.to)
    }
}
