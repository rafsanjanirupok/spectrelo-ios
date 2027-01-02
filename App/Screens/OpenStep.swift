import SpectreloCore
import SwiftUI

/// Opens what a step of a ready plan is about: the book at its page, the exam, the class or the lesson. Closing leads back to the plan.
struct OpenStep: View {
    let id: String, title: String
    private struct Cover: Identifiable { let place: StepPlace; var id: StepPlace { place } }
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @State private var isBusy = false
    @State private var cover: Cover?
    @State private var reads: Book?
    @State private var why: LocalizedStringResource?
    var body: some View {
        Button { Task { await open() } } label: {
            Group { if isBusy { ProgressView() } else { Text("Open it").type(.headline).foregroundStyle(Color.brand) } }.frame(minWidth: 64, minHeight: Size.tap).padding(.horizontal, Space.s).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(isBusy).accessibilityLabel(Text("Open \(Text(verbatim: title))")).accessibilityIdentifier("open-step-\(id)")
        .fullScreenCover(item: $cover) { StepCover(place: $0.place) }
        .reader($reads, in: space)
        .alert(Text(why ?? "That did not work. Try again."), isPresented: Binding { why != nil } set: { if !$0 { why = nil } }) { Button("OK") {} }
    }
    private func open() async {
        isBusy = true; defer { isBusy = false }
        do {
            switch try await model.planner.ask({ try await $0.place(ofStep: id, token: $1) }) {
            case .book(let b, let page):
                if !model.shelf.books.contains(where: { $0.id == b }) { await model.loadShelf() }
                guard var book = model.shelf.books.first(where: { $0.id == b }) else { why = "You cannot open this now."; return }
                book.at = page; reads = book
            case .practice: model.showsYou = false; model.tab = .exams
            case .some(let p): cover = Cover(place: p)
            case nil: why = "You cannot open this now."
            }
        } catch APIError.refused(403, _), APIError.refused(404, _) { why = "You cannot open this now."
        } catch { why = ReaderModel.words(error) }
    }
}

private struct StepCover: View {
    let place: StepPlace
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var path = NavigationPath()
    @State private var lesson: LessonPlace?
    var body: some View {
        NavigationStack(path: $path) {
            page.modifier(CoursePlaces(path: $path, tab: model.tab))
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("close-step") } }
        }
        .tint(.brand)
    }
    @ViewBuilder private var page: some View {
        switch place {
        case .exam(let c, let e): CourseExamDoor(place: CourseExamPlace(course: c, exam: e))
        case .lesson(let c, let l): let p = lesson ?? LessonPlace(course: c, lesson: l); LessonView(place: p) { lesson = $0 }.id(p)
        case .live(let c): BatchPlaceView(place: .part(.live, course: c, name: model.courses.course(c)?.title ?? ""))
        case .bankChapter(let id): BankStep(chapter: id)
        case .book, .practice: EmptyView()
        }
    }
}
/// The bank has to be here before one knows in which paper the chapter stands.
private struct BankStep: View {
    let chapter: String
    @Environment(AppModel.self) private var model
    var body: some View {
        ZStack {
            Color.paper.ignoresSafeArea()
            if let b = model.exams.bank {
                if let page = b.banks.lazy.compactMap({ bank in bank.papers.first { $0.chapters.contains { $0.id == chapter } }.map { BankPage.chapter(bank: bank.id, paper: $0.id, chapter: chapter) } }).first { BankPageView(page: page) }
                else { Text("You cannot open this now.").type(.body).foregroundStyle(Color.ink) }
            } else if let t = model.exams.trouble { TroubleCard(trouble: t) { Task { await model.exams.load() } }.padding(Space.page) } else { ProgressView() }
        }
        .task { if model.exams.bank == nil { await model.exams.load() } }
    }
}
