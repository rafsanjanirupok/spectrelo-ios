import Foundation

/// An amount as the server says it: hundredths of a currency. ৳899, never ৳899.00.
public struct Money: Hashable, Sendable {
    public let minor: Int, currency: String
    public init(_ minor: Int, _ currency: String = "BDT") { self.minor = minor; self.currency = currency }
    public func text(_ locale: Locale) -> String {
        let isWhole = minor % 100 == 0, value = Decimal(minor) / 100
        if currency == "BDT" { return "৳" + value.formatted(.number.locale(locale).grouping(.automatic).precision(.fractionLength(isWhole ? 0 : 2))) }
        return value.formatted(.currency(code: currency).locale(locale).presentation(.narrow).precision(.fractionLength(isWhole ? 0 : 2)))
    }
}

/// One thing in the shop, with what the website shows of it. Only its id, kind, title and price must be there: a field
/// the server adds, renames or leaves out never empties the shop.
public struct Product: Decodable, Identifiable, Hashable, Sendable {
    public enum Kind: String, Sendable { case ebook, ebook_folder, course, batch, question_set, practice_set, theme }
    /// The shop's shelves, in the website's order.
    public enum Group: String, CaseIterable, Sendable { case courses, books, animated, practice, themes }
    public enum Level: String, CaseIterable, Sendable { case hsc, admission }

    public struct Offer: Hashable, Sendable, Decodable {
        public enum Name: String, Sendable { case limited, special, special_limited }
        public let normal: Int, percent: Int?, off: Int, name: Name?
        /// By this phone's clock, worked out from the server's: a phone that is a day wrong still shows the right time left.
        public let ends: Date?
        private enum Key: String, CodingKey { case normal_minor, percent, off_minor, name, ends_at, now }
        public init(from d: any Decoder) throws {
            let c = try d.container(keyedBy: Key.self)
            normal = try c.decode(Int.self, forKey: .normal_minor); off = try c.decode(Int.self, forKey: .off_minor); percent = (try? c.decodeIfPresent(Double.self, forKey: .percent)).flatMap { $0 }.map { Int($0) }
            name = (try? c.decodeIfPresent(String.self, forKey: .name)).flatMap { $0 }.flatMap(Name.init)
            let end = (try? c.decodeIfPresent(String.self, forKey: .ends_at)).flatMap { $0 }.flatMap(serverDate), said = (try? c.decodeIfPresent(String.self, forKey: .now)).flatMap { $0 }.flatMap(serverDate)
            ends = end.map { e in said.map { Date.now.addingTimeInterval(e.timeIntervalSince($0)) } ?? e }
        }
        public func runs(at t: Date = .now) -> Bool { ends.map { $0 > t } ?? true }
    }
    public struct Seats: Hashable, Sendable { public let isFull: Bool, capacity: Int?, left: Int?, isFew: Bool }
    public struct Length: Hashable, Sendable, Decodable { public let months: Int, price_minor: Int, normal_minor: Int, until: String?; public var ends: Date? { until.flatMap(serverDate) } }
    public struct Giver: Hashable, Sendable, Decodable { public let id: String, title: String? }
    public struct Part: Hashable, Sendable, Decodable { public let n: Int, of: Int }
    public struct Month: Hashable, Sendable { public enum State: String, Sendable { case paid, due, grace, paused }; public let state: State, canPay: Bool, due: Date?, pauses: Date?, released: Date? }

    public let id: String, kind: Kind, title: String, about: String?, target: String?, isAnimated: Bool, level: Level?
    public let normalPrice: Money, offer: Offer?, monthly: Int?, isMonthlyOnly: Bool, paysBothWays: Bool, lengths: [Length], month: Month?
    /// nil: for life.
    public let days: Int?, starts: Date?, ends: Date?, endLabel: String?
    public let seats: Seats?, isEnrollingOpen: Bool, enrollingOpens: Date?, isPreregistered: Bool, isOnSale: Bool
    public let isOwned: Bool, ownedUntil: Date?, givenBy: Giver?, isRunOut: Bool, part: Part?, isInside: Bool, isPinned: Bool
    public let teacher: String?, lessons: Int?, holders: Int?, cover: String?
    /// A batch: the course its lessons are in, and whether it opens the exam bank.
    public let course: String?, opensBank: Bool
    public let details: ProductDetails?
    /// Whether anything can be paid for at all now, who takes the payment, and the mobile number typed the last time.
    public let isPayingOpen: Bool, gateway: String?, lastPhone: String?
    /// About what it costs in the student's own currency; it is charged in taka.
    public let shown: Money?
    /// Not theirs, but open to them because they are an admin.
    public let opensAsAdmin: Bool
    private let isPaidByPlan: Bool

