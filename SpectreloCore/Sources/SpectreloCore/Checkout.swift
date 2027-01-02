import Foundation

/// Paying in the app. Off: no order leaves this app for the real server, whatever a page asks for. It goes on only after
/// the owner said so, and after the owner's own first small payment.
public enum Paying {
    public static let isOn = false
    public struct IsOff: Error, Equatable {}
    /// The made-up shop of the pictures and tests pays itself with nothing.
    public static func isOpen(_ api: API) -> Bool { isOn || api.base.host() == "made.up" }

    /// A mobile number the payment company accepts, as the server checks it.
    public static func isPhone(_ s: String) -> Bool {
        s.replacing(#/[\s\-().]/#, with: "").wholeMatch(of: #/(\+?880|0)?1[3-9][0-9]{8}|\+[1-9][0-9]{7,14}/#) != nil
    }
    /// The address the payment company sends the payer back to. It only says "look now"; it never says that it is paid.
    public static func isReturn(_ u: URL?, order: String, api: API) -> Bool {
        guard let u, let home = api.base.host()?.lowercased(), u.host()?.lowercased() == home, u.scheme == api.base.scheme else { return false }
        let path = u.path().split(separator: "/").map(String.init)
        return path == ["payment-return", order] || path == ["orders", order] // the server's page, and where its button leads
    }
}

private struct Cost: Decodable { let minor: Int, currency: String; var money: Money { Money(minor, currency) } }

/// The price as the server counts it with a promo code.
public struct Quote: Decodable, Equatable, Sendable {
    public let subtotal: Money, discount: Money, total: Money, shown: Money?, code: String?
    /// A cart: how much comes off each item.
    public let off: [String: Int]
    private struct Promo: Decodable { let code: String }
    private enum Key: String, CodingKey { case subtotal_minor, discount_minor, total_minor, currency, shown, promo, off }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), cur = try c.decode(String.self, forKey: .currency)
        subtotal = Money(try c.decode(Int.self, forKey: .subtotal_minor), cur); discount = Money(try c.decode(Int.self, forKey: .discount_minor), cur); total = Money(try c.decode(Int.self, forKey: .total_minor), cur)
        shown = (try? c.decodeIfPresent(Cost.self, forKey: .shown))?.money; code = (try? c.decodeIfPresent(Promo.self, forKey: .promo))?.code; off = (try? c.decodeIfPresent([String: Int].self, forKey: .off)) ?? [:]
    }
}

/// What a student wants to pay for together. It is the account's, the same on the website.
public struct Cart: Decodable, Equatable, Sendable {
    /// Why an item cannot be paid for here now.
    public enum Why: String, Sendable { case not_for_sale, already_owned, alone, batch_full, enrolling_not_open, cart_full }
    public struct Item: Equatable, Sendable, Identifiable { public let product: Product, why: Why?, double: Product.Giver?; public var id: String { product.id } }
    public struct Skipped: Decodable, Equatable, Sendable { public let title: String?, why: Why
        private enum Key: String, CodingKey { case title, why }
        public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); title = try? c.decodeIfPresent(String.self, forKey: .title); why = (try? c.decode(String.self, forKey: .why)).flatMap(Why.init) ?? .not_for_sale }
    }
    public let items: [Item], shown: Money?, skipped: [Skipped]

    private struct Row: Decodable {
        let item: Item?
        private enum Key: String, CodingKey { case why, double_of }
        init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self), w = try? c.decodeIfPresent(String.self, forKey: .why)
            item = (try? Product(from: d)).map { Item(product: $0, why: w.map { Why(rawValue: $0) ?? .not_for_sale }, double: try? c.decodeIfPresent(Product.Giver.self, forKey: .double_of)) }
        }
    }
    private enum Key: String, CodingKey { case items, shown, skipped }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        items = try c.decode([Row].self, forKey: .items).compactMap(\.item); shown = (try? c.decodeIfPresent(Cost.self, forKey: .shown))?.money; skipped = (try? c.decodeIfPresent([Skipped].self, forKey: .skipped)) ?? []
    }

    /// What is counted: an item that cannot be had now stands there, but not in the total.
    public var payable: [Item] { items.filter { $0.why == nil } }
    public func total(at t: Date = .now) -> Money { Money(payable.reduce(0) { $0 + $1.product.price(at: t).minor }, payable.first?.product.normalPrice.currency ?? "BDT") }
    /// Items that another item of the cart has in it: paid twice without knowing.
    public var doubles: [Item] { payable.filter { i in i.double.map { d in payable.contains { $0.id == d.id } } ?? false } }
}

