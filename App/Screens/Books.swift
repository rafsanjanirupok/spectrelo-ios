import SpectreloCore
import SwiftUI

struct BooksView: View {
    enum Order: String, CaseIterable { case subject, read, title
        var words: LocalizedStringResource { switch self { case .subject: "By subject"; case .read: "Last read"; case .title: "A to Z" } }
    }
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Namespace private var space
    @State private var path = NavigationPath()
    @State private var reads: Book?
    @State private var order = Order.subject
    @State private var chosen = BookPart.all

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.m) {
                    Picker(selection: Bindable(model.courses).isChosen.animation(Motion.quick)) { Text("Books").tag(false); Text("Courses and batches").tag(true) } label: { Text("Books or courses") }.pickerStyle(.segmented).accessibilityIdentifier("half")
                    if model.courses.isChosen { CoursesList() } else { booksHalf }
                }
                .page()
            }
            .refreshable { if model.courses.isChosen { await model.courses.load(); if model.courses.showsAll { await model.courses.loadCatalogue(); await model.shop.load() } } else { await model.loadShelf() } }
            .tabPage(model.courses.isChosen ? "Courses and batches" : "Books", line: headLine, count: 1) {
                ToolbarItem(placement: .topBarTrailing) {
                    if !model.courses.isChosen { Menu { Picker(selection: $order.animation(Motion.settle)) { ForEach(Order.allCases, id: \.self) { Text($0.words).tag($0) } } label: { Text("Sort books") }.pickerStyle(.inline) } label: { Image(systemName: "arrow.up.arrow.down") }
                        .accessibilityLabel(Text("Sort books")).accessibilityIdentifier("sort") }
                }
            }
            .navigationDestination(for: Book.self) { BookView(book: $0).navigationTransition(.zoom(sourceID: $0.id, in: space)) }
            .navigationDestination(for: OwnFilesPlace.self) { _ in OwnFilesPage() }
            .navigationDestination(for: WordsPlace.self) { _ in WordsInBooks() }
            .navigationDestination(for: Shelf.Folder.self) { FolderView(folder: $0, space: space) }
            .navigationDestination(for: FolderPlace.self) { FolderView(folder: $0.folder, space: space, part: $0.part) }
            .modifier(CoursePlaces(path: $path, tab: .books))
        }
        // From Today, and from the small window of a video.
        .onChange(of: model.courses.opens, initial: true) { _, c in if let c { model.courses.opens = nil; path = NavigationPath([c]) } }
        .onChange(of: model.courses.opensBatch, initial: true) { _, b in if let b { model.courses.opensBatch = nil; path = NavigationPath([BatchPlace.home(b)]) } }
        .onChange(of: model.shelf.opensFolder, initial: true) { _, f in if let f { model.shelf.opensFolder = nil; path = NavigationPath(model.shelf.path(to: f)) } }
        .onChange(of: model.shelf.opens, initial: true) { _, b in if let b { model.shelf.opens = nil; path = NavigationPath([b]) } }
        .onChange(of: model.courses.wanted) { _, p in if let p { model.courses.wanted = nil; model.courses.isChosen = true; model.tab = .books; path = NavigationPath(); if let c = model.courses.course(p.course) { path.append(c) }; path.append(p) } }
        .task(id: model.saved?.user.id) { if model.courses.all == nil { await model.courses.load() }; openForPictures() }
        .reader($reads, in: space)
        .onAppear {
            guard model.isDemo, path.isEmpty, reads == nil else { return }
            switch UserDefaults.standard.string(forKey: "screen") {
            case "book": path.append(Sample.books[0])
            case "folder": if let f = model.shelf.folders(in: model.shelf.folders(in: nil).first?.id).first { path.append(f) }
            case "reader": reads = Sample.books[0]
            case "files": path.append(OwnFilesPlace())
            case "kept": if let b = model.shelf.books.first(where: { $0.id == "u1" }) { path.append(b); if let e = b.ebook { model.keep(e) } }
            case "slides": reads = Shelf.madeUp.ebooks.first { $0.isAnimated && $0.access == .full }.map(Book.init)
            case "slides-sample": reads = Shelf.madeUp.ebooks.first { $0.isAnimated && $0.access == .preview }.map(Book.init)
            default: break
            }
        }
    }

    @ViewBuilder private var booksHalf: some View {
        let purchased = model.hasOwnBooks ? model.shelf.purchased : nil
        let kept = model.hasOwnBooks ? model.shelf.books.contains { model.kept.books[$0.id] != nil } : false
        let part: BookPart = chosen == .purchased && purchased == nil || chosen == .kept && !kept ? .all : chosen
        if purchased != nil || kept {
            FlowRow(spacing: Space.s) {
                Chip(name: "All ebooks", isOn: part == .all) { chosen = .all }.accessibilityIdentifier("books-all")
                if purchased != nil { Chip(name: "Purchased", isOn: part == .purchased) { chosen = .purchased }.accessibilityIdentifier("books-purchased") }
                if kept { Chip(name: "Saved", isOn: part == .kept) { chosen = .kept }.accessibilityIdentifier("books-kept") }
            }
        }
        if part != .all, let some = model.shelf.part(part, kept: model.kept) { if let t = model.shelf.trouble { ShelfTrouble(trouble: t) }; SomeBooks(shelf: some, part: part, order: order, space: space).id(part) } else { shelf }
    }
    @ViewBuilder private var shelf: some View {
        if let t = model.shelf.trouble, model.hasOwnBooks { ShelfTrouble(trouble: t) }
        if model.files.isOpen { NavigationLink(value: OwnFilesPlace()) { OwnFilesRow() }.buttonStyle(PressStyle()).accessibilityIdentifier("own-files") }
        if model.hasOwnBooks, model.shelf.books.contains(where: { $0.access == .full }) { NavigationLink(value: WordsPlace()) { LinkRow(symbol: "text.magnifyingglass", subject: .english, title: "Search in all your books") { Text("Find the page with a word") } }.buttonStyle(PressStyle()).rows().accessibilityIdentifier("search-books") }
        if let book = model.openBooks.first { OpenBook(book: book, space: space) { reads = book } }
        if model.hasOwnBooks, !model.shelf.isLoaded {
            if model.shelf.trouble == nil { WaitingRows() }
        } else if books.isEmpty {
            Text("No books yet").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 120)
        } else if order == .subject {
            let folders = model.hasOwnBooks ? model.shelf.folders(in: nil) : []
            if !folders.isEmpty { SectionTitle(title: "Folders"); FolderRows(folders: folders, counts: model.shelf.counts, part: .all) }
            ForEach(groups, id: \.id) { g in
                SectionTitle(title: g.books[0].group, trailing: Text("\(g.books.count) books"))
                BookShelf(books: g.books, space: space)
            }
        } else {
            SectionTitle(title: order.words, trailing: Text("\(books.count) books"))
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), spacing: Space.m)], spacing: Space.m) {
                ForEach(sorted) { book in
                    NavigationLink(value: book) {
                        GeometryReader { box in BookCover(book: book, width: box.size.width) }.aspectRatio(1 / 1.42, contentMode: .fit).matchedTransitionSource(id: book.id, in: space)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("book-\(book.id)")
                }
            }
        }
    }
    private var headLine: Text? {
        if model.courses.isChosen { return Text("Courses by tutors, and batches: lessons, books, exams and live classes.") }
        if model.hasOwnBooks, !model.shelf.isLoaded { return nil }
        let mine = books.count { $0.access != .locked }
        return Text("\(mine) books, \(model.openBooks.count) open now")
    }
    private func openForPictures() {
        guard model.isDemo, path.isEmpty, let c = model.courses.course("c1") else { return }
        switch UserDefaults.standard.string(forKey: "screen") {
        case "course": path.append(c)
        case "batch": path.append(BatchPlace.home("b1"))
        case "course-exam": path.append(c); path.append(CourseExamPlace(course: "c1", exam: "x1"))
        case "lesson": path.append(c); path.append(LessonPlace(course: "c1", lesson: "l2"))
        default: break
        }
    }
    private var books: [Book] { model.books }
    /// One shelf for each subject: ours in the usual order, a teacher's own words from A to Z. What can be read stands first.
    private var groups: [(id: String, books: [Book])] {
        let all = Dictionary(grouping: books.filter { $0.ebook?.folder == nil }, by: \.groupID)
        func place(_ b: Book) -> Int { switch b.access { case .full: 0; case .preview: 1; case .locked: 2 } }
        func rank(_ b: Book) -> Int { b.groupID.isEmpty ? 99 : Subject.allCases.firstIndex(of: b.subject) ?? 98 }
        return all.map { id, books in (id, (0...2).flatMap { p in books.filter { place($0) == p } }) }
            .sorted { a, b in let x = rank(a.books[0]), y = rank(b.books[0]); return x == y ? a.id.localizedStandardCompare(b.id) == .orderedAscending : x < y }
    }
    private var sorted: [Book] {
        if order == .read { let open = model.openBooks, ids = Set(open.map(\.id)); return open + books.filter { !ids.contains($0.id) } }
        func name(_ b: Book) -> String { var r = b.title; r.locale = locale; return String(localized: r) }
        return books.map { ($0, name($0)) }.sorted { $0.1.compare($1.1, options: .numeric, locale: locale) == .orderedAscending }.map(\.0)
    }
}

