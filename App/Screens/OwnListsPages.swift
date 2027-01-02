import SpectreloCore
import SwiftUI

/// What was deleted, with the way back for some seconds.
struct Gone: Equatable { let id: String, name: String, list: API.OwnList }

/// Three lists that behave alike: one row, one menu, one Undo.
@MainActor private func work(_ trouble: Binding<SignInTrouble?>, _ load: @escaping () async -> Void, _ act: @escaping (API, String) async throws -> Void, then: @escaping () -> Void = {}) {
    trouble.wrappedValue = nil
    Task { do { try await LearningModel.shared.ask(act); await load(); then() } catch { trouble.wrappedValue = SignInTrouble(error, google: false) } }
}

struct TakeBack: ViewModifier {
    @Binding var gone: Gone?
    let bring: (Gone) -> Void
    func body(content: Content) -> some View {
        content.foot {
            if let g = gone {
                HStack(spacing: Space.m) {
                    Text("Deleted: \(Text(verbatim: g.name))").type(.detail).foregroundStyle(Color.ink).lineLimit(1); Spacer(minLength: 0)
                    Button { bring(g); gone = nil } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("undo-gone")
                }
                .padding(.leading, Space.l).padding(.trailing, Space.s).padding(.vertical, Space.xs).glassEffect(in: .rect(cornerRadius: Size.panel)).transition(.opacity)
                .task(id: g.id) { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { withAnimation(Motion.quick) { gone = nil } } }
            }
        }
    }
}

