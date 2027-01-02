import Foundation
@testable import SpectreloCore
import Testing

@Suite struct StartGuideTests {
    @Test func ticksWhatIsThere() {
        let new = StartGuide(courses: [], hasPractised: false, plans: 0, classes: 0); #expect(new.isNew && new.next == .subject && new.done.isEmpty)
        let bare = StartGuide(courses: [PlanCourse(id: "a", name: "Law")], hasPractised: false, plans: 0, classes: 1); #expect(!bare.isNew && bare.next == .chapters && bare.done == [.subject, .group])
        #expect(!StartGuide(courses: [], hasPractised: false, plans: 1, classes: 0).isNew)
        #expect(StartGuide(courses: [PlanCourse(id: "a", name: "Law", topics: 3)], hasPractised: true, plans: 1, classes: 1).next == nil)
    }

    private func lesson(_ kind: String, _ url: String?) async throws -> FreeLesson {
        let u = url.map { "\"\($0)\"" } ?? "null"
        return try await API(base: URL(string: "https://made.up/api/v1")!, transport: { r in
            #expect(r.url!.path() == "/api/v1/store/products/p/lessons/l"); return (Data(#"{"data":{"id":"l","title":"t","body":"","video_kind":"\#(kind)","video_url":\#(u)}}"#.utf8), 200)
        }).freeLesson("l", of: "p", token: "x")
    }
    @Test func aFreeLessonPlaysOnlyFromWhereItMay() async throws {
        let own = try await lesson("upload", "/api/v1/store/products/p/lessons/l/video?signature=ab"); #expect(own.film?.absoluteString == "https://made.up/api/v1/store/products/p/lessons/l/video?signature=ab" && own.body == nil)
        #expect(try await lesson("upload", "https://elsewhere.example/x.mp4").film == nil); #expect(try await lesson("file", "http://made.up/x.mp4").video == .unknown)
        guard case .theirs(.youtube, _) = try await lesson("embed", "https://www.youtube-nocookie.com/embed/abc").video else { Issue.record("YouTube's own player"); return }
        #expect(try await lesson("embed", "https://elsewhere.example/embed/abc").video == .unknown); #expect(try await lesson("none", nil).video == .none)
    }
}
