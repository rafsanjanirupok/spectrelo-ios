import PhotosUI
import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

struct OwnFilesPlace: Hashable {}

/// The way in from Books.
struct OwnFilesRow: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "doc.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: 30, height: 30).background(Subject.maths.light, in: .rect(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text("My files").type(.headline).foregroundStyle(Color.ink)
                if let s = model.files.sending, s.trouble == nil { Text("Adding, \(Text(s.part, format: .percent.precision(.fractionLength(0))))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                else if let n = model.files.all?.count, n > 0 { Text("\(n) files").type(.detail, digits: true).foregroundStyle(Color.muted) }
                else { Text("Read your own PDF files here").type(.detail).foregroundStyle(Color.muted) }
            }
            Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .card(Space.m).contentShape(.rect)
        .task { if model.files.all == nil { await model.files.load() } }
    }
}

struct OwnFilesPage: View {
    /// Only the files of this chapter, from a planned session.
    var chapter: String?
    var chapterName: String?
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @Environment(\.openURL) private var openURL
    @Namespace private var space
    @State private var reads: Book?
    @State private var picks = false
    /// The file that gets a newer version; nil: a new file.
    @State private var renews: OwnFile?
    @State private var scans = false
    @State private var takesPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isMaking = false
    @State private var says: LocalizedStringResource?
    @State private var drafts: DraftFrom?
    @State private var packs: PackFrom?
    /// The file of the study pack, and the page of it to open once the sheet is gone.
    @State private var packed: OwnFile?
    @State private var wanted: Int?
    @State private var edits: FileEdit?
    /// A scan whose words are to be read.
    @State private var scan: OwnFile?
    /// The subject whose files are shown; nil: all.
    @State private var only: String?
    @State private var turn = 0
    static let most = 300 << 20, mostPhotos = 40

