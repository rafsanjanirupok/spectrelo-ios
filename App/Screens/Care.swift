import SpectreloCore
import SwiftUI

extension AppModel {
    /// The account's own pages of care; made-up ones in the pictures.
    func care<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { if isDemo { return try await work(Self.madeUpCare(language), "made-up") }; return try await call(work) }
    private static var cares: [AppLanguage: API] = [:]
    private static func madeUpCare(_ l: AppLanguage) -> API { if let a = cares[l] { return a }; let a = MadeUpCare(language: l.rawValue).api(); cares[l] = a; return a }
}

/// What was deleted in the last thirty days, on any device. One tap brings it back.
struct TrashPage: View {
    @Environment(AppModel.self) private var model
    @State private var all = Loaded<[Deleted]>()
    @State private var busy: String?
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Trash", line: Text("Deleted things stay here for 30 days. After that they are gone for good.")) {
            if let list = all.value {
                if list.isEmpty { EmptyCard(symbol: "trash", words: "Nothing is in the trash.") }
                ForEach(Deleted.groups(list), id: \.kind) { g in
                    SectionTitle(title: Self.name(g.kind), trailing: Text(g.items.count, format: .number))
                    VStack(spacing: 0) {
                        ForEach(g.items) { d in
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 0) {
                                    (d.title.map { Text(verbatim: $0) } ?? Text("Untitled")).type(.headline).foregroundStyle(Color.ink).lineLimit(2)
                                    if let t = d.goneAt { Text("Gone for good on \(Text(t, format: .dateTime.day().month(.wide)))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                                }
                                Spacer(minLength: 0)
                                Button { restore(d) } label: { Group { if busy == d.id { ProgressView() } else { Text("Bring back").type(.headline).foregroundStyle(Color.brand) } }.frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }
                                    .buttonStyle(PressStyle()).disabled(busy != nil).accessibilityLabel(Text("Bring back “\(d.title ?? "")”")).accessibilityIdentifier("restore-\(d.item)")
                            }
                            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row)
                            if d.id != g.items.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
        }
        .refreshable { await load() }.says(say).task { await load() }
    }
    private func load() async { do { all.take(try await model.care { try await $0.trash(token: $1) }) } catch { all.fail(error) } }
    private func restore(_ d: Deleted) {
        busy = d.id
        Task {
            do {
                try await model.care { try await $0.bringBack(d, token: $1) }
                withAnimation(Motion.settle) { all.value?.removeAll { $0.id == d.id } }; say("It is back in its place"); if !model.isDemo { await model.day.load() }
            } catch { say(error) }
            busy = nil
        }
    }
    private static func name(_ k: String) -> LocalizedStringResource {
        switch k {
        case "courses": "Subjects and courses"; case "topics": "Chapters"; case "lectures": "Lectures"; case "objectives": "Aims"; case "questions": "Questions"; case "notes": "Notes"; case "doubts": "Doubts"; case "glossary": "Own words"
        case "sources": "Books and files"; case "resources": "Resources"; case "references": "References"; case "worksheets": "Worksheets"; case "milestones": "Marks"; case "case-sets": "Case sets"; case "viva-sessions": "Spoken exams"
        case "audio": "Audio"; case "exam-plans": "Study plans"; case "tasks": "Tasks"; case "assessments": "Exams"; case "terms": "Terms of study"; case "reflections": "Reflections"; default: "Other"
        }
    }
}

/// Everything the student made here, as files of their own.
struct DataCopyPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var copy: DataCopy?
    @State private var isKnown = false
    @State private var isPreparing = false
    @State private var fetching: Int?
    @State private var files: [Int: URL] = [:]
    @State private var trouble: LocalizedStringResource?
    var body: some View {
        SmallPage(title: "A copy of my data", line: Text("Everything you made in Spectrelo, to keep for yourself")) {
            Text("Your notes, questions and answers, plans, doubts, marks and the files you uploaded, as a ZIP file. It can hold personal things: keep it in a safe place.").type(.body).foregroundStyle(Color.ink).card()
            if isPreparing { HStack(spacing: Space.m) { ProgressView(); Text("Your copy is being prepared. With many files this takes a minute.").type(.body).foregroundStyle(Color.ink) }.card() }
            else if let c = copy, c.state != .failed {
                VStack(alignment: .leading, spacing: Space.m) {
                    Label { Text(c.state == .preparing ? "The rest is still being prepared" : "Your copy is ready") } icon: { Image(systemName: c.state == .preparing ? "hourglass" : "checkmark.circle.fill").foregroundStyle(c.state == .preparing ? Color.muted : .right) }.type(.headline).foregroundStyle(Color.ink).accessibilityIdentifier(c.state == .preparing ? "copy-rest" : "copy-ready")
                    Text("\(Text("\(c.records) records")), \(Text("\(c.files) files")), \(Text(Int64(c.bytes), format: .byteCount(style: .file)))").type(.detail, digits: true).foregroundStyle(Color.muted)
                    if let u = c.until { Text("Kept for you until \(Text(u, format: .dateTime.day().month(.wide).hour().minute())). After that you can prepare a new one.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    if c.total > 1 { Text("It comes in \(c.total) parts. The first one holds all records.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    ForEach(c.parts) { p in part(p, of: c.total) }
                }
                .card()
            }
            if let trouble { Text(trouble).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("copy-trouble") }
            if !isPreparing, isKnown { Button { prepare() } label: { Text(copy == nil || copy?.state == .failed ? "Prepare my copy" : "Prepare a new one") }.buttonStyle(copy == nil || copy?.state == .failed ? MainButton() : MainButton(fill: .track, text: .ink)).accessibilityIdentifier("copy-prepare") }
            else if !isKnown { ProgressView().frame(maxWidth: .infinity, minHeight: 80) }
        }
        .task(id: isPreparing) { guard !isPreparing else { return }; await look(); while !Task.isCancelled, copy?.state == .preparing { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await look() } } }
        .onDisappear { files.values.forEach { try? FileManager.default.removeItem(at: $0) }; files = [:] }
    }
    @ViewBuilder private func part(_ p: DataCopy.Part, of all: Int) -> some View {
        if let f = files[p.part] {
            ShareLink(item: f) { Label { Text("Save or share part \(p.part)") } icon: { Image(systemName: "square.and.arrow.up") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("copy-share-\(p.part)")
        } else {
            Button { fetch(p) } label: {
                HStack(spacing: Space.s) { if fetching == p.part { ProgressView() } else { Image(systemName: "arrow.down.circle") }; Text("Part \(p.part) of \(all)"); Text(Int64(p.bytes), format: .byteCount(style: .file)).foregroundStyle(Color.muted) }.type(.headline, digits: true).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect)
            }
            .buttonStyle(PressStyle()).disabled(fetching != nil).accessibilityIdentifier("copy-part-\(p.part)")
        }
    }
    private func look() async { do { copy = try await model.care { try await $0.dataCopy(token: $1) }; isKnown = true } catch { isKnown = true; if copy == nil, !(error is CancellationError) { trouble = SignInTrouble(error, google: false)?.words } } }
    private func prepare() {
        isPreparing = true; trouble = nil
        Task {
            do { copy = try await model.care { try await $0.prepareDataCopy(token: $1) } }
            catch { trouble = (error as? APIError)?.status == 429 ? "A copy can be prepared once an hour. Please try again later." : "The copy could not be prepared. Please try again." }
            isPreparing = false
        }
    }
    /// A fresh address each time: one works for ten minutes. The file goes straight to the phone, never through memory.
    private func fetch(_ p: DataCopy.Part) {
        fetching = p.part; trouble = nil
        Task {
            do {
                let api = model.api, mine = URL.temporaryDirectory.appending(path: "spectrelo-data-\(p.part).zip"); try? FileManager.default.removeItem(at: mine)
                if model.isDemo { try Data("made up".utf8).write(to: mine) } else {
                    guard let u = try await model.care({ try await $0.dataCopy(links: true, token: $1) })?.parts.first(where: { $0.part == p.part })?.url, api.isOurs(u) else { throw APIError.unreadable(status: 200) }
                    let (f, r) = try await URLSession.shared.download(from: u); guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.unreadable(status: 200) }
                    try FileManager.default.moveItem(at: f, to: mine)
                }
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: mine.path()); withAnimation(Motion.quick) { files[p.part] = mine }
            } catch { trouble = "The file could not be loaded. Please try again." }
            fetching = nil
        }
    }
}

extension Told.About {
    var name: LocalizedStringResource { switch self { case .bug: "Something is broken"; case .idea: "An idea"; case .content: "A mistake in a text"; case .account: "My account"; case .other: "Something else" } }
    fileprivate var asks: LocalizedStringResource {
        switch self { case .bug: "What did you do, and what went wrong?"; case .idea: "What would make Spectrelo more useful?"; case .content: "Which question or text is wrong, and what should it say?"; case .account: "What do you need help with?"; case .other: "Tell us anything." }
    }
    fileprivate var symbol: String { switch self { case .bug: "ladybug"; case .idea: "lightbulb"; case .content: "text.badge.xmark"; case .account: "person.crop.circle"; case .other: "ellipsis.bubble" } }
}

/// Telling us: what it is about, what happened, and what became of it.
struct TellPage: View {
    /// What is typed stays until it is sent; signing out takes it away.
    static let draft = "tell-draft"
    @Environment(AppModel.self) private var model
    @State private var about: Told.About?
    @AppStorage(TellPage.draft) private var words = ""
    @State private var mail: String?
    @State private var addsPhone = false
    @State private var isSending = false
    @State private var trouble: SignInTrouble?
    @State private var all = Loaded<[Told]>()
    @State private var say = Say()
    private var phone: [String: String] {
        let b = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.bounds.size ?? .zero
        return ["app_version": "iPhone " + YouView.version, "platform": "iOS " + UIDevice.current.systemVersion, "language": model.language.rawValue, "screen": "\(Int(b.width))x\(Int(b.height))"]
    }
    var body: some View {
        SmallPage(title: "Feedback", line: Text("What is broken, or what would help you")) {
            VStack(spacing: 0) {
                ForEach(Told.About.allCases, id: \.self) { a in
                    Button { withAnimation(Motion.quick) { about = a } } label: {
                        HStack(spacing: Space.m) { Image(systemName: a.symbol).foregroundStyle(Color.brand).frame(width: 28); Text(a.name).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); if about == a { Image(systemName: "checkmark").foregroundStyle(Color.brand) } }
                            .padding(.horizontal, Space.l).frame(minHeight: Size.button).contentShape(.rect)
                    }
                    .buttonStyle(PressStyle()).accessibilityAddTraits(about == a ? .isSelected : []).accessibilityIdentifier("about-\(a.rawValue)")
                    if a != Told.About.allCases.last { RowLine(inset: 56) }
                }
            }
            .rows()
            if let about {
                VStack(alignment: .leading, spacing: Space.l) {
                    PlanField(name: about.asks, limit: Told.longest, text: $words, isLong: true).accessibilityIdentifier("tell-words")
                    PlanField(name: "Email for our answer. Leave it empty if you need none.", limit: 254, text: Binding { mail ?? model.saved?.user.email ?? "" } set: { mail = $0 }).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.emailAddress)
                    Toggle(isOn: $addsPhone) { VStack(alignment: .leading, spacing: 0) { Text("Add details about my phone").type(.body).foregroundStyle(Color.ink); Text("App version, iOS version, language and screen size").type(.caption).foregroundStyle(Color.muted) } }.tint(.brand)
                    Text("Your notes, files and study data are never sent along.").type(.caption).foregroundStyle(Color.muted)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { send(about) } label: { if isSending { ProgressView().tint(Color.onBrand) } else { Text("Send") } }.buttonStyle(MainButton()).disabled(isSending || !Told.canSend(about, words)).accessibilityIdentifier("tell-send")
                }
                .card()
            }
            if let list = all.value, !list.isEmpty {
                SectionTitle(title: "What you told us")
                VStack(spacing: 0) {
                    ForEach(list) { t in
                        HStack(alignment: .top, spacing: Space.m) {
                            VStack(alignment: .leading, spacing: 0) {
                                Text(t.about.name).type(.headline).foregroundStyle(Color.ink); if let w = t.words { Text(verbatim: w).type(.detail).foregroundStyle(Color.muted).lineLimit(2) }
                                if let d = t.at { Text(d, format: .dateTime.day().month(.wide).year()).type(.caption, digits: true).foregroundStyle(Color.muted) }
                            }
                            Spacer(minLength: 0); Text(state(t)).type(.detail, digits: true).foregroundStyle(t.state == .fixed ? Color.right : .muted)
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.m).accessibilityElement(children: .combine).accessibilityIdentifier("told-\(t.id)")
                        if t.id != list.last?.id { RowLine(inset: Space.l) }
                    }
                }
                .rows()
            }
        }
        .scrollDismissesKeyboard(.interactively).says(say).task { await load() }
    }
    private func state(_ t: Told) -> LocalizedStringResource { switch t.state { case .received: "Received"; case .in_review: "We are looking at it"; case .fixed: t.version.map { "Fixed in \($0)" } ?? "Fixed"; case .closed: "Closed" } }
    private func load() async { do { all.take(try await model.care { try await $0.told(token: $1) }) } catch { all.fail(error) } }
    private func send(_ a: Told.About) {
        isSending = true; trouble = nil
        Task {
            do { try await model.care { try await $0.tell(a, words, replyTo: mail ?? model.saved?.user.email ?? "", device: addsPhone ? phone : nil, token: $1) }; withAnimation(Motion.settle) { words = ""; about = nil; addsPhone = false }; say("Thank you, we have it"); await load() }
            catch { trouble = SignInTrouble(error, google: false) }
            isSending = false
        }
    }
}

