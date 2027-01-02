import PhotosUI
import SpectreloCore
import SwiftUI

/// What was chosen where no subject stands yet: after it is named, its page opens with this already open.
enum FirstStep: Hashable { case paste, syllabus }

/// On top of a subject's chapters: the original syllabus, one tap away, and the topics found in it.
struct SyllabusCard: View {
    let course: String
    /// Opens the choice of a file by itself.
    var startsAdding = false
    let changed: () async -> Void
    @State private var desk: SyllabusDesk?
    @State private var asks = false
    @State private var renews = false
    @State private var picks = false
    @State private var scans = false
    @State private var takesPhotos = false
    @State private var photos: [PhotosPickerItem] = []
    @State private var isMaking = false
    @State private var says: LocalizedStringResource?
    @State private var reviews = false
    @State private var reads: Book?
    @State private var scan: OwnFile?
    @State private var hasAsked = false
    @Namespace private var space
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let desk, desk.hasCome {
                if let d = desk.data { file(d, desk) } else { empty(desk) }
                if let says { Text(says).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("syllabus-says") }
                if let t = desk.refused { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
                if isMaking { HStack(spacing: Space.m) { ProgressView(); Text("Making one PDF of your pages").type(.body).foregroundStyle(Color.ink) } }
            }
            if let s = model.files.sending, isMine(s) { SendingRow(sending: s) }
        }
        .task(id: LearningModel.key(model)) {
            let d = desk ?? SyllabusDesk(course: course)
            desk = d
            await d.load(model)
            if startsAdding, !hasAsked, d.hasCome, d.data == nil { hasAsked = true; asks = true }
            await d.follow(model)
        }
        .onChange(of: model.files.arrived) { _, new in if new != nil { desk?.forget(); again() } }
        .onChange(of: scan) { _, now in if now == nil { again() } }
        .onDisappear { if !reviews, reads == nil, scan == nil { desk?.stop() } }
        .confirmationDialog(Text("Add syllabus"), isPresented: $asks, titleVisibility: .visible) {
            Button("Choose a PDF") { picks = true }
            if PageScanner.isHere { Button("Scan pages") { scans = true } }
            Button("Pages from my photos") { takesPhotos = true }
            Button("Cancel", role: .cancel) { renews = false }
        } message: { Text("It stays private to you and opens from this subject.") }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.pdf]) { r in if case .success(let u) = r { take(u) } }
        .fullScreenCover(isPresented: $scans) { PageScanner { make($0) }.ignoresSafeArea() }
        .photosPicker(isPresented: $takesPhotos, selection: $photos, maxSelectionCount: OwnFilesPage.mostPhotos, selectionBehavior: .ordered, matching: .images)
        .onChange(of: photos) { _, p in guard !p.isEmpty else { return }; photos = []; isMaking = true; Task { make(await Pages.pictures(p)) } }
        .sheet(isPresented: $reviews) { if let desk { SyllabusReview(desk: desk) { await changed() } } }
        .reader($reads, in: space)
        .navigationDestination(item: $scan) { ScanPageReader(file: $0) }
    }

    private func isMine(_ s: FilesModel.Sending) -> Bool { s.place.isSyllabus && s.place.course == course || s.renews != nil && s.renews?.id == desk?.data?.file.id }
    private func again() { Task { await desk?.load(model); await desk?.follow(model) } }

    private func empty(_ desk: SyllabusDesk) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if desk.removed != nil { gone("Syllabus moved to the trash", id: "syllabus-back") { Task { await desk.bringBack(model) } } }
            head(Text("Syllabus"), Text("Keep the original here: a PDF, or photos of the pages."))
            Button { renews = false; asks = true } label: { Label("Add syllabus", systemImage: "doc.badge.plus") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(model.files.sending != nil || isMaking).accessibilityIdentifier("syllabus-add")
        }
        .card().accessibilityElement(children: .contain)
    }
    private func head(_ title: Text, _ line: Text) -> some View {
        HStack(spacing: Space.m) {
            Image(systemName: "doc.text.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: 30, height: 30).background(Subject.biology.light, in: .rect(cornerRadius: 8)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { title.type(.headline).foregroundStyle(Color.ink).lineLimit(2); line.type(.detail, digits: true).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .contentShape(.rect).accessibilityElement(children: .combine)
    }
    private func file(_ d: CourseSyllabus, _ desk: SyllabusDesk) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(spacing: 0) {
                Button { open(nil) } label: { head(Text(verbatim: d.file.title), d.pages > 0 ? Text("\(Text("Syllabus")) · \(Text("\(d.pages) pages"))") : Text("Syllabus")) }.buttonStyle(.plain).accessibilityIdentifier("syllabus-file")
                Menu {
                    Button("Replace", systemImage: "arrow.triangle.2.circlepath") { renews = true; asks = true }
                    Button("Remove", systemImage: "trash", role: .destructive) { Task { await desk.remove(model) } }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("Syllabus options")).accessibilityIdentifier("syllabus-more")
            }
            if let a = desk.added, !a.ids.isEmpty {
                gone("\(a.topics) topics added", id: "syllabus-undo") { Task { await desk.undo(model); await changed() } }
            } else if d.file.isWorking {
                Text("It is there. Your file is being prepared.").type(.detail).foregroundStyle(Color.muted)
            } else if d.readable > 0 {
                Button { reviews = true; if d.readsAlone { desk.read(model) } } label: { Label { Text(d.reading?.hasAI == true ? "See the topics found" : "Make topics from the syllabus") } icon: { Image(systemName: "list.bullet.indent") } }.buttonStyle(MainButton()).accessibilityIdentifier("syllabus-find")
            } else { UnreadPages(data: d) { toScan() } }
        }
        .card().accessibilityElement(children: .contain)
    }
    private func gone(_ words: LocalizedStringResource, id: String, _ undo: @escaping () -> Void) -> some View {
        HStack(spacing: Space.m) {
            Text(words).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0)
            Button(action: undo) { if desk?.isBusy == true { ProgressView() } else { Text("Undo").type(.headline).foregroundStyle(Color.brand) } }.frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect).buttonStyle(PressStyle()).disabled(desk?.isBusy == true).accessibilityIdentifier(id)
        }
    }

    // MARK: The file

    private func open(_ page: Int?) { Task { if let f = await SyllabusCard.file(desk, model), f.opens { var b = Book(f); if let page { b.at = page }; reads = b } } }
    private func toScan() { Task { scan = await SyllabusCard.file(desk, model) } }
    /// The same file as it stands in My files.
    static func file(_ desk: SyllabusDesk?, _ model: AppModel) async -> OwnFile? {
        guard let id = desk?.data?.file.id else { return nil }
        if model.files.all?.contains(where: { $0.id == id }) != true { await model.files.load() }
        return model.files.all?.first { $0.id == id }
    }
    private func take(_ u: URL) {
        let c = FilesModel.copy(u)
        guard let form = c.form else { says = c.trouble; return }
        send(form, c.title)
    }
    private func make(_ pages: [UIImage]) {
        guard !pages.isEmpty else { isMaking = false; return }
        isMaking = true
        Task {
            let mine = URL.temporaryDirectory.appending(path: UUID().uuidString + ".pdf")
            defer { isMaking = false }
            do { try await Pages.pdf(pages, to: mine) } catch { says = "That did not work. Try again."; return }
            var words: LocalizedStringResource = "Syllabus"
            words.locale = locale
            send(.init(field: "file", name: "file.pdf", type: "application/pdf", source: .file(mine)), String(localized: words))
        }
    }
    private func send(_ form: UploadForm.File, _ title: String) {
        says = nil
        Task {
            let old = renews ? await SyllabusCard.file(desk, model) : nil
            renews = false
            model.files.add(form, title: old?.title ?? title, renews: old, place: FilePlace(course: course, isSyllabus: true))
        }
    }
}

