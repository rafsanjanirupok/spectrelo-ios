import SpectreloCore
import SwiftUI

/// Questions about the student's own files, answered only from their pages.
struct AssistantPage: View {
    @Environment(AppModel.self) private var model
    @State private var desk = AskDesk()
    @State private var showsTalks = false
    @State private var picksRecordings = false
    @FocusState private var types: Bool
    var given: AskIn?
    /// Words from the search: they stand in the field, and the student sends them.
    var typed: String?
    var body: some View {
        ScrollViewReader { roll in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Space.l) {
                    if let c = desk.choice, c.standing != .ready { AIOff(choice: c) { desk.chose($0) } }
                    talking
                    if let t = desk.trouble { trouble(t) }
                    if isLoading { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
                    Color.clear.frame(height: 1).id("end").accessibilityHidden(true)
                }
                .page()
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: desk.asking) { withAnimation(Motion.settle) { roll.scrollTo("end", anchor: .bottom) } }
        }
        .background(Color.paper).softEdges().navigationTitle(Text("Assistant")).navigationBarTitleDisplayMode(.inline)
        .foot { if desk.standing == .ready { writing } }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button { showsTalks = true } label: { Image(systemName: "clock.arrow.circlepath") }.accessibilityLabel(Text("Conversations")).accessibilityIdentifier("ask-talks")
                if desk.talk != nil { Button { withAnimation(Motion.quick) { desk.begin() } } label: { Image(systemName: "square.and.pencil") }.accessibilityLabel(Text("New conversation")).accessibilityIdentifier("ask-new") }
            }
        }
        .sheet(isPresented: $picksRecordings) { AskRecordingsSheet(desk: desk).presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .sheet(isPresented: $showsTalks) { TalkList(desk: desk).presentationDetents([.medium, .large]).presentationDragIndicator(.visible) }
        .task { if desk.choice == nil { if let given { desk.place = given }; if let typed { desk.words = typed }; await desk.load(model) } }
        .sensoryFeedback(.success, trigger: desk.talk?.messages.count) { a, b in (b ?? 0) > (a ?? 0) && a != nil }
    }

    private var isLoading: Bool { desk.choice == nil && desk.trouble == nil }
    @ViewBuilder private var talking: some View {
        if let t = desk.talk {
            let shown: [AskMessage] = t.messages.filter { $0.kind != .general }
            ForEach(shown) { m in message(m, in: t).id(m.id) }
        } else if desk.asking == nil, desk.standing == .ready { beginning }
        if let q = desk.asking { Asked(words: q); waiting("Looking in your files") }
    }
    private func trouble(_ t: AITrouble) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(t.words).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("ai-trouble")
            if desk.choice == nil { Button { Task { await desk.load(model) } } label: { Text("Try again") }.buttonStyle(MainButton()) }
        }
    }
    private var beginning: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Ask about your own files").type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            Text("The answer comes only from your pages and shows where each sentence is from. Nothing is sent before you press the arrow.").type(.body).foregroundStyle(Color.muted)
            if !desk.files.isEmpty, !desk.files.contains(where: \.isReadable) { Text("None of your files can be searched yet. A scanned page has no words that can be read.").type(.detail).foregroundStyle(Color.wrong) }
            ForEach(Self.examples, id: \.key) { e in
                Button { var e = e; e.locale = model.language.locale; desk.words = String(localized: e); types = true } label: {
                    HStack(spacing: Space.m) { Image(systemName: "text.bubble").foregroundStyle(Color.brand).accessibilityHidden(true); Text(e).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0) }.frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(PressStyle())
            }
        }
        .card()
    }
    private static let examples: [LocalizedStringResource] = ["What are the main points of this chapter?", "Which words does this file explain?", "What is the difference between these two ideas?"]

    @ViewBuilder private func message(_ m: AskMessage, in t: AskTalk) -> some View {
        switch m.kind {
        case .question: Asked(words: m.text ?? "")
        case .answer:
            VStack(alignment: .leading, spacing: Space.m) { CitedView(answer: m.answer); AIFoot(feature: .assistant, id: m.id, answer: m.answer.claims.map(\.text).joined(separator: "\n")) }.card().accessibilityElement(children: .contain).accessibilityIdentifier("ask-answer")
        case .missing:
            VStack(alignment: .leading, spacing: Space.m) {
                Text("This is not in your files").type(.headline).foregroundStyle(Color.ink)
                Text(why(m)).type(.body).foregroundStyle(Color.muted)
                if let g = t.general(for: m) {
                    Divider()
                    Text("A general explanation, not from your files").type(.caption).foregroundStyle(Color.muted)
                    Text(verbatim: g.text ?? "").type(.body).foregroundStyle(Color.ink).textSelection(.enabled).accessibilityIdentifier("ask-general-answer")
                    AIFoot(feature: .assistant, id: g.id, answer: g.text ?? "", hasPages: false)
                } else if desk.explaining == m.id { waiting("Writing a general explanation") }
                else if desk.standing == .ready {
                    Button { Task { await desk.explain(m, model) } } label: { Text("Explain it in general") }.buttonStyle(MainButton(fill: .track, text: .ink)).disabled(desk.asking != nil || desk.explaining != nil).accessibilityIdentifier("ask-general")
                    Text("It will not come from your files. It uses one AI request.").type(.caption).foregroundStyle(Color.muted)
                }
            }
            .card().accessibilityElement(children: .contain).accessibilityIdentifier("ask-missing")
        case .general: EmptyView()
        }
    }
    private func why(_ m: AskMessage) -> LocalizedStringResource {
        switch m.missing { case .notAnswered: "Some parts looked close, but none of them answers the question."; case .notReadable: "The files you chose cannot be searched yet. A scanned page has no words that can be read."; default: "Nothing there matches your question. Try other words, or look in all your files." }
    }
    private func waiting(_ w: LocalizedStringResource) -> some View { HStack(spacing: Space.m) { ProgressView(); Text(w).type(.body).foregroundStyle(Color.muted) }.accessibilityElement(children: .combine) }

    private var writing: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Menu {
                Picker(selection: Binding { desk.place } set: { desk.place = $0 }) {
                    Label("All my files", systemImage: "square.stack").tag(AskIn.all)
                    ForEach(desk.files.filter(\.isReadable)) { f in Label { Text(verbatim: f.title) } icon: { Image(systemName: "doc.text") }.tag(AskIn.file(f.id)) }
                    ForEach(desk.recordings.filter(\.isIncluded)) { r in Label { Text(verbatim: r.title) } icon: { Image(systemName: "waveform") }.tag(AskIn.recording(r.id)) }
                } label: { Text("Look in") }
                if !desk.recordings.isEmpty { Button { picksRecordings = true } label: { Label("Choose recordings", systemImage: "waveform.badge.plus") }.accessibilityIdentifier("ask-recordings") }
            } label: { HStack(spacing: Space.xs) { Text("Look in: \(place)"); Image(systemName: "chevron.up.chevron.down").font(.caption2) }.type(.caption).foregroundStyle(Color.brand).lineLimit(1).frame(minHeight: Size.tap).contentShape(.rect) }
                .accessibilityIdentifier("ask-place")
            HStack(alignment: .bottom, spacing: Space.s) {
                TextField(text: Binding { desk.words } set: { desk.words = String($0.prefix(1000)) }, axis: .vertical) { Text("Your question") }.type(.body).foregroundStyle(Color.ink).lineLimit(1...5).focused($types).accessibilityIdentifier("ask-words")
                Button { types = false; Task { await desk.ask(model) } } label: { Image(systemName: "arrow.up").font(.headline).foregroundStyle(Color.onBrand).frame(width: Size.tap, height: Size.tap).background(Color.brand, in: .circle).opacity(desk.canAsk ? 1 : 0.45) }
                    .buttonStyle(PressStyle()).disabled(!desk.canAsk).accessibilityLabel(Text("Send")).accessibilityIdentifier("ask-send")
            }
            if let n = desk.choice?.left { Text("\(n) AI requests left today").type(.caption, digits: true).foregroundStyle(Color.muted) }
        }
        .padding(.horizontal, Space.l).padding(.bottom, Space.m).glassEffect(.regular, in: .rect(cornerRadius: Size.panel))
    }
    private var place: Text {
        switch desk.place {
        case .all: Text("All my files")
        case .file(let id), .recording(let id), .subject(let id): Text(verbatim: desk.files.first { $0.id == id }?.title ?? desk.recordings.first { $0.id == id }?.title ?? (desk.talk?.askedIn == desk.place ? desk.talk?.label : nil) ?? "…")
        }
    }
}

