import Foundation
import Testing
@testable import SpectreloCore

@Suite struct DayTests {
    let day = [Session(id: "a", subject: .physics, minutes: 45, isDone: true), Session(id: "b", subject: .chemistry, minutes: 40), Session(id: "c", subject: .maths, minutes: 5), Session(id: "d", subject: .physics, minutes: 45)]

    @Test func bandsFillTheWholeHeight() {
        let bands = Day.bands(day)
        #expect(bands.map(\.subject) == [.physics, .chemistry, .maths] && bands[0].start == 0 && abs(bands[2].end - 1) < 1e-9)
        #expect(bands[0].lit == 0.5 && bands[1].lit == 0 && bands[2].end - bands[2].start > 0.13)
        #expect(zip(bands, bands.dropFirst()).allSatisfy { $0.end == $1.start })
    }
    @Test func theRunningOneFillsAsItGoes() {
        #expect(Day.bands(day, running: ("b", 0.25))[1].lit == 0.25 && Day.bands(day, running: ("b", 7))[1].lit == 1)
        #expect(Day.bands([]).isEmpty && Day.minutesLeft(day) == 90)
    }
    @Test func manySubjectsStillFit() {
        let bands = Day.bands(Subject.allCases.map { Session(id: $0.rawValue, subject: $0, minutes: 30) })
        #expect(bands.count == 7 && bands.allSatisfy { abs(($0.end - $0.start) - 1.0 / 7) < 1e-9 })
    }
    @Test func theClockSurvivesPausesAndSleep() {
        let t = Date(timeIntervalSince1970: 0)
        var c = StudyClock(Session(id: "b", subject: .physics, minutes: 40), now: t)
        #expect(c.elapsed(at: t + 600) == 600 && c.end(at: t + 600) == t + 2400)
        c.pause(at: t + 600)
        #expect(c.elapsed(at: t + 9999) == 600 && !c.isRunning)
        c.resume(at: t + 9999); c.resume(at: t + 10500)
        #expect(c.elapsed(at: t + 10599) == 1200 && c.isOver(at: t + 99999) && c.part(at: t + 99999) == 1)
    }

    @Test func onlyWhatWasStudiedGoesToTheAccount() throws {
        let t = Date(timeIntervalSince1970: 1_800_000_000), s = Session(id: "b", subject: .physics, minutes: 40, courseID: "k")
        var c = StudyClock(s, now: t)
        #expect(c.studied(at: t + 59) == nil)
        c.pause(at: t + 600); c.resume(at: t + 900)
        let f = try #require(c.studied(at: t + 1500)); #expect(f.minutes == 20 && f.paused == 300 && f.course == "k" && f.start == t && f.end == t + 1500)
        let late = try #require(c.studied(at: t + 90_000)); #expect(late.minutes == 40 && late.end == t + 2700) // forgotten until the next day: it ended when it ended
        #expect(try JSONDecoder().decode(StudyClock.self, from: JSONEncoder().encode(c)) == c)
    }

    @Test func moreTimeCountsFromNowOnceItWasOver() {
        let t = Date(timeIntervalSince1970: 1_800_000_000)
        var c = StudyClock(Session(id: "a", subject: .physics, minutes: 10), now: t)
        c.extend(minutes: 5, at: t + 60); #expect(c.end(at: t + 60) == t + 900)
        #expect(c.isOver(at: t + 2000)); c.extend(minutes: 5, at: t + 2000); #expect(c.end(at: t + 2000) == t + 2300 && !c.isOver(at: t + 2100))
        c.pause(at: t + 2060); c.extend(minutes: 5, at: t + 9000); #expect(!c.isRunning && c.length - c.elapsed(at: t + 9000) == 540)
    }
}

@Suite struct PriceTests {
    @Test func prices() {
        #expect(Money(129_900).text(AppLanguage.arabic.locale).contains("299") && AppLanguage(preferred: ["fr-FR", "bn-BD"]) == .bangla && AppLanguage(preferred: []) == .english)
    }
}

@Test("A code typed on any keyboard, or pasted with a space, becomes six plain digits")
func codeDigits() {
    #expect(Digits.latin("৪৮২৯১৫", atMost: 6) == "482915")
    #expect(Digits.latin("٤٨٢ ٩١٥", atMost: 6) == "482915")
    #expect(Digits.latin("482-915 77", atMost: 6) == "482915")
}