    private enum Key: String, CodingKey {
        case payments_open, gateway, last_phone, shown, opens_as_admin
        case id, kind, title, description, target_id, format, level, price, offer, monthly_price, billing, lengths, month, access_days, starts_at, ends_at, end_label, seats, enroll_open, enroll_opens_at, preregistered
        case buyable, owned, owned_until, included_in, had, mine, inside, pinned, teacher, lesson_count, holders, cover_url, details, items
    }
    private struct Item: Decodable { let kind: String, target_id: String? }
    private struct Cost: Decodable { let minor: Int, currency: String }
    private struct Room: Decodable { let full: Bool?, capacity: Int?, left: Int?, few: Int? }
    private struct Due: Decodable { let state: String, can_pay: Bool?, due_at: String?, pauses_at: String?, released_at: String? }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func get<T: Decodable>(_ k: Key, _: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)).flatMap { $0 } }
        func words(_ k: Key) -> String? { get(k, String.self).flatMap { $0.isEmpty ? nil : $0 } }
        func date(_ k: Key) -> Date? { words(k).flatMap(serverDate) }
        id = try c.decode(String.self, forKey: .id); title = try c.decode(String.self, forKey: .title)
        guard let k = Kind(rawValue: try c.decode(String.self, forKey: .kind)) else { throw DecodingError.dataCorruptedError(forKey: .kind, in: c, debugDescription: "a kind this app does not know") }
        kind = k; about = words(.description); target = words(.target_id); isAnimated = words(.format) == "animated"; level = words(.level).flatMap(Level.init)
        let cost = try c.decode(Cost.self, forKey: .price), billing = words(.billing)
        monthly = get(.monthly_price); isMonthlyOnly = billing == "monthly" && monthly != nil; paysBothWays = billing == "both" && monthly != nil
        let o: Offer? = get(.offer)
        offer = o; normalPrice = Money(o?.normal ?? cost.minor, cost.currency); price = cost.minor
        lengths = get(.lengths) ?? []
        month = get(.month, Due.self).flatMap { m in Month.State(rawValue: m.state).map { Month(state: $0, canPay: m.can_pay ?? false, due: m.due_at.flatMap(serverDate), pauses: m.pauses_at.flatMap(serverDate), released: m.released_at.flatMap(serverDate)) } }
        days = get(.access_days); starts = date(.starts_at); ends = date(.ends_at); endLabel = words(.end_label)
        seats = get(.seats, Room.self).map { Seats(isFull: $0.full ?? false, capacity: $0.capacity, left: $0.left ?? $0.few, isFew: $0.few != nil) }
        isEnrollingOpen = get(.enroll_open) ?? true; enrollingOpens = date(.enroll_opens_at); isPreregistered = get(.preregistered) ?? false; isOnSale = get(.buyable) ?? true
        isOwned = get(.owned) ?? false; ownedUntil = date(.owned_until); givenBy = get(.included_in); isRunOut = get(.had) ?? false
        part = get(.mine); isInside = get(.inside) ?? false; isPinned = get(.pinned) ?? false
        teacher = words(.teacher); lessons = get(.lesson_count, Int.self).flatMap { $0 > 0 ? $0 : nil }; holders = get(.holders); cover = words(.cover_url)
        details = get(.details)
        isPayingOpen = get(.payments_open) ?? false; gateway = words(.gateway); lastPhone = words(.last_phone); shown = get(.shown, Cost.self).map { Money($0.minor, $0.currency) }; opensAsAdmin = get(.opens_as_admin) ?? false
        isPaidByPlan = kind == .batch && billing != nil
        let items: [Item] = get(.items) ?? []
        course = kind == .course ? target : items.first { $0.kind == "course" }?.target_id; opensBank = items.contains { $0.kind == "exam_bank" }
    }
    private let price: Int

    /// What it costs at this moment: at the end of its discount the normal price stands there by itself.
    public func price(at t: Date = .now) -> Money { offer.map { $0.runs(at: t) } == false ? normalPrice : Money(price, normalPrice.currency) }
    /// The discount that is running. A batch paid only by the month shows no whole price, so no discount on one.
    public func discount(at t: Date = .now) -> Offer? { isMonthlyOnly ? nil : offer.flatMap { $0.runs(at: t) ? $0 : nil } }
    /// How a batch is paid: whole, or by the month.
    public enum Plan: String, Sendable { case whole, month }
    /// No longer sold, but a member goes on with the next month.
    public var onlyGoesOn: Bool { !isOnSale && month?.canPay == true }
    /// As the website decides it (CheckoutPage): what the student picked counts only where there is a choice.
    public func plan(_ picked: Plan? = nil) -> Plan? {
        guard isPaidByPlan else { return nil }
        if onlyGoesOn { return .month }
        if paysBothWays { return picked ?? (month == nil ? .whole : .month) }
        return month != nil || isMonthlyOnly ? .month : .whole
    }
    /// What stands on the page before any promo code.
    public func listed(_ plan: Plan?, months: Int? = nil, at t: Date = .now) -> Money {
        guard plan == .month, let monthly else { return price(at: t) }
        return Money(lengths.first { $0.months == months }?.price_minor ?? monthly, normalPrice.currency)
    }
    /// A month of a batch is paid alone, and nobody pays twice.
    public var fitsCart: Bool { isOnSale && !hasAll && !isInside && !isFull && isEnrollingOpen && !isMonthlyOnly && month == nil }
    /// A member can pay on; anybody else can get what is not theirs and not full.
    public var canPay: Bool { month?.canPay == true || (!isOwned && !isFull && isEnrollingOpen && isOnSale) }
    public var perMonth: Money? { monthly.map { Money($0, normalPrice.currency) } }
    /// Theirs, or a bundle whose every part is theirs.
    public var hasAll: Bool { isOwned || part.map { $0.n == $0.of } ?? false }
    public var isFull: Bool { seats?.isFull ?? false }
    public var group: Group {
        if isAnimated { return .animated }
        switch kind { case .course, .batch: return .courses; case .ebook, .ebook_folder: return .books; case .question_set, .practice_set: return .practice; case .theme: return .themes }
    }
    /// By its name, its teacher or what it is about.
    public func has(_ words: String) -> Bool {
        let w = words.trimmingCharacters(in: .whitespacesAndNewlines)
        return w.isEmpty || [title, teacher, about].contains { $0?.localizedStandardContains(w) == true }
    }
    public var isBook: Bool { kind == .ebook || kind == .ebook_folder }
    public var isEnrolled: Bool { kind == .course || kind == .batch }
    /// The bundle on its page: what its books cost one by one, when that is more.
    public var singles: Money? { details?.singles.flatMap { $0 > price ? Money($0, normalPrice.currency) : nil } }
}

