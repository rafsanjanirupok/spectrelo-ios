import SpectreloCore
import SwiftUI

/// Every course and batch there is, free ones and those in the shop, as a page of its own.
struct AllCoursesPage: View {
    @Environment(AppModel.self) private var model
    var words = ""
    var body: some View {
        SmallPage(title: "Courses and batches", line: Text("Courses by tutors, and batches: lessons, books, exams and live classes.")) { AllCoursesList(words: words) }
            .refreshable { await model.courses.loadCatalogue(); await model.shop.load() }
    }
}

/// Batches first, then courses, with one search for both. The student's own open their home or their lessons.
struct AllCoursesList: View {
    private enum Only { case courses, batches }
    @Environment(AppModel.self) private var model
    @State var words = ""
    @State private var only: Only?
    @State private var subject: String?
    @State private var joining: String?
    @State private var trouble: SignInTrouble?
    var body: some View {
        let all = model.courses.catalogue
        VStack(alignment: .leading, spacing: Space.m) {
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else if model.shop.list == nil, let t = model.shop.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let list = all.value, let shop = model.shop.list { found(list, shop.products.filter { $0.kind == .batch }) } else if all.trouble == nil, model.shop.trouble == nil { WaitingRows(count: 3, hasPicture: true) }
        }
        .task(id: model.saved?.user.id) { await load() }
    }
    @ViewBuilder private func found(_ list: [ListedCourse], _ sold: [Product]) -> some View {
        FindField(text: $words, name: "Search courses, batches or tutors")
        FlowRow(spacing: Space.s) {
            Chip(name: "All", isOn: only == nil) { only = nil; subject = nil }.accessibilityIdentifier("kind-all")
            Chip(name: "courses.only", isOn: only == .courses) { only = .courses }.accessibilityIdentifier("kind-courses")
            Chip(name: "Batches", isOn: only == .batches) { only = .batches; subject = nil }.accessibilityIdentifier("kind-batches")
        }
        // A batch has no subject.
        let subjects = Set(list.compactMap(\.subject)).sorted()
        if only == .courses, subjects.count > 1 {
            FlowRow(spacing: Space.s) {
                Choice(text: Text("All"), isOn: subject == nil) { subject = nil }
                ForEach(subjects, id: \.self) { s in Choice(text: Text(verbatim: s), isOn: subject == s) { subject = subject == s ? nil : s } }
            }
        }
        let batches = only == .courses ? [] : sold.filter { $0.has(words) }
        let courses = only == .batches ? [] : list.filter { (subject == nil || $0.subject == subject) && $0.has(words) }
        if batches.isEmpty, courses.isEmpty { Text(words.isEmpty && subject == nil ? "No courses or batches to show yet." : "Nothing fits this.").type(.body).foregroundStyle(Color.muted).card() }
        if !batches.isEmpty { SectionTitle(title: "Batches", isFirst: true); ForEach(batches) { b in card(b) } }
        if !courses.isEmpty { SectionTitle(title: "courses.only", isFirst: batches.isEmpty); ForEach(courses) { c in card(c) } }
    }
    private func card(_ p: Product) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.m) {
                ProductCover(product: p, isTall: false, width: 112)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: p.title).type(.headline).foregroundStyle(Color.ink)
                    if let t = p.teacher { Text(verbatim: t).type(.detail).foregroundStyle(Color.muted) }
                    if let a = p.starts, let z = p.ends { Text("Runs from \(day(a)) to \(day(z))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    if p.isOwned { Label("Yours", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right) } else { PriceLine(product: p) }
                }
                Spacer(minLength: 0)
            }
            if p.isOwned || p.opensAsAdmin {
                NavigationLink(value: BatchPlace.home(p.id)) { Text("Open the batch") }.buttonStyle(MainButton()).accessibilityIdentifier("sold-open-\(p.id)")
            } else {
                Button { model.showsYou = false; model.shop.opens = p; model.tab = .shop } label: { Text("See the batch") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("sold-see-\(p.id)")
            }
        }
        .card().accessibilityElement(children: .contain).accessibilityIdentifier("sold-\(p.id)")
    }
    private func day(_ d: Date) -> Text { Text(d, format: .dateTime.day().month(.abbreviated).year()) }
    private func card(_ c: ListedCourse) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top, spacing: Space.m) {
                if let p = c.product { ProductCover(product: p, isTall: false, width: 112) } else { NameMark(name: c.title).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: c.title).type(.headline).foregroundStyle(Color.ink)
                    if let t = c.teacher { Text(verbatim: t).type(.detail).foregroundStyle(Color.muted) }
                    if let n = c.lessons { facts(n, c.minutes).type(.detail, digits: true).foregroundStyle(Color.muted) }
                    if c.isMine { Label("Yours", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right) } else if let p = c.product { PriceLine(product: p) } else { Text("Free").type(.headline).foregroundStyle(Color.brand) }
                }
                Spacer(minLength: 0)
            }
            if c.isFree, !c.isMine, let a = c.about { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted).lineLimit(3) }
            if c.isMine {
                Button { openLessons(c) } label: { Text("Open the lessons") }.buttonStyle(MainButton()).accessibilityIdentifier("listed-open-\(c.id)")
            } else if let p = c.product {
                Button { model.showsYou = false; model.shop.opens = p; model.tab = .shop } label: { Text("See the course") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("listed-see-\(c.id)")
            } else {
                Button { join(c) } label: { if joining == c.id { ProgressView().tint(Color.onBrand) } else { Text("Join free") } }.buttonStyle(MainButton()).disabled(joining != nil).accessibilityIdentifier("listed-join-\(c.id)")
            }
        }
        .card().accessibilityElement(children: .contain).accessibilityIdentifier("listed-\(c.id)")
    }
    private func facts(_ lessons: Int, _ minutes: Int) -> Text { minutes > 0 ? Text("\(lessons) lessons, \(minutes) min") : Text("\(lessons) lessons") }
    private func openLessons(_ c: ListedCourse) { if let mine = model.courses.all?.first(where: { $0.id == c.space }) { model.courses.pushes = mine } }
    private func join(_ c: ListedCourse) {
        joining = c.id
        trouble = nil
        Task {
            do {
                try await model.courses.ask { try await $0.joinFree(course: c.space, token: $1) }
                await model.courses.load()
                await load()
                openLessons(c)
            } catch { trouble = SignInTrouble(error, google: false) }
            joining = nil
        }
    }
    private func load() async {
        async let courses: Void = model.courses.loadCatalogue()
        if model.shop.list == nil { await model.shop.load() }
        await courses
    }
}

/// The way to every course, wherever courses are listed.
struct AllCoursesLink: View {
    var body: some View {
        NavigationLink { AllCoursesPage() } label: { LinkRow(symbol: "square.stack.3d.up.fill", subject: .chemistry, title: "See all courses and batches") { Text("Every one you can take, with search") } }.buttonStyle(.plain).rows().accessibilityIdentifier("all-courses")
    }
}