/// The books the student got, or those saved on this phone, in the folders they have on the whole shelf. A search, a subject or another order looks inside the folders too.
private struct SomeBooks: View {
    let shelf: Shelf, part: BookPart, order: BooksView.Order, space: Namespace.ID
    @Environment(AppModel.self) private var model
    @State private var words = ""
    @State private var subject: String?
    var body: some View {
        let books = shelf.ebooks.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        if books.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("No purchased ebooks yet").type(.heading).foregroundStyle(Color.ink)
                Text("Ebooks you get, and those that come with your batch, appear here.").type(.body).foregroundStyle(Color.muted)
                Button { model.shop.opensShelf = .books; model.tab = .shop } label: { Text("See ebooks in the shop") }.buttonStyle(MainButton()).accessibilityIdentifier("purchased-shop")
            }
            .card()
        } else {
            let subjects = Set(books.compactMap(\.subject)).sorted()
            FindField(text: $words, name: "Search your ebooks")
            if subjects.count > 1 {
                FlowRow(spacing: Space.s) {
                    Choice(text: Text("All"), isOn: subject == nil) { subject = nil }
                    ForEach(subjects, id: \.self) { s in Choice(text: Text(verbatim: s), isOn: subject == s) { subject = subject == s ? nil : s } }
                }
            }
            let isWhole = order == .subject && subject == nil && words.trimmingCharacters(in: .whitespaces).isEmpty
            let counts = isWhole ? shelf.counts : [:], folders = shelf.folders(in: nil).filter { counts[$0.id] != nil }
            let shown = sorted(isWhole ? shelf.loose : books.filter { subject == nil || $0.subject == subject })
            if !folders.isEmpty { SectionTitle(title: "Folders"); FolderRows(folders: folders, counts: counts, part: part, sizes: part == .kept ? shelf.sums { model.kept.books[$0.id]?.bytes ?? 0 } : [:]) }
            if shown.isEmpty, !folders.isEmpty { EmptyView() } else if shown.isEmpty { Text("Nothing fits this.").type(.body).foregroundStyle(Color.muted).card() } else {
                SectionTitle(title: part == .kept ? "Saved" : "Purchased", trailing: Text("\(shown.count) books"))
                BookGrid(books: shown, space: space)
            }
            if part == .kept, books.count > 1 { RemoveKept(ids: books.map(\.id), isFolder: false).buttonStyle(.plain) }
        }
    }
    /// They come from A to Z. Subjects stand together, or what was read last comes first.
    private func sorted(_ all: [Ebook]) -> [Ebook] {
        let found = words.trimmingCharacters(in: .whitespaces).isEmpty ? all : Shelf(ebooks: all).search(words)
        switch order {
        case .title: return found
        case .read: let read = Shelf(ebooks: found).reading, ids = Set(read.map(\.id)); return read + found.filter { !ids.contains($0.id) }
        case .subject:
            let groups: [String: [Ebook]] = Dictionary(grouping: found) { $0.subject ?? "" }
            // Books without a subject stand last.
            let names = groups.keys.filter { !$0.isEmpty }.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            return (names + [""]).flatMap { groups[$0] ?? [] }
        }
    }
}