/// Which pages gave no usable words, and the way to read them on this phone.
private struct UnreadPages: View {
    let data: CourseSyllabus, scan: () -> Void
    var body: some View {
        if let u = data.unread {
            VStack(alignment: .leading, spacing: Space.s) {
                Label { words(u).type(.detail, digits: true).foregroundStyle(Color.ink) } icon: { Image(systemName: "exclamationmark.triangle").foregroundStyle(Color.wrong) }
                if u != .locked, u != .failed { Button(action: scan) { Label("Read the pages on this device", systemImage: "text.viewfinder") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("syllabus-scan") }
            }
            .accessibilityElement(children: .contain).accessibilityIdentifier("syllabus-unread")
        }
    }
    private func words(_ u: CourseSyllabus.Unread) -> Text {
        switch u {
        case .locked: Text("This PDF has a password, so its text cannot be read. It opens as usual.")
        case .failed: Text("The text of this file cannot be read. It opens as usual, and you can add the topics yourself.")
        case .scan: Text("This file is a scan or photos, so its text cannot be read yet. Read the pages on this device first, and check the text.")
        case .garbled: Text("The letters of this file do not come out correctly, so its text cannot be used. Read the pages on this device first, and check the text.")
        case .pages(let p): p.count == 1 ? Text("Page \(Text(p[0], format: .number)) could not be read and is not in the list.") : Text("These pages could not be read and are not in the list: \(list(p)).")
        }
    }
    private func list(_ p: [Int]) -> Text { Text(verbatim: p.prefix(8).map { $0.formatted() }.joined(separator: ", ") + (p.count > 8 ? "…" : "")) }
}

/// What was found, to be checked and reworded. Nothing of it is in the subject before the press at the foot.
struct SyllabusReview: View {
    let desk: SyllabusDesk, changed: () async -> Void
    @State private var isAdding = false
    @State private var trouble: SignInTrouble?
    @State private var reads: Book?
    @State private var scan: OwnFile?
    @State private var renames: Rename?
    @State private var name = ""
    @Namespace private var space
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private struct Rename: Equatable { let key: String }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text("Check them, change what you like, then add the ticked ones. Nothing changes before that.").type(.body).foregroundStyle(Color.muted)
                    if let d = desk.data { reading(d); UnreadPages(data: d) { toScan() }; facts(d) }
                    if !desk.units.isEmpty {
                        HStack(spacing: Space.l) { all("Tick all", true).accessibilityIdentifier("syl-all"); all("Untick all", false).accessibilityIdentifier("syl-none") }
                        LazyVStack(spacing: Space.m) { ForEach(Array(desk.units.enumerated()), id: \.element.key) { n, u in card(u, n) } }
                    } else if desk.data?.reading?.isFinished == true { Text("No topics were found in this file. You can add them yourself or paste a list.").type(.body).foregroundStyle(Color.ink) }
                }
                .page()
            }
            .softEdges().background(Color.paper).navigationTitle(Text("Topics from your syllabus")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")).accessibilityIdentifier("close-review") } }
            .safeAreaInset(edge: .bottom) { if !desk.units.isEmpty { foot } }
            .navigationDestination(item: $scan) { ScanPageReader(file: $0) }
        }
        .interactiveDismissDisabled(isAdding)
        .reader($reads, in: space)
        .onChange(of: scan) { _, now in if now == nil { Task { await desk.load(model) } } }
        .alert(Text("Change the name"), isPresented: Binding { renames != nil } set: { if !$0 { renames = nil } }) {
            TextField(text: $name.limited(160)) { Text("Name") }.accessibilityIdentifier("syl-name")
            Button("Save") { if let r = renames { desk.draft.names[r.key] = name }; renames = nil }
            Button("Cancel", role: .cancel) { renames = nil }
        }
    }

    private var foot: some View {
        let n = SyllabusDraft.count(desk.draft.chosen(of: desk.units))
        return VStack(spacing: Space.s) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { add() } label: { if isAdding { ProgressView().tint(Color.onBrand) } else if n == 0 { Text("Nothing is ticked") } else { Text("Add \(n) topics") } }
                .buttonStyle(MainButton()).disabled(n == 0 || isAdding || desk.isReading).accessibilityIdentifier("syl-add")
        }
        .readable().padding(.horizontal, Space.page).padding(.vertical, Space.m).background(.bar)
    }
    private func add() {
        isAdding = true
        trouble = nil
        Task { do { try await desk.add(model); await changed(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isAdding = false }
    }
    private func toScan() { Task { scan = await SyllabusCard.file(desk, model) } }
    private func open(_ page: Int) { Task { if let f = await SyllabusCard.file(desk, model), f.opens { var b = Book(f); b.at = page; reads = b } } }
    private func all(_ t: LocalizedStringResource, _ on: Bool) -> some View {
        Button { withAnimation(Motion.quick) { desk.draft.tick(desk.units, on) } } label: { Text(t).type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle())
    }

    // MARK: Reading

    @ViewBuilder private func reading(_ d: CourseSyllabus) -> some View {
        if desk.isReading {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Reading your syllabus: \(d.reading?.read ?? 0) of \(d.readable) pages done").type(.body, digits: true).foregroundStyle(Color.ink)
                ProgressView(value: Double(d.reading?.read ?? 0), total: Double(max(1, d.readable))).tint(Color.brand).accessibilityHidden(true)
            }
            .card().accessibilityElement(children: .combine).accessibilityIdentifier("syl-reading")
        } else {
            if let t = desk.trouble { Text(t.words).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("syl-trouble") }
            if d.needs > 0, let c = desk.choice {
                if c.standing != .ready { AIOff(choice: c) { desk.chose($0); if d.readsAlone { desk.read(model) } } } else {
                    let isBegun = !desk.units.isEmpty
                    VStack(alignment: .leading, spacing: Space.m) {
                        Group { if isBegun { Text("\(d.reading?.read ?? 0) of \(d.readable) pages are read so far. What was found is kept.") } else { Text("AI reads \(d.readable) pages of your syllabus and lists their units and topics.") } }.type(.body, digits: true).foregroundStyle(Color.ink)
                        Button { desk.read(model) } label: { Label { Text(isBegun ? "Read the rest" : "Read the syllabus") } icon: { Image(systemName: "sparkles") } }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("syl-read")
                        AICost(choice: c, wasSaved: false, requests: d.needs)
                        if c.left != nil, d.needs > d.today { Text("\(d.today) syllabus requests are left today. The rest can be read tomorrow.").type(.caption, digits: true).foregroundStyle(Color.muted) }
                        Text("Text our own software cannot sort goes to the AI provider. The file itself does not.").type(.caption).foregroundStyle(Color.muted)
                    }
                    .card()
                }
            }
        }
    }
    @ViewBuilder private func facts(_ d: CourseSyllabus) -> some View {
        if let r = d.reading, !r.units.isEmpty || r.isFinished {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("\(r.found) topics found.").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("syl-found")
                Group {
                    if d.readable == d.pages, r.isFinished { Text("All \(d.pages) pages were read.") } else { Text("\(r.read) of \(d.pages) pages were read.") }
                    if r.leftOut > 0 { Text("\(r.leftOut) suggestions were left out because their words are not in your file.") }
                    if !r.skipped.isEmpty { Text("Left out, because these parts usually hold no topics: \(skipped(r.skipped))") }
                    if r.hasDoubts { Text("“Check this” means the words are in the file, but perhaps not as a topic. Those are not ticked.") }
                    if !r.hasAI { Text("Read by Spectrelo without AI") }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
                if r.hasAI { AIFoot(feature: .other, id: desk.reportID, answer: String(r.words.prefix(4000))) }
            }
            .accessibilityElement(children: .contain)
        }
    }
    private func skipped(_ all: [CourseSyllabus.Part]) -> Text {
        all.enumerated().reduce(Text(verbatim: "")) { t, p in
            let one = p.element.page.map { Text("\(Text(verbatim: p.element.name)) (\(Text("p. \($0)")))") } ?? Text(verbatim: p.element.name)
            return p.offset == 0 ? one : Text("\(t) · \(one)")
        }
    }

    // MARK: Units

    private func card(_ u: CourseSyllabus.Unit, _ n: Int) -> some View {
        let isAlone = u.topics.isEmpty, isDone = u.isThere && (isAlone || u.topics.allSatisfy(\.isThere))
        return VStack(spacing: 0) {
            if let name = u.name {
                row(u.key, name, page: u.page, isSure: u.isSure, isThere: isDone, state: isDone ? .all : desk.draft.ticked(u), isHead: !isAlone, id: "\(n)") {
                    let on = desk.draft.ticked(u) != .all
                    desk.draft.tick([u], on)
                }
            }
            ForEach(Array(u.topics.enumerated()), id: \.offset) { k, t in
                if u.name != nil || k > 0 { RowLine(inset: 56) }
                row(u.key(of: t), t.name, page: t.page, isSure: t.isSure, isThere: t.isThere, state: t.isThere || desk.draft.has(t, in: u) ? .all : .none, isHead: false, id: "\(n)-\(k)") { desk.draft.ticks[u.key(of: t)] = !desk.draft.has(t, in: u) }
            }
        }
        .rows()
    }
    private func row(_ key: String, _ found: String, page: Int?, isSure: Bool, isThere: Bool, state: SyllabusDraft.Ticked, isHead: Bool, id: String, tick: @escaping () -> Void) -> some View {
        let name = desk.draft.name(key, found)
        return HStack(spacing: 0) {
            Button { withAnimation(Motion.quick) { tick() } } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: state == .all ? "checkmark.circle.fill" : state == .some ? "minus.circle.fill" : "circle").font(.title3).foregroundStyle(isThere ? Color.muted : state == .none ? Color.muted : Color.brand).frame(width: 28)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: name).type(isHead ? .headline : .body).foregroundStyle(isThere ? Color.muted : Color.ink)
                        if isThere { Text("Already there").type(.caption).foregroundStyle(Color.muted) } else if !isSure { Text("Check this").type(.caption).foregroundStyle(Color.wrong) }
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.leading, Space.m).padding(.vertical, Space.s).frame(minHeight: 52).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(isThere || isAdding).accessibilityElement(children: .combine).accessibilityAddTraits(state == .all ? .isSelected : []).accessibilityIdentifier("syl-tick-\(id)")
            if !isThere { Button { self.name = name; renames = Rename(key: key) } label: { Image(systemName: "pencil").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityLabel(Text("Change “\(Text(verbatim: name))”")).accessibilityIdentifier("syl-edit-\(id)") }
            if let page { Button { open(page) } label: { Text("p. \(page)").type(.caption, digits: true).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityLabel(Text("Open page \(page) of the original")).accessibilityIdentifier("syl-page-\(id)") }
        }
        .padding(.trailing, Space.s)
    }
}

/// A unit of a subject: a heading over its chapters that opens and closes. Nothing is studied on the row itself.
struct UnitHead<Actions: View>: View {
    let unit: SubjectChapter, count: Int, isOpen: Bool, turn: () -> Void
    @ViewBuilder let actions: Actions
    var body: some View {
        HStack(spacing: 0) {
            Button(action: turn) {
                HStack(spacing: Space.m) {
                    Image(systemName: isOpen ? "chevron.down" : "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).frame(width: 20).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: unit.name).type(.headline).foregroundStyle(Color.ink); Text("\(count) chapters").type(.detail, digits: true).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.leading, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityValue(Text(isOpen ? "Open" : "Closed")).accessibilityIdentifier("unit-\(unit.id)")
            Menu { actions } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More")).accessibilityIdentifier("unit-more-\(unit.id)").padding(.trailing, Space.s)
        }
    }
}
