import AVFoundation
import Foundation
@testable import SpectreloCore
import Testing

@Suite struct CourseTests {
    private final class Clock: @unchecked Sendable { private let l = NSLock(); private var t = Date(timeIntervalSince1970: 1_798_000_000); var now: Date { l.withLock { t } }; func on(_ s: Double) { l.withLock { t += s } } }

    @Test func aCourseWithoutAccessShowsItsCardOnly() async throws {
        let api = MadeUpCourses(language: "en").api(language: "en"), all = try await api.courses(token: "x")
        #expect(all.map(\.id) == ["c1", "c2", "c3"]) // the class is left out
        #expect(all[0].isOpen && all[0].lock == nil && all[0].lessons?.done == 1 && all[2].lock == .comesWith("A made-up batch"))
        let l = try await api.lessons(of: "c1", token: "x")
        #expect(lessonsBySection(l, all[0].sections).map { $0.section?.title ?? "" } == ["Waves", "Swinging"])
    }

    @Test func onlyTheThreePlayersAtTheirOwnAddresses() {
        #expect(Lesson.theirs("https://www.youtube-nocookie.com/embed/abcdefghijk") == .theirs(.youtube, URL(string: "https://www.youtube-nocookie.com/embed/abcdefghijk")!))
        for bad in [nil, "https://www.youtube-nocookie.com/embed/", "https://youtube.com/embed/a", "https://evil.example/https://player.vimeo.com/video/1", "http://player.vimeo.com/video/1"] { #expect(Lesson.theirs(bad) == .unknown) }
    }

    @Test func aLinkIsOpenedOnlyWhenItGoesWhereItSays() throws {
        func file(_ url: String, _ host: String) throws -> URL? { try JSONDecoder().decode(Lesson.File.self, from: Data(#"{"id":"a","title":"t","kind":"link","url":"\#(url)","host":"\#(host)"}"#.utf8)).link }
        #expect(try file("https://example.org/a", "example.org") != nil)
        #expect(try file("https://evil.example/a", "example.org") == nil); #expect(try file("javascript:alert(1)", "example.org") == nil)
    }

    @Test func theSignInStaysOnOurMachine() {
        var r = URLRequest(url: URL(string: "https://files.example/x")!); r.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        #expect(API.withoutSignIn(r, from: URL(string: "https://spectrelo.example/a")).value(forHTTPHeaderField: "Authorization") == nil)
        #expect(API.withoutSignIn(r, from: URL(string: "https://files.example/a")).value(forHTTPHeaderField: "Authorization") != nil)
    }

    /// Apple's own player reads the film through the loader, with links that run out all the time.
    @Test func theVideoPlaysOnWhenItsLinkRunsOut() async throws {
        let clock = Clock(), made = MadeUpCourses(language: "en", lasts: 600, now: { clock.now }), api = made.api(language: "en")
        let l = try await api.lesson("l3", of: "c1", token: "x")
        guard case .own(let bytes) = l.video else { Issue.record("no video"); return }
        #expect(bytes > 10_000)
        let pieces = try await api.video(of: "l3", bytes: bytes, course: "c1", token: "x")
        clock.on(601) // the first link is dead before the first byte
        let loader = VideoLoader(pieces)
        #expect(try await abs(loader.asset.load(.duration).seconds - 24) < 0.2)
        #expect(try await loader.asset.load(.isPlayable))
        clock.on(601)
        let g = AVAssetImageGenerator(asset: loader.asset); g.requestedTimeToleranceBefore = .zero; g.requestedTimeToleranceAfter = .zero
        let i = try await g.image(at: CMTime(seconds: 20, preferredTimescale: 600)).image
        #expect(i.width == 640)
    }

    @Test func aVideoOfSomeoneElseIsRefused() async throws {
        let p = Pieces(URLRequest(url: URL(string: "https://e.com/a")!), length: 100, transport: { _ in (Data(), 403) }, pause: .zero, fresh: { throw APIError.refused(status: 403, nil) })
        await #expect(throws: Pieces.Trouble.refused) { _ = try await p.bytes(0, 10) }
        #expect(!VideoLoader.canPlay(Data([0x1A, 0x45, 0xDF, 0xA3, 1]))); #expect(VideoLoader.canPlay(Data([0, 0, 0, 0x20])))
    }

    @Test func everyJumpEndsAStretch() {
        var w = WatchLog()
        for t in stride(from: 10.0, through: 20, by: 0.5) { w.at(t, of: 100) }
        w.at(60, of: 100); for t in stride(from: 60.0, through: 65, by: 1) { w.at(t, of: 100) }
        w.cut(); w.cut() // a second cut has nothing to say
        #expect(w.waiting == [.init(position: 20, duration: 100, played: 10), .init(position: 65, duration: 100, played: 5)])
        w.sent(w.waiting[0]); #expect(w.waiting.count == 1)
        w.at(30, of: 100); w.cut(); #expect(w.waiting.last == .init(position: 30, duration: 100, played: 0)) // back, and left there
    }
    @Test func nothingIsSaidOfAVideoWithNoLengthYet() { var w = WatchLog(); w.at(3, of: .nan); w.at(4, of: 0); w.cut(); #expect(w.waiting.isEmpty); w.at(5, of: 50); w.cut(); #expect(w.waiting.isEmpty) }
    @Test func atDoubleSpeedAllOfItCounts() { var w = WatchLog(); for t in stride(from: 0.0, through: 300, by: 1) { w.at(t, of: 400, rate: 2) }; w.cut(); #expect(w.waiting.reduce(0) { $0 + $1.played } == 300); #expect(w.waiting.allSatisfy { $0.played <= 120 }) }

    /// Reports kept while the internet was away still tick the lesson, sent late and in order.
    @Test func lateReportsStillCount() async throws {
        let api = MadeUpCourses(language: "en").api(language: "en")
        var w = WatchLog(); for t in stride(from: 0.0, through: 24, by: 0.5) { w.at(t, of: 24); if t == 8 || t == 16 { w.cut() } }; w.cut()
        #expect(w.waiting.count == 3)
        var last: Watched?
        while let s = w.waiting.first { last = try await api.watched(s, "l3", of: "c1", token: "x"); w.sent(s) }
        #expect(last?.done == true); #expect(try await api.courses(token: "x")[0].lessons?.done == 2)
    }

    @Test func commentsAndLikes() async throws {
        let api = MadeUpCourses(language: "en").api(language: "en")
        let c = try await api.say("Thank you", "l2", of: "c1", token: "x"); #expect(c.isMine && c.mayRemove)
        var t = try await api.talk("l2", of: "c1", token: "x"); #expect(t.total == 3 && t.comments[0].id == c.id && !t.isLiked)
        #expect(try await api.like(true, "l2", of: "c1", token: "x") == Likes(likes: 4, liked: true))
        #expect(try await api.like(true, comment: "k1", "l2", of: "c1", token: "x") == Likes(likes: 5, liked: true))
        try await api.report(comment: "k1", .spam, note: nil, "l2", of: "c1", token: "x"); try await api.unsay(c.id, "l2", of: "c1", token: "x")
        t = try await api.talk("l2", of: "c1", token: "x"); #expect(t.total == 2 && t.isLiked)
    }
    @Test func notesOpenInTheReader() async throws {
        let api = MadeUpCourses(language: "en").api(language: "en"), f = try await api.open(file: "f1", of: "c1", token: "x")
        #expect(f.kind == "pdf"); #expect(try await BookPages(api.pieces(of: f, course: "c1", token: "x")).open() == 8)
    }
}