private struct Asked: View {
    let words: String
    var body: some View { Text(verbatim: words).type(.body).foregroundStyle(Color.onBrand).padding(.horizontal, Space.l).padding(.vertical, Space.m).background(Color.brand, in: .rect(cornerRadius: Size.inner)).frame(maxWidth: .infinity, alignment: .trailing).padding(.leading, Space.xl).accessibilityLabel(Text("You asked: \(Text(verbatim: words))")) }
}

/// The earlier conversations. Only the student sees them.
private struct TalkList: View {
    let desk: AskDesk
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var asksAll = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        NavigationStack {
            List { Group {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if let all = desk.talks.value {
                    if all.isEmpty { Text("No conversations yet").type(.body).foregroundStyle(Color.muted) }
                    ForEach(all) { t in
                        Button { dismiss(); Task { await desk.open(t, model) } } label: {
                            VStack(alignment: .leading, spacing: 0) { Text(verbatim: t.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2); if let d = t.at { Text(d, format: .dateTime.day().month(.wide)).type(.caption, digits: true).foregroundStyle(Color.muted) } }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                        }
                        .accessibilityIdentifier("talk-\(t.id)")
                        .swipeActions { Button("Delete", systemImage: "trash", role: .destructive) { forget(t.id) } }
                    }
                    if !all.isEmpty { Section { Button(role: .destructive) { asksAll = true } label: { Text("Delete all conversations").type(.body) } } footer: { Text("Deleted conversations are gone for good. Your files stay.").type(.caption).foregroundStyle(Color.muted) } }
                } else if let t = desk.talks.trouble { TroubleText(trouble: t) } else { ProgressView() }
            }.listRowBackground(Color.card) }
            .scrollContentBackground(.hidden).background(Color.paper).navigationTitle(Text("Conversations")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .confirmationDialog("Delete all conversations?", isPresented: $asksAll, titleVisibility: .visible) { Button("Delete", role: .destructive) { forget(nil) } }
        }
        .tint(.brand)
    }
    private func forget(_ id: String?) { trouble = nil; Task { do { try await desk.forget(id, model) } catch { trouble = SignInTrouble(error, google: false) } } }
}

