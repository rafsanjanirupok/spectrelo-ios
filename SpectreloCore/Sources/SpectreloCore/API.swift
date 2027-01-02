import Foundation

public enum APIError: Error, Equatable, Sendable {
    case offline
    case refused(status: Int, Problem?)
    /// The server answered with something this app cannot read.
    case unreadable(status: Int)

    public var problem: Problem? { if case .refused(_, let p) = self { p } else { nil } }
    public var status: Int? {
        switch self { case .offline: nil; case .refused(let s, _), .unreadable(let s): s }
    }
}

/// Sends one request and gives back its bytes. Tests put their own in its place.
public typealias Transport = @Sendable (URLRequest) async throws -> (Data, Int)

public struct API: Sendable {
    public static let live = URL(string: "https://spectrelo.com/api/v1")!

    public var base: URL
    public var language: String
    /// "iPhone" or "iPad": the server's sign-in record tells phones apart by it.
    public var device: String
    public var transport: Transport
    public var uploader: Uploader
    var isLast = false
    /// Fetches a large file straight to the disk.
    public var downloader: @Sendable (URLRequest) async throws -> URL

    public init(base: URL = API.live, language: String = "en", device: String = "iPhone", transport: @escaping Transport = API.network, uploader: Uploader? = nil) {
        self.base = base; self.language = language; self.device = device; self.transport = transport
        self.uploader = uploader ?? Self.networkUpload
        // Tests and made-up accounts answer with the bytes themselves.
        if uploader == nil, base == API.live { downloader = Self.networkDownload } else {
            downloader = { (r: URLRequest) async throws -> URL in
                let (d, s) = try await transport(r); guard s < 300 else { throw APIError.refused(status: s, nil) }
                let f = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); try d.write(to: f); return f
            }
        }
    }

    /// A file may be kept on another machine: the sign-in never goes along to it.
    private final class Redirects: NSObject, URLSessionTaskDelegate {
        static let shared = Redirects()
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { API.withoutSignIn(newRequest, from: task.originalRequest?.url) }
    }
    static func withoutSignIn(_ r: URLRequest, from first: URL?) -> URLRequest {
        guard r.url?.host() != first?.host() || r.url?.scheme != first?.scheme else { return r }
        var r = r; r.setValue(nil, forHTTPHeaderField: "Authorization"); return r
    }

    /// No cookies and no shared cache: the device token is the only sign-in, and answers are private.
    static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.urlCache = nil
        c.timeoutIntervalForRequest = 20
        return URLSession(configuration: c)
    }()

    static let networkDownload: @Sendable (URLRequest) async throws -> URL = { request in
        do {
            let (file, response) = try await session.download(for: request, delegate: Redirects.shared), s = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(s) else { try? FileManager.default.removeItem(at: file); throw APIError.refused(status: s, nil) }
            let kept = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString); try FileManager.default.moveItem(at: file, to: kept); return kept
        } catch let error as URLError where error.code != .cancelled { throw APIError.offline }
    }

    public static let network: Transport = { request in
        do {
            let (data, response) = try await session.data(for: request, delegate: Redirects.shared)
            ServerClock.shared.heard(response)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code != .cancelled {
            throw APIError.offline
        }
    }

    /// Who is asking, on every request: some books may be kept only in the apps, and the server tells an app by this.
    func speaks(_ r: inout URLRequest) { r.setValue("Spectrelo (\(device); native)", forHTTPHeaderField: "User-Agent"); r.setValue("ios", forHTTPHeaderField: "X-Client-Platform") }
    public func request(_ method: String, _ path: String, token: String? = nil, query: [String: String?] = [:], body: [String: any Sendable]? = nil) throws -> URLRequest {
        var url = URLComponents(url: base.appending(path: path), resolvingAgainstBaseURL: false)!
        let items = query.compactMap { k, v in v.map { URLQueryItem(name: k, value: $0) } }
        // The server reads a bare plus sign as a space.
        if !items.isEmpty { url.queryItems = items; url.percentEncodedQuery = url.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B") }
        var r = URLRequest(url: url.url!)
        r.httpMethod = method
        r.setValue("application/json", forHTTPHeaderField: "Accept")
        r.setValue(language, forHTTPHeaderField: "Accept-Language")
        speaks(&r)
        if let token { r.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body {
            r.setValue("application/json", forHTTPHeaderField: "Content-Type")
            r.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        return r
    }

    /// A slow line, to look at the waiting pages: set only by a launch argument.
    public static let pause = UserDefaults.standard.double(forKey: "slow")

    public func send(_ request: URLRequest) async throws -> Data {
        if Self.pause > 0, !isLast { try await Task.sleep(for: .seconds(Self.pause)) }
        let (data, status) = try await transport(request)
        guard (200..<300).contains(status) else {
            throw APIError.refused(status: status, try? JSONDecoder().decode(Problem.self, from: data))
        }
        return data
    }

    func read<T: Decodable>(_ type: T.Type, _ request: URLRequest) async throws -> T {
        let data = try await send(request)
        do { return try JSONDecoder().decode(type, from: data) } catch { throw APIError.unreadable(status: 200) }
    }

    // MARK: Account

    public struct SignedIn: Equatable, Sendable { public let token: String; public let user: User }

    /// The app was new to this Google account: the student confirms their age and name, and the same proof is sent again.
    public struct NewAccount: Equatable, Sendable, Identifiable {
        public let credential: String, email: String, suggestedName: String
        public var id: String { email }
    }
    public enum GoogleAnswer: Equatable, Sendable { case signedIn(SignedIn), newAccount(NewAccount) }

    public func signIn(google credential: String, newName: String? = nil, timeZone: String = TimeZone.current.identifier) async throws -> GoogleAnswer {
        var body: [String: any Sendable] = ["credential": credential, "device_name": "Spectrelo app on \(device)", "timezone": timeZone, "locale": language]
        if let newName { body["age_confirmed"] = true; body["display_name"] = newName }
        do {
            let a = try await read(TokenAnswer.self, request("POST", "auth/token/google", body: body))
            return .signedIn(SignedIn(token: a.token, user: a.user))
        } catch APIError.refused(409, let p?) where p.code == "signup_required" {
            return .newAccount(NewAccount(credential: credential, email: p.email ?? "", suggestedName: p.name ?? ""))
        }
    }

    public func signIn(email: String, password: String) async throws -> SignedIn {
        let a = try await read(TokenAnswer.self, request("POST", "auth/token", body: ["email": email, "password": password, "device_name": "Spectrelo app on \(device)"]))
        return SignedIn(token: a.token, user: a.user)
    }

    public func me(token: String) async throws -> User {
        try await read(Wrapped<User>.self, request("GET", "auth/me", token: token)).data
    }

    public func verify(code: String, token: String) async throws -> User {
        try await read(Wrapped<User>.self, request("POST", "auth/verify", token: token, body: ["code": code])).data
    }

    public func resendCode(token: String) async throws {
        _ = try await send(request("POST", "auth/verify/resend", token: token))
    }

    /// Makes the token worthless. 401 means it already was.
    public func revoke(token: String) async throws {
        do { _ = try await send(request("DELETE", "auth/token", token: token)) } catch APIError.refused(401, _) {}
    }
}
