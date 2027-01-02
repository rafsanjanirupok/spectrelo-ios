import AVFoundation
import SpectreloCore
import SwiftUI

// MARK: Files

struct ClassFilesPage: View {
    let desk: ClassDesk
    /// Only what belongs to one lesson of a course.
    var lesson: ClassFile.LessonName?
    @State private var say = Say()
    @State private var opener = FileOpener()
    @State private var text = ""
    @State private var adds = false
    @State private var links = false
    @State private var edited: ClassFile?
    @Namespace private var space
    var body: some View {
        let isCourse = desk.room.isCourse, isRep = desk.room.isRep
        SmallPage(title: isCourse ? "Resources" : "Files", line: Text(verbatim: lesson?.title ?? desk.room.name)) {
            if isCourse, desk.room.mayPost { AddResource(desk: desk, file: { adds = true }, link: { links = true }) } else if isRep || !isCourse && desk.room.takesFiles { Button { adds = true } label: { Label("Share a file", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("share-file") }
            FetchedPart(part: desk.files, again: desk.loadFiles) { whole in
                let every = lesson == nil ? whole : whole.filter { $0.lesson?.id == lesson?.id }
                let waits = isRep ? every.filter(\.isWaiting) : [], all = isRep ? every.filter { !$0.isWaiting } : every
                if !waits.isEmpty { SectionTitle(title: "Files that wait for you", isFirst: true); rows(waits); SectionTitle(title: "In the class") }
                let shown = text.isEmpty ? all : all.filter { [$0.file.title, $0.file.note, $0.label, $0.lesson?.title].contains { $0?.localizedStandardContains(text) == true } }
                if all.count > 8 { FindField(text: $text, name: "Find a file") }
                if all.isEmpty { EmptyCard(symbol: "folder", words: isCourse ? desk.room.mayPost ? "No resources yet. Add a file or a link for the whole course or for one lesson." : "No files yet. What your tutor adds to the course or to a lesson stands here." : "No files yet. What your class rep shares stands here.") } else if shown.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No files match.") }
                if isCourse {
                    ForEach(ClassFile.byLesson(shown), id: \.lesson) { g in
                        if let l = g.lesson { SectionTitle(title: TypeStyle.own(l.title)) } else { SectionTitle(title: "For the whole course") }
                        rows(g.files)
                    }
                } else {
                    ForEach(ClassFile.byLabel(shown), id: \.label) { g in
                        if let l = g.label { SectionTitle(title: TypeStyle.own(l)) } else if all.contains(where: { $0.label != nil }) { SectionTitle(title: "Other files") }
                        rows(g.files)
                    }
                }
            }
        }
        .sheet(isPresented: $adds) { ShareFileSheet(desk: desk, startsIn: lesson?.id) { say(isCourse ? "Added" : isRep ? "Shared with the class" : "Sent to the class rep") } }
        .sheet(isPresented: $links) { ResourceSheet(desk: desk, lesson: lesson?.id) { say("Added") } }
        .sheet(item: $edited) { ResourceSheet(desk: desk, file: $0) { say("Saved") } }
        .refreshable { await desk.loadFiles() }.task { await desk.loadFiles() }.says(say).opens(opener, in: space).accessibilityIdentifier("files-page")
    }
    private func rows(_ all: [ClassFile]) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { c in
                let f = c.file, door: FileOpener.Door = { try await desk.ask { ($0, $1) } }
                FileRow(file: f, opener: opener, space: space, maySave: desk.room.maySave, by: desk.room.isCourse ? nil : c.by, isWaiting: c.isWaiting && !desk.room.isRep) { opener.open(f, in: desk.room.id, subject: desk.room.colour, door: door) } save: { opener.save(f, in: desk.room.id, door: door) } more: {
                    let mayChange = desk.room.isCourse && (desk.room.isRep || desk.room.helps && c.isMine)
                    if mayChange { Button { edited = c } label: { Image(systemName: "pencil").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Change \(Text(verbatim: f.title.alone))")).accessibilityIdentifier("edit-\(f.id)") }
                    ThingMenu(thing: .file(f.id), name: nil, isMine: c.isMine, desk: desk, say: $say, removal: f.isLink ? "Remove this link?" : "Remove this file?", remove: only(desk.room.isRep || c.isMine && (c.isWaiting || desk.room.helps)) { try await desk.remove(file: f.id) })
                }
                if c.isWaiting, desk.room.isRep { Button { Task { do { try await desk.approve(file: f.id); say("Everyone in the class sees it now") } catch { say(error) } } } label: { Text("Let it through") }.buttonStyle(MainButton(fill: .track, text: .ink)).padding(.horizontal, Space.l).padding(.bottom, Space.m).accessibilityIdentifier("approve-\(f.id)") }
                if f.id != all.last?.id { RowLine(inset: 60) }
            }
        }
        .rows()
    }
}

/// Finds something in a long list on the same page.
struct FindField: View {
    @Binding var text: String
    let name: LocalizedStringResource
    var body: some View {
        HStack(spacing: Space.s) {
            Image(systemName: "magnifyingglass").foregroundStyle(Color.muted).accessibilityHidden(true)
            TextField(text: $text) { Text(name) }.type(.body).autocorrectionDisabled().submitLabel(.done).accessibilityIdentifier("find")
            if !text.isEmpty { Button { text = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Clear")) }
        }
        .padding(.leading, Space.l).padding(.trailing, text.isEmpty ? Space.l : Space.xs).frame(minHeight: Size.button).background(Color.card, in: .capsule).wholeBox()
    }
}

struct ClassPicture: Identifiable { let id: UUID, image: UIImage; init(image: UIImage) { id = UUID(); self.image = image } }
struct ClassPictureView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PageZoom(image: image, shape: image.size.height / max(1, image.size.width), tapped: { _ in }, sharp: { _, _ in nil }).ignoresSafeArea().background(Color.black)
            .overlay(alignment: .topTrailing) { Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle).glassEffect(.regular.interactive(), in: .circle) }.foregroundStyle(.white).padding(Space.l).accessibilityLabel(Text("Close")).accessibilityIdentifier("close-picture") }
    }
}

