import Foundation
import Testing
@testable import SpectreloCore

@Suite struct EnrollmentTests {
    @Test func aNewStudentHasNone() async throws {
        #expect(try await api(200, Data(#"{"data":null}"#.utf8)).enrollment(token: "t") == nil)
    }

    @Test func readsWhatWasSavedAndIgnoresTheRest() async throws {
        let json = #"{"data":{"country_code":"BD","institution_id":"u1","custom_institution_name":null,"study_type":"college","programme":"Science","year":2,"term_label":null,"academic_year_start_month":7,"institution":{"id":"u1","name":"A College","acronyms":[],"city":null,"country_code":"BD","country_name":"Bangladesh","status":"verified"},"study_profile":{"wording":null}}}"#
        let e = try #require(try await api(200, Data(json.utf8)).enrollment(token: "t"))
        #expect(e.type == .college && e.country == "BD" && e.programme == "Science" && e.year == 2 && e.term == "" && e.institution?.name == "A College")
        #expect(try await api(200, Data(#"{"data":{"study_type":"new_level"}}"#.utf8)).enrollment(token: "t")?.type == nil)
    }

    @Test func savesEmptyAsNullAndTheYear() async throws {
        var e = Enrollment(); e.type = .college; e.country = "BD"; e.programme = "  "; e.institution = Institution(id: "u1", name: "A"); e.year = 2
        _ = try await api(200, Data(#"{"data":{}}"#.utf8), seen: { r in
            let b = body(r)
            #expect(r.httpMethod == "PUT" && r.url?.path() == "/api/v1/enrollment" && r.value(forHTTPHeaderField: "Authorization") == "Bearer t")
            #expect(b["study_type"] as? String == "college" && b["programme"] is NSNull && b["institution_id"] as? String == "u1" && b["year"] as? Int == 2)
        }).save(e, token: "t")
    }

    @Test func aSchoolPupilSendsNoInstitutionAndNoLevelMeansOther() {
        var e = Enrollment(); e.institution = Institution(id: "u1", name: "A")
        #expect(e.body["study_type"] as? String == "other" && e.body["institution_id"] as? String == "u1")
        e.type = .school
        #expect(e.body["institution_id"] is NSNull)
        e.type = .own
        e.year = 3; #expect(e.body["study_type"] as? String == "self" && e.body["year"] is NSNull)
    }

    @Test func searchesWithWordsInTheAddress() async throws {
        _ = try await api(200, Data(#"{"data":[]}"#.utf8), seen: { r in
            let q = URLComponents(url: r.url!, resolvingAgainstBaseURL: false)!.queryItems!
            #expect(r.url!.path() == "/api/v1/institutions" && q.contains(.init(name: "q", value: "ঢাকা & co+")) && q.contains(.init(name: "country", value: "BD")))
            #expect(!r.url!.absoluteString.contains("+"), "a plus sign would arrive as a space")
        }).institutions("ঢাকা & co+", country: "BD", token: "t")
        _ = try await api(200, Data(#"{"data":[]}"#.utf8), seen: { #expect(!$0.url!.absoluteString.contains("country")) }).institutions("", country: nil, token: "t")
    }

    @Test func finishingTellsTheGoalOnlyWhenChosen() async throws {
        let me = try fixture("me")
        let user = try await api(200, me, seen: { #expect(body($0)["daily_goal_minutes"] as? Int == 90 && body($0)["onboarding_completed"] as? Bool == true && $0.httpMethod == "PATCH") }).finishSetup(goal: 90, token: "t")
        #expect(user.onboardingCompleted == true && user.dailyGoal == 60)
        _ = try await api(200, me, seen: { #expect(body($0)["daily_goal_minutes"] == nil) }).finishSetup(goal: nil, token: "t")
    }

    @Test func countriesInTheStudentsLanguage() {
        #expect(Country.codes.count == Set(Country.codes).count && Country.codes.count > 240)
        #expect(Country.all(in: AppLanguage.bangla.locale).contains { $0 == ("BD", "বাংলাদেশ") })
        #expect(Country.guess(zone: "Asia/Dhaka", region: "US") == "BD" && Country.guess(zone: "Asia/Tokyo", region: "JP") == "JP" && Country.guess(zone: "X", region: "ZZ") == nil)
    }
}
