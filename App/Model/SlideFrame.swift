import os
import SpectreloCore
import WebKit

/// The closed frame an animated book runs in: the one place in the app with a web view. The book's program came with an
/// upload, so it is locked in, exactly as on the website: two frames without an origin, no address allowed, and one
/// private channel that carries a few plain facts. The student's sign-in never enters it; the app fetches, and hands in.
final class SlideFrame: NSObject, WKNavigationDelegate, WKUIDelegate {
    /// What all chapters share.
    struct Shared: Sendable { var styles: [String], programs: [String], fonts: [String: Data] }

    let web: WKWebView
    var heard: (SlideNews) -> Void = { _ in }
    /// The system took the page's memory away: it has to be begun again.
    var lost: () -> Void = {}
    private static let world = WKContentWorld.world(name: "spectrelo")
    private var slides = 0
    private var page: CheckedContinuation<Void, any Error>?
    private var isBegun = false

    /// Keeps the web view from holding on to its owner.
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var frame: SlideFrame?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard m.frameInfo.isMainFrame, let frame, let news = SlideNews(m.body, slides: frame.slides) else { return }
            frame.heard(news)
        }
    }

    #if DEBUG
    private final class Finger: NSObject, WKScriptMessageHandler {
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { Logger(subsystem: "com.spectrelo.focus", category: "book").notice("finger \(String(describing: m.body), privacy: .public)") }
    }
    #endif

    private static func text(_ name: String) -> String { try! String(contentsOf: Bundle.main.url(forResource: name, withExtension: "txt")!, encoding: .utf8) }
    private static func data(_ font: Data) -> String { "data:font/woff2;base64," + font.base64EncodedString() }

    override init() {
        let c = WKWebViewConfiguration(), ear = Ear()
        c.websiteDataStore = .nonPersistent()
        c.preferences.javaScriptCanOpenWindowsAutomatically = false
        c.userContentController.addUserScript(WKUserScript(source: Self.text("frame.js") + Self.text("host.js"), injectionTime: .atDocumentEnd, forMainFrameOnly: true, in: Self.world))
        c.userContentController.add(ear, contentWorld: Self.world, name: "book")
        #if DEBUG
        // Tests with -touches: what became of a finger inside the book, in the log.
        if ProcessInfo.processInfo.arguments.contains("-touches") {
            c.userContentController.addUserScript(WKUserScript(source: "['touchstart','touchend','touchcancel'].forEach(n=>addEventListener(n,e=>{const t=e.changedTouches[0];webkit.messageHandlers.finger.postMessage(n+' '+Math.round(t.clientX)+','+Math.round(t.clientY)+' '+e.target.tagName+'.'+e.target.className)},{capture:true,passive:true}))", injectionTime: .atDocumentStart, forMainFrameOnly: false, in: Self.world))
            c.userContentController.add(Finger(), contentWorld: Self.world, name: "finger")
        }
        #endif
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        ear.frame = self; web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false
        #if canImport(UIKit)
        web.isOpaque = false; web.backgroundColor = .clear; web.scrollView.backgroundColor = .clear
        web.scrollView.isScrollEnabled = false; web.scrollView.contentInsetAdjustmentBehavior = .never; web.scrollView.pinchGestureRecognizer?.isEnabled = false
        #endif
    }

    /// Loads the empty page and puts the book's look and program into its frame. `ready` is heard when it can be shown.
    func begin(_ s: Shared, title: String) async throws {
        // A second lock beside the frame's own policy: this web view can fetch nothing at all.
        let no = #"[{"trigger":{"url-filter":"^https?:"},"action":{"type":"block"}},{"trigger":{"url-filter":"^wss?:"},"action":{"type":"block"}}]"#
        guard let rules = try await WKContentRuleListStore.default().compileContentRuleList(forIdentifier: "nothing", encodedContentRuleList: no) else { throw APIError.unreadable(status: 0) }
        web.configuration.userContentController.removeAllContentRuleLists(); web.configuration.userContentController.add(rules)
        isBegun = false
        try await withCheckedThrowingContinuation { k in
            page?.resume(throwing: CancellationError()); page = k
            web.loadHTMLString(#"<!doctype html><html><head><meta charset="utf-8"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data: blob:; font-src data: blob:; media-src data: blob:; form-action 'none'; base-uri 'none'"><meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, user-scalable=no"><style>html,body,iframe{margin:0;border:0;padding:0;width:100%;height:100%;display:block;overflow:hidden;background:transparent}</style></head><body></body></html>"#, baseURL: nil)
        }
        let texts = Dictionary(uniqueKeysWithValues: (Bundle.main.urls(forResourcesWithExtension: "woff2", subdirectory: nil) ?? []).compactMap { u in (try? Data(contentsOf: u)).map { (u.lastPathComponent, Self.data($0)) } })
        assert(texts.count == 9, "the fonts of the slides' text")
        // The slide scrolls up and down only: a finger moving sideways is a turn, never the start of a scroll that takes the touch away.
        let turns = "html,body,#book,#book-stage,#book-page,#book-page .body{touch-action:pan-y}"
        try await call("begin(css, js, files, texts, player, label)", ["css": s.styles + [turns], "js": s.programs, "files": s.fonts.mapValues(Self.data), "texts": texts, "player": Self.text("player.js"), "label": title])
    }

    /// Hands a chapter in. `at`: its slide, nil for the last. `all`: with every step of the slide shown.
    func show(_ c: Slides, at: Int?, all: Bool, scores: [String: Double]) async throws {
        slides = c.s.count
        try await call("show(css, slides, at, all, scores)", ["css": c.css, "slides": c.s, "at": at as Any? ?? "last", "all": all, "scores": scores])
    }
    enum Order { case go(Int), step(Int), zoom(Double), line(Bool), dark(Bool) }
    func say(_ o: Order) {
        let m: [String: Any] = switch o { case .go(let n): ["do": "go", "slide": n]; case .step(let by): ["do": "step", "by": by]; case .zoom(let z): ["do": "zoom", "zoom": z]; case .line(let on): ["do": "say", "on": on]; case .dark(let on): ["do": "dark", "dark": on] }
        Task { try? await call("say(m)", ["m": m]) }
    }
    /// Values go in as values, never written into the script.
    private func call(_ script: String, _ values: [String: Any]) async throws { _ = try await web.callAsyncJavaScript(script, arguments: values, in: nil, contentWorld: Self.world) }

    // MARK: Nothing leads out

    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // The empty page, once; then only the frames made inside it.
        let at = a.request.url?.absoluteString ?? ""
        if a.targetFrame?.isMainFrame == true { decisionHandler(!isBegun && at == "about:blank" ? .allow : .cancel); isBegun = true } else { decisionHandler(["about:srcdoc", "about:blank"].contains(at) && a.targetFrame != nil ? .allow : .cancel) }
    }
    func webView(_ w: WKWebView, didFinish n: WKNavigation!) { page?.resume(); page = nil }
    func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { page?.resume(throwing: e); page = nil }
    func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { page?.resume(throwing: e); page = nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { page?.resume(throwing: CancellationError()); page = nil; lost() }
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? { nil }
    #if canImport(UIKit)
    func webView(_ w: WKWebView, contextMenuConfigurationFor e: WKContextMenuElementInfo) async -> UIContextMenuConfiguration? { nil }
    #endif
}
