import SpectreloCore
import SwiftUI

struct SearchView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case all, lessons, books, mine, exams, shop, words
        var id: String { rawValue }
        var name: LocalizedStringResource { switch self { case .all: "All"; case .lessons: "Lessons"; case .books: "Books"; case .mine: "Mine"; case .exams: "Exams"; case .shop: "Shop"; case .words: "Dictionary" } }
    }
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.horizontalSizeClass) private var wide
    @Namespace private var space
    @State private var text = ""
    @State private var scope = Scope.all
    @State private var mine = Loaded<[OwnHit]>()
    @State private var free: [FreeBook]?
    @State private var reads: Book?
    @State private var path = NavigationPath()

    var body: some View {
        NavigationStack(path: $path) {
            Group { if text.trimmingCharacters(in: .whitespaces).isEmpty { subjects } else { results.safeAreaBar(edge: .top) { scopes } } }
                .tabPage("Search")
                .navigationDestination(for: Book.self) { BookView(book: $0).navigationTransition(.zoom(sourceID: $0.id, in: space)) }
                .navigationDestination(for: Product.self) { ItemView(given: $0) }
                .navigationDestination(for: Place.self) { $0.page(space) }
                .modifier(CoursePlaces(path: $path, tab: .search))
        }
        .task(id: LearningModel.key(model)) { await LearningModel.shared.loadDoors(model) }
        .task { if model.shop.list == nil { await model.shop.load() } }
        .task { if model.courses.all == nil { await model.courses.load() }; await model.courses.loadAllLessons() }
        .task(id: text) { await lookInOwn() }
        .reader($reads, in: space)
        .onSubmit(of: .search) { model.remember(text) }
        .searchable(text: $text, placement: field, prompt: Text("Lessons, books, exams"))
    }
    /// On iOS 27 the field stands under the title and would hide after a scroll: it stays. On iOS 26 it is at the thumb by itself on a phone; on an iPad it would be only an icon in the corner.
    private var field: SearchFieldPlacement { if #available(iOS 27, *) { return .navigationBarDrawer(displayMode: .always) }; if wide == .regular { return .navigationBarDrawer(displayMode: .always) }; return .automatic }

    private var recent: [String] { model.recent ?? (model.isDemo && model.hasSamples ? [found(Sample.books[0].title), found(Sample.books[4].title), Sample.words[0].id] : []) }

    private var subjects: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if !recent.isEmpty {
                    HStack(alignment: .firstTextBaseline) {
                        SectionTitle(title: "Recent", isFirst: true)
                        Button { withAnimation(Motion.quick) { model.recent = [] } } label: { Text("Clear").type(.detail).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap, alignment: .trailing).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("clear")
                    }
                    FlowRow(spacing: Space.s) {
                        ForEach(recent, id: \.self) { word in
                            Button { text = word } label: { Text(verbatim: word).type(.body).foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.card, in: .capsule) }.buttonStyle(PressStyle())
                        }
                    }
                }
                if let book = model.openBooks.first {
                    SectionTitle(title: "Go on where you left", isFirst: recent.isEmpty)
                    NavigationLink(value: book) {
                        HitRow(title: Text(book.title), line: book.ebook?.isAnimated == true ? Text("Slide \(book.page) of \(book.pages)") : Text("Page \(book.page) of \(book.pages)")) { BookCover(book: book, width: 38).matchedTransitionSource(id: book.id, in: space) }.card(Space.m)
                    }
                    .buttonStyle(PressStyle())
                }
                ForEach(Array(Place.groups.enumerated()), id: \.offset) { n, group in
                    let shown = group.places.filter(Place.all(model).contains)
                    if !shown.isEmpty {
                        SectionTitle(title: group.title, isFirst: n == 0 && recent.isEmpty && model.openBooks.isEmpty)
                        grid(shown)
                    }
                }
                // What no menu names, and last what is for other levels: for everybody, always in this list.
                ForEach([true, false], id: \.self) { front in
                    let some = doors.filter { $0.isFront == front }
                    if !some.isEmpty { SectionTitle(title: front ? "Exams, lists and plans" : "For other levels"); DoorRows(doors: some); if !front { LevelNote() } }
                }
                if !own.isEmpty { SectionTitle(title: "Browse by subject") }
                LazyVGrid(columns: tiles, spacing: Space.s) {
                    ForEach(own, id: \.name) { s in
                        Button { text = s.name } label: {
                            HStack(spacing: Space.m) {
                                MiniPrism(subject: s.subject).frame(width: 40, height: 28)
                                Text(verbatim: s.name).type(.headline).foregroundStyle(Color.ink).lineLimit(1).minimumScaleFactor(0.7)
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, Space.m).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner))
                        }
                        .buttonStyle(PressStyle())
                    }
                }
            }
            .page()
        }
    }

    /// Seven names do not fit side by side on a phone: they go sideways, whole.
    private var scopes: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Space.s) { ForEach(Scope.allCases) { s in Choice(text: Text(s.name), isOn: scope == s) { scope = s }.accessibilityIdentifier("scope-\(s.rawValue)") } }.padding(.horizontal, Space.l).padding(.vertical, Space.s)
        }
        .scrollIndicators(.hidden)
    }
    /// On a wide page the longest name fits in one line.
    private var tiles: [GridItem] { size.isAccessibilitySize ? [GridItem()] : [GridItem(.adaptive(minimum: wide == .regular ? 200 : 150), spacing: Space.s)] }
    private func grid(_ places: [Place]) -> some View {
        LazyVGrid(columns: tiles, spacing: Space.s) {
            ForEach(places) { p in
                PlaceLink(place: p) {
                    HStack(spacing: Space.m) {
                        Image(systemName: p.symbol).font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: 30, height: 30).background(p.light.light, in: .rect(cornerRadius: 8)).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(p.name).type(.headline).foregroundStyle(Color.ink).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(.leading)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.m).frame(minHeight: Size.row).background(Color.card, in: .rect(cornerRadius: Size.inner))
                }
                .buttonStyle(PressStyle())
            }
        }
    }

    /// The student's own subjects: of their books, their courses and their plan. Never a list of ours for somebody who studies something else.
    private var own: [(name: String, subject: Subject)] {
        if model.hasSamples { return Subject.allCases.map { (found($0.name), $0) } }
        let all = model.books.compactMap(\.ebook?.subject) + (model.courses.all ?? []).compactMap(\.subject) + model.day.subjects.map(\.name) + (model.day.shown?.day.tasks ?? []).compactMap(\.course?.name)
        var seen = Set<String>()
        return all.filter { seen.insert($0.lowercased()).inserted }.prefix(12).map { ($0, Subject(written: $0)) }
    }
    private var doors: [LevelDoor] { model.doors.filter { $0.place != nil } }
    private func found(_ r: LocalizedStringResource) -> String { var r = r; r.locale = locale; return String(localized: r) }
    private func matches(_ r: LocalizedStringResource...) -> Bool { let q = text.trimmingCharacters(in: .whitespaces); return r.contains { found($0).localizedStandardContains(q) } }

    /// Asked of the server a moment after the last letter; what is typed goes to our own server only.
    private func lookInOwn() async {
        let q = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard q.count >= 2, model.saved != nil || model.isDemo else { mine = Loaded(); return }
        try? await Task.sleep(for: .milliseconds(300)); guard !Task.isCancelled else { return }
        if free == nil { free = try? await model.files.ask { try await $0.freeBooks(token: $1) } }
        guard !Task.isCancelled else { return }
        do { let l = try await model.ai { try await $0.own(with: q, token: $1) }; if !Task.isCancelled { mine.take(l) } } catch { if !Task.isCancelled { mine.fail(error) } }
    }
    @ViewBuilder private func ownRow(_ h: OwnHit) -> some View {
        let row = HitRow(title: Text(verbatim: h.title), line: line(h)) { Dot(subject: Subject(written: h.subjectName ?? h.title), symbol: symbol(h.kind)) }
        switch h.kind {
        case .file: Button { Task { await open(h) } } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .question: NavigationLink { OwnQuestionPage(id: h.item) } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .group: NavigationLink { FoundClass(id: h.item) } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .course: NavigationLink { AllCoursesPage(words: h.title) } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .recording: NavigationLink { RecordingPage(id: h.item, from: h.at) } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .worksheet: NavigationLink { WorksheetPage(id: h.item) { _ in } } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .reference: NavigationLink { ReferencePage(id: h.item) { _ in } } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .oral: NavigationLink { OralSessionPage(id: h.item) } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .term: NavigationLink { OwnWordsPage() } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .link: NavigationLink { OwnLinksPage() } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .picture: NavigationLink { OwnPicturesPage() } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .questionSet: NavigationLink { QuestionSetsPage() } label: { row }.accessibilityIdentifier("own-\(h.id)")
        case .aim: if let s = h.subject { NavigationLink { AimsPage(course: s, name: h.subjectName ?? "") } label: { row }.accessibilityIdentifier("own-\(h.id)") }
        case .hurdle: if let s = h.subject { NavigationLink { HurdlesPage(course: s, name: h.subjectName ?? "") {} } label: { row }.accessibilityIdentifier("own-\(h.id)") }
        case .bankChapter, .chapterList, .readySet: if let p = h.place { SiteLink(place: p) { HitRow(title: Text(verbatim: h.title), line: h.line.map { Text(verbatim: $0) } ?? line(h), levels: h.others) { Dot(subject: LevelDoor.light(p), symbol: LevelDoor.symbol(p)) } }.accessibilityIdentifier("own-\(h.id)") }
        default: if let s = h.subject { NavigationLink { SubjectPage(id: s, name: h.subjectName ?? "", first: part(h.kind)) } label: { row }.accessibilityIdentifier("own-\(h.id)") }
        }
    }
    private func open(_ h: OwnHit) async {
        if model.files.all?.contains(where: { $0.id == h.item }) != true { await model.files.load() }
        if let f = model.files.all?.first(where: { $0.id == h.item && $0.opens }) { var b = Book(f); b.at = h.page; b.quote = h.page == nil ? nil : h.line; reads = b } else { tab() }
    }
    /// A file that cannot be read here still stands in its list, with the reason.
    private func tab() { model.courses.isChosen = false; model.tab = .books }
    private func part(_ k: OwnHit.Kind) -> SubjectPage.Part? { switch k { case .chapter: .chapters; case .note: .notes; case .doubt: .doubts; default: nil } }
    private func symbol(_ k: OwnHit.Kind) -> String { switch k { case .subject: "books.vertical"; case .chapter: "list.bullet"; case .note: "note.text"; case .doubt: "questionmark"; case .question: "checklist"; case .file: "doc.text"; case .group: "person.3"; case .aim: "target"; case .term: "character.book.closed"; case .link: "link"; case .reference: "text.book.closed"; case .recording: "waveform"; case .worksheet: "doc.plaintext"; case .hurdle: "flag.checkered"; case .questionSet: "rectangle.stack"; case .oral: "person.wave.2"; case .picture: "photo"; case .course: "play.rectangle"; case .bankChapter: "checklist"; case .chapterList: "text.badge.plus"; case .readySet: "shippingbox" } }
    private func line(_ h: OwnHit) -> Text {
        let kind: LocalizedStringResource = switch h.kind { case .subject: "Subject"; case .chapter: "Chapter"; case .note: "Note"; case .doubt: "Doubt"; case .question: "Question"; case .file: "File"; case .group: "Class"; case .course: "Course"; case .aim: "Learning goal"; case .term: "Glossary"; case .link: "Useful link"; case .reference: "Reference"; case .recording: "Recording"; case .worksheet: "Worksheet"; case .hurdle: "What's left"; case .questionSet: "Question set"; case .oral: "Oral exam practice"; case .picture: "Picture"; case .bankChapter: "Exam chapters"; case .chapterList: "Chapter lists"; case .readySet: "Question sets" }
        if let p = h.page { return Text("\(Text(kind)), page \(p)") }
        if h.kind != .subject, let s = h.subjectName { return Text("\(Text(kind)) in \(Text(verbatim: s))") }
        return Text(kind)
    }

    @ViewBuilder private var askAI: some View {
        if model.saved != nil || model.isDemo { NavigationLink { AskPage(typed: text) } label: { LinkRow(symbol: "questionmark.bubble.fill", subject: .biology, title: "Can’t find it? Ask AI") { Text(verbatim: text) } }.buttonStyle(.plain).accessibilityIdentifier("ask-empty") }
    }
    private func lessonHits(_ most: Int) -> [(course: Course, lesson: Lesson)] {
        Array((model.courses.all ?? []).lazy.flatMap { c in (model.courses.lessons[c.id] ?? []).lazy.filter { matches(TypeStyle.own($0.title)) }.map { (course: c, lesson: $0) } }.prefix(most))
    }
    @ViewBuilder private var results: some View {
        let books = scope == .all || scope == .books ? model.books.filter { matches($0.title, $0.group) } : []
        let courses = scope == .all || scope == .lessons ? (model.courses.all ?? []).filter { matches(TypeStyle.own($0.title), TypeStyle.own($0.tutor ?? "")) } : [], lessons = scope == .all || scope == .lessons ? lessonHits(scope == .all ? 6 : 60) : []
        let open = scope == .all || scope == .books ? Array((free ?? []).filter { matches(TypeStyle.own($0.title), TypeStyle.own($0.author ?? "")) }.prefix(5)) : []
        let exams = scope == .all || scope == .exams ? (model.exams.list?.chapters ?? []).filter { matches(TypeStyle.own($0.title), $0.subject.name) } : []
        let shop = scope == .all || scope == .shop ? model.shop.list?.search(text) ?? [] : [], items = shop.filter { ShopList.isNamed($0, by: text) }, itemsInside = shop.filter { !ShopList.isNamed($0, by: text) }
        let words = model.hasSamples && (scope == .all || scope == .words) ? Sample.words.filter { $0.id.localizedStandardContains(text) || matches($0.meaning) } : []
        let all = mine.value ?? [], site = scope == .all || scope == .exams ? all.filter(\.kind.isSite) : [], found = scope == .all || scope == .exams ? doors.filter { $0.matches(text) } : []
        let most = scope == .all ? 6 : scope == .mine ? Int.max : 0, own = Array(all.filter { !$0.kind.isSite && $0.isNamed }.prefix(most)), ownInside = Array(all.filter { !$0.kind.isSite && !$0.isNamed }.prefix(most)), isLooking = scope == .mine && model.saved != nil && mine.value == nil && text.trimmingCharacters(in: .whitespaces).count >= 2
        let places = scope == .all ? Array(Place.all(model).filter { $0.matches(text, in: locale) }.prefix(6)) : []
        let hasNothing = site.isEmpty && found.isEmpty && places.isEmpty && books.isEmpty && open.isEmpty && courses.isEmpty && lessons.isEmpty && exams.isEmpty && shop.isEmpty && words.isEmpty && own.isEmpty && ownInside.isEmpty
        // What was found only inside a text comes after every name, and says so when there was a name.
        let isSecond = !(places.isEmpty && books.isEmpty && open.isEmpty && courses.isEmpty && lessons.isEmpty && exams.isEmpty && items.isEmpty && words.isEmpty && own.isEmpty && found.isEmpty && !site.contains(where: \.isNamed))
        if hasNothing, !isLooking, model.hasSamples || !(scope == .all || scope == .words) {
            ScrollView { VStack(spacing: Space.l) { ContentUnavailableView.search(text: text); askAI.rows(); LevelNote() }.padding(.horizontal, Space.l) }
        } else {
            List { Group {
                if !places.isEmpty { Section { ForEach(places) { p in PlaceLink(place: p) { HitRow(title: Text(p.name), line: p.line.map { Text($0) } ?? Text("In this app")) { Dot(subject: p.light, symbol: p.symbol) } } } } header: { Text("Features").type(.caption) } }
                if !courses.isEmpty { Section { ForEach(courses) { c in NavigationLink(value: c) { HitRow(title: Text(verbatim: c.title), line: c.lessons.map { Text("\($0.total) lessons") } ?? Text("Course")) { Dot(subject: c.colour, symbol: "play.rectangle.fill") } }.accessibilityIdentifier("hit-course-\(c.id)") } } header: { Text("Courses").type(.caption) } }
                if !lessons.isEmpty { Section { ForEach(lessons, id: \.lesson.id) { h in NavigationLink(value: LessonPlace(course: h.course.id, lesson: h.lesson.id)) { HitRow(title: Text(verbatim: h.lesson.title), line: Text(verbatim: h.course.title)) { Dot(subject: h.course.colour, symbol: h.lesson.video == .none ? "text.alignleft" : "play.fill") } }.accessibilityIdentifier("hit-lesson-\(h.lesson.id)") } } header: { Text("Lessons").type(.caption) } }
                if !books.isEmpty { Section { ForEach(books) { b in NavigationLink(value: b) { HitRow(title: Text(b.title), line: Text(b.group)) { BookCover(book: b, width: 38).matchedTransitionSource(id: b.id, in: space) } } } } header: { Text("Books").type(.caption) } }
                if !open.isEmpty { Section { ForEach(open) { b in NavigationLink { FreeBooksPage(words: b.title) } label: { HitRow(title: Text(verbatim: b.title), line: Text(verbatim: b.author ?? b.licence)) { Dot(subject: .english, symbol: "gift.fill") } }.accessibilityIdentifier("free-\(b.id)") } } header: { Text("Free books").type(.caption) } }
                ownHits(own, isSecond: false)
                if isLooking { Section { if let t = mine.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) } else { ProgressView().frame(maxWidth: .infinity, minHeight: Size.tap) } } }
                if !exams.isEmpty { Section { ForEach(exams) { e in Button { model.tab = .exams } label: { HitRow(title: Text(verbatim: e.title), line: Text("\(Text("\(e.count ?? 0) questions")), \((e.count ?? 0) * 2) min")) { Dot(subject: e.subject, symbol: "checklist") } } } } header: { Text("Exams").type(.caption) } }
                siteHits(found.filter(\.isFront), site.filter { $0.isNamed && $0.others.isEmpty }, title: "Exams, lists and plans")
                shopHits(items, isSecond: false)
                if !words.isEmpty { Section { ForEach(words) { w in HitRow(title: Text(verbatim: w.id), line: Text(w.meaning)) { Dot(subject: .english, symbol: "character.book.closed") } } } header: { Text("Dictionary").type(.caption) } }
                siteHits(found.filter { !$0.isFront }, site.filter { $0.isNamed && !$0.others.isEmpty }, title: "For other levels")
                // After every name: it has a row also when it knows no such word.
                if !model.hasSamples, scope == .all || scope == .words { DictionaryResults(query: text) }
                ownHits(ownInside, isSecond: isSecond)
                siteHits([], site.filter { !$0.isNamed && $0.others.isEmpty }, title: "Exams, lists and plans", isSecond: isSecond)
                shopHits(itemsInside, isSecond: isSecond)
                siteHits([], site.filter { !$0.isNamed && !$0.others.isEmpty }, title: "For other levels", isSecond: isSecond)
                if hasNothing { Section { askAI.listRowInsets(EdgeInsets()) } }
                // A level picked by mistake is put right from here.
                if hasNothing || found.contains(where: { !$0.isFront }) || site.contains(where: { !$0.others.isEmpty }) { Section { LevelNote() } }
                if model.saved != nil || model.isDemo, scope == .all || scope == .mine, text.trimmingCharacters(in: .whitespaces).count >= 3 {
                    Section { NavigationLink { AssistantPage(typed: text) } label: { HitRow(title: Text("Ask the assistant"), line: Text(verbatim: text)) { Dot(subject: .biology, symbol: "sparkles") } }.accessibilityIdentifier("ask-typed") }
                }
            }.listRowBackground(Color.card) }
            .scrollContentBackground(.hidden)
        }
    }
}