/// A book's own cover, over the one we draw until it is here. The sign in the corner says when it is not all yours.
struct BookCover: View {
    let book: Book
    var width: CGFloat = 108
    @Environment(AppModel.self) private var model
    @State private var picture: UIImage?
    private var isAnimated: Bool { book.ebook?.isAnimated == true }
    var body: some View {
        let shown = picture ?? book.ebook.flatMap { model.shelf.ready($0) }
        Cover(title: book.title, subject: book.subject, motif: book.motif, width: width)
            .overlay { if let shown { Image(uiImage: shown).resizable().scaledToFill().frame(width: width, height: width * 1.42).clipShape(.rect(cornerRadius: max(8, width * 0.1))).transition(.opacity) } }
            .overlay(alignment: .bottomTrailing) {
                if book.access != .full, width >= 60 {
                    Group { if book.access == .locked { Image(systemName: "lock.fill").font(.footnote.weight(.semibold)).frame(width: 28, height: 28) } else { Text("Preview").type(.caption).padding(.horizontal, Space.s).frame(height: 28) } }
                        .foregroundStyle(.white).background(Color.night.opacity(0.86), in: .capsule).padding(Space.s).dynamicTypeSize(...DynamicTypeSize.large)
                }
            }
            // At the foot, where no title stands.
            .overlay(alignment: .bottomLeading) {
                if width >= 60 {
                    HStack(spacing: Space.xs) {
                        if isAnimated { Image(systemName: "play.rectangle.fill").font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Color.night.opacity(0.86), in: .circle) }
                        if model.kept.books[book.id] != nil { Image(systemName: "arrow.down").font(.footnote.weight(.semibold)).foregroundStyle(.white).frame(width: 28, height: 28).background(Color.night.opacity(0.86), in: .circle) }
                    }
                    // On a narrow cover the word "Preview" needs the whole foot: the signs stand over it.
                    .padding(Space.s).padding(.bottom, book.access == .preview && width < 140 ? 32 : 0).dynamicTypeSize(...DynamicTypeSize.large)
                }
            }
            .accessibilityElement(children: .ignore).accessibilityLabel(isAnimated ? Text("\(Text(book.title)), animated book") : Text(book.title)).accessibilityValue(book.access == .full ? model.kept.books[book.id] != nil ? Text("Also opens without internet") : Text(verbatim: "") : book.access == .locked ? Text("Locked") : Text("Preview"))
            .task(id: book.ebook?.cover) { if let e = book.ebook, e.cover != nil, shown == nil { let p = await model.cover(e); withAnimation(.easeOut(duration: 0.2)) { picture = p } } }
    }
}

