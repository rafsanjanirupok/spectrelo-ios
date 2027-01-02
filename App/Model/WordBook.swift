import SpectreloCore
import SwiftUI
import WebKit

/// One open EPUB. Its words flow to the size of the letters, so its pages have no numbers: a place is named as the
/// website names it, by the same engine (epub.js), and is the same place there. The book runs in a closed page: its own
/// programs never run, no address can be reached from it, and the student's sign-in never enters it.
@Observable
final class WordBook: NSObject, MarkDesk {
    enum State { case opening, ready, stopped(LocalizedStringResource) }
    struct Entry: Identifiable, Equatable { let id: Int, title: String, href: String, depth: Int, section: Int }
    struct Hit: Identifiable, Equatable { let id: Int, cfi: String, words: String, section: Int }
    struct Look: Equatable { var size: Int, line: Double, tone: BookPages.Tone }
    private enum Trouble: Error { case tooLarge, unreadable }

    let book: Book
    private(set) var state = State.opening
    private(set) var contents: [Entry] = []
    /// How much was read, from 0 to 1. Known once the book was measured, a moment after it opened.
    private(set) var part = 0.0
    private(set) var isMeasured = false
    private(set) var isFirst = false
    private(set) var isLast = false
    private(set) var isRightToLeft = false
    private(set) var section = 0
    private(set) var lights: [FileMark] = []
    private(set) var bookmarks: [FileMark] = []
    /// The bookmarks that stand on the page now.
    private(set) var here: [String] = []
    private(set) var picked: PickedWords?
    private(set) var chosen: FileMark?
    private(set) var markTrouble: LocalizedStringResource?
    private(set) var hits: [Hit]?
    private(set) var isSearching = false
    /// Where one was before a jump.
    private(set) var back: String?
    /// A link of the book that leads out of the app.
    var leaves: URL?
    var byArea = false
    let isFindingWords = false

    @ObservationIgnored let web: WKWebView
    @ObservationIgnored private let app: AppModel
    @ObservationIgnored private var file: OwnFile?
    @ObservationIgnored private var cfi: String?
    @ObservationIgnored private var hrefs: [String] = []
    @ObservationIgnored private var numbers: [BookSection] = []
    @ObservationIgnored private var found: String?
    @ObservationIgnored private var look = Look(size: 100, line: 1.6, tone: .light)
    @ObservationIgnored private var page_: CheckedContinuation<Void, any Error>?
    @ObservationIgnored private var isBegun = false
    private static let world = WKContentWorld.world(name: "flow")