/// What a thing's own page shows beyond its card.
public struct ProductDetails: Decodable, Hashable, Sendable {
    public struct Book: Hashable, Sendable, Decodable { public struct Chapter: Hashable, Sendable, Decodable { public let title: String, page: Int }
        public let author: String?, subject: String?, description: String?, pages: Int?, preview_pages: Int?, sample_slides: Int?, download: Bool?, chapters: [Chapter]? }
    public struct Card: Hashable, Sendable, Decodable { public let id: String, title: String }
    public struct Inside: Hashable, Sendable, Decodable { public let id: String, title: String, pages: Int? }
    public struct Lesson: Hashable, Sendable, Decodable { public let id: String, title: String, video: Bool?, files: Int?, seconds: Int?, free_preview: Bool?, section_id: String? }
    public struct Counts: Hashable, Sendable, Decodable { public let lessons: Int?, videos: Int?, video_seconds: Int?, files: Int?, exams: Int?, live: Int?, questions_on: Bool? }
    public struct Subject: Hashable, Sendable, Decodable { public let title: String, title_en: String?, mcq: Int?, cq: Int? }
    public struct Marking: Hashable, Sendable, Decodable { public let sets: Int, days: Int }
    public struct Include: Hashable, Sendable, Decodable { public let kind: String, title: String?, books: Int?, pages: Int?, bank: String?, subjects: [Subject]?, teacher: Marking?, group: String?, questions: Int? }
    public struct Answer: Hashable, Sendable, Decodable { public let q: String, a: String }
    public struct LiveClass: Hashable, Sendable, Decodable { public let title: String, starts_at: String, minutes: Int?; public var starts: Date? { serverDate(starts_at) } }
    public struct Question: Hashable, Sendable, Decodable { public let stem: String, options: [String] }