    var body: some View {
        let files = model.files
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if let says { Text(says).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("files-trouble") }
                if isMaking { HStack(spacing: Space.m) { ProgressView(); Text("Making one PDF of your pages").type(.body).foregroundStyle(Color.ink) }.card(Space.m) }
                if let s = files.sending { SendingRow(sending: s) }
                if let t = files.trouble { HStack(spacing: Space.m) { TroubleText(trouble: t).foregroundStyle(Color.ink); Button { Task { await files.load() } } label: { Text("Try again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) } }.card(Space.m) }
                if let all = files.all {
                    if all.isEmpty, files.sending == nil {
                        VStack(spacing: Space.s) {
                            Text("Your own files stand here").type(.heading).foregroundStyle(Color.ink)
                            Text("Add a PDF, or photograph pages of your notes. The app remembers your page, also on the website.").type(.body).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, Space.xl)
                    }
                    if chapter == nil { NavigationLink { FreeBooksPage() } label: { LinkRow(symbol: "gift.fill", subject: .english, title: "Free books") { Text("With an open licence, to read here") } }.buttonStyle(PressStyle()).accessibilityIdentifier("free-books") }
                    if model.saved != nil, all.contains(where: \.hasText) {
                        NavigationLink { AssistantPage() } label: { LinkRow(symbol: "sparkles", subject: .biology, title: "Ask about my files") { Text("Answers from your own pages") } }.buttonStyle(PressStyle()).accessibilityIdentifier("ask-files")
                        NavigationLink { PacketPage() } label: { LinkRow(symbol: "shippingbox.fill", subject: .physics, title: "Export for NotebookLM") { Text("One file for NotebookLM and others") } }.buttonStyle(PressStyle()).accessibilityIdentifier("files-packet")
                    }
                    let subjects = Dictionary(all.compactMap(\.course).map { ($0.id, $0.name) }) { a, _ in a }.sorted { $0.value.localizedStandardCompare($1.value) == .orderedAscending }
                    if !subjects.isEmpty, all.count > 1, chapter == nil {
                        FlowRow(spacing: Space.s) { Choice(text: Text("All"), isOn: only == nil) { only = nil }; ForEach(subjects, id: \.key) { s in Choice(text: Text(verbatim: s.value), isOn: only == s.key) { only = s.key }.accessibilityIdentifier("only-\(s.key)") } }
                    }
                    let shown = all.filter { f in (only == nil || f.course?.id == only) && (chapter == nil || f.chapter?.id == chapter) }
                    if shown.isEmpty, let chapterName { EmptyCard(symbol: "doc", words: "No file of this chapter yet: \(chapterName). Add one, then choose its subject and chapter.") }
                    LazyVStack(spacing: Space.s) { ForEach(shown) { f in row(f) } }
                    if chapter == nil { AwayList(turn: "files \(turn)", list: { try await files.ask { try await $0.awayFiles(token: $1) } }, bring: { id in try await files.ask { try await $0.put(file: id, away: false, token: $1) } }) { await files.load() } }
                } else if files.trouble == nil { WaitingRows() }
                Text("Only you see these files. Add only what you may use.").type(.caption).foregroundStyle(Color.muted)
            }
            .padding(Space.page).readable()
        }
        .background(Color.paper).softEdges().navigationTitle(Text("My files")).navigationBarTitleDisplayMode(.inline)
        .refreshable { await files.load() }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { add } }
        .overlay(alignment: .bottom) { if let g = files.gone { GoneNote(title: g.title) } }
        .task { if files.all == nil { await files.load() }; await files.follow() }
        .task(id: files.arrived) { if files.arrived != nil { await files.follow() } }
        .reader($reads, in: space)
        .navigationDestination(item: $scan) { ScanPageReader(file: $0) }
        .fileImporter(isPresented: $picks, allowedContentTypes: renews == nil ? [.pdf, .epub] : [.pdf]) { r in if case .success(let u) = r { take(u) } }
        .fullScreenCover(isPresented: $scans) { PageScanner { make($0) }.ignoresSafeArea() }
        .photosPicker(isPresented: $takesPhotos, selection: $photos, maxSelectionCount: Self.mostPhotos, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, p in guard !p.isEmpty else { return }; photos = []; isMaking = true; Task { make(await Pages.pictures(p)) } }
        .sheet(item: $edits) { FileEditor(edit: $0) }
        .sheet(item: $drafts) { DraftQuestionsSheet(from: $0) }
        .sheet(item: $packs, onDismiss: openPage) { StudyPackSheet(from: $0) { p in if case .page(let n) = p { wanted = n } } }
        .onChange(of: files.all?.contains { $0.course?.id == only }) { _, still in if still == false { only = nil } }
        .sensoryFeedback(.success, trigger: files.arrived) { _, new in new != nil }
    }

    private func openPage() { if let f = packed, let n = wanted, f.opens { var b = Book(f); b.at = n; reads = b }; wanted = nil }
    private var add: some View {
        Menu {
            Button { says = nil; renews = nil; picks = true } label: { Label("Choose a PDF or EPUB", systemImage: "doc.badge.plus") }
            if PageScanner.isHere { Button { says = nil; scans = true } label: { Label("Scan pages", systemImage: "doc.viewfinder") } }
            Button { says = nil; takesPhotos = true } label: { Label("Pages from my photos", systemImage: "photo.on.rectangle") }
            Button { says = nil; edits = FileEdit(file: nil) } label: { Label("Link to an online book", systemImage: "link") }.accessibilityIdentifier("add-link")
        } label: { Image(systemName: "plus") }
        .disabled(model.files.sending != nil || isMaking).accessibilityLabel(Text("Add a file")).accessibilityIdentifier("add-file")
    }

    private func row(_ f: OwnFile) -> some View {
        let book = Book(f)
        return HStack(spacing: Space.s) {
            Button { if let u = f.link { openURL(u) } else { reads = book } } label: {
                HStack(spacing: Space.m) {
                    Cover(title: book.title, subject: book.subject, motif: book.motif, width: 48).matchedTransitionSource(id: book.id, in: space).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: f.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                        if let c = f.course { Text(verbatim: [c.name, f.chapter?.name].compactMap { $0 }.joined(separator: " · ")).type(.detail).foregroundStyle(book.subject.text).lineLimit(1) }
                        line(f).type(.detail, digits: true).foregroundStyle(Color.muted).multilineTextAlignment(.leading)
                        if f.opensWords ? f.progress > 0 : f.opens && book.page > 0 && book.pages > 0 { ProgressLine(part: f.opensWords ? f.progress : book.part).padding(.top, Space.xs) }
                        KeptLine(id: book.id)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle()).disabled(!f.opens && f.link == nil).accessibilityIdentifier("file-\(f.id)")
            Menu {
                Button { edits = FileEdit(file: f) } label: { Label("Name and subject", systemImage: "pencil") }
                if f.hasText { Button { packs = PackFrom(wish: PackWish(from: .file(f.id, pages: f.pages), course: f.course?.id, page: f.page ?? 1), title: f.title); packed = f } label: { Label("Make a study pack", systemImage: "list.bullet.rectangle") }.accessibilityIdentifier("pack-\(f.id)"); Button { drafts = DraftFrom(wish: DraftWish(from: .file(f.id, pages: f.pages), course: f.course?.id, page: f.page ?? 1), title: f.title) } label: { Label("Draft questions with AI", systemImage: "sparkles") }.accessibilityIdentifier("draft-from-file") }
                if f.isScan { Button { reads = nil; scan = f } label: { Label("Make searchable", systemImage: "text.viewfinder") }.accessibilityIdentifier("scan-\(f.id)") }
                if f.kind == .pdf { Button { says = nil; renews = f; picks = true } label: { Label("Add a newer version", systemImage: "arrow.triangle.2.circlepath") }.disabled(model.files.sending != nil).accessibilityIdentifier("renew-\(f.id)") }
                if model.kept.books[book.id] != nil { Button { model.kept.remove(book.id) } label: { Label("Remove from this phone", systemImage: "minus.circle") }.accessibilityIdentifier("unkeep-\(f.id)") }
                else if model.kept.coming[book.id] != nil { Button { model.kept.stop(book.id) } label: { Label("Stop saving", systemImage: "stop.circle") } }
                else if f.opens { Button { model.keep(f) } label: { Label("Save for reading without internet", systemImage: "arrow.down.circle") }.accessibilityIdentifier("keep-\(f.id)") }
                Button { Task { await model.files.putAway(f); turn += 1 } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                Button(role: .destructive) { Task { await model.files.trash(f) } } label: { Label("Move to the trash", systemImage: "trash") }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("More for \(Text(verbatim: f.title))")).accessibilityIdentifier("more-\(f.id)")
        }
        .card(Space.m)
    }
    @ViewBuilder private func line(_ f: OwnFile) -> some View {
        switch (f.kind, f.state) {
        case (.link, _): LeavesFor(f.link?.host())
        case (_, .working): Text("Your file is being prepared")
        case (_, .locked): Text("This PDF asks for its password when you open it.")
        case (_, .protected): Text("This file is protected by its publisher and cannot be opened.")
        case (_, .broken), (_, .failed): Text("This file cannot be read. Add it again, or another copy.")
        case (.epub, .ready): if f.progress > 0 { Text("\(Text(f.progress, format: .percent.precision(.fractionLength(0)))) read") } else { Text("Not begun yet") }
        case (_, .ready): PageLine(book: Book(f))
        }
    }

    private func take(_ u: URL) {
        let c = FilesModel.copy(u), old = renews; renews = nil
        guard let form = c.form else { says = c.trouble; return }
        model.files.add(form, title: old?.title ?? c.title, renews: old)
    }
    private func make(_ pages: [UIImage]) {
        guard !pages.isEmpty else { isMaking = false; return }
        isMaking = true
        Task {
            let mine = URL.temporaryDirectory.appending(path: UUID().uuidString + ".pdf")
            defer { isMaking = false }
            do { try await Pages.pdf(pages, to: mine) } catch { says = "That did not work. Try again."; return }
            var words: LocalizedStringResource = "Notes, \(Date.now.formatted(.dateTime.day().month(.wide).locale(locale)))"; words.locale = locale
            send(mine, String(localized: words))
        }
    }
    private func send(_ u: URL, _ title: String, renews: OwnFile? = nil) { model.files.add(.init(field: "file", name: "file.pdf", type: "application/pdf", source: .file(u)), title: title, renews: renews) }
}

struct SendingRow: View {
    let sending: FilesModel.Sending
    @Environment(AppModel.self) private var model
    @State private var asks = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(verbatim: sending.name).type(.headline).foregroundStyle(Color.ink).lineLimit(2)
            if let t = sending.trouble {
                TroubleText(trouble: t).foregroundStyle(Color.wrong)
                HStack(spacing: Space.l) {
                    Button { model.files.again() } label: { Text("Try again").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                    Button { model.files.stop() } label: { Text("Remove").type(.headline).foregroundStyle(Color.muted).frame(minHeight: Size.tap).contentShape(.rect) }
                }
            } else {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Group { if sending.part >= 1 { Text("It is there. Your file is being prepared.") } else { Text("Adding, \(Text(sending.part, format: .percent.precision(.fractionLength(0))))") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                        ProgressLine(part: sending.part)
                    }
                    Button { asks = true } label: { Text("Stop").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                        .confirmationDialog(Text("Stop adding this file?"), isPresented: $asks, titleVisibility: .visible) { Button("Stop", role: .destructive) { model.files.stop() } }
                }
            }
        }
        .card(Space.m).accessibilityIdentifier("sending")
    }
}

private struct GoneNote: View {
    let title: String
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Space.m) {
            Text("\(Text(verbatim: title)) is in the trash").type(.detail).foregroundStyle(Color.ink).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            Button { Task { await model.files.bringBack() } } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("undo-file")
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.xs).glassEffect(.regular, in: .rect(cornerRadius: Size.panel)).padding(Space.l)
        .transition(.move(edge: .bottom).combined(with: .opacity))
        .task(id: title) { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { model.files.forgetGone() } }
    }
}

struct FileEdit: Identifiable { let id = UUID(); let file: OwnFile? }

/// The name of a file, and the subject and chapter it belongs to; or a new link with the same.
private struct FileEditor: View {
    let edit: FileEdit
    @State private var name = ""
    @State private var address = "https://"
    @State private var course: String?
    @State private var chapter: String?
    @State private var chapters: [SubjectChapter] = []
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private var link: URL? { URL(string: address.trimmingCharacters(in: .whitespaces).replacing(/^https?:\/\/(?=https?:\/\/)/.ignoresCase(), with: "")).flatMap { ["http", "https"].contains($0.scheme?.lowercased()) && $0.host()?.contains(".") == true ? $0 : nil } }
    private var title: String { String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(255)) }
    var body: some View {
        let subjects = LearningModel.shared.subjects.value ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text(edit.file == nil ? "Link to an online book" : "Name and subject").type(.title).foregroundStyle(Color.ink); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                field("Name", $name).accessibilityIdentifier("file-name")
                if edit.file == nil { field("Address, for example https://…", $address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("link-address") }
                if !subjects.isEmpty {
                    VStack(spacing: 0) {
                        HStack { Text("Subject").type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Picker(selection: $course) { Text("No subject").tag(String?.none); ForEach(subjects) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") }.tint(Color.brand).accessibilityIdentifier("file-subject") }.padding(.horizontal, Space.l).frame(minHeight: Size.row)
                        if edit.file != nil, !chapters.isEmpty {
                            RowLine(inset: Space.l)
                            HStack { Text("Chapter").type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Picker(selection: $chapter) { Text("No chapter").tag(String?.none); ForEach(chapters) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter") }.tint(Color.brand).accessibilityIdentifier("file-chapter") }.padding(.horizontal, Space.l).frame(minHeight: Size.row)
                        }
                    }
                    .rows()
                } else { Text("Add your subjects in My subjects to sort your files.").type(.detail).foregroundStyle(Color.muted) }
                if let f = edit.file { ReferencesPart(target: .sources, thing: f.id) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(action: send) { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || title.isEmpty || (edit.file == nil && link == nil)).accessibilityIdentifier("file-save")
            }
            .padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy)
        .task { LearningModel.shared.follow(model); if LearningModel.shared.subjects.value == nil { await LearningModel.shared.loadSubjects() } }
        .task(id: course) {
            guard let course else { chapters = []; chapter = nil; return }
            let new = (try? await LearningModel.shared.ask { try await $0.chapters(of: course, token: $1) }) ?? []; guard !Task.isCancelled else { return }
            chapters = new; if !new.isEmpty, !new.contains(where: { $0.id == chapter }) { chapter = nil }
        }
        .onAppear { if let f = edit.file { name = f.title; course = f.course?.id; chapter = f.chapter?.id } }
    }
    private func field(_ words: LocalizedStringResource, _ text: Binding<String>) -> some View {
        TextField(text: text) { Text(words) }.type(.body).padding(Space.l).frame(minHeight: Size.button).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
    }
    private func send() {
        isBusy = true; trouble = nil; let t = title
        Task {
            do { if let f = edit.file { try await model.files.change(f, t, course: course, chapter: chapter) } else if let link { try await model.files.addLink(t, link.absoluteString, course: course) }; dismiss() } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}
