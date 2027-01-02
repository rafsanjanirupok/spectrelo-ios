import Foundation
import Testing
@testable import SpectreloCore

struct FocusElsewhereTests {
    @Test func readsTheTimerOfAnotherDevice() async throws {
        func api(_ s: String) -> API { API(transport: { _ in (Data(s.utf8), 200) }) }
        #expect(try await api(#"{"data":null}"#).focusElsewhere(token: "x") == nil)
        let answer = #"{"data":{"id":"f1","status":"paused","course_id":null,"elapsed_seconds":60,"remaining_seconds":1440}}"#, t = try #require(try await api(answer).focusElsewhere(token: "x"))
        #expect(!t.isRunning && t.left == 1440 && t.studied == 60 && t.course == nil)
    }
    @Test func theSoundsAreRealFiles() {
        for s in EndSound.allCases {
            let d = s.wave(); #expect(d.prefix(4) == Data("RIFF".utf8) && d.count == 44 + Int(d[40]) + Int(d[41]) * 256 + Int(d[42]) * 65_536)
            #expect(d.dropFirst(44).contains { $0 != 0 })
        }
    }
    @Test func aChapterSaysWhatOthersHave() throws {
        let answer = #"{"data":[],"previews":[{"id":"b1","title":"A made-up batch","kind":"batch","books":[{"id":"e1","title":"x"}],"mcq":2,"cq":1,"exams":0}]}"#
        let h = try API.hscHeld("k").read(Data(answer.utf8)); #expect(h.mine.isEmpty && h.others.first?.books == ["e1"] && h.others.first?.hasExams == true)
    }
    @Test func theSearchFindsClasses() async throws {
        let hits = try await MadeUpAssistant().api().own(with: "wave", token: "x")
        #expect(hits.contains { $0.kind == .group && $0.item == "k1" }); #expect(hits.filter { $0.kind == .course }.map(\.item) == ["s9"]) // the own course the app finds itself
    }
}
