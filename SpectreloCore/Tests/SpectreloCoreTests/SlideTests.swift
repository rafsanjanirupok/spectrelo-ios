import Foundation
@testable import SpectreloCore
import Testing

struct SlideTests {
    private let answer = #"""
    {"data":{"id":"e1","title":"Pendulum","format":"animated","access":"preview","locked":true,"version":"v1","bytes":10,"total_pages":133,"preview_pages":10,"page":2,"pages":133,"read_at":"2026-12-17T00:00:00Z","can_download":false,"text":"none","bookmarks":[],
     "chapters":[{"page":1,"title":"World","level":0},{"page":4,"title":"A part","level":1}],
     "animated":{"chapters":[{"number":1,"title":"World","first":1,"slides":34,"open":10},{"number":2,"title":"Vectors","first":35,"slides":99,"open":0}],"programs":[{"name":"anim.js","bytes":5}],"styles":[{"name":"base.css","bytes":5}],"fonts":[{"name":"math-main.woff2","bytes":5}]}}}
    """#
    private final class Asked: @unchecked Sendable { var all: [String] = [] }

    @Test func theServersAnswer() async throws {
        let asked = Asked(), answer = answer
        let api = API(base: URL(string: "http://x.test/api/v1")!) { r in
            asked.all.append(r.url!.path() + "?" + (r.url!.query() ?? ""))
            if r.url!.path().hasSuffix("/chapters/1") { return (Data(#"{"data":{"number":1,"first":1,"slides":34,"css":"p{}","s":["<p>1</p>","<p>2</p>"]}}"#.utf8), 200) }
            if r.url!.path().hasSuffix("/chapters/2") { return (Data(#"{"code":"too_many_requests","retry_after":17}"#.utf8), 429) }
            if r.url!.path().contains("/parts/") { return (Data("x".utf8), 200) }
            return (Data(answer.utf8), 200)
        }
        let o = try await api.ebook("e1", token: "t"), b = try #require(o.slides)
        #expect(o.ebook.isAnimated && !o.isSearchable && b.count == 133 && o.chapters[1].level == 1 && b.fonts[0].name == "math-main.woff2")
        #expect(try await api.slides(of: o.ebook, chapter: 1, token: "t") == Slides(css: "p{}", s: ["<p>1</p>", "<p>2</p>"]))
        #expect(try await api.part(b.programs[0], of: o.ebook, token: "t") == Data("x".utf8))
        do { _ = try await api.slides(of: o.ebook, chapter: 2, token: "t"); Issue.record("too many is a refusal") } catch APIError.refused(429, let p) { #expect(p?.retryAfter == 17) }
        #expect(asked.all.dropFirst() == ["/api/v1/ebooks/e1/chapters/1?v=v1", "/api/v1/ebooks/e1/parts/anim.js?v=v1", "/api/v1/ebooks/e1/chapters/2?v=v1"])
    }

    @Test func whereASlideIs() throws {
        let b = MadeUpSlides.book(open: 5)
        #expect(b.chapters.map(\.open) == [4, 1] && b.count == 7)
        let p = try #require(b.place(5)); #expect(p.chapter.number == 2 && p.slide == 1 && p.isOpen)
        #expect(!b.isOpen(6) && b.isOpen(1) && b.place(99)?.slide == 3 && b.place(-4)?.slide == 1)
        #expect(MadeUpSlides.book().isOpen(7) && MadeUpSlides.chapter(2, open: 5).s.count == 1 && MadeUpSlides.contents.last?.page == 7)
    }

    /// The book's program can send anything: only known facts, in range, are believed.
    @Test func whatTheFrameSays() {
        #expect(SlideNews(["is": "slide", "slide": 3.0, "html": "<b>"], slides: 3) == .slide(3) && SlideNews(["is": "edge", "way": -1.0], slides: 3) == .edge(-1))
        #expect(SlideNews(["is": "done", "quiz": "q-1", "best": 2.0], slides: 3) == .done(quiz: "q-1", best: 2) && SlideNews(["is": "ready"], slides: 0) == .ready)
        let bad: [Any] = ["slide", ["is": "go", "url": "/"], ["is": "slide", "slide": 4.0], ["is": "slide", "slide": 0.0], ["is": "slide", "slide": 1.5], ["is": "slide", "slide": "1"], ["is": "edge", "way": 2.0], ["is": "done", "quiz": "<b>", "best": 1.0], ["is": "done", "quiz": "q", "best": Double.nan], ["is": "done", "quiz": String(repeating: "q", count: 65), "best": 1.0]]
        for b in bad { #expect(SlideNews(b, slides: 3) == nil, "\(b)") }
    }

    @Test func theBestResultStays() throws {
        var s = QuizScores(); s.done("b", "q", 2); s.done("b", "q", 1); s.done("c", "q", 0)
        for n in 0..<600 { s.done("d", "q\(n)", 1) }
        #expect(s["b"] == ["q": 2] && s["c"] == ["q": 0] && s["d"].count == 500 && s["none"].isEmpty)
        #expect(try JSONDecoder().decode(QuizScores.self, from: JSONEncoder().encode(s)) == s)
    }
}
