import AVFoundation
import SpectreloCore
import SwiftUI

/// The dictionary: search in any language, what suits the student, the words kept, and all of them.
struct DictionaryPage: View {
    @State private var query: DictionaryQuery
    @State private var shelves: DictionaryShelves?
    @State private var offered: [DictionaryEntry] = []
    @Environment(AppModel.self) private var model
    init(words: String = "") { _query = State(initialValue: DictionaryQuery(words: words)) }

    var body: some View {
        let learning = LearningModel.shared
        SmallPage(title: "Dictionary", line: shelves.map { s in Text("\(s.groups.reduce(0) { $0 + $1.count }) words") } ?? Text("Search a word in any language")) {
            if model.hasSamples, !model.isDemo { SampleNote() }
            WordFilters(query: $query, shelves: shelves)
            if query.isPlain {
                if !learning.recent.isEmpty { RecentWords() }
                if !offered.isEmpty { SectionTitle(title: "For you"); WordRows(words: offered) }
                SectionTitle(title: "All words")
            }
            FoundWords(query: query)
            Text("For study. Check important facts against your course sources.").type(.detail).foregroundStyle(Color.muted)
        }
        .searchable(text: $query.words, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Search a word in any language"))
        .autocorrectionDisabled().textInputAutocapitalization(.never)
        .task(id: LearningModel.key(model)) {
            learning.follow(model)
            // Both are extras: the list below says what is wrong when nothing can be loaded.
            async let s = try? learning.ask { try await $0.dictionaryShelves(token: $1) }
            async let o = try? learning.ask { try await $0.wordsForMe(token: $1) }
            shelves = await s; offered = Array((await o ?? []).prefix(6))
        }
    }
}

/// The dictionary's part of the search page: a section of its list.
struct DictionaryResults: View {
    let query: String
    @State private var found = Loaded<WordOrder>()
    @Environment(AppModel.self) private var model
    var body: some View {
        Section {
            if let o = found.value {
                switch o.lead {
                case .none: EmptyView()
                case .words(let own): ForEach(own) { row($0) }
                case .base(let s): WordInOurs(study: s)
                case .meaning(let p): PlainMeaning(entries: p.entries, isOld: p.isFromOldBook).padding(.vertical, Space.s)
                }
                if let e = o.short { PlainMeaning(entries: [e], isBeside: true).padding(.vertical, Space.s) }
                if o.isRelated { Text("Related terms").type(.caption).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader) }
                ForEach(o.rest.prefix(5)) { row($0) }
            }
            NavigationLink { DictionaryPage(words: query) } label: {
                HStack(spacing: Space.m) {
                    if let t = found.trouble { TroubleText(trouble: t).foregroundStyle(Color.muted) } else if found.value?.isEmpty == true { Text("No word like this. Open the dictionary").type(.body).foregroundStyle(Color.ink) } else { Text("Search in the dictionary").type(.body).foregroundStyle(Color.ink) }
                    if found.value == nil, found.trouble == nil { Spacer(); ProgressView() }
                }
                .frame(minHeight: Size.tap)
            }
            .accessibilityIdentifier("open-dictionary")
            .task(id: LearningModel.key(model) + query) {
                try? await Task.sleep(for: .milliseconds(200)); guard !Task.isCancelled else { return }
                LearningModel.shared.follow(model)
                do { let l = try await LearningModel.shared.lookUp(.init(words: query)); if !Task.isCancelled { found.take(WordOrder(l.list.words, l.plain)) } } catch { if !Task.isCancelled { found.fail(error) } }
            }
        } header: { Text("Dictionary").type(.caption) }
    }
    private func row(_ e: DictionaryEntry) -> some View { NavigationLink { WordPage(id: e.id, given: e) } label: { WordLine(entry: e) } }
}

