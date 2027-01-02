import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

extension CitedWork.Kind {
    var name: LocalizedStringResource {
        switch self { case .article: "Journal article"; case .book: "Book"; case .chapter: "Chapter of a book"; case .website: "Web page"; case .guideline: "Guideline or report"; case .lecture: "Lecture"; case .other: "Other" }
    }
    var symbol: String { switch self { case .article: "newspaper"; case .book: "book.closed"; case .chapter: "book.pages"; case .website: "globe"; case .guideline: "doc.text"; case .lecture: "person.wave.2"; case .other: "quote.opening" } }
    /// What the work stands in.
    var home: LocalizedStringResource { switch self { case .article: "Journal"; case .chapter: "Title of the book"; case .website: "Name of the website"; case .lecture: "Course or event"; case .book, .guideline: "Series"; case .other: "Published in" } }
}
extension CitationStyle { var name: String { self == .apa ? "APA 7" : "Vancouver" } }
extension Reference.Target {
    var name: LocalizedStringResource { switch self { case .sources: "My files"; case .notes: "Notes"; case .questions: "Questions"; case .doubts: "Doubts"; case .topics: "Chapters"; case .courses: "Subjects" } }
}
extension CitedLine {
    var shown: AttributedString { parts.reduce(into: AttributedString()) { all, p in var a = AttributedString(p.words); if p.isItalic { a.inlinePresentationIntent = .emphasized }; all += a } }
    /// Slanted words stay slanted where the other app knows them.
    func copy() {
        func safe(_ s: String) -> String { s.replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;") }
        UIPasteboard.general.items = [[UTType.html.identifier: parts.map { $0.isItalic ? "<i>\(safe($0.words))</i>" : safe($0.words) }.joined(), UTType.utf8PlainText.identifier: plain]]
    }
}
/// A citation is English in every language.
private struct CitedText: View {
    let work: CitedWork, style: CitationStyle
    var body: some View { Text(CitedLine(work, style).shown).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .leftToRight) }
}
private struct StylePick: View {
    @AppStorage("cite-style") private var style = CitationStyle.apa
    var body: some View { Picker(selection: $style) { ForEach(CitationStyle.allCases, id: \.self) { Text(verbatim: $0.name).tag($0) } } label: { Text("Citation style") }.pickerStyle(.segmented).accessibilityIdentifier("cite-style") }
}