// MARK: What every AI answer shares

/// Each sentence, the numbers of its places, what the pages do not say, and the places themselves, which open.
struct CitedView: View {
    let answer: CitedAnswer
    @Environment(AppModel.self) private var model
    @Namespace private var space
    @State private var reads: Book?
    @State private var missing: Int?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(Array(answer.claims.enumerated()), id: \.offset) { _, c in
                VStack(alignment: .leading, spacing: 0) {
                    Text(words(c)).type(.body).foregroundStyle(Color.ink).textSelection(.enabled)
                    if let b = c.basis { Label { Text(b == .source ? "From your pages" : "Worked out from them") } icon: { Image(systemName: b == .source ? "quote.opening" : "circle.dashed") }.type(.caption).foregroundStyle(b == .source ? Color.right : .muted) }
                }
            }
            if let g = answer.gaps { Text("Not in your pages: \(Text(verbatim: g))").type(.detail).foregroundStyle(Color.ink).padding(Space.m).frame(maxWidth: .infinity, alignment: .leading).background(Color.track, in: .rect(cornerRadius: Space.m)) }
            if !answer.citations.isEmpty {
                Text("Where it comes from").type(.caption).foregroundStyle(Color.muted)
                ForEach(answer.citations) { c in place(c) }
            }
        }
        .reader($reads, in: space)
        .task { if model.files.all == nil { await model.files.load() } }
    }
    private func words(_ c: CitedAnswer.Claim) -> AttributedString {
        guard !c.cites.isEmpty else { return AttributedString(c.text) }
        var n = AttributedString(" [" + c.cites.map { $0.formatted(.number.locale(model.language.locale)) }.joined(separator: ", ") + "]"); n.foregroundColor = .brand
        return AttributedString(c.text) + n
    }
    @ViewBuilder private func place(_ c: Citation) -> some View {
        switch c.place {
        case .page(let file, let page, let section):
            let mine = c.state == .gone ? nil : model.files.all?.first { $0.id == file && $0.opens }
            Button { if let mine { var b = Book(mine); b.at = page; b.quote = c.snippet; reads = b } } label: { row(c, section.map { Text(verbatim: $0) } ?? Text("Page \(page)"), opens: mine != nil) }.buttonStyle(PressStyle()).disabled(mine == nil).accessibilityIdentifier("cited-\(c.n)")
        case .moment(let recording, let s):
            NavigationLink { RecordingPage(id: recording, from: Double(s)) } label: { row(c, Text(verbatim: Duration.seconds(s).formatted(.time(pattern: s >= 3600 ? .hourMinuteSecond : .minuteSecond))), opens: c.state != .gone) }.buttonStyle(PressStyle()).disabled(c.state == .gone)
        }
    }
    private func row(_ c: Citation, _ at: Text, opens: Bool) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            Text(c.n, format: .number).type(.caption, digits: true).foregroundStyle(Color.brand).frame(minWidth: 24, minHeight: 24).background(Color.track, in: .rect(cornerRadius: 7))
            VStack(alignment: .leading, spacing: 0) {
                Text("\(Text(verbatim: c.title)), \(at)").type(.detail, digits: true).foregroundStyle(opens ? Color.brand : .ink)
                if let s = c.snippet { Text(verbatim: s).type(.caption).foregroundStyle(Color.muted).lineLimit(3) }
                if let n = note(c) { Text(n).type(.caption).foregroundStyle(Color.wrong) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if opens { Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }
        }
        .frame(minHeight: Size.tap).contentShape(.rect)
    }
    private func note(_ c: Citation) -> LocalizedStringResource? {
        switch c.state {
        case .gone: "This was deleted and cannot be opened."
        case .older: "This is from an older copy of the file. The page may have moved."
        case .changed: "The words of this recording were corrected since."
        case .ok: c.isUnchecked ? "Read from a scanned page and not checked yet. Compare it with the page." : nil
        }
    }
}