extension SearchView {
    /// The app's own places and what is inside them: the student's level in one part, the others' after everything else.
    @ViewBuilder private func siteHits(_ doors: [LevelDoor], _ hits: [OwnHit], title: LocalizedStringResource, isSecond: Bool = false) -> some View {
        if !doors.isEmpty || !hits.isEmpty {
            Section {
                ForEach(doors) { d in if let p = d.place { SiteLink(place: p) { HitRow(title: Text(verbatim: d.title), line: Text(verbatim: d.hint), levels: d.isFront ? [] : d.levels) { Dot(subject: d.light, symbol: d.symbol) } }.accessibilityIdentifier("door-\(d.id)") } }
                ForEach(hits) { ownRow($0) }
            } header: { heading(title, isSecond) }
        }
    }
    @ViewBuilder private func ownHits(_ hits: [OwnHit], isSecond: Bool) -> some View {
        if !hits.isEmpty { Section { ForEach(hits) { ownRow($0) } } header: { heading("Your own things", isSecond) } }
    }
    @ViewBuilder private func shopHits(_ items: [Product], isSecond: Bool) -> some View {
        if !items.isEmpty { Section { ForEach(items) { i in NavigationLink(value: i) { HitRow(title: Text(verbatim: i.title), line: i.hasAll ? Text("Yours") : i.isMonthlyOnly ? Text("\((i.perMonth ?? i.price()).text(locale)) a month") : Text(verbatim: i.price().text(locale))) { ProductCover(product: i, isTall: true, width: 38) } } } } header: { heading("Shop", isSecond) } }
    }
    private func heading(_ title: LocalizedStringResource, _ isSecond: Bool) -> some View { (isSecond ? Text("\(Text(title)) · \(Text("Also found"))") : Text(title)).type(.caption) }
}

