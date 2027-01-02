import Foundation

/// A cover over one label of a picture. All numbers are parts of the picture, from its top left corner.
public struct LabelCover: Decodable, Equatable, Identifiable, Sendable {
    public enum Corner: CaseIterable, Sendable { case topLeft, topRight, bottomLeft, bottomRight }
    public static let least = 0.005, shortest = 0.015
    public let id: String
    public var isRound: Bool, x: Double, y: Double, w: Double, h: Double, label: String
    public init(id: String, isRound: Bool = false, x: Double, y: Double, w: Double, h: Double, label: String = "") {
        self.id = id; self.isRound = isRound; self.x = x; self.y = y; self.w = w; self.h = h; self.label = label; settle()
    }
    public init(from d: any Decoder) throws {
        let c = try d.plan()
        self.init(id: try c.must("id"), isRound: (c.get("shape") as String?) == "ellipse", x: try c.must("x"), y: try c.must("y"), w: try c.must("w"), h: try c.must("h"), label: c.get("label") ?? "")
    }
    private static func hold(_ v: Double, _ a: Double, _ b: Double) -> Double { min(b, max(a, v)) }
    private static func round4(_ v: Double) -> Double { (v * 10_000).rounded() / 10_000 }
    /// Inside the picture, and never too small to see.
    mutating func settle() {
        w = Self.round4(Self.hold(w, Self.least, 1)); h = Self.round4(Self.hold(h, Self.least, 1))
        x = Self.round4(Self.hold(x, 0, 1 - w)); y = Self.round4(Self.hold(y, 0, 1 - h))
    }
    /// The cover a finger drew, whichever way it went; nil when it was only a tap.
    public static func drawn(from a: (x: Double, y: Double), to b: (x: Double, y: Double)) -> (x: Double, y: Double, w: Double, h: Double)? {
        guard abs(a.x - b.x) >= shortest || abs(a.y - b.y) >= shortest else { return nil }
        let l = hold(min(a.x, b.x), 0, 1), t = hold(min(a.y, b.y), 0, 1), r = hold(max(a.x, b.x), 0, 1), e = hold(max(a.y, b.y), 0, 1)
        return (l, t, r - l, e - t)
    }
    public func moved(_ dx: Double, _ dy: Double) -> LabelCover { var c = self; c.x += dx; c.y += dy; c.settle(); return c }
    /// One corner moves, the opposite one stays, and the cover never turns inside out.
    public func resized(_ corner: Corner, _ dx: Double, _ dy: Double) -> LabelCover {
        var l = x, t = y, r = x + w, b = y + h
        if corner == .topLeft || corner == .bottomLeft { l = Self.hold(l + dx, 0, r - Self.least) } else { r = Self.hold(r + dx, l + Self.least, 1) }
        if corner == .topLeft || corner == .topRight { t = Self.hold(t + dy, 0, b - Self.least) } else { b = Self.hold(b + dy, t + Self.least, 1) }
        var c = self; c.x = l; c.y = t; c.w = r - l; c.h = b - t; c.settle(); return c
    }
    public func holds(_ px: Double, _ py: Double) -> Bool {
        guard px >= x, px <= x + w, py >= y, py <= y + h else { return false }
        guard isRound else { return true }
        let dx = (px - x - w / 2) / (w / 2), dy = (py - y - h / 2) / (h / 2)
        return dx * dx + dy * dy <= 1
    }
    /// How much of this one lies under another.
    public func share(under o: LabelCover) -> Double {
        let a = min(x + w, o.x + o.w) - max(x, o.x), b = min(y + h, o.y + o.h) - max(y, o.y)
        return a > 0 && b > 0 ? a * b / (w * h) : 0
    }
    var body: [String: any Sendable] { ["id": id, "shape": isRound ? "ellipse" : "rect", "x": x, "y": y, "w": w, "h": h, "label": label.trimmingCharacters(in: .whitespacesAndNewlines)] }
}

/// One picture with covered labels, as the server keeps it. Every cover is a question of its own.
public struct CoveredSet: Decodable, Equatable, Identifiable, Sendable {
    public let id: String, course: String?, topic: String?, hidesAll: Bool, prompt: String, explanation: String, tags: [String], picture: ExamPicture?, covers: [LabelCover]
    public init(from d: any Decoder) throws {
        struct Part: Decodable { let cover: LabelCover, isAway: Bool; init(from d: any Decoder) throws { cover = try LabelCover(from: d); isAway = try d.plan().get("archived") ?? false } }
        let c = try d.plan(), all: [Part] = c.list("boxes")
        id = try c.must("id"); course = c.get("course_id"); topic = c.get("topic_id"); hidesAll = (c.get("mode") as String?) == "hide_all"
        prompt = c.get("prompt") ?? ""; explanation = c.get("explanation") ?? ""; tags = c.list("tags"); picture = c.get("image"); covers = all.filter { !$0.isAway }.map(\.cover)
    }
}