/// That it was written by AI and may be wrong, and the way to say so.
struct AIFoot: View {
    let feature: AIReport.Feature, id: String?, answer: String
    /// A general answer has no pages to check it against.
    var hasPages = true
    @State private var reports = false
    @State private var done = false
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.m) {
            Text(hasPages ? "Written by AI. It can be wrong: check the pages." : "Written by AI. It can be wrong: check it in your books.").type(.caption).foregroundStyle(Color.muted); Spacer(minLength: 0)
            if id != nil { Button { reports = true } label: { Text(done ? "Reported" : "Report").type(.caption).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).disabled(done).accessibilityIdentifier("ai-report") }
        }
        .sheet(isPresented: $reports) { if let id { AIReportSheet(feature: feature, id: id, answer: answer) { done = true }.presentationDetents([.medium, .large]) } }
    }
}

private struct AIReportSheet: View {
    let feature: AIReport.Feature, id: String, answer: String, done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var why: AIReport.Why?
    @State private var note = ""
    @State private var adds = false
    var body: some View {
        PlanSheet(title: "Report this answer", save: "Send", canSave: why != nil, isChanged: why != nil || !note.isEmpty, work: {
            guard let why else { return }
            try await model.ai { try await $0.report(ai: feature, id, why, note: note, answer: adds ? answer : nil, token: $1) }; done()
        }) {
            VStack(spacing: 0) {
                ForEach(reasons, id: \.self) { w in
                    Button { why = w } label: { HStack { Text(name(w)).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); if why == w { Image(systemName: "checkmark").foregroundStyle(Color.brand) } }.padding(.horizontal, Space.l).frame(minHeight: Size.button).contentShape(.rect) }
                        .buttonStyle(PressStyle()).accessibilityAddTraits(why == w ? .isSelected : []).accessibilityIdentifier("why-\(w.rawValue)")
                    if w != reasons.last { RowLine(inset: Space.l) }
                }
            }
            .rows()
            PlanField(name: "A short note, if you like", limit: AIReport.longest, text: $note, isLong: true)
            Toggle(isOn: $adds) { VStack(alignment: .leading, spacing: 0) { Text("Send the answer along").type(.body).foregroundStyle(Color.ink); Text("Our team reads your note, and the answer only if you add it.").type(.caption).foregroundStyle(Color.muted) } }.tint(.brand)
        }
    }
    /// A reading of numbers has no files behind it.
    private var reasons: [AIReport.Why] { AIReport.Why.allCases.filter { [.assistant, .explanation].contains(feature) || $0 != .notInMyPages } }
    private func name(_ w: AIReport.Why) -> LocalizedStringResource { switch w { case .wrong: "It is wrong"; case .unsafe: "It is dangerous or hurtful"; case .notInMyPages: "It is not in my files"; case .other: "Something else" } }
}

