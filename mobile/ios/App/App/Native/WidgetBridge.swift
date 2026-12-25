import Capacitor
import WidgetKit

/// Taps on a widget, kept until the page is there to answer.
@MainActor final class WidgetTaps {
    static let shared = WidgetTaps()
    fileprivate weak var plugin: WidgetBridgePlugin? { didSet { if let tap = waiting { waiting = nil; send(tap) } } }
    private var waiting: [String: Any]?

    func open(_ path: String) { send(["action": "open", "path": path]) }

    func startFocus() {
        let now = StudySnapshot.load()
        guard now.signedIn else { return open("/today") }
        send(["action": "focus-start", "path": "/focus", "minutes": now.focusMinutes ?? NSNull()])
    }

    private func send(_ tap: [String: Any]) {
        if let plugin { plugin.notifyListeners("widgetAction", data: tap, retainUntilConsumed: true) } else { waiting = tap }
    }
}

/// JS: web/src/native/widgets.ts, the same plugin name and answers as on Android.
@objc(WidgetBridgePlugin)
final class WidgetBridgePlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "WidgetBridgePlugin"
    let jsName = "WidgetBridge"
    let pluginMethods: [CAPPluginMethod] = ["update", "clear", "getInstalled"].map { CAPPluginMethod(name: $0, returnType: CAPPluginReturnPromise) }

    override func load() { Task { @MainActor in WidgetTaps.shared.plugin = self } }

    @objc func update(_ call: CAPPluginCall) {
        guard let snapshot = call.options?["snapshot"], JSONSerialization.isValidJSONObject(snapshot), let data = try? JSONSerialization.data(withJSONObject: snapshot),
              (try? JSONDecoder().decode(StudySnapshot.self, from: data)) != nil else { return call.reject("invalid snapshot") }
        keep(data, call)
    }

    @objc func clear(_ call: CAPPluginCall) { keep(nil, call) }
    @objc func getInstalled(_ call: CAPPluginCall) { answer(call) }

    private func keep(_ data: Data?, _ call: CAPPluginCall) {
        AppGroup.write(data, StudySnapshot.file)
        WidgetCenter.shared.reloadAllTimelines()
        answer(call)
    }

    /// `shared`: whether this way of installing the app lets its widgets see the student's reviews.
    private func answer(_ call: CAPPluginCall) {
        WidgetCenter.shared.getCurrentConfigurations { result in
            let kinds = ((try? result.get()) ?? []).map(\.kind)
            call.resolve(["today": kinds.filter { $0 == "today" }.count, "focus": kinds.filter { $0 == "focus" }.count, "shared": AppGroup.folder != nil])
        }
    }
}