/// One order and its receipt.
public struct Order: Decodable, Equatable, Sendable, Identifiable, Hashable {
    public enum Status: String, Sendable, Decodable { case pending, paid, failed, cancelled, refunded }
    /// What the page says of it.
    public enum Standing: Sendable { case waiting, paid, failed, cancelled, lateWaiting, lateSettled, refunded, writtenByMistake }
    public struct Line: Hashable, Sendable, Decodable {
        public let title: String, product: String, kind: Product.Kind?, plan: Product.Plan?, months: Int?, price: Int, normal: Int?, offer: Product.Offer.Name?, days: Int?, from: Date?, until: Date?, isForLife: Bool, isRefunded: Bool
        private enum Key: String, CodingKey { case title, product_id, kind, plan, months, price_minor, normal_minor, offer_name, access_days, access_from, access_until, for_life, refunded_at }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            func get<T: Decodable>(_ k: Key, _: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)).flatMap { $0 } }
            func date(_ k: Key) -> Date? { get(k, String.self).flatMap(serverDate) }
            title = try c.decode(String.self, forKey: .title); product = try c.decode(String.self, forKey: .product_id); price = try c.decode(Int.self, forKey: .price_minor)
            kind = get(.kind, String.self).flatMap(Product.Kind.init); plan = get(.plan, String.self).flatMap(Product.Plan.init); months = get(.months); normal = get(.normal_minor); offer = get(.offer_name, String.self).flatMap(Product.Offer.Name.init)
            days = get(.access_days); from = date(.access_from); until = date(.access_until); isForLife = get(.for_life) ?? false; isRefunded = get(.refunded_at, String.self) != nil
        }
    }
    public struct Seller: Hashable, Sendable, Decodable { public let name: String?, address: String?, email: String? }
    public struct Customer: Hashable, Sendable, Decodable { public let name: String?, email: String? }

    public let id: String, number: String, status: Status, currency: String, subtotal: Int, discount: Int, total: Int, returned: Int
    public let created: Date?, paidAt: Date?, late: String?, reference: String?, gateway: String?, method: String?, isByHand: Bool, handKey: String?
    public let shown: Money?, code: String?, customer: Customer?, seller: Seller?, lines: [Line]
    private enum Key: String, CodingKey {
        case id, number, status, currency, subtotal_minor, discount_minor, total_minor, returned_minor, created_at, paid_at, paid_late, payment_reference, gateway, payment_method, by_hand, by_hand_key, shown, promo_code, customer, seller, lines
    }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func get<T: Decodable>(_ k: Key, _: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)).flatMap { $0 } }
        id = try c.decode(String.self, forKey: .id); number = try c.decode(String.self, forKey: .number); status = try c.decode(Status.self, forKey: .status); currency = try c.decode(String.self, forKey: .currency)
        total = try c.decode(Int.self, forKey: .total_minor); subtotal = get(.subtotal_minor) ?? total; discount = get(.discount_minor) ?? 0; returned = get(.returned_minor) ?? 0
        created = get(.created_at, String.self).flatMap(serverDate); paidAt = get(.paid_at, String.self).flatMap(serverDate); late = get(.paid_late); reference = get(.payment_reference); gateway = get(.gateway); method = get(.payment_method)
        isByHand = get(.by_hand) ?? false; handKey = get(.by_hand_key); shown = get(.shown, Cost.self)?.money; code = get(.promo_code); customer = get(.customer); seller = get(.seller); lines = get(.lines) ?? []
    }

    public var standing: Standing {
        if let late { return late == "settled" ? .lateSettled : .lateWaiting }
        if isByHand, status == .cancelled { return .writtenByMistake }
        switch status { case .pending: return .waiting; case .paid: return .paid; case .failed: return .failed; case .cancelled: return .cancelled; case .refunded: return .refunded }
    }
    private var isClosed: Bool { status == .failed || status == .cancelled }
    /// The bank may have taken the money since: asked once more before "Pay again" is offered.
    public var asksOnceMore: Bool { isClosed && gateway == "eps" && late == nil }
    /// Never when the money came in late, or when staff wrote the payment down.
    public var mayPayAgain: Bool { isClosed && late == nil && !isByHand && !lines.isEmpty }
    /// Did not go through, or has waited for more than ten minutes.
    public func needsHelp(at now: Date = .now) -> Bool { isClosed || (status == .pending && created.map { now.timeIntervalSince($0) > 600 } ?? false) }
    /// "You're in" belongs to the moment of paying; a receipt opened later is there to be read.
    public func isJustPaid(at now: Date = .now) -> Bool { status == .paid && paidAt.map { now.timeIntervalSince($0) < 1800 } ?? false }
    public var kept: [Line] { lines.filter { !$0.isRefunded } }
    public var normal: Int { lines.reduce(0) { $0 + ($1.normal ?? $1.price) } }
    public func money(_ minor: Int) -> Money { Money(minor, currency) }
}

/// Opened by an admin, not paid for here.
public struct Given: Decodable, Equatable, Sendable, Identifiable {
    public let id: String, product: String, title: String, at: Date?
    private enum Key: String, CodingKey { case id, product_id, title, given_at }
    public init(from d: any Decoder) throws { let c = try d.container(keyedBy: Key.self); id = try c.decode(String.self, forKey: .id); product = try c.decode(String.self, forKey: .product_id); title = try c.decode(String.self, forKey: .title); at = (try? c.decodeIfPresent(String.self, forKey: .given_at)).flatMap(serverDate) }
}