/// Papers, books and pages the student studies from, ready to be cited.
struct ReferencesPage: View {
    var course: String?
    private enum Sheet: Identifiable { case find, write, bring; var id: Self { self } }
    @Environment(AppModel.self) private var model
    @AppStorage("cite-style") private var style = CitationStyle.apa
    @State private var all = Loaded<[Reference]>()
    @State private var find = ""
    @State private var kind: CitedWork.Kind?
    @State private var tag: String?
    @State private var picked: Set<String>?
    @State private var file: URL?
    @State private var sheet: Sheet?
    @State private var place: String?
    @State private var gone: TakenOut?
    @State private var say = Say()
    private var here: [Reference] {
        let words = find.lowercased().split(separator: " ").map(String.init)
        return (all.value ?? []).filter { r in
            let w = r.work, text = ([w.title, w.container, w.doi, w.pmid, w.notes] + w.tags + w.authors.map { "\($0.given) \($0.family) \($0.literal)" }).joined(separator: " ").lowercased()
            return !r.isAway && (kind == nil || w.kind == kind) && (tag == nil || w.tags.contains(tag!)) && words.allSatisfy(text.contains)
        }
    }
    var body: some View {
        let shown = here, whole = all.value ?? []
        SmallPage(title: "References", line: Text("Papers, books and pages you study from, ready to be cited.")) {
            PocketLine()
            if let gone { TakenOutRow(thing: gone) { back(gone) } }
            Menu {
                Button { sheet = .find } label: { Label("By its number (DOI or PubMed)", systemImage: "magnifyingglass") }
                Button { sheet = .write } label: { Label("Write it yourself", systemImage: "square.and.pencil") }
                Button { sheet = .bring } label: { Label("From a file (.ris or .bib)", systemImage: "square.and.arrow.down") }
            } label: { Label("Add a reference", systemImage: "plus") }
            .buttonStyle(MainButton()).accessibilityIdentifier("reference-add")
            if !whole.isEmpty {
                StylePick()
                FindField(text: $find, name: "Title, writer, journal or number")
                filters(whole)
                if let picked { hands(shown.filter { picked.contains($0.id) }, of: shown) }
                if let file { ShareLink(item: file) { Label("Save or share the file", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("reference-file") }
            }
            if all.value != nil {
                if whole.allSatisfy(\.isAway) { EmptyCard(symbol: "quote.opening", words: "No references yet. Give the number of a paper and its details are filled in, or bring a file from Zotero, Mendeley or EndNote.") }
                else if shown.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "Nothing found. Try another word.") }
                ForEach(shown) { row($0) }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            if course == nil { AwayList(turn: "\(whole.count(where: \.isAway)) \(LearningModel.key(model))") { try await PracticeModel.shared.ask { try await $0.awayReferences(token: $1) } } bring: { id in try await PracticeModel.shared.ask { try await $0.put(id, in: .references, away: false, token: $1) } } changed: { await load() } }
        }
        .toolbar { if !whole.isEmpty { Button { withAnimation(Motion.quick) { picked = picked == nil ? [] : nil; file = nil } } label: { Text(picked == nil ? "Select" : "Done") }.accessibilityIdentifier("reference-select") } }
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); await load() }.refreshable { await load() }.says(say)
        .onChange(of: place) { if place == nil { Task { await load() } } }
        .navigationDestination(item: $place) { ReferencePage(id: $0) { t in withAnimation(Motion.settle) { gone = t } } }
        .sheet(item: $sheet) { s in
            switch s {
            case .find: FindWorkSheet { place = $0; await load() }
            case .write: ReferenceEditor(work: CitedWork(), id: nil) { r in say("Saved"); await link(r) }
            case .bring: BringReferences(have: whole) { n in say("Added: \(n)"); await load() }
            }
        }
    }
    private func back(_ t: TakenOut) { Task { do { try await PracticeModel.shared.ask { try await $0.restore(t.id, in: .references, token: $1) }; withAnimation(Motion.settle) { gone = nil }; await load() } catch { say(error) } } }
    /// One made from a subject's page belongs to that subject.
    private func link(_ r: Reference) async { if let course { try? await PracticeModel.shared.ask { try await $0.link(r.id, to: .courses, course, isOn: true, token: $1) } }; await load() }
    private func load() async {
        let c = course
        do { all.take(try await PracticeModel.shared.ask { api, key in if let c { try await api.references(of: .courses, c, token: key) } else { try await api.references(token: key) } }) } catch { all.fail(error) }
    }
    private func filters(_ whole: [Reference]) -> some View {
        let tags = Set(whole.flatMap(\.work.tags)).sorted(), kinds = CitedWork.Kind.allCases.filter { k in whole.contains { $0.work.kind == k } }
        return FlowRow(spacing: Space.s) {
            if kinds.count > 1 { ForEach(kinds, id: \.self) { k in Choice(text: Text(k.name), isOn: kind == k) { kind = kind == k ? nil : k } } }
            ForEach(tags, id: \.self) { t in Choice(text: Text(verbatim: "#" + t), isOn: tag == t) { tag = tag == t ? nil : t } }
        }
    }
    /// What can be done with the picked ones; with none picked, with all that are shown.
    private func hands(_ chosen: [Reference], of shown: [Reference]) -> some View {
        let works = (chosen.isEmpty ? shown : chosen).map(\.work)
        return VStack(alignment: .leading, spacing: Space.s) {
            Text(chosen.isEmpty ? "All of these: \(works.count)" : "Selected: \(works.count)").type(.headline, digits: true).foregroundStyle(Color.ink)
            FlowRow(spacing: Space.s) {
                Button { UIPasteboard.general.string = CitedLine.list(works, style).joined(separator: "\n"); say("Copied") } label: { Label("Copy the list", systemImage: "doc.on.doc") }.accessibilityIdentifier("reference-copy-all")
                Button { file = write(ReferenceFile.bibtex(works), "bib") } label: { Label("BibTeX file (.bib)", systemImage: "doc") }.accessibilityIdentifier("reference-bib")
                Button { file = write(ReferenceFile.ris(works), "ris") } label: { Label("RIS file (.ris)", systemImage: "doc") }
            }
            .type(.detail).foregroundStyle(Color.brand).buttonStyle(.bordered).disabled(works.isEmpty)
        }
        .frame(maxWidth: .infinity, alignment: .leading).card(Space.m)
    }
    private func write(_ text: String, _ ending: String) -> URL? {
        let u = URL.temporaryDirectory.appending(path: "spectrelo-references.\(ending)")
        do { try Data(text.utf8).write(to: u, options: .atomic); return u } catch { say(error); return nil }
    }
    private func row(_ r: Reference) -> some View {
        HStack(alignment: .top, spacing: Space.s) {
            if let p = picked { Image(systemName: p.contains(r.id) ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(p.contains(r.id) ? Color.brand : .muted).frame(width: Size.tap, height: Size.tap).accessibilityHidden(true) }
            Button { if picked == nil { place = r.id } else if picked!.remove(r.id) == nil { picked!.insert(r.id) } } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    CitedText(work: r.work, style: style)
                    HStack(spacing: Space.s) { Label { Text(r.work.kind.name) } icon: { Image(systemName: r.work.kind.symbol) }; if r.links > 0 { Text("Linked: \(r.links)") } }.type(.caption, digits: true).foregroundStyle(Color.muted)
                }
                .contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityAddTraits(picked?.contains(r.id) == true ? .isSelected : []).accessibilityIdentifier("reference-\(r.id)")
            if picked == nil { Button { CitedLine(r.work, style).copy(); say("Copied") } label: { Image(systemName: "doc.on.doc").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Copy the citation")) }
        }
        .card(Space.m)
    }
}

/// One reference: its citation, where it leads, and what it belongs to.
struct ReferencePage: View {
    let id: String, gone: (TakenOut) -> Void
    @AppStorage("cite-style") private var style = CitationStyle.apa
    @State private var one = Loaded<Reference>()
    @State private var edits = false
    @State private var links = false
    @State private var isBusy = false
    @State private var say = Say()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        SmallPage(title: "Reference", line: one.value.map { Text($0.work.kind.name) } ?? Text("References")) {
            if let r = one.value {
                let w = r.work
                StylePick()
                VStack(alignment: .leading, spacing: Space.m) {
                    CitedText(work: w, style: style).textSelection(.enabled)
                    Button { CitedLine(w, style).copy(); say("Copied") } label: { Label("Copy the citation", systemImage: "doc.on.doc") }.buttonStyle(MainButton()).accessibilityIdentifier("reference-copy")
                }
                .card()
                FlowRow(spacing: Space.m) {
                    if !w.doi.isEmpty { out("DOI", "https://doi.org/" + w.doi) }; if !w.pmid.isEmpty { out("PubMed", "https://pubmed.ncbi.nlm.nih.gov/\(w.pmid)/") }; if !w.url.isEmpty { out("Web page", w.url) }
                }
                if w.origin == "crossref" || w.origin == "pubmed" { Text("The details were filled in from \(w.origin == "pubmed" ? "PubMed" : "Crossref"). Check them against the original before you cite it.").type(.detail).foregroundStyle(Color.muted) }
                if !w.notes.isEmpty { VStack(alignment: .leading, spacing: Space.xs) { Text("My notes").type(.caption).foregroundStyle(Color.muted); Text(verbatim: w.notes).type(.body).foregroundStyle(Color.ink) }.frame(maxWidth: .infinity, alignment: .leading).card() }
                if !w.tags.isEmpty { Text(verbatim: w.tags.map { "#" + $0 }.joined(separator: "  ")).type(.detail).foregroundStyle(Color.muted) }
                abstract(r)
                SectionTitle(title: "Belongs to")
                if r.linked.isEmpty { Text("Link it to a file, a note, a question or a doubt, and you find it again from there.").type(.detail).foregroundStyle(Color.muted) }
                ForEach(r.linked) { l in
                    HStack(spacing: Space.s) {
                        VStack(alignment: .leading, spacing: 0) { Text(verbatim: l.name).type(.headline).foregroundStyle(Color.ink).lineLimit(2); Text(l.target.name).type(.detail).foregroundStyle(Color.muted) }; Spacer(minLength: 0)
                        Button { act { try await $0.link(id, to: l.target, l.thing, isOn: false, token: $1) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Unlink \(Text(verbatim: l.name))"))
                    }
                    .card(Space.m)
                }
                Button { links = true } label: { Label("Link to something of mine", systemImage: "link") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("reference-link")
            } else if let t = one.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
        }
        .toolbar {
            if let r = one.value {
                Menu {
                    Button("Edit", systemImage: "pencil") { edits = true }.accessibilityIdentifier("reference-edit")
                    Button(r.isAway ? "Bring it back to the list" : "Put it away", systemImage: r.isAway ? "tray.and.arrow.up" : "archivebox") { act { try await $0.put(id, in: .references, away: !r.isAway, token: $1) } }
                    Button("Move to the trash", systemImage: "trash", role: .destructive) { act({ try await $0.delete(id, in: .references, token: $1) }) { gone(TakenOut(id: id, name: r.work.title)); dismiss() } }
                } label: { Image(systemName: "ellipsis") }.disabled(isBusy).accessibilityLabel(Text("More")).accessibilityIdentifier("reference-more")
            }
        }
        .task { await load() }.refreshable { await load() }.says(say)
        .sheet(isPresented: $edits) { if let r = one.value { ReferenceEditor(work: r.work, id: id) { _ in say("Saved"); await load() } } }
        .sheet(isPresented: $links) { LinkPicker(reference: id, have: Set((one.value?.linked ?? []).map(\.id))) { await load() } }
    }
    private func out(_ name: LocalizedStringResource, _ address: String) -> some View {
        Group { if let u = URL(string: address) { Link(destination: u) { Label { Text(name) } icon: { Image(systemName: "arrow.up.right") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.accessibilityHint(Text("Opens outside the app")) } }
    }
    @ViewBuilder private func abstract(_ r: Reference) -> some View {
        if !r.work.abstract.isEmpty {
            DisclosureGroup { Text(verbatim: r.work.abstract).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) } label: { Text("What it is about (abstract)").type(.headline).foregroundStyle(Color.ink) }.card()
        }
        if let s = r.summary {
            VStack(alignment: .leading, spacing: Space.m) {
                three(s)
                Text("Made from the abstract by AI. Check it against the paper.").type(.detail).foregroundStyle(Color.muted)
                Button { act { try await $0.keep(summary: nil, of: id, token: $1) } } label: { Text("Remove the summary").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
            }
            .card()
        } else if r.work.abstract.count >= CitedWork.shortestAbstract {
            AIAsk(title: "Sum it up in three lines", id: "reference-summary", line: Text("Only the abstract goes to AI.")) { api, key, _ in try await api.summary(of: id, token: key) } shown: { s, again in
                VStack(alignment: .leading, spacing: Space.m) {
                    three(s)
                    Button { act { try await $0.keep(summary: s, of: id, token: $1) } } label: { Text("Keep it with the reference") }.buttonStyle(MainButton()).accessibilityIdentifier("reference-keep-summary")
                    AIFoot(feature: .other, id: "reference:\(id)", answer: [s.aim, s.method, s.finding].compactMap { $0 }.joined(separator: "\n"), hasPages: false); again
                }
                .card()
            }
        }
    }
    @ViewBuilder private func three(_ s: Reference.Summary) -> some View { line("Aim", s.aim); line("Method", s.method); line("Finding", s.finding) }
    private func line(_ n: LocalizedStringResource, _ w: String?) -> some View { VStack(alignment: .leading, spacing: 0) { Text(n).type(.caption).foregroundStyle(Color.muted); (w.map { Text(verbatim: $0) } ?? Text("The abstract does not say.")).type(.body).foregroundStyle(w == nil ? Color.muted : .ink) }.frame(maxWidth: .infinity, alignment: .leading) }
    private func load() async { do { one.take(try await PracticeModel.shared.ask { [id] in try await $0.reference(id, token: $1) }) } catch { one.fail(error) } }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: (() -> Void)? = nil) {
        isBusy = true; Task { do { try await PracticeModel.shared.ask(work); if let then { then() } else { await load() } } catch { say(error) }; isBusy = false }
    }
}

// MARK: Adding

/// A DOI or a PubMed number fills in the rest.
private struct FindWorkSheet: View {
    let open: (String) async -> Void
    @State private var number = ""
    @State private var found: FoundWork?
    @State private var edits: CitedWork?
    @State private var isLooking = false
    @State private var trouble: SignInTrouble?
    @AppStorage("cite-style") private var style = CitationStyle.apa
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PlanSheet(title: "Find by its number", save: "Save the reference", canSave: found != nil, isChanged: found != nil) {
            guard let w = found?.work else { return }
            let r = try await PracticeModel.shared.ask { try await $0.save(work: w, id: nil, token: $1) }; await open(r.id)
        } fields: {
            PlanField(name: "DOI or PubMed number", limit: 500, text: $number).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("reference-number")
            Text("For example 10.1000/xyz123, or a link of doi.org. Only this number is sent, through our server, to Crossref or PubMed. Nothing about you is sent.").type(.detail).foregroundStyle(Color.muted)
            Button { look() } label: { if isLooking { ProgressView() } else { Label("Look it up", systemImage: "magnifyingglass") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(isLooking || number.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("reference-look")
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let f = found {
                VStack(alignment: .leading, spacing: Space.m) {
                    CitedText(work: f.work, style: style)
                    Text("Check the details against the original before you cite it.").type(.detail).foregroundStyle(Color.muted)
                    if let e = f.existing {
                        Text("You have this reference already.").type(.headline).foregroundStyle(Color.ink)
                        Button { Task { await open(e); dismiss() } } label: { Text("Open it").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                    }
                    Button { edits = f.work } label: { Text("Change the details first").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                }
                .card()
            }
        }
        .onChange(of: number) { found = nil; trouble = nil }
        .sheet(isPresented: Binding { edits != nil } set: { if !$0 { edits = nil } }) { if let w = edits { ReferenceEditor(work: w, id: nil) { r in await open(r.id); dismiss() } } }
    }
    private func look() {
        isLooking = true; trouble = nil; let n = number.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { do { let f = try await PracticeModel.shared.ask { try await $0.findWork(n, token: $1) }; withAnimation(Motion.settle) { found = f } } catch { trouble = SignInTrouble(error, google: false) }; isLooking = false }
    }
}

struct ReferenceEditor: View {
    let given: CitedWork, id: String?, saved: (Reference) async -> Void
    @State private var work: CitedWork
    @State private var year: String
    @State private var tags: String
    init(work: CitedWork, id: String?, saved: @escaping (Reference) async -> Void) {
        given = work; self.id = id; self.saved = saved
        _work = State(initialValue: work); _year = State(initialValue: work.year.map { "\($0)" } ?? ""); _tags = State(initialValue: work.tags.joined(separator: ", "))
    }
    private var whole: CitedWork {
        var w = work; w.year = Int(year); w.tags = tags.split { ",،;".contains($0) }.map { String($0.trimmingCharacters(in: .whitespaces).prefix(40)) }.filter { !$0.isEmpty }
        if w.year == nil { w.month = nil }; if w.month == nil { w.day = nil }
        return w
    }
    var body: some View {
        let w = whole, isBook = [.book, .chapter].contains(work.kind)
        PlanSheet(title: id == nil ? "New reference" : "Edit the reference", save: "Save", canSave: w.isReady && (year.isEmpty || w.year != nil), isChanged: w != given) {
            let r = try await PracticeModel.shared.ask { try await $0.save(work: w, id: id, token: $1) }; await saved(r)
        } fields: {
            PlanLine(name: "Kind") { Picker(selection: $work.kind) { ForEach(CitedWork.Kind.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Kind") } }
            PlanField(name: "Title", limit: 1000, text: $work.title).accessibilityIdentifier("reference-title")
            PeopleFields(title: "Writers", all: $work.authors, most: 100)
            if work.kind == .chapter { PeopleFields(title: "Editors", all: $work.editors, most: 50) }
            PlanField(name: work.kind.home, limit: 500, text: $work.container)
            if work.kind == .article { PlanField(name: "Short name of the journal", limit: 255, text: $work.containerShort) }
            HStack(alignment: .top, spacing: Space.s) {
                PlanField(name: "Year", limit: 4, text: $year, isNumber: true).accessibilityIdentifier("reference-year")
                PlanField(name: "Pages", limit: 50, text: $work.pages)
            }
            if !year.isEmpty {
                PlanLine(name: "Month") { Picker(selection: $work.month) { Text("Not given").tag(Int?.none); ForEach(1...12, id: \.self) { m in Text(plan: "2026-\(m < 10 ? "0" : "")\(m)-01", .dateTime.month(.wide)).tag(Int?.some(m)) } } label: { Text("Month") } }
                if work.month != nil { PlanLine(name: "Day") { Picker(selection: $work.day) { Text("Not given").tag(Int?.none); ForEach(1...31, id: \.self) { d in Text(d, format: .number).tag(Int?.some(d)) } } label: { Text("Day") } } }
            }
            if work.kind == .article { HStack(alignment: .top, spacing: Space.s) { PlanField(name: "Volume", limit: 50, text: $work.volume); PlanField(name: "Issue", limit: 50, text: $work.issue) } }
            else {
                PlanField(name: "Publisher", limit: 255, text: $work.publisher); PlanField(name: "Place of publication", limit: 255, text: $work.place)
                if isBook || work.kind == .guideline { PlanField(name: "Edition", limit: 50, text: $work.edition) }
                if isBook { PlanField(name: "ISBN", limit: 32, text: $work.isbn) }
            }
            Group { PlanField(name: "DOI", limit: 300, text: $work.doi); if work.kind == .article { PlanField(name: "PubMed number", limit: 60, text: $work.pmid) }; PlanField(name: "Web address", limit: 2048, text: $work.url) }.textInputAutocapitalization(.never).autocorrectionDisabled()
            if !work.url.isEmpty {
                Toggle(isOn: Binding { !work.accessed.isEmpty } set: { work.accessed = $0 ? PlanDate.text(.now) : "" }) { Text("I looked at the page on a certain day").type(.body) }
                if !work.accessed.isEmpty { DatePicker(selection: Binding(planDay: $work.accessed), displayedComponents: .date) { Text("Day").type(.body) }.planClock() }
            }
            PlanField(name: "Tags, with commas between them", limit: 800, text: $tags)
            PlanField(name: "My notes", limit: 20_000, text: $work.notes, isLong: true)
            PlanField(name: "Abstract", limit: 20_000, text: $work.abstract, isLong: true)
            if w.isReady { Text("So it will look").type(.detail).foregroundStyle(Color.muted); ForEach(CitationStyle.allCases, id: \.self) { CitedText(work: w, style: $0).card(Space.m) } }
        }
    }
}
private struct PeopleFields: View {
    let title: LocalizedStringResource
    @Binding var all: [CitedPerson]
    let most: Int
    /// Which lines are organisations: an empty one does not say it by itself.
    @State private var groups: Set<Int> = []
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(title).type(.headline)
            ForEach(all.indices, id: \.self) { i in
                HStack(spacing: Space.s) {
                    if groups.contains(i) || !all[i].literal.isEmpty { box("Organisation", at(i, \.literal)) } else { box("Family name", at(i, \.family)); box("Given names", at(i, \.given)) }
                    Button { withAnimation(Motion.quick) { groups = Set(groups.compactMap { $0 == i ? nil : $0 > i ? $0 - 1 : $0 }); all.remove(at: i) } } label: { Image(systemName: "minus.circle").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Take this line out"))
                }
            }
            if all.count < most {
                HStack(spacing: Space.l) {
                    Button { all.append(CitedPerson()) } label: { Label("Person", systemImage: "plus") }.accessibilityIdentifier("reference-person")
                    Button { groups.insert(all.count); all.append(CitedPerson()) } label: { Label("Organisation", systemImage: "plus") }
                }
                .type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).buttonStyle(.plain)
            }
        }
    }
    /// A line that was just taken out may still be asked once.
    private func at(_ i: Int, _ k: WritableKeyPath<CitedPerson, String> & Sendable) -> Binding<String> { Binding { all.indices.contains(i) ? all[i][keyPath: k] : "" } set: { if all.indices.contains(i) { all[i][keyPath: k] = String($0.prefix(200)) } } }
    private func box(_ n: LocalizedStringResource, _ t: Binding<String>) -> some View { TextField(text: t) { Text(n) }.type(.body).padding(.horizontal, Space.m).frame(minHeight: 48).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox() }
}

/// A list from another reference program. Nothing is added before the student says so.
private struct BringReferences: View {
    let have: [Reference], done: (Int) async -> Void
    @State private var picks = false
    @State private var read: ReferenceFile?
    @State private var chosen: Set<Int> = []
    @State private var says: LocalizedStringResource?
    @AppStorage("cite-style") private var style = CitationStyle.apa
    var body: some View {
        let works = Array((read?.works ?? []).prefix(ReferenceFile.most))
        PlanSheet(title: "References from a file", save: "Add the chosen ones", canSave: !chosen.isEmpty, isChanged: read != nil) {
            let w = chosen.sorted().map { works[$0] }; try await PracticeModel.shared.ask { try await $0.bring(works: w, token: $1) }; await done(w.count)
        } fields: {
            Text("From Zotero, Mendeley, EndNote or PubMed. Nothing is added before you say so.").type(.detail).foregroundStyle(Color.muted)
            Button { picks = true } label: { Label("Choose a .ris or .bib file", systemImage: "folder") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("reference-choose")
            if let says { Text(says).type(.detail).foregroundStyle(Color.wrong) }
            if let read {
                Text("Found: \(read.works.count). Chosen: \(chosen.count).").type(.headline, digits: true)
                if read.skipped > 0 { Text("Not readable: \(read.skipped)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                if read.works.count > works.count { Text("Only the first \(works.count) are shown. Bring the rest in another file.").type(.detail).foregroundStyle(Color.muted) }
                LazyVStack(spacing: Space.s) {
                    ForEach(works.indices, id: \.self) { i in
                        let on = chosen.contains(i)
                        Button { if on { chosen.remove(i) } else { chosen.insert(i) } } label: {
                            HStack(alignment: .top, spacing: Space.m) {
                                Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? Color.brand : .muted)
                                VStack(alignment: .leading, spacing: Space.xs) { CitedText(work: works[i], style: style); if works[i].twin(in: have) != nil { Text("You have this reference already.").type(.caption).foregroundStyle(Color.muted) } }
                            }
                            .card(Space.m).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle()).accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: [UTType(filenameExtension: "ris"), UTType(filenameExtension: "bib"), .plainText, .data].compactMap { $0 }) { if case .success(let u) = $0 { take(u) } }
    }
    private func take(_ u: URL) {
        says = nil; read = nil; chosen = []
        let isOpen = u.startAccessingSecurityScopedResource(); defer { if isOpen { u.stopAccessingSecurityScopedResource() } }
        guard let size = try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize, size <= ReferenceFile.mostBytes else { says = "This file is larger than 5 MB. Take fewer references at a time."; return }
        guard let d = try? Data(contentsOf: u), let f = ReferenceFile(String(decoding: d, as: UTF8.self)) else { says = "This is not a RIS or BibTeX file. Save the list from your other program as .ris or .bib."; return }
        if f.works.isEmpty { says = "No reference in this file can be used."; return }
        read = f; chosen = Set(f.works.prefix(ReferenceFile.most).indices.filter { f.works[$0].twin(in: have) == nil })
    }
}

// MARK: Links

/// One of the student's own things that the reference belongs to.
private struct LinkPicker: View {
    let reference: String, have: Set<String>, changed: () async -> Void
    @State private var target = Reference.Target.sources
    @State private var find = ""
    @State private var all = Loaded<[Reference.Linked]>()
    @State private var busy: String?
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Link to", line: Text("Choose one of your own things.")) {
                PlanLine(name: "Kind") { Picker(selection: $target) { ForEach(Reference.Target.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Kind") } }.accessibilityIdentifier("link-kind")
                FindField(text: $find, name: "Find")
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if let v = all.value {
                    if v.isEmpty { EmptyCard(symbol: "tray", words: "Nothing here to link.") }
                    ForEach(v) { l in
                        Button { link(l) } label: {
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 0) { Text(verbatim: l.name).type(.headline).foregroundStyle(Color.ink).lineLimit(2); if let c = l.course { Text(verbatim: c.name).type(.detail).foregroundStyle(Color.muted) } }.multilineTextAlignment(.leading); Spacer(minLength: 0)
                                if busy == l.id { ProgressView() } else if have.contains(l.id) { Image(systemName: "checkmark").foregroundStyle(Color.right).accessibilityLabel(Text("Linked")) }
                            }
                            .card(Space.m).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle()).disabled(busy != nil || have.contains(l.id)).accessibilityIdentifier("link-\(l.thing)")
                    }
                } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")) } }
        }
        .task(id: "\(target.rawValue) \(find)") { try? await Task.sleep(for: .milliseconds(find.isEmpty ? 0 : 300)); if !Task.isCancelled { await load() } }
        .onChange(of: target) { all = Loaded() }
    }
    private func load() async { let t = target, f = find; do { let v = try await PracticeModel.shared.ask { try await $0.linkable(t, search: f, token: $1) }; if t == target { all.take(v) } } catch { all.fail(error) } }
    private func link(_ l: Reference.Linked) {
        busy = l.id; trouble = nil
        Task { do { try await PracticeModel.shared.ask { try await $0.link(reference, to: l.target, l.thing, isOn: true, token: $1) }; await changed(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; busy = nil }
    }
}

/// The references of a question, a doubt, a note or a file, on its own page.
struct ReferencesPart: View {
    let target: Reference.Target, thing: String
    @AppStorage("cite-style") private var style = CitationStyle.apa
    @State private var mine: [Reference] = []
    @State private var picks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            SectionTitle(title: "References")
            ForEach(mine) { r in
                HStack(alignment: .top, spacing: Space.s) {
                    CitedText(work: r.work, style: style)
                    Menu {
                        Button("Copy the citation", systemImage: "doc.on.doc") { CitedLine(r.work, style).copy() }
                        Button("Unlink", systemImage: "minus.circle", role: .destructive) { set(r.id, false) }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More for \(Text(verbatim: r.work.title))"))
                }
                .card(Space.m)
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button { picks = true } label: { Label("Link a reference", systemImage: "link").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("link-reference")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: thing) { await load() }
        .sheet(isPresented: $picks) { PickReference(have: Set(mine.map(\.id))) { set($0, true) } }
    }
    private func load() async { let t = target, i = thing; if let v = try? await PracticeModel.shared.ask({ try await $0.references(of: t, i, token: $1) }) { mine = v } }
    private func set(_ r: String, _ on: Bool) { trouble = nil; let t = target, i = thing; Task { do { try await PracticeModel.shared.ask { try await $0.link(r, to: t, i, isOn: on, token: $1) }; await load() } catch { trouble = SignInTrouble(error, google: false) } } }
}
private struct PickReference: View {
    let have: Set<String>, pick: (String) -> Void
    @AppStorage("cite-style") private var style = CitationStyle.apa
    @State private var all = Loaded<[Reference]>()
    @State private var find = ""
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Link a reference", line: Text("Choose one of your references.")) {
                if let v = all.value {
                    let shown = v.filter { !$0.isAway && !have.contains($0.id) && (find.isEmpty || CitedLine($0.work, style).plain.localizedStandardContains(find)) }
                    if v.count > 5 { FindField(text: $find, name: "Find") }
                    if shown.isEmpty { EmptyCard(symbol: "quote.opening", words: "No reference to link. Add one under References first.") }
                    ForEach(shown) { r in Button { pick(r.id); dismiss() } label: { CitedText(work: r.work, style: style).card(Space.m).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("pick-\(r.id)") }
                } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")) } }
        }
        .task { await load() }
    }
    private func load() async { do { all.take(try await PracticeModel.shared.ask { try await $0.references(token: $1) }) } catch { all.fail(error) } }
}
