import Foundation

/// Sends one request whose body lies in a file, and says how much of it has gone. Tests put their own in its place.
public typealias Uploader = @Sendable (URLRequest, URL, @escaping @Sendable (Double) -> Void) async throws -> (Data, Int)

/// A form with files, written to the phone piece by piece: a book of 300 MB is never in memory whole.
public struct UploadForm: Sendable {
    public struct File: Sendable {
        public enum Source: Sendable { case file(URL), data(Data) }
        public let field: String, name: String, type: String, source: Source
        public init(field: String, name: String, type: String, source: Source) { self.field = field; self.name = name; self.type = type; self.source = source }
    }
    public var fields: [(String, String)], files: [File]
    let boundary = "spectrelo-" + UUID().uuidString
    public init(fields: [(String, String)] = [], files: [File]) { self.fields = fields; self.files = files }

    /// A name may hold a quotation mark or a line end: they would end the line it stands in.
    static func quoted(_ s: String) -> String { s.replacingOccurrences(of: "\"", with: "%22").replacingOccurrences(of: "\r", with: "%0D").replacingOccurrences(of: "\n", with: "%0A") }
    func write(to url: URL) throws {
        try Data().write(to: url); let out = try FileHandle(forWritingTo: url); defer { try? out.close() }
        func say(_ s: String) throws { try out.write(contentsOf: Data(s.utf8)) }
        for (k, v) in fields { try say("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(Self.quoted(k))\"\r\n\r\n\(v)\r\n") }
        for f in files {
            try say("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(Self.quoted(f.field))\"; filename=\"\(Self.quoted(f.name))\"\r\nContent-Type: \(f.type)\r\n\r\n")
            switch f.source {
            case .data(let d): try out.write(contentsOf: d)
            case .file(let u): let from = try FileHandle(forReadingFrom: u); defer { try? from.close() }; while let d = try from.read(upToCount: 1 << 20), !d.isEmpty { try Task.checkCancellation(); try out.write(contentsOf: d) }
            }
            try say("\r\n")
        }
        try say("--\(boundary)--\r\n")
    }
}

extension API {
    private final class Teller: NSObject, URLSessionTaskDelegate {
        let tell: @Sendable (Double) -> Void
        init(_ tell: @escaping @Sendable (Double) -> Void) { self.tell = tell }
        func urlSession(_ s: URLSession, task: URLSessionTask, didSendBodyData n: Int64, totalBytesSent: Int64, totalBytesExpectedToSend all: Int64) { if all > 0 { tell(Double(totalBytesSent) / Double(all)) } }
        /// An upload is never sent on to another address.
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { nil }
    }
    public static let networkUpload: Uploader = { request, file, tell in
        do {
            let (data, response) = try await session.upload(for: request, fromFile: file, delegate: Teller(tell))
            ServerClock.shared.heard(response)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch let error as URLError where error.code != .cancelled { throw APIError.offline }
    }

    /// The server reads a new file before it answers, so this waits longer than other requests.
    public func upload(_ form: UploadForm, to path: String, token: String, progress: @escaping @Sendable (Double) -> Void) async throws -> Data {
        var r = try request("POST", path, token: token); r.timeoutInterval = 300
        r.setValue("multipart/form-data; boundary=\(form.boundary)", forHTTPHeaderField: "Content-Type")
        let body = URL.temporaryDirectory.appending(path: form.boundary); defer { try? FileManager.default.removeItem(at: body) }
        try await Self.write(form, body)
        let (data, status) = try await uploader(r, body, progress)
        guard (200..<300).contains(status) else { throw APIError.refused(status: status, try? JSONDecoder().decode(Problem.self, from: data)) }
        return data
    }
    @concurrent private static func write(_ form: UploadForm, _ url: URL) async throws { try form.write(to: url) }
}
