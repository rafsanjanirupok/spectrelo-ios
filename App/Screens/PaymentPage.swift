import SpectreloCore
import SwiftUI
import WebKit

/// The payment company's own page. The app reads nothing on it, fills nothing in and runs nothing there; it only sees the
/// address that leads back to us, and then asks our server.
struct PaymentPage: View {
    let order: Order, page: URL, api: API?, back: (URL?) -> Void
    @State private var isLoading = true
    @State private var isBroken = false
    @State private var round = 0
    @State private var host: String?
    var body: some View {
        NavigationStack {
            ZStack {
                BankWeb(order: order, page: page, api: api, isLoading: $isLoading, isBroken: $isBroken, host: $host, back: back).id(round).opacity(isBroken ? 0 : 1).ignoresSafeArea(edges: .bottom)
                if isBroken {
                    VStack(spacing: Space.l) {
                        Text("The payment page did not open. Check the connection.").type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.center)
                        Button { isBroken = false; isLoading = true; round += 1 } label: { Text("Try again") }.buttonStyle(MainButton())
                    }
                    .padding(Space.xl)
                } else if isLoading { ProgressView() }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.paper)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { back(nil) }.accessibilityIdentifier("bank-close") }
                // Whose page this is stands above it all the time.
                ToolbarItem(placement: .principal) {
                    VStack(spacing: 0) {
                        Text("Payment page").type(.headline).foregroundStyle(Color.ink)
                        if let host { Label { Text(verbatim: host) } icon: { Image(systemName: "lock.fill") }.type(.caption).foregroundStyle(Color.muted).environment(\.layoutDirection, .leftToRight) }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.large).accessibilityElement(children: .combine)
                }
            }
        }
        .interactiveDismissDisabled()
    }
}

private struct BankWeb: UIViewRepresentable {
    let order: Order, page: URL, api: API?
    @Binding var isLoading: Bool
    @Binding var isBroken: Bool
    @Binding var host: String?
    let back: (URL?) -> Void

    final class Keeper: NSObject, WKNavigationDelegate, WKUIDelegate {
        var web: BankWeb
        private var isOver = false
        init(_ web: BankWeb) { self.web = web }
        func webView(_ w: WKWebView, decidePolicyFor a: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            let u = a.request.url
            if let api = web.api, Paying.isReturn(u, order: web.order.id, api: api) {
                decisionHandler(.cancel); if !isOver { isOver = true; web.back(u) }; return
            }
            decisionHandler(u?.scheme == "https" || u?.scheme == "about" ? .allow : .cancel)
        }
        /// A page that wants a new window gets this one: a wallet's step must not end in nothing.
        func webView(_ w: WKWebView, createWebViewWith c: WKWebViewConfiguration, for a: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            if a.request.url?.scheme == "https" { w.load(a.request) }
            return nil
        }
        func webView(_ w: WKWebView, didCommit n: WKNavigation!) { web.host = w.url?.host(); web.isBroken = false }
        func webView(_ w: WKWebView, didFinish n: WKNavigation!) { web.isLoading = false }
        func webView(_ w: WKWebView, didFailProvisionalNavigation n: WKNavigation!, withError e: any Error) { failed(e) }
        func webView(_ w: WKWebView, didFail n: WKNavigation!, withError e: any Error) { web.isLoading = false }
        private func failed(_ e: any Error) {
            let e = e as NSError; web.isLoading = false
            if isOver || e.code == NSURLErrorCancelled || e.domain == "WebKitErrorDomain" { return } // stopped by us, or by the next page
            web.isBroken = true
        }
        /// The page's own questions. Without these it waits for an answer that never comes.
        func webView(_ w: WKWebView, runJavaScriptAlertPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
            guard let home = Self.top(w) else { completionHandler(); return }
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in completionHandler() }); home.present(a, animated: true)
        }
        func webView(_ w: WKWebView, runJavaScriptConfirmPanelWithMessage m: String, initiatedByFrame f: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
            guard let home = Self.top(w) else { completionHandler(false); return }
            let a = UIAlertController(title: nil, message: m, preferredStyle: .alert)
            a.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel) { _ in completionHandler(false) })
            a.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in completionHandler(true) }); home.present(a, animated: true)
        }
        private static func top(_ w: WKWebView) -> UIViewController? { var c = w.window?.rootViewController; while let n = c?.presentedViewController { c = n }; return c is UIAlertController ? nil : c }
    }
    func makeCoordinator() -> Keeper { Keeper(self) }
    func makeUIView(context: Context) -> WKWebView {
        let c = WKWebViewConfiguration(); c.websiteDataStore = .nonPersistent() // nothing of a payment stays on the phone
        let w = WKWebView(frame: .zero, configuration: c); w.navigationDelegate = context.coordinator; w.uiDelegate = context.coordinator; w.allowsLinkPreview = false; w.allowsBackForwardNavigationGestures = true
        if page.host() == "made.up" { w.loadHTMLString(madeUp, baseURL: page) } else { w.load(URLRequest(url: page)) }
        return w
    }
    func updateUIView(_ w: WKWebView, context: Context) { context.coordinator.web = self }
    static func dismantleUIView(_ w: WKWebView, coordinator: Keeper) { w.stopLoading(); w.navigationDelegate = nil; w.uiDelegate = nil }

    /// The bank of the made-up shop. No money, no company's name.
    private var madeUp: String {
        """
        <!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><style>body{font:17px -apple-system;margin:0;padding:24px;background:#f4f6f5;color:#16241e}a{display:block;padding:16px;border-radius:14px;text-align:center;text-decoration:none;margin-top:12px}p.n{background:#fff3cd;padding:10px 14px;border-radius:10px}</style>
        <p class="n">MADE-UP BANK. No real money moves.</p><h1>৳\(order.total / 100)</h1><p>\(order.number)</p>
        <a style="background:#17644a;color:#fff" href="/payment-return/\(order.id)?said=paid">Pay (made up)</a><a href="/payment-return/\(order.id)?said=failed">The payment fails</a>
        """
    }
}