struct FolderPlace: Hashable { let folder: Shelf.Folder, part: BookPart }

struct FolderRows: View {
    let folders: [Shelf.Folder], counts: [String: Int], part: BookPart
    /// The space they take, where they are saved.
    var sizes: [String: Int] = [:]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(folders) { f in
                NavigationLink(value: FolderPlace(folder: f, part: part)) {
                    HStack(spacing: Space.m) {
                        Image(systemName: "folder.fill").font(.title3).foregroundStyle(Color.brand).frame(width: 32).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: f.name).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            if let b = sizes[f.id] { BooksAndSize(count: counts[f.id] ?? 0, bytes: b) } else { Text("\(counts[f.id] ?? 0) books").type(.detail, digits: true).foregroundStyle(Color.muted) }
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("folder-\(f.id)")
                if f.id != folders.last?.id { RowLine(inset: 60) }
            }
        }
        .rows()
    }
}

/// A folder: the folders inside it, then its books as rows, because a hundred papers are told apart by their names.
struct FolderView: View {
    let folder: Shelf.Folder, space: Namespace.ID
    var part = BookPart.all
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var words = ""
    @State private var subject: String?
    var body: some View {
        let some = part == .all ? nil : model.shelf.part(part, kept: model.kept), counts = some?.counts ?? model.shelf.counts
        let under = (some ?? model.shelf.shown)?.all(under: folder.id) ?? [], subjects = part == .kept ? Set(under.compactMap(\.subject)).sorted() : [], chosen = subject.flatMap { subjects.contains($0) ? $0 : nil }
        let folders = !words.isEmpty || chosen != nil ? [] : (some?.folders(in: folder.id) ?? model.shelf.folders(in: folder.id)).filter { counts[$0.id] != nil }
        // A subject looks into the folders inside this one too.
        let ofSubject = Set(under.filter { $0.subject == chosen }.map(\.id))
        let books = chosen != nil && words.isEmpty ? model.shelf.books.filter { ofSubject.contains($0.id) } : model.shelf.books(in: folder.id, matching: words, only: chosen != nil ? ofSubject : some.map { Set($0.ebooks.map(\.id)) })
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                if words.isEmpty, part != .kept { KeepFolder(books: under).padding(.bottom, Space.m) }
                if subjects.count > 1 {
                    FlowRow(spacing: Space.s) { Choice(text: Text("All"), isOn: chosen == nil) { subject = nil }; ForEach(subjects, id: \.self) { s in Choice(text: Text(verbatim: s), isOn: chosen == s) { subject = chosen == s ? nil : s } } }.padding(.bottom, Space.m)
                }
                if !folders.isEmpty { FolderRows(folders: folders, counts: counts, part: part, sizes: part == .kept ? some?.sums { model.kept.books[$0.id]?.bytes ?? 0 } ?? [:] : [:]).padding(.bottom, Space.l) }
                ForEach(books) { b in
                    NavigationLink(value: b) {
                        HStack(spacing: Space.m) {
                            BookCover(book: b, width: 44).matchedTransitionSource(id: b.id, in: space)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(b.title).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                                if b.access == .full { PageLine(book: b) } else { Text(b.access == .locked ? "Locked" : "Preview").type(.detail).foregroundStyle(Color.muted) }
                            }
                            Spacer(minLength: 0)
                            if b.access == .locked { Image(systemName: "lock.fill").foregroundStyle(Color.muted).accessibilityHidden(true) }
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("book-\(b.id)")
                    .background(Color.card, in: UnevenRoundedRectangle(topLeadingRadius: b.id == books.first?.id ? Size.panel : 0, bottomLeadingRadius: b.id == books.last?.id ? Size.panel : 0, bottomTrailingRadius: b.id == books.last?.id ? Size.panel : 0, topTrailingRadius: b.id == books.first?.id ? Size.panel : 0))
                    .overlay(alignment: .bottom) { if b.id != books.last?.id { RowLine(inset: 72) } }
                }
                if books.isEmpty, !words.isEmpty { ContentUnavailableView.search(text: words) }
                if part == .kept, words.isEmpty, chosen == nil, !under.isEmpty { RemoveKept(ids: under.map(\.id), isFolder: true) { dismiss() }.buttonStyle(.plain).padding(.top, Space.l) }
            }
            .page()
        }
        .softEdges().background(Color.paper)
        .navigationTitle(Text(verbatim: folder.name)).navigationBarTitleDisplayMode(.inline)
        .modifier(Paced(page: "Folder")).searchable(text: $words, prompt: Text("Search in this folder"))
        .refreshable { await model.loadShelf() }
    }
}

