import Foundation
import Testing
@testable import SpectreloCore

struct ClassRepTests {
    private func room() async throws -> (API, String) {
        let api = MadeUpClasses(language: "en").api(language: "en")
        var d = ClassDetails(); d.name = "Test class"
        return (api, try await api.start(class: d, token: "x").id)
    }
    @Test func aFounderIsClassRep() async throws {
        let (api, id) = try await room(), r = try await api.room(id, token: "x")
        #expect(r.isRep && r.code != nil && r.waiting == 1 && r.reports == 1); #expect(try await api.classes(token: "x").contains { $0.id == id })
        #expect(try await api.newCode(of: id, token: "x").code != r.code)
        var d = ClassDetails(r); d.name = "Another name"; d.takesFiles = true
        let new = try await api.change(class: id, to: d, token: "x"); #expect(new.name == "Another name" && new.takesFiles)
        await #expect(throws: APIError.self) { try await api.leave(space: id, token: "x") }
        try await api.close(class: id, token: "x"); #expect(try await api.classes(token: "x").contains { $0.id == id } == false)
    }
    @Test func invitesWithTheWebsitesOwnAddress() {
        #expect(ClassInvite.link("AB-12").absoluteString == "https://spectrelo.com/invite?code=AB-12"); #expect(InviteCode.find(in: ClassInvite.link("AB12").absoluteString) == "AB12")
    }
    @Test func writesNoticesAndSeesWhoRead() async throws {
        let (api, id) = try await room()
        var d = NoticeDraft(); #expect(!d.isReady); d.title = "Lab"; d.body = "Bring a ruler"; d.level = .pinned; #expect(d.isReady)
        let n = try await api.post(d, in: id, token: "x"); #expect(n.isMine && n.audience == 3 && n.reads == 1)
        #expect(try await api.readers(of: n.id, in: id, token: "x").filter { $0.read == nil }.count == 2)
        #expect(try await api.nudge(notice: n.id, in: id, token: "x").unread == 2); await #expect(throws: APIError.self) { _ = try await api.nudge(notice: n.id, in: id, token: "x") }
        d.body = "Bring two"; let changed = try await api.change(notice: n.id, to: d, in: id, token: "x"); #expect(changed.versions.first?.body == "Bring a ruler" && changed.id == n.id)
        try await api.remove(notice: n.id, in: id, token: "x"); #expect(try await api.notices(in: id, token: "x").isEmpty)
    }
    @Test func pollsNeedTwoDifferentChoices() async throws {
        let (api, id) = try await room()
        var d = PollDraft(); d.question = "When?"; d.options = ["Sunday", " sunday", ""]; #expect(!d.isReady && d.hasTwins); d.options = ["Sunday", "Monday", ""]; #expect(d.isReady)
        let p = try await api.start(poll: d, in: id, token: "x"); #expect(p.mayManage && p.options.count == 2)
        #expect(try await api.close(poll: p.id, in: id, token: "x").isClosed); try await api.remove(poll: p.id, in: id, token: "x"); #expect(try await api.polls(in: id, token: "x").isEmpty)
    }
    @Test func theWeekAndItsChanges() async throws {
        let (api, id) = try await room(), today = DayClock(.current).date(.now)
        var s = RoutineSlot(weekday: PlanDate.weekday(today)); s.title = "Waves"; #expect(s.isReady); s.link = "meet.example.org/a"; #expect(s.address == "https://meet.example.org/a")
        s = try await api.save(slot: s, in: id, token: "x"); #expect(s.id != nil)
        var hours = try await api.routine(of: id, token: "x"); #expect(hours.count == 2 && hours[0].slot == s.id)
        var c = RoutineChange(.moved, of: hours[0]); c.newDay = PlanDate.adding(1, to: today); try await api.save(change: c, in: id, token: "x")
        hours = try await api.routine(of: id, token: "x"); #expect(hours.contains { $0.state == .moved_away } && hours.contains { $0.state == .moved_here && $0.day == c.newDay })
        try await api.undo(change: hours.first { $0.state == .moved_away }!.change!, in: id, token: "x"); #expect(try await api.routine(of: id, token: "x").allSatisfy { $0.state == .normal })
        var x = RoutineChange(extra: today); #expect(!x.isReady); x.title = "More waves"; try await api.save(change: x, in: id, token: "x"); #expect(try await api.routine(of: id, token: "x").contains { $0.state == .extra })
        try await api.remove(slot: s.id!, in: id, token: "x"); #expect(try await api.slots(of: id, token: "x").isEmpty)
    }
    @Test func takesAttendance() async throws {
        let (api, id) = try await room(), people = try await api.people(in: id, token: "x")
        var d = RollDraft(day: "2026-12-30", people: people); #expect(!d.isReady && d.count(.present) == 4); d.title = "Waves"; d.marks["p3"] = .late
        let s = try await api.save(roll: d, in: id, token: "x"); #expect(s.marks["p3"] == .late && s.counts[.present] == 3)
        await #expect(throws: APIError.self) { _ = try await api.save(roll: d, in: id, token: "x") } // not the same class twice
        var again = RollDraft(try await api.rollSheet(s.id, in: id, token: "x")); again.marks["me"] = .absent; _ = try await api.save(roll: again, in: id, token: "x")
        #expect(try await api.rollSheets(in: id, token: "x").sheets.count == 1); #expect(try await api.attendance(in: id, token: "x").percent == 0)
        #expect(try await api.rollTable(of: id, token: "x").count > 20)
    }
    @Test func filesReportsAndLists() async throws {
        let (api, id) = try await room()
        #expect(try await api.files(in: id, token: "x").first?.isWaiting == true); try await api.approve(file: "f3", in: id, token: "x"); #expect(try await api.files(in: id, token: "x").first?.isWaiting == false)
        let f = UploadForm.File(field: "file", name: "a.txt", type: "text/plain", source: .data(Data("a".utf8)))
        #expect(try await api.share(f, title: "Mine", label: "", in: id, token: "x") { _ in }.isMine)
        let r = try await api.reports(in: id, token: "x"); #expect(r.first?.question == "q1" && r.first?.count == 2); try await api.settle(report: "r1", removes: false, in: id, token: "x"); #expect(try await api.reports(in: id, token: "x").isEmpty)
        try await api.share(chaptersOf: "o1", in: id, token: "x"); let l = try await api.chapterLists(in: id, token: "x"); #expect(l.first?.isMine == true && l.first?.check == nil)
        try await api.set(checked: true, chapters: l[0].id, in: id, token: "x"); #expect(try await api.chapterLists(in: id, token: "x").first?.check != nil)
        try await api.set(rep: true, person: "p3", in: id, token: "x"); #expect(try await api.people(in: id, token: "x").filter { $0.role == .rep }.count == 2)
    }
}
