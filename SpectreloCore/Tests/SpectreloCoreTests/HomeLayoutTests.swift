import Foundation
import Testing
@testable import SpectreloCore

/// The website's own cases (`features/today/layout.test.ts`), then what only the app must hold.
@Suite struct HomeLayoutTests {
    let usual = HomeLayout(), all = HomeSection.allCases
    func user(_ home: String, admin: String = "null") throws -> User {
        try JSONDecoder().decode(User.self, from: Data(#"{"id":"1","display_name":"Nadia","email":"n@example.com","email_verified":true,"home_layout":\#(home),"home_default":\#(admin)}"#.utf8))
    }

    @Test func theUsualOrderWithoutAnAdminsOrOnesOwn() {
        #expect(all.map(\.rawValue) == ["motivation", "glance", "today", "next", "announcements", "classes", "reading", "courses", "start"])
        #expect(HomeLayout.usual(admin: nil) == usual && HomeLayout.resolve(own: nil, admin: nil) == usual)
    }
    @Test func onesOwnBeforeTheAdmins() {
        let admin = usual.moving(.courses, to: 0)
        #expect(HomeLayout.resolve(own: nil, admin: admin).order[0] == .courses)
        #expect(HomeLayout.resolve(own: usual.moving(.today, to: 0), admin: admin).order[0] == .today)
    }
    @Test func aSectionAddedLaterGoesWhereTheDefaultHasIt() {
        let own = HomeLayout(order: all.filter { $0 != .next }.reversed(), hidden: [.reading])
        let l = HomeLayout.resolve(own: own, admin: nil)
        #expect(l.order.count == all.count && l.order[l.order.firstIndex(of: .today)! + 1] == .next && l.hidden == [.reading])
        #expect(HomeLayout.resolve(own: own, admin: HomeLayout(hidden: [.next])).hidden == [.reading, .next])
        #expect(HomeLayout.resolve(own: HomeLayout(order: Array(all.dropFirst())), admin: nil).order[0] == .motivation)
    }
    @Test func unknownNamesAndDoublesAreLeftOut() throws {
        let names = (["today", "old", "today"] + all.map(\.rawValue)).map { "\"\($0)\"" }.joined(separator: ",")
        #expect(try user(#"{"order":[\#(names)],"hidden":["old","start"]}"#).homeShown == HomeLayout(order: usual.moving(.today, to: 0).order, hidden: [.start]))
    }
    @Test(arguments: ["null", #""x""#, "4", "[]", "{}", #"{"order":[]}"#, #"{"order":["old"]}"#, #"{"order":null,"hidden":3}"#, #"{"order":[4,null]}"#])
    func unreadableIsTheDefaultNeverAnEmptyPage(_ bad: String) throws {
        #expect(try user(bad).homeShown == usual); #expect(try user("null", admin: bad).homeUsual == usual)
    }
    @Test func movesHidesShowsAndKeepsEverySection() {
        #expect(usual.moving(.start, to: 0).order == [.start] + all.dropLast())
        #expect(usual.moving(.motivation, to: 99).order.last == .motivation)
        let off = usual.showing(.today, false).showing(.today, false)
        #expect(off.hidden == [.today] && off.showing(.today, true).isSame(as: usual))
    }
    @Test func aNewStudentStartsRightAfterTheGlance() { #expect(Array(usual.forNewStudent.order.prefix(4)) == [.motivation, .glance, .start, .today]) }

    // MARK: The app and the website, one order

    /// Classes and courses are not in the app yet. A student who placed them on the website finds them there again.
    @Test func whatTheAppCannotShowKeepsItsPlaceWhenTheAppSaves() async throws {
        final class Server: @unchecked Sendable { var home: Any = ["order": ["courses", "today", "classes", "glance", "motivation", "next", "announcements", "reading", "start"], "hidden": ["classes", "start"]] }
        let there = Server()
        let api = API { r in
            if r.httpMethod == "PATCH" { there.home = (try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any])["home_layout"]! }
            return (try JSONSerialization.data(withJSONObject: ["data": ["id": "1", "display_name": "Nadia", "email": "n@example.com", "email_verified": true, "home_layout": there.home]]), 200)
        }
        var here = try await api.me(token: "t"), wait = Unsent()
        #expect(here.homeShown.order.first == .courses && here.homeShown.hidden == [.classes, .start])

        // Changed in the app, without internet, and the app closed meanwhile.
        wait.change(.home, to: .home(here.homeShown.moving(.reading, to: 1).showing(.glance, false)), server: here)
        wait = try JSONDecoder().decode(Unsent.self, from: JSONEncoder().encode(wait))
        #expect(wait.shown(on: here).homeShown.order[1] == .reading)
        here = try await api.save(wait, token: "t"); wait.forget(wait, server: here); #expect(wait.isEmpty)
        let sent = there.home as! [String: [String]]
        #expect(sent["order"] == ["courses", "reading", "today", "classes", "glance", "motivation", "next", "announcements", "start"])
        #expect(sent["hidden"] == ["classes", "start", "glance"])

        // Changed on the website: the app has it at the next look, over a choice still waiting here.
        wait.change(.home, to: .home(HomeLayout()), server: here)
        there.home = ["order": ["start"], "hidden": []]; here = try await api.me(token: "t"); wait.settle(with: here)
        #expect(wait.isEmpty && here.homeShown.order.contains(.classes) && here.homeShown.order.count == 9)

        // Back to the usual order is "nothing of my own", so a later change by the admin is followed.
        wait.change(.home, to: .nothing, server: here); #expect(wait.shown(on: here).home == nil)
        here = try await api.save(wait, token: "t"); #expect(there.home is NSNull && here.home == nil && here.homeShown == HomeLayout())
    }
    @Test func theKeptAccountRemembersIt() throws {
        var u = try user("null", admin: #"{"order":["today"]}"#); u.home = HomeLayout().showing(.start, false)
        let back = try JSONDecoder().decode(User.self, from: JSONEncoder().encode(u)); #expect(back == u && back.homeShown.hidden == [.start])
    }
}