/// A class from the search, opened once the student's classes are here.
struct FoundClass: View {
    let id: String
    @Environment(AppModel.self) private var model
    var body: some View {
        if let r = model.classes.all.value?.first(where: { $0.id == id }) { ClassView(desk: model.classes.desk(r)) } else {
            SmallPage(title: "Class", line: Text(verbatim: "")) {
                if let t = model.classes.all.trouble { TroubleCard(trouble: t) { Task { await model.classes.load() } } } else if model.classes.all.value != nil { EmptyCard(symbol: "person.3", words: "You are not in this class any more.") } else { WaitingRows(count: 2, hasPicture: false) }
            }
            .task { await model.classes.load() }
        }
    }
}

/// A small prism sending out one colour.
private struct MiniPrism: View {
    let subject: Subject
    var body: some View {
        Canvas { c, size in
            let h = size.height, mid = size.width * 0.34
            c.fill(Path { $0.addLines([CGPoint(x: mid, y: h * 0.38), CGPoint(x: size.width, y: h * 0.12), CGPoint(x: size.width, y: h * 0.88), CGPoint(x: mid, y: h * 0.62)]) }, with: .color(subject.light))
            c.fill(Path { $0.addLines([CGPoint(x: mid, y: 0), CGPoint(x: mid + h * 0.48, y: h / 2), CGPoint(x: mid, y: h), CGPoint(x: mid - h * 0.48, y: h / 2)]); $0.closeSubpath() }, with: .color(.brand))
        }
        .flipsForRightToLeftLayoutDirection(true).accessibilityHidden(true)
    }
}

private struct Dot: View {
    let subject: Subject, symbol: String
    var body: some View { Image(systemName: symbol).font(.body.weight(.semibold)).foregroundStyle(Color.night).frame(width: 38, height: 38).background(subject.light, in: .rect(cornerRadius: 11)) }
}

private struct HitRow<Lead: View>: View {
    let title: Text, line: Text
    var levels: [StudyStage] = []
    @ViewBuilder let lead: Lead
    var body: some View {
        HStack(spacing: Space.m) {
            lead.accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { title.type(.headline).foregroundStyle(Color.ink); line.type(.detail).foregroundStyle(Color.muted); if !levels.isEmpty { LevelMark(levels: levels).padding(.top, Space.xs) } }
        }
    }
}
