import SpectreloCore
import SwiftUI
import WebKit

/// A lesson on YouTube, Vimeo or Google Drive, in that company's own player, exactly as it makes it: nothing covers it and
/// nothing of it is hidden. This web view knows nothing of the student. YouTube itself says, by its own published way, how far
/// the video is; the others say nothing, so such a lesson is ticked by hand.
struct TheirPlayer: UIViewRepresentable {
    let host: Lesson.Host, url: URL, title: String, start: Double
    /// Second, length, speed (0 when it stands), and whether it came to its end.
    let heard: (Double, Double, Double, Bool) -> Void

    private static let homes = ["youtube-nocookie.com", "youtube.com", "youtu.be", "google.com", "googleapis.com", "vimeo.com"]
    static func isTheirs(_ u: URL?) -> Bool { guard u?.scheme == "https", let h = u?.host()?.lowercased() else { return false }; return homes.contains { h == $0 || h.hasSuffix("." + $0) } }

    final class Keeper: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        var heard: (Double, Double, Double, Bool) -> Void = { _, _, _, _ in }
        private var isBegun = false
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            guard m.frameInfo.isMainFrame, let b = m.body as? [String: Double], let t = b["t"], let d = b["d"], let r = b["r"], t.isFinite, d.isFinite else { return }
            heard(t, d, max(0, min(r, 4)), b["over"] == 1)
        }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if a.targetFrame?.isMainFrame == true { decisionHandler(isBegun ? .cancel : .allow); isBegun = true } else { decisionHandler(TheirPlayer.isTheirs(a.request.url) || a.request.url?.scheme == "about" ? .allow : .cancel) }
        }
        /// "Watch on YouTube" and the like: their link, so it opens where they mean it to, outside this app.
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if a.navigationType == .linkActivated, let u = a.request.url, TheirPlayer.isTheirs(u) { UIApplication.shared.open(u) }
            return nil
        }
    }
    func makeCoordinator() -> Keeper { Keeper() }

    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent(); c.allowsInlineMediaPlayback = true; c.allowsPictureInPictureMediaPlayback = false
        c.userContentController.add(context.coordinator, name: "film")
        let w = WKWebView(frame: .zero, configuration: c)
        w.navigationDelegate = context.coordinator; w.uiDelegate = context.coordinator; w.allowsLinkPreview = false
        w.scrollView.isScrollEnabled = false; w.scrollView.contentInsetAdjustmentBehavior = .never
        w.isOpaque = false; w.backgroundColor = .black
        // YouTube asks an app to name itself by its own id.
        let me = "https://" + (Bundle.main.bundleIdentifier ?? "app").lowercased()
        w.loadHTMLString(page(me), baseURL: URL(string: me))
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) { context.coordinator.heard = heard }
    static func dismantleUIView(_ w: WKWebView, coordinator: Keeper) { w.configuration.userContentController.removeAllScriptMessageHandlers(); w.pauseAllMediaPlayback(); w.loadHTMLString("", baseURL: nil) }

    private func page(_ me: String) -> String {
        let real = url.lastPathComponent == YouTubeFilm.madeUp ? UserDefaults.standard.string(forKey: "tube") : nil
        var u = URLComponents(url: real.map { url.deletingLastPathComponent().appending(path: $0) } ?? url, resolvingAgainstBaseURL: false)!
        if host == .youtube { u.queryItems = [.init(name: "playsinline", value: "1"), .init(name: "enablejsapi", value: "1"), .init(name: "rel", value: "0"), .init(name: "origin", value: me), .init(name: "start", value: String(Int(start)))] }
        func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;") }
        let follow = host != .youtube ? "" : """
        <script src="https://www.youtube.com/iframe_api"></script><script>
        function onYouTubeIframeAPIReady(){let p,last=2;const say=over=>{const d=p.getDuration()||0;if(d)webkit.messageHandlers.film.postMessage({t:p.getCurrentTime()||0,d,r:last===1?p.getPlaybackRate():0,over:over?1:0})};
        p=new YT.Player('p',{events:{onStateChange:e=>{last=e.data;if(last===0)say(1);else if(last!==3&&last!==-1&&last!==5)say(0)}}});setInterval(()=>{if(last===1)say(0)},1000)}</script>
        """
        return """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin"><style>html,body{margin:0;height:100%;background:#000}iframe{border:0;width:100%;height:100%}</style>
        <iframe id="p" title="\(safe(title))" src="\(safe(u.url!.absoluteString))" allow="autoplay; encrypted-media; fullscreen" allowfullscreen referrerpolicy="strict-origin-when-cross-origin"></iframe>\(follow)
        """
    }
}
