import Foundation

/// The words of own files put together in one file, for a tool the student chooses. Spectrelo sends it nowhere.
public struct SourcePacket: Decodable, Equatable, Sendable {
    public struct Choice: Equatable, Sendable {
        public let file: String
        public var from = "", to = ""
        public init(_ file: String) { self.file = file }
        var body: [String: any Sendable] { ["source_id": file, "page_from": orNull(PlanNumber.read(from).map { max(1, Int($0)) }), "page_to": orNull(PlanNumber.read(to).map { max(1, Int($0)) })] }
    }
    public struct Page: Decodable, Identifiable, Equatable, Sendable {
        public let page: Int, title: String?, text: String, count: Int
        public var id: Int { page }
        public init(from d: any Decoder) throws { let c = try d.plan(); page = try c.must("page"); title = c.get("title"); text = c.get("text") ?? ""; count = c.get("chars") ?? text.count }
    }
    private struct Source: Decodable { let id: String, title: String, author: String?, licence: String?, address: String?, version: Int; init(from d: any Decoder) throws { let c = try d.plan(); id = try c.must("id"); title = c.get("title") ?? ""; author = c.get("author"); licence = c.get("licence"); address = c.get("licence_url"); version = c.get("version") ?? 1 } }
    public struct Item: Decodable, Identifiable, Equatable, Sendable {
        public let id: String, title: String, author: String?, licence: String?, address: String?, version: Int, isPersonal: Bool, from: Int, to: Int, pages: [Page], count: Int
        public init(from d: any Decoder) throws {
            let c = try d.plan(), s: Source = try c.must("source")
            id = s.id; title = s.title; author = s.author; licence = s.licence; address = s.address; version = s.version
            isPersonal = c.get("personal_use_only") ?? true; from = c.get("page_from") ?? 1; to = c.get("page_to") ?? 1; pages = c.list("pages"); count = c.get("chars") ?? 0
        }
        var range: String { from == to ? "\(from)" : "\(from)–\(to)" }
    }
    public let items: [Item], count: Int, isLarge: Bool, isCut: Bool, most: Int
    public init(from d: any Decoder) throws { let c = try d.plan(); items = c.list("items"); count = c.get("total_chars") ?? 0; isLarge = c.get("over_warning") ?? false; isCut = c.get("truncated") ?? false; most = c.get("max_chars") ?? 2_000_000 }

    /// The words around the text, in the student's language.
    public struct Labels: Sendable {
        public let title: String, made: String, exported: String, author: String, licence: String, version: String, pages: String, page: String, personal: String, noLicence: String, empty: String
        public init(title: String, made: String, exported: String, author: String, licence: String, version: String, pages: String, page: String, personal: String, noLicence: String, empty: String) {
            self.title = title; self.made = made; self.exported = exported; self.author = author; self.licence = licence; self.version = version; self.pages = pages; self.page = page; self.personal = personal; self.noLicence = noLicence; self.empty = empty
        }
    }
    public func written(markdown md: Bool, _ l: Labels, on day: String) -> String {
        let rule = String(repeating: "=", count: 60), dot = md ? "- " : ""
        var out = md ? ["# \(l.title)", "", "\(l.exported): \(day)", "", "_\(l.made)_", ""] : [l.title.uppercased(), "\(l.exported): \(day)", l.made, ""]
        for i in items {
            out += md ? ["## \(i.title)", ""] : [rule, i.title]
            if let a = i.author { out.append("\(dot)\(l.author): \(a)") }
            out.append("\(dot)\(l.licence): \(i.licence ?? l.noLicence)" + (i.address.map { " (\($0))" } ?? ""))
            if i.isPersonal { out.append(md ? "- **\(l.personal)**" : l.personal) }
            out += ["\(dot)\(l.version): \(i.version)", "\(dot)\(l.pages): \(i.range)"] + (md ? [""] : [rule, ""])
            for p in i.pages {
                let head = p.title ?? "\(l.page) \(p.page)", text = p.text.isEmpty ? l.empty : p.text
                out += md ? ["### \(head)", "", text, ""] : ["--- \(head) ---", text, ""]
            }
        }
        return out.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }
    /// "source-packet-first-title-2026-12-31.md", whatever letters the title has.
    public func name(_ ending: String, on day: String) -> String {
        let plain = (items.first?.title ?? "").folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en")).split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.joined(separator: "-").lowercased().prefix(40)
        return "source-packet" + (plain.isEmpty ? "" : "-" + plain) + "-\(day).\(ending)"
    }
}

extension API {
    public static let mostPacketFiles = 20
    public func packet(_ c: [SourcePacket.Choice], token: String) async throws -> SourcePacket {
        try await read(Wrapped<SourcePacket>.self, slow(request("POST", "tools/packet/preview", token: token, body: ["items": c.map(\.body)]))).data
    }
    /// An answer of another tool becomes a note that says so.
    public func keep(answer: String, of tool: String, title: String, file: String?, token: String) async throws {
        try await plan("POST", "tools/packet/import", ["tool": tool, "body": answer, "title": orNull(title.isEmpty ? nil : title), "source_id": orNull(file)], token: token)
    }
}
