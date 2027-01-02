import Foundation

/// The first things to do, ticked by the student's own data. The website's list, without its shelf of free books, which this app has no page for.
public struct StartGuide: Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable { case subject, chapters, questions, plan, group }
    public let done: Set<Step>
    /// Nothing set up yet: no subject and no study plan.
    public let isNew: Bool
    public init(courses: [PlanCourse], hasPractised: Bool, plans: Int, classes: Int) {
        var d: Set<Step> = []
        if !courses.isEmpty { d.insert(.subject) }
        if courses.contains(where: { $0.topics > 0 }) { d.insert(.chapters) }
        if hasPractised { d.insert(.questions) }
        if plans > 0 { d.insert(.plan) }
        if classes > 0 { d.insert(.group) }
        done = d; isNew = courses.isEmpty && plans == 0
    }
    /// nil: everything is done, and the guide goes.
    public var next: Step? { Step.allCases.first { !done.contains($0) } }
}

/// A lesson its teacher opened to everybody, on a course's page in the shop.
public struct FreeLesson: Equatable, Sendable {
    public let title: String, body: String?, video: Lesson.Video
    /// The address of a film of our own, signed by the server for a short time.
    public let film: URL?
}

extension API {
    public func freeLesson(_ id: String, of product: String, token: String?) async throws -> FreeLesson {
        struct Row: Decodable { let title: String, body: String?, video_kind: String?, video_url: String? }
        let r = try await read(Wrapped<Row>.self, request("GET", "store/products/\(product)/lessons/\(id)", token: token)).data, words = r.body.flatMap { $0.isEmpty ? nil : $0 }
        switch r.video_kind ?? "none" {
        case "none": return FreeLesson(title: r.title, body: words, video: .none, film: nil)
        case "embed": return FreeLesson(title: r.title, body: words, video: Lesson.theirs(r.video_url), film: nil)
        case "file":
            let u = r.video_url.flatMap(URL.init(string:)).flatMap { $0.scheme == "https" ? $0 : nil }
            return FreeLesson(title: r.title, body: words, video: u.map { .link($0) } ?? .unknown, film: u)
        case "upload":
            // Only a path on our own server.
            let u = r.video_url.flatMap { $0.hasPrefix("/api/") ? URL(string: $0, relativeTo: base)?.absoluteURL : nil }
            return FreeLesson(title: r.title, body: words, video: u == nil ? .unknown : .own(bytes: 0), film: u)
        default: return FreeLesson(title: r.title, body: words, video: .unknown, film: nil)
        }
    }
}
