import AVFoundation
import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

extension Text { init(sound seconds: Double) { self.init(clock: Int(max(0, seconds))) } }

/// Lectures as sound: recorded here or brought in, heard again, with their text and notes.
struct RecordingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var all = Loaded<[Recording]>()
    @State private var find = ""
    @State private var records = false
    @State private var picks = false
    @State private var brings: Brought?
    @State private var place: String?
    @State private var gone: TakenOut?
    @State private var say = Say()
    private var recorder: LectureRecorder { .shared }
    var body: some View {
        let list = (all.value ?? []).filter { !$0.isAway }, shown = list.filter { find.isEmpty || $0.title.localizedStandardContains(find) || ($0.courseName ?? "").localizedStandardContains(find) }, away = (all.value ?? []).filter(\.isAway)
        SmallPage(title: "Audio", line: Text("Record a lecture, hear it again, and turn it into text you can search.")) {
            if let gone { TakenOutRow(thing: gone) { back(gone) } }
            if recorder.state == .idle {
                Button { records = true } label: { Label("Record a lecture", systemImage: "mic.fill") }.buttonStyle(MainButton()).accessibilityIdentifier("record")
            } else {
                Button { records = true } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: recorder.state == .done ? "waveform" : "record.circle").font(.title3).foregroundStyle(recorder.state == .done ? Color.brand : .wrong).symbolEffect(.pulse, isActive: recorder.state == .on)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(recorder.state == .done ? "A recording is not saved yet" : recorder.state == .on ? "Recording now" : "Recording paused").type(.headline).foregroundStyle(Color.ink)
                            Text("Tap to go on").type(.detail).foregroundStyle(Color.muted)
                        }
                        Spacer(minLength: 0); Image(systemName: "chevron.forward").foregroundStyle(Color.muted)
                    }
                    .card(Space.m).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("record")
            }
            Button { picks = true } label: { Label("Bring in a sound file", systemImage: "square.and.arrow.down") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("record-file")
            if list.count > 5 { FindField(text: $find, name: "Find a recording") }
            if all.value != nil {
                if list.isEmpty { EmptyCard(symbol: "waveform", words: "No recordings yet. Record your next lecture, or bring in one you already have.") } else if shown.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "Nothing found") }
                LazyVStack(spacing: Space.s) { ForEach(shown) { row($0) } }
                AwayList(turn: "\(away.map(\.id)) \(LearningModel.key(model))") { away.map(AwayThing.init) } bring: { id in try await PracticeModel.shared.ask { try await $0.put(id, in: .audio, away: false, token: $1) } } changed: { await load() }
            } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
            Text("Only you can hear these. Record only where you may.").type(.caption).foregroundStyle(Color.muted)
        }
        .task(id: LearningModel.key(model)) { PracticeModel.shared.follow(model); recorder.look(for: model.saved?.user.id ?? "made-up"); await load() }.refreshable { await load() }.says(say)
        .onChange(of: place) { if place == nil { Task { await load() } } }
        .navigationDestination(item: $place) { RecordingPage(id: $0) { t in withAnimation(Motion.settle) { gone = t } } }
        .sheet(isPresented: $records) { RecordSheet { r in Task { await load() }; place = r.id } }
        .sheet(item: $brings) { BringSound(from: $0) { r in Task { await load() }; place = r.id } }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.audio, .mpeg4Audio, .mp3, .wav] + ["ogg", "opus", "webm", "flac", "aac"].compactMap { UTType(filenameExtension: $0) }) { r in if case .success(let u) = r { take(u) } }
    }
    private func row(_ r: Recording) -> some View {
        Button { place = r.id } label: {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink).lineLimit(2).multilineTextAlignment(.leading)
                HStack(spacing: Space.s) {
                    if let s = r.seconds { Text(sound: s) }
                    if let d = r.made { Text(d, format: .dateTime.day().month(.abbreviated)) }
                    if let c = r.courseName { Text(verbatim: c).lineLimit(1) }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
                HStack(spacing: Space.m) {
                    if r.job != nil { Label("Text is not finished", systemImage: "ellipsis") } else if r.lineCount > 0 { Label("With text", systemImage: "text.alignleft") }
                    if r.noteCount > 0 { Label("Notes: \(r.noteCount)", systemImage: "note.text") }
                }
                .type(.caption, digits: true).foregroundStyle(Color.muted)
                if r.heard > 0.01 { ProgressLine(part: r.heard).accessibilityLabel(Text("Heard: \(r.heard.formatted(.percent.precision(.fractionLength(0)).locale(locale)))")) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).card(Space.m).contentShape(.rect)
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("recording-\(r.id)")
    }
    private func load() async { do { all.take(try await PracticeModel.shared.ask { try await $0.recordings(token: $1) }) } catch { all.fail(error) } }
    private func back(_ t: TakenOut) { Task { do { try await PracticeModel.shared.ask { try await $0.restore(t.id, in: .audio, token: $1) }; withAnimation(Motion.settle) { gone = nil }; await load() } catch { say(error) } } }
    private func take(_ u: URL) {
        let isOpen = u.startAccessingSecurityScopedResource(); defer { if isOpen { u.stopAccessingSecurityScopedResource() } }
        guard (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0 <= Recording.mostBytes else { say("This file is too large. A recording can be 200 MB at most."); return }
        let own = URL.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(u.lastPathComponent)")
        do { try FileManager.default.copyItem(at: u, to: own); brings = Brought(file: own, name: u.lastPathComponent) } catch { say(error) }
    }
}

struct Brought: Identifiable { let file: URL, name: String; var id: URL { file } }

/// What a recording is called and where it belongs, and how much of it has gone.
private struct SoundFields: View {
    @Binding var title: String
    @Binding var course: String?
    let part: Double?
    var body: some View {
        PlanField(name: "Title", limit: Recording.mostTitle, text: $title).accessibilityIdentifier("recording-title")
        PracticeCoursePick(course: $course, none: "No subject")
        if let part { VStack(alignment: .leading, spacing: Space.xs) { ProgressLine(part: part); Text(part < 1 ? "Sending the recording" : "Almost done").type(.detail).foregroundStyle(Color.muted) } }
    }
}

private struct BringSound: View {
    let from: Brought, done: (Recording) -> Void
    @State private var title: String
    @State private var course: String?
    @State private var part: Double?
    init(from: Brought, done: @escaping (Recording) -> Void) { self.from = from; self.done = done; _title = State(initialValue: String((from.name as NSString).deletingPathExtension.prefix(Recording.mostTitle))) }
    var body: some View {
        PlanSheet(title: "Bring in a sound file", save: "Add the recording", canSave: !title.trimmingCharacters(in: .whitespaces).isEmpty, isChanged: part != nil) {
            part = 0; let t = title, c = course, s = await SoundText.seconds(of: from.file)
            do {
                let f = UploadForm.File(field: "file", name: from.name, type: UTType(filenameExtension: from.file.pathExtension)?.preferredMIMEType ?? "audio/mpeg", source: .file(from.file))
                let r = try await PracticeModel.shared.ask { try await $0.add(recording: f, title: t, course: c, seconds: s, isOwn: false, token: $1) { p in Task { @MainActor in part = p } } }
                _ = try? SoundFiles.keep(from.file, as: r); done(r)
            } catch { part = nil; throw error }
        } fields: { SoundFields(title: $title, course: $course, part: part) }
        .onDisappear { try? FileManager.default.removeItem(at: from.file) }
    }
}

/// Records, then asks for a name. Closing it does not stop the recording.
private struct RecordSheet: View {
    let done: (Recording) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var title = ""
    @State private var course: String?
    @State private var part: Double?
    @State private var player: AVAudioPlayer?
    @State private var drops = false
    @State private var says: LocalizedStringResource?
    @State private var trouble: SignInTrouble?
    private var recorder: LectureRecorder { .shared }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Record a lecture", line: Text("The recording stays on this phone until you save it. Then it is kept in your account, only for you.")) {
                VStack(spacing: Space.l) {
                    TimelineView(.periodic(from: .now, by: recorder.state == .on ? 0.1 : 3600)) { _ in
                        VStack(spacing: Space.m) {
                            Text(sound: recorder.elapsed).type(.display, digits: true).foregroundStyle(recorder.state == .on ? Color.wrong : .ink).contentTransition(.identity).accessibilityIdentifier("record-time")
                            ProgressLine(part: recorder.level).accessibilityHidden(true)
                        }
                    }
                    switch recorder.state {
                    case .idle:
                        Button { begin() } label: { Label("Start", systemImage: "mic.fill") }.buttonStyle(MainButton()).accessibilityIdentifier("record-start")
                        Text("It goes on while the screen is locked and while you use other pages. A call pauses it.").type(.detail).foregroundStyle(Color.muted).multilineTextAlignment(.center)
                    case .on, .paused:
                        HStack(spacing: Space.m) {
                            Button { withAnimation(Motion.quick) { recorder.state == .on ? recorder.pause() : recorder.goOn() } } label: { Label(recorder.state == .on ? "Pause" : "Go on", systemImage: recorder.state == .on ? "pause.fill" : "mic.fill") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("record-pause")
                            Button { recorder.stop() } label: { Label("Finish", systemImage: "stop.fill") }.buttonStyle(MainButton()).accessibilityIdentifier("record-stop")
                        }
                        Text(recorder.state == .on ? "Recording now" : "Recording paused").type(.detail).foregroundStyle(Color.muted)
                    case .done:
                        if recorder.stopped { Text("The recording stopped by itself. What was recorded is here.").type(.detail).foregroundStyle(Color.wrong) }
                        Button { hear() } label: { Label(player == nil ? "Listen to it" : "Stop listening", systemImage: player == nil ? "play.fill" : "stop.fill") }.buttonStyle(MainButton(fill: .card, text: .ink))
                    }
                }
                .frame(maxWidth: .infinity).card()
                if recorder.state == .done {
                    SoundFields(title: $title, course: $course, part: part)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { save() } label: { if part != nil { ProgressView().tint(Color.onBrand) } else { Text("Save the recording") } }.buttonStyle(MainButton()).disabled(part != nil || title.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("record-save")
                    Button { drops = true } label: { Text("Throw it away").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.disabled(part != nil)
                        .confirmationDialog(Text("Throw this recording away? It was not saved."), isPresented: $drops, titleVisibility: .visible) { Button("Throw it away", role: .destructive) { player?.stop(); player = nil; recorder.drop(); title = "" } }
                }
                if let says { Text(says).type(.body).foregroundStyle(Color.wrong) }
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Text("Close") } } }
        }
        .interactiveDismissDisabled(part != nil)
        .onChange(of: recorder.state, initial: true) { if recorder.state == .done, title.isEmpty { name() } }
        .onDisappear { player?.stop() }
    }
    private func name() { let d = recorder.began.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: model.language.locale)); var r: LocalizedStringResource = "Recording of \(d)"; r.locale = model.language.locale; title = String(localized: r) }
    private func begin() { says = nil; Task { if await !recorder.start() { says = "The microphone cannot be used. You can allow it in the phone's Settings." } } }
    private func hear() {
        if let player { player.stop(); self.player = nil; return }
        guard let p = try? AVAudioPlayer(contentsOf: recorder.file) else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback); player = p; p.play()
        Task { try? await Task.sleep(for: .seconds(p.duration)); if player === p { player = nil } }
    }
    private func save() {
        player?.stop(); player = nil; part = 0; trouble = nil; let t = title.trimmingCharacters(in: .whitespaces), c = course, s = recorder.seconds
        Task {
            let f = await recorder.ready()
            do {
                let r = try await PracticeModel.shared.ask { try await $0.add(recording: .init(field: "file", name: "recording.\(f.ending)", type: f.type, source: .file(f.file)), title: t, course: c, seconds: s, isOwn: true, token: $1) { p in Task { @MainActor in part = p } } }
                if f.file != recorder.file { _ = try? SoundFiles.keep(f.file, as: r) }
                recorder.drop(); dismiss(); done(r)
            } catch { if f.file != recorder.file { try? FileManager.default.removeItem(at: f.file) }; trouble = SignInTrouble(error, google: false) }
            part = nil
        }
    }
}
