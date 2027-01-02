import Foundation

/// The parts of the home screen that can be ordered, in the usual order. The same nine, with the same names, as the
/// website's `features/today/layout.ts` and the server's `HomeLayout.php`.
public enum HomeSection: String, Codable, CaseIterable, Sendable { case motivation, glance, today, next, announcements, classes, reading, courses, start }

/// What stands on the home screen and in which order, one for the app and the website. The student's own order wins, then
/// the one an admin set for everyone, then the usual one. Every rule here is the website's.
public struct HomeLayout: Codable, Equatable, Sendable {
    public var order: [HomeSection], hidden: [HomeSection]
    public init(order: [HomeSection] = HomeSection.allCases, hidden: [HomeSection] = []) { self.order = order; self.hidden = hidden }

    /// Unknown and repeated names are left out; what is no list at all counts as empty.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func known(_ k: CodingKeys) -> [HomeSection] {
            var seen: Set<HomeSection> = []
            return ((try? c.decode([Name].self, forKey: k)) ?? []).compactMap(\.section).filter { seen.insert($0).inserted }
        }
        order = known(.order); hidden = known(.hidden)
    }
    enum CodingKeys: String, CodingKey { case order, hidden }
    private struct Name: Decodable {
        let section: HomeSection?
        init(from decoder: Decoder) throws { section = (try? decoder.singleValueContainer().decode(String.self)).flatMap(HomeSection.init) }
    }

    /// With every section in it, or nil when it cannot be used. `base` gives a missing section its place.
    private func complete(_ base: HomeLayout) -> HomeLayout? {
        guard !order.isEmpty else { return nil }
        var full = self
        for (i, key) in base.order.enumerated() where !full.order.contains(key) {
            // After the nearest section that stands before it in the default; first when none does.
            let before = base.order[..<i].last(where: full.order.contains).flatMap(full.order.firstIndex)
            full.order.insert(key, at: before.map { $0 + 1 } ?? 0)
            if base.hidden.contains(key), !full.hidden.contains(key) { full.hidden.append(key) }
        }
        return full
    }

    public static func usual(admin: HomeLayout?) -> HomeLayout { admin?.complete(HomeLayout()) ?? HomeLayout() }
    /// The order to show. Unreadable data is the default, never an empty page.
    public static func resolve(own: HomeLayout?, admin: HomeLayout?) -> HomeLayout { let base = usual(admin: admin); return own?.complete(base) ?? base }

    /// A new student's page: Get started stands right after At a glance.
    public var forNewStudent: HomeLayout { moving(.start, to: order.filter { $0 != .start }.firstIndex(of: .glance).map { $0 + 1 } ?? 0) }

    /// `place`: where it stands afterwards.
    public func moving(_ key: HomeSection, to place: Int) -> HomeLayout {
        var new = self; new.order.removeAll { $0 == key }
        new.order.insert(key, at: max(0, min(place, new.order.count))); return new
    }
    public func showing(_ key: HomeSection, _ on: Bool) -> HomeLayout {
        var new = self; new.hidden.removeAll { $0 == key }
        if !on { new.hidden.append(key) }
        return new
    }
    public func isSame(as other: HomeLayout) -> Bool { order == other.order && Set(hidden) == Set(other.hidden) }
    public var shown: [HomeSection] { order.filter { !hidden.contains($0) } }
}

extension User {
    public var homeUsual: HomeLayout { .usual(admin: homeDefault) }
    public var homeShown: HomeLayout { .resolve(own: home, admin: homeDefault) }
}
