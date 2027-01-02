import SpectreloCore
import Foundation

/// In the simulator only: the real app, signed in to a made-up server whose connection a test can break. Everything between the
/// server and the screen is what a student's phone runs. `-rehearsal new` begins afresh, `-rehearsal on` opens the app again,
/// `-net off` is no internet, `-net break` loses it once, half way through a file.
nonisolated enum Rehearsal {
    #if targetEnvironment(simulator)
    private static let mode = UserDefaults.standard.string(forKey: "rehearsal"), net = UserDefaults.standard.string(forKey: "net")
    static let service = mode == nil ? "com.spectrelo.student" : "rehearsal"
    static let folder = mode == nil ? URL.applicationSupportDirectory : URL.applicationSupportDirectory.appending(path: "rehearsal")
    static var server: Transport? { if mode == nil { return nil }; return { r in try await Server.shared.answer(r) } }

    static func begin(_ keeper: AccountKeeper) {
        guard mode == "new" else { return }
        try? FileManager.default.removeItem(at: folder)
        let vault = Keychain(service: service); try? vault.write(nil, "kept-books-key"); try? vault.write("made-up", "token")
        keeper.keep(SavedAccount(user: User(id: "00000000-0000-4000-8000-0000008b0d8b", displayName: "Nadia Karim", email: "nadia@example.com", emailVerified: true)))
    }

    private actor Server {
        static let shared = Server()
        /// From the shop, large, no last day; and from a batch, small, with one.
        private let books: [(id: String, title: String, pages: Int, size: Int, more: String)] = [
            ("big", "A large made-up book", 300, 60_000_000, #""access_until":null"#),
            ("small", "A small book of a batch", 12, 0, #""access_until":"2030-01-01T00:00:00Z","comes_with":{"id":"b","title":"A made-up batch"}"#),
        ]
        private var refusals = Rehearsal.net == "break" ? 3 : 0, files: [String: Data] = [:]

        /// Written once: opened again, the same book must be the same file.
        private func file(_ id: String) throws -> Data {
            if let d = files[id] { return d }
            guard let b = books.first(where: { $0.id == id }) else { throw APIError.offline }
            let at = Rehearsal.folder.appending(path: "server-\(id)")
            if !FileManager.default.fileExists(atPath: at.path) {
                var d = MadeUpBook.pdf(title: b.title, pages: b.pages)
                // Made heavy with words no reader shows; the place of its index is said again at the end.
                if d.count < b.size, let r = d.range(of: Data("startxref".utf8), options: .backwards) {
                    let end = d.subdata(in: r.lowerBound..<d.count); d += Data("\n%".utf8) + Data(repeating: 65, count: b.size - d.count) + Data("\n".utf8) + end
                }
                try FileManager.default.createDirectory(at: Rehearsal.folder, withIntermediateDirectories: true); try d.write(to: at)
            }
            let d = try Data(contentsOf: at, options: .mappedIfSafe); files[id] = d; return d
        }
        private func row(_ id: String) throws -> String {
            let b = books.first { $0.id == id }!, bytes = try file(id).count
            return #""id":"\#(b.id)","title":"\#(b.title)","subject":"Physics","author":"Nobody","access":"full","locked":false,"format":"pdf","bytes":\#(bytes),"version":"1","total_pages":\#(b.pages),"may_keep":true,"can_download":true,"watermark":true,\#(b.more)"#
        }
        func answer(_ r: URLRequest) async throws -> (Data, Int) {
            guard Rehearsal.net != "off" else { throw APIError.offline }
            let path = r.url?.path().split(separator: "/").drop { $0 != "v1" }.dropFirst().map(String.init) ?? []
            func say(_ s: String) -> (Data, Int) { (Data(#"{"data":\#(s)}"#.utf8), 200) }
            switch (r.httpMethod ?? "GET", path.first, path.count) {
            case ("GET", "auth", 2): return say(#"{"id":"00000000-0000-4000-8000-0000008b0d8b","display_name":"Nadia Karim","email":"nadia@example.com","email_verified":true,"onboarding_completed":true}"#)
            case ("GET", "ebooks", 1):
                let rows = try books.map { b in "{" + (try row(b.id)) + "}" }.joined(separator: ",")
                return say(#"{"folders":[],"ebooks":[\#(rows)]}"#)
            case ("GET", "ebooks", 2) where books.contains(where: { $0.id == path[1] }): let one = try row(path[1]); return say("{" + one + #","chapters":[],"bookmarks":[],"text":"none"}"#)
            case ("PUT", "ebooks", 3): return say("{}")
            case ("GET", "ebooks", 3) where path[2] == "file":
                let d = try file(path[1]), ends = (r.value(forHTTPHeaderField: "Range") ?? "").dropFirst(6).split(separator: "-").compactMap { Int($0) }
                guard ends.count == 2, ends[1] < d.count else { return (Data(), 416) }
                if refusals > 0, ends[0] > d.count / 2, d.count > 20_000_000 { refusals -= 1; throw APIError.offline }
                try await Task.sleep(for: .milliseconds(120)) // a line one can watch
                return (d.subdata(in: ends[0]..<ends[1] + 1), 206)
            default: return (Data(#"{"code":"not_found"}"#.utf8), 404)
            }
        }
    }
    #else
    static let service = "com.spectrelo.student", folder = URL.applicationSupportDirectory, server: Transport? = nil
    static func begin(_ keeper: AccountKeeper) {}
    #endif
}
