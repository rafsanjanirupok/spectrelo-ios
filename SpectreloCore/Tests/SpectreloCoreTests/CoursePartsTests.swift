import Foundation
import Testing
@testable import SpectreloCore

struct CoursePartsTests {
    private func course(_ more: String) throws -> Course { try JSONDecoder().decode(Course.self, from: Data(#"{"id":"c","name":"Waves","has_access":true,"my_role":"member"\#(more)}"#.utf8)) }

    @Test func whatACourseAllows() throws {
        let plain = try course(""); #expect(plain.hasTalk && plain.asksQuestions && !plain.keepsQuestions && !plain.maySave && !plain.isPaid && plain.batch == nil)
        let off = try course(#","talk":true,"questions_on":false,"questions_kept":true,"video_downloads":true,"price":{"minor":100,"currency":"BDT"},"batch":{"id":"b","title":"B"}"#)
        #expect(!off.asksQuestions && off.keepsQuestions && off.maySave && off.isPaid && off.batch == "b")
        let none = try course(#","talk":false,"questions_on":true,"questions_kept":true,"price":null,"batch":null"#); #expect(!none.asksQuestions && !none.keepsQuestions && !none.isPaid && none.batch == nil)
        #expect(ClassRoom(off).isCourse && ClassRoom(off).maySave && !ClassRoom(off).asks && !ClassRoom(off).isRep)
    }

    @Test func filesStandUnderTheirLesson() throws {
        let all = try JSONDecoder().decode([ClassFile].self, from: Data(#"[{"id":"1","title":"A","kind":"file","lesson":{"id":"l2","title":"Two"}},{"id":"2","title":"B","kind":"file","lesson":null},{"id":"3","title":"C","kind":"file","lesson":{"id":"l1","title":"One"}},{"id":"4","title":"D","kind":"file","lesson":{"id":"l2","title":"Two"}}]"#.utf8))
        let g = ClassFile.byLesson(all); #expect(g.map { $0.lesson?.id } == [nil, "l2", "l1"]); #expect(g.map { $0.files.map(\.id) } == [["2"], ["1", "4"], ["3"]])
    }

    @Test func aCopyOnlyWhereItIsAllowed() async throws {
        let no = try JSONDecoder().decode(OpenFile.self, from: Data(#"{"id":"f","title":"Slides","name":"../a/b.pptx","kind":"other","size":4,"url":"/api/v1/x","download_url":null}"#.utf8)); #expect(!no.maySave)
        await #expect(throws: APIError.self) { try await API(transport: { _ in (Data("x".utf8), 200) }).copy(of: no, token: "t") }
        #expect(!no.fileName.contains("/") && no.fileName.hasSuffix("b.pptx") && !no.fileName.hasPrefix("."))
        let api = MadeUpCourses(language: "en").api(language: "en"), all = try await api.lessons(of: "c2", token: "t"), l = try #require(all.first { $0.id == "l5" })
        let u = try await api.copy(ofLesson: l, course: "c2", token: "t"); #expect(u.pathExtension == "mp4"); #expect(try Data(contentsOf: u).count > 1000)
        let closed = try #require(try await api.lessons(of: "c1", token: "t").first { $0.id == "l1" })
        await #expect(throws: APIError.self) { try await api.copy(ofLesson: closed, course: "c1", token: "t") }
    }

    @Test func whatWasSeenLastBelongsToOneSignIn() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); defer { try? FileManager.default.removeItem(at: folder) }
        final class Clock: @unchecked Sendable { var now = Date.now; var status = 200 }
        let clock = Clock(), kept = LastSeen(folder) { clock.now }
        let net: Transport = { r in (Data(#"{"data":[{"id":"c","type":"course","name":"Waves","has_access":true}]}"#.utf8), clock.status) }
        let api = API(transport: kept.over(net))
        await #expect(throws: (any Error).self) { try await api.last(kept).courses(token: "a") } // nothing yet
        _ = try await api.courses(token: "a"); #expect(try await api.last(kept).courses(token: "a").map(\.id) == ["c"])
        await #expect(throws: (any Error).self) { try await api.last(kept).courses(token: "b") } // another account
        clock.status = 403; await #expect(throws: (any Error).self) { try await api.courses(token: "a") }
        await #expect(throws: (any Error).self) { try await api.last(kept).courses(token: "a") } // closed: forgotten
        clock.status = 200; _ = try await api.courses(token: "a"); clock.now += 15 * 86_400
        await #expect(throws: (any Error).self) { try await api.last(kept).courses(token: "a") } // too old
        for (path, keeps) in [("spaces/1/lessons", true), ("spaces/1/lessons/2", false), ("chapter-exam-attempts/1", false), ("store/orders", false), ("auth/me", false)] { #expect(LastSeen.keeps(try api.request("GET", path)) == keeps, "\(path)") }
        #expect(!LastSeen.keeps(try api.request("POST", "spaces")))
    }
}