private struct WordFilters: View {
    @Binding var query: DictionaryQuery
    let shelves: DictionaryShelves?
    @Environment(AppModel.self) private var model
    var body: some View {
        FlowRow(spacing: Space.s) {
            Choice(text: Text("Saved words"), isOn: query.isSaved) { query.isSaved.toggle() }.accessibilityIdentifier("saved-words")
            if let groups = shelves?.groups, groups.count > 1 {
                chip(query.category.map { Text(DictionaryEntry.name(of: $0)) } ?? Text("All subjects"), isOn: query.category != nil) {
                    Picker(selection: $query.category) {
                        Text("All subjects").tag(String?.none)
                        ForEach(groups) { g in Text("\(Text(DictionaryEntry.name(of: g.category))), \(g.count)").tag(String?.some(g.category)) }
                    } label: { Text("Subject") }
                }
                .accessibilityIdentifier("word-subject")
            }
            // The server knows first letters in English only.
            if model.language == .english, let letters = shelves?.letters, letters.count > 1 {
                chip(query.letter.map { Text(verbatim: $0) } ?? Text("All letters"), isOn: query.letter != nil) {
                    Picker(selection: $query.letter) { Text("All letters").tag(String?.none); ForEach(letters.keys.sorted(), id: \.self) { Text(verbatim: $0).tag(String?.some($0)) } } label: { Text("First letter") }
                }
            }
            Choice(text: Text("A to Z"), isOn: query.isAlphabetical) { query.isAlphabetical.toggle() }
        }
    }
    private func chip(_ text: Text, isOn: Bool, @ViewBuilder _ choices: () -> some View) -> some View {
        Menu(content: choices) {
            HStack(spacing: Space.s) { text.type(.headline); Image(systemName: "chevron.down").font(.caption.weight(.semibold)) }
                .foregroundStyle(isOn ? Color.onBrand : .ink).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).background(isOn ? Color.brand : .card, in: .capsule)
        }
    }
}

private struct RecentWords: View {
    var body: some View {
        let learning = LearningModel.shared
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline) {
                SectionTitle(title: "Recent")
                Button { withAnimation(Motion.quick) { learning.forgetWords() } } label: { Text("Clear").type(.detail).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap, alignment: .trailing).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("clear-words")
            }
            FlowRow(spacing: Space.s) {
                ForEach(learning.recent) { r in
                    NavigationLink { WordPage(id: r.id) } label: { Text(verbatim: r.term).type(.body).foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.card, in: .capsule) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("recent-\(r.id)")
                }
            }
        }
    }
}

/// The answer to what is typed and chosen. The words before stay until the new ones are here.
private struct FoundWords: View {
    let query: DictionaryQuery
    @State private var words = Loaded<[DictionaryEntry]>()
    @State private var plain: PlainWord?
    @State private var next: Int?
    @State private var isWaiting = false
    @Environment(AppModel.self) private var model
    private struct Wanted: Hashable { let query: DictionaryQuery, key: String }
    var body: some View {
        Group {
            if let all = words.value {
                let order = WordOrder(all, plain)
                if order.isEmpty { nothing.card() } else {
                    OrderedWords(order: order) { Task { await more() } }.opacity(isWaiting ? 0.5 : 1)
                    if next != nil { ProgressView().frame(maxWidth: .infinity, minHeight: Size.tap) }
                }
            } else if words.trouble == nil { WaitingRows() }
            if let t = words.trouble { TroubleCard(trouble: t) { Task { await load() } } }
        }
        .task(id: Wanted(query: query, key: LearningModel.key(model))) {
            if words.value != nil { try? await Task.sleep(for: .milliseconds(200)) }
            if !Task.isCancelled { await load() }
        }
    }
    @ViewBuilder private var nothing: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if query.isSaved, query.words.isEmpty { Text("No saved words yet").type(.headline).foregroundStyle(Color.ink); Text("Open a word and tap the bookmark to keep it here.").type(.detail).foregroundStyle(Color.muted) }
            else if query.isPlain { Text("The dictionary is empty").type(.headline).foregroundStyle(Color.ink); Text("The Spectrelo team adds the words. Look again soon.").type(.detail).foregroundStyle(Color.muted) }
            else { Text("No matching words").type(.headline).foregroundStyle(Color.ink); Text("Try a shorter spelling, another language or another subject.").type(.detail).foregroundStyle(Color.muted) }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("no-words")
    }
    private func load() async {
        let q = query; isWaiting = true; defer { if q == query { isWaiting = false } }
        LearningModel.shared.follow(model)
        do { let l = try await LearningModel.shared.lookUp(q); if q == query, !Task.isCancelled { plain = l.plain; words.take(l.list.words); next = l.list.next } } catch { if q == query { words.fail(error) } }
    }
    private func more() async {
        guard let page = next else { return }
        let q = query; next = nil
        do {
            let l = try await LearningModel.shared.ask { try await $0.dictionary(q, page: page, token: $1) }
            guard q == query, let have = words.value else { return }
            let known = Set(have.map(\.id)); words.take(have + l.words.filter { !known.contains($0.id) }); next = l.next
        } catch { if q == query { words.fail(error); next = page } }
    }
}

