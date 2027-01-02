import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

/// The first questions from one lecture or chapter: a new file, or one that is there already.
struct FileQuestionsPart: View {
    let course: String?
    @Environment(AppModel.self) private var model
    @State private var picks = false
    @State private var says: LocalizedStringResource?
    /// The file questions are wanted from. A new one is read by the server first.
    @State private var wanted: String?
    @State private var drafts: DraftFrom?
    var body: some View {
        let files = model.files, ready = (files.all ?? []).filter { $0.hasText && $0.state == .ready }, now = files.all?.first { $0.id == wanted }
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Questions from one lecture or chapter").type(.headline).foregroundStyle(Color.ink)
            Text("Add the slides or a chapter as PDF or EPUB. With AI on, up to 10 questions are drafted from its first pages. You check them before you practise.").type(.detail).foregroundStyle(Color.muted)
            if let s = files.sending { SendingRow(sending: s) } else {
                Button { says = nil; picks = true } label: { Label("Choose a PDF or EPUB", systemImage: "doc.badge.plus") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(course == nil).accessibilityIdentifier("first-file")
                if !ready.isEmpty {
                    Menu { ForEach(ready.prefix(20)) { f in Button { wanted = nil; open(f) } label: { Text(verbatim: f.title) } } } label: { Label("Take one of my files", systemImage: "books.vertical").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                        .disabled(course == nil).accessibilityIdentifier("first-own-file")
                }
            }
            if let says { Text(says).type(.detail).foregroundStyle(Color.wrong) }
            if let now {
                if now.state == .working { HStack(spacing: Space.m) { ProgressView(); Text("Your file is being prepared").type(.body).foregroundStyle(Color.ink) } }
                else if now.state == .ready, now.hasText { Button { open(now) } label: { Label("Draft questions with AI", systemImage: "sparkles") }.buttonStyle(MainButton()).accessibilityIdentifier("first-draft") }
                else { Text("“\(Text(verbatim: now.title))” is in your files, but it has no words to draft from. It may be a scan.").type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("first-no-words") }
            }
        }
        .card()
        .task { if files.all == nil { await files.load() } }
        .task(id: files.arrived) { if files.arrived != nil { await files.follow() } }
        .onChange(of: files.arrived) { _, id in if let id { wanted = id } }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.pdf, .epub]) { r in
            guard case .success(let u) = r else { return }
            let c = FilesModel.copy(u); if let form = c.form { files.add(form, title: c.title, place: .init(course: course)) } else { says = c.trouble }
        }
        .sheet(item: $drafts) { DraftQuestionsSheet(from: $0) }
    }
    private func open(_ f: OwnFile) {
        var w = DraftWish(from: .file(f.id, pages: f.pages), course: course); w.count = 10; w.last = min(DraftWish.mostPages, max(1, f.pages ?? 1))
        drafts = DraftFrom(wish: w, title: f.title)
    }
}
