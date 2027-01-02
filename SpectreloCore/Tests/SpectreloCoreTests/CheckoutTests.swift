import Foundation
@testable import SpectreloCore
import Testing

@Suite struct CheckoutTests {
    private func product(_ more: String, kind: String = "ebook") throws -> Product { try JSONDecoder().decode(Product.self, from: Data(#"{"id":"p","kind":"\#(kind)","title":"p","price":{"minor":10000,"currency":"BDT"}\#(more)}"#.utf8)) }
    private func order(_ more: String) throws -> Order { try JSONDecoder().decode(Order.self, from: Data(#"{"id":"o","number":"N","currency":"BDT","total_minor":100,"lines":[{"title":"a","product_id":"p","price_minor":100}],\#(more)}"#.utf8)) }
    private func pay(_ total: Int = 22_000, code: String? = nil, phone: String? = "01700000000") -> PayFor { PayFor(product: "i-law", plan: nil, months: nil, code: code, phone: phone, total: total) }

    /// The one that matters most: with paying switched off, no order may leave for the real server, a free one neither.
    @Test func nothingIsOrderedOnTheRealServerWhilePayingIsOff() async throws {
        #expect(!Paying.isOn)
        for host in ["https://spectrelo.com/api/v1", "http://localhost:8010/api/v1", "https://made.up.example.com/api/v1"] {
            let api = API(base: URL(string: host)!, transport: { r in Issue.record("sent \(r.url!)"); return (Data(), 500) })
            await #expect(throws: Paying.IsOff.self) { try await api.order(pay(), token: "x") }
            await #expect(throws: Paying.IsOff.self) { try await api.order(pay(0, code: "ALLFREE"), token: "x") }
        }
    }

    @Test func paidOnlyWhenTheServerSaysSo() async throws {
        let till = MadeUpTill(), api = MadeUpShop(language: "en", till: till).api()
        let s = try await api.order(pay(), token: "x"), page = try #require(s.page)
        #expect(s.order.standing == .waiting && s.order.total == 22_000 && !Paying.isReturn(page, order: s.order.id, api: api))
        #expect(try await api.confirm(order: s.order.id, token: "x").standing == .waiting) // coming back alone pays nothing
        till.bank(s.order.id, isPaid: true)
        #expect(try await api.order(s.order.id, token: "x").standing == .waiting) // nor does the bank's page: only asking
        let paid = try await api.confirm(order: s.order.id, token: "x")
        #expect(paid.standing == .paid && paid.isJustPaid() && !paid.mayPayAgain && !paid.asksOnceMore && paid.lines.first?.isForLife == true)
        #expect(try await api.product("i-law", token: "x").isOwned)
        await #expect(throws: APIError.self) { try await api.order(pay(), token: "x") } // never twice
    }

    @Test func aPaymentThatFailedCanBeTriedAgain() async throws {
        let till = MadeUpTill(), api = MadeUpShop(language: "en", till: till).api(), s = try await api.order(pay(), token: "x")
        till.bank(s.order.id, isPaid: false); let o = try await api.confirm(order: s.order.id, token: "x")
        #expect(o.standing == .failed && o.asksOnceMore && o.mayPayAgain && o.needsHelp()); _ = try await api.order(pay(), token: "x")
    }

    @Test func anotherPriceMakesNoOrder() async throws {
        let api = MadeUpShop(language: "en").api()
        do { _ = try await api.order(pay(21_000), token: "x"); Issue.record("ordered") } catch let e as APIError { #expect(e.status == 409 && e.problem?.code == "price_changed" && e.problem?.totalMinor == 22_000) }
        #expect(try await api.orders(token: "x").isEmpty)
    }

    @Test func aCodeThatCoversEverythingNeedsNoBank() async throws {
        let api = MadeUpShop(language: "en").api(), q = try await api.quote("i-law", plan: nil, months: nil, code: "allfree", token: "x")
        #expect(q.total.minor == 0 && q.discount.minor == 22_000 && q.code == "ALLFREE")
        let s = try await api.order(pay(0, code: "ALLFREE", phone: nil), token: "x"); #expect(s.page == nil && s.order.standing == .paid)
        await #expect(throws: APIError.self) { try await api.quote("i-law", plan: nil, months: nil, code: "nothing", token: "x") }
    }

    /// The answer is lost on the way: the order that was made is found, and only that one.
    @Test func aLostAnswerFindsItsOrder() async throws {
        let api = MadeUpShop(language: "en", till: MadeUpTill(isOld: true)).api()
        #expect(try await api.lostOrder(pay(), now: .now, token: "x") == nil) // the old, failed one is not it
        let s = try await api.order(pay(), token: "x")
        #expect(try await api.lostOrder(pay(), now: .now, token: "x")?.id == s.order.id)
        #expect(try await api.lostOrder(pay(), now: .now.addingTimeInterval(600), token: "x") == nil)
        #expect(try await api.lostOrder(PayFor(product: "i-lines", plan: nil, months: nil, code: nil, phone: nil, total: 12_000), now: .now, token: "x") == nil)
    }

    @Test func theCart() async throws {
        let till = MadeUpTill(), api = MadeUpShop(language: "en", till: till).api()
        #expect(try await api.cart(token: "x").items.isEmpty)
        var c = try await api.putInCart(["i-law", "i-set", "i-lines", "i-waves", "gone"], token: "x")
        #expect(c.items.map(\.id) == ["i-law", "i-set", "i-lines"] && c.skipped.map(\.why) == [.already_owned, .not_for_sale] && c.doubles.map(\.id) == ["i-lines"] && c.total().minor == 82_000)
        c = try await api.takeFromCart("i-lines", token: "x"); #expect(c.doubles.isEmpty && c.total().minor == 70_000)
        let q = try await api.quote(cart: ["i-law", "i-set"], code: "WELCOME10", token: "x"); #expect(q.total.minor == 63_000 && q.off["i-law"] == 2_200)
        let s = try await api.order(PayFor(cart: c.payable.map { .init($0.id, $0.product.price().minor) }, code: "WELCOME10", phone: "01700000000", total: 63_000), token: "x")
        till.bank(s.order.id, isPaid: true); #expect(try await api.confirm(order: s.order.id, token: "x").kept.count == 2)
        #expect(try await api.cart(token: "x").items.isEmpty)
    }

    @Test func whatIsAskedForStandsInTheOrder() throws {
        let b = PayFor(product: "p", plan: .month, months: 4, code: nil, phone: "+8801700000000", total: 9).body
        #expect(b["product_id"] as? String == "p" && b["plan"] as? String == "month" && b["months"] as? Int == 4 && b["expected_minor"] as? Int == 9 && b["code"] == nil && b["items"] == nil)
        let c = PayFor(cart: [.init("a", 1), .init("b", 2)], code: "X", phone: nil, total: 3).body
        #expect(c["product_id"] == nil && (c["items"] as? [[String: any Sendable]])?.count == 2 && c["plan"] == nil && c["months"] == nil)
    }

    @Test func theWayOfPaying() throws {
        #expect(try product("").plan() == nil)
        let both = try product(#","billing":"both","monthly_price":3000"#, kind: "batch")
        #expect(both.plan() == .whole && both.plan(.month) == .month && both.listed(.month).minor == 3000 && both.listed(.whole).minor == 10_000 && both.fitsCart)
        let month = #","month":{"state":"due","can_pay":true}"#
        #expect(try product(#","billing":"both","monthly_price":3000"# + month, kind: "batch").plan() == .month)
        let gone = try product(#","billing":"both","monthly_price":3000,"buyable":false,"owned":true"# + month, kind: "batch")
        #expect(gone.onlyGoesOn && gone.plan(.whole) == .month && gone.canPay && !gone.fitsCart)
        let long = try product(#","billing":"monthly","monthly_price":3000,"lengths":[{"months":1,"price_minor":3000,"normal_minor":3000,"until":"2027-01-29T17:59:59+00:00"},{"months":4,"price_minor":10000,"normal_minor":12000,"until":"2027-04-29T17:59:59+00:00"}]"#, kind: "batch")
        #expect(long.plan(.whole) == .month && long.listed(.month, months: 4).minor == 10_000 && long.listed(.month).minor == 3000 && long.lengths[1].ends != nil && !long.fitsCart)
        #expect(try !product(#","owned":true"#).canPay && !product(#","enroll_open":false"#).canPay && !product(#","seats":{"full":true}"#).canPay && product(#","opens_as_admin":true"#).canPay)
    }

    @Test func whenPayingAgainIsOffered() throws {
        #expect(try order(#""status":"failed","gateway":"eps""#).mayPayAgain)
        let late = try order(#""status":"cancelled","gateway":"eps","paid_late":"waiting""#); #expect(late.standing == .lateWaiting && !late.mayPayAgain && !late.asksOnceMore)
        #expect(try order(#""status":"failed","paid_late":"settled""#).standing == .lateSettled)
        let hand = try order(#""status":"cancelled","by_hand":true"#); #expect(hand.standing == .writtenByMistake && !hand.mayPayAgain)
        #expect(try !order(#""status":"pending","created_at":"2026-12-29T10:00:00+00:00""#).needsHelp(at: serverDate("2026-12-29T10:05:00+00:00")!) && order(#""status":"pending","created_at":"2026-12-29T10:00:00+00:00""#).needsHelp(at: serverDate("2026-12-29T10:11:00+00:00")!))
        #expect(try !order(#""status":"paid","paid_at":"2026-12-29T10:00:00+00:00""#).isJustPaid(at: serverDate("2026-12-29T10:31:00+00:00")!))
    }

    @Test func theWayBackFromTheBank() {
        let api = API(transport: { _ in (Data(), 500) })
        func back(_ s: String) -> Bool { Paying.isReturn(URL(string: s), order: "abc", api: api) }
        #expect(back("https://spectrelo.com/payment-return/abc") && back("https://spectrelo.com/payment-return/abc?x=1") && back("https://spectrelo.com/orders/abc?back=1"))
        #expect(!back("https://spectrelo.com/payment-return/other") && !back("http://spectrelo.com/payment-return/abc") && !back("https://spectrelo.com.example.com/payment-return/abc") && !back("https://bank.example.com/payment-return/abc") && !back("https://bank.example.com/?to=spectrelo.com/payment-return/abc"))
    }

    @Test func aMobileNumber() {
        for good in ["01700000000", "+8801700000000", "8801700000000", "01700-000 000", "1700000000", "+971501234567"] { #expect(Paying.isPhone(good), "\(good)") }
        for bad in ["", "0170000000", "01200000000", "+0123456789", "abc", "017000000001"] { #expect(!Paying.isPhone(bad), "\(bad)") }
    }

    @Test func aBatchThatHasNotOpened() async throws {
        let api = MadeUpShop(language: "en", hasNext: true).api(), p = try await api.product("i-next", token: "x")
        #expect(!p.isEnrollingOpen && !p.isPreregistered && !p.canPay); #expect(try await api.preregister("i-next", token: "x").isPreregistered); #expect(try await api.product("i-next", token: "x").isPreregistered)
        await #expect(throws: APIError.self) { try await api.preregister("i-batch", token: "x") }
    }

    @Test func purchasesFromBefore() async throws {
        let api = MadeUpShop(language: "en", till: MadeUpTill(isOld: true)).api(), all = try await api.orders(token: "x")
        #expect(all.map(\.standing) == [.failed, .paid] && !all[1].isJustPaid() && all[1].code == "WELCOME10" && all[1].total == 12_600)
        #expect(try await api.given(token: "x").map(\.product) == ["i-theme"]); #expect(try await !api.invoice("o-old-1", token: "x").isEmpty); #expect(try await api.paymentHelp() != nil)
    }
}
