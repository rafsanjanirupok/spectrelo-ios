import Foundation

/// "Explain my results": what AI reads in the student's numbers. Our server picks the numbers, checks that every sentence names some of them, and keeps nothing.
public struct ResultsReading: Decodable, Sendable {
    public enum Step: String, Sendable { case practice, review, read, plan }
    public struct Finding: Decodable, Sendable {
        public let text: String, metrics: [String], step: Step?, topic: String?
        public init(from d: any Decoder) throws {
            struct Action: Decodable { let type: String, topic_id: String? }
            let r = try RowReader(d), a = r.may("action", Action.self)
            text = try r.must("text"); metrics = r.list("metric_ids"); step = a.flatMap { Step(rawValue: $0.type) }; topic = a?.topic_id
        }
    }
    /// One number behind a sentence.
    public struct Metric: Decodable, Sendable {
        public enum Kind: String, Sendable { case accuracy, recall = "self_rated", count, coverage, mistake, minutes, pace, unknown }
        /// `label` is English for the numbers that have a `key`; else it is the student's own word, such as a topic.
        public let kind: Kind, label: String, key: String?, of: String?, value: Double?, answers: Int?, covered: Int?, total: Int?, seconds: Int?
        public init(from d: any Decoder) throws {
            let r = try RowReader(d)
            kind = r.words("kind").flatMap(Kind.init) ?? .unknown; label = try r.must("label"); key = r.words("label_key")
            let p = r.may("label_params", [String: String].self); of = p?["course"] ?? p?["subject"]
            value = r.may("value"); answers = r.may("n"); covered = r.may("covered"); total = r.may("total"); seconds = r.may("seconds")
        }
    }
    public let isTooEarly: Bool, answers: Int, needed: Int, summary: String?, findings: [Finding], doubt: String?, metrics: [String: Metric], topics: [String: String]
    /// As the server wrote it: part of the name under which an answer is reported.
    public let made: String?
    public let wasSaved: Bool
    public init(from d: any Decoder) throws {
        let r = try RowReader(d)
        isTooEarly = r.words("status") == "too_little_data"; answers = r.may("attempts") ?? 0; needed = r.may("needed") ?? 0
        summary = r.words("summary"); findings = r.list("findings"); doubt = r.words("uncertainty")
        // Empty lists come as [] from the server, not as {}.
        metrics = (r.may("metrics", [String: Maybe<Metric>].self) ?? [:]).compactMapValues(\.value); topics = r.may("topics") ?? [:]
        made = r.words("generated_at"); wasSaved = r.flag("cached")
    }
    public var words: String { ([summary] + findings.map(\.text) + [doubt]).compactMap { $0 }.joined(separator: "\n") }
}

extension API {
    /// Asked again within ten minutes with the same numbers, the server gives the same answer without using a request; `fresh` asks anew.
    public func explainResults(days: Int, course: String? = nil, fresh: Bool = false, token: String) async throws -> ResultsReading {
        try await read(Wrapped<ResultsReading>.self, slow(request("POST", "insights/analysis", token: token, body: ["days": days, "course_id": orNull(course), "refresh": fresh]))).data
    }
}
