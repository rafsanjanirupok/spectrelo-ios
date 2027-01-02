import Foundation
@testable import SpectreloCore
import Testing

@Suite struct ShopTests {
    private func list(_ json: String) throws -> ShopList { try JSONDecoder().decode(ShopList.self, from: Data(json.utf8)) }
    private func row(_ id: String, _ kind: String = "ebook", _ more: String = "") -> String { #"{"id":"\#(id)","kind":"\#(kind)","title":"\#(id)","price":{"minor":10000,"currency":"BDT"}\#(more)}"# }

    @Test func theShopStandsAsOnTheWebsite() async throws {
        let l = try await MadeUpShop(language: "en").api().shop(token: "x"), s = l.shelves()
        #expect(s.groups.map(\.group) == [.courses, .books, .animated, .practice, .themes] && l.groups == Product.Group.allCases)
        #expect(s.had.map(\.id) == ["i-waves"] && !s.groups.flatMap(\.products).contains { $0.id == "i-waves" })
        #expect(l.why == .goes && l.forYou.map(\.id) == ["i-set", "i-moving", "i-lines", "i-bonding"] && l.levels == [.hsc, .admission])
        #expect(l.skipped == 1) // a kind made after this app takes nothing else away
        #expect(l.shelves(only: .books, level: .hsc).groups.map { $0.products.map(\.id) } == [["i-set", "i-lines", "i-bonding"]])
        #expect(l.search("contract").map(\.id) == ["i-law"] && l.search("  ").isEmpty)
    }

    @Test func aClosedShopIsEmptyAndNoFault() async throws {
        let l = try await MadeUpShop(language: "en", isEmpty: true).api().shop(token: "x")
        #expect(l.products.isEmpty && !l.isPersonal && l.shelves().groups.isEmpty && l.why == nil)
    }

    @Test func moneyIsHundredths() {
        let en = AppLanguage.english.locale
        #expect(Money(129_900).text(en) == "৳1,299" && Money(12_750).text(en) == "৳127.50" && Money(129_900).text(AppLanguage.bangla.locale) == "৳১,২৯৯")
        #expect(Money(410, "USD").text(en) == "$4.10")
    }

    @Test func theDiscountEndsByTheServersClock() throws {
        // The server says it is 2020: thirty minutes are left there, so thirty minutes are left here.
        let p = try list(#"{"data":[\#(row("a", "ebook", #","offer":{"normal_minor":20000,"percent":50,"off_minor":10000,"name":"limited","ends_at":"2020-01-01T10:30:00+00:00","now":"2020-01-01T10:00:00.000Z"}"#))]}"#).products[0]
        let left = try #require(p.offer?.ends).timeIntervalSinceNow
        #expect(left > 1790 && left <= 1800 && p.price().minor == 10_000 && p.discount()?.percent == 50)
        let after = Date.now.addingTimeInterval(1801)
        #expect(p.price(at: after).minor == 20_000 && p.discount(at: after) == nil)
    }

    @Test func aMonthlyBatchShowsNoWholePriceAndNoDiscount() throws {
        let p = try list(#"{"data":[\#(row("a", "batch", #","billing":"monthly","monthly_price":39900,"offer":{"normal_minor":20000,"percent":50,"off_minor":10000,"name":null,"ends_at":null,"now":"2020-01-01T10:00:00.000Z"}"#))]}"#).products[0]
        #expect(p.isMonthlyOnly && p.perMonth?.minor == 39_900 && p.discount() == nil && p.group == .courses)
    }

    /// Every field a signed-in account gets (StoreController::present), an admin's too: nothing may be lost on the way.
    @Test func theAnswerForASignedInAccountIsReadWhole() throws {
        func full(_ id: String, _ kind: String, _ own: String) -> String {
            #"{"billing":null,"monthly_price":null,"lengths":null,"month":null,"id":"\#(id)","slug":"\#(id)-name","kind":"\#(kind)","target_id":"t-\#(id)","title":"\#(id)","description":null,"price":{"minor":7900,"currency":"BDT"},"offer":null,"access_days":null,"shown":{"currency":"USD","minor":65,"rate":0.0082},"starts_at":null,"ends_at":null,"seats":null,"stage":null,"enroll_opens_at":null,"end_label":null,"preregistered":false,"enroll_open":true,"teacher":null,"lesson_count":null,"format":"pdf","level":"hsc","cover_url":"/store/products/\#(id)/cover","buyable":true,"payments_open":true,"gateway":"eps","last_phone":null,"items":null,\#(own)}"#
        }
        let free = #""had":false,"owned":false,"opens_as_admin":true,"owned_until":null,"included_in":null,"mine":null,"inside":false"#
        let rows = [full("a", "ebook", free), full("b", "ebook_folder", free.replacing("\"mine\":null", with: "\"mine\":{\"n\":3,\"of\":27}")), full("c", "theme", free), full("d", "ebook", free.replacing("\"inside\":false", with: "\"inside\":true")),
                    full("e", "ebook", #""had":false,"owned":true,"opens_as_admin":false,"owned_until":"2027-06-30T17:59:59+00:00","included_in":{"id":"f","title":"f","kind":"batch"},"mine":{"n":1,"of":1},"inside":false"#),
                    full("f", "batch", #""had":false,"owned":true,"opens_as_admin":false,"owned_until":"2027-01-29T17:59:59+00:00","included_in":null,"mine":{"n":1,"of":1},"inside":false"#)
                        .replacing("\"month\":null", with: #""month":{"state":"due","can_pay":true,"due_at":"2027-01-29T17:59:59+00:00","pauses_at":"2027-02-02T17:59:59+00:00","released_at":"2027-02-09T17:59:59+00:00","lengths":true}"#)
                        .replacing("\"seats\":null", with: #""seats":{"few":4}"#).replacing("\"billing\":null,\"monthly_price\":null,\"lengths\":null", with: #""billing":"monthly","monthly_price":40000,"lengths":[{"months":4,"price_minor":100000,"normal_minor":160000,"until":"2027-04-29T17:59:59+00:00"}]"#)]
        for mine in [#"{"level":"hsc","for_you":{"why":"level","ids":["b","a"]}}"#, #"{"level":null,"for_you":null}"#] {
            let l = try list(#"{"data":[\#(rows.joined(separator: ","))],"shop":\#(mine)}"#), s = l.shelves()
            #expect(l.products.count == rows.count && l.skipped == 0 && l.isPersonal)
            #expect(s.groups.flatMap(\.products).map(\.id) == ["a", "b", "d", "c"] && s.had.map(\.id) == ["e", "f"]) // what an admin may open is still offered
            let f = try #require(l.products.last)
            #expect(f.month?.state == .due && f.month?.canPay == true && f.lengths.first?.months == 4 && f.seats == Product.Seats(isFull: false, capacity: nil, left: 4, isFew: true) && l.products[4].givenBy != nil && l.products[1].price().minor == 7_900)
        }
    }

    @Test func whatIsTheirsIsNeverOfferedAgain() throws {
        let l = try list(#"{"data":[\#(row("own", "ebook", #","owned":true"#)),\#(row("all", "ebook_folder", #","mine":{"n":3,"of":3}"#)),\#(row("some", "ebook_folder", #","mine":{"n":1,"of":3}"#))],"shop":{"level":null,"for_you":null}}"#)
        #expect(l.shelves().had.map(\.id) == ["own", "all"] && l.shelves().groups.flatMap(\.products).map(\.id) == ["some"])
    }

    @Test func aStrangeFieldCostsOnlyItself() throws {
        let p = try list(#"{"data":[\#(row("a", "ebook", #","offer":"soon","seats":7,"lengths":{"x":1},"holders":"many","access_days":30,"details":[]"#))]}"#).products
        #expect(p.count == 1 && p[0].offer == nil && p[0].seats == nil && p[0].lengths.isEmpty && p[0].days == 30)
    }

    @Test func aGuestsAnimatedBooksGoByNumber() throws {
        let l = try list(#"{"data":[\#(["অধ্যায় ১০", "অধ্যায় ২", "১ম পত্র"].map { row($0, "ebook", #","format":"animated""#) }.joined(separator: ","))]}"#)
        #expect(l.shelves().groups[0].products.map(\.id) == ["১ম পত্র", "অধ্যায় ২", "অধ্যায় ১০"])
    }

    @Test func onePaperOneLine() async throws {
        let p = try await MadeUpShop(language: "bn").api().product("i-batch", token: "x"), d = try #require(p.details), l = d.papers(inBangla: true)
        #expect(l.count == 2 && l[0].mcq == 600 && l[0].books == 10 && l[0].pages == 420 && d.others.map(\.kind) == ["course", "practice_set"] && d.marking?.sets == 4 && p.paysBothWays)
        #expect(d.questions.count == 1 && d.schedule[0].starts != nil)
        await #expect(throws: APIError.self) { try await MadeUpShop(language: "bn").api().product("gone", token: "x") }
    }
    @Test func aGuestAsksThePublicShop() async throws {
        let api = API(base: URL(string: "https://made.up/api/v1")!, language: "en", transport: { r in
            #expect(r.url!.path() == "/api/v1/store/public/products" && r.value(forHTTPHeaderField: "Authorization") == nil); return (Data(#"{"data":[]}"#.utf8), 200) })
        #expect(try await api.shop(token: nil).products.isEmpty)
    }
}
