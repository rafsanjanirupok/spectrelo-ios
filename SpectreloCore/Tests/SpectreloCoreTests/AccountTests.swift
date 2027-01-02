import Foundation
import Testing
@testable import SpectreloCore

func fixture(_ name: String) throws -> Data { try Data(contentsOf: Bundle.module.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")!) }
func api(_ status: Int, _ data: Data, seen: (@Sendable (URLRequest) -> Void)? = nil) -> API {
    API(language: "bn", transport: { r in seen?(r); return (data, status) })
}
func folder() -> URL { FileManager.default.temporaryDirectory.appending(path: UUID().uuidString) }
func body(_ r: URLRequest) -> [String: Any] { (try? JSONSerialization.jsonObject(with: r.httpBody ?? Data())) as? [String: Any] ?? [:] }

// token.json and me.json were captured from the practice site and made anonymous; signup-required.json is written from the server's code.
@Suite struct AccountTests {
    @Test func readsTheTokenAnswerAndMe() async throws {
        let signedIn = try await api(201, fixture("token")).signIn(email: "student@example.com", password: "x")
        #expect(signedIn.token == "test-token" && signedIn.user.displayName == "Nadia Karim" && signedIn.user.initials == "NK")
        #expect(try await api(200, fixture("me")).me(token: "t") == signedIn.user)
    }

    @Test func aStrangeFieldNeverBreaksSignIn() throws {
        let json = #"{"id":"1","display_name":"A","email":"a@example.com","email_verified":true,"onboarding_completed":"yes","suspension":7,"locale":{"x":1},"new_thing":[]}"#
        #expect(try JSONDecoder().decode(User.self, from: Data(json.utf8)).displayName == "A")
    }

    @Test func aNewGoogleStudentIsAskedFirst() async throws {
        let answer = try await api(409, fixture("signup-required")).signIn(google: "proof")
        #expect(answer == .newAccount(.init(credential: "proof", email: "new@example.com", suggestedName: "Nadia")))
    }

    @Test func confirmingSendsTheSameProofWithAgeAndName() async throws {
        let data = try fixture("token")
        _ = try await api(201, data, seen: { r in
            let b = body(r)
            #expect(r.url?.absoluteString == "https://spectrelo.com/api/v1/auth/token/google" && r.httpMethod == "POST")
            #expect(b["credential"] as? String == "proof" && b["age_confirmed"] as? Bool == true && b["display_name"] as? String == "Nadia" && b["locale"] as? String == "bn")
            #expect(b["device_name"] as? String == "Spectrelo app on iPhone" && r.value(forHTTPHeaderField: "User-Agent")!.contains("iPhone") && r.value(forHTTPHeaderField: "X-Client-Platform") == "ios")
        }).signIn(google: "proof", newName: "Nadia")
    }

    @Test func theFirstTryNeverConfirmsTheAge() async throws {
        _ = try await api(409, fixture("signup-required"), seen: { #expect(body($0)["age_confirmed"] == nil) }).signIn(google: "proof")
    }

    @Test(arguments: [("Not open yet", "It opens on Friday.", "Not open yet. It opens on Friday."), ("Is it you?", "Sign in.", "Is it you? Sign in."), ("এখনো খোলেনি", "শুক্রবার খুলবে।", "এখনো খোলেনি। শুক্রবার খুলবে।"),
                      ("Not open yet", "শুক্রবার খুলবে।", "শুক্রবার খুলবে।"), ("Too late.", "Too late for this exam.", "Too late for this exam."), ("", "Only this.", "Only this."), ("Only this.", "", "Only this.")])
    func aRefusalSpeaksLikeTheWebsite(title: String, detail: String, words: String) throws {
        #expect(try JSONDecoder().decode(Problem.self, from: JSONEncoder().encode(["title": title, "detail": detail])).words == words)
    }

    @Test(arguments: [("google_other_account", 409), ("google_invalid", 422), ("google_unavailable", 503)])
    func otherRefusalsKeepTheirWords(code: String, status: Int) async throws {
        let data = Data(#"{"title":"No","detail":"Because","code":"\#(code)"}"#.utf8)
        let error = await #expect(throws: APIError.self) { try await api(status, data).signIn(google: "proof") }
        #expect(error?.problem?.code == code && error?.problem?.words == (code == "google_other_account" ? "Because" : "No. Because") && error?.status == status)
    }

    @Test func aPageInsteadOfAnAnswerIsUnreadable() async throws {
        await #expect(throws: APIError.unreadable(status: 200)) { try await api(200, Data("<html>".utf8)).me(token: "t") }
        let error = await #expect(throws: APIError.self) { try await api(502, Data("<html>".utf8)).me(token: "t") }
        #expect(error == .refused(status: 502, nil))
    }

    @Test func keepsTheAccountAndSignsOut() async throws {
        let vault = MemoryVault(), place = folder()
        let keeper = AccountKeeper(api: api(204, Data()), vault: vault, folder: place)
        #expect(keeper.saved() == nil)
        let account = try await keeper.finish(.init(token: "abc", user: User(id: "1", displayName: "A", email: "a@example.com", emailVerified: true)), picture: URL(string: "https://example.com/a"))
        #expect(keeper.saved() == account && keeper.token() == "abc")
        #expect(try !String(contentsOf: place.appending(path: "account.json"), encoding: .utf8).contains("abc"))
        await keeper.signOut()
        #expect(keeper.saved() == nil && keeper.token() == nil)
    }

    @Test func signingOutOfflineStillSignsOutAndTellsTheServerLater() async throws {
        let vault = MemoryVault(["token": "abc"]), place = folder()
        await AccountKeeper(api: API(transport: { _ in throw APIError.offline }), vault: vault, folder: place).signOut()
        #expect(try vault.read("token") == nil && vault.read("token-to-revoke") == "abc")
        await AccountKeeper(api: api(204, Data(), seen: { #expect($0.value(forHTTPHeaderField: "Authorization") == "Bearer abc" && $0.httpMethod == "DELETE") }), vault: vault, folder: place).revokeLeftover()
        #expect(try vault.read("token-to-revoke") == nil)
    }

    @Test func aTokenThatCannotBeKeptIsRevoked() async {
        let keeper = AccountKeeper(api: api(204, Data(), seen: { #expect($0.httpMethod == "DELETE") }), vault: MemoryVault(failing: true), folder: folder())
        await #expect(throws: VaultError.self) { try await keeper.finish(.init(token: "abc", user: User(id: "1", displayName: "A", email: "a@example.com", emailVerified: true)), picture: nil) }
    }
}

@Suite struct GoogleTests {
    let ask = GoogleRequest(clientID: "123-abc.apps.googleusercontent.com", serverClientID: "9-web.apps.googleusercontent.com", state: "st", secret: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk")

    @Test func asksWithPKCE() {
        let q = Dictionary(uniqueKeysWithValues: URLComponents(url: ask.url(), resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        #expect(q["code_challenge"] == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM") // the example in RFC 7636
        #expect(q["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauth2redirect" && ask.scheme == "com.googleusercontent.apps.123-abc")
        #expect(q["audience"] == "9-web.apps.googleusercontent.com" && q["code_challenge_method"] == "S256")
    }

    @Test func readsTheWayBack() throws {
        func back(_ s: String) -> URL { URL(string: "com.googleusercontent.apps.123-abc:/oauth2redirect?\(s)")! }
        #expect(try ask.code(from: back("state=st&code=4%2F0A")) == "4/0A")
        #expect(throws: GoogleRequest.Failure.window("state")) { try ask.code(from: back("state=other&code=1")) }
        #expect(throws: GoogleRequest.Failure.cancelled) { try ask.code(from: back("state=st&error=access_denied")) }
        #expect(throws: GoogleRequest.Failure.window("no code")) { try ask.code(from: back("state=st")) }
    }

    @Test func tradesTheCode() async throws {
        let token = try await ask.idToken(for: "4/0A", transport: { r in
            let form = String(decoding: r.httpBody!, as: UTF8.self)
            #expect(form.contains("code=4%2F0A") && form.contains("code_verifier=dBjftJeZ4CVP") && form.contains("grant_type=authorization_code"))
            return (Data(#"{"id_token":"a.b.c"}"#.utf8), 200)
        })
        #expect(token == "a.b.c")
        await #expect(throws: GoogleRequest.Failure.trade(status: 400, word: "invalid_grant")) { try await ask.idToken(for: "x", transport: { _ in (Data(#"{"error":"invalid_grant"}"#.utf8), 400) }) }
        await #expect(throws: GoogleRequest.Failure.offline) { try await ask.idToken(for: "x", transport: { _ in throw APIError.offline }) }
    }

    @Test func findsThePicture() {
        func token(_ json: String) -> String { "h." + Data(json.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "").replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_") + ".s" }
        #expect(GoogleRequest.picture(in: token(#"{"picture":"https://lh3.googleusercontent.com/a/x=s96-c"}"#))?.absoluteString == "https://lh3.googleusercontent.com/a/x=s216-c")
        #expect(GoogleRequest.picture(in: token(#"{"picture":"https://evil.example/a"}"#)) == nil && GoogleRequest.picture(in: "junk") == nil)
    }
}

/// Against the practice site on this Mac only: SPECTRELO_LOCAL_EMAIL and SPECTRELO_LOCAL_PASSWORD (docs/DEV-ACCOUNTS.md).
@Test(.enabled(if: ProcessInfo.processInfo.environment["SPECTRELO_LOCAL_EMAIL"] != nil))
func practiceSiteSignInAndOut() async throws {
    let e = ProcessInfo.processInfo.environment
    let api = API(base: URL(string: "http://localhost:8010/api/v1")!)
    let keeper = AccountKeeper(api: api, vault: MemoryVault(), folder: folder())
    let account = try await keeper.finish(api.signIn(email: e["SPECTRELO_LOCAL_EMAIL"]!, password: e["SPECTRELO_LOCAL_PASSWORD"]!), picture: nil)
    let token = try #require(keeper.token())
    #expect(try await api.me(token: token) == account.user)
    await keeper.signOut()
    let error = await #expect(throws: APIError.self) { try await api.me(token: token) }
    #expect(error?.status == 401)
    let wrong = await #expect(throws: APIError.self) { try await api.signIn(email: "nobody@example.com", password: "wrong") }
    #expect(wrong?.problem?.code == "invalid_credentials")
    let google = await #expect(throws: APIError.self) { try await api.signIn(google: "not-a-token") }
    #expect(google?.problem?.code == "google_invalid")
}
