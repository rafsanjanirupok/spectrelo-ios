import Foundation

/// Times of a made-up student, as the server counts them. Chapters and topics are made up too.
extension MadeUpLearning {
    private func stat(_ answers: Int, _ right: Double? = nil, _ seconds: Int? = nil, _ speed: String? = nil) -> JSON {
        var j: JSON = ["answers": answers, "timed": seconds == nil ? min(answers, 3) : answers - answers / 12]
        j["right"] = right.map { $0 as any Sendable } ?? NSNull(); j["seconds"] = seconds.map { $0 as any Sendable } ?? NSNull(); j["speed"] = speed.map { $0 as any Sendable } ?? NSNull(); return j
    }
    private func topic(_ key: String, _ title: String, _ s: JSON) -> JSON { s.merging(["key": key, "title": title] as JSON) { $1 } }
    private func chapter(_ key: String, _ title: String?, _ number: Int?, _ s: JSON, _ topics: [JSON] = []) -> JSON {
        s.merging(["key": key, "title": title.map { $0 as any Sendable } ?? NSNull(), "paper": number == nil ? NSNull() : 1 as any Sendable, "number": number.map { $0 as any Sendable } ?? NSNull(), "exam": false, "topics": topics] as JSON) { $1 }
    }
    private func group(_ answers: Int, _ most: [(String, Int)]) -> JSON { ["answers": answers, "chapters": most.map { ["key": $0.0, "answers": $0.1] as JSON }] }
    private func weeks(_ seconds: [Int?]) -> [JSON] {
        let end = now(), one = 7 * 86_400.0
        func text(_ d: Date) -> String { d.formatted(.iso8601.year().month().day()) }
        return seconds.enumerated().map { i, s in stat(s == nil ? 2 : 20, s == nil ? nil : 0.6, s).merging(["from": text(end - Double(8 - i) * one + 86_400), "to": text(end - Double(7 - i) * one)] as JSON) { $1 } }
    }
    func times() -> JSON {
        if isEmpty { return ["min": 5, "answers": 0, "timed": 0, "subjects": [JSON]()] }
        let waves = chapter("t1", w("Waves", "তরঙ্গ", "الموجات"), 9, stat(44, 0.45, 118, "slow"), [
            topic("w1", w("What a wave carries", "তরঙ্গ কী বহন করে", "ما تحمله الموجة"), stat(12, 0.83, 58, "quick")), topic("w2", w("Speed and length", "বেগ ও দৈর্ঘ্য", "السرعة والطول"), stat(14, 0.36, 131, "slow")),
            topic("w3", w("Two waves meet", "দুই তরঙ্গের দেখা", "لقاء موجتين"), stat(9, 0.56, 95, "usual")), topic("w4", w("Echo", "প্রতিধ্বনি", "الصدى"), stat(3)), topic("w5", w("Strings", "তার", "الأوتار"), stat(0))])
        let motion = chapter("t2", w("Motion", "গতি", "الحركة"), 3, stat(33, 0.7, 84, "usual"), [topic("m1", w("Falling", "পড়া", "السقوط"), stat(18, 0.78, 71, "usual")), topic("m2", w("Turning", "ঘোরা", "الدوران"), stat(15, 0.6, 99, "usual"))])
        let four: JSON = ["quick_right": group(81, [("t2", 24), ("t1", 21)]), "slow_right": group(30, [("t1", 14), ("t2", 9)]), "quick_wrong": group(23, [("t2", 9)]), "slow_wrong": group(38, [("t1", 17)])]
        var physics = stat(188, 0.64, 72); physics.merge(["key": "physics", "code": NSNull(), "title": "physics", "groups": four, "weeks": weeks([104, 98, nil, 91, 85, 80, 74, 66]), "chapters": [waves, motion, chapter("none", nil, nil, stat(4))]] as JSON) { $1 }
        var few = stat(3); few.merge(["key": "o2", "code": NSNull(), "title": w("Chemistry", "রসায়ন", "الكيمياء"), "groups": NSNull(), "weeks": weeks([nil, nil, nil, nil, nil, nil, nil, nil]), "chapters": [chapter("t3", w("Bonding", "রাসায়নিক বন্ধন", "الروابط"), nil, stat(3))]] as JSON) { $1 }
        return ["min": 5, "answers": 191, "timed": 176, "subjects": [physics, few]]
    }
}