/// What is being paid for: one thing, or the cart. `total` is what the page shows: with another price the server makes no order.
public struct PayFor: Equatable, Sendable {
    public struct Item: Equatable, Sendable { public let id: String, minor: Int; public init(_ id: String, _ minor: Int) { self.id = id; self.minor = minor } }
    public var items: [Item], isCart: Bool, plan: Product.Plan?, months: Int?, code: String?, phone: String?, total: Int
    public init(product: String, plan: Product.Plan?, months: Int?, code: String?, phone: String?, total: Int) { items = [Item(product, total)]; isCart = false; self.plan = plan; self.months = months; self.code = code; self.phone = phone; self.total = total }
    public init(cart: [Item], code: String?, phone: String?, total: Int) { items = cart; isCart = true; self.code = code; self.phone = phone; self.total = total }
    var body: [String: any Sendable] {
        var b: [String: any Sendable] = ["expected_minor": total]
        if isCart { b["items"] = items.map { ["product_id": $0.id, "minor": $0.minor] as [String: any Sendable] } } else { b["product_id"] = items[0].id }
        if let plan { b["plan"] = plan.rawValue }; if let months { b["months"] = months }; if let code { b["code"] = code }; if let phone { b["phone"] = phone }
        return b
    }
}

extension API {
    public func quote(_ product: String, plan: Product.Plan?, months: Int?, code: String?, token: String) async throws -> Quote {
        var b: [String: any Sendable] = ["product_id": product]; if let plan { b["plan"] = plan.rawValue }; if let months { b["months"] = months }; if let code { b["code"] = code }
        return try await read(Wrapped<Quote>.self, request("POST", "store/quote", token: token, body: b)).data
    }
    public func quote(cart ids: [String], code: String, token: String) async throws -> Quote { try await read(Wrapped<Quote>.self, request("POST", "store/cart/quote", token: token, body: ["product_ids": ids, "code": code])).data }

    public func cart(token: String) async throws -> Cart { try await read(Wrapped<Cart>.self, request("GET", "store/cart", token: token)).data }
    public func putInCart(_ ids: [String], token: String) async throws -> Cart { try await read(Wrapped<Cart>.self, request("POST", "store/cart", token: token, body: ["product_ids": ids])).data }
    public func takeFromCart(_ id: String, token: String) async throws -> Cart { try await read(Wrapped<Cart>.self, request("DELETE", "store/cart/\(id)", token: token)).data }

    public struct StartedOrder: Decodable, Equatable, Sendable { public let order: Order; private let pay_url: String?
        /// The payment company's page; nil when there is nothing to pay.
        public var page: URL? { pay_url.flatMap(URL.init) } }
    /// The one call that makes an order. The server asks the payment company first, which can take most of a minute.
    public func order(_ what: PayFor, token: String) async throws -> StartedOrder {
        guard Paying.isOpen(self) else { throw Paying.IsOff() }
        var r = try request("POST", "store/orders", token: token, body: what.body); r.timeoutInterval = 75
        return try await read(Wrapped<StartedOrder>.self, r).data
    }
    /// The answer to an order got lost: the order that was made all the same, if there is one. `now` is the server's time.
    public func lostOrder(_ what: PayFor, now: Date, token: String) async throws -> Order? {
        let ids = Set(what.items.map(\.id))
        return try await orders(token: token).first { o in (o.status == .pending || o.status == .paid) && Set(o.lines.map(\.product)) == ids && o.created.map { abs(now.timeIntervalSince($0)) < 180 } ?? false }
    }
    /// Only this answer says "paid": the server asks the payment company itself.
    public func confirm(order id: String, token: String) async throws -> Order { try await read(Wrapped<Order>.self, request("POST", "store/orders/\(id)/confirm", token: token)).data }
    public func order(_ id: String, token: String) async throws -> Order { try await read(Wrapped<Order>.self, request("GET", "store/orders/\(id)", token: token)).data }
    private struct OrderRow: Decodable { let order: Order?; init(from d: any Decoder) throws { order = try? Order(from: d) } }
    public func orders(token: String) async throws -> [Order] { try await read(Wrapped<[OrderRow]>.self, request("GET", "store/orders", token: token)).data.compactMap(\.order) }
    public func given(token: String) async throws -> [Given] { try await read(Wrapped<[Given]>.self, request("GET", "store/given", token: token)).data }
    /// The receipt as the website prints it.
    public func invoice(_ id: String, token: String) async throws -> Data { try await send(request("GET", "store/orders/\(id)/invoice", token: token, query: ["lang": language])) }
    public func preregister(_ id: String, token: String) async throws -> Product { try await read(Wrapped<Product>.self, request("POST", "store/products/\(id)/preregister", token: token)).data }

    private struct StoreStatus: Decodable { let help_url: String? }
    /// Where to ask when a payment did not go through: the owner sets it in the dashboard.
    public func paymentHelp() async throws -> URL? { try await read(Wrapped<StoreStatus>.self, request("GET", "store/status")).data.help_url.flatMap(URL.init).flatMap { $0.scheme == "https" ? $0 : nil } }
}
