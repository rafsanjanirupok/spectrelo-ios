import UIKit
import UserNotifications
import WebKit
import WidgetKit

/// What the menus say to the page, and the page to the menus (web/admin/native.ts).
@MainActor final class AdminChrome: NSObject, WKScriptMessageHandler {
    private static let connect = "app-widget", alerts = "app-alerts"
    weak var shell: ShellController?
    fileprivate weak var web: WebController?

    func send(_ event: String, _ data: [String: Any]) {
        if data["id"] as? String == Self.connect { web?.widgetCode(); return }
        if data["id"] as? String == Self.alerts { Task { await web?.orderAlerts() }; return }
        guard let json = try? JSONSerialization.data(withJSONObject: data.merging(["event": event]) { $1 }) else { return }
        web?.webView?.evaluateJavaScript("window.dispatchEvent(new CustomEvent('spectrelo:app',{detail:\(String(decoding: json, as: UTF8.self))}))", completionHandler: nil)
    }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        let from = message.frameInfo
        guard from.isMainFrame, from.securityOrigin.protocol == "https", from.securityOrigin.host == WebController.host,
              let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "show":
            guard var menus = body["menus"] as? [String: Any], var list = menus["menu"] as? [[String: Any]] else { return }
            list.insert(["id": Self.connect, "title": "Connect widget", "symbol": "square.grid.2x2"], at: 0)
            list.insert(["id": Self.alerts, "title": "Order alerts in this app", "symbol": "bell.badge"], at: 0)
            menus["menu"] = list
            guard JSONSerialization.isValidJSONObject(menus), let data = try? JSONSerialization.data(withJSONObject: menus),
                  let config = try? JSONDecoder().decode(ChromeConfig.self, from: data) else { return }
            web?.hasMenus = true
            shell?.show(config)
            Task { await web?.askForAlerts() }
        case "hide": shell?.hide()
        case "modal": shell?.setModal(body["open"] as? Bool ?? false)
        case "key": (body["key"] as? String).map(SalesKey.keep)
        default: break
        }
    }
}

/// The one web view of the admin app. The same members as the student app's, so both share ShellController.
final class WebController: UIViewController, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate {
    static let host = "spectrelo.com"
    let chrome = AdminChrome()
    private(set) var webView: WKWebView?
    var start = "dashboard"
    fileprivate var hasMenus = false
    private var askedForAlerts = false
    private var bar: UIStatusBarStyle = .default
    private var loaded = false
    private var notice: UIView?
    private var files: [ObjectIdentifier: URL] = [:]

    override var preferredStatusBarStyle: UIStatusBarStyle { bar }
    func setStatusBarStyle(_ style: UIStatusBarStyle) { bar = style; setNeedsStatusBarAppearanceUpdate() }

    override func loadView() {
        let set = WKWebViewConfiguration()
        set.applicationNameForUserAgent = "SpectreloAdmin/1"
        set.allowsInlineMediaPlayback = true
        set.userContentController.add(chrome, name: "spectreloAdmin")
        let page = WKWebView(frame: .zero, configuration: set)
        page.navigationDelegate = self
        page.uiDelegate = self
        page.allowsBackForwardNavigationGestures = true
        page.scrollView.contentInsetAdjustmentBehavior = .never
        page.scrollView.keyboardDismissMode = .interactive
        page.isOpaque = false
        page.backgroundColor = .clear
        page.scrollView.backgroundColor = .clear
        let pull = UIRefreshControl()
        pull.addAction(UIAction { [weak page] _ in page?.reload() }, for: .valueChanged)
        page.scrollView.refreshControl = pull
        chrome.web = self
        webView = page
        view = page
        open(start)
    }

    func open(_ name: String) { go(URL(string: "https://\(Self.host)/admin/\(name)")!) }

    private func go(_ url: URL) {
        notice?.removeFromSuperview()
        notice = nil
        webView?.load(URLRequest(url: url))
    }

    private static func isAdmin(_ url: URL) -> Bool {
        url.scheme == "https" && url.host() == host && (url.path() == "/admin" || url.path().hasPrefix("/admin/"))
    }

    // MARK: Where it may go