    public let learn: [String], audience: String?, teacher: String?, teacherBio: String?, book: Book?, related: [Card], bundle: Card?, books: [Inside], singles: Int?
    public let lessons: [Lesson], sections: [Course.Section], counts: Counts?, includes: [Include], notIncluded: [String], questions: [Answer], week: [String], schedule: [LiveClass], questionCount: Int?, samples: [Question]

    private enum Key: String, CodingKey { case learn, audience, teacher, teacher_bio, ebook, related, bundle, books, singles_minor, lessons, sections, counts, includes, not_included, faq, week, schedule, question_count, samples }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        func get<T: Decodable>(_ k: Key, _: T.Type = T.self) -> T? { (try? c.decodeIfPresent(T.self, forKey: k)).flatMap { $0 } }
        func words(_ k: Key) -> String? { get(k, String.self).flatMap { $0.isEmpty ? nil : $0 } }
        learn = get(.learn) ?? []; audience = words(.audience); teacher = words(.teacher); teacherBio = words(.teacher_bio); book = get(.ebook); related = get(.related) ?? []; bundle = get(.bundle); books = get(.books) ?? []
        singles = get(.singles_minor); lessons = get(.lessons) ?? []; sections = get(.sections) ?? []; counts = get(.counts); includes = get(.includes) ?? []; notIncluded = get(.not_included) ?? []; questions = get(.faq) ?? []
        week = get(.week) ?? []; schedule = get(.schedule) ?? []; questionCount = get(.question_count); samples = get(.samples) ?? []
    }

    /// The ebooks and the exam bank's questions of one paper stand together in one line, as on the website.
    public struct Paper: Hashable, Sendable, Identifiable { public let id: String, title: String; public var books = 0, pages = 0, mcq = 0, cq = 0, engineeringMCQ = 0, engineeringCQ = 0 }
    public func papers(inBangla: Bool) -> [Paper] {
        var all: [Paper] = []
        func change(_ id: String, _ title: String, _ how: (inout Paper) -> Void) {
            let i = all.firstIndex { $0.id == id } ?? { all.append(Paper(id: id, title: title)); return all.count - 1 }()
            how(&all[i])
        }
        for i in includes { for s in i.subjects ?? [] {
            change(s.title, inBangla ? s.title : s.title_en ?? s.title) { if i.bank == "engineering" { $0.engineeringMCQ += s.mcq ?? 0; $0.engineeringCQ += s.cq ?? 0 } else { $0.mcq += s.mcq ?? 0; $0.cq += s.cq ?? 0 } }
        } }
        for i in includes { if let n = i.books { change(i.title ?? "", i.title ?? "") { $0.books += n; $0.pages += i.pages ?? 0 } } }
        return all
    }
    /// What it holds that is no paper: said by its title alone.
    public var others: [Include] { includes.filter { $0.books == nil && ($0.subjects ?? []).isEmpty } }
    /// The same, under the headings of the batch's own page. An older server names no group: then the kind tells it.
    public var groups: [(id: String, things: [Include])] {
        func group(_ i: Include) -> String { i.group ?? (i.kind.hasPrefix("ebook") ? "ebooks" : i.kind == "exam_bank" ? "exams" : i.kind == "course" ? "courses" : "questions") }
        let order = ["ebooks", "exams", "questions", "courses"], by = Dictionary(grouping: others) { order.contains(group($0)) ? group($0) : "questions" }
        return order.compactMap { g in by[g].map { (g, $0) } }
    }
    public var marking: Marking? { includes.contains { ($0.subjects ?? []).contains { ($0.cq ?? 0) > 0 } } ? includes.lazy.compactMap(\.teacher).first : nil }
}

/// The shop as the server sorted it for this student.
public struct ShopList: Decodable, Equatable, Sendable {
    public enum Why: String, Sendable { case goes, level, popular }
    public let products: [Product], level: Product.Level?, why: Why?, chosen: [String]
    /// How many things this app could not read: a kind made after it.
    public let skipped: Int
    /// Not signed in: the server knows nothing to sort by.
    public let isPersonal: Bool

