import Foundation

public enum StudyType: String, CaseIterable, Codable, Sendable {
    case school, college, admission, university, professional, own = "self", other
    /// The server keeps no school or university for the others.
    public var hasInstitution: Bool { self == .college || self == .university || self == .other }
    /// Those who prepare for one exam have no class or year; the server keeps none for them.
    public var hasYear: Bool { self != .admission && self != .professional && self != .own }
}

public enum StudyField: String, CaseIterable, Codable, Sendable { case engineering, law, business, medical, arts, other }

/// The order of the kinds in the plan's forms, as the server has it for a level and a field of study. Empty on an older server.
public struct StudyProfile: Decodable, Equatable, Sendable {
    public private(set) var exams: [String] = []
    public private(set) var classes: [String] = []
    /// What stands ready under "What's left", by key.
    public private(set) var hurdles: [String] = []
    /// What a new class is at first.
    public private(set) var firstClass: String?
    /// "block" for medicine and dentistry; nothing for semesters.
    public private(set) var terms: String?
    public init() {}
    private enum Key: String, CodingKey { case assessment_types, timetable_kinds, clearance_chips, default_kind, terms }
    public init(from d: any Decoder) throws {
        let c = try d.container(keyedBy: Key.self)
        exams = c.softList(.assessment_types); classes = c.softList(.timetable_kinds); hurdles = c.softList(.clearance_chips); firstClass = c.softWords(.default_kind); terms = c.softWords(.terms)
    }
}

public struct Institution: Codable, Equatable, Hashable, Sendable, Identifiable {
    public var id: String, name: String
    public var city: String?
    public var countryCode: String?
    enum CodingKeys: String, CodingKey { case id, name, city, countryCode = "country_code" }
    public init(id: String, name: String, city: String? = nil, countryCode: String? = nil) { self.id = id; self.name = name; self.city = city; self.countryCode = countryCode }
}

/// What the student studies, and where. Everything but the level may be empty.
public struct Enrollment: Equatable, Sendable, Decodable {
    public var type: StudyType?
    public var country: String?
    public var programme = ""
    /// The class at school or the year of study, 1 to 13.
    public var year: Int?
    /// The exam or session they prepare for.
    public var term = ""
    public var institution: Institution?
    /// A name typed on an older website version; sent back as it was, so saving here never loses it.
    public var ownInstitution: String?
    /// What a university student said they study; only what was tapped is ever sent.
    public private(set) var field: StudyField?
    /// What to go by: their own choice, or the server's guess from the programme.
    public private(set) var knownField: StudyField?
    private var pickedField = false
    public private(set) var levels: Levels?
    /// What the plan's forms offer first for their studies. It only orders: every choice stays.
    public private(set) var profile = StudyProfile()
    public init() {}

    public mutating func pick(_ f: StudyField?) { field = f; knownField = f; pickedField = true }
    /// School and college go by class or year; medicine by block; admission and self-study by no name of its own.
    public var words: TermWords { levels?.flow == .year ? .year : profile.terms == "block" ? .block : levels?.flow == .plain ? .plain : .semester }
    /// Semesters are offered to a university student, years to school and college, not before college has begun. Whoever made one has them anyway.
    public var offersTerms: Bool { type == .university || (levels?.flow == .year && year != 0) }
    public func isInFront(_ door: String) -> Bool { levels.map { !$0.behind.contains(door) } ?? true }
    /// What stands under "What are you studying for?": "finished SSC" is college before its first year.
    public enum Choice: Hashable, Sendable {
        case type(StudyType), finished
        public static let all: [Choice] = [.type(.school), .finished] + StudyType.allCases.filter { $0 != .school }.map { .type($0) }
    }
    public var choice: Choice? {
        get { type == .college && year == 0 ? .finished : type.map { .type($0) } }
        set {
            guard newValue != choice else { return }
            // A year belongs to the kind it was picked for.
            switch newValue { case .finished: type = .college; year = 0; case .type(let t): type = t; year = nil; case nil: type = nil; year = nil }
        }
    }
    /// The class or year that comes after this one in the same kind of study.
    public var nextYear: Int? {
        let last = switch type { case .school: (country ?? "BD") == "BD" ? 10 : 12; case .college: 2; default: 0 }
        return year.flatMap { $0 > 0 && $0 < last ? $0 + 1 : nil }
    }

    enum CodingKeys: String, CodingKey { case type = "study_type", country = "country_code", programme, year, term = "term_label", institution, ownInstitution = "custom_institution_name", field, study_field, levels, study_profile }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        type = try? c.decodeIfPresent(StudyType.self, forKey: .type)
        country = try c.decodeIfPresent(String.self, forKey: .country)
        programme = try c.decodeIfPresent(String.self, forKey: .programme) ?? ""
        year = try? c.decodeIfPresent(Int.self, forKey: .year)
        term = try c.decodeIfPresent(String.self, forKey: .term) ?? ""
        institution = try? c.decodeIfPresent(Institution.self, forKey: .institution)
        ownInstitution = try c.decodeIfPresent(String.self, forKey: .ownInstitution)
        field = try? c.decodeIfPresent(StudyField.self, forKey: .field); knownField = (try? c.decodeIfPresent(StudyField.self, forKey: .study_field)) ?? field
        levels = try? c.decodeIfPresent(Levels.self, forKey: .levels); profile = (try? c.decodeIfPresent(StudyProfile.self, forKey: .study_profile)) ?? StudyProfile()
    }

    var body: [String: any Sendable] {
        func text(_ s: String?, _ limit: Int) -> any Sendable { (s?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty).map { String($0.prefix(limit)) } ?? NSNull() }
        let place = (type ?? .other).hasInstitution
        var b: [String: any Sendable] = ["study_type": (type ?? .other).rawValue, "country_code": text(country, 2), "programme": text(programme, 80), "year": (type ?? .other).hasYear ? year.map { $0 as any Sendable } ?? NSNull() : NSNull(), "term_label": text(term, 60),
                "institution_id": text(place ? institution?.id : nil, 36), "custom_institution_name": text(place && institution == nil ? ownInstitution : nil, 200)]
        if pickedField { b["field"] = type == .university ? field?.rawValue as (any Sendable)? ?? NSNull() : NSNull() }
        return b
    }
}

