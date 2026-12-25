import UIKit
import WebKit
import Capacitor

/// The one web view of the app. It is made once and moved between tabs, never loaded twice.
final class WebController: CAPBridgeViewController {
    let chrome = ChromePlugin()

    override func capacitorDidLoad() {
        [chrome, SecureStorePlugin(), FileSavePlugin(), PrintPlugin(), FocusServicePlugin(), GoogleSignInPlugin(), WidgetBridgePlugin()].forEach { bridge?.registerPluginInstance($0) }
        webView?.allowsBackForwardNavigationGestures = true
        webView?.scrollView.contentInsetAdjustmentBehavior = .never
        webView?.scrollView.keyboardDismissMode = .interactive
        webView?.isOpaque = false
        webView?.backgroundColor = .clear
        webView?.scrollView.backgroundColor = .clear
    }
}