/// The books as last seen stay; this says why they are not newer.
private struct ShelfTrouble: View {
    let trouble: SignInTrouble
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Space.m) {
            TroubleText(trouble: trouble).foregroundStyle(Color.ink)
            Button { Task { await model.loadShelf() } } label: { Text("Try again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("again")
        }
        .card(Space.m)
    }
}

/// The book that is open now: where the student stopped, and one step back into it.
struct OpenBook: View {
    let book: Book, space: Namespace.ID, open: () -> Void
    var body: some View {
        Button(action: open) {
            HStack(spacing: Space.l) {
                BookCover(book: book, width: 132).matchedTransitionSource(id: book.id, in: space)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Continue reading").type(.caption).foregroundStyle(book.subject.text)
                    Text(book.title).type(.heading).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                    PageLine(book: book)
                    Spacer(minLength: Space.s)
                    if book.pages > 0 { ProgressLine(part: book.part) }
                    Text("Read on").type(.headline).foregroundStyle(Color.onBrand).frame(maxWidth: .infinity, minHeight: Size.tap).background(Color.brand, in: .capsule).padding(.top, Space.s)
                }
            }
            .card(Space.m)
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("open-book")
    }
}

struct ProgressLine: View {
    let part: Double
    var body: some View {
        Capsule().fill(Color.track).frame(height: 8)
            .overlay { GeometryReader { box in Capsule().fill(Color.brand).frame(width: max(8, box.size.width * part)) } }
            .accessibilityElement().accessibilityValue(Text(part, format: .percent.precision(.fractionLength(0))))
    }
}

