import AuthenticationServices
import Capacitor
import CryptoKit

/// Sign in with Google in Apple's own sign-in window (Google refuses web views). The answer is an ID token the server
/// checks, the same contract as Android's plugin. JS: web/src/native/googleSignIn.ts.
/// PKCE: what comes back through the address is a code that is worth nothing without the secret kept here.
@objc(GoogleSignInPlugin)
final class GoogleSignInPlugin: CAPInstancePlugin, CAPBridgedPlugin, ASWebAuthenticationPresentationContextProviding {
    let identifier = "GoogleSignInPlugin"
    let jsName = "GoogleSignIn"
    let pluginMethods: [CAPPluginMethod] = [CAPPluginMethod(name: "signIn", returnType: CAPPluginReturnPromise)]
    private var session: ASWebAuthenticationSession?

    private struct Answer: Decodable { let id_token: String? }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        bridge?.viewController?.view.window ?? ASPresentationAnchor()
    }

    @objc func signIn(_ call: CAPPluginCall) {
        // Not a secret: every installed app shows it ("Spectrelo iPhone" in Google Cloud).
        guard let client = Bundle.main.object(forInfoDictionaryKey: "GoogleClientID") as? String, client.hasSuffix(".apps.googleusercontent.com") else {
            return call.reject("Google sign-in is not set up", "not_configured")
        }
        let scheme = client.split(separator: ".").reversed().joined(separator: ".")
        let back = "\(scheme):/oauth2redirect"
        let secret = Self.random(), state = Self.random()
        var ask = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        ask.queryItems = [
            "client_id": client, "redirect_uri": back, "response_type": "code", "scope": "openid email profile", "prompt": "select_account",
            "state": state, "code_challenge": Self.base64url(Data(SHA256.hash(data: Data(secret.utf8)))), "code_challenge_method": "S256",
            "audience": call.getString("serverClientId") ?? client,
        ].map { URLQueryItem(name: $0.key, value: $0.value) }

        DispatchQueue.main.async {
            let session = ASWebAuthenticationSession(url: ask.url!, callback: .customScheme(scheme)) { url, error in
                self.session = nil
                if let error {
                    let left = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
                    return call.reject(left ? "cancelled" : "sign-in failed", left ? "cancelled" : "failed", error)
                }
                let items = url.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false)?.queryItems } ?? []
                let value = { (name: String) in items.first { $0.name == name }?.value }
                guard value("state") == state else { return call.reject("sign-in failed", "failed") }
                if value("error") == "access_denied" { return call.reject("cancelled", "cancelled") }
                guard let code = value("code") else { return call.reject("sign-in failed", "failed") }
                Task { await self.trade(call, ["client_id": client, "redirect_uri": back, "grant_type": "authorization_code", "code": code, "code_verifier": secret, "audience": call.getString("serverClientId") ?? client]) }
            }
            session.presentationContextProvider = self
            self.session = session
            if !session.start() { self.session = nil; call.reject("sign-in failed", "failed") }
        }
    }

    private func trade(_ call: CAPPluginCall, _ fields: [String: String]) async {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!, timeoutInterval: 20)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let safe = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: safe) ?? "")" }.joined(separator: "&").utf8)
        guard let (data, _) = try? await URLSession(configuration: .ephemeral).data(for: request),
              let token = (try? JSONDecoder().decode(Answer.self, from: data))?.id_token else { return call.reject("sign-in failed", "failed") }
        call.resolve(["idToken": token])
    }

    private static func random() -> String {
        base64url(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    private static func base64url(_ data: Data) -> String {
        data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
