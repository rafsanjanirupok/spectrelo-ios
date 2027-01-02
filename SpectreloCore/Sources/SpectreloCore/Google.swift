import CryptoKit
import Foundation

/// Sign in with Google with PKCE: what comes back through the address is a code that is worth nothing without the secret
/// kept here. The answer is an ID token that our server checks. The browser window itself belongs to the app.
public struct GoogleRequest: Sendable {
    public enum Failure: Error, Equatable, Sendable {
        case cancelled
        /// The answer was not for this request, or had no code. The text is Google's own error word.
        case window(String)
        case trade(status: Int, word: String)
        case offline
    }

    public let clientID: String
    /// The website's client id: Google names it in the token, and the server accepts it.
    public let serverClientID: String
    let state: String
    let secret: String

    public init(clientID: String, serverClientID: String) {
        self.init(clientID: clientID, serverClientID: serverClientID, state: Self.random(), secret: Self.random())
    }

    init(clientID: String, serverClientID: String, state: String, secret: String) {
        self.clientID = clientID; self.serverClientID = serverClientID; self.state = state; self.secret = secret
    }

    public var scheme: String { clientID.split(separator: ".").reversed().joined(separator: ".") }
    var redirect: String { "\(scheme):/oauth2redirect" }

    public func url(language: String? = nil) -> URL {
        var c = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        c.queryItems = [
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "response_type", value: "code"),
            .init(name: "scope", value: "openid email profile"), .init(name: "prompt", value: "select_account"), .init(name: "state", value: state),
            .init(name: "code_challenge", value: Self.base64url(Data(SHA256.hash(data: Data(secret.utf8))))), .init(name: "code_challenge_method", value: "S256"),
            .init(name: "audience", value: serverClientID),
        ] + (language.map { [.init(name: "hl", value: $0)] } ?? [])
        return c.url!
    }

    public func code(from back: URL) throws -> String {
        let items = URLComponents(url: back, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw Failure.window("state") }
        if let error = value("error") { throw error == "access_denied" ? Failure.cancelled : Failure.window(error) }
        guard let code = value("code") else { throw Failure.window("no code") }
        return code
    }

    func tokenRequest(code: String) -> URLRequest {
        var r = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 20)
        r.httpMethod = "POST"
        r.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        let fields = [("client_id", clientID), ("redirect_uri", redirect), ("grant_type", "authorization_code"), ("code", code), ("code_verifier", secret), ("audience", serverClientID)]
        r.httpBody = Data(fields.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }.joined(separator: "&").utf8)
        return r
    }

    public func idToken(for code: String, transport: Transport = API.network) async throws -> String {
        struct Answer: Decodable { let id_token: String?; let error: String? }
        let data: Data, status: Int
        do { (data, status) = try await transport(tokenRequest(code: code)) } catch APIError.offline { throw Failure.offline }
        let answer = try? JSONDecoder().decode(Answer.self, from: data)
        guard status == 200, let token = answer?.id_token else { throw Failure.trade(status: status, word: answer?.error ?? "no token") }
        return token
    }

    /// The photo's address in an ID token. Only for showing it: the server is the one that checks the token.
    public static func picture(in idToken: String) -> URL? {
        struct Claims: Decodable { let picture: String? }
        let parts = idToken.split(separator: ".")
        guard parts.count == 3 else { return nil }
        var s = parts[1].replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        s += String(repeating: "=", count: (4 - s.count % 4) % 4)
        guard let data = Data(base64Encoded: s), let p = (try? JSONDecoder().decode(Claims.self, from: data))?.picture,
              let url = URL(string: p), url.scheme == "https", url.host()?.hasSuffix(".googleusercontent.com") == true else { return nil }
        // Google sends a 96 px picture; the round picture needs up to 3 x 72.
        return URL(string: p.replacing(/=s\d+-c$/, with: "=s216-c")) ?? url
    }

    private static func random() -> String { base64url(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }) }
    private static func base64url(_ d: Data) -> String {
        d.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
