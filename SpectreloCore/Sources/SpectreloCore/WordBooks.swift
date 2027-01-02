import Foundation

/// A book anyone may share, with its licence. Taken into one's own files, its place and marks are the student's own.
public struct FreeBook: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, title: String, author: String?, about: String?, isEpub: Bool, licence: String, licenceLink: URL?, source: URL?, pages: Int?, bytes: Int
    /// The student's own copy of it, by its file's name.
    public var mine: String?
    private struct Now: Decodable { let page_count: Int?, bytes: Int? }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        id = try c.must("id"); title = try c.must("title"); author = c.get("author"); about = c.get("description"); isEpub = c.get("kind") == "epub"; licence = c.get("licence") ?? ""
        func web(_ k: String) -> URL? { (c.get(.init(stringLiteral: k)) as String?).flatMap { URL(string: $0) }.flatMap { $0.scheme == "https" ? $0 : nil } }
        licenceLink = web("licence_url"); source = web("source_url"); mine = c.get("library_source_id")
        let now: Now? = c.get("current"); pages = now?.page_count; bytes = now?.bytes ?? 0
    }
}

/// A numbered part of an EPUB, as the server counts them, and the file in the book it stands in.
public struct BookSection: Decodable, Equatable, Sendable {
    public let page: Int, title: String?, anchor: String?
    public init(page: Int, title: String?, anchor: String?) { self.page = page; self.title = title; self.anchor = anchor }
}

/// A recording whose words the assistant may look through, once the student says so.
public struct AskRecording: Decodable, Identifiable, Equatable, Sendable {
    public let id: String, title: String, lines: Int, isAway: Bool
    public var isIncluded: Bool
    public init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); title = c.get("title") ?? ""; lines = c.get("lines") ?? 0; isAway = c.get("archived") ?? false; isIncluded = c.get("included") ?? false }
}

extension API {
    public func freeBooks(token: String) async throws -> [FreeBook] { try await read(Wrapped<[Lenient<FreeBook>]>.self, request("GET", "catalog", token: token)).data.compactMap(\.value) }
    /// Asked twice, the same file comes back.
    public func take(free id: String, token: String) async throws -> OwnFile { try await read(Wrapped<OwnFile>.self, request("POST", "catalog/\(id)/add", token: token)).data }

    public func sections(of file: String, token: String) async throws -> [BookSection] { try await many(request("GET", "sources/\(file)/sections", token: token)) }
    public func keepPlace(file: OwnFile, cfi: String, part: Double, token: String) async throws {
        guard let v = file.versionID else { return }
        _ = try await send(request("PUT", "sources/\(file.id)/position", token: token, body: ["source_version_id": v, "cfi": cfi, "progress": min(1, max(0, part))]))
    }
    public func mark(cfi: String, in file: OwnFile, token: String) async throws -> FileMark {
        try await read(Wrapped<FileMark>.self, request("POST", "sources/\(file.id)/annotations", token: token, body: ["source_version_id": file.versionID ?? "", "kind": "bookmark", "cfi": cfi])).data
    }

    public func askRecordings(token: String) async throws -> [AskRecording] { try await many(request("GET", "ai/assistant/recordings", token: token)) }
    public func include(recording id: String, _ on: Bool, token: String) async throws -> AskRecording { try await read(Wrapped<AskRecording>.self, request("PUT", "ai/assistant/recordings/\(id)", token: token, body: ["included": on])).data }
}
