import Foundation

extension Notice {
    /// The newest notices, and with them what is still unread from before; the newest first. What this phone already knows
    /// of a notice, that it was read, wins.
    public static func together(_ recent: [Notice], unread: [Notice]) -> [Notice] {
        let known = Set(recent.map(\.id))
        return (recent + unread.filter { !known.contains($0.id) }).sorted { ($0.at ?? .distantPast) > ($1.at ?? .distantPast) }
    }
}
extension API {
    /// Unread notices of all classes and courses, also those that are older than the newest twenty.
    public func unreadNotices(token: String) async throws -> [Notice] { try await read(Wrapped<ReadableList<Notice>>.self, request("GET", "notices/inbox", token: token)).data.all }
}
