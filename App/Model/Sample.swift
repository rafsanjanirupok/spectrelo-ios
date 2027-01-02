import SpectreloCore
import SwiftUI

/// Made-up things to show until each tab reads the live account. No real book, price or question.
struct Book: Identifiable, Hashable {
    let id: String, title: LocalizedStringResource, subject: Subject, motif: Cover.Motif, chapters: [LocalizedStringResource]
    var pages: Int, page: Int
    /// The account's own book; nil for a sample.
    var ebook: Ebook?
    /// A lesson's PDF: the course it belongs to, and the file. It has no place on the shelf.
    var paper: (course: String, file: OpenFile)?
    /// A PDF the student added.
    var own: OwnFile?
    /// Opened from an answer: the page it named, and the words found there.
    var at: Int?
    var quote: String?
    static func == (a: Book, b: Book) -> Bool { a.id == b.id && a.page == b.page && a.pages == b.pages && a.ebook == b.ebook }
    func hash(into h: inout Hasher) { h.combine(id) }
    init(_ f: OpenFile, course: String, subject: Subject) { self.init(id: "paper-\(f.id)", title: TypeStyle.own(f.title), subject: subject, motif: subject.motif, pages: 0, page: 0, chapters: []); paper = (course, f) }
    init(_ f: OwnFile) { let s = Subject(written: f.course?.name ?? f.title); self.init(id: "own-\(f.id)", title: TypeStyle.own(f.title), subject: s, motif: s.motif, pages: f.pages ?? 0, page: f.page ?? 0, chapters: []); own = f }
    var part: Double { pages > 0 ? min(1, Double(page) / Double(pages)) : 0 }
    var access: Ebook.Access { ebook?.access ?? .full }
    /// What it stands under on the shelf: the words the teacher wrote, or our own.
    var group: LocalizedStringResource { ebook.map { $0.subject.map(TypeStyle.own) ?? "Other" } ?? subject.name }
    var groupID: String { ebook.map { $0.subject ?? "" } ?? subject.rawValue }

    init(id: String, title: LocalizedStringResource, subject: Subject, motif: Cover.Motif, pages: Int, page: Int, chapters: [LocalizedStringResource]) {
        self.id = id; self.title = title; self.subject = subject; self.motif = motif; self.pages = pages; self.page = page; self.chapters = chapters
    }
    init(_ e: Ebook) {
        id = e.id; title = TypeStyle.own(e.title); subject = Subject(written: e.subject ?? e.title); motif = subject.motif
        pages = (e.access == .preview ? e.pages ?? e.previewPages : e.pages ?? e.totalPages) ?? 0; page = e.page ?? 0; chapters = []; ebook = e
    }
}

struct Word: Identifiable { let id: String, meaning: LocalizedStringResource }

enum Sample {
    private static let chapters: [LocalizedStringResource] = ["The idea in short", "Worked examples", "Questions to try", "Answers explained"]
    private static func book(_ id: String, _ t: LocalizedStringResource, _ s: Subject, _ m: Cover.Motif, _ pages: Int, _ page: Int = 0) -> Book { Book(id: id, title: t, subject: s, motif: m, pages: pages, page: page, chapters: chapters) }
    static let books = [
        book("waves", "Waves and sound", .physics, .waves, 96, 41), book("motion", "Motion and force", .physics, .field, 120, 74), book("heat", "Heat and gas", .physics, .orbit, 88), book("light", "Light and lenses", .physics, .lattice, 104),
        book("bonding", "Chemical bonding", .chemistry, .lattice, 92, 18), book("organic", "Organic basics", .chemistry, .orbit, 140), book("rate", "Reaction rate", .chemistry, .field, 76),
        book("lines", "Straight lines", .maths, .field, 84, 33), book("circles", "Circles", .maths, .waves, 90), book("integration", "Integration", .maths, .orbit, 132),
        book("cells", "Cell division", .biology, .orbit, 70, 9), book("tissue", "Plant tissue", .biology, .lattice, 98),
    ]
    static var open: [Book] { books.filter { $0.page > 0 } }

    static let words = [
        Word(id: "refraction", meaning: "The bending of light when it passes from one material into another"),
        Word(id: "equilibrium", meaning: "A state in which opposing changes balance"), Word(id: "tangent", meaning: "A line that touches a curve at one point"),
    ]
}