/// A row of covers that runs past the edge of the screen and stops at a cover.
struct BookShelf: View {
    let books: [Book], space: Namespace.ID
    var body: some View {
        ScrollView(.horizontal) {
            LazyHStack(spacing: Space.m) {
                ForEach(books) { book in
                    NavigationLink(value: book) { BookCover(book: book).matchedTransitionSource(id: book.id, in: space) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("book-\(book.id)")
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned).scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent).padding(.horizontal, -Space.l)
        .frame(height: 108 * 1.42)
    }
}

struct BookView: View {
    private let given: Book
    init(book: Book) { given = book }
    /// As it is on the shelf now: the page moves on while one reads.
    private var book: Book { given.ebook == nil ? given : model.shelf.books.first { $0.id == given.id } ?? given }
    @Environment(AppModel.self) private var model
    @State private var chapters: [OpenEbook.Chapter]?
    @State private var reads: Book?
    @Namespace private var space

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                BookCover(book: book, width: 190).matchedTransitionSource(id: book.id, in: space)
                    .shadow(color: Color.night.opacity(0.22), radius: 18, y: 12)
                    .padding(.top, Space.m).padding(.bottom, Space.xl).frame(maxWidth: .infinity)
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(book.group).type(.caption).foregroundStyle(book.subject.text)
                    Text(book.title).type(.title).foregroundStyle(Color.ink)
                    if let a = book.ebook?.author { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted) }
                    if book.ebook?.isAnimated == true { Label { Text("Animated book") } icon: { Image(systemName: "play.rectangle") }.type(.detail).foregroundStyle(Color.ink) }
                    PageLine(book: book)
                    if book.page > 0, book.pages > 0 { ProgressLine(part: book.part) }
                    if book.access == .preview, let n = book.ebook?.previewPages { (book.ebook?.isAnimated == true ? Text("You can see the first \(n) slides.") : Text("You can read the first \(n) pages.")).type(.body).foregroundStyle(Color.ink).padding(.top, Space.s) }
                    if book.access != .full, let from = book.ebook?.comesWith { Text("Comes with \(Text(verbatim: from))").type(.body).foregroundStyle(Color.ink).padding(.top, Space.s) }
                    if let e = book.ebook, e.mayKeep || model.kept.books[e.id] != nil { KeepRow(ebook: e) }
                    if let e = book.ebook, e.canDownload, !e.isAnimated, book.access == .full { SaveBook(ebook: e) }
                    if let about = book.ebook?.about { Text(verbatim: about).type(.body).foregroundStyle(Color.ink).padding(.top, Space.s) }
                    if let chapters { if !chapters.isEmpty { SectionTitle(title: "Inside"); ChapterRows(chapters: chapters, colour: book.subject.text) } }
                    if book.ebook == nil { SectionTitle(title: "Inside")
                    VStack(spacing: 0) {
                        ForEach(book.chapters.indices, id: \.self) { i in
                            HStack(spacing: Space.m) {
                                Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(book.subject.text).frame(width: 24)
                                Text(book.chapters[i]).type(.body).foregroundStyle(Color.ink)
                                Spacer()
                                Text(i * book.pages / book.chapters.count + 1, format: .number).type(.detail, digits: true).foregroundStyle(Color.muted)
                            }
                            .padding(.horizontal, Space.l).frame(minHeight: Size.button)
                            if i < book.chapters.count - 1 { RowLine(inset: 52) }
                        }
                    }
                    .rows() }
                }
                .padding(.horizontal, Space.page).padding(.bottom, Space.xl).readable()
            }
        }
        .background(alignment: .top) { LinearGradient(colors: [book.subject.light.opacity(0.5), .clear], startPoint: .top, endPoint: .bottom).frame(height: 420).ignoresSafeArea() }
        .background(Color.paper)
        .foot { Button { if book.access == .locked { model.getIt(book.id, or: book.ebook?.comesWith) } else { reads = book } } label: { Text(book.access == .locked ? "Get it" : book.page > 0 ? "Read on" : "Start reading") }.buttonStyle(MainButton()).accessibilityIdentifier("read") }
        .toolbarVisibility(.hidden, for: .tabBar)
        .reader($reads, in: space)
        .navigationBarTitleDisplayMode(.inline)
        // Chapters come below what is there already, so nothing moves under a finger.
        .task { if let e = book.ebook, let o = try? await model.open(e) { withAnimation(Motion.quick) { chapters = o.chapters } } }
    }
}

