import Foundation
import Testing
@testable import SpectreloCore

@MainActor struct ReadingTimeTests {
    private final class Told { var all: [ReadingSoFar] = [] }
    private let start = ContinuousClock.now
    private func reading(_ told: Told) -> ReadingTime { ReadingTime(file: "f1", at: start) { told.all.append($0) } }
    /// Seconds `from` to `to` after the start, one tick each.
    private func read(_ t: ReadingTime, _ from: Int, _ to: Int) { for s in (from + 1)...to { t.tick(at: start + .seconds(s)) } }

    @Test func fiveMinutesAfterTheLastTouchItStops() {
        let t = reading(Told()); read(t, 0, 400); #expect(t.seconds == 300)
        t.touch(at: start + .seconds(400)); read(t, 400, 410); #expect(t.seconds == 310)
    }
    @Test func behindOtherAppsNothingCountsAndLeavingTellsAtOnce() {
        let told = Told(), t = reading(told); read(t, 0, 10)
        t.seen(false, at: start + .seconds(10)); #expect(told.all.map(\.seconds) == [10])
        read(t, 10, 100); #expect(t.seconds == 10)
        t.seen(true, at: start + .seconds(700)); read(t, 700, 705); #expect(t.seconds == 15)
        t.leave(at: start + .seconds(706)); #expect(told.all.map(\.seconds) == [10, 16]); read(t, 706, 720); #expect(t.seconds == 16)
    }
    @Test func aSleepingPhoneDoesNotRead() { let t = reading(Told()); read(t, 0, 3); t.tick(at: start + .seconds(200)); #expect(t.seconds == 4) }
    @Test func oneIdAndAGrowingTotal() {
        let told = Told(), t = reading(told); t.say(); #expect(told.all.isEmpty)
        read(t, 0, 60); t.say(); read(t, 60, 120); t.say()
        #expect(told.all.map(\.seconds) == [60, 120]); #expect(Set(told.all.map(\.id)).count == 1 && UUID(uuidString: t.id) != nil); #expect(Set(told.all.map(\.began)) == [t.began])
        #expect(reading(told).id != t.id) // another opening is another reading
    }

    private actor Server {
        var isAway = false, answer = 200
        private(set) var got: [(path: String, body: [String: Any])] = []
        func away(_ on: Bool) { isAway = on }
        func answers(_ n: Int) { answer = n }
        func take(_ r: URLRequest) throws -> (Data, Int) {
            if isAway { throw APIError.offline }
            got.append((r.httpMethod! + " " + r.url!.lastPathComponent, try JSONSerialization.jsonObject(with: r.httpBody!) as? [String: Any] ?? [:])); return (Data("{}".utf8), answer)
        }
        var seconds: [Int] { got.compactMap { $0.body["active_seconds"] as? Int } }
        var first: (path: String, file: String?, began: String?)? { got.first.map { ($0.path, $0.body["source_id"] as? String, $0.body["started_at"] as? String) } }
    }
    @Test func withoutInternetTheSameTotalWaits() async throws {
        let server = Server(), api = API(transport: { try await server.take($0) }), began = try Date("2026-12-31T06:00:00Z", strategy: .iso8601)
        var totals = ReadingTotals(); let r = ReadingSoFar(id: "r1", file: "f1", began: began, seconds: 60)
        totals.put(r); await server.away(true)
        for d in await api.send(totals, token: "t") { totals.arrived(d) }
        #expect(totals.waiting["r1"] == r)
        await server.away(false); for d in await api.send(totals, token: "t") { totals.arrived(d) }
        #expect(totals.waiting.isEmpty); #expect(await server.seconds == [60])
        let first = try #require(await server.first); #expect(first.path == "PUT r1" && first.file == "f1" && first.began == "2026-12-31T06:00:00Z")
        totals.put(r); #expect(totals.waiting.isEmpty) // the account has it
    }
    @Test func whatGrewOnTheWayStillWaits() {
        var totals = ReadingTotals(); let r = ReadingSoFar(id: "r1", file: "f1", began: .now, seconds: 60); var more = r; more.seconds = 90
        totals.put(r); totals.put(more); totals.arrived(r); #expect(totals.waiting["r1"]?.seconds == 90)
        totals.put(r); #expect(totals.waiting["r1"]?.seconds == 90) // never less
    }
    @Test func aFileTakenOutIsNotToldForEver() async {
        let server = Server(); await server.answers(404)
        var totals = ReadingTotals(); totals.put(ReadingSoFar(id: "r1", file: "gone", began: .now, seconds: 5))
        for d in await API(transport: { try await server.take($0) }).send(totals, token: "t") { totals.arrived(d) }
        #expect(totals.waiting.isEmpty)
    }
}