/// Why AI does not answer now. Where the student can change that, it is one tap away, and the same yes as in Settings.
struct AIOff: View {
    let choice: AIChoice, changed: (AIChoice) -> Void
    @Environment(AppModel.self) private var model
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            switch choice.standing {
            case .off:
                Text("This uses AI").type(.headline).foregroundStyle(Color.ink)
                Text("See what is shared and with whom, and turn it on if you like. Everything else works without it.").type(.body).foregroundStyle(Color.muted)
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { asks = true } label: { Text("Read and turn on AI") }.buttonStyle(MainButton()).accessibilityIdentifier("ai-on")
            case .paused: Text("AI is paused for everyone right now. Please try again later.").type(.body).foregroundStyle(Color.ink)
            case .notConnected: Text("AI is not connected yet. Everything else works as usual.").type(.body).foregroundStyle(Color.ink)
            case .idle: Text("AI cannot answer right now. Please try again later. Everything else works as usual.").type(.body).foregroundStyle(Color.ink)
            case .ready: EmptyView()
            }
        }
        .card()
        .sheet(isPresented: $asks) { AIConsent(choice: choice) { turnOn(backup: $0) } }
    }
    private func turnOn(backup: Bool) {
        trouble = nil; if model.isDemo { changed(.shown(on: true)); return }
        Task { do { changed(try await model.call { try await $0.setAI(true, backup: backup, token: $1) }) } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

/// What an explanation costs: nothing when it was asked before.
struct AICost: View {
    let choice: AIChoice, wasSaved: Bool
    var requests = 1
    var body: some View {
        Group { if wasSaved { Text("You asked this before: it opens without using a request.") } else if let n = choice.left, requests > 1 { Text("\(Text("Uses \(requests) AI requests.")) · \(Text("\(n) left today."))") } else if let n = choice.left { Text("Uses one AI request. \(n) left today.") } else { Text("Uses your own key.") } }.type(.caption, digits: true).foregroundStyle(Color.muted)
    }
}

// MARK: Explain simply

/// One page of the student's own file in pieces; the piece they tap is explained, with the page as its source.
struct ExplainSheet: View {
    let file: OwnFile, page: Int
    /// Words that were chosen on the page already.
    var given: String?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var pieces: [String]?
    @State private var piece: String?
    @State private var language: AppLanguage?
    @State private var choice: AIChoice?
    @State private var wasSaved = false
    @State private var isAsking = false
    @State private var result: PageExplanation?
    @State private var trouble: AITrouble?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let trouble { Text(trouble.words).type(.body).foregroundStyle(Color.wrong) }
                    if let piece { chosen(piece) } else { choosing }
                }
                .page()
            }
            .background(Color.paper).softEdges().navigationTitle(Text("Explain simply")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } }
            }
        }
        .tint(.brand).task { if piece == nil { piece = given }; await load() }
    }
    @ViewBuilder private var choosing: some View {
        if let pieces {
            if pieces.isEmpty { EmptyCard(symbol: "doc.viewfinder", words: "This page has no words that can be read.") } else {
                Text("Page \(page). Tap the part you want explained.").type(.body, digits: true).foregroundStyle(Color.muted)
                ForEach(Array(pieces.enumerated()), id: \.offset) { i, p in
                    Button { withAnimation(Motion.quick) { piece = p; result = nil; trouble = nil } } label: { Text(verbatim: p).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading).card() }.buttonStyle(PressStyle()).accessibilityIdentifier("piece-\(i)")
                }
            }
        } else if trouble != nil { Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton()) } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
    }
    @ViewBuilder private func chosen(_ p: String) -> some View {
        Text(verbatim: p).type(.body).foregroundStyle(Color.ink).padding(.leading, Space.m).overlay(alignment: .leading) { Capsule().fill(Color.brand).frame(width: 3) }
        Button { withAnimation(Motion.quick) { piece = nil; result = nil; trouble = nil } } label: { Text("Choose another part").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).disabled(isAsking)
        if let choice {
            if choice.standing != .ready { AIOff(choice: choice) { self.choice = $0 } } else {
                Picker(selection: Binding { language ?? model.language } set: { language = $0; result = nil }) { ForEach(AppLanguage.allCases) { Text(verbatim: $0.ownName).tag($0) } } label: { Text("Explain in") }.pickerStyle(.segmented).disabled(isAsking)
                if let r = result, r.missing != .otherLanguage {
                    if r.missing != nil { Text("The page does not say enough to explain this part. Try a longer one.").type(.body).foregroundStyle(Color.ink).card() }
                    else { VStack(alignment: .leading, spacing: Space.m) { CitedView(answer: r.answer); AIFoot(feature: .explanation, id: r.id, answer: r.answer.claims.map(\.text).joined(separator: "\n")) }.card().accessibilityElement(children: .contain).accessibilityIdentifier("explained") }
                } else {
                    if result != nil { Text("No answer came in this language, and no request was used. Try again, or choose another language.").type(.body).foregroundStyle(Color.wrong) }
                    Button { ask(p) } label: { if isAsking { ProgressView().tint(Color.onBrand) } else { Text("Explain simply") } }.buttonStyle(MainButton()).disabled(isAsking).accessibilityIdentifier("explain-ask")
                    AICost(choice: choice, wasSaved: wasSaved)
                        .task(id: p + (language ?? model.language).rawValue) { wasSaved = false; wasSaved = (try? await model.ai { [l = (language ?? model.language).rawValue] in try await $0.isExplained(p, file: file.id, page: page, language: l, token: $1) }) ?? false }
                }
            }
        } else if trouble == nil { ProgressView() }
    }
    private func load() async {
        trouble = nil
        do { let w = try await model.ai { try await $0.words(file: file.id, page: page, token: $1) }; pieces = Reading.pieces(w) } catch { trouble = AITrouble(error) }
        do { choice = try await model.aiChoice() } catch { trouble = trouble ?? AITrouble(error) }
    }
    private func ask(_ p: String) {
        isAsking = true; trouble = nil; let l = (language ?? model.language).rawValue
        Task {
            do { let r = try await model.ai { try await $0.explain(p, file: file.id, page: page, language: l, token: $1) }; if piece == p { withAnimation(Motion.settle) { result = r } }; if let c = try? await model.aiChoice() { choice = c } }
            catch { trouble = AITrouble(error) }
            isAsking = false
        }
    }
}