    private struct Row: Decodable { let product: Product?; init(from d: any Decoder) throws { product = try? Product(from: d) } }
    private struct Row2: Decodable { let why: String, ids: [String] }
    private struct Mine: Decodable { let level: String?, for_you: Row2? }
    private enum Key: String, CodingKey { case data, shop }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self), rows = try c.decode([Row].self, forKey: .data), mine = (try? c.decodeIfPresent(Mine.self, forKey: .shop)).flatMap { $0 }
        products = rows.compactMap(\.product); skipped = rows.count - products.count; isPersonal = mine != nil
        level = mine?.level.flatMap(Product.Level.init); why = mine?.for_you.flatMap { Why(rawValue: $0.why) }; chosen = mine?.for_you?.ids ?? []
    }

    public var groups: [Product.Group] { Product.Group.allCases.filter { g in products.contains { $0.group == g } } }
    /// The levels to choose from: a choice of one is none, and themes are for everybody.
    public var levels: [Product.Level] { let l = Product.Level.allCases.filter { l in products.contains { $0.level == l && $0.kind != .theme } }; return l.count > 1 ? l : [] }
    public var forYou: [Product] { why == nil ? [] : chosen.compactMap { id in products.first { $0.id == id } } }

    public struct Shelves: Equatable, Sendable { public var groups: [(group: Product.Group, products: [Product])], had: [Product]
        public static func == (a: Shelves, b: Shelves) -> Bool { a.had == b.had && a.groups.map(\.group) == b.groups.map(\.group) && a.groups.map(\.products) == b.groups.map(\.products) } }
    /// Group by group; what the student has stands at the end.
    public func shelves(only: Product.Group? = nil, level: Product.Level? = nil) -> Shelves {
        let shown = products.filter { (only == nil || $0.group == only) && (level == nil || $0.kind == .theme || $0.level == level) }, rest = isPersonal ? shown.filter { !$0.hasAll } : shown
        return Shelves(groups: Product.Group.allCases.compactMap { g in
            var l = rest.filter { $0.group == g }
            if g == .animated, !isPersonal { l = l.enumerated().sorted { Self.before($0, $1) }.map(\.element) }
            return l.isEmpty ? nil : (g, l)
        }, had: isPersonal ? shown.filter(\.hasAll) : [])
    }
    /// Whole papers first, then chapters by their numbers, Bangla ones too.
    private static func before(_ a: (offset: Int, element: Product), _ b: (offset: Int, element: Product)) -> Bool {
        let x = a.element, y = b.element
        func isChapter(_ p: Product) -> Bool { p.title.precomposedStringWithCanonicalMapping.range(of: "অধ্যা|chapter", options: [.regularExpression, .caseInsensitive]) != nil }
        if x.isPinned != y.isPinned { return x.isPinned }
        if isChapter(x) != isChapter(y) { return !isChapter(x) }
        let c = x.title.precomposedStringWithCanonicalMapping.compare(y.title.precomposedStringWithCanonicalMapping, options: [.numeric, .caseInsensitive], locale: Locale(identifier: "bn"))
        return c == .orderedSame ? a.offset < b.offset : c == .orderedAscending
    }
    public func search(_ words: String) -> [Product] {
        let w = words.trimmingCharacters(in: .whitespaces)
        return w.isEmpty ? [] : products.filter { p in [p.title, p.about, p.teacher].contains { $0?.localizedStandardContains(w) == true } }
    }
    /// Found by its name or its teacher, not only inside its description.
    public static func isNamed(_ p: Product, by words: String) -> Bool { [p.title, p.teacher].contains { $0?.localizedStandardContains(words.trimmingCharacters(in: .whitespaces)) == true } }
}

extension API {
    /// Without a token: what anybody sees who is not signed in.
    public func shop(token: String?) async throws -> ShopList { try await read(ShopList.self, request("GET", token == nil ? "store/public/products" : "store/products", token: token)) }
    public func product(_ id: String, token: String?) async throws -> Product { try await read(Wrapped<Product>.self, request("GET", (token == nil ? "store/public/products/" : "store/products/") + id, token: token)).data }
    public func cover(of p: Product, token: String?) async throws -> Data { try await cover(at: p.cover, token: token) }
    public func cover(at place: String?, token: String?) async throws -> Data {
        guard let c = place, c.hasPrefix("/store/") else { throw APIError.unreadable(status: 200) }
        return try await send(request("GET", String(c.dropFirst()), token: token))
    }
}
