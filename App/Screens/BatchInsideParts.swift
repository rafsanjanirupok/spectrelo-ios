import SpectreloCore
import SwiftUI

/// "In this batch": everything it gives, each thing opening from here. What is closed shows its lock and why.
struct BatchInside: View {
    let batch: Batch, groups: [Batch.Inside]
    @Environment(AppModel.self) private var model
    var body: some View {
        SectionTitle(title: "In this batch")
        ForEach(groups) { g in
            switch g.id {
            case "ebooks": BatchBooks(batch: batch, group: g, why: why)
            case "exams": things(g, "Exams") { x in exam(x) }
            case "questions": things(g, "Question and practice sets") { x in questions(x) }
            case "courses": things(g, "Courses") { x in course(x) }
            default: // one this version does not know yet: its names, so that nothing the batch gives is left out
                VStack(alignment: .leading, spacing: Space.s) { ForEach(g.things.filter { !$0.title.isEmpty }) { Text(verbatim: $0.title).type(.body).foregroundStyle(Color.ink) } }.card()
            }
        }
    }
    private func things(_ g: Batch.Inside, _ title: LocalizedStringResource, @ViewBuilder _ row: @escaping (Batch.Inside.Thing) -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            VStack(spacing: 0) { ForEach(g.things) { x in row(x).accessibilityIdentifier("inside-\(x.id)"); if x.id != g.things.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows()
        }
    }
    private var why: Text {
        if batch.readableUntil != nil { return Text("Closed since the batch ended") }
        if let s = batch.starts, s > .now { return Text("Opens on \(Text(s, format: .dateTime.day().month(.abbreviated).year()))") }
        return Text("Not open to you now")
    }
    @ViewBuilder private func exam(_ x: Batch.Inside.Thing) -> some View {
        let isEngineering = x.bank == "engineering", line = isEngineering ? Text("\(x.mcq) MCQ · \(x.cq) written questions") : Text("\(x.mcq) MCQ · \(x.cq) CQ")
        let title: LocalizedStringResource = isEngineering ? "Engineering exams" : x.bank == "hsc" ? "HSC exams" : TypeStyle.own(x.title)
        if x.isOpen { NavigationLink(value: BankPage.bankOf(x.id)) { LinkRow(symbol: isEngineering ? "compass.drawing" : "checklist", subject: .maths, title: title) { line } } } else { ShutRow(title: Text(title), line: Text("\(line) · \(why)")) }
    }
    @ViewBuilder private func questions(_ x: Batch.Inside.Thing) -> some View {
        let line = Text("\(x.questions ?? 0) questions")
        if !x.isOpen { ShutRow(title: Text(verbatim: x.title), line: Text("\(line) · \(why)")) }
        else if x.type == "practice_set" { Button { model.exams.wants = x.subject.map(Subject.init(server:)); model.tab = .exams } label: { LinkRow(symbol: "square.and.pencil", subject: .chemistry, title: TypeStyle.own(x.title)) { line } } }
        else { NavigationLink { QuestionSetsPage() } label: { LinkRow(symbol: "square.and.pencil", subject: .chemistry, title: TypeStyle.own(x.title)) { line } } }
    }
    @ViewBuilder private func course(_ x: Batch.Inside.Thing) -> some View {
        let line = x.lessons > 0 ? Text("\(x.done) of \(x.lessons) lessons done") : nil
        if x.isOpen { Button { Task { if model.courses.course(x.id) == nil { await model.courses.load() }; if let c = model.courses.course(x.id) { model.courses.pushes = c } } } label: { LinkRow(symbol: "play.rectangle.fill", subject: .ict, title: TypeStyle.own(x.title)) { line ?? Text("Course") } } }
        else { ShutRow(title: Text(verbatim: x.title), line: line.map { Text("\($0) · \(why)") } ?? why) }
    }
}

private struct ShutRow: View {
    let title: Text, line: Text
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "lock.fill").font(.body.weight(.semibold)).foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).background(Color.track, in: .circle).accessibilityLabel(Text("Locked"))
            VStack(alignment: .leading, spacing: 0) { title.type(.headline).foregroundStyle(Color.ink); line.type(.detail, digits: true).foregroundStyle(Color.muted) }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
    }
}

