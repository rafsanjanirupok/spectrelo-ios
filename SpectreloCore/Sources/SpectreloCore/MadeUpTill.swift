import Foundation

/// The cart, the orders and the bank of the made-up shop. No money, no names of real people, nothing leaves the phone.
public final class MadeUpTill: @unchecked Sendable {
    public typealias JSON = [String: any Sendable]
    private struct Order { let id: String, number: String, ids: [String], subtotal: Int, discount: Int, code: String?, plan: String?, months: Int?, created: Date; var status: String, paidAt: Date?, isLate = false }
    private let lock = NSLock()
    private var cart: [String] = [], orders: [Order] = [], said: [String: String] = [:], listed: Set<String> = []
    private var count = 0
    /// `isOld`: with two orders from before, for the pictures of "My purchases".
    public init(isOld: Bool = false) {
        guard isOld else { return }
        orders = [Order(id: "o-old-2", number: "MADE-UP-1002", ids: ["i-law"], subtotal: 22_000, discount: 0, code: nil, plan: nil, months: nil, created: .now.addingTimeInterval(-3 * 86_400), status: "failed", paidAt: nil),
                  Order(id: "o-old-1", number: "MADE-UP-1001", ids: ["i-waves"], subtotal: 14_000, discount: 1_400, code: "WELCOME10", plan: nil, months: nil, created: .now.addingTimeInterval(-20 * 86_400), status: "paid", paidAt: .now.addingTimeInterval(-20 * 86_400))]
    }

    /// The made-up bank's page said so; the shop believes it only when it is asked.
    public func bank(_ order: String, isPaid: Bool) { lock.withLock { said[order] = isPaid ? "paid" : "failed" } }
    /// A thing that was paid for is theirs from then on.
    func dress(_ p: JSON) -> JSON {
        lock.withLock {
            guard let id = p["id"] as? String else { return p }
            var p = p
            if orders.contains(where: { $0.status == "paid" && $0.ids.contains(id) }) { p["owned"] = true }
            if listed.contains(id) { p["preregistered"] = true }
            return p
        }
    }

