import Foundation
@testable import SpectreloCore
import Testing

@Suite struct CareTests {
    @Test func whatWasDeletedComesBack() async throws {
        let api = MadeUpCare(language: "en").api(), all = try await api.trash(token: "x"), g = Deleted.groups(all)
        #expect(g.map(\.kind) == ["questions", "notes", "tasks"] && all.allSatisfy { $0.at != nil && $0.goneAt! > .now } && g[0].items[0].title == nil)
        try await api.bringBack(g[1].items[0], token: "x"); #expect(try await api.trash(token: "x").map(\.kind) == ["tasks", "questions"])
    }
    @Test func aKindWeDoNotKnowIsShownToo() throws {
        let all = try JSONDecoder().decode([Deleted].self, from: Data(#"[{"type":"maps","id":7,"label":" ","deleted_at":"2026-12-01T10:00:00.000000Z","purge_after":"2026-12-31T10:00:00.000000Z"},{"type":"notes","id":"a","label":"b"}]"#.utf8))
        #expect(Deleted.groups(all).map(\.kind) == ["notes", "maps"] && all[0].item == "7" && all[0].title == nil && all[0].goneAt != nil)
    }
    @Test func aCopyOfMyThings() async throws {
        let api = MadeUpCare(language: "en").api(); #expect(try await api.dataCopy(token: "x") == nil)
        let first = try await api.prepareDataCopy(token: "x"); #expect(first.state == .preparing && first.parts.count == 1 && first.total == 2 && first.records == 79 && first.files == 6)
        #expect(try await api.dataCopy(links: true, token: "x")?.state == .preparing) // asking for an address prepares nothing
        #expect(try await api.dataCopy(token: "x")?.state == .ready); #expect(api.isOurs(first.parts[0].url) && !api.isOurs(URL(string: "https://made.up.example.com/x")!) && !api.isOurs(URL(string: "http://made.up/x")!))
    }
    @Test func tellingUs() async throws {
        #expect(!Told.canSend(nil, "x") && !Told.canSend(.bug, " \n") && Told.canSend(.idea, "") && Told.canSend(.other, "x"))
        let sent = Mutex<[String: Any]>([:]), api = API(transport: { r in let b = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]; sent.set(b); return (Data(#"{"data":{}}"#.utf8), 201) })
        try await api.tell(.bug, " It stops ", replyTo: "", device: nil, token: "x")
        #expect(sent.value["message"] as? String == "It stops" && sent.value["reply_email"] is NSNull && sent.value["device_info"] is NSNull)
        let own = MadeUpCare(language: "en").api(); try await own.tell(.idea, "", replyTo: "", device: ["platform": "iOS"], token: "x"); let t = try await own.told(token: "x"); #expect(t.count == 1 && t[0].about == .idea && t[0].state == .received && t[0].words == nil)
    }
    private final class Mutex<T>: @unchecked Sendable { private let lock = NSLock(); private var v: T; init(_ v: T) { self.v = v }; var value: T { lock.withLock { v } }; func set(_ n: T) { lock.withLock { v = n } } }
}