struct WordRows: View {
    let words: [DictionaryEntry]
    var atEnd: () -> Void = {}
    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(words) { e in
                NavigationLink { WordPage(id: e.id, given: e) } label: { WordLine(entry: e).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityIdentifier("word-\(e.id)").onAppear { if e.id == words.last?.id { atEnd() } }
                if e.id != words.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

private struct WordLine: View {
    let entry: DictionaryEntry
    @Environment(AppModel.self) private var model
    var body: some View {
        let s = entry.shown(in: model.language.rawValue)
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(s.word, in: s.wordLanguage).type(.headline).foregroundStyle(Color.ink)
                if let m = s.meaning { Text(m, in: s.language).type(.detail).foregroundStyle(Color.muted).lineLimit(2) }
                if let m = entry.match { Text("Matched: \(Text(m.text, in: m.language))").type(.caption).foregroundStyle(Color.muted) }
                if let b = entry.because { Text("From \(Text(verbatim: b.label))").type(.caption).foregroundStyle(Color.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if LearningModel.shared.isSaved(entry) { Image(systemName: "bookmark.fill").font(.footnote).foregroundStyle(Color.brand).accessibilityLabel(Text("Saved")) }
        }
        .accessibilityElement(children: .combine)
    }
}

private extension Text {
    /// VoiceOver reads the words in their own language.
    init(_ words: String, in language: String) { var a = AttributedString(words); a.languageIdentifier = language; self.init(a) }
}

/// One word, with all the server knows of it.
struct WordPage: View {
    let id: String
    var given: DictionaryEntry?
    @State private var whole: DictionaryEntry?
    @State private var trouble: SignInTrouble?
    @State private var saving: SignInTrouble?
    @State private var isGone = false
    @State private var isCarded = false
    @State private var voice = AVSpeechSynthesizer()
    @Environment(AppModel.self) private var model

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if isGone { Text("This word is not in the dictionary any more.").type(.body).foregroundStyle(Color.muted).card() } else if let e = whole ?? given { page(e) } else if trouble == nil { WaitingRows() }
                if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
            }
            .page()
        }
        .softEdges().background(Color.paper).navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let e = whole ?? given, !isGone {
                let on = LearningModel.shared.isSaved(e)
                Button { saving = nil; Task { do { try await LearningModel.shared.save(e, !on) } catch { saving = SignInTrouble(error, google: false) } } } label: { Image(systemName: on ? "bookmark.fill" : "bookmark").contentTransition(.symbolEffect(.replace)) }
                    .accessibilityLabel(on ? Text("Remove from saved words") : Text("Save this word")).accessibilityIdentifier("save-word").sensoryFeedback(.selection, trigger: on)
            }
        }
        .task(id: LearningModel.key(model)) { await load() }
        .onDisappear { voice.stopSpeaking(at: .immediate) }
    }