public enum Country {
    /// The website's list (ISO 3166-1), named and sorted in the student's language.
    public static let codes = "AF AX AL DZ AS AD AO AI AQ AG AR AM AW AU AT AZ BS BH BD BB BY BE BZ BJ BM BT BO BQ BA BW BV BR IO BN BG BF BI CV KH CM CA KY CF TD CL CN CX CC CO KM CG CD CK CR CI HR CU CW CY CZ DK DJ DM DO EC EG SV GQ ER EE SZ ET FK FO FJ FI FR GF PF TF GA GM GE DE GH GI GR GL GD GP GU GT GG GN GW GY HT HM VA HN HK HU IS IN ID IR IQ IE IM IL IT JM JP JE JO KZ KE KI KP KR XK KW KG LA LV LB LS LR LY LI LT LU MO MG MW MY MV ML MT MH MQ MR MU YT MX FM MD MC MN ME MS MA MZ MM NA NR NP NL NC NZ NI NE NG NU NF MK MP NO OM PK PW PS PA PG PY PE PH PN PL PT PR QA RE RO RU RW BL SH KN LC MF PM VC WS SM ST SA SN RS SC SL SG SX SK SI SB SO ZA GS SS ES LK SD SR SJ SE CH SY TW TJ TZ TH TL TG TK TO TT TN TR TM TC TV UG UA AE GB US UM UY UZ VU VE VN VG VI WF EH YE ZM ZW".split(separator: " ").map(String.init)

    public static func name(_ code: String, in locale: Locale) -> String { locale.localizedString(forRegionCode: code) ?? code }

    public static func all(in locale: Locale) -> [(code: String, name: String)] {
        codes.map { (code: $0, name: name($0, in: locale)) }.sorted { $0.name.compare($1.name, options: [.caseInsensitive, .diacriticInsensitive], locale: locale) == .orderedAscending }
    }

    private static let zones = ["Asia/Dhaka": "BD", "Asia/Kolkata": "IN", "Asia/Calcutta": "IN", "Asia/Karachi": "PK", "Africa/Cairo": "EG", "Asia/Riyadh": "SA", "Asia/Dubai": "AE", "Europe/London": "GB", "Asia/Kathmandu": "NP", "Asia/Kuala_Lumpur": "MY", "Europe/Istanbul": "TR", "Africa/Lagos": "NG", "Asia/Jakarta": "ID", "America/New_York": "US", "America/Chicago": "US", "America/Los_Angeles": "US", "Asia/Baghdad": "IQ", "Asia/Amman": "JO", "Asia/Kuwait": "KW", "Asia/Qatar": "QA", "Asia/Muscat": "OM", "Asia/Bahrain": "BH", "Asia/Aden": "YE", "Asia/Beirut": "LB", "Asia/Damascus": "SY", "Asia/Gaza": "PS", "Asia/Hebron": "PS", "Africa/Khartoum": "SD", "Africa/Tripoli": "LY", "Africa/Tunis": "TN", "Africa/Algiers": "DZ", "Africa/Casablanca": "MA"]
    /// Where the phone is says more than its region setting, which many never touch.
    public static func guess(zone: String = TimeZone.current.identifier, region: String? = Locale.current.region?.identifier) -> String? {
        zones[zone] ?? region.flatMap { codes.contains($0) ? $0 : nil }
    }
}

extension API {
    public func enrollment(token: String) async throws -> Enrollment? {
        try await read(Wrapped<Enrollment?>.self, request("GET", "enrollment", token: token)).data
    }
    public func save(_ e: Enrollment, token: String) async throws -> Enrollment {
        try await read(Wrapped<Enrollment>.self, request("PUT", "enrollment", token: token, body: e.body)).data
    }
    /// The next class or year, and nothing else.
    public func moveUp(to year: Int, token: String) async throws -> Enrollment { try await read(Wrapped<Enrollment>.self, request("PUT", "enrollment", token: token, body: ["year": year])).data }
    public func institutions(_ words: String, country: String?, token: String) async throws -> [Institution] {
        try await read(Wrapped<[Institution]>.self, request("GET", "institutions", token: token, query: ["q": String(words.prefix(120)), "country": country])).data
    }
    /// Seen only by this student until it is reviewed. One the server knows already comes back as it is.
    public func addInstitution(name: String, city: String, country: String, token: String) async throws -> Institution {
        try await read(Wrapped<Institution>.self, request("POST", "institutions", token: token, body: ["name": name, "city": city.nonEmpty ?? NSNull(), "country_code": country] as [String: any Sendable])).data
    }
    /// The last step of the set-up. `goal`: minutes a day, or nil to leave it as it is.
    public func finishSetup(goal: Int?, token: String) async throws -> User {
        var body: [String: any Sendable] = ["onboarding_completed": true]
        if let goal { body["daily_goal_minutes"] = goal }
        return try await read(Wrapped<User>.self, request("PATCH", "me", token: token, body: body)).data
    }
}
