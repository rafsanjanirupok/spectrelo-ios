import Foundation
import Testing
@testable import SpectreloCore

@Suite struct SettingsTests {
    var user: User { var u = User(id: "1", displayName: "Nadia", email: "n@example.com", emailVerified: true); u.dailyGoal = 60; u.locale = "en"; u.look = .init(theme: "paper", font: "serif"); return u }
    func json(_ u: Unsent) throws -> [String: Any] { try #require(JSONSerialization.jsonObject(with: JSONSerialization.data(withJSONObject: u.body)) as? [String: Any]) }

    @Test func aChangeShowsAtOnceAndGoesOutUnderTheServersName() throws {
        var wait = Unsent(); wait.change(.goal, to: .number(90), server: user)
        #expect(wait.shown(on: user).dailyGoal == 90 && user.dailyGoal == 60)
        #expect(try json(wait) as? [String: Int] == ["daily_goal_minutes": 90])
        var look = user.look!; look.theme = "dark"; wait.change(.look, to: .look(look), server: user)
        let sent = try #require(json(wait)["appearance"] as? [String: Any])
        // The website's reading style is sent back as it was.
        #expect(sent["theme"] as? String == "dark" && sent["font"] as? String == "serif" && sent["text_size"] as? String == "default" && sent["high_contrast"] as? Bool == false)
    }
    @Test func madeOfflineItGoesOutLater() throws {
        var wait = Unsent(); wait.change(.goal, to: .number(90), server: user); wait.change(.morningEmail, to: .flag(true), server: user)
        let kept = try JSONDecoder().decode(Unsent.self, from: JSONEncoder().encode(wait)) // the app was closed meanwhile
        #expect(kept == wait)
        var later = kept, server = user; server.weekStart = 6 // something else changed on the website
        later.settle(with: server); #expect(later == kept && later.shown(on: server).weekStart == 6 && later.shown(on: server).dailyGoal == 90)
    }
    @Test func aNewerChoiceOnTheWebsiteWins() {
        var wait = Unsent(); wait.change(.goal, to: .number(90), server: user)
        var server = user; server.dailyGoal = 120; wait.settle(with: server)
        #expect(wait.isEmpty && wait.shown(on: server).dailyGoal == 120)
    }
    @Test func aSecondChoiceWhileTheFirstIsOnItsWayIsNotLost() {
        var wait = Unsent(); wait.change(.goal, to: .number(90), server: user)
        let sent = wait; wait.change(.goal, to: .number(60), server: user) // back again before the answer
        var server = user; server.dailyGoal = 90; wait.forget(sent, server: server)
        #expect(wait.shown(on: server).dailyGoal == 60 && !wait.isEmpty)
        wait.settle(with: server); #expect(!wait.isEmpty)
        wait.forget(wait, server: user); #expect(wait.isEmpty)
    }
    /// Both ways: changed here, seen there; changed there, seen here. The server is a small one kept in the test.
    @Test func bothWays() async throws {
        final class Server: @unchecked Sendable { var goal = 60 }
        let there = Server()
        let api = API { r in
            if r.httpMethod == "PATCH" { there.goal = (try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Int])["daily_goal_minutes"]! }
            return (Data(#"{"data":{"id":"1","display_name":"Nadia","email":"n@example.com","email_verified":true,"daily_goal_minutes":\#(there.goal),"locked_themes":["vice"]}}"#.utf8), 200)
        }
        var here = try await api.me(token: "t"), wait = Unsent()
        wait.change(.goal, to: .number(90), server: here); here = try await api.save(wait, token: "t"); wait.forget(wait, server: here)
        #expect(there.goal == 90 && here.dailyGoal == 90 && wait.isEmpty && here.lockedThemes == ["vice"])
        there.goal = 45; here = try await api.me(token: "t"); wait.settle(with: here)
        #expect(wait.shown(on: here).dailyGoal == 45)
    }
    @Test func signingOutForgetsWhatWaits() async throws {
        let place = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), keeper = AccountKeeper(api: API { _ in (Data(), 204) }, vault: MemoryVault(["token": "abc"]), folder: place)
        var wait = Unsent(); wait.change(.goal, to: .number(90), server: user); keeper.keep(wait); #expect(keeper.unsent() == wait)
        await keeper.signOut(); #expect(keeper.unsent().isEmpty)
    }
    @Test func readsDevicesAndTheAIChoice() async throws {
        let d = try await API { r in #expect(r.url!.path().hasSuffix("/devices")); return (Data(#"{"data":[{"id":"a","kind":"app","device":"Spectrelo app on iPhone","ip_address":null,"last_active_at":"2026-12-29T04:00:00+00:00","current":true}]}"#.utf8), 200) }.devices(token: "t")
        #expect(d.count == 1 && d[0].current && d[0].lastActive != nil)
        let a = try await API { r in
            let b = try JSONSerialization.jsonObject(with: r.httpBody!) as! [String: Any]; #expect(b["consent"] as? Bool == true && b["backup"] as? Bool == false)
            return (Data(#"{"available":true,"enabled":true,"auto_needs_backup":false,"backup_providers":[],"providers":[{"key":"x","label":"X","trains_on_data":"no","router":false}]}"#.utf8), 200)
        }.setAI(true, token: "t")
        #expect(a.enabled && a.providers[0].label == "X" && a.providers[0].isPrivate)
    }
}