/// A picture whose labels are being covered.
public struct CoveredDraft: Equatable, Sendable {
    public enum Fault: Equatable, Sendable { case noPicture, noCovers, noLabel(Int), noPrompt, noCourse }
    public static let most = 60, mostLabel = 200, mostPrompt = 500, mostTags = 20
    public let id: String?
    public var picture: ExamPicture?, hidesAll = false, prompt: String, explanation = "", tags: [String] = [], course: String?, topic: String?
    public private(set) var covers: [LabelCover] = []
    public var chosen: String?
    private var past: [[LabelCover]] = [], future: [[LabelCover]] = []
    public init(prompt: String, course: String?) { id = nil; self.prompt = prompt; self.course = course }
    public init(_ s: CoveredSet) { id = s.id; picture = s.picture; hidesAll = s.hidesAll; prompt = s.prompt; explanation = s.explanation; tags = s.tags; course = s.course; topic = s.topic; covers = s.covers }

    /// Which one is chosen is no change.
    public var withoutChoice: CoveredDraft { var d = self; d.chosen = nil; d.past = []; d.future = []; return d }
    public var canUndo: Bool { !past.isEmpty }
    public var canRedo: Bool { !future.isEmpty }
    public var room: Int { Self.most - covers.count }
    /// Before a change, so that it can be taken back. A drag calls it once, at its start.
    public mutating func remember() { past = (past + [covers]).suffix(50); future = [] }
    public mutating func undo() { guard let p = past.popLast() else { return }; future.append(covers); covers = p; keepChoice() }
    public mutating func redo() { guard let n = future.popLast() else { return }; past.append(covers); covers = n; keepChoice() }
    private mutating func keepChoice() { if !covers.contains(where: { $0.id == chosen }) { chosen = nil } }
    private var free: String { let used = Set(covers.map(\.id)); return (1...).lazy.map { "b\($0)" }.first { !used.contains($0) }! }
    @discardableResult public mutating func add(x: Double, y: Double, w: Double, h: Double, isRound: Bool = false, label: String = "") -> String? {
        guard room > 0 else { return nil }
        remember(); let new = LabelCover(id: free, isRound: isRound, x: x, y: y, w: w, h: h, label: label); covers.append(new); chosen = new.id; return new.id
    }
    /// Labels the phone read, all in one step back.
    public mutating func add(_ found: [LabelCover]) {
        guard room > 0, !found.isEmpty else { return }
        remember(); for f in found.prefix(room) { covers.append(LabelCover(id: free, isRound: f.isRound, x: f.x, y: f.y, w: f.w, h: f.h, label: f.label)) }
    }
    public mutating func put(_ c: LabelCover) { if let i = covers.firstIndex(where: { $0.id == c.id }) { covers[i] = c } }
    public mutating func remove(_ id: String) { guard covers.contains(where: { $0.id == id }) else { return }; remember(); covers.removeAll { $0.id == id }; keepChoice() }
    /// The one on top.
    public func cover(at x: Double, _ y: Double) -> LabelCover? { covers.last { $0.holds(x, y) } }
    /// The same words twice are allowed, but worth a look.
    public func isTwice(_ c: LabelCover) -> Bool { let l = Self.plain(c.label); return !l.isEmpty && covers.contains { $0.id != c.id && Self.plain($0.label) == l } }
    private static func plain(_ s: String) -> String { s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
    public var fault: Fault? {
        if picture == nil { return .noPicture }
        if covers.isEmpty { return .noCovers }
        if let i = covers.firstIndex(where: { Self.plain($0.label).isEmpty }) { return .noLabel(i + 1) }
        if Self.plain(prompt).isEmpty { return .noPrompt }
        return course == nil ? .noCourse : nil
    }
    var body: [String: any Sendable] {
        let why = explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        var b: [String: any Sendable] = ["topic_id": orNull(topic), "image_id": orNull(picture?.id), "mode": hidesAll ? "hide_all" : "hide_one", "prompt": prompt.trimmingCharacters(in: .whitespacesAndNewlines), "explanation": orNull(why.isEmpty ? nil : why), "tags": tags]
        b["boxes"] = covers.map(\.body); if id == nil { b["course_id"] = orNull(course) }
        return b
    }
}

/// Words read on a picture, put together into labels.
public enum LabelReader {
    /// Single words, as the engine for Bangla gives them, joined into labels: those on one line, no further apart than the
    /// letters are high. The website joins them by the same rule. `shape`: how wide the picture is for its height.
    public static func joined(_ words: [Word], shape: Double) -> [Word] {
        var lines: [[Word]] = []
        for w in words.filter({ $0.sureness >= 0.6 && $0.w > 0 && $0.h > 0 && $0.h <= 0.15 && $0.text.contains { $0.isLetter || $0.isNumber } }).sorted(by: { $0.y + $0.h / 2 < $1.y + $1.h / 2 }) {
            let middle = w.y + w.h / 2
            let i = lines.firstIndex { l in
                let top = l.map(\.y).min()!, bottom = l.map { $0.y + $0.h }.max()!, high = height(l)
                return middle >= top && middle <= bottom && max(high, w.h) / min(high, w.h) <= 2
            }
            if let i { lines[i].append(w) } else { lines.append([w]) }
        }
        var out: [Word] = []
        for line in lines {
            let l = line.sorted { $0.x < $1.x }, high = height(l)
            var group = [l[0]], right = l[0].x + l[0].w
            for w in l.dropFirst() {
                if (w.x - right) * shape <= high { group.append(w) } else { out.append(whole(group)); group = [w] }
                right = max(right, w.x + w.w)
            }
            out.append(whole(group))
        }
        return out.filter { $0.sureness >= 0.65 }
    }
    private static func height(_ l: [Word]) -> Double { l.reduce(0) { $0 + $1.h } / Double(l.count) }
    private static func whole(_ g: [Word]) -> Word {
        let x = g.map(\.x).min()!, y = g.map(\.y).min()!
        return Word(text: g.map(\.text).joined(separator: " "), sureness: g.reduce(0) { $0 + $1.sureness } / Double(g.count), x: x, y: y, w: g.map { $0.x + $0.w }.max()! - x, h: g.map { $0.y + $0.h }.max()! - y)
    }
    /// A piece of text as it was read; the place is in parts of the picture, from the top left.
    public struct Word: Equatable, Sendable {
        public let text: String, sureness: Double, x: Double, y: Double, w: Double, h: Double
        public init(text: String, sureness: Double, x: Double, y: Double, w: Double, h: Double) { self.text = text; self.sureness = sureness; self.x = x; self.y = y; self.w = w; self.h = h }
    }
    /// `shape`: how wide the picture is for its height. Labels under a cover that is there already are left out.
    public static func labels(_ words: [Word], shape: Double, besides old: [LabelCover]) -> [LabelCover] {
        var out: [LabelCover] = []
        for w in words {
            let t = w.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard w.sureness >= 0.3, w.h > 0, w.h <= 0.15, t.contains(where: { $0.isLetter || $0.isNumber }), t.count > 1 || w.sureness >= 0.85 else { continue }
            let c = LabelCover(id: "s\(out.count + 1)", x: w.x - w.h * 0.3 / max(0.01, shape), y: w.y - w.h * 0.2, w: w.w + w.h * 0.6 / max(0.01, shape), h: w.h * 1.4, label: String(t.prefix(CoveredDraft.mostLabel)))
            if !old.contains(where: { c.share(under: $0) > 0.5 }) { out.append(c) }
        }
        return out.sorted { a, b in let p = ((a.y + a.h / 2) * 50).rounded(), q = ((b.y + b.h / 2) * 50).rounded(); return p == q ? a.x < b.x : p < q }
    }
}

extension API {
    public func coveredSet(_ id: String, token: String) async throws -> CoveredSet { try await read(Wrapped<CoveredSet>.self, request("GET", "occlusion-sets/\(id)", token: token)).data }
    public func save(covered d: CoveredDraft, token: String) async throws -> CoveredSet { try await plan(d.id == nil ? "POST" : "PUT", d.id.map { "occlusion-sets/\($0)" } ?? "occlusion-sets", d.body, as: CoveredSet.self, token: token) }
    /// All of its questions go to the trash.
    public func delete(covered id: String, token: String) async throws { try await plan("DELETE", "occlusion-sets/\(id)", token: token) }
}