    @ViewBuilder private func page(_ e: DictionaryEntry) -> some View {
        let l = model.language.rawValue, s = e.shown(in: l)
        VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .center, spacing: Space.m) {
                Text(s.word, in: s.wordLanguage).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                if let v = speaker(s.wordLanguage) {
                    Button { say(s.word, v) } label: { Image(systemName: "speaker.wave.2.fill").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).background(Color.card, in: .circle) }
                        .buttonStyle(PressStyle()).accessibilityLabel(Text("Say the word")).accessibilityIdentifier("say-word")
                }
            }
            if s.wordLanguage != "en", s.word != e.term { Text(e.term, in: "en").type(.headline).foregroundStyle(Color.muted) }
            FlowRow(spacing: Space.s) {
                Text(DictionaryEntry.name(of: e.category))
                if let p = e.partOfSpeech { Text(DictionaryEntry.kind(of: p)) }
                if let i = e.ipa { Text(verbatim: "/\(i)/").accessibilityLabel(Text("Pronunciation")).accessibilityValue(Text(verbatim: i)).environment(\.layoutDirection, .leftToRight) }
            }
            .type(.detail).foregroundStyle(Color.muted)
            if let saving { TroubleText(trouble: saving).foregroundStyle(Color.wrong) }
        }
        let subjects = LearningModel.shared.subjects.value ?? []
        VStack(alignment: .leading, spacing: Space.m) {
            if let m = s.meaning { Text(m, in: s.language).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) } else { Text("There is no explanation of this word yet.").type(.body).foregroundStyle(Color.muted) }
            if s.isStandIn { Text("There is no explanation in your language yet. This one is in \(Text(Self.name(s.language))).").type(.detail).foregroundStyle(Color.muted) }
            TrustLine(trust: e.trust(in: l))
            FlowRow(spacing: Space.s) {
                if let m = s.meaning, let v = speaker(s.language) { chip("Hear the meaning", "speaker.wave.2") { say(m, v) }.accessibilityIdentifier("say-meaning") }
                if s.meaning != nil, !subjects.isEmpty {
                    if isCarded { Label("Added to your flashcards", systemImage: "checkmark").type(.headline).foregroundStyle(Color.right).frame(minHeight: Size.tap).accessibilityIdentifier("carded") } else {
                        Menu { ForEach(subjects) { c in Button { card(e, c.id, s.wordLanguage) } label: { Text(verbatim: c.name) } } } label: { ChipLabel(words: "Make a flashcard", symbol: "rectangle.on.rectangle") }
                            .buttonStyle(.plain).accessibilityIdentifier("make-card")
                    }
                }
            }
        }
        .card()
        ExplainWordPart(slug: e.id)
        if let r = s.reference { part("In the words of the reference") { Text(r, in: s.language).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) } }
        if let x = s.example { part("Example") { Text(x, in: s.language).type(.body).foregroundStyle(Color.ink) } }
        if !s.synonyms.isEmpty { part("Also called") { Text(verbatim: s.synonyms.formatted(.list(type: .and, width: .narrow).locale(model.language.locale))).type(.body).foregroundStyle(Color.ink) } }
        if let p = e.picture { WordPicture(entry: e, picture: p, word: s.word) }
        let others = e.others(than: s)
        if !others.isEmpty {
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Space.l) {
                    ForEach(others, id: \.language) { t in
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text(Self.name(t.language)).type(.caption).foregroundStyle(Color.muted)
                            Text(t.term, in: t.language).type(.headline).foregroundStyle(Color.ink)
                            if let m = t.simple ?? t.reference { Text(m, in: t.language).type(.body).foregroundStyle(Color.ink) }
                            if let x = t.example { Text(x, in: t.language).type(.detail).foregroundStyle(Color.muted) }
                            if !t.synonyms.isEmpty { Text("Also called: \(Text(verbatim: t.synonyms.formatted(.list(type: .and, width: .narrow))))").type(.detail).foregroundStyle(Color.muted) }
                            TrustLine(trust: e.trust(of: t))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.top, Space.m)
            } label: { Text("Other languages").type(.headline).foregroundStyle(Color.ink).frame(minHeight: Size.tap) }
                .tint(Color.muted).padding(.horizontal, Space.l).padding(.vertical, Space.s).rows().accessibilityIdentifier("other-languages")
        }
        if !e.related.isEmpty {
            SectionTitle(title: "Related words")
            FlowRow(spacing: Space.s) {
                ForEach(e.related) { r in
                    NavigationLink { WordPage(id: r.id) } label: { Text(verbatim: r.term(in: l)).type(.body).foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.card, in: .capsule) }
                        .buttonStyle(PressStyle()).accessibilityIdentifier("related-\(r.id)")
                }
            }
        }
        if whole != nil {
            VStack(alignment: .leading, spacing: Space.xs) {
                if let who = e.reviewer, let day = e.checked { Text("Reviewed by \(Text(verbatim: who)), \(Text(day, format: .dateTime.day().month().year()))") } else if e.trust(in: l) == .checkedByAI, let day = e.checked { Text("Checked by AI, \(Text(day, format: .dateTime.day().month().year()))") }
                ForEach(e.sources, id: \.self) { s in Text("Source: \(Text(verbatim: [s.title, s.url].compactMap { $0 }.joined(separator: ", ")))") }
                if let m = e.mesh { Text(verbatim: "MeSH \(m)") }
                if let c = e.licence { Text("Licence: \(Text(verbatim: c))") }
                Text("For study. Check important facts against your course sources.")
            }
            .type(.caption).foregroundStyle(Color.muted).textSelection(.enabled).environment(\.timeZone, model.zone)
        }
    }
    private func chip(_ words: LocalizedStringResource, _ symbol: String, _ act: @escaping () -> Void) -> some View { Button(action: act) { ChipLabel(words: words, symbol: symbol) }.buttonStyle(PressStyle()) }
    private func card(_ e: DictionaryEntry, _ course: String, _ language: String) {
        saving = nil; Task { do { try await LearningModel.shared.ask { try await $0.flashcard(of: e.id, course: course, language: language, token: $1) }; withAnimation(Motion.settle) { isCarded = true } } catch { saving = SignInTrouble(error, google: false) } }
    }
    private func part(_ title: LocalizedStringResource, @ViewBuilder _ words: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) { Text(title).type(.caption).foregroundStyle(Color.muted); words() }.card().accessibilityElement(children: .combine)
    }
    private func load() async {
        let learning = LearningModel.shared; learning.follow(model); trouble = nil
        if learning.subjects.value == nil { Task { await learning.loadSubjects() } }
        do { let e = try await learning.ask { try await $0.word(id, token: $1) }; whole = e; isGone = false; learning.opened(e, as: e.shown(in: model.language.rawValue).word) }
        catch let e as APIError where e.status == 404 { isGone = true } catch { if !Task.isCancelled { trouble = SignInTrouble(error, google: false) } }
    }
    private func speaker(_ language: String) -> AVSpeechSynthesisVoice? { AVSpeechSynthesisVoice.speechVoices().first { $0.language.hasPrefix(language + "-") } }
    private func say(_ word: String, _ v: AVSpeechSynthesisVoice) { voice.stopSpeaking(at: .immediate); let u = AVSpeechUtterance(string: word); u.voice = v; u.rate = AVSpeechUtteranceDefaultSpeechRate * 0.9; voice.speak(u) }
    private static func name(_ code: String) -> LocalizedStringResource { AppLanguage(rawValue: code).map { l -> LocalizedStringResource in switch l { case .english: "English"; case .bangla: "Bangla"; case .arabic: "Arabic" } } ?? TypeStyle.own(Locale.current.localizedString(forLanguageCode: code) ?? code) }
}

