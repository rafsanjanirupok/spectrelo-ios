import SpectreloCore
import SwiftUI

/// "Ask AI": what somebody looks for, in their own words, and the place in the app. Our own search answers; AI only on a tap.
struct AskPage: View {
    /// From a search that found nothing: asked at once.
    var typed = ""
    @State private var text = ""
    /// What the answer on the page belongs to.
    @State private var asked = ""
    @State private var answer = Loaded<AskAnswer>()
    @State private var isBusy = false
    @State private var turn = 0
    @FocusState private var writes: Bool
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    private static let examples: [LocalizedStringResource] = ["Where are my exam results?", "How do I change my password?", "I want free physics books", "boi kothay pabo?"]

    var body: some View {
        SmallPage(title: "Ask AI", line: Text("Tell us what you are looking for, in your own words. We show you the place in the app.")) {
            VStack(alignment: .leading, spacing: Space.m) {
                TextField(text: $text, prompt: Text("For example: where can I see my marks?"), axis: .vertical) { Text("Ask AI") }
                    .type(.body).foregroundStyle(Color.ink).lineLimit(1...4).focused($writes).submitLabel(.send).accessibilityIdentifier("ask-field")
                    .onChange(of: text) { _, new in
                        // Return sends: the field grows, but a question is one line.
                        if new.contains(where: \.isNewline) { text = new.split(whereSeparator: \.isNewline).joined(separator: " "); ask() }
                        else if new.count > AskAnswer.most { text = String(new.prefix(AskAnswer.most)) }
                    }
                Button { ask() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Ask") } }.buttonStyle(MainButton()).disabled(isBusy || AskAnswer.asked(text) == nil).accessibilityIdentifier("ask-send")
            }
            .card()
            if let t = answer.trouble { TroubleCard(trouble: t) { send(asked, ai: false) } }
            if let a = answer.value { said(a) } else if answer.trouble == nil, !isBusy { examples }
            Text("Your question is read by our search, and only if needed by an AI service to choose from a list of pages. It is not saved.").type(.detail).foregroundStyle(Color.muted)
        }
        .scrollDismissesKeyboard(.interactively)
        .task { if text.isEmpty, AskAnswer.asked(typed) != nil { text = typed; ask() } }
        .sensoryFeedback(.success, trigger: answer.value) { _, new in new?.places.isEmpty == false }
        .accessibilityIdentifier("ask-page")
    }
    private var examples: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Try asking").type(.headline).foregroundStyle(Color.ink)
            VStack(spacing: 0) {
                ForEach(Array(Self.examples.enumerated()), id: \.offset) { n, e in
                    Button { var r = e; r.locale = locale; text = String(localized: r); ask() } label: {
                        HStack { Text(e).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: Space.s); Image(systemName: "arrow.up.backward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
                            .padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("ask-example-\(n)")
                    if n < Self.examples.count - 1 { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
    }

    // MARK: The answer

    @ViewBuilder private func said(_ a: AskAnswer) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let why = a.excuse { Label { excuse(why) } icon: { Image(systemName: "info.circle").accessibilityHidden(true) }.type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("ask-excuse") }
            if a.asksBack { Text("One question back:").type(.detail).foregroundStyle(Color.muted) }
            if let w = a.words { Text(verbatim: w).type(.body).foregroundStyle(Color.ink).accessibilityIdentifier("ask-words") }
            else if !a.places.isEmpty { Text("These look right:").type(.body).foregroundStyle(Color.ink) }
            else { Text("We could not find a place for that. Try other words, or use Search.").type(.body).foregroundStyle(Color.ink).accessibilityIdentifier("ask-none") }
            if !a.places.isEmpty {
                VStack(spacing: 0) { ForEach(Array(a.places.enumerated()), id: \.element.id) { n, p in AskedPlace(place: p).accessibilityIdentifier("ask-place-\(n)"); if n < a.places.count - 1 { RowLine(inset: 72) } } }
                    .buttonStyle(.plain).background(Color.paper, in: .rect(cornerRadius: Size.inner)).clipShape(.rect(cornerRadius: Size.inner))
            }
            switch a.button {
            case .available: Button { send(asked, ai: true) } label: { Label("None of these, ask AI", systemImage: "sparkles") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(isBusy).accessibilityIdentifier("ask-ai")
            case .usedUp:
                Text("Today’s AI share for this page is used up. It comes back tomorrow.").type(.detail).foregroundStyle(Color.muted)
                NavigationLink { HelpPage() } label: { Text("Open Help") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("ask-help")
            case .off: EmptyView()
            }
        }
        .card().opacity(isBusy ? 0.5 : 1)
    }
    private func excuse(_ h: AskAnswer.Helper) -> Text {
        switch h {
        case .usedUp: Text("The AI share for today is used up, so this is our own search only. It comes back tomorrow.")
        case .unavailable: Text("The AI is not reachable right now, so this is our own search only.")
        default: Text("AI is off or not available now, so this is our own search only. Everything else works as usual.")
        }
    }
    private func ask() { guard let q = AskAnswer.asked(text) else { return }; writes = false; send(q, ai: false) }
    private func send(_ q: String, ai: Bool) {
        turn += 1; let mine = turn; asked = q; isBusy = true
        Task {
            do { let a = try await model.ai { try await $0.askPlace(q, ai: ai, token: $1) }; if mine == turn { withAnimation(Motion.quick) { answer.take(a) } } }
            catch { if mine == turn { withAnimation(Motion.quick) { answer = .init(); answer.fail(error) } } }
            if mine == turn { isBusy = false }
        }
    }
}

/// One place of the answer: the page of this app that is the website's, or the book or course itself.
private struct AskedPlace: View {
    let place: AskAnswer.Place
    @Environment(AppModel.self) private var model
    var body: some View {
        switch place.target {
        case .page(let to):
            if let p = SitePlace(to) { SiteLink(place: p) { row(LevelDoor.symbol(p), LevelDoor.light(p)) } }
            else if let p = Place.of(place.path ?? to) { if let go = leaves(p) { Button(action: go) { row(p.symbol, p.light) } } else { NavigationLink { AskedPage(place: p) } label: { row(p.symbol, p.light) } } }
            else { Button { elsewhere(place.path ?? to) } label: { row("arrow.up.forward.app", .physics) } }
        case .thing(let group, let hit): thing(group, hit)
        }
    }
    private func row(_ symbol: String, _ light: Subject) -> some View {
        LinkRow(symbol: symbol, subject: light, title: TypeStyle.own(place.title)) { if let s = place.steps { Text(verbatim: s) } else if case .thing = place.target { Text("Book or course") }; LevelMark(levels: place.others) }
    }
    /// The settings open at the very page that was asked for.
    private func leaves(_ p: Place) -> (() -> Void)? {
        guard p == .settings else { return p.leaves(model) }
        let page: SettingsPage? = switch place.id { case "change-password": .password; case "dark-mode": .appearance; case "sign-out-devices": .devices; case "delete-account": .account; default: nil }
        return { model.opensSettings = page; model.showsYou = true }
    }
    private func elsewhere(_ path: String) {
        switch path {
        case "/today": model.tab = .today
        case "/ebooks": model.courses.isChosen = false; model.tab = .books
        case "/shop": model.tab = .shop
        default: model.opensSettings = .help; model.showsYou = true // about the app itself
        }
    }
    @ViewBuilder private func thing(_ group: String, _ hit: AskAnswer.Hit?) -> some View {
        let id = hit?.id ?? ""
        if hit?.isOwned == false { Button { notOwned(hit) } label: { row("bag.fill", .bangla) } } else {
            switch group {
            case "ebooks": Button { book(id, or: nil) } label: { row("book.closed.fill", .maths) }
            case "site_courses" where hit?.isIn == false: NavigationLink { AllCoursesPage(words: place.title) } label: { row("play.rectangle.fill", .biology) }
            case "site_courses": Button { Task { if model.courses.course(id) == nil { await model.courses.load() }; if let c = model.courses.course(id) { model.courses.pushes = c } } } label: { row("play.rectangle.fill", .biology) }
            case "classes": NavigationLink { FoundClass(id: id) } label: { row("person.3.fill", .biology) }
            case "batches": NavigationLink(value: BatchPlace.home(id)) { row("square.stack.3d.up.fill", .chemistry) }
            case "question_sets" where hit?.kind == "practice_set": Button { model.tab = .exams } label: { row("checklist", .maths) }
            case "question_sets": NavigationLink { FirstQuestionsPage(course: nil, showsOthers: !place.others.isEmpty) } label: { row("checklist", .maths) }
            case "shop": Button { if hit?.kind == "ebook_folder" { folder(id) } else if hit?.kind == "theme" { model.opensSettings = .appearance; model.showsYou = true } else { model.getIt(product: hit?.product ?? id) } } label: { row("bag.fill", .bangla) }
            default: NavigationLink { AllCoursesPage(words: place.title) } label: { row("magnifyingglass", .physics) }
            }
        }
    }
    private func notOwned(_ hit: AskAnswer.Hit?) {
        if let p = hit?.product { model.getIt(product: p) } else if hit?.hasPreview == true, let id = hit?.id { book(id, or: hit?.folder) } else if let f = hit?.folder { folder(f) } else { model.courses.isChosen = false; model.tab = .books }
    }
    private func folder(_ id: String) { model.courses.isChosen = false; model.shelf.opensFolder = id; model.tab = .books }
    private func book(_ id: String, or f: String?) {
        Task {
            if model.hasOwnBooks, !model.shelf.books.contains(where: { $0.id == id }) { await model.loadShelf() }
            if let b = model.shelf.books.first(where: { $0.id == id }) { model.go(to: b) } else { folder(f ?? "") }
        }
    }
}
private struct AskedPage: View {
    let place: Place
    @Namespace private var space
    var body: some View { place.page(space) }
}
extension Place {
    /// The website's page by its path. Nil: a tab of its own, or a page about the app.
    static func of(_ path: String) -> Place? {
        let all: [String: Place] = ["/study": .subjects, "/study/marks": .marks, "/learning": .learning, "/courses": .courses, "/practice": .practice, "/practice/bank": .questions, "/practice/chapter-exams": .engineering, "/leaderboard": .leaderboard,
            "/performance": .analysis, "/plan": .planner, "/plan/exam": .planner, "/plan/left": .left, "/reminders": .reminders, "/reflections": .lines, "/tutor": .teaching, "/my-class": .classes, "/classes": .classes, "/notes": .notes, "/doubts": .doubts, "/focus": .focus]
        let tools: [String: Place] = ["/assistant": .assistant, "/worksheets": .worksheets, "/viva": .oral, "/search": .ask, "/ask": .ask, "/dictionary": .words, "/glossary": .terms, "/resources": .links, "/references": .references, "/audio": .recordings, "/images": .pictures,
            "/tools/packet": .packet, "/settings": .settings, "/support": .help, "/feedback": .feedback, "/trash": .trash, "/orders": .purchases]
        return all[path] ?? tools[path]
    }
}

/// The study words with the ordinary meaning around them, in the server's order.
struct OrderedWords: View {
    let order: WordOrder
    var atEnd: () -> Void = {}
    var body: some View {
        switch order.lead {
        case .none: EmptyView()
        case .words(let own): WordRows(words: own, atEnd: order.rest.isEmpty ? atEnd : {})
        case .base(let s): WordInOurs(study: s).frame(maxWidth: .infinity, alignment: .leading).card()
        case .meaning(let p): PlainMeaning(entries: p.entries, isOld: p.isFromOldBook).card()
        }
        if let e = order.short { PlainMeaning(entries: [e], isBeside: true).card() }
        if order.isRelated { SectionTitle(title: "Related terms") }
        if !order.rest.isEmpty { WordRows(words: order.rest, atEnd: atEnd) }
    }
}

/// The word is there under another form.
struct WordInOurs: View {
    let study: PlainWord.Study
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("“\(Text(verbatim: study.term))” is in our study dictionary.").type(.body).foregroundStyle(Color.ink)
            NavigationLink { WordPage(id: study.slug, given: nil) } label: { Text("Open it").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.accessibilityIdentifier("plain-open")
        }
    }
}

/// Neither dictionary has it.
struct NoMeaning: View {
    let words: String
    var body: some View { Text("Not found in our study dictionary, or in the ordinary dictionary behind it, for “\(Text(verbatim: words))”. Check the spelling.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, alignment: .leading).accessibilityIdentifier("plain-none") }
}

/// What an ordinary dictionary says. `isBeside`: in short, under our own entry.
struct PlainMeaning: View {
    let entries: [PlainWord.Entry]
    var isOld = false
    var isBeside = false
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            intro.type(.detail).foregroundStyle(Color.muted)
            ForEach(Array(entries.enumerated()), id: \.offset) { _, e in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) { english(e.word).type(.headline).foregroundStyle(Color.ink); if let p = e.part { english(p).type(.detail).foregroundStyle(Color.muted) } }
                    ForEach(Array(e.senses.enumerated()), id: \.offset) { _, s in
                        (s.isOld ? Text("\(english(s.text)) \(Text("(old use)"))") : english(s.text)).type(.body).foregroundStyle(Color.ink).textSelection(.enabled)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).environment(\.layoutDirection, .leftToRight)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain).accessibilityIdentifier(isBeside ? "plain-ordinary" : "plain-meaning")
    }
    private var intro: Text {
        if isBeside { return Text("Ordinary meaning:") }
        return isOld ? Text("Not in our study dictionary. Short meaning from an old general dictionary:") : Text("Not in our study dictionary. Short meaning:")
    }
    /// Read aloud in English, whatever the app speaks.
    private func english(_ s: String) -> Text { var a = AttributedString(s); a.languageIdentifier = "en"; return Text(a) }
}