/// The whole book as a PDF, where its seller allows it.
private struct SaveBook: View {
    let ebook: Ebook
    @State private var file: URL?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let file { ShareLink(item: file) { Label("Save or share the PDF", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("share-book") } else {
                Button { get() } label: { HStack(spacing: Space.s) { Label("Download the PDF", systemImage: "square.and.arrow.down").type(.headline).foregroundStyle(Color.brand); if isBusy { ProgressView() } }.frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isBusy).accessibilityIdentifier("get-book")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .padding(.top, Space.xs)
    }
    private func get() { isBusy = true; trouble = nil; Task { do { let u = try await model.call { try await $0.copy(of: ebook, token: $1) }; withAnimation(Motion.quick) { file = u } } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}

struct WordsPlace: Hashable {}

/// Words looked up in every book the student has whole; a book opens at the first page that has them.
struct WordsInBooks: View {
    @State private var words = ""
    @State private var found: [BookWithWords]?
    @State private var trouble: SignInTrouble?
    @State private var reads: Book?
    @Namespace private var space
    @Environment(AppModel.self) private var model
    private var w: String { words.trimmingCharacters(in: .whitespaces) }
    var body: some View {
        SmallPage(title: "Search in all your books", line: Text("The books you have whole")) {
            FindField(text: $words, name: "Words to find")
            if w.count < 3 { Text("Type at least 3 characters.").type(.body).foregroundStyle(Color.muted) }
            else if let trouble { TroubleCard(trouble: trouble) { Task { await look() } } }
            else if let found {
                if found.isEmpty { EmptyCard(symbol: "text.magnifyingglass", words: "No book has these words. A scanned book cannot be searched.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(found) { b in
                            Button { open(b) } label: {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: b.title).type(.headline).foregroundStyle(Color.ink)
                                    Text(b.snippet.marked).type(.detail).foregroundStyle(Color.muted).lineLimit(3)
                                    Text("Page \(b.page), on \(b.pages) pages in all").type(.caption, digits: true).foregroundStyle(Color.brand)
                                }
                                .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.l).padding(.vertical, Space.m).contentShape(.rect)
                            }
                            .buttonStyle(.plain).matchedTransitionSource(id: b.id, in: space).accessibilityIdentifier("words-\(b.id)")
                            if b.id != found.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else { WaitingRows(hasPicture: false) }
        }
        .task(id: w) { found = nil; trouble = nil; guard w.count >= 3 else { return }; do { try await Task.sleep(for: .milliseconds(400)) } catch { return }; await look() }
        .reader($reads, in: space)
    }
    private func look() async {
        if model.isDemo { found = w.lowercased().hasPrefix("wav") ? model.shelf.books.compactMap(\.ebook).filter { $0.id == "u1" }.map { BookWithWords(id: $0.id, title: $0.title, pages: 3, page: 4, snippet: Snippet(quote: "made-up words about a wave")) } : []; return }
        let asked = w; do { let new = try await model.call { try await $0.books(with: asked, token: $1) }; if asked == w { found = new; trouble = nil } } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
    private func open(_ b: BookWithWords) { if var book = model.shelf.books.first(where: { $0.id == b.id }) { book.at = b.page; book.quote = b.snippet.match.isEmpty ? nil : b.snippet.match; reads = book } }
}

/// Where the student is, or how long the book is, as far as the server knows.
struct PageLine: View {
    let book: Book
    var body: some View {
        Group {
            if book.ebook?.isAnimated == true { if book.page > 0, book.pages > 0 { Text("Slide \(book.page) of \(book.pages)") } else if book.pages > 0 { Text("\(book.pages) slides") } }
            else if book.page > 0, book.pages > 0 { Text("Page \(book.page) of \(book.pages)") } else if book.page > 0 { Text("Page \(book.page)") } else if book.pages > 0 { Text("\(book.pages) pages") }
        }
        .type(.detail, digits: true).foregroundStyle(Color.muted)
    }
}

private struct ChapterRows: View {
    let chapters: [OpenEbook.Chapter], colour: Color
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(chapters.indices, id: \.self) { i in
                HStack(spacing: Space.m) {
                    Text(verbatim: chapters[i].title).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                    Text(chapters[i].page, format: .number).type(.detail, digits: true).foregroundStyle(colour)
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.button)
                if i < chapters.count - 1 { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

/// Says plainly that something is not in the app yet.
struct ComingNote: View {
    let title: LocalizedStringResource, text: LocalizedStringResource
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).type(.title).foregroundStyle(Color.ink)
            Text(text).type(.body).foregroundStyle(Color.muted)
            Spacer(minLength: Space.l)
            Button { dismiss() } label: { Text("Close") }.buttonStyle(MainButton())
        }
        .padding(Space.xl).padding(.top, Space.m).presentationDetents([.height(300), .medium]).presentationDragIndicator(.visible)
    }
}