private struct ChipLabel: View {
    let words: LocalizedStringResource, symbol: String
    var body: some View { Label { Text(words) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(Color.brand).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.paper, in: .capsule).contentShape(.capsule) }
}

/// Who checked the words above: never more than is true.
private struct TrustLine: View {
    let trust: DictionaryEntry.Trust
    var body: some View {
        let (name, help, symbol): (LocalizedStringResource, LocalizedStringResource, String) = switch trust {
        case .reviewed: ("Reviewed reference", "Checked by a named reviewer. Still check important facts against your course sources.", "checkmark.seal.fill")
        case .checkedByAI: ("Checked by AI", "Checked by an AI model, not yet by a person. It may still have mistakes.", "sparkles")
        case .contributor: ("Contributor draft, not reviewed", "Not yet checked by a reviewer. It may have mistakes.", "pencil")
        case .draft: ("Review pending", "Not yet checked by a reviewer. It may have mistakes.", "clock")
        }
        HStack(alignment: .firstTextBaseline, spacing: Space.s) {
            Image(systemName: symbol).font(.footnote).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) { Text(name).type(.detail).foregroundStyle(Color.ink); Text(help).type(.caption) }
        }
        .foregroundStyle(Color.muted).accessibilityElement(children: .combine)
    }
}

private struct WordPicture: View {
    let entry: DictionaryEntry, picture: DictionaryEntry.Picture, word: String
    @State private var image: UIImage?
    @State private var isMissing = false
    var body: some View {
        if !isMissing {
            VStack(alignment: .leading, spacing: Space.s) {
                ZStack { Color.field; if let image { Image(uiImage: image).resizable().scaledToFit() } else { ProgressView() } }
                    .aspectRatio(CGFloat(picture.width ?? 16) / CGFloat(max(1, picture.height ?? 9)), contentMode: .fit).clipShape(.rect(cornerRadius: Size.inner))
                    .accessibilityElement().accessibilityLabel(Text("Picture of \(Text(verbatim: word))")).accessibilityAddTraits(.isImage)
                Text("Picture: \(Text(verbatim: [picture.credit, picture.licence, picture.source].compactMap { $0 }.joined(separator: ", ")))").type(.caption).foregroundStyle(Color.muted)
            }
            .card(Space.m)
            .task(id: picture.url) { if let d = try? await LearningModel.shared.ask({ try await $0.picture(of: entry, token: $1) }), let i = await UIImage(data: d)?.byPreparingForDisplay() { image = i } else if !Task.isCancelled { isMissing = true } }
        }
    }
}

