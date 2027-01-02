import Observation
import SwiftUI
import WebKit

/// A YouTube lesson as the website plays it: YouTube's official player in its privacy mode, with its own controls off and
/// ours over it. The same settings and the same moments as the website's `youtube.ts` and `VideoPlayer.tsx`.
@Observable
final class YouTubeFilm: NSObject {
    /// The one switch, as the website's YOUTUBE_CLEAN_FRAME (the owner's choice of 20 December 2026). On: YouTube's frame is
    /// three times taller than what shows, so its title, logo and links stand outside the picture; no touch reaches it; our
    /// picture covers it before the start, on a pause and at the end. Off: YouTube's own player, just as YouTube makes it.
    static let isClean = !UserDefaults.standard.bool(forKey: "tubeBare") // a test may ask for YouTube's own
    /// The made-up lesson's film: a stand-in with the same calls, so that samples and tests need no YouTube.
    static let madeUp = "made-up-f1m"

    private(set) var isPlaying = false
    private(set) var isWaiting = false
    private(set) var isOver = false
    private(set) var hasFailed = false
    /// YouTube's own number for what went wrong (150: may not be shown elsewhere, 153: did not know who asks), 0 for none.
    private(set) var code = 0
    /// Our cover is off: a second after it began, so that YouTube's title is gone by then.
    private(set) var isSeen = false
    private(set) var time = 0.0
    private(set) var length = 0.0
    private(set) var loaded = 0.0
    private(set) var speed = 1.0
    /// The second it goes on from, to be said once.
    private(set) var resumed: Double?
    /// It fills the screen: the page under it only looks as if it was left.
    var isFull = false

    let title: String
    @ObservationIgnored let web: WKWebView
    /// Second, length, speed (0 when it stands), and whether it came to its end.
    @ObservationIgnored var heard: (Double, Double, Double, Bool) -> Void = { _, _, _, _ in }
    @ObservationIgnored private let id: String
    @ObservationIgnored private var start: Double
    @ObservationIgnored private var isReady = false
    @ObservationIgnored private var wants = false
    @ObservationIgnored private var isBegun = false
    @ObservationIgnored private var mayLoad = false
    /// A jump was asked for: until the player is there, what it says is of the old place.
    @ObservationIgnored private var target: (second: Double, until: Date)?
    @ObservationIgnored private var showing: Task<Void, Never>?

