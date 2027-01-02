import SpectreloCore
import SwiftUI

/// The shop as the website shows it to this student: the same things, in the same order, at the same prices.
@Observable
final class ShopModel {
    private(set) var list: ShopList?
    private(set) var trouble: SignInTrouble?
    /// Something to open there, asked for on another tab.
    var opens: Product?
    var opensCart = false
    var opensShelf: Product.Group?
    private(set) var cart = Loaded<Cart>()
    private(set) var orders = Loaded<[Order]>()
    private(set) var given: [Given] = []
    /// Where to write to when a payment did not go through.
    private(set) var help: URL?
    private(set) var isSignedIn = false
    /// The made-up shop of the pictures has its own till and bank; the real one has none here.
    private(set) var till: MadeUpTill?
    /// Off in this build for the real shop. The core refuses as well, whatever a page thinks.
    var isPayingOn: Bool { Paying.isOn || till != nil }
    /// Something was paid for: the books, courses and exams are read again.
    @ObservationIgnored var tell: () async -> Void = {}
    /// nil as the token: nobody is signed in, and the server shows what it shows everybody.
    typealias Door = @Sendable () async throws -> (API, String?)
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private var round = 0
    @ObservationIgnored private let covers: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 150; return c }()

    func enter(isSignedIn: Bool, till: MadeUpTill? = nil, _ door: @escaping Door) {
        round += 1; list = nil; trouble = nil; opens = nil; opensCart = false; cart = .init(); orders = .init(); given = []; covers.removeAllObjects()
        self.isSignedIn = isSignedIn; self.till = till; self.door = door
    }
    struct NeedsSignIn: Error {}
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T {
        let me = round, (api, token) = try await door(); guard let token else { throw NeedsSignIn() }
        let a = try await work(api, token); guard me == round else { throw CancellationError() }
        return a
    }

    func loadCart() async { guard isSignedIn else { return }; do { cart.take(try await ask { try await $0.cart(token: $1) }) } catch { cart.fail(error) } }
    /// What could not go in, if anything.
    func put(_ ids: [String]) async throws -> [Cart.Skipped] { let c = try await ask { try await $0.putInCart(ids, token: $1) }; withAnimation(Motion.quick) { cart.take(c) }; return c.skipped }
    func take(_ id: String) async throws { let c = try await ask { try await $0.takeFromCart(id, token: $1) }; withAnimation(Motion.quick) { cart.take(c) } }
    func isInCart(_ p: Product) -> Bool { cart.value?.items.contains { $0.id == p.id } ?? false }
    func loadOrders() async {
        guard isSignedIn else { return }
        do { orders.take(try await ask { try await $0.orders(token: $1) }) } catch { orders.fail(error) }
        if let g = try? await ask({ try await $0.given(token: $1) }) { given = g }
    }
    func loadHelp() async { if help == nil, let u = try? await door().0.paymentHelp() { help = u } }
    /// Paid: everything that opens by it is read again.
    func arrived() async { await load(); await loadCart(); await loadOrders(); await tell() }

    func load() async {
        let me = round
        do { let (api, token) = try await door(), l = try await api.shop(token: token); if me == round { if l != list { list = l }; trouble = nil } } catch { if me == round, !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } }
    }
    func free(_ lesson: String, of p: String) async throws -> FreeLesson { let (api, token) = try await door(); return try await api.freeLesson(lesson, of: p, token: token) }
    func details(of p: Product) async throws -> Product { let (api, token) = try await door(); return try await api.product(p.id, token: token) }
    /// By its id: from the list, or asked for when it is no longer there.
    func product(_ id: String) async -> Product? {
        if list == nil { await load() }
        if let p = list?.products.first(where: { $0.id == id }) { return p }
        return try? await ask { try await $0.product(id, token: $1) }
    }
    /// When the first running discount ends: the shop is read again then.
    var nextEnd: Date? { list?.products.compactMap { $0.discount()?.ends }.min() }
    /// What is sold for this book, course or set; failing that, the bundle or batch it comes with.
    func selling(_ target: String, or title: String? = nil) -> Product? { list?.products.first { $0.target == target } ?? title.flatMap { t in list?.products.first { $0.title == t } } }

    func ready(_ p: Product) -> UIImage? { covers.object(forKey: p.id as NSString) }
    func cover(_ p: Product) async -> UIImage? { await cover(p.id, at: p.cover) }
    /// A batch keeps its picture when it is no longer in the shop.
    func cover(_ id: String, at place: String?) async -> UIImage? {
        guard place != nil else { return nil }
        if let i = covers.object(forKey: id as NSString) { return i }
        let me = round
        guard let (api, token) = try? await door(), let d = try? await api.cover(at: place, token: token), let raw = UIImage(data: d), raw.size.width > 0 else { return nil }
        let k = min(1, 1100 / raw.size.width)
        guard let i = await raw.byPreparingThumbnail(ofSize: CGSize(width: raw.size.width * k, height: raw.size.height * k)), me == round else { return nil }
        covers.setObject(i, forKey: id as NSString); return i
    }
}
