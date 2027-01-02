import SpectreloCore
import SwiftUI
import WebKit

/// Spectrelo's live room. The meeting service draws the pictures and the sound of the class in a frame of its own; the bar,
/// the resources and the questions around it are the app's.
@Observable
final class LiveRoom: NSObject, WKNavigationDelegate, WKUIDelegate {
    enum Step: Equatable { case opening, inside, over, failed }
    let pass: LiveRoomPass
    @ObservationIgnored let web: WKWebView
    private(set) var step = Step.opening
    @ObservationIgnored private var mayLoad = false
    @ObservationIgnored private var end: Task<Void, Never>?
    private final class Ear: NSObject, WKScriptMessageHandler {
        weak var room: LiveRoom?
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) { if m.frameInfo.isMainFrame, let w = m.body as? String { room?.hear(w) } }
    }

    init(_ p: LiveRoomPass) {
        pass = p
        let c = WKWebViewConfiguration(), ear = Ear()
        c.allowsInlineMediaPlayback = true; c.mediaTypesRequiringUserActionForPlayback = []; c.websiteDataStore = .nonPersistent()
        c.userContentController.add(ear, name: "room")
        web = WKWebView(frame: .zero, configuration: c)
        super.init()
        ear.room = self; web.navigationDelegate = self; web.uiDelegate = self; web.isOpaque = false; web.backgroundColor = .black; web.scrollView.isScrollEnabled = false; web.scrollView.contentInsetAdjustmentBehavior = .never
    }
    private static let me = "https://" + (Bundle.main.bundleIdentifier ?? "app").lowercased()

    func open() {
        end?.cancel(); step = .opening; mayLoad = true
        let wish = String(decoding: pass.wish, as: UTF8.self).replacingOccurrences(of: "<", with: "\\u003c")
        web.loadHTMLString("""
        <!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover"><style>html,body,#r{margin:0;height:100%;background:#000;overflow:hidden}iframe{border:0}</style><div id="r"></div>
        <script>const say = (w) => webkit.messageHandlers.room.postMessage(w), wish = \(wish);
        function go() { try { const a = new JitsiMeetExternalAPI("\(pass.domain)", { ...wish, parentNode: document.getElementById("r") }); a.addListener("videoConferenceJoined", () => say("inside")); a.addListener("readyToClose", () => say("over")); document.querySelector("iframe").addEventListener("load", () => say("inside")) } catch (e) { say("failed") } }</script>
        <script src="https://\(pass.domain)/external_api.js" onload="go()" onerror="say('failed')"></script>
        """, baseURL: URL(string: Self.me))
        UIApplication.shared.isIdleTimerDisabled = true
        end = Task { [weak self, pass] in
            try? await Task.sleep(for: .seconds(25)); guard !Task.isCancelled else { return }
            if self?.step == .opening { self?.leave(.failed); return }
            try? await Task.sleep(for: .seconds(max(0, pass.shuts.timeIntervalSinceNow))); guard !Task.isCancelled else { return }
            self?.leave(.over)
        }
    }
    private func hear(_ w: String) { switch w { case "inside": if step == .opening { step = .inside }; case "over": leave(.over); case "failed": leave(.failed); default: break } }
    /// Camera, microphone and connection are let go at once, not when the page is forgotten.
    func leave(_ s: Step = .over) {
        guard step == .opening || step == .inside else { return }
        step = s; end?.cancel(); end = nil; mayLoad = true; web.loadHTMLString("", baseURL: nil); UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Nothing but the room itself may take this page's place.
    func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        guard a.targetFrame?.isMainFrame != false else { decisionHandler(.allow); return }
        decisionHandler(mayLoad ? .allow : .cancel); mayLoad = false
    }
    /// The phone itself asks the student the first time. Only the room gets the answer.
    func webView(_ w: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame f: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping @MainActor (WKPermissionDecision) -> Void) {
        decisionHandler(origin.host == pass.domain ? .grant : .deny)
    }
}
