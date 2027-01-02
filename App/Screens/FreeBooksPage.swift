import SpectreloCore
import SwiftUI

/// Books anyone may share, each with its licence. One that is taken stands with the student's own files.
struct FreeBooksPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Namespace private var space
    @State private var books = Fetched<[FreeBook]>()
    @State private var words: String
    /// `words`: what the search found, so its book stands alone at first.
    init(words: String = "") { _words = State(initialValue: words) }
    @State private var reads: Book?
    @State private var takes: String?
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Free books", line: Text("Books with an open licence. Your page, marks and notes stay yours.")) {
            FetchedPart(part: books, again: load) { all in
                if all.isEmpty { EmptyCard(symbol: "books.vertical", words: "No free books yet. They come here once their licence is checked.") }
                if all.count > 6 || !words.isEmpty { FindField(text: $words, name: "Search the free books") }
                let shown = all.filter { b in words.isEmpty || b.title.localizedStandardContains(words) || b.author?.localizedStandardContains(words) == true }
                if shown.isEmpty, !all.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No book with these words.") }
                LazyVStack(spacing: Space.s) { ForEach(shown) { card($0) } }
            }
        }
        .task { if books.value == nil { await load() } }.refreshable { await load() }.says(say).reader($reads, in: space)
    }
    private func card(_ b: FreeBook) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(verbatim: b.title).type(.headline).foregroundStyle(Color.ink)
            if let a = b.author { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted) }
            if let a = b.about { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted).lineLimit(3) }
            HStack(spacing: Space.s) {
                Label { Text(verbatim: b.licence) } icon: { Image(systemName: "checkmark.seal") }
                if let p = b.pages { Text("\(p) pages") }
                if b.bytes > 0 { Text(Int64(b.bytes), format: .byteCount(style: .file)) }
            }
            .type(.caption, digits: true).foregroundStyle(Color.muted)
            HStack(spacing: Space.l) {
                if let u = b.source { Button { openURL(u) } label: { Text("Where it comes from").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityHint(Text("Leaves the app: \(Text(verbatim: u.host() ?? ""))")) }
                if let u = b.licenceLink { Button { openURL(u) } label: { Text("Its licence").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityHint(Text("Leaves the app: \(Text(verbatim: u.host() ?? ""))")) }
            }
            if let h = b.source?.host() ?? b.licenceLink?.host() { LeavesFor(h).type(.caption).foregroundStyle(Color.muted) }
            HStack(spacing: Space.s) {
                Button { take(b, opens: true) } label: { if takes == b.id { ProgressView().tint(Color.onBrand) } else { Text("Start reading") } }.buttonStyle(MainButton()).accessibilityIdentifier("free-read-\(b.id)")
                if b.mine == nil { Button { take(b, opens: false) } label: { Text("Add to my files") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("free-add-\(b.id)") }
            }
            .disabled(takes != nil)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card().accessibilityElement(children: .contain).matchedTransitionSource(id: "own-" + (b.mine ?? b.id), in: space)
    }
    private func load() async { do { books = Fetched(value: try await model.files.ask { try await $0.freeBooks(token: $1) }) } catch { books.trouble = SignInTrouble(error, google: false) } }
    private func take(_ b: FreeBook, opens: Bool) {
        takes = b.id
        Task {
            defer { takes = nil }
            do {
                let had = b.mine.flatMap { id in model.files.all?.first { $0.id == id } }
                let f: OwnFile
                if let had { f = had } else { f = try await model.files.ask { try await $0.take(free: b.id, token: $1) }; model.files.took(f) }
                if let i = books.value?.firstIndex(where: { $0.id == b.id }) { books.value?[i].mine = f.id }
                if opens { reads = Book(f) } else { say("It stands with your files now.") }
            } catch { say(error) }
        }
    }
}
