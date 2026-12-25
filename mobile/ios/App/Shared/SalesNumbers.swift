import Foundation
import UserNotifications
import WidgetKit

/// What the server answers (AdminNumbersController). Amounts are in the smallest unit, as everywhere on the server.
struct SalesNumbers: Codable {
    struct Sum: Codable { let amount: Int; let orders: Int }
    struct Day: Codable { let day: String; let total: Int; let orders: Int }
    struct Latest: Codable, Identifiable { let id: String; let number: String; let status: String; let amount: Int; let currency: String; let item: String; let more: Int; let at: Date? }
    let at: Date
    let today: Sum, week: Sum, month: Sum
    let days: [Day]
    let waiting: Int, attention: Int
    let latest: [Latest]

    static let file = "sales.json"

    static func decode(_ data: Data) -> SalesNumbers? {
        struct Answer: Decodable { let data: SalesNumbers }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(Answer.self, from: data).data
    }

    static func money(_ minor: Int, _ currency: String = "BDT", short: Bool = false) -> String {
        let value = Double(minor) / 100, sign = currency == "BDT" ? "৳" : currency + " ", plain = Locale(identifier: "en_US")
        if short, value >= 100_000 { return sign + value.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)).locale(plain)) }
        return sign + value.formatted(.number.precision(.fractionLength(minor % 100 == 0 ? 0 : 2)).locale(plain))
    }
}

/// The widgets' own key: it opens the sales numbers and nothing else, and the server ends it after 90 days or with a new
/// password (WidgetKey.php). The admin's sign-in itself never leaves the web view.
enum SalesKey {
    private struct Kept: Codable { let key: String; let since: Date }
    private static let file = "key.json"

    static var current: String? { (AppGroup.read(file) as Kept?)?.key }

    /// Asked again well before it ends.
    static var needed: Bool { (AppGroup.read(file) as Kept?).map { $0.since.timeIntervalSinceNow < -30 * 86_400 } ?? true }

    static func keep(_ key: String) {
        AppGroup.write(try? JSONEncoder().encode(Kept(key: key, since: .now)), file)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func forget() {
        guard current != nil else { return }
        drop()
        WidgetCenter.shared.reloadAllTimelines()
    }

    /// Without telling the widgets: for the widget itself, when the server no longer takes the key.
    static func drop() {
        AppGroup.write(nil, file)
        AppGroup.write(nil, SalesNumbers.file)
        AppGroup.write(nil, OrderNotices.file)
    }
}

extension SalesNumbers {
    static var kept: SalesNumbers? { AppGroup.data(file).flatMap(decode) }

    /// Without internet the last numbers stay, with their time. Every fresh answer is also where the order alerts come from.
    static func fetch(_ key: String?) async -> SalesNumbers? {
        guard let key else { return nil }
        var request = URLRequest(url: URL(string: "https://spectrelo.com/api/v1/admin-numbers")!, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("Bearer " + key, forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await URLSession(configuration: .ephemeral).data(for: request) else { return kept }
        let status = (response as? HTTPURLResponse)?.statusCode
        if status == 401 { AppGroup.write(nil, file); return nil }
        guard status == 200, let fresh = decode(data) else { return kept }
        AppGroup.write(data, file)
        await OrderNotices.tell(fresh.latest)
        return fresh
    }
}

/// Order alerts the phone makes itself: a free Apple account cannot be sent any, so each time the app or a widget reads the
/// numbers, what is new since the last time is shown. iOS decides when that is, so they come late. Never the buyer's name.
enum OrderNotices {
    static let file = "told.json"
    private static let lock = NSLock()

    /// Orders not told yet, marked as told at once: the two widgets may read the numbers in the same moment. The first time
    /// there is nothing to compare with, and nothing is told.
    static func new(_ orders: [SalesNumbers.Latest], now: Date = .now) -> [SalesNumbers.Latest] {
        lock.lock()
        defer { lock.unlock() }
        let told = AppGroup.read(file) as [String]?
        let fresh = orders.filter { !(told ?? []).contains(mark($0)) }
        if told == nil || !fresh.isEmpty { AppGroup.write(try? JSONEncoder().encode(Array(((told ?? []) + fresh.map(mark)).suffix(60))), file) }
        return told == nil ? [] : fresh.filter { ["pending", "paid", "failed"].contains($0.status) && ($0.at ?? now) > now - 86_400 }
    }

    static func tell(_ orders: [SalesNumbers.Latest]) async {
        let fresh = new(orders)
        guard !fresh.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        // Where the app and its widgets share nothing, each keeps its own list: what is on the screen already is not told twice.
        let shown = Set(await center.deliveredNotifications().map(\.request.identifier))
        for order in fresh.reversed() where !shown.contains(mark(order)) {
            let content = UNMutableNotificationContent()
            let title = ["paid": "Payment received", "failed": "Payment failed"][order.status] ?? "New order, not paid yet"
            content.title = title + " · " + SalesNumbers.money(order.amount, order.currency)
            content.body = order.number + " · " + order.item + (order.more > 0 ? " + \(order.more) more" : "")
            content.sound = .default
            content.threadIdentifier = "orders"
            content.userInfo = ["page": "orders/" + order.id]
            try? await center.add(UNNotificationRequest(identifier: mark(order), content: content, trigger: nil))
        }
    }

    private static func mark(_ order: SalesNumbers.Latest) -> String { order.id + ":" + order.status }
}