/// The subject a thing belongs to, or none.
private struct SubjectChoice: View {
    @Binding var course: String?
    var body: some View {
        let all = LearningModel.shared.subjects.value ?? []
        if !all.isEmpty {
            HStack {
                Text("Subject").type(.body).foregroundStyle(Color.ink); Spacer()
                Picker(selection: $course) { Text("No subject").tag(String?.none); ForEach(all) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") }.pickerStyle(.menu).labelsHidden()
            }
            .frame(minHeight: Size.tap)
        }
    }
}

/// The frame of every small form here: a title, a way out, the fields, Save.
private struct FormSheet<Fields: View>: View {
    let title: LocalizedStringResource, canSave: Bool, isTouched: Bool, save: (API, String) async throws -> Void, done: () async -> Void
    @ViewBuilder let fields: Fields
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text(title).type(.title).foregroundStyle(Color.ink); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                fields
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(action: send) { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || !canSave).accessibilityIdentifier("form-save")
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || isTouched)
        .task { if LearningModel.shared.subjects.value == nil { await LearningModel.shared.loadSubjects() } }
    }
    private func send() {
        isBusy = true; trouble = nil
        Task { do { try await LearningModel.shared.ask(save); await done(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

struct RowDots<Items: View>: View {
    let name: String, id: String
    @ViewBuilder let items: Items
    var body: some View {
        Menu { items } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("More for \(name)")).accessibilityIdentifier("more-\(id)")
    }
}

// MARK: Own words

struct OwnWordsPage: View {
    @State private var all = Loaded<[OwnTerm]>()
    @State private var find = ""
    @State private var draft: Writing?
    @State private var gone: Gone?
    @State private var trouble: SignInTrouble?
    @State private var carded: Set<String> = []
    @State private var turn = 0
    @Environment(AppModel.self) private var model
    private struct Writing: Identifiable { let id = UUID(); var draft: OwnTermDraft }
    var body: some View {
        let l = LearningModel.shared, w = find.trimmingCharacters(in: .whitespaces), shown = (all.value ?? []).filter { $0.has(w) }
        SmallPage(title: "My glossary", line: Text("Terms with your own definitions, in your words.")) {
            PocketLine()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let rows = all.value {
                if rows.isEmpty { EmptyCard(symbol: "character.book.closed", words: "Add terms you want to remember, with your own definition. Any of them can become a flashcard.") } else {
                    if rows.count > 5 { FindField(text: $find, name: "Search terms and definitions") }
                    if shown.isEmpty { Text("Nothing found.").type(.body).foregroundStyle(Color.muted) } else { list(shown) }
                }
            } else if all.trouble == nil { WaitingRows(hasPicture: false) }
            Button { draft = Writing(draft: OwnTermDraft()) } label: { Label("Add a term", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-term")
            AwayList(turn: "terms \(turn) \(LearningModel.key(model))", list: { try await l.ask { try await $0.away(in: .glossary, token: $1) } }, bring: { id in try await l.ask { try await $0.put(id, in: .glossary, away: false, token: $1) } }) { await load() }
        }
        .modifier(TakeBack(gone: $gone) { g in work($trouble, load) { try await $0.restore(g.id, in: g.list, token: $1) } })
        .refreshable { await load(); turn += 1 }
        .task(id: LearningModel.key(model)) { l.follow(model); await load(); if l.subjects.value == nil { await l.loadSubjects() } }
        .sheet(item: $draft) { TermForm(draft: $0.draft, load: load) }
    }
    private func list(_ rows: [OwnTerm]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(rows) { t in
                HStack(alignment: .top, spacing: 0) {
                    Button { draft = Writing(draft: OwnTermDraft(t)) } label: {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(verbatim: t.term).type(.headline).foregroundStyle(Color.ink)
                            Text(verbatim: t.meaning).type(.body).foregroundStyle(Color.ink).lineLimit(4)
                            if !t.others.isEmpty { Text("Also called \(t.others.formatted(.list(type: .and)))").type(.caption).foregroundStyle(Color.muted) }
                            if t.isByAI { Text("Written by AI, not checked").type(.caption).foregroundStyle(Color.muted) }
                            if carded.contains(t.id) { Label("Added to your flashcards", systemImage: "checkmark").type(.caption).foregroundStyle(Color.right) }
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, Space.m).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("term-\(t.id)")
                    RowDots(name: t.term, id: t.id) {
                        let subjects = LearningModel.shared.subjects.value ?? []
                        if let c = t.course { Button { card(t, c) } label: { Label("Make a flashcard", systemImage: "rectangle.on.rectangle") } }
                        else if !subjects.isEmpty { Menu { ForEach(subjects) { c in Button { card(t, c.id) } label: { Text(verbatim: c.name) } } } label: { Label("Make a flashcard", systemImage: "rectangle.on.rectangle") } }
                        Button { draft = Writing(draft: OwnTermDraft(t)) } label: { Label("Edit", systemImage: "pencil") }
                        Button { work($trouble, load, { try await $0.put(t.id, in: .glossary, away: true, token: $1) }) { turn += 1 } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                        Button(role: .destructive) { work($trouble, load, { try await $0.delete(t.id, in: .glossary, token: $1) }) { withAnimation(Motion.quick) { gone = Gone(id: t.id, name: t.term, list: .glossary) } } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                .padding(.leading, Space.l).padding(.trailing, Space.xs)
                if t.id != rows.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
    private func card(_ t: OwnTerm, _ course: String) { work($trouble, {}, { try await $0.flashcard(front: t.term, back: t.meaning, course: course, token: $1) }) { carded.insert(t.id) } }
    private func load() async { do { all.take(try await LearningModel.shared.ask { try await $0.ownTerms(token: $1) }) } catch { all.fail(error) } }
}

private struct TermForm: View {
    @State var draft: OwnTermDraft
    let load: () async -> Void
    @State private var first: OwnTermDraft?
    var body: some View {
        FormSheet(title: draft.id == nil ? "New term" : "Edit the term", canSave: draft.canSave, isTouched: first != nil && first != draft, save: { try await $0.save(term: draft, token: $1) }, done: load) {
            WritingBox(title: "Term", text: $draft.term).accessibilityIdentifier("term-name")
            WritingBox(title: "Your definition", text: $draft.meaning, lines: 3...10).accessibilityIdentifier("term-meaning")
            WritingBox(title: "Other names, with a comma between them", text: $draft.others)
            HStack {
                Text("Language").type(.body); Spacer()
                Picker(selection: $draft.tongue) { ForEach(OwnTerm.Tongue.allCases, id: \.self) { Text($0.words).tag($0) } } label: { Text("Language") }.pickerStyle(.menu).labelsHidden()
            }
            .frame(minHeight: Size.tap)
            SubjectChoice(course: $draft.course)
        }
        .onAppear { if first == nil { first = draft } }
    }
}
extension OwnTerm.Tongue { var words: LocalizedStringResource { switch self { case .en: "English"; case .bn: "Bangla"; case .ar: "Arabic"; case .la: "Latin"; case .other: "Other" } } }

// MARK: Useful links

struct OwnLinksPage: View {
    @State private var all = Loaded<[OwnLink]>()
    @State private var only: String?
    @State private var draft: Writing?
    @State private var learnt: OwnLink?
    @State private var gone: Gone?
    @State private var trouble: SignInTrouble?
    @State private var turn = 0
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    private struct Writing: Identifiable { let id = UUID(); var draft: OwnLinkDraft }
    var body: some View {
        let l = LearningModel.shared, rows = all.value ?? [], used = (l.subjects.value ?? []).filter { s in rows.contains { $0.course == s.id } }, shown = rows.filter { only == nil || $0.course == only }
        SmallPage(title: "Resources", line: Text("Websites, videos, tools and articles you come back to.")) {
            PocketLine()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if all.value == nil { if all.trouble == nil { WaitingRows(hasPicture: false) } } else if rows.isEmpty { EmptyCard(symbol: "link", words: "Save links you come back to, like an online encyclopedia or a lecture video.") }
            if !used.isEmpty, rows.count > 1 {
                FlowRow(spacing: Space.s) {
                    Choice(text: Text("All"), isOn: only == nil) { only = nil }
                    ForEach(used) { s in Choice(text: Text(verbatim: s.name), isOn: only == s.id) { only = only == s.id ? nil : s.id } }
                }
            }
            if !shown.isEmpty { list(shown); Text("Visits are only counted; they are no proof of learning.").type(.caption).foregroundStyle(Color.muted) }
            Button { draft = Writing(draft: OwnLinkDraft()) } label: { Label("Add a link", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-web")
            AwayList(turn: "links \(turn) \(LearningModel.key(model))", list: { try await l.ask { try await $0.away(in: .resources, token: $1) } }, bring: { id in try await l.ask { try await $0.put(id, in: .resources, away: false, token: $1) } }) { await load() }
        }
        .modifier(TakeBack(gone: $gone) { g in work($trouble, load) { try await $0.restore(g.id, in: g.list, token: $1) } })
        .refreshable { await load(); turn += 1 }
        .task(id: LearningModel.key(model)) { l.follow(model); await load(); if l.subjects.value == nil { await l.loadSubjects() } }
        .sheet(item: $draft) { LinkForm(draft: $0.draft, load: load) }
        .sheet(item: $learnt) { LearntForm(link: $0) }
    }
    private func list(_ rows: [OwnLink]) -> some View {
        VStack(spacing: 0) {
            ForEach(rows) { r in
                HStack(alignment: .top, spacing: 0) {
                    Button { open(r) } label: {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink)
                            if let a = r.about { Text(verbatim: a).type(.body).foregroundStyle(Color.ink).lineLimit(3) }
                            LeavesFor(r.url?.host())
                            HStack(spacing: Space.s) { Text(r.kind.words); if r.opened > 0 { Text("Opened \(r.opened) times") } }.type(.caption).foregroundStyle(Color.muted)
                        }
                        .multilineTextAlignment(.leading).padding(.vertical, Space.m).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(r.url == nil).accessibilityIdentifier("web-\(r.id)")
                    RowDots(name: r.title, id: r.id) {
                        Button { learnt = r } label: { Label("I studied this", systemImage: "square.and.pencil") }
                        Button { draft = Writing(draft: OwnLinkDraft(r)) } label: { Label("Edit", systemImage: "pencil") }
                        Button { work($trouble, load, { try await $0.put(r.id, in: .resources, away: true, token: $1) }) { turn += 1 } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                        Button(role: .destructive) { work($trouble, load, { try await $0.delete(r.id, in: .resources, token: $1) }) { withAnimation(Motion.quick) { gone = Gone(id: r.id, name: r.title, list: .resources) } } } label: { Label("Delete", systemImage: "trash") }
                    }
                }
                .padding(.leading, Space.l).padding(.trailing, Space.xs)
                if r.id != rows.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
    private func open(_ r: OwnLink) { guard let u = r.url else { return }; openURL(u); Task { try? await LearningModel.shared.ask { try await $0.opened(link: r.id, token: $1) }; await load() } }
    private func load() async { do { all.take(try await LearningModel.shared.ask { try await $0.links(token: $1) }) } catch { all.fail(error) } }
}

private struct LinkForm: View {
    @State var draft: OwnLinkDraft
    let load: () async -> Void
    @State private var first: OwnLinkDraft?
    var body: some View {
        FormSheet(title: draft.id == nil ? "New link" : "Edit the link", canSave: draft.canSave, isTouched: first != nil && first != draft, save: { try await $0.save(link: draft, token: $1) }, done: load) {
            WritingBox(title: "Web address", text: $draft.address, keys: .URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("web-address")
            if !draft.address.isEmpty, OwnLink.safe(draft.address) == nil { Text("Write the whole address, like example.org.").type(.detail).foregroundStyle(Color.muted) }
            WritingBox(title: "Title", text: $draft.title).accessibilityIdentifier("web-title")
            HStack {
                Text("Kind").type(.body); Spacer()
                Picker(selection: $draft.kind) { ForEach(OwnLink.Kind.allCases, id: \.self) { Text($0.words).tag($0) } } label: { Text("Kind") }.pickerStyle(.menu).labelsHidden()
            }
            .frame(minHeight: Size.tap)
            SubjectChoice(course: $draft.course)
            WritingBox(title: "Why it is useful, if you like", text: $draft.about, lines: 2...6)
            WritingBox(title: "Who publishes it, if you like", text: $draft.provider)
            WritingBox(title: "Licence or terms, if you like", text: $draft.licence)
        }
        .onAppear { if first == nil { first = draft } }
    }
}

/// What was learned on a website goes to the student's own lines.
private struct LearntForm: View {
    let link: OwnLink
    @State private var text = ""
    @Environment(\.locale) private var locale
    var body: some View {
        FormSheet(title: "What did you learn?", canSave: !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && whole.count <= OwnLine.longest, isTouched: !text.isEmpty, save: { try await $0.save(line: nil, text: whole, kind: .reflection, isPinned: false, token: $1) }, done: { await LearningModel.shared.loadLines() }) {
            WritingBox(title: "In your own words", text: $text, lines: 4...10).accessibilityIdentifier("learnt")
            Text("Saved to your reflections. It is a note for you, not proof of learning.").type(.detail).foregroundStyle(Color.muted)
        }
    }
    private var whole: String { var r: LocalizedStringResource = "Studied with \(String(link.title.prefix(120))):"; r.locale = locale; return String(localized: r) + "\n" + text.trimmingCharacters(in: .whitespacesAndNewlines) }
}
extension OwnLink.Kind { var words: LocalizedStringResource { switch self { case .website: "Website"; case .video: "Video"; case .book: "Book"; case .article: "Article"; case .tool: "Tool"; case .external_tool: "External tool (3D, simulation)"; case .other: "Other" } } }

// MARK: What is left

/// Every subject: what is still to pass, and the next days.
struct LeftPage: View {
    @State private var all = Loaded<[HurdleCount]>()
    @Environment(AppModel.self) private var model
    var body: some View {
        let l = LearningModel.shared, counted = all.value ?? [], others = (l.subjects.value ?? []).filter { s in !counted.contains { $0.id == s.id } }
        SmallPage(title: "What's left", line: Text("Tests, assignments and exams you still have to pass in each subject. Everything here is what you entered.")) {
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if all.value == nil { if all.trouble == nil { WaitingRows(hasPicture: false) } } else if counted.isEmpty { EmptyCard(symbol: "checklist", words: "Choose a subject and add what you have to pass in it.") }
            ForEach(counted) { c in
                NavigationLink { HurdlesPage(course: c.course.id, name: c.course.name, changed: load) } label: {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(verbatim: c.course.name).type(.headline).foregroundStyle(Color.ink)
                        if c.pending + c.retake == 0 { Label("Everything passed", systemImage: "checkmark.circle.fill").type(.detail).foregroundStyle(Color.right) } else {
                            Text("\(c.pending) to do, \(c.retake) to retake, \(c.cleared) passed").type(.detail, digits: true).foregroundStyle(Color.muted)
                        }
                        ForEach(c.next) { n in HStack { Text(verbatim: n.title).lineLimit(1); Spacer(); DayWords(day: n.due_date) }.type(.detail).foregroundStyle(Color.ink) }
                    }
                    .card().contentShape(.rect)
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("left-\(c.id)")
            }
            if all.value != nil, !others.isEmpty {
                SectionTitle(title: counted.isEmpty ? "Your subjects" : "Other subjects")
                VStack(spacing: 0) {
                    ForEach(others) { s in
                        NavigationLink { HurdlesPage(course: s.id, name: s.name, changed: load) } label: {
                            HStack { Text(verbatim: s.name).type(.body).foregroundStyle(Color.ink); Spacer(); Image(systemName: "chevron.forward").font(.footnote).foregroundStyle(Color.muted) }.padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityIdentifier("left-\(s.id)")
                        if s.id != others.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
            } else if all.value != nil, counted.isEmpty { NavigationLink { SubjectsPage() } label: { Text("Add a subject first") }.buttonStyle(MainButton()) }
        }
        .refreshable { await load() }
        .task(id: LearningModel.key(model)) { l.follow(model); await load(); await l.loadSubjects() }
    }
    private func load() async { do { all.take(try await LearningModel.shared.ask { try await $0.hurdleCounts(token: $1) }) } catch { all.fail(error) } }
}

private struct DayWords: View {
    let day: String
    @Environment(\.locale) private var locale
    private var style: Date.FormatStyle { var s = Date.FormatStyle(locale: locale).day().month(.abbreviated); s.timeZone = .gmt; return s }
    var body: some View {
        if let d = PlanDate.date(day) { Text(d, format: style) }
    }
}

/// One subject: what has to be passed, with its smaller parts.
struct HurdlesPage: View {
    let course: String, name: String, changed: () async -> Void
    @State private var all = Loaded<[Hurdle]>()
    @State private var draft: Writing?
    @State private var gone: Gone?
    @State private var trouble: SignInTrouble?
    private struct Writing: Identifiable { let id = UUID(); var draft: HurdleDraft }
    var body: some View {
        let hasLab = LearningModel.shared.subjects.value?.first { $0.id == course }?.hasLab == true
        // Experiments stand under Lab; without a lab part they stand here.
        let groups = Hurdle.groups((all.value ?? []).filter { !hasLab || !$0.isExperiment })
        SmallPage(title: "What's left", line: Text(verbatim: name)) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if all.value == nil { if all.trouble == nil { WaitingRows(hasPicture: false) } } else if groups.isEmpty { EmptyCard(symbol: "checklist", words: "Add the tests, assignments or exams you have to pass. One can hold smaller parts.") }
            ForEach(groups) { g in
                VStack(alignment: .leading, spacing: 0) {
                    row(g.card, isPart: false, hasParts: !g.parts.isEmpty)
                    if !g.parts.isEmpty { Text("\(g.parts.count { $0.state == .cleared }) of \(g.parts.count) parts passed").type(.caption, digits: true).foregroundStyle(Color.muted).padding(.horizontal, Space.l).padding(.bottom, Space.s) }
                    ForEach(g.parts) { p in RowLine(inset: Space.xl); row(p, isPart: true, hasParts: false).padding(.leading, Space.l) }
                }
                .rows()
            }
            Button { draft = Writing(draft: HurdleDraft(course: course)) } label: { Label("Add", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-hurdle")
        }
        .modifier(TakeBack(gone: $gone) { g in work($trouble, load) { try await $0.restore(g.id, in: g.list, token: $1) } })
        .refreshable { await load() }
        .task { await load() }
        .sheet(item: $draft) { HurdleForm(draft: $0.draft, load: load) }
    }
    private func row(_ h: Hurdle, isPart: Bool, hasParts: Bool) -> some View {
        HStack(spacing: 0) {
            Button { set(h, h.state == .cleared ? .pending : .cleared) } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: h.state == .cleared ? "checkmark.circle.fill" : h.state == .retake ? "arrow.counterclockwise.circle" : "circle").font(.title2).foregroundStyle(h.state == .cleared ? Color.right : h.state == .retake ? Color.wrong : Color.muted)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: h.title).type(isPart ? .body : .headline).foregroundStyle(Color.ink)
                        HStack(spacing: Space.s) { (h.isExperiment ? Text("Experiment") : Text(verbatim: h.kind)); if let d = h.state == .cleared ? h.cleared : h.due { DayWords(day: d) }; if let s = h.score { Text(verbatim: s) } }.type(.caption).foregroundStyle(Color.muted)
                        if h.state == .retake { Text("To retake").type(.caption).foregroundStyle(Color.wrong) }
                    }
                    .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, Space.m).frame(minHeight: Size.row).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(h.state == .cleared ? .isSelected : []).accessibilityIdentifier("hurdle-\(h.id)")
            RowDots(name: h.title, id: h.id) {
                if !isPart { Button { draft = Writing(draft: HurdleDraft(course: course, parent: h.id)) } label: { Label("Add a part", systemImage: "plus") } }
                if h.state != .retake { Button { set(h, .retake) } label: { Label("To retake", systemImage: "arrow.counterclockwise") } }
                Button { draft = Writing(draft: HurdleDraft(h)) } label: { Label("Edit", systemImage: "pencil") }
                Button(role: .destructive) { work($trouble, load, { try await $0.delete(h.id, in: .milestones, token: $1) }) { withAnimation(Motion.quick) { gone = Gone(id: h.id, name: h.title, list: .milestones) } } } label: { Label("Delete", systemImage: "trash") }
            }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.xs)
    }
    private func set(_ h: Hurdle, _ s: Hurdle.State) { work($trouble, load, { try await $0.set(hurdle: h.id, s, token: $1) }) }
    private func load() async { do { all.take(try await LearningModel.shared.ask { try await $0.hurdles(of: course, token: $1) }); await changed() } catch { all.fail(error) } }
}

struct HurdleForm: View {
    @State var draft: HurdleDraft
    let load: () async -> Void
    @State private var first: HurdleDraft?
    @Environment(\.locale) private var locale
    /// What the server offers for these studies; an older one gives no list. Never more than words ready to take.
    private var kinds: [LocalizedStringResource] { let all = (LearningModel.shared.studies?.profile.hurdles ?? []).compactMap(Self.name); return all.isEmpty ? ["class_test", "quiz", "midterm", "final", "assignment", "lab", "homework"].compactMap(Self.name) : all }
    static func name(_ key: String) -> LocalizedStringResource? {
        switch key {
        case "item": "Item"; case "class_test": "Class test"; case "homework": "Homework"; case "quiz": "Quiz"; case "midterm": "Midterm"; case "final": "Final exam"; case "term": "Term exam"; case "assignment": "Assignment"
        case "lab": "Lab report"; case "mock": "Mock test"; case "chapter": "Chapter"; case "practice": "Practice set"; case "card": "Card exam"; case "prof": "Professional exam"; case "ward": "Ward exam"; case "other": "Other"
        default: nil
        }
    }
    var body: some View {
        FormSheet(title: draft.id == nil ? "Something to pass" : "Edit", canSave: draft.canSave, isTouched: first != nil && first != draft, save: { try await $0.save(hurdle: draft, token: $1) }, done: load) {
            WritingBox(title: "Title", text: $draft.title).accessibilityIdentifier("hurdle-title")
            if draft.kind != Hurdle.experiment {
            WritingBox(title: "Kind", text: $draft.kind).accessibilityIdentifier("hurdle-kind")
            FlowRow(spacing: Space.s) {
                ForEach(kinds, id: \.key) { k in
                    let words = said(k)
                    Choice(text: Text(verbatim: words), isOn: draft.kind == words) { draft.kind = words }.accessibilityIdentifier("kind-\(k.key)")
                }
            }
            }
            Toggle(isOn: Binding { draft.due != nil } set: { draft.due = $0 ? PlanDate.text(.now) : nil }) { Text("It has a day").type(.body) }.tint(Color.brand).frame(minHeight: Size.tap)
            if let d = draft.due.flatMap(PlanDate.date) { DatePicker(selection: Binding { d } set: { draft.due = PlanDate.text($0) }, displayedComponents: .date) { Text("Day").type(.body) }.environment(\.timeZone, .gmt) }
            Picker(selection: $draft.state) { Text("To do").tag(Hurdle.State.pending); Text("Passed").tag(Hurdle.State.cleared); Text("To retake").tag(Hurdle.State.retake) } label: { Text("State") }.pickerStyle(.segmented)
            WritingBox(title: "Score, as you like to write it", text: $draft.score)
        }
        .onAppear { if first == nil { first = draft } }
        .task { if LearningModel.shared.studies == nil { await LearningModel.shared.loadStudies() } }
    }
    private func said(_ k: LocalizedStringResource) -> String { var r = k; r.locale = locale; return String(localized: r) }
}
