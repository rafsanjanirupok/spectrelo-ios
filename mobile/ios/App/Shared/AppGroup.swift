import Foundation
import Security

/// The folder an app shares with its own widgets. Whoever signs the app may rename the group (a free Apple account must),
/// so its real name is read from the profile the app was signed with. Nil: signed without one.
enum AppGroup {
    static let folder: URL? = {
        let usual = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String
        return (signed() + [usual].compactMap { $0 }).lazy.compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first
    }()

    private static func signed() -> [String] {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url),
              let from = data.range(of: Data("<plist".utf8)), let to = data.range(of: Data("</plist>".utf8), in: from.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(from: data[from.lowerBound..<to.upperBound], format: nil) as? [String: Any],
              let rights = plist["Entitlements"] as? [String: Any] else { return [] }
        return rights["com.apple.security.application-groups"] as? [String] ?? []
    }

    static func read<T: Decodable>(_ name: String) -> T? { data(name).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }

    static func data(_ name: String) -> Data? {
        folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name)) } ?? keychain(name)
    }

    /// Kept twice: in the shared folder, and in the keychain for an app that was signed without one. Both are readable by a
    /// widget on a locked phone, once it was unlocked after starting.
    static func write(_ data: Data?, _ name: String) {
        if let url = folder?.appendingPathComponent(name) {
            if let data { try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) } else { try? FileManager.default.removeItem(at: url) }
        }
        SecItemDelete(item(name) as CFDictionary)
        guard let data else { return }
        SecItemAdd(item(name).merging([kSecValueData as String: data, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]) { $1 } as CFDictionary, nil)
    }

    /// No access group is named: the app and its widget then use the first one they were signed with, which is the same for
    /// both when the signer copied it from the profile ("TEAM.*").
    private static func item(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "com.spectrelo.shared", kSecAttrAccount as String: name]
    }

    private static func keychain(_ name: String) -> Data? {
        var found: CFTypeRef?
        SecItemCopyMatching(item(name).merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &found)
        return found as? Data
    }
}
