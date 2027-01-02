import Foundation

/// The rule for a book kept on the phone (docs/specs/ebooks.md, "Without internet"). `KeptFiles` holds the files.
public struct KeptBook: Codable, Equatable, Sendable {
    public static let days = 30
    public enum State: Equatable, Sendable {
        case opens
        /// Too long since the account was asked, or the phone's clock went back: go online once.
        case asksForInternet
        /// The time bought is over. Going online helps only if it was bought again.
        case ended
    }

    public let id: String
    public private(set) var version: String, until: Date?, checked: Date
    /// As the server said last. An older app wrote nothing here.
    public internal(set) var watermark: Bool?

    /// nil: this book may not be kept. `now` is the server's time.
    public init?(_ e: Ebook, checked now: Date) {
        guard e.mayKeep else { return nil }
        id = e.id; version = e.version; until = e.accessUntil; checked = now; watermark = e.watermark
    }

    /// A file of the student's own: it has no last day, and a newer version is another file.
    public init(own f: OwnFile, checked now: Date) { id = Self.id(of: f); version = Self.version(of: f); until = nil; checked = now }
    public static func id(of f: OwnFile) -> String { "own-" + f.id }
    static func version(of f: OwnFile) -> String { f.versionID ?? String(f.version) }

    /// `latest`: the latest time this phone has ever seen, the server's or its own. Time never runs backwards.
    public func state(at now: Date, latest: Date) -> State {
        if let until, max(now, latest) >= until { return .ended }
        if now < latest.addingTimeInterval(-600) || // ten minutes: no phone's clock is the server's to the second
            now >= checked.addingTimeInterval(Double(Self.days) * 86_400) { return .asksForInternet }
        return .opens
    }

    /// After the account was asked: with the new end and 30 days again, or nil when the saved copy must go. A new version
    /// is a new file: then the old copy goes too.
    public func after(_ shelf: Shelf, at now: Date) -> KeptBook? {
        guard let e = shelf.ebooks.first(where: { $0.id == id }), e.version == version else { return nil }
        return KeptBook(e, checked: now)
    }
}
