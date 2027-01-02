import Foundation
import Testing
@testable import SpectreloCore

struct OwnFilesTests {
    private func file(_ json: String) throws -> OwnFile { try JSONDecoder().decode(OwnFile.self, from: Data(json.utf8)) }

    @Test func aReadyPdfOpensAtItsPlace() throws {
        let f = try file(#"{"id":"a","title":"Notes","kind":"pdf","current_version":2,"current":{"id":"v2","version":2,"mime":"application/pdf","bytes":900,"page_count":12,"status":"ready","failure_code":null,"has_text_layer":false,"metadata":{"text_pages":4}},"position":{"source_version_id":"v2","page":5,"progress":0.4,"updated_at":"2026-12-28T10:00:00.000000Z"}}"#)
        #expect(f.opens && f.page == 5 && f.pages == 12 && f.hasText && f.readAt != nil && f.version == 2)
    }
    /// The page in an older file says nothing about the new one.
    @Test func aPlaceInAnOlderFileIsLeft() throws {
        let f = try file(#"{"id":"a","title":"N","kind":"pdf","current_version":2,"current":{"id":"v2","bytes":900,"status":"ready","metadata":[]},"position":{"source_version_id":"v1","page":5,"progress":0.4}}"#)
        #expect(f.page == nil && f.progress == 0 && f.opens)
    }
    @Test func whatCannotBeOpenedSaysWhy() throws {
        func state(_ status: String, _ why: String) throws -> OwnFile.State { try file(#"{"id":"a","title":"N","kind":"pdf","current":{"id":"v","bytes":9,"status":"\#(status)","failure_code":\#(why)}}"#).state }
        #expect(try state("processing", "null") == .working); #expect(try state("ready", #""password_protected""#) == .locked)
        #expect(try state("failed", #""drm_protected""#) == .protected); #expect(try state("failed", #""corrupt""#) == .broken); #expect(try state("failed", "null") == .failed)
    }
    @Test func onlyAWebAddressIsALink() throws {
        #expect(try file(#"{"id":"a","title":"N","kind":"link","origin_url":"https://example.org/b"}"#).link?.host() == "example.org")
        #expect(try file(#"{"id":"a","title":"N","kind":"link","origin_url":"javascript:alert(1)"}"#).link == nil)
    }
    @Test func oneStrangeThingDoesNotEmptyTheList() async throws {
        let api = API(transport: { _ in (Data(#"{"data":[{"id":7},{"id":"a","title":"N","kind":"pdf"}]}"#.utf8), 200) })
        #expect(try await api.ownFiles(token: "t").map(\.id) == ["a"])
    }

    @Test func theFormHoldsTheFileAndNamesCannotBreakIt() throws {
        let from = URL.temporaryDirectory.appending(path: UUID().uuidString), to = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: from); try? FileManager.default.removeItem(at: to) }
        let bytes = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0) }); try bytes.write(to: from)
        let form = UploadForm(fields: [("title", "আলো")], files: [.init(field: "file", name: "a\"\r\nX: y.pdf", type: "application/pdf", source: .file(from))])
        try form.write(to: to); let all = try Data(contentsOf: to)
        #expect(all.range(of: bytes) != nil && all.range(of: Data("\r\n\r\nআলো\r\n".utf8)) != nil)
        #expect(all.range(of: Data("filename=\"a%22%0D%0AX: y.pdf\"".utf8)) != nil && all.suffix(form.boundary.count + 6) == Data("--\(form.boundary)--\r\n".utf8))
    }
    @Test func anUploadCarriesTheSignInAndLeavesNothingBehind() async throws {
        let seen = Seen()
        let api = API(transport: { _ in throw APIError.offline }, uploader: { r, body, tell in
            tell(1); await seen.set(r, body, (try? Data(contentsOf: body)) ?? Data()); return (Data(#"{"data":{"id":"n","title":"N","kind":"pdf"}}"#.utf8), 201)
        })
        #expect(try await api.add(.init(field: "file", name: "file.pdf", type: "application/pdf", source: .data(Data("%PDF".utf8))), title: "N", place: .init(course: "k9"), token: "t") { _ in }.id == "n")
        let (r, body, sent) = try #require(await seen.it)
        #expect(r.httpMethod == "POST" && r.value(forHTTPHeaderField: "Authorization") == "Bearer t" && r.value(forHTTPHeaderField: "Content-Type")?.hasPrefix("multipart/form-data; boundary=") == true)
        #expect(sent.range(of: Data("k9".utf8)) != nil && sent.range(of: Data("course_id".utf8)) != nil)
        #expect(sent.range(of: Data("%PDF".utf8)) != nil && !FileManager.default.fileExists(atPath: body.path()))
    }
    @Test func aFullAccountSaysSo() async throws {
        let api = API(transport: { _ in throw APIError.offline }, uploader: { _, _, _ in (Data(#"{"code":"quota_full","title":"Your storage is full"}"#.utf8), 413) })
        await #expect { try await api.add(.init(field: "file", name: "f", type: "application/pdf", source: .data(Data())), title: nil, token: "t") { _ in } } throws: { ($0 as? APIError)?.problem?.code == "quota_full" }
    }

    @Test func theMadeUpServerKeepsWhatIsDone() async throws {
        let api = MadeUpFiles().api()
        let all = try await api.ownFiles(token: "t"), one = try #require(all.first); #expect(all.count == 6 && one.opens && all.count(where: \.opens) == 6) // one asks for its password
        let pages = BookPages(try api.pieces(of: one, token: "t")); #expect(try await pages.open() == one.pages)
        try await api.keepPlace(file: one, page: 9, of: 18, token: "t"); let m = try await api.mark(4, in: one, token: "t")
        #expect(try await Set(api.marks(in: one, token: "t").compactMap(\.page)) == [3, 4]); try await api.unmark(m.id, token: "t")
        #expect(try await api.marks(in: one, token: "t").count == 1); #expect(try await api.ownFiles(token: "t").first?.page == 9)
        try await api.trash(file: one.id, token: "t"); #expect(try await api.ownFiles(token: "t").count == 5)
        try await api.restore(file: one.id, token: "t"); #expect(try await api.ownFiles(token: "t").count == 6)
        let new = try await api.add(.init(field: "file", name: "f.pdf", type: "application/pdf", source: .data(Data("%PDF".utf8))), title: "Mine", token: "t") { _ in }
        #expect(new.title == "Mine" && new.opens)
        let newer = try await api.renew(one, with: .init(field: "file", name: "f.pdf", type: "application/pdf", source: .data(Data("%PDF".utf8))), token: "t") { _ in }; #expect(newer.id == one.id && newer.pages == 6)
    }
    @Test func aLockedFileAsksForItsPassword() async throws {
        let data = MadeUpBook.pdf(title: "Locked", pages: 2, password: "1234")
        await #expect(throws: BookPages.Trouble.locked) { try await BookPages(Pieces(data: data)).open() }
        await #expect(throws: BookPages.Trouble.locked) { try await BookPages(Pieces(data: data)).open(password: "4321") }
        #expect(try await BookPages(Pieces(data: data)).open(password: "1234") == 2)
        #expect(PageWords(data) == nil && PageWords(data, password: "1234") != nil)
    }
}
private actor Seen { var it: (URLRequest, URL, Data)?; func set(_ r: URLRequest, _ u: URL, _ d: Data) { it = (r, u, d) } }
