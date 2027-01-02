import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

/// One recording: the player on top, its text and the notes under it.
struct RecordingPage: View {
    let id: String
    var from: Double?
    var goneAway: ((TakenOut) -> Void)?
    init(id: String, from: Double? = nil, _ goneAway: ((TakenOut) -> Void)? = nil) { self.id = id; self.from = from; self.goneAway = goneAway }
    private enum Part: Hashable { case text, notes }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var thing = Loaded<Recording>()
    @State private var player = SoundPlayer()
    @State private var part = Part.text
    @State private var find = ""
    @State private var follows = true
    @State private var corrects: Recording.Line?
    @State private var makes = false
    @State private var edits = false
    @State private var picks = false
    @State private var drops = false
    @State private var isBusy = false
    @State private var note = ""
    @State private var noteAt: Double?
    @State private var changes: Recording.Note?
    @State private var file: URL?
    @State private var drafts: DraftFrom?
    @State private var packs: PackFrom?
    @State private var say = Say()
    var body: some View {
        ScrollViewReader { view in
            SmallPage(title: "Recording", line: Text(verbatim: thing.value?.title ?? "")) {
                if let r = thing.value {
                    controls(r)
                    if let file { ShareLink(item: file) { Label("Save or share the file", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("recording-share") }
                    Picker(selection: $part) { Text("Text").tag(Part.text); Text("Notes").tag(Part.notes) } label: { Text("Text and notes") }.pickerStyle(.segmented).accessibilityIdentifier("recording-part")
                    if part == .text { text(r, view) } else { notes(r) }
                } else if let t = thing.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            }
        }
        .toolbar { if let r = thing.value { menu(r) } }
        .task { PracticeModel.shared.follow(model); await load() }.says(say)
        .onChange(of: player.refusals) { say("Finish the recording that is running first.") }
        .onDisappear { if !makes { player.close() } }
        .sheet(item: $corrects) { l in LineSheet(line: l) { new in if var r = thing.value, let i = r.lines.firstIndex(where: { $0.id == new.id }) { r.lines[i] = new; thing.take(r) } } }
        .sheet(isPresented: $makes) { if let r = thing.value { MakeTextSheet(recording: r) { thing.take($0) } } }
        .sheet(isPresented: $edits) { if let r = thing.value { RecordingEdit(recording: r) { await load() } } }
        .sheet(item: $changes) { n in NoteSheet(note: n) { await load() } }
        .sheet(item: $drafts) { DraftQuestionsSheet(from: $0) }
        .sheet(item: $packs) { StudyPackSheet(from: $0) { p in if case .second(let s) = p { player.play(from: Double(s)) } } }
        .fileImporter(isPresented: $picks, allowedContentTypes: ["srt", "vtt"].compactMap { UTType(filenameExtension: $0) } + [.plainText]) { r in if case .success(let u) = r { bring(u) } }
        .confirmationDialog(Text("Delete the text of this recording? The sound and your notes stay. Your corrections are lost."), isPresented: $drops, titleVisibility: .visible) { Button("Delete the text", role: .destructive) { work { try await $0.deleteText(of: id, token: $1) } } }
    }

    // MARK: The player

    private func controls(_ r: Recording) -> some View {
        VStack(spacing: Space.m) {
            Slider(value: Binding { min(player.time, max(1, player.length)) } set: { player.go(to: $0) }, in: 0...max(1, player.length)) { Text("Place in the recording") }.tint(Color.brand).accessibilityValue(Text(sound: player.time))
            HStack { Text(sound: player.time).accessibilityIdentifier("sound-time"); Spacer(); Text(sound: player.length) }.type(.detail, digits: true).foregroundStyle(Color.muted)
            HStack(spacing: Space.xl) {
                Button { player.skip(-10) } label: { Image(systemName: "gobackward.10").font(.title2).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Back 10 seconds"))
                Button { player.toggle() } label: {
                    Group { if player.isLoading { ProgressView().tint(Color.onBrand) } else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.title).contentTransition(.symbolEffect(.replace)) } }.foregroundStyle(Color.onBrand).frame(width: 64, height: 64).background(Color.brand, in: .circle)
                }
                .buttonStyle(PressStyle()).accessibilityLabel(player.isPlaying ? Text("Pause") : Text("Play")).accessibilityIdentifier("sound-play")
                Button { player.skip(10) } label: { Image(systemName: "goforward.10").font(.title2).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Forward 10 seconds"))
            }
            .foregroundStyle(Color.ink).environment(\.layoutDirection, .leftToRight)
            HStack {
                Menu { Picker(selection: Binding { player.speed } set: { player.speed = $0 }) { ForEach(Recording.speeds, id: \.self) { s in Text("\(s, format: .number)×").tag(s) } } label: { Text("Speed") } } label: { Label { Text("Speed: \(Text(player.speed, format: .number))×") } icon: { Image(systemName: "speedometer") }.type(.detail, digits: true).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("sound-speed")
                Spacer()
                Button { noteAt = player.time; withAnimation(Motion.quick) { part = .notes } } label: { Label("Note here", systemImage: "square.and.pencil").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("sound-note")
            }
            if let t = player.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
        }
        .card()
    }
    @ToolbarContentBuilder private func menu(_ r: Recording) -> some ToolbarContent {
        ToolbarItem(placement: .topBarTrailing) {
            Menu {
                Button { edits = true } label: { Label("Name and subject", systemImage: "pencil") }
                if !r.lines.isEmpty {
                    Button { drafts = DraftFrom(wish: DraftWish(from: .recording(id, from: player.time), course: r.course), title: r.title) } label: { Label("Draft questions from here", systemImage: "sparkles") }
                    Button { packs = PackFrom(wish: PackWish(from: .recording(id), course: r.course), title: r.title) } label: { Label("Make a study pack", systemImage: "list.bullet.rectangle") }
                    Button { ask(!r.isAsked) } label: { Label(r.isAsked ? "Take it out of the assistant" : "Let the assistant use it", systemImage: r.isAsked ? "minus.circle" : "bubble.left.and.text.bubble.right") }
                }
                Button { save(r) } label: { Label("Get the sound file", systemImage: "square.and.arrow.down") }
                Button { away(r) } label: { if r.isAway { Label("Bring it back to the list", systemImage: "tray.and.arrow.up") } else { Label("Put it away", systemImage: "archivebox") } }
                Button(role: .destructive) { trash(r) } label: { Label("Move to the trash", systemImage: "trash") }
            } label: { if isBusy { ProgressView() } else { Image(systemName: "ellipsis") } }
            .disabled(isBusy).accessibilityLabel(Text("More")).accessibilityIdentifier("recording-more")
        }
    }

    // MARK: The text

    @ViewBuilder private func text(_ r: Recording, _ view: ScrollViewProxy) -> some View {
        if r.lines.isEmpty {
            EmptyCard(symbol: "text.alignleft", words: "No text yet. Make it on this phone or with AI, or add a subtitle file. The sound itself never changes.")
            Button { player.pause(); makes = true } label: { Text(r.job == nil ? "Make the text" : "Go on with the text") }.buttonStyle(MainButton()).accessibilityIdentifier("make-text")
            Button { picks = true } label: { Text("Add a subtitle file (.srt or .vtt)") }.buttonStyle(MainButton(fill: .card, text: .ink))
        } else {
            let now = Recording.line(at: player.time, in: r.lines), found = find.isEmpty ? nil : Recording.find(find, in: r.lines)
            FindField(text: $find, name: "Find in the text")
            if let found { Text("Found: \(found.count)").type(.detail, digits: true).foregroundStyle(Color.muted).accessibilityIdentifier("text-found") }
            HStack {
                source(r).type(.caption).foregroundStyle(Color.muted); Spacer()
                Menu {
                    Toggle(isOn: $follows) { Text("Follow the sound") }
                    Button { UIPasteboard.general.string = Recording.copy(r.lines); say("Copied") } label: { Label("Copy the text with times", systemImage: "doc.on.doc") }
                    Button { subtitles("srt") } label: { Label("Subtitles (.srt)", systemImage: "captions.bubble") }
                    Button { subtitles("vtt") } label: { Label("Subtitles (.vtt)", systemImage: "captions.bubble") }
                    Button { player.pause(); makes = true } label: { Label("Make the text again", systemImage: "arrow.clockwise") }
                    Button { picks = true } label: { Label("Add a subtitle file (.srt or .vtt)", systemImage: "square.and.arrow.down") }
                    Button(role: .destructive) { drops = true } label: { Label("Delete the text", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More for the text")).accessibilityIdentifier("text-more")
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(found?.map { r.lines[$0] } ?? r.lines) { l in line(l, isNow: now.map { r.lines[$0].id } == l.id).id(l.id) }
            }
            .card(Space.s)
            .onChange(of: now) { if follows, player.isPlaying, found == nil, let now { withAnimation(Motion.settle) { view.scrollTo(r.lines[now].id, anchor: .center) } } }
            Text("A machine wrote this. Check names and numbers against the sound. Hold a line to correct it.").type(.caption).foregroundStyle(Color.muted)
        }
    }
    private func source(_ r: Recording) -> Text {
        switch r.textBy { case .company(let c): Text("Written by \(c)"); case .phone: Text("Written on a device"); case .file: Text("From a subtitle file"); case nil: Text(verbatim: "") }
    }
    private func line(_ l: Recording.Line, isNow: Bool) -> some View {
        Button { player.play(from: l.start) } label: {
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Text(sound: l.start).type(.caption, digits: true).foregroundStyle(Color.muted).frame(minWidth: 44, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: l.text).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                    if l.first != nil { Text("Corrected").type(.caption).foregroundStyle(Color.muted) } else if l.isUnsure { Text("Check this line").type(.caption).foregroundStyle(Color.wrong) }
                }
                Spacer(minLength: 0)
            }
            .padding(Space.s).background(isNow ? Color.track : .clear, in: .rect(cornerRadius: Size.inner)).contentShape(.rect)
        }
        .buttonStyle(PressStyle())
        .contextMenu {
            Button { player.pause(); corrects = l } label: { Label("Correct this line", systemImage: "pencil") }
            Button { UIPasteboard.general.string = l.text; say("Copied") } label: { Label("Copy", systemImage: "doc.on.doc") }
        }
        .accessibilityAction(named: Text("Correct this line")) { player.pause(); corrects = l }.accessibilityIdentifier("line-\(l.id)")
    }

    // MARK: The notes

    @ViewBuilder private func notes(_ r: Recording) -> some View {
        let at = noteAt ?? player.time
        VStack(alignment: .leading, spacing: Space.s) {
            PracticeText(title: "Note at \(clock(at))", text: Binding { note } set: { if note.isEmpty, noteAt == nil { noteAt = player.time }; note = String($0.prefix(Recording.mostNote)) }, lines: 2...6).accessibilityIdentifier("note-words")
            Button { add(at) } label: { Text("Save the note") }.buttonStyle(MainButton()).disabled(isBusy || note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty).accessibilityIdentifier("note-save")
        }
        .card(Space.m)
        if r.notes.isEmpty { EmptyCard(symbol: "note.text", words: "No notes yet. Write one at any moment, and jump back to it later.") }
        ForEach(r.notes) { n in
            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                Button { player.play(from: n.at) } label: { Label { Text(sound: n.at) } icon: { Image(systemName: "play.fill") }.type(.detail, digits: true).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Play from \(Text(sound: n.at))"))
                Text(verbatim: n.words).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading)
                Menu { Button { changes = n } label: { Label("Change", systemImage: "pencil") }; Button(role: .destructive) { remove(n) } label: { Label("Delete", systemImage: "trash") } } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("More"))
            }
            .card(Space.m).accessibilityElement(children: .contain).accessibilityIdentifier("sound-note-\(n.id)")
        }
    }

    // MARK: Work

    private func clock(_ s: Double) -> String { Duration.seconds(Int(s)).formatted(.time(pattern: s >= 3600 ? .hourMinuteSecond : .minuteSecond).locale(locale)) }
    private func load() async {
        do {
            let r = try await PracticeModel.shared.ask { try await $0.recording(id, token: $1) }, isFirst = thing.value == nil
            thing.take(r); player.show(r); if isFirst, let from { player.go(to: from) }
        } catch { thing.fail(error) }
    }
    private func work(_ w: @escaping (API, String) async throws -> Recording) { isBusy = true; Task { do { thing.take(try await PracticeModel.shared.ask(w)) } catch { say(error) }; isBusy = false } }
    private func add(_ at: Double) {
        isBusy = true; let w = note.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { do { let n = try await PracticeModel.shared.ask { try await $0.note(on: id, at: at, w, token: $1) }; note = ""; noteAt = nil; if var r = thing.value { r.notes = (r.notes + [n]).sorted { $0.at < $1.at }; withAnimation(Motion.settle) { thing.take(r) } } } catch { say(error) }; isBusy = false }
    }
    private func remove(_ n: Recording.Note) { Task { do { try await PracticeModel.shared.ask { try await $0.delete(soundNote: n.id, token: $1) }; if var r = thing.value { r.notes.removeAll { $0.id == n.id }; withAnimation(Motion.settle) { thing.take(r) } } } catch { say(error) } } }
    private func ask(_ isOn: Bool) { Task { do { try await PracticeModel.shared.ask { try await $0.ask(recording: id, isOn, token: $1) }; await load(); say(isOn ? "The assistant can use it now" : "The assistant no longer uses it") } catch { say(error) } } }
    private func away(_ r: Recording) { Task { do { try await PracticeModel.shared.ask { try await $0.put(id, in: .audio, away: !r.isAway, token: $1) }; dismiss() } catch { say(error) } } }
    private func trash(_ r: Recording) { Task { do { try await PracticeModel.shared.ask { try await $0.delete(id, in: .audio, token: $1) }; player.close(); SoundFiles.forget(id); goneAway?(.init(id: id, name: r.title)); dismiss() } catch { say(error) } } }
    private func named(_ r: Recording, _ ending: String) -> URL { let n = r.title.components(separatedBy: CharacterSet(charactersIn: "/\\:?%*|\"<>\n")).joined(separator: " ").prefix(80); return URL.temporaryDirectory.appending(path: "\(n.isEmpty ? "recording" : String(n)).\(ending)") }
    private func save(_ r: Recording) {
        isBusy = true
        Task { do { let u = try await SoundFiles.bring(r), to = named(r, r.ending); try? FileManager.default.removeItem(at: to); try FileManager.default.copyItem(at: u, to: to); withAnimation(Motion.settle) { file = to } } catch { say(error) }; isBusy = false }
    }
    private func subtitles(_ format: String) {
        guard let r = thing.value else { return }; isBusy = true
        Task { do { let d = try await PracticeModel.shared.ask { try await $0.subtitles(of: id, format, token: $1) }, to = named(r, format); try d.write(to: to, options: .atomic); withAnimation(Motion.settle) { file = to } } catch { say(error) }; isBusy = false }
    }
    private func bring(_ u: URL) {
        let isOpen = u.startAccessingSecurityScopedResource(); defer { if isOpen { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), d.count < 4 << 20 else { say("This file cannot be read."); return }
        let t = String(data: d, encoding: .utf8) ?? String(decoding: d, as: UTF8.self); work { try await $0.give(subtitles: t, to: id, token: $1) }
    }
}

private struct RecordingEdit: View {
    let recording: Recording, done: () async -> Void
    @State private var title: String
    @State private var course: String?
    init(recording r: Recording, done: @escaping () async -> Void) { recording = r; self.done = done; _title = State(initialValue: r.title); _course = State(initialValue: r.course) }
    var body: some View {
        PlanSheet(title: "Name and subject", save: "Save", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, isChanged: title != recording.title || course != recording.course) {
            let t = title, c = course; try await PracticeModel.shared.ask { try await $0.change(recording: recording.id, title: t, course: c, token: $1) }; await done()
        } fields: { PlanField(name: "Title", limit: Recording.mostTitle, text: $title); PracticeCoursePick(course: $course, none: "No subject") }
    }
}
private struct NoteSheet: View {
    let note: Recording.Note, done: () async -> Void
    @State private var words: String
    init(note n: Recording.Note, done: @escaping () async -> Void) { note = n; self.done = done; _words = State(initialValue: n.words) }
    var body: some View {
        PlanSheet(title: "Change the note", save: "Save", canSave: !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isChanged: words != note.words) {
            let w = words.trimmingCharacters(in: .whitespacesAndNewlines); try await PracticeModel.shared.ask { try await $0.change(soundNote: note.id, w, token: $1) }; await done()
        } fields: { PlanField(name: "Note", limit: Recording.mostNote, text: $words, isLong: true) }
    }
}
private struct LineSheet: View {
    let line: Recording.Line, done: (Recording.Line) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var words: String
    init(line l: Recording.Line, done: @escaping (Recording.Line) -> Void) { line = l; self.done = done; _words = State(initialValue: l.text) }
    var body: some View {
        PlanSheet(title: "Correct this line", save: "Save", canSave: !words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, isChanged: words != line.text) {
            let w = words.trimmingCharacters(in: .whitespacesAndNewlines); done(try await PracticeModel.shared.ask { try await $0.correct(line: line.id, w, token: $1) })
        } fields: {
            PlanField(name: "What was said", limit: Recording.mostLine, text: $words, isLong: true).accessibilityIdentifier("line-words")
            if let f = line.first {
                Text("First written: \(f)").type(.detail).foregroundStyle(Color.muted)
                Button { Task { if let l = try? await PracticeModel.shared.ask({ try await $0.correct(line: line.id, nil, token: $1) }) { done(l); dismiss() } } } label: { Text("Bring back what was first written").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
            }
        }
    }
}

/// Text on the phone itself, or by a company of the student's choice after a clear yes.
private struct MakeTextSheet: View {
    let recording: Recording, done: (Recording) -> Void
    private enum Way: Hashable { case phone, company }
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var way = Way.phone
    @State private var language = "en"
    @State private var canHear: Bool?
    @State private var can = Loaded<TextMakers>()
    @State private var company: String?
    @State private var agrees = false
    @State private var step: SoundText.Step?
    @State private var pieces: (done: Int, all: Int)?
    @State private var job: Recording.Job?
    @State private var work: Task<Void, Never>?
    @State private var trouble: SignInTrouble?
    @State private var says: LocalizedStringResource?
    private static let names = ["en": "English", "bn": "বাংলা", "ar": "العربية"]
    var body: some View {
        NavigationStack {
            SmallPage(title: "Make the text", line: Text(verbatim: recording.title)) {
                if work != nil { running } else { choose }
                if let says { Text(says).type(.body).foregroundStyle(Color.wrong) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { work?.cancel(); dismiss() } label: { Text("Close") } } }
        }
        .interactiveDismissDisabled(work != nil)
        .task { language = recording.job?.language ?? recording.language ?? model.language.rawValue; job = recording.job; if job != nil { way = .company }; do { can.take(try await PracticeModel.shared.ask { try await $0.textMakers(token: $1) }) } catch { can.fail(error) }; company = can.value?.companies.first?.id }
        .task(id: language) { canHear = nil; if PracticeModel.shared.isMadeUp { canHear = language != "bn" } else { canHear = await SoundText.canHear(language) } }
        .onDisappear { work?.cancel() }
    }
    @ViewBuilder private var choose: some View {
        Text("Which language is spoken?").type(.headline).foregroundStyle(Color.ink)
        FlowRow(spacing: Space.s) { ForEach(Recording.languages, id: \.self) { l in Choice(text: Text(verbatim: Self.names[l] ?? l), isOn: language == l) { language = l } } }
        Text("How?").type(.headline).foregroundStyle(Color.ink)
        FlowRow(spacing: Space.s) { Choice(text: Text("On this phone"), isOn: way == .phone) { way = .phone }; Choice(text: Text("With AI, over the internet"), isOn: way == .company) { way = .company } }
        if !recording.lines.isEmpty { Text("This replaces the text there is now, with your corrections.").type(.detail).foregroundStyle(Color.wrong) }
        if way == .phone {
            if canHear == false { Text("This phone cannot write this language down. Use AI for it.").type(.body).foregroundStyle(Color.ink) } else {
                Text("The sound stays on this phone. The first time, the phone may fetch a language file from Apple.").type(.detail).foregroundStyle(Color.muted)
                Button { onPhone() } label: { Text("Start") }.buttonStyle(MainButton()).disabled(canHear != true).accessibilityIdentifier("text-start")
            }
        } else if let c = can.value { cloud(c) } else if let t = can.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) } else { ProgressView() }
    }
    @ViewBuilder private func cloud(_ c: TextMakers) -> some View {
        if let one = c.companies.first(where: { $0.id == company }) ?? c.companies.first, c.isReady {
            if c.companies.count > 1 { FlowRow(spacing: Space.s) { ForEach(c.companies) { x in Choice(text: Text(verbatim: x.name), isOn: x.id == one.id) { company = x.id; agrees = false } } } }
            Text(learns(one)).type(.detail).foregroundStyle(Color.muted)
            if let u = one.terms { Link(destination: u) { Text("Terms of \(one.name)").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap) } }
            Text("Used today: \(c.used / 60) of \(c.most / 60) minutes").type(.detail, digits: true).foregroundStyle(Color.muted)
            Toggle(isOn: $agrees) { Text("I agree that this recording is sent to \(one.name) to be written down.").type(.body).foregroundStyle(Color.ink) }.tint(Color.brand).accessibilityIdentifier("text-agree")
            if let job, job.done > 0 { Text("Parts finished: \(job.done) of \(job.all). It goes on from there.").type(.detail, digits: true).foregroundStyle(Color.muted) }
            Button { byCompany(one, afresh: false) } label: { Text(job == nil ? "Start" : "Go on") }.buttonStyle(MainButton()).disabled(!agrees).accessibilityIdentifier("text-send")
            if job != nil { Button { forget() } label: { Text("Forget the finished parts").type(.headline).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) } }
        } else { (c.why.map { Text(verbatim: $0) } ?? Text("AI cannot do this right now. Look at the AI settings, or try later.")).type(.body).foregroundStyle(Color.ink) }
    }
    private func learns(_ c: TextMakers.Company) -> LocalizedStringResource {
        switch c.learns { case .no: "\(c.name) says it does not train on what is sent to it."; case .yes: "\(c.name) may use what is sent to it to improve its products."; case .unlessRefused: "\(c.name) may train on what is sent unless you refuse there."; case .depends: "Whether \(c.name) trains on what is sent depends on the model." }
    }
    private var running: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if let p = pieces { ProgressLine(part: Double(p.done) / Double(max(1, p.all))); Text("Part \(min(p.done + 1, p.all)) of \(p.all)").type(.headline, digits: true).foregroundStyle(Color.ink) } else if case .hearing(let p)? = step { ProgressLine(part: p); Text("Writing it down").type(.headline).foregroundStyle(Color.ink) } else { ProgressView(); Text("Getting ready").type(.headline).foregroundStyle(Color.ink) }
            Text("Keep this page open until it is done.").type(.detail).foregroundStyle(Color.muted)
            Button { work?.cancel() } label: { Text("Stop") }.buttonStyle(MainButton(fill: .track, text: .ink))
        }
        .frame(maxWidth: .infinity, alignment: .leading).card()
    }
    private func begin(_ act: @escaping () async throws -> Void) {
        says = nil; trouble = nil; step = .readying; UIApplication.shared.isIdleTimerDisabled = true
        work = Task {
            do { try await act() } catch SoundText.Fault.language { says = "This phone cannot write this language down. Use AI for it." } catch SoundText.Fault.sound { says = "This phone cannot read this kind of sound file. Use AI for it." } catch { trouble = Task.isCancelled ? nil : SignInTrouble(error, google: false) }
            work = nil; step = nil; pieces = nil; UIApplication.shared.isIdleTimerDisabled = false
        }
    }
    private func onPhone() {
        let l = language, r = recording
        begin {
            let file = try await SoundFiles.bring(r)
            let lines: [HeardLine]
            if PracticeModel.shared.isMadeUp { lines = [HeardLine(start: 1, end: 5, text: "Example text of the phone.", sureness: 0.9)] } else { lines = try await SoundText.lines(in: file, l) { s in Task { @MainActor in if work != nil { step = s } } } }
            guard !lines.isEmpty else { says = "No words were heard in this recording."; return }
            let new = try await PracticeModel.shared.ask { try await $0.keep(lines: lines, of: r.id, language: l, token: $1) }; done(new); dismiss()
        }
    }
    private func byCompany(_ c: TextMakers.Company, afresh: Bool) {
        let l = language, r = recording
        begin {
            var j = try await PracticeModel.shared.ask { try await $0.makeText(of: r.id, by: c.id, language: l, afresh: afresh, token: $1) }
            var file: URL?, whole: Double?
            if j.way == .device { let f = try await SoundFiles.bring(r); file = f; whole = await SoundText.seconds(of: f) }
            while true {
                try Task.checkCancellation(); job = j; pieces = (j.done, j.all)
                var cut: Data?; if let file { cut = try await SoundText.piece(of: file, from: Double(j.done * j.seconds), seconds: Double(j.seconds)) }
                let n = j.done, sound = cut, length = whole, a = try await PracticeModel.shared.ask { try await $0.piece(n, of: r.id, cut: sound, seconds: length, token: $1) }
                if a.isDone { job = nil; if let new = a.item { done(new) }; dismiss(); return }
                guard let next = a.job, next.done > n else { throw APIError.unreadable(status: 200) }
                j = next
            }
        }
    }
    private func forget() { Task { do { try await PracticeModel.shared.ask { try await $0.stopText(of: recording.id, token: $1) }; job = nil } catch { trouble = SignInTrouble(error, google: false) } } }
}