/// The batch's ebooks: what was read last first, six of them, and all with a search behind one tap. Their covers and whether they open are the shelf's.
private struct BatchBooks: View {
    let batch: Batch, group: Batch.Inside, why: Text
    @Environment(AppModel.self) private var model
    @Namespace private var space
    static let first = 6
    var body: some View {
        let books = model.shelf.books(ids: group.books), shut = group.count - group.open
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) { Text("Ebooks").type(.headline).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader); Text("\(group.count) ebooks").type(.detail, digits: true).foregroundStyle(Color.muted) }
            if shut > 0 { Label { shut == group.count ? why : Text("\(shut) ebooks are not open to you now") } icon: { Image(systemName: "lock.fill").accessibilityHidden(true) }.type(.detail, digits: true).foregroundStyle(Color.muted) }
            if model.hasOwnBooks, !model.shelf.isLoaded {
                if let t = model.shelf.trouble { TroubleCard(trouble: t) { Task { await model.loadShelf() } } } else { WaitingRows() }
            } else if !books.isEmpty {
                BookGrid(books: Self.few(books), space: space)
                if books.count > Self.first { NavigationLink { BatchBooksPage(title: batch.title, ids: group.books) } label: { Text("See all ebooks (\(books.count))") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("batch-all-books") }
            }
        }
        .task { if model.hasOwnBooks, !model.shelf.isLoaded { await model.loadShelf() } }
    }
    private static func few(_ all: [Ebook]) -> [Ebook] {
        let read = Shelf(ebooks: all).reading.prefix(first), ids = Set(read.map(\.id))
        return Array((read + all.filter { !ids.contains($0.id) }).prefix(first))
    }
}

/// Every ebook of the batch. Hundreds of covers: they are drawn as they scroll in.
private struct BatchBooksPage: View {
    let title: String, ids: [String]
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @State private var words = ""
    @State private var subject: String?
    var body: some View {
        let all = model.shelf.books(ids: ids), subjects = Set(all.compactMap(\.subject)).sorted()
        SmallPage(title: "Ebooks", line: Text(verbatim: title)) {
            FindField(text: $words, name: "Search your ebooks")
            if subjects.count > 1 {
                FlowRow(spacing: Space.s) {
                    Choice(text: Text("All"), isOn: subject == nil) { subject = nil }
                    ForEach(subjects, id: \.self) { s in Choice(text: Text(verbatim: s), isOn: subject == s) { subject = subject == s ? nil : s } }
                }
            }
            let found = words.trimmingCharacters(in: .whitespaces).isEmpty ? all : Shelf(ebooks: all).search(words), shown = found.filter { subject == nil || $0.subject == subject }
            if shown.isEmpty { Text("Nothing fits this.").type(.body).foregroundStyle(Color.muted).card() } else { Text("\(shown.count) ebooks").type(.detail, digits: true).foregroundStyle(Color.muted); BookGrid(books: shown, space: space) }
        }
    }
}

/// Covers with their names, each opening its page.
struct BookGrid: View {
    let books: [Ebook], space: Namespace.ID
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Space.m, alignment: .top)], spacing: Space.m) {
            ForEach(books) { e in
                let book = Book(e)
                NavigationLink { BookView(book: book).navigationTransition(.zoom(sourceID: book.id, in: space)) } label: {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        GeometryReader { box in BookCover(book: book, width: box.size.width) }.aspectRatio(1 / 1.42, contentMode: .fit).matchedTransitionSource(id: book.id, in: space)
                        Text(book.title).type(.detail).foregroundStyle(Color.ink).lineLimit(2, reservesSpace: true).multilineTextAlignment(.leading).accessibilityHidden(true)
                    }
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("book-\(book.id)")
            }
        }
    }
}