    /// Keeps the web view from holding on to its owner.
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var book: WordBook?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if m.frameInfo.isMainFrame, let b = m.body as? [String: Any], let k = b["k"] as? String { book?.hears(k, b) } }
    }
    private static func text(_ name: String) -> String { try! String(contentsOf: Bundle.main.url(forResource: name, withExtension: "txt")!, encoding: .utf8) }

    init(book: Book, app: AppModel) {
        self.book = book; self.app = app
        let c = WKWebViewConfiguration(), ear = Ear()
        c.websiteDataStore = .nonPersistent(); c.preferences.javaScriptCanOpenWindowsAutomatically = false
        // The unpacker waits for its turn many times in a large book; the system's own timers would make it slow.
        let turns = "{const c = new MessageChannel(), q = []; c.port1.onmessage = () => { const f = q.shift(); if (f) f() }; window.setImmediate = (f, ...a) => { q.push(() => f(...a)); c.port2.postMessage(0); return 0 }; window.clearImmediate = () => {}}\n"
        for s in [turns, Self.text("jszip.js"), Self.text("epub.js"), Self.text("flow.js")] { c.userContentController.addUserScript(WKUserScript(source: s, injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world)) }
        c.userContentController.add(ear, contentWorld: Self.world, name: "flow")
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        ear.book = self; part = book.own?.progress ?? 0; web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false; web.scrollView.contentInsetAdjustmentBehavior = .never; web.scrollView.pinchGestureRecognizer?.isEnabled = false
        for d in [UISwipeGestureRecognizer.Direction.left, .right] { let s = UISwipeGestureRecognizer(target: self, action: #selector(swiped)); s.direction = d; s.delegate = self; web.addGestureRecognizer(s) }
    }

    // MARK: Opening

    func open(_ look: Look) async {
        guard let f = book.own else { return }
        if case .ready = state { return }
        state = .opening; self.look = look
        do {
            if app.kept.state(book.id) == .asksForInternet { await app.files.load(); if app.kept.state(book.id) == .asksForInternet { throw KeptTrouble.asksForInternet } }
            let kept = app.kept.file(book.id), o = try await app.files.open(f), pieces = kept ?? o.pieces
            guard pieces.length <= Pieces.mostWhole else { throw Trouble.tooLarge }
            file = o.file; lights = o.lights; bookmarks = app.files.bookmarks(f.id); if cfi == nil { cfi = o.file.cfi }
            let data = try await pieces.whole()
            if book.at != nil { numbers = (try? await app.files.ask { try await $0.sections(of: f.id, token: $1) }) ?? [] }
            try Task.checkCancellation()
            try await blank()
            for start in stride(from: 0, to: data.count, by: 3 << 20) { try await call("take(part)", ["part": data[start..<min(data.count, start + 3 << 20)].base64EncodedString()]) }
            var o2 = Self.values(look)
            if let c = cfi { o2["cfi"] = c }
            if let n = book.at, back == nil, let a = numbers.first(where: { $0.page == n })?.anchor { o2["href"] = a; o2["words"] = book.quote ?? ""; back = cfi }
            try await call("await begin(o)", ["o": o2])
            state = .ready; draw()
            if numbers.isEmpty { numbers = (try? await app.files.ask { try await $0.sections(of: f.id, token: $1) }) ?? [] }
        } catch is CancellationError {
        } catch Trouble.tooLarge { state = .stopped("This book is too large to be read in the app. It opens on the website.")
        } catch is WKError { state = .stopped("This book cannot be shown.")
        } catch { state = .stopped(ReaderModel.words(error)) }
    }
    /// The closed page the book is drawn in: letters, looks and pictures out of the book itself, and nothing else.
    private func blank() async throws {
        isBegun = false
        try await withCheckedThrowingContinuation { k in
            page_?.resume(throwing: CancellationError()); page_ = k
            web.loadHTMLString(#"<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline' blob: data:; img-src blob: data:; font-src blob: data:; media-src blob: data:; frame-src 'self' about: blob:"><meta name="viewport" content="width=device-width,initial-scale=1"><style>html,body{margin:0;height:100%;overflow:hidden;-webkit-text-size-adjust:100%}#page{position:absolute;inset:0}</style></head><body><div id="page"></div></body></html>"#, baseURL: URL(string: "https://book.invalid"))
        }
    }
    /// Values go in as values, never written into the script.
    @discardableResult private func call(_ script: String, _ values: [String: Any] = [:]) async throws -> Any? { try await web.callAsyncJavaScript(script, arguments: values, in: nil, contentWorld: Self.world) }
    private func tell(_ script: String, _ values: [String: Any] = [:]) { guard case .ready = state else { return }; Task { _ = try? await call(script, values) } }
    private static func values(_ l: Look) -> [String: Any] {
        let ink: UInt32 = switch l.tone { case .light: 0x141A33; case .sepia: 0x433422; case .dark: 0xE9ECF8 }
        func hex(_ c: UInt32) -> String { "#" + String(format: "%06x", Int(c)) }
        return ["size": l.size, "line": l.line, "paper": hex(l.tone.paper), "ink": hex(ink)]
    }
    func change(_ l: Look) { guard l != look else { return }; look = l; tell("look(o)", ["o": Self.values(l)]) }

    // MARK: What the page says

    private func hears(_ k: String, _ m: [String: Any]) {
        func number(_ n: String) -> Double? { (m[n] as? NSNumber)?.doubleValue }
        switch k {
        case "open":
            hrefs = m["sections"] as? [String] ?? []; isRightToLeft = m["rtl"] as? Bool ?? false
            contents = (m["contents"] as? [[String: Any]] ?? []).enumerated().compactMap { i, e in
                guard let t = e["title"] as? String, !t.isEmpty, let h = e["href"] as? String else { return nil }
                return Entry(id: i, title: t, href: h, depth: min(4, e["depth"] as? Int ?? 0), section: e["section"] as? Int ?? -1)
            }
        case "at":
            guard let c = m["cfi"] as? String else { return }
            let moved = c != cfi
            cfi = c; section = number("section").map { Int($0) } ?? 0; isFirst = m["first"] as? Bool ?? false; isLast = m["last"] as? Bool ?? false; here = m["kept"] as? [String] ?? []
            if let p = number("part"), p >= 0 { part = min(1, p); isMeasured = true }
            if back == c { back = nil }
            if moved { if chosen != nil { forgetPicked() }; if let f = file { app.files.read(f.id, at: c, part: part) } }
        case "picked": if let c = m["cfi"] as? String, let w = m["words"] as? String { chosen = nil; markTrouble = nil; picked = PickedWords(cfi: c, words: w) }
        case "none": if chosen == nil { picked = nil }
        case "mark": if let l = lights.first(where: { $0.id == m["id"] as? String }), let c = l.cfi { markTrouble = nil; chosen = l; picked = PickedWords(cfi: c, words: l.quote ?? "") }
        case "link": back = cfi
        case "out": if let s = m["to"] as? String, let u = URL(string: s), ["http", "https"].contains(u.scheme?.lowercased()) { leaves = u }
        case "tap":
            guard let x = number("x") else { return }
            if picked != nil { forgetPicked() } else if x < 0.2 { turn(isRightToLeft ? 1 : -1) } else if x > 0.8 { turn(isRightToLeft ? -1 : 1) }
        default: break
        }
    }

    // MARK: Moving

    func turn(_ by: Int) { tell("await turn(by)", ["by": by]) }
    @objc private func swiped(_ s: UISwipeGestureRecognizer) { guard picked == nil else { return }; turn((s.direction == .left) == isRightToLeft ? -1 : 1) }
    func go(_ place: String) { if place != cfi { back = cfi }; tell("await go(to)", ["to": place]) }
    func go(_ h: Hit) { found = h.cfi; draw(); go(h.cfi) }
    func go(part p: Double) { back = cfi; tell("await goPart(p)", ["p": p]) }
    func goBack() { if let b = back { back = nil; tell("await go(to)", ["to": b]) } }
    var chapter: Entry? { contents.last { $0.section >= 0 && $0.section <= section } }
    /// The numbered part the page stands in, as the server counts them; 0 while that is not known.
    var page: Int { hrefs.indices.contains(section) ? numbers.first { $0.anchor == hrefs[section] }?.page ?? 0 : 0 }
    /// The chapter that is open, to be read aloud.
    func words() async -> String { ((try? await call("return words()")) as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }

    func search(_ q: String) async {
        let q = q.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2 else { hits = nil; isSearching = false; return }
        isSearching = true
        try? await Task.sleep(for: .milliseconds(300)); if Task.isCancelled { return }
        let r = (try? await call("return await search(q)", ["q": q])) as? [[String: Any]] ?? []
        guard !Task.isCancelled else { return }
        hits = r.enumerated().compactMap { i, h in (h["cfi"] as? String).map { Hit(id: i, cfi: $0, words: h["words"] as? String ?? "", section: h["section"] as? Int ?? -1) } }; isSearching = false
    }
    func title(of section: Int) -> String? { contents.last { $0.section >= 0 && $0.section <= section }?.title }

    // MARK: Marks

    var isSearchable: Bool { file?.hasText == true }
    var isMarked: Bool { !here.isEmpty }
    private func draw() {
        var list: [[String: Any]] = lights.filter { !$0.isOld }.compactMap { m in m.cfi.map { ["id": m.id, "cfi": $0, "colour": Self.hex(m.colour.ink)] } }
        if let found, !list.contains(where: { $0["cfi"] as? String == found }) { list.append(["id": "found", "cfi": found, "colour": Self.hex(UIColor(Color.brand))]) }
        tell("draw(list, marks)", ["list": list, "marks": bookmarks.compactMap { b in b.cfi.map { ["id": b.id, "cfi": $0] } }])
    }
    private static func hex(_ c: UIColor) -> String {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0
        c.getRed(&r, green: &g, blue: &b, alpha: nil)
        return "#" + [r, g, b].map { String(format: "%02x", Int(max(0, min(1, $0)) * 255)) }.joined()
    }
    /// Marking begins with a finger held on a word; this only ends it.
    func marking(_ on: Bool) { forgetPicked(); markTrouble = nil }
    func forgetPicked() { picked = nil; chosen = nil; tell("drop()") }

    func bookmark() async {
        guard let file, let cfi else { return }
        do {
            if here.isEmpty { bookmarks.append(try await app.files.ask { try await $0.mark(cfi: cfi, in: file, token: $1) }) }
            else { for id in here { try await app.files.ask { try await $0.unmark(id, token: $1) }; bookmarks.removeAll { $0.id == id } } }
            draw()
        } catch { markTrouble = ReaderModel.words(error) }
    }
    func light(_ colour: FileMark.Colour, note: String?, doubt: String?) async -> Bool {
        guard let file, let picked else { return false }
        markTrouble = nil
        do {
            if let c = chosen, note == nil, doubt == nil {
                try await app.files.ask { try await $0.recolour(mark: c.id, colour, token: $1) }
                if let i = lights.firstIndex(where: { $0.id == c.id }) { lights[i].colour = colour }
            } else { lights.append(try await app.files.ask { try await $0.highlight(picked, colour, note: note, doubt: doubt, in: file, token: $1) }) }
            if self.picked == picked { forgetPicked() } // a newer choice stays
            draw(); return true
        } catch { markTrouble = ReaderModel.words(error); return false }
    }
    func unlight(_ m: FileMark) async -> Bool {
        do { try await app.files.ask { try await $0.unmark(m.id, token: $1) }; lights.removeAll { $0.id == m.id }; if chosen?.id == m.id { forgetPicked() }; draw(); return true } catch { markTrouble = ReaderModel.words(error); return false }
    }
    func relight(_ m: FileMark) async -> Bool {
        guard let file, let c = m.cfi else { return false }
        do { lights.append(try await app.files.ask { try await $0.highlight(PickedWords(cfi: c, words: m.quote ?? ""), m.colour, note: m.note, doubt: m.doubt, in: file, token: $1) }); draw(); return true } catch { markTrouble = ReaderModel.words(error); return false }
    }
    /// The server cannot find them again in another copy of an EPUB.
    func moveOldLights() async -> MarksMoved? { nil }
    func write(_ text: String, isDoubt: Bool, id: String) async throws {
        guard let file, let picked else { return }
        try await app.files.ask { api, token in
            if isDoubt { try await api.doubt(text, id: id, about: picked, in: file, token: token) } else { try await api.note(text, id: id, about: picked, in: file, token: token) }
        }
        _ = await light(isDoubt ? .pink : .yellow, note: isDoubt ? nil : id, doubt: isDoubt ? id : nil)
    }

    func close() { if let f = file { app.files.sendWords(f.id, after: .zero) } }
}

extension WordBook: WKNavigationDelegate, WKUIDelegate, UIGestureRecognizerDelegate {
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // The empty page, once; then only the frames made inside it.
        if a.targetFrame?.isMainFrame == true { decisionHandler(isBegun ? .cancel : .allow); isBegun = true } else { decisionHandler(a.targetFrame != nil && a.request.url?.scheme == "about" ? .allow : .cancel) }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { page_?.resume(); page_ = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { page_?.resume(throwing: e); page_ = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { page_?.resume(throwing: e); page_ = nil }
    /// The system took the page's memory away: it is opened again at the same place.
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { page_?.resume(throwing: CancellationError()); page_ = nil; if case .ready = state { state = .opening; let l = look; Task { await open(l) } } }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