extension DictionaryEntry {
    /// The server's subjects in the app's words. A new one shows as it is written.
    static func name(of category: String) -> LocalizedStringResource {
        switch category {
        case "physics": "Physics"; case "chemistry": "Chemistry"; case "biology": "Biology"; case "mathematics": "Mathematics"; case "statistics": "Statistics"; case "economics": "Economics"
        case "business_and_management": "Business and management"; case "accounting_and_finance": "Accounting and finance"; case "law": "Law"; case "computer_science": "Computer science"
        case "history_and_politics": "History and politics"; case "geography_and_environment": "Geography and environment"; case "general": "General"; case "word_part": "Prefixes and suffixes"
        case "anatomy": "Anatomy"; case "physiology": "Physiology"; case "microbiology": "Microbiology"; case "biochemistry": "Biochemistry"
        default: TypeStyle.own(category.replacing("_", with: " ").capitalized)
        }
    }
    static func kind(of part: String) -> LocalizedStringResource {
        switch part {
        case "noun": "Noun"; case "adjective": "Adjective"; case "verb": "Verb"; case "adverb": "Adverb"; case "prefix": "Prefix"; case "suffix": "Suffix"; case "root": "Root"; case "phrase": "Phrase"; case "abbreviation": "Abbreviation"
        default: TypeStyle.own(part.replacing("_", with: " "))
        }
    }
}