// MARK: Questions

struct QuestionsPage: View {
    let desk: ClassDesk
    /// Opened from a lesson: its own questions first, and a new one is about it.
    var lesson: ClassFile.LessonName?
    @Environment(AppModel.self) private var model
    @State private var opened: ClassQuestion?
    @State private var asks = false
    @State private var text = ""
    @State private var onlyOpen = false
    @State private var wholeCourse = false
    @State private var say = Say()
    @State private var began = false
    var body: some View {
        let isCourse = desk.room.isCourse
        SmallPage(title: "Questions and answers", line: Text(verbatim: lesson?.title ?? desk.room.name)) {
            if desk.room.asks { Button { asks = true } label: { Label(lesson == nil ? "Ask a question" : "Ask about this lesson", systemImage: "plus.bubble") }.buttonStyle(MainButton()).accessibilityIdentifier("ask") }
            else { EmptyCard(symbol: "bubble.left.and.exclamationmark.bubble.right", words: "New questions are switched off now. What was asked can still be read.") }
            FetchedPart(part: desk.questions, again: desk.loadQuestions) { every in
                let all = lesson == nil || wholeCourse ? every : every.filter { $0.lesson == lesson?.id }
                if lesson != nil, every.count > every.count(where: { $0.lesson == lesson?.id }) { Choice(text: Text("Questions of the whole course"), isOn: wholeCourse) { wholeCourse.toggle() }.accessibilityIdentifier("whole-course") }
                if all.isEmpty { EmptyCard(symbol: "bubble.left.and.bubble.right", words: isCourse ? "No questions yet. Did you not understand something? Ask here, and your tutor or another student answers." : "No questions yet. Stuck on something, or not sure about a date? Ask here, and anyone in your class can answer.") } else {
                    let shown = all.filter { (!onlyOpen || $0.count == 0) && (text.isEmpty || $0.title.localizedStandardContains(text) || $0.body?.localizedStandardContains(text) == true) }
                    if all.count > 6 || onlyOpen || !text.isEmpty { TextField(text: $text) { Text("Search questions") }.type(.body).padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.card, in: .capsule).wholeBox().accessibilityIdentifier("find-question") }
                    Choice(text: Text("Not answered yet"), isOn: onlyOpen) { onlyOpen.toggle() }.accessibilityIdentifier("only-open")
                    if shown.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No questions match.") }
                    ForEach(shown) { row($0) }
                }
            }
        }
        .navigationDestination(item: $opened) { QuestionView(id: $0.id, desk: desk) }
        .sheet(isPresented: $asks) { AskSheet(desk: desk, lesson: lesson) { opened = $0 } }
        .refreshable { await load() }.says(say)
        .task { await load(); if !began { began = true; if model.isDemo, UserDefaults.standard.string(forKey: "screen") == "class-question" { opened = desk.questions.value?.first } } }
    }
    private func load() async { if let lesson { await desk.loadQuestions(of: lesson.id) } else { await desk.loadQuestions() } }
    @ViewBuilder private func row(_ q: ClassQuestion) -> some View {
        if let h = q.hidden { HiddenLine(id: h, name: q.author, desk: desk, say: $say).card(Space.m) } else {
            Button { opened = q } label: {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text(verbatim: q.title).type(.headline).foregroundStyle(Color.ink)
                    if let b = q.body { Text(verbatim: b).type(.body).foregroundStyle(Color.muted).lineLimit(2) }
                    FlowRow(spacing: Space.s) {
                        WriterText(name: q.author)
                        if let at = q.at { Text(at, format: .relative(presentation: .named)) }
                        if q.helped != nil { Label("Answered", systemImage: "checkmark.circle.fill").foregroundStyle(Color.right) } else { (q.count == 0 ? Text("No answers yet") : Text("Answers: \(q.count)")).foregroundStyle(q.count == 0 ? Color.brand : .muted) }
                    }
                    .type(.detail, digits: true).foregroundStyle(Color.muted)
                }
                .multilineTextAlignment(.leading).card().accessibilityElement(children: .combine)
            }
            .buttonStyle(PressStyle()).accessibilityIdentifier("question-\(q.id)")
        }
    }
}