    init(_ url: URL, title: String, from start: Double) {
        let name = url.lastPathComponent, other = name == Self.madeUp ? UserDefaults.standard.string(forKey: "tube") : nil // a test may ask for a real one
        id = other ?? name; self.title = title; self.start = start
        let c = WKWebViewConfiguration()
        c.websiteDataStore = .nonPersistent(); c.allowsInlineMediaPlayback = true; c.allowsPictureInPictureMediaPlayback = false; c.mediaTypesRequiringUserActionForPlayback = []
        web = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 180), configuration: c)
        super.init()
        web.navigationDelegate = self; web.uiDelegate = self; web.allowsLinkPreview = false; web.isUserInteractionEnabled = false; web.accessibilityElementsHidden = true
        web.scrollView.isScrollEnabled = false; web.scrollView.contentInsetAdjustmentBehavior = .never; web.isOpaque = false; web.backgroundColor = .black
        c.userContentController.add(Ear(self), name: "film")
        load()
    }
    /// The web view keeps whoever listens to it: it keeps this small one, and the film can go.
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var film: YouTubeFilm?
        init(_ f: YouTubeFilm) { film = f }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if m.frameInfo.isMainFrame, let b = m.body as? [String: Any], let k = b["k"] as? String { film?.hears(k, b) } }
    }

    private func load() {
        isBegun = false; isReady = false; hasFailed = false; mayLoad = true
        let me = "https://" + (Bundle.main.bundleIdentifier ?? "app").lowercased() // YouTube asks an app to name itself by its own id, in small letters
        web.loadHTMLString(Self.page(id, title: title, me: me), baseURL: URL(string: me))
    }
    func again() { start = time > 0 ? time : start; wants = true; isWaiting = true; load() }
    func close() {
        showing?.cancel(); heard = { _, _, _, _ in }
        isPlaying = false; web.pauseAllMediaPlayback(); web.configuration.userContentController.removeAllScriptMessageHandlers(); mayLoad = true; web.loadHTMLString("", baseURL: nil)
    }

    // MARK: What the controls ask

    func press() { isPlaying ? pause() : play() }
    func play() {
        if hasFailed { again(); return }
        guard isReady else { wants = true; isWaiting = true; return }
        if isOver { isOver = false; jump(to: 0) }
        call("p.playVideo()")
    }
    func pause() { wants = false; call("p.pauseVideo()") }
    func jump(to s: Double) {
        let s = max(0, length > 0 ? min(s, length) : s)
        time = s; if s < length - 1 { isOver = false }
        guard isReady, isBegun else { start = s; return } // YouTube jumps only once it plays
        target = (s, .now + 4); call("p.seekTo(\(s),true)")
    }
    func run(at r: Double) { speed = r; if isReady { call("p.setPlaybackRate(\(r))") } }
    func saidResumed() { resumed = nil }
    private func call(_ js: String) { web.evaluateJavaScript(js + ";0", completionHandler: nil) }

    // MARK: What the player says

    private func hears(_ k: String, _ b: [String: Any]) {
        func n(_ x: String) -> Double { let v = (b[x] as? NSNumber)?.doubleValue ?? 0; return v.isFinite ? v : 0 }
        switch k {
        case "ready":
            isReady = true; if n("d") > 0 { length = n("d") }
            if start > 0, length <= 0 || start < length - 5 { time = start; resumed = start } else { start = 0; time = 0 }
            if speed != 1 { call("p.setPlaybackRate(\(speed))") }
            if wants { call("p.playVideo()") }
        case "s": state(Int(n("v")))
        case "t": moved(to: n("t"), of: n("d"), loaded: n("l"))
        case "over": ended()
        case "err": code = Int(n("v")); hasFailed = true; isPlaying = false; isWaiting = false; isSeen = false
        default: break
        }
    }
    /// YouTube's own numbers: 0 ended, 1 plays, 2 pause, 3 loads.
    private func state(_ s: Int) {
        switch s {
        case 1:
            let went = isPlaying; isPlaying = true; isWaiting = false; isOver = false; wants = false; hasFailed = false
            if !isBegun { isBegun = true; if start > 0 { jump(to: start) } }
            showing?.cancel()
            if went { isSeen = true } else { showing = Task { [weak self] in try? await Task.sleep(for: .seconds(1)); if !Task.isCancelled { self?.isSeen = true } } }
        case 2: showing?.cancel(); isPlaying = false; isWaiting = false; isSeen = false; if isBegun, target == nil { heard(time, length, 0, false) }
        case 3: showing?.cancel(); isWaiting = true; isSeen = false
        case 0: ended()
        default: break
        }
    }
    private func ended() {
        guard !isOver else { return }
        showing?.cancel(); isPlaying = false; isWaiting = false; isSeen = false; isOver = true; target = nil; time = length
        heard(length, length, 0, true)
    }
    private func moved(to t: Double, of d: Double, loaded l: Double) {
        if d > 0 { length = d }; loaded = min(1, max(0, l))
        if let g = target { if abs(t - g.second) < 3 || g.until < .now { target = nil } else { return } }
        guard isBegun, !isOver else { return }
        time = t; if isPlaying { heard(t, length, speed, false) }
    }

    // MARK: The page

    private static func page(_ id: String, title: String, me: String) -> String {
        func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "\"", with: "&quot;").replacingOccurrences(of: "<", with: "&lt;") }
        // Only the letters a YouTube id has can stand here.
        let id = id.filter { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
        let film: String
        if id == madeUp { film = standIn } else {
            var u = URLComponents(string: "https://www.youtube-nocookie.com/embed/\(id)")!
            u.queryItems = ["controls": "0", "rel": "0", "playsinline": "1", "disablekb": "1", "fs": "0", "iv_load_policy": "3", "modestbranding": "1", "cc_load_policy": "0", "enablejsapi": "1", "origin": me].sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            film = """
            <iframe id="p" title="\(safe(title))" src="\(safe(u.url!.absoluteString))" allow="autoplay; encrypted-media" referrerpolicy="strict-origin-when-cross-origin"></iframe>
            <script src="https://www.youtube.com/iframe_api" onerror="say({k:'err',v:0})"></script>
            """
        }
        return """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="referrer" content="strict-origin-when-cross-origin"><title>\(safe(title))</title>
        <style>html,body{margin:0;height:100%;overflow:hidden;background:#000}#p{position:absolute;left:0;top:-100%;width:100%;height:300%;border:0}</style>
        <script>
        let p,k,n=0;const say=m=>webkit.messageHandlers.film.postMessage(m);
        const now=()=>say({k:'t',t:p.getCurrentTime()||0,d:p.getDuration()||0,l:p.getVideoLoadedFraction()||0});
        // Four times a second while it plays; stopped just before the end, so that YouTube's own end screen never shows.
        const look=()=>{const d=p.getDuration()||0;if(d>1&&p.getCurrentTime()>=d-.35){clearInterval(k);p.pauseVideo();say({k:'over'});return}if(++n%2)now()};
        function onYouTubeIframeAPIReady(){p=new YT.Player('p',{events:{onReady:()=>say({k:'ready',d:p.getDuration()||0}),onError:e=>say({k:'err',v:e.data}),onStateChange:e=>{clearInterval(k);if(e.data===1)k=setInterval(look,250);else if(e.data===2)now();say({k:'s',v:e.data})}}})}
        </script>\(film)
        """
    }
    /// Drawn by the page: a wave in the middle, and above and below it a bar like the ones that must never be seen.
    private static let standIn = """
    <div id="p"><b style="position:absolute;top:0;left:0;right:0;background:red;color:#fff;font:20px sans-serif">MARK THAT MUST NOT SHOW</b><canvas id="c" width="640" height="360" style="position:absolute;left:0;width:100%;top:33.333%;height:33.334%"></canvas><b style="position:absolute;bottom:0;left:0;right:0;background:red;color:#fff;font:20px sans-serif">MARK THAT MUST NOT SHOW</b></div>
    <script>window.YT={Player:function(i,o){let t=0,s=5,r=1,k;const D=120,c=document.getElementById('c').getContext('2d'),tell=x=>{s=x;o.events.onStateChange({data:x})};
    const draw=()=>{c.fillStyle='#0d1221';c.fillRect(0,0,640,360);for(let i=0;i<=32;i++){const x=i*20,y=180+70*Math.sin(x/70-t*2.2),m=i===12;c.fillStyle=m?'#fff':'#85b8ff';c.beginPath();c.arc(x,y,m?13:6,0,7);c.fill()}};draw();
    this.playVideo=()=>{if(s===1)return;tell(3);setTimeout(()=>{tell(1);clearInterval(k);k=setInterval(()=>{t+=.05*r;if(t>=D){t=D;clearInterval(k);draw();tell(0)}else draw()},50)},300)};
    this.pauseVideo=()=>{clearInterval(k);if(s===1||s===3)tell(2)};this.seekTo=x=>{t=x;draw()};this.getCurrentTime=()=>t;this.getDuration=()=>D;this.setPlaybackRate=x=>{r=x};this.getPlaybackRate=()=>r;this.getVideoLoadedFraction=()=>1;setTimeout(()=>o.events.onReady(),200)}};onYouTubeIframeAPIReady()</script>
    """
}

extension YouTubeFilm: WKNavigationDelegate, WKUIDelegate {
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        let u = a.request.url
        if a.targetFrame?.isMainFrame == true { decisionHandler(mayLoad ? .allow : .cancel); mayLoad = false } else { decisionHandler(TheirPlayer.isTheirs(u) || u?.scheme == "about" ? .allow : .cancel) }
    }
    /// Nothing leaves for YouTube.
    func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures f: WKWindowFeatures) -> WKWebView? { nil }
    func webViewWebContentProcessDidTerminate(_ w: WKWebView) { hasFailed = true; isPlaying = false; isWaiting = false; isSeen = false }
}
