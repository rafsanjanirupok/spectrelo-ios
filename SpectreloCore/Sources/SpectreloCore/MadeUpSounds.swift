import Foundation

/// The recordings of a made-up account: one with text and notes, one without.
struct MadeUpSounds {
    typealias JSON = [String: any Sendable]
    private var all: [JSON], gone: [JSON] = [], made = 0
    private let language: Int
    static let rate = 8000
    /// A minute of soft notes.
    static let sound: Data = { let one = EndSound.bell.wave(rate: rate).dropFirst(44); var d = Data(); while d.count < rate * 2 * 60 { d.append(contentsOf: one) }; return Wave.file(d, rate: rate) }()
    static var seconds: Double { Double(sound.count - 44) / Double(rate * 2) }
    init(language: Int, isEmpty: Bool, now: String) {
        self.language = language
        func w(_ t: String...) -> String { t[language] }
        let words = [w("Today we look at waves.", "আজ আমরা তরঙ্গ দেখব।", "سندرس اليوم الموجات."), w("A wave carries energy, not matter.", "তরঙ্গ শক্তি বহন করে, পদার্থ নয়।", "تنقل الموجة الطاقة لا المادة."),
                     w("The distance between two crests is the wavelength.", "দুটি চূড়ার দূরত্ব হলো তরঙ্গদৈর্ঘ্য।", "المسافة بين قمتين هي طول الموجة."), w("Speed is wavelength times frequency.", "বেগ হলো তরঙ্গদৈর্ঘ্য গুণ কম্পাঙ্ক।", "السرعة هي طول الموجة في التردد."),
                     w("Please read the next chapter before Sunday.", "রবিবারের আগে পরের অধ্যায়টি পড়বেন।", "اقرؤوا الفصل التالي قبل الأحد.")]
        let lines: [JSON] = words.enumerated().map { i, t in ["id": "sl\(i)", "start": Double(i) * 11 + 1, "end": Double(i) * 11 + 9, "text": t, "original_text": NSNull(), "confidence": i == 3 ? 0.4 : 0.93] }
        let notes: [JSON] = [["id": "sn1", "at": 24.0, "body": w("Draw this in my own notes.", "নিজের নোটে এটি আঁকব।", "أرسم هذا في ملاحظاتي.")]]
        let subject: JSON = ["id": "k1", "name": MadeUpPlanner.subjects(language)["k1"] ?? w("Physics", "পদার্থবিজ্ঞান", "الفيزياء")]
        let first: JSON = ["id": "au1", "title": w("Waves, lecture 4", "তরঙ্গ, লেকচার ৪", "الموجات، المحاضرة 4"), "origin": "recording", "mime": "audio/wav", "bytes": Self.sound.count, "duration_seconds": Self.seconds, "position_seconds": 22.0, "course_id": subject["id"]!, "course": subject, "transcript": ["method": "device", "language": ["en", "bn", "ar"][language], "segments_count": lines.count] as JSON, "segments": lines, "notes": notes, "in_assistant": false, "created_at": now]
        let second: JSON = ["id": "au2", "title": w("Light, lecture 1", "আলো, লেকচার ১", "الضوء، المحاضرة 1"), "origin": "upload", "mime": "audio/wav", "bytes": Self.sound.count, "duration_seconds": Self.seconds, "position_seconds": 0, "transcript": ["segments_count": 0] as JSON, "segments": [JSON](), "notes": [JSON](), "in_assistant": false, "created_at": now]
        all = isEmpty ? [] : [first, second]
    }
    private func whole(_ s: JSON) -> JSON { var s = s; s["notes_count"] = rows(s, "notes").count; return s }
    private func rows(_ s: JSON, _ k: String) -> [JSON] { (s[k] as? [any Sendable] ?? []).compactMap { $0 as? JSON } }
    mutating func add(_ title: String, now: String) -> JSON {
        made += 1
        let s: JSON = ["id": "au-new\(made)", "title": title, "origin": "recording", "mime": "audio/wav", "bytes": Self.sound.count, "duration_seconds": Self.seconds, "position_seconds": 0, "transcript": ["segments_count": 0] as JSON, "segments": [JSON](), "notes": [JSON](), "in_assistant": false, "created_at": now]
        all.insert(s, at: 0); return whole(s)
    }
    /// nil: there is no such thing. No answer in it: done, nothing to say.
    mutating func answer(_ method: String, _ p: [String], _ body: JSON, now: String) -> (answer: (any Sendable)?, status: Int)? {
        if p.first == "audio-segments" || p.first == "audio-notes" {
            let k = p[0] == "audio-notes" ? "notes" : "segments"
            for i in all.indices {
                var list = rows(all[i], k); guard let n = list.firstIndex(where: { $0["id"] as? String == p[1] }) else { continue }
                if method == "DELETE" { list.remove(at: n); all[i][k] = list; return (nil, 204) }
                if k == "notes" { list[n]["body"] = body["body"] } else if body["revert"] != nil { list[n]["text"] = list[n]["original_text"]; list[n]["original_text"] = NSNull() } else {
                    if !(list[n]["original_text"] is String) { list[n]["original_text"] = list[n]["text"] }
                    list[n]["text"] = body["text"]
                }
                all[i][k] = list; return (list[n], 200)
            }
            return nil
        }
        guard p.count > 1 else { return (all.map { s -> JSON in var s = whole(s); s["segments"] = nil; s["notes"] = nil; return s }, 200) }
        if p[1] == "transcription-options" {
            let one: JSON = ["key": "madeup", "label": "Example AI", "trains_on_data": "no", "terms_url": "https://example.com/terms"]
            return (["cloud": ["ready": true, "providers": [one], "seconds_today": 600, "seconds_cap": 7200] as JSON] as JSON, 200)
        }
        if p.last == "restore", let g = gone.firstIndex(where: { $0["id"] as? String == p[1] }) { all.insert(gone.remove(at: g), at: 0); return (whole(all[0]), 200) }
        guard let i = all.firstIndex(where: { $0["id"] as? String == p[1] }) else { return nil }
        switch (method, p.count > 2 ? p[2] : "") {
        case ("GET", ""): return (whole(all[i]), 200)
        case ("PATCH", ""):
            for k in ["title", "in_assistant", "course_id"] { if let v = body[k] { all[i][k] = v } }
            if body.keys.contains("course_id") { all[i]["course"] = (body["course_id"] as? String).map { ["id": $0, "name": MadeUpPlanner.subjects(language)[$0] ?? ""] as JSON } ?? NSNull() }
            return (whole(all[i]), 200)
        case ("DELETE", ""): gone.append(all.remove(at: i)); return (nil, 204)
        case ("GET", "stream"): return (["url": "/api/v1/audio-files/\(p[1])/me?signature=made-up"] as JSON, 200)
        case ("PUT", "position"): all[i]["position_seconds"] = body["position_seconds"]; return ([:] as JSON, 200)
        case ("POST", "archive"): all[i]["archived_at"] = now; return (whole(all[i]), 200)
        case ("POST", "unarchive"): all[i]["archived_at"] = NSNull(); return (whole(all[i]), 200)
        case ("POST", "notes"):
            made += 1; let n: JSON = ["id": "sn-new\(made)", "at": body["at_seconds"] ?? 0, "body": body["body"] ?? ""]
            all[i]["notes"] = (rows(all[i], "notes") + [n]).sorted { ($0["at"] as? Double ?? 0) < ($1["at"] as? Double ?? 0) }; return (n, 201)
        case ("PUT", "transcript"): put(rows(body, "segments"), "device", i); return (whole(all[i]), 200)
        case ("DELETE", "transcript"): put([], nil, i); return (whole(all[i]), 200)
        case ("POST", "subtitles"): put([["start": 1.0, "end": 4.0, "text": "Example line"]], "import", i); return (whole(all[i]), 200)
        case ("POST", "transcription"):
            if p.count > 3 {
                put([["start": 1.0, "end": 9.0, "text": ["This is example text.", "এটি উদাহরণের লেখা।", "هذا نص للتوضيح."][language], "confidence": 0.9]], "cloud", i); all[i]["transcript_job"] = NSNull()
                return (["job": NSNull(), "done": true, "item": whole(all[i])] as JSON, 200)
            }
            let job: JSON = ["mode": "whole", "language": body["language"] ?? NSNull(), "chunks_done": 0, "chunks_total": 1, "chunk_seconds": 600, "confirmed_provider": "madeup"]; all[i]["transcript_job"] = job; return (["job": job] as JSON, 201)
        case ("DELETE", "transcription"): all[i]["transcript_job"] = NSNull(); return (nil, 204)
        default: return nil
        }
    }
    private mutating func put(_ lines: [JSON], _ method: String?, _ i: Int) {
        made += 1
        all[i]["segments"] = lines.enumerated().map { n, l -> JSON in var l = l; l["id"] = "sl-\(made)-\(n)"; return l }
        all[i]["transcript"] = ["method": method.map { $0 as any Sendable } ?? NSNull(), "provider_label": "Example AI", "segments_count": lines.count] as JSON
    }
}
