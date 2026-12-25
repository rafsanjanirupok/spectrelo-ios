import UIKit
import Capacitor
import Security

/// The page tells the menus what to show; the menus tell the page what was tapped. JS: web/src/native/iosChrome.ts.
@objc(ChromePlugin)
final class ChromePlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "ChromePlugin"
    let jsName = "Chrome"
    let pluginMethods: [CAPPluginMethod] = ["ready", "show", "hide", "modal"].map { CAPPluginMethod(name: $0, returnType: CAPPluginReturnPromise) }
    weak var shell: ShellController?

    @objc func ready(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.shell?.uncover(); call.resolve() }
    }

    @objc func show(_ call: CAPPluginCall) {
        guard let options = call.options, let data = try? JSONSerialization.data(withJSONObject: options),
              let config = try? JSONDecoder().decode(ChromeConfig.self, from: data) else { return call.reject("bad config") }
        DispatchQueue.main.async { self.shell?.show(config); call.resolve() }
    }

    @objc func hide(_ call: CAPPluginCall) {
        DispatchQueue.main.async { self.shell?.hide(); call.resolve() }
    }

    @objc func modal(_ call: CAPPluginCall) {
        let open = call.getBool("open") ?? false
        DispatchQueue.main.async { self.shell?.setModal(open); call.resolve() }
    }

    func send(_ event: String, _ data: [String: Any]) { notifyListeners(event, data: data) }
}

/// The device token, in the Keychain: on this device only, never in a backup. Same answers as Android's plugin.
@objc(SecureStorePlugin)
final class SecureStorePlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "SecureStorePlugin"
    let jsName = "SecureStore"
    let pluginMethods: [CAPPluginMethod] = ["get", "set", "remove"].map { CAPPluginMethod(name: $0, returnType: CAPPluginReturnPromise) }

    private func query(_ call: CAPPluginCall) -> [CFString: Any]? {
        guard let key = call.getString("key"), key.range(of: "^[A-Za-z0-9._-]{1,64}$", options: .regularExpression) != nil else {
            call.reject("invalid key", "invalid_key")
            return nil
        }
        return [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.spectrelo.app.securestore", kSecAttrAccount: key]
    }

    @objc func get(_ call: CAPPluginCall) {
        guard var q = query(call) else { return }
        q[kSecReturnData] = true
        var found: CFTypeRef?
        switch SecItemCopyMatching(q as CFDictionary, &found) {
        case errSecSuccess:
            guard let data = found as? Data, let value = String(data: data, encoding: .utf8) else { return call.reject("secure store read failed", "store_failed") }
            call.resolve(["value": value])
        case errSecItemNotFound: call.resolve(["value": NSNull()])
        default: call.reject("secure store read failed", "store_failed") // never "nothing stored"
        }
    }

    @objc func set(_ call: CAPPluginCall) {
        guard let value = call.getString("value") else { return call.reject("value is required", "invalid_value") }
        guard var q = query(call) else { return }
        let fields: [CFString: Any] = [kSecValueData: Data(value.utf8), kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        var status = SecItemUpdate(q as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound {
            q.merge(fields) { $1 }
            status = SecItemAdd(q as CFDictionary, nil)
        }
        status == errSecSuccess ? call.resolve() : call.reject("secure store write failed", "store_failed")
    }

    @objc func remove(_ call: CAPPluginCall) {
        guard let q = query(call) else { return }
        let status = SecItemDelete(q as CFDictionary)
        status == errSecSuccess || status == errSecItemNotFound ? call.resolve() : call.reject("secure store remove failed", "store_failed")
    }
}

/// A file the page made, in pieces, then Apple's share sheet (Save to Files, AirDrop, other apps). JS: lib/saveFile.ts.
@objc(FileSavePlugin)
final class FileSavePlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "FileSavePlugin"
    let jsName = "FileSave"
    let pluginMethods: [CAPPluginMethod] = ["begin", "append", "finish", "cancel"].map { CAPPluginMethod(name: $0, returnType: CAPPluginReturnPromise) }
    private var pending: [String: URL] = [:]
    private let lock = NSLock()
    private var folder: URL { FileManager.default.temporaryDirectory.appendingPathComponent("exports", isDirectory: true) }

    override func load() { try? FileManager.default.removeItem(at: folder) }

    private func file(_ id: String?) -> URL? { lock.withLock { id.flatMap { pending[$0] } } }
    private func forget(_ id: String?) { lock.withLock { if let id { pending[id] = nil } } }

    @objc func begin(_ call: CAPPluginCall) {
        let raw = (call.getString("name") ?? "").components(separatedBy: CharacterSet(charactersIn: "\\/:*?\"<>|").union(.controlCharacters)).joined(separator: "_")
        let clean = String(raw.trimmingCharacters(in: .whitespaces).drop { $0 == "." }.suffix(120))
        let id = UUID().uuidString, dir = folder.appendingPathComponent(id, isDirectory: true)
        let url = dir.appendingPathComponent(clean.isEmpty ? "spectrelo-file" : clean)
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try Data().write(to: url)
        } catch { return call.reject("could not start the file", "save_failed", error) }
        lock.withLock { pending[id] = url }
        call.resolve(["id": id])
    }

    @objc func append(_ call: CAPPluginCall) {
        guard let url = file(call.getString("id")) else { return call.reject("unknown file", "save_unknown") }
        do {
            guard let bytes = Data(base64Encoded: call.getString("data") ?? "") else { throw CocoaError(.fileReadCorruptFile) }
            let handle = try FileHandle(forWritingTo: url)
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: bytes)
            call.resolve()
        } catch { call.reject("could not write the file", "save_failed", error) }
    }

    @objc func finish(_ call: CAPPluginCall) {
        guard let url = file(call.getString("id")) else { return call.reject("unknown file", "save_unknown") }
        forget(call.getString("id"))
        DispatchQueue.main.async {
            guard let top = self.bridge?.viewController else { return call.reject("no screen", "save_failed") }
            let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = top.view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1, height: 1)
            sheet.popoverPresentationController?.permittedArrowDirections = []
            sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
            top.present(sheet, animated: true)
            call.resolve(["outcome": "shared"])
        }
    }

    @objc func cancel(_ call: CAPPluginCall) {
        if let url = file(call.getString("id")) { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        forget(call.getString("id"))
        call.resolve()
    }
}

/// window.print() does nothing in an app's web view. JS: web/src/native/print.ts.
@objc(PrintPlugin)
final class PrintPlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "PrintPlugin"
    let jsName = "Print"
    let pluginMethods: [CAPPluginMethod] = [CAPPluginMethod(name: "print", returnType: CAPPluginReturnPromise)]

    @objc func print(_ call: CAPPluginCall) {
        let name = String((call.getString("name") ?? "Spectrelo").prefix(80))
        DispatchQueue.main.async {
            guard let web = self.bridge?.webView else { return call.reject("print failed", "print_failed") }
            let info = UIPrintInfo.printInfo()
            info.jobName = name
            info.outputType = .general
            let printer = UIPrintInteractionController.shared
            printer.printInfo = info
            printer.printFormatter = web.viewPrintFormatter()
            if web.traitCollection.userInterfaceIdiom == .pad {
                printer.present(from: CGRect(x: web.bounds.midX, y: web.bounds.midY, width: 1, height: 1), in: web, animated: true)
            } else {
                printer.present(animated: true)
            }
            call.resolve()
        }
    }
}