    /// nil: not the till's business.
    func answer(_ method: String, _ path: [String], _ body: [String: Any], _ goods: [JSON], _ language: String) -> (Data, Int)? {
        lock.withLock { () -> (Data, Int)? in
            func say(_ v: any Sendable, _ s: Int = 200) -> (Data, Int) { ((try? JSONSerialization.data(withJSONObject: ["data": v])) ?? Data(), s) }
            func no(_ s: Int, _ code: String, _ more: JSON = [:]) -> (Data, Int) { ((try? JSONSerialization.data(withJSONObject: (["code": code] as JSON).merging(more) { $1 })) ?? Data(), s) }
            func w(_ en: String, _ bn: String, _ ar: String) -> String { ["bn": bn, "ar": ar][language] ?? en }
            func good(_ id: String) -> JSON? { goods.first { $0["id"] as? String == id } }
            func price(_ p: JSON) -> Int { (p["price"] as? JSON)?["minor"] as? Int ?? 0 }
            func percent(_ code: String?) -> Int? { ["WELCOME10": 10, "ALLFREE": 100][code?.uppercased() ?? ""] }
            func showCart(_ skipped: [JSON] = []) -> (Data, Int) {
                let all = cart.compactMap(good).map { p -> JSON in
                    var p = p; if p["owned"] as? Bool == true { p["why"] = "already_owned" }
                    if p["id"] as? String == "i-lines", cart.contains("i-set") { p["double_of"] = ["id": "i-set", "title": good("i-set")?["title"] as? String ?? ""] }
                    return p
                }
                return say(["items": all, "total_minor": all.filter { $0["why"] == nil }.reduce(0) { $0 + price($1) }, "max": 20, "skipped": skipped] as JSON)
            }
            func show(_ o: Order) -> JSON {
                let total = o.subtotal - o.discount
                var j: JSON = ["id": o.id, "number": o.number, "status": o.status, "currency": "BDT", "subtotal_minor": o.subtotal, "discount_minor": o.discount, "total_minor": total, "returned_minor": 0,
                    "created_at": o.created.formatted(.iso8601), "gateway": total == 0 ? "free" : "eps", "payment_method": "EPS", "by_hand": false,
                    "customer": ["name": "Nadia Karim", "email": "nadia@example.com"] as JSON, "seller": ["name": "Spectrelo", "address": w("A made-up address", "একটি কাল্পনিক ঠিকানা", "عنوان مُختلَق"), "email": "shop@example.com"] as JSON]
                if o.status == "paid" { j["paid_at"] = o.paidAt?.formatted(.iso8601); j["payment_reference"] = "MADE-UP-BANK-1" }
                if o.isLate { j["paid_late"] = "waiting" }
                if let c = o.code { j["promo_code"] = c }
                j["lines"] = o.ids.compactMap(good).map { p -> JSON in
                    var l: JSON = ["title": p["title"] as? String ?? "", "product_id": p["id"] as? String ?? "", "kind": p["kind"] as? String ?? "", "price_minor": o.ids.count == 1 ? o.subtotal : price(p), "discount_minor": 0, "for_life": o.status == "paid" && o.plan != "month"]
                    if let plan = o.plan { l["plan"] = plan }; if let m = o.months { l["months"] = m }
                    if let normal = (p["offer"] as? JSON)?["normal_minor"] as? Int, o.plan != "month" { l["normal_minor"] = normal; if let n = (p["offer"] as? JSON)?["name"] as? String { l["offer_name"] = n } }
                    if o.plan == "month", let t = o.paidAt { l["access_from"] = t.formatted(.iso8601); l["access_until"] = t.addingTimeInterval(30 * 86_400).formatted(.iso8601) }
                    return l
                }
                return j
            }
            func counted(_ prices: [(String, Int)], _ code: String?, _ then: (Int, Int, [String: Int]) -> (Data, Int)) -> (Data, Int) {
                guard let code, !code.isEmpty else { return then(prices.reduce(0) { $0 + $1.1 }, 0, [:]) }
                guard let n = percent(code) else { return no(422, "promo_unknown") }
                let off = Dictionary(uniqueKeysWithValues: prices.map { ($0.0, $0.1 * n / 100) })
                return then(prices.reduce(0) { $0 + $1.1 }, off.values.reduce(0, +), off)
            }
            /// A month of a batch, or the price now.
            func cost(_ p: JSON, _ plan: String?, _ months: Int?) -> Int {
                guard plan == "month" else { return price(p) }
                return (p["lengths"] as? [JSON])?.first { $0["months"] as? Int == months }?["price_minor"] as? Int ?? p["monthly_price"] as? Int ?? price(p)
            }
            let code = body["code"] as? String
            switch (method, path.dropFirst().first, path.count) {
            case ("GET", "status", 2): return say(["open": true, "help_url": "https://example.com/help"] as JSON)
            case ("GET", "cart", 2): return showCart()
            case ("POST", "cart", 2):
                var left: [JSON] = []
                for id in body["product_ids"] as? [String] ?? [] where !cart.contains(id) {
                    if let p = good(id), p["owned"] as? Bool != true { cart.append(id) } else { left.append(["product_id": id, "title": good(id)?["title"] as? String ?? "", "why": good(id) == nil ? "not_for_sale" : "already_owned"]) }
                }
                return showCart(left)
            case ("DELETE", "cart", 3): cart.removeAll { $0 == path[2] }; return showCart()
            case ("POST", "cart", 3):
                let ids = body["product_ids"] as? [String] ?? []
                return counted(ids.compactMap(good).map { ($0["id"] as? String ?? "", price($0)) }, code) { sum, off, each in say(["subtotal_minor": sum, "discount_minor": off, "total_minor": sum - off, "currency": "BDT", "promo": ["code": code?.uppercased() ?? ""], "off": each] as JSON) }
            case ("POST", "quote", 2):
                guard let p = good(body["product_id"] as? String ?? "") else { return no(404, "not_found") }
                if body["plan"] as? String == "month", code != nil { return no(422, "promo_whole_only") }
                return counted([(p["id"] as? String ?? "", cost(p, body["plan"] as? String, body["months"] as? Int))], code) { sum, off, _ in
                    var q: JSON = ["subtotal_minor": sum, "discount_minor": off, "total_minor": sum - off, "currency": "BDT"]; if let code { q["promo"] = ["code": code.uppercased()] }; return say(q) }
            case ("POST", "orders", 2):
                let list = body["items"] as? [[String: Any]], ids = list?.compactMap { $0["product_id"] as? String } ?? [body["product_id"] as? String ?? ""], plan = body["plan"] as? String, months = body["months"] as? Int
                let things = ids.compactMap(good); guard things.count == ids.count else { return no(422, "not_for_sale") }
                if things.contains(where: { $0["owned"] as? Bool == true }) { return no(409, list == nil ? "already_owned" : "cart_changed") }
                return counted(things.map { ($0["id"] as? String ?? "", cost($0, plan, months)) }, code) { sum, off, _ in
                    let total = sum - off
                    guard body["expected_minor"] as? Int == total else { return no(409, list == nil ? "price_changed" : "cart_changed", ["total_minor": total]) }
                    if total > 0, !Paying.isPhone(body["phone"] as? String ?? "") { return no(422, "phone_required") }
                    count += 1
                    let o = Order(id: "o-\(count)", number: "MADE-UP-\(2000 + count)", ids: ids, subtotal: sum, discount: off, code: code?.uppercased(), plan: plan, months: months, created: .now, status: total == 0 ? "paid" : "pending", paidAt: total == 0 ? .now : nil)
                    orders.insert(o, at: 0); if total == 0 { cart.removeAll { ids.contains($0) } }
                    var a: JSON = ["order": show(o)]; if total > 0 { a["pay_url"] = "https://made.up/bank/\(o.id)" }; return say(a, 201)
                }
            case ("GET", "orders", 2): return say(orders.map(show))
            case ("GET", "given", 2):
                let gift: JSON = ["id": "g-1", "product_id": "i-theme", "title": good("i-theme")?["title"] as? String ?? "", "kind": "theme", "given_at": Date.now.addingTimeInterval(-40 * 86_400).formatted(.iso8601)]
                let all: [JSON] = orders.contains { $0.id.hasPrefix("o-old") } ? [gift] : []
                return say(all)
            case (_, "orders", 3...):
                guard let i = orders.firstIndex(where: { $0.id == path[2] }) else { return no(404, "not_found") }
                if path.last == "invoice" { return (Data("<!doctype html><meta charset=utf-8><body style='font:16px sans-serif;padding:40px'><h1>Spectrelo</h1><p>MADE-UP RECEIPT \(orders[i].number)</p>".utf8), 200) }
                if path.last == "confirm", let s = said[orders[i].id], orders[i].status == "pending" { orders[i].status = s; if s == "paid" { orders[i].paidAt = .now; let ids = orders[i].ids; cart.removeAll { ids.contains($0) } } }
                return say(show(orders[i]))
            case ("POST", "products", 4) where path[3] == "preregister":
                guard var p = good(path[2]), p["enroll_open"] as? Bool == false else { return no(422, "prereg_closed") }
                listed.insert(path[2]); p["preregistered"] = true; return say(p)
            default: return nil
            }
        }
    }
}