struct WriterText: View { let name: String?; var body: some View { if let name { Text(verbatim: name) } else { Text("Someone who left Spectrelo") } } }

private struct AskSheet: View {
    let desk: ClassDesk, lesson: ClassFile.LessonName?, done: (ClassQuestion) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var note: PostNote?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var writes: Bool
    var body: some View {
        let title = desk.draft("ask"), more = desk.draft("ask-more"), t = title.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        NavigationStack {
            SmallPage(title: "Ask a question", line: Text("Everyone here sees your name on what you write.")) {
                if let lesson { Label { Text("About: \(Text(verbatim: lesson.title.alone))") } icon: { Image(systemName: "play.rectangle") }.type(.detail).foregroundStyle(Color.muted) }
                WriteField(name: "Your question", text: title, limit: 160, lines: 2...4).focused($writes).accessibilityIdentifier("ask-title")
                WriteField(name: "More detail (optional)", text: more, limit: 2000, lines: 3...10).accessibilityIdentifier("ask-more")
                PostNotePicker(note: $note).disabled(isBusy)
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { send(t, more.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Post question") } }.buttonStyle(MainButton()).disabled(isBusy || t.isEmpty).accessibilityIdentifier("post-question")
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy).onAppear { writes = true }
    }
    private func send(_ t: String, _ more: String) {
        isBusy = true; trouble = nil
        Task { do { let q = try await desk.ask(t, more: more, lesson: lesson?.id, note: note); desk.drafts["ask"] = nil; desk.drafts["ask-more"] = nil; dismiss(); done(q) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

extension ClassDesk { func draft(_ k: String) -> Binding<String> { Binding { self.drafts[k] ?? "" } set: { self.drafts[k] = $0 } } }

/// A field that grows with its words and stops at what the server takes.
struct WriteField: View {
    let name: LocalizedStringResource
    @Binding var text: String
    let limit: Int, lines: ClosedRange<Int>
    var body: some View {
        TextField(text: $text, axis: .vertical) { Text(name) }.type(.body).lineLimit(lines).padding(Space.m).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
            .onChange(of: text) { if text.count > limit { text = String(text.prefix(limit)) } }
    }
}

struct QuestionView: View {
    let id: String, desk: ClassDesk
    @Environment(\.dismiss) private var dismiss
    @State private var say = Say()
    @State private var note: PostNote?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var writes: Bool
    var body: some View {
        let q = desk.opened[id]?.value ?? desk.questions.value?.first { $0.id == id }, draft = desk.draft("answer-\(id)"), words = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        SmallPage(title: "Question", line: Text(verbatim: desk.room.name)) {
            if let q {
                if let h = q.hidden { HiddenLine(id: h, name: q.author, desk: desk, say: $say).card(Space.m) } else {
                    VStack(alignment: .leading, spacing: Space.s) {
                        head(q.author, q.at, .question(id), q.isMine, "Remove this question?", only(q.isMine || q.mayManage) { try await desk.remove(question: id); dismiss() })
                        Text(verbatim: q.title).type(.heading).foregroundStyle(Color.ink).textSelection(.enabled)
                        if let b = q.body { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }
                        if let m = q.media { ClassMediaView(media: m, desk: desk) }
                    }
                    .card()
                }
                SectionTitle(title: "Answers", trailing: Text(q.answers?.count ?? q.count, format: .number))
                if let all = q.answers {
                    if all.isEmpty { EmptyCard(symbol: "bubble.left", words: "No answers yet. Do you know it?") }
                    else if q.mayManage, q.helped == nil, all.contains(where: { !$0.isMine }) { Text("Did one of these help? Mark it, so others find it quickly.").type(.detail).foregroundStyle(Color.muted) }
                    ForEach(all) { answer($0, q) }
                }
            }
            if let t = desk.opened[id]?.trouble { TroubleCard(trouble: t) { Task { await desk.open(question: id) } } } else if q?.answers == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            if let q, q.answers != nil, q.isClosed || !desk.room.asks { EmptyCard(symbol: "lock", words: q.isClosed ? "This question is closed. No new answers are taken." : "New answers are switched off now.") }
            else if q?.answers != nil {
                VStack(alignment: .leading, spacing: Space.s) {
                    WriteField(name: "Your answer", text: draft, limit: 2000, lines: 2...8).focused($writes).accessibilityIdentifier("your-answer")
                    PostNotePicker(note: $note).disabled(isBusy)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { send(words) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Post answer") } }.buttonStyle(MainButton()).disabled(isBusy || words.isEmpty && note == nil).accessibilityIdentifier("post-answer")
                }
                .padding(.top, Space.s)
            }
        }
        .scrollDismissesKeyboard(.interactively).refreshable { await desk.open(question: id) }.task { await desk.open(question: id) }.says(say)
    }
    private func head(_ name: String?, _ at: Date?, _ t: ClassThing, _ isMine: Bool, _ removal: LocalizedStringResource, _ remove: (() async throws -> Void)?) -> some View {
        HStack(spacing: Space.xs) {
            WriterText(name: name).type(.detail).foregroundStyle(Color.ink)
            if let at { Text(at, format: .relative(presentation: .named)).type(.detail).foregroundStyle(Color.muted) }
            Spacer(minLength: 0)
            ThingMenu(thing: t, name: name, isMine: isMine, desk: desk, say: $say, removal: removal, remove: remove)
        }
    }
    @ViewBuilder private func answer(_ a: ClassQuestion.Answer, _ q: ClassQuestion) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if let h = a.hidden { HiddenLine(id: h, name: a.author, desk: desk, say: $say) } else {
                head(a.author, a.at, .answer(a.id, in: id), a.isMine, "Remove this answer?", only(a.mayRemove) { try await desk.remove(question: id, answer: a.id) })
                if a.isOfficial { Text("Tutor's answer").type(.caption).foregroundStyle(Color.brand) }
                if !a.body.isEmpty { Text(verbatim: a.body).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }
                if let m = a.media { ClassMediaView(media: m, desk: desk) }
                if q.helped == a.id { Label("This answer helped", systemImage: "checkmark.circle.fill").type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("helped") }
                if q.mayManage, !a.isMine {
                    let on = q.helped == a.id
                    Button { Task { do { try await desk.helped(on ? nil : a.id, in: id) } catch { say(error) } } } label: { Text(on ? "Take the mark off" : "This helped").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.accessibilityIdentifier("mark-\(a.id)")
                }
            }
        }
        .card(Space.m).accessibilityElement(children: .contain).accessibilityIdentifier("answer-\(a.id)")
    }
    private func send(_ words: String) {
        isBusy = true; trouble = nil
        Task { do { try await desk.answer(words, note: note, to: id); note = nil; desk.drafts["answer-\(id)"] = nil; writes = false; say("Your answer is posted") } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The picture or the recording under a question. It is fetched only when the student sees or asks for it.
struct ClassMediaView: View {
    let media: ClassMedia, desk: ClassDesk
    @State private var image: UIImage?
    @State private var shown: ClassPicture?
    @State private var player: AVAudioPlayer?
    @State private var isBusy = false
    @State private var note: LocalizedStringResource?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            if media.isVoice {
                Button { play() } label: {
                    HStack(spacing: Space.s) {
                        if isBusy { ProgressView() } else { Image(systemName: player?.isPlaying == true ? "stop.fill" : "play.fill") }
                        if let s = media.seconds { Text("Voice note, \(Text(clock: s))") } else { Text("Voice note") }
                    }
                    .type(.headline, digits: true).foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.track, in: .capsule)
                }
                .buttonStyle(PressStyle()).disabled(isBusy)
            } else if let image {
                Button { shown = .init(image: image) } label: { Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 260).clipShape(.rect(cornerRadius: Size.inner)) }.buttonStyle(PressStyle()).accessibilityLabel(Text("Photo"))
            } else if note == nil { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            if let note { Text(note).type(.detail).foregroundStyle(Color.muted) }
        }
        .task(id: media) {
            guard !media.isVoice else { return }
            do { image = try await UIImage(data: desk.ask { try await $0.bytes(of: media, token: $1) })?.byPreparingForDisplay(); note = image == nil ? "This file cannot be shown in the app yet." : nil } catch { note = SignInTrouble(error, google: false)?.words }
        }
        .onDisappear { player?.stop(); player = nil }
        .fullScreenCover(item: $shown) { ClassPictureView(image: $0.image) }
    }
    private func play() {
        if let p = player, p.isPlaying { p.stop(); player = nil; return }
        isBusy = true; note = nil
        Task {
            do {
                let d = try await desk.ask { try await $0.bytes(of: media, token: $1) }
                // Recordings from some browsers are in a form an iPhone does not know.
                if let p = try? AVAudioPlayer(data: d), p.prepareToPlay() { try? AVAudioSession.sharedInstance().setCategory(.playback); player = p; p.play() } else { note = "This recording cannot be played on an iPhone." }
            } catch { note = SignInTrouble(error, google: false)?.words }
            isBusy = false
            if let p = player { try? await Task.sleep(for: .seconds(p.duration)); if player === p { player = nil } }
        }
    }
}

// MARK: Chapters and attendance

struct ChapterListsPage: View {
    let desk: ClassDesk
    @Environment(AppModel.self) private var model
    @State private var say = Say()
    @State private var busy: String?
    @State private var shares = false
    var body: some View {
        SmallPage(title: "Chapter lists", line: Text("Add a shared list and its chapters become yours, ready for your study plan.")) {
            FetchedPart(part: desk.chapters, again: desk.loadChapters) { all in
                if all.isEmpty { EmptyCard(symbol: "list.number", words: "No lists yet. When someone shares the chapters of a subject, you add them here in one tap.") }
                ForEach(all) { card($0) }
                if !desk.room.isCourse { Button { shares = true } label: { Label("Share a chapter list", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("share-chapters") }
            }
        }
        .sheet(isPresented: $shares) { ShareChaptersSheet(desk: desk) { say("Shared with the class") } }
        .refreshable { await desk.loadChapters() }.task { await desk.loadChapters() }.says(say)
    }
    private func card(_ l: ChapterList) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: l.course).type(.heading).foregroundStyle(Color.ink)
                Text("Chapters: \(l.chapters.count)").type(.detail, digits: true).foregroundStyle(Color.muted)
                if l.isMine { Text("Shared by you").type(.detail).foregroundStyle(Color.muted) } else if let b = l.by { Text("Shared by \(Text(verbatim: b.alone))").type(.detail).foregroundStyle(Color.muted) }
                if let n = l.note { Text(verbatim: n).type(.caption).foregroundStyle(Color.muted) }
                if let c = l.check { Label { if let at = c.at { Text("Checked by \(Text(verbatim: c.name.alone)), \(Text(at, format: .dateTime.day().month(.wide).year().in(model.zone)))") } else { Text("Checked by \(Text(verbatim: c.name.alone))") } } icon: { Image(systemName: "checkmark.seal.fill") }.type(.detail, digits: true).foregroundStyle(Color.right) } else { Text("Not checked yet").type(.detail).foregroundStyle(Color.muted) }
            }
            DisclosureGroup {
                VStack(alignment: .leading, spacing: Space.xs) { ForEach(Array(l.chapters.enumerated()), id: \.offset) { i, c in Text("\(i + 1). \(Text(verbatim: c.alone))").type(.body, digits: true).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) } }
            } label: { Text("Show chapters").type(.headline).foregroundStyle(Color.ink).frame(minHeight: Size.tap) }.accessibilityIdentifier("chapters-\(l.id)")
            if l.toAdd > 0 {
                Text(l.isInMyCourses ? "Goes into your course of the same name." : "Makes a new course with these chapters.").type(.detail).foregroundStyle(Color.muted)
                Button { add(l) } label: { if busy == l.id { ProgressView().tint(Color.onBrand) } else { Text("Add to my courses") } }.buttonStyle(MainButton()).disabled(busy != nil).accessibilityLabel(Text("Add to my courses: \(Text(verbatim: l.course.alone))")).accessibilityIdentifier("add-\(l.id)")
            } else if l.isInMyCourses { Label("Already in your courses", systemImage: "checkmark").type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("added-\(l.id)") }
            ChapterListWork(list: l, desk: desk, say: $say)
        }
        .card()
    }
    private func add(_ l: ChapterList) { busy = l.id; Task { do { let a = try await desk.add(chapters: l.id); say(a.added > 0 ? "Added to your courses" : "You already have all of these chapters.") } catch { say(error) }; busy = nil } }
}

extension OwnAttendance.Mark {
    var words: LocalizedStringResource { switch self { case .present: "Present"; case .late: "Late"; case .absent: "Absent"; case .excused: "Excused" } }
    var symbol: String { switch self { case .present: "checkmark.circle.fill"; case .late: "clock.fill"; case .absent: "xmark.circle.fill"; case .excused: "minus.circle.fill" } }
    var colour: Color { switch self { case .present: .right; case .late: .brand; case .absent: .wrong; case .excused: .muted } }
}

struct AttendancePage: View {
    let desk: ClassDesk
    @Environment(AppModel.self) private var model
    @State private var showsAll = false
    @State private var say = Say()
    var body: some View {
        let clock = DayClock(model.zone)
        SmallPage(title: desk.room.isRep ? "Attendance" : "Your attendance", line: Text("Late counts as attended. Excused classes are not counted.")) {
            if desk.room.isRep { RollsPart(desk: desk, say: $say) }
            FetchedPart(part: desk.attendance, again: desk.loadAttendance) { a in
                VStack(alignment: .leading, spacing: Space.m) {
                    if let p = a.percent, a.counted > 0 {
                        Text(p / 100, format: .percent.precision(.fractionLength(0...1))).type(.title, digits: true).foregroundStyle(Color.ink)
                        ProgressLine(part: p / 100).accessibilityHidden(true)
                        Text("You attended \(a.attended) of \(a.counted) classes.").type(.body, digits: true).foregroundStyle(Color.muted)
                    } else { Text("No classes counted yet.").type(.body).foregroundStyle(Color.muted) }
                    FlowRow(spacing: Space.m) { ForEach(OwnAttendance.Mark.allCases, id: \.self) { m in Label { Text("\(Text(m.words)): \(a.counts[m] ?? 0)").foregroundStyle(Color.ink) } icon: { Image(systemName: m.symbol).foregroundStyle(m.colour) }.type(.detail, digits: true) } }
                }
                .card()
                if !a.rows.isEmpty {
                    let shown = showsAll ? a.rows : Array(a.rows.prefix(12))
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { r in
                            HStack(spacing: Space.m) {
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink)
                                    if let d = clock.moment(r.starts ?? "12:00", on: r.day) { let f = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).in(model.zone); Text(d, format: r.starts == nil ? f : f.hour().minute()).type(.detail, digits: true).foregroundStyle(Color.muted) }
                                }
                                Spacer(minLength: 0)
                                if let m = r.mark { Label { Text(m.words).foregroundStyle(Color.ink) } icon: { Image(systemName: m.symbol).foregroundStyle(m.colour) }.type(.detail) } else { Text("No mark").type(.detail).foregroundStyle(Color.muted) }
                            }
                            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
                            if r.id != shown.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                    if a.rows.count > shown.count { Button { showsAll = true } label: { Text("Show older classes") }.buttonStyle(MainButton(fill: .card, text: .ink)) }
                }
                if !desk.room.isRep { Text("Is a mark wrong? Tell your class rep.").type(.detail).foregroundStyle(Color.muted) }
            }
        }
        .refreshable { await desk.loadAttendance() }.task { await desk.loadAttendance() }.says(say)
    }
}
