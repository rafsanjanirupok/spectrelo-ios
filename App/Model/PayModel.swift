import SpectreloCore
import SwiftUI

/// Why something could not be paid for, in our own words, and the order number when there is one to ask about.
struct PayTrouble: Equatable {
    let words: LocalizedStringResource, order: String?, needsHelp: Bool
    static func == (a: PayTrouble, b: PayTrouble) -> Bool { a.words.key == b.words.key && a.order == b.order && a.needsHelp == b.needsHelp }
    init(_ words: LocalizedStringResource, order: String? = nil, needsHelp: Bool = false) { self.words = words; self.order = order; self.needsHelp = needsHelp }
    init?(_ e: any Error, _ locale: Locale) {
        if e is CancellationError { return nil }
        if e is Paying.IsOff { self.init("Paying is switched off in this build."); return }
        let p = (e as? APIError)?.problem
        let known: LocalizedStringResource? = switch p?.code {
        case "price_changed": p?.totalMinor.map { "The price has changed. It is \(Money($0).text(locale)) now. Please check it and press again." } ?? "The price has changed. Please check it and press again."
        case "cart_changed": "Something in your cart has changed. Please check it and press again."
        case "payment_opening": "Your payment page is being opened already. Please wait a moment."
        case "already_owned": "You already have this."
        case "not_for_sale", "not_found": "This is no longer on offer."
        case "enrolling_not_open": "Enrolling has not opened yet."
        case "plan_not_offered": "This batch cannot be paid that way."
        case "payments_not_ready": "Payments are not open yet. Please try again later."
        case "phone_required": "Enter your mobile number to pay."
        case "gateway_down": "The payment page could not be opened. Nothing was taken. Please try again in a few minutes."
        case "promo_unknown": "That promo code is not valid."
        case "promo_not_for_this": "This code does not work on this item."
        case "promo_not_for_these": "This code does not work on any of these items."
        case "promo_not_with_offer": "There is a discount already. Promo codes do not work on the discounted price."
        case "promo_first_only": "This code is only for the first thing you get."
        case "promo_used_up": "That promo code has been used up."
        case "promo_used_by_you": "You have already used that promo code."
        case "promo_too_many": "Too many tries. Wait a minute and try again."
        case "promo_whole_only": "Promo codes work when you pay for the whole batch."
        case "prereg_closed": "Enrolling is open now: you can enroll."
        default: nil
        }
        if let known { self.init(known, order: p?.orderNumber, needsHelp: p?.code == "gateway_down"); return }
        guard let t = SignInTrouble(e, google: false) else { return nil }
        self.init(t.fromServer.map(TypeStyle.own) ?? t.words ?? "That did not work. Try again.")
    }
}

/// One payment on its way: the order, the payment company's page, the question whether it is paid, the receipt.
@Observable
final class PayDesk {
    enum Stage: Equatable { case ready, opening, bank(Order, URL), checking }
    private(set) var stage = Stage.ready
    var trouble: PayTrouble?
    var receipt: Order?
    /// The payment company takes long to answer.
    private(set) var isSlow = false
    /// Still open at the payment company: the same page again, never a second order.
    private(set) var page: URL?
    /// The last answer got lost, and nobody knows yet whether an order was made.
    @ObservationIgnored private var unsure: PayFor?
    var isBusy: Bool { stage != .ready }

    /// True: the price or the cart is not as the page shows it, so the page reads it again.
    func pay(_ what: PayFor, _ shop: ShopModel, _ locale: Locale) async -> Bool {
        guard stage == .ready else { return false }
        stage = .opening; trouble = nil; isSlow = false
        let clock = Task { try await Task.sleep(for: .seconds(12)); withAnimation(Motion.quick) { isSlow = true } }; defer { clock.cancel() }
        do {
            if let lost = unsure { let made = try await shop.lostOrder(lost); unsure = nil; if let made, made.status == .paid { finish(made, shop); return false } }
            let s = try await shop.ask { try await $0.order(what, token: $1) }
            guard let page = s.page, page.scheme == "https" else { finish(s.order, shop); return false }
            shop.remember(s.order.id); self.page = page; stage = .bank(s.order, page)
            return false
        } catch {
            stage = .ready
            if Self.isLost(error) {
                // Whether an order was made or not: nobody saw a payment page, so nothing was taken. One that needed no payment may be theirs already.
                if let made = try? await shop.lostOrder(what), made.status == .paid { finish(made, shop); return false }
                unsure = what; trouble = PayTrouble("The payment page did not open. Nothing was taken. Check the connection and try again."); return false
            }
            trouble = PayTrouble(error, locale)
            let code = (error as? APIError)?.problem?.code
            return (error as? APIError)?.status == 409 && code != "payment_opening" || code?.hasPrefix("promo_") == true || code == "plan_not_offered"
        }
    }
    private static func isLost(_ e: any Error) -> Bool { switch e { case APIError.offline, APIError.unreadable: true; case APIError.refused(let s, let p): s >= 500 && p?.code == nil; default: false } }

    /// The payment company sent the student back, or they closed its page. Only our server knows whether it is paid.
    func back(_ shop: ShopModel, by address: URL? = nil) {
        guard case .bank(let o, _) = stage else { return }
        if let address, let till = shop.till { till.bank(o.id, isPaid: address.query()?.contains("paid") == true) }
        stage = .checking
        Task { let now = await shop.settle(o, tries: address == nil ? 2 : 5); finish(now, shop) }
    }
    private func finish(_ o: Order, _ shop: ShopModel) {
        if o.status != .pending { page = nil }
        withAnimation(Motion.settle) { receipt = o; stage = .ready }
        if o.status == .paid { Task { await shop.arrived() } }
    }
    /// The page that is still open there.
    func reopen(_ o: Order) { if let page { receipt = nil; stage = .bank(o, page) } }
    func again() { withAnimation(Motion.quick) { receipt = nil; trouble = nil; page = nil } }
}

extension ShopModel {
    /// Several looks, for the payment company can be slow to say it.
    func settle(_ o: Order, tries: Int) async -> Order {
        var last = o
        for n in 0..<tries {
            if n > 0 { try? await Task.sleep(for: .seconds(2)) }
            if let new = try? await ask({ try await $0.confirm(order: o.id, token: $1) }) { last = new }
            if last.status != .pending { forgetOpen(); break }
        }
        return last
    }
    func lostOrder(_ what: PayFor) async throws -> Order? { try await ask { try await $0.lostOrder(what, now: ServerClock.shared.latest ?? .now, token: $1) } }

    // An order whose payment page was open when the app was closed: it is asked about again.
    private static let place = "open-order"
    func remember(_ id: String) { if till == nil { UserDefaults.standard.set(id, forKey: Self.place) } }
    func forgetOpen() { if till == nil { UserDefaults.standard.removeObject(forKey: Self.place) } }
    /// What became of it, when there is something to say.
    func settleOpen() async -> Order? {
        guard till == nil, isSignedIn, let id = UserDefaults.standard.string(forKey: Self.place) else { return nil }
        do {
            let o = try await ask { try await $0.confirm(order: id, token: $1) }
            guard o.status != .pending else { if o.needsHelp(at: ServerClock.shared.latest ?? .now) { forgetOpen() }; return nil }
            forgetOpen(); if o.status == .paid { await arrived() }
            return o
        } catch { if (error as? APIError)?.status == 404 { forgetOpen() }; return nil }
    }
}