/// Where to turn, what this app is, and whose data it stands on.
struct HelpPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var open
    var body: some View {
        SmallPage(title: "Help and about", line: Text(verbatim: "Spectrelo \(YouView.version)")) {
            VStack(spacing: 0) {
                if model.saved != nil { NavigationLink { TellPage() } label: { row("Feedback", "bubble.left.and.text.bubble.right") }.accessibilityIdentifier("tell"); RowLine(inset: 56) }
                if let u = model.shop.help { Button { open(u) } label: { row("Write to us on WhatsApp", "arrow.up.forward.app") }; RowLine(inset: 56) }
                Button { open(LegalText.mail) } label: { row("Write us an email", "envelope") }
            }
            .buttonStyle(PressStyle()).rows()
            SectionTitle(title: "For study only")
            Text("Spectrelo can be wrong. Check important facts against your books and your teachers.").type(.body).foregroundStyle(Color.ink).card()
            SectionTitle(title: "Where our data comes from")
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Medical terms and their English definitions: U.S. National Library of Medicine (MeSH), public domain."); Text("Some Arabic and Bangla headwords: Wikidata, CC0.")
                Text("Entries on general subjects were written with AI and name the Wikipedia article they draw on."); Text("Schools and universities: Research Organization Registry (ROR), CC0. Being listed does not mean that a school is accredited."); Text("Places: GeoNames, CC BY 4.0.")
            }
            .type(.detail).foregroundStyle(Color.muted).card()
            SectionTitle(title: "Letters")
            Text("Inter, Kalpurush, IBM Plex Sans Arabic and Amiri, under the SIL Open Font License").type(.detail).foregroundStyle(Color.muted).card()
        }
        .task { await model.shop.loadHelp() }
    }
    private func row(_ t: LocalizedStringResource, _ symbol: String) -> some View { HStack(spacing: Space.m) { Image(systemName: symbol).foregroundStyle(Color.brand).frame(width: 28); Text(t).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0) }.padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect) }
}