/// Which lectures the assistant may look through: none, until the student ticks one.
private struct AskRecordingsSheet: View {
    let desk: AskDesk
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var busy: String?
    var body: some View {
        NavigationStack {
            SmallPage(title: "Recordings for the assistant", line: Text("Only the ticked ones are looked through. If AI is on, parts of them may go to the AI company with your question.")) {
                VStack(spacing: 0) {
                    ForEach(desk.recordings) { r in
                        Button { busy = r.id; Task { await desk.include(r, !r.isIncluded, model); busy = nil } } label: {
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 0) { Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Text("\(r.lines) lines of text").type(.detail, digits: true).foregroundStyle(Color.muted) }.frame(maxWidth: .infinity, alignment: .leading)
                                if busy == r.id { ProgressView() } else { Image(systemName: r.isIncluded ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(r.isIncluded ? Color.brand : .muted) }
                            }
                            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                        }
                        .buttonStyle(.plain).disabled(busy != nil).accessibilityAddTraits(r.isIncluded ? .isSelected : []).accessibilityIdentifier("include-\(r.id)")
                        if r.id != desk.recordings.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand).sensoryFeedback(.selection, trigger: desk.recordings.filter(\.isIncluded).count)
    }
}

// MARK: Why was I wrong?

/// Offered only after an answer that was wrong; the pages of the student's own files are its source.
struct WhyWrongPart: View {
    let attempt: String
    let question: String
    @Environment(AppModel.self) private var model
    @State private var choice: AIChoice?
    @State private var costs: (hasPages: Bool, wasSaved: Bool)?
    @State private var isOpen = false
    @State private var isAsking = false
    @State private var result: PageExplanation?
    @State private var trouble: AITrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !isOpen {
                Button { withAnimation(Motion.quick) { isOpen = true } } label: { Label { Text("Why was I wrong?") } icon: { Image(systemName: "sparkles") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(PressStyle()).accessibilityIdentifier("why-wrong")
            } else {
                Text("Why was I wrong?").type(.headline).foregroundStyle(Color.ink)
                if let trouble { Text(trouble.words).type(.body).foregroundStyle(Color.wrong) }
                if let r = result {
                    if r.missing != nil { Text(r.missing == .noPages ? "None of your files explains this question yet." : "Your pages do not explain this clearly. Look in your book, or write it down as a doubt.").type(.body).foregroundStyle(Color.ink) } else {
                        CitedView(answer: r.answer)
                        if let h = r.hint { VStack(alignment: .leading, spacing: 0) { Text("To remember it, suggested by AI").type(.caption).foregroundStyle(Color.muted); Text(verbatim: h).type(.body).foregroundStyle(Color.ink).textSelection(.enabled); KeepMemory(words: h, question: question) } }
                        AIFoot(feature: .explanation, id: r.id, answer: r.answer.claims.map(\.text).joined(separator: "\n"))
                    }
                } else if let choice, let costs {
                    if choice.standing != .ready { AIOff(choice: choice) { self.choice = $0 } }
                    else if !costs.hasPages { Text("None of your files explains this question yet.").type(.body).foregroundStyle(Color.ink) }
                    else {
                        Button { ask() } label: { if isAsking { ProgressView().tint(Color.onBrand) } else { Text("Explain with AI") } }.buttonStyle(MainButton()).disabled(isAsking).accessibilityIdentifier("why-ask")
                        AICost(choice: choice, wasSaved: costs.wasSaved)
                    }
                } else if trouble == nil { ProgressView() } else { Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
            }
        }
        .task(id: isOpen) { if isOpen, costs == nil { await load() } }
    }
    private func load() async { trouble = nil; do { choice = try await model.aiChoice(); costs = try await model.ai { try await $0.whyWrongCosts(attempt, token: $1) } } catch { trouble = AITrouble(error) } }
    private func ask() {
        isAsking = true; trouble = nil
        Task { do { let r = try await model.ai { try await $0.whyWrong(attempt, token: $1) }; withAnimation(Motion.settle) { result = r } } catch { trouble = AITrouble(error) }; isAsking = false }
    }
}
