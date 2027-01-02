import Foundation
import Security

/// Where the device token lives.
public protocol Vault: Sendable {
    func read(_ name: String) throws -> String?
    func write(_ value: String?, _ name: String) throws
}

public struct VaultError: Error, Equatable, Sendable { public let status: OSStatus }

/// The phone's keychain: readable after the first unlock, on this phone only, never in a backup.
public struct Keychain: Vault {
    let service: String
    public init(service: String = "com.spectrelo.student") { self.service = service }

    private func query(_ name: String) -> [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: name]
    }

    public func read(_ name: String) throws -> String? {
        var q = query(name); q[kSecReturnData] = true; q[kSecMatchLimit] = kSecMatchLimitOne
        var out: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &out)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = out as? Data else { throw VaultError(status: status) }
        return String(data: data, encoding: .utf8)
    }

    public func write(_ value: String?, _ name: String) throws {
        SecItemDelete(query(name) as CFDictionary)
        guard let value else { return }
        var q = query(name)
        q[kSecValueData] = Data(value.utf8)
        q[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(q as CFDictionary, nil)
        guard status == errSecSuccess else { throw VaultError(status: status) }
    }
}

public final class MemoryVault: Vault, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String]
    private let failing: Bool
    public init(_ values: [String: String] = [:], failing: Bool = false) { self.values = values; self.failing = failing }
    public func read(_ name: String) throws -> String? { lock.withLock { values[name] } }
    public func write(_ value: String?, _ name: String) throws {
        if failing, value != nil { throw VaultError(status: errSecMissingEntitlement) }
        lock.withLock { values[name] = value }
    }
}

/// Signing in and out on this phone: the token goes to the vault, the name and picture to a small file.
public struct AccountKeeper: Sendable {
    public var api: API
    let vault: any Vault
    let file: URL, waiting: URL, reading: URL, shelved: URL
    /// The books kept for reading without internet.
    public let kept: KeptFiles

    public init(api: API, vault: any Vault, folder: URL) {
        self.api = api; self.vault = vault; file = folder.appending(path: "account.json"); waiting = folder.appending(path: "unsent.json")
        reading = folder.appending(path: "reading.json"); shelved = folder.appending(path: "shelf.json")
        kept = KeptFiles(folder: folder.appending(path: "kept"), vault: vault)
    }

    private static let token = "token", pending = "token-to-revoke"

    public func token() -> String? { try? vault.read(Self.token) }

    /// What to show at once on opening the app; nil means the sign-in screen.
    public func saved() -> SavedAccount? {
        guard token() != nil, let data = try? Data(contentsOf: file) else { return nil }
        return try? JSONDecoder().decode(SavedAccount.self, from: data)
    }

    public func keep(_ account: SavedAccount) { write(account, to: file) }

    /// Settings changed here that the server has not got yet.
    public func unsent() -> Unsent { (try? Data(contentsOf: waiting)).flatMap { try? JSONDecoder().decode(Unsent.self, from: $0) } ?? Unsent() }
    public func keep(_ unsent: Unsent) { if unsent.isEmpty { try? FileManager.default.removeItem(at: waiting) } else { write(unsent, to: waiting) } }

    /// Where the student is in each book, also what the account has not got yet.
    public func places() -> ReadingPlaces { (try? Data(contentsOf: reading)).flatMap { try? JSONDecoder().decode(ReadingPlaces.self, from: $0) } ?? ReadingPlaces() }
    public func keep(_ places: ReadingPlaces) { write(places, to: reading) }

    /// The shelf as it was last seen: titles only, to show at once on opening. What opens is asked of the server each time.
    public func shelf() -> Shelf? { (try? Data(contentsOf: shelved)).flatMap { try? Shelf(answer: $0) } }
    public func newShelf(token: String) async throws -> Shelf {
        let answer = try await api.shelfAnswer(token: token), new = try Shelf(answer: answer)
        if self.token() == token { write(answer, to: shelved) } // someone else may have signed in meanwhile
        return new
    }
    /// Everything of one student on this phone.
    private func forget() { kept.clear(); for f in [file, waiting, reading, shelved] { try? FileManager.default.removeItem(at: f) } }

    private func write(_ value: some Encodable, to file: URL) {
        if let data = try? JSONEncoder().encode(value) { write(data, to: file) }
    }
    private func write(_ data: Data, to file: URL) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: file, options: .atomic)
        #endif
    }

    public func finish(_ signedIn: API.SignedIn, picture: URL?) async throws -> SavedAccount {
        do { try vault.write(signedIn.token, Self.token) } catch {
            try? await api.revoke(token: signedIn.token) // never leave a live token this phone cannot use
            throw error
        }
        let account = SavedAccount(user: signedIn.user, picture: picture)
        forget(); keep(account) // never the last student's things
        return account
    }

    /// Forgets the account at once, then tells the server; offline, it is told next time.
    public func signOut() async {
        let old = token()
        try? vault.write(nil, Self.token)
        forget()
        guard let old else { return }
        do { try await api.revoke(token: old) } catch { try? vault.write(old, Self.pending) }
    }

    public func revokeLeftover() async {
        guard let old = try? vault.read(Self.pending) else { return }
        do { try await api.revoke(token: old); try vault.write(nil, Self.pending) } catch {}
    }
}