    /// The admin stays here; every other address opens in Safari, without the admin's sign-in.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction) async -> WKNavigationActionPolicy {
        guard let url = action.request.url else { return .cancel }
        if action.shouldPerformDownload { return url.scheme == "blob" || url.scheme == "data" || Self.isAdmin(url) ? .download : .cancel }
        if let frame = action.targetFrame, !frame.isMainFrame { return .allow }
        if Self.isAdmin(url) {
            // The next page is told whether the widgets still need their key.
            webView.configuration.userContentController.removeAllUserScripts()
            webView.configuration.userContentController.addUserScript(WKUserScript(source: "window.spectreloAdminApp={needsKey:\(SalesKey.needed)}", injectionTime: .atDocumentStart, forMainFrameOnly: true))
            return .allow
        }
        if ["https", "http", "mailto", "tel"].contains(url.scheme) { _ = await UIApplication.shared.open(url) }
        return .cancel
    }

    func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse) async -> WKNavigationResponsePolicy {
        let sent = (response.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Disposition")?.lowercased() ?? ""
        return response.canShowMIMEType && !sent.hasPrefix("attachment") ? .allow : .download
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url {
            if Self.isAdmin(url) { webView.load(action.request) } else if ["https", "http"].contains(url.scheme) { UIApplication.shared.open(url) }
        }
        return nil
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        hasMenus = false
        chrome.shell?.setModal(false)
        // The sign-in page: whoever signed out, or was signed out, leaves no numbers on the Home Screen.
        if webView.url?.path().hasPrefix("/admin/login") == true { SalesKey.forget() }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loaded = true
        webView.scrollView.refreshControl?.endRefreshing()
        chrome.shell?.uncover()
        // A page without the new menus (sign-in, the older pages) shows its own.
        Task { [weak self] in
            try? await Task.sleep(for: .seconds(1))
            if let self, !self.hasMenus { self.chrome.shell?.hide() }
        }
    }

    // MARK: When it cannot load

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        webView.scrollView.refreshControl?.endRefreshing()
        let e = error as NSError
        // Cancelled by the next tap, sent to Safari, or turned into a download.
        guard !(e.domain == NSURLErrorDomain && e.code == NSURLErrorCancelled), !(e.domain == "WebKitErrorDomain" && e.code == 102) else { return }
        chrome.shell?.uncover()
        let target = (e.userInfo[NSURLErrorFailingURLErrorKey] as? URL) ?? webView.url
        if loaded { return ask("Not connected", "The page could not be opened. Check the internet and try again.", ["Cancel", "Try again"]) { if $0 == 1 { self.go(target ?? URL(string: "https://\(Self.host)/admin/dashboard")!) } } }
        var empty = UIContentUnavailableConfiguration.empty()
        empty.image = UIImage(systemName: "wifi.slash")
        empty.text = "Not connected"
        empty.secondaryText = "Check the internet and try again."
        empty.button = .filled()
        empty.button.title = "Try again"
        empty.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.open(self?.start ?? "dashboard") }
        notice?.removeFromSuperview()
        let sign = UIContentUnavailableView(configuration: empty)
        sign.backgroundColor = .systemBackground
        sign.frame = view.bounds
        sign.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(sign)
        notice = sign
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { webView.scrollView.refreshControl?.endRefreshing() }

    /// iOS took the page's memory while the app was away: without this the screen stays white.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { webView.reload() }

    // MARK: Questions of the page

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
        ask(nil, message, ["OK"]) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
        ask(nil, message, ["Cancel", "OK"]) { completionHandler($0 == 1) }
    }

    /// An answer is always given: WebKit stops the app when it never comes.
    private func ask(_ title: String?, _ message: String, _ buttons: [String], then: @escaping (Int) -> Void) {
        guard view.window != nil, presentedViewController == nil else { return then(0) }
        let box = UIAlertController(title: title, message: message, preferredStyle: .alert)
        for (i, name) in buttons.enumerated() { box.addAction(UIAlertAction(title: name, style: name == "Cancel" ? .cancel : .default) { _ in then(i) }) }
        present(box, animated: true)
    }

    /// The person's own way to give the widgets their key, when the app's signing keeps the two apart.
    fileprivate func widgetCode() {
        guard let key = SalesKey.current else { return ask("Connect widget", "The code is not here yet. Pull the page down to reload it, wait a moment and try again.", ["OK"]) { _ in } }
        WidgetCenter.shared.reloadAllTimelines()
        ask("Connect widget", "First look at the widget: it may show your numbers in a moment. If not, copy the code, hold the widget, choose Edit Widget and paste it. The code shows sales numbers only. Do not share it.", ["Cancel", "Copy code"]) {
            if $0 == 1 { UIPasteboard.general.setItems([["public.utf8-plain-text": key]], options: [.localOnly: true, .expirationDate: Date.now + 600]) }
        }
    }

    /// iOS asks once by itself, the first time a signed-in page is on the screen; a no is left alone (the menu item stays).
    fileprivate func askForAlerts() async {
        guard !askedForAlerts else { return }
        askedForAlerts = true
        let center = UNUserNotificationCenter.current()
        guard await center.notificationSettings().authorizationStatus == .notDetermined,
              (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        await orderAlerts()
    }

    /// The menu item, and the first yes: a test, so the admin sees one at once.
    fileprivate func orderAlerts() async {
        let center = UNUserNotificationCenter.current()
        guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else {
            return ask("Order alerts are off", "Allow notifications for Spectrelo Admin in the iPhone's Settings.", ["Cancel", "Open Settings"]) {
                if $0 == 1, let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            }
        }
        let content = UNMutableNotificationContent()
        content.title = "Test · order alerts"
        content.body = "Order alerts from Spectrelo Admin look like this."
        content.sound = .default
        do { try await center.add(UNNotificationRequest(identifier: "test", content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 5, repeats: false))) } catch { return ask("Order alerts", error.localizedDescription, ["OK"]) { _ in } }
        let ready = SalesKey.current != nil
        ask("Order alerts are on", (ready ? "" : "The app has no key for the orders yet: pull the page down to reload it. ") + "A test comes in 5 seconds. While the app is closed, iPhone decides when it may look for new orders, so an alert can be late. Do not swipe the app away: that stops it from looking.", ["OK"]) { _ in }
    }

    // MARK: Downloads (order lists, reports): saved, then Apple's share sheet

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) { download.delegate = self }
    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) { download.delegate = self }

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: (suggestedFilename as NSString).lastPathComponent)
        files[ObjectIdentifier(download)] = file
        return file
    }

    func downloadDidFinish(_ download: WKDownload) {
        guard let file = files.removeValue(forKey: ObjectIdentifier(download)) else { return }
        let share = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        share.popoverPresentationController?.sourceView = view
        share.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
        share.popoverPresentationController?.permittedArrowDirections = []
        share.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        present(share, animated: true)
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        files.removeValue(forKey: ObjectIdentifier(download))
        ask("Not downloaded", "Check the internet and try again.", ["OK"]) { _ in }
    }
}
