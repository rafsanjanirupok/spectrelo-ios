import PhotosUI
import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

// A tutor's lessons: the list with its headings, one lesson with its resources and who has finished it, and the forms.

struct TaughtLessonsPage: View {
    let desk: ClassDesk
    private enum Sheet: String, Identifiable { case new, order, sections; var id: String { rawValue } }
    @State private var sheet: Sheet?
    @State private var opened: Opened?
    @State private var students = false
    @State private var say = Say()
    struct Opened: Hashable, Identifiable { let id: String }
    var body: some View {
        SmallPage(title: "Lessons", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: desk.lessons, again: desk.loadLessons) { all in
                Button { sheet = .new } label: { Label("Add a lesson", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-lesson")
                HStack(spacing: Space.s) {
                    if all.rows.count > 1 { small("Order", "arrow.up.arrow.down", "lesson-order") { sheet = .order } }
                    small("Sections", "text.line.first.and.arrowtriangle.forward", "lesson-sections") { sheet = .sections }
                }
                if all.rows.isEmpty { EmptyCard(symbol: "play.rectangle", words: "No lessons yet. Add the first one; your students are told when it is published.") }
                ForEach(all.groups, id: \.section) { g in
                    if let s = g.section { SectionTitle(title: TypeStyle.own(s.title), trailing: Text(g.lessons.count, format: .number)) }
                    if g.lessons.isEmpty { Text("No lessons here yet: choose this section in a lesson's form.").type(.detail).foregroundStyle(Color.muted) } else { rows(g.lessons, all) }
                }
                Button { students = true } label: { LinkRow(symbol: "chart.line.uptrend.xyaxis", subject: .maths, title: "Students' progress") { Text("Lessons and exams each student has finished") }.rows() }.buttonStyle(PressStyle()).accessibilityIdentifier("students-progress")
            }
        }
        .navigationDestination(item: $opened) { TaughtLessonPage(desk: desk, id: $0.id) }
        .navigationDestination(isPresented: $students) { StudentsProgressPage(desk: desk) }
        .sheet(item: $sheet) { s in
            switch s {
            case .new: LessonSheet(desk: desk, lesson: nil) { l in say(l.lesson.isDraft ? "Saved as a draft" : "Published. The course was told."); opened = Opened(id: l.id) }
            case .order: LessonOrderSheet(desk: desk) { say("Order saved") }
            case .sections: SectionsSheet(desk: desk) { say("Sections saved") }
            }
        }
        .refreshable { await desk.loadLessons() }.task { await desk.loadLessons() }.says(say).accessibilityIdentifier("taught-lessons")
    }
    private func small(_ name: LocalizedStringResource, _ symbol: String, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label { Text(name) } icon: { Image(systemName: symbol) } }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier(id)
    }
    private func rows(_ part: [TaughtLesson], _ all: CourseLessons) -> some View {
        VStack(spacing: 0) {
            ForEach(part) { l in
                Button { opened = Opened(id: l.id) } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        LessonRow(lesson: l.lesson, subject: desk.room.colour, number: (all.rows.firstIndex { $0.id == l.id } ?? 0) + 1).padding(.trailing, Space.l)
                        LessonMarks(lesson: l).padding(.horizontal, Space.l).padding(.bottom, l.lesson.isDraft || l.isPreview ? Space.m : 0)
                    }
                }
                .buttonStyle(.plain).accessibilityIdentifier("taught-lesson-\(l.id)")
                if l.id != part.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}
/// "Draft", "Free preview".
private struct LessonMarks: View {
    let lesson: TaughtLesson
    var body: some View {
        HStack(spacing: Space.s) {
            if lesson.lesson.isDraft { mark("Draft", .muted) }
            if lesson.isPreview { mark("Free preview", .brand) }
        }
    }
    private func mark(_ words: LocalizedStringResource, _ colour: Color) -> some View { Text(words).type(.caption).foregroundStyle(colour).padding(.horizontal, Space.m).padding(.vertical, Space.xs).background(Color.track, in: .capsule) }
}

struct TaughtLessonPage: View {
    let desk: ClassDesk, id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var part = Fetched<TaughtLesson>()
    @State private var watchers = Fetched<[LessonWatcher]>()
    @State private var edits: TaughtLesson?
    @State private var files = false
    @State private var watches: LessonPlace?
    @State private var archives = false
    @State private var isBusy = false
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Lesson", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: part, again: load) { l in
                if l.kind != .nothing { LessonPicture(lesson: l.lesson, subject: desk.room.colour, width: nil) }
                VStack(alignment: .leading, spacing: Space.s) { Text(verbatim: l.lesson.title).type(.heading).foregroundStyle(Color.ink).accessibilityIdentifier("lesson-title"); LessonMarks(lesson: l) }
                if let u = l.upload, u.size > 0 { Text("An earlier upload stopped at \(Text(Double(u.received) / Double(u.size), format: .percent.precision(.fractionLength(0)))). Choose the same file to carry on from there.").type(.detail).foregroundStyle(Color.muted) }
                if l.lesson.isDraft { Button { publish() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Publish now and tell the course") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("publish-lesson") }
                Button { edits = l } label: { Label("Edit lesson", systemImage: "pencil") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("edit-lesson")
                if let b = l.lesson.body { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }
                VStack(spacing: 0) {
                    Button { files = true } label: { LinkRow(symbol: "folder.fill", subject: .ict, title: "Resources") { l.lesson.files == 0 ? Text("Add files and links for this lesson") : Text("\(l.lesson.files) resources") } }.accessibilityIdentifier("lesson-resources")
                    RowLine(inset: 72)
                    Button { watch() } label: { LinkRow(symbol: "eye.fill", subject: .english, title: "See it as your students do") { Text("The video, the text and the comments") } }.accessibilityIdentifier("lesson-watch")
                }
                .buttonStyle(.plain).rows()
                finished
            }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { Button("Archive", systemImage: "archivebox", role: .destructive) { archives = true }.accessibilityIdentifier("archive-lesson") } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("lesson-more") } }
        .confirmationDialog(Text("Archive this lesson?"), isPresented: $archives, titleVisibility: .visible) {
            Button("Archive", role: .destructive) { Task { do { try await desk.archive(lesson: id); dismiss() } catch { say(error) } } }
        } message: { Text("Students will no longer see it, and it cannot be brought back. A video uploaded to it is deleted, which frees its video space. Its files and links are deleted too.") }
        .sheet(item: $edits) { LessonSheet(desk: desk, lesson: $0) { l in part = .init(value: l); say("Saved") } }
        .navigationDestination(isPresented: $files) { ClassFilesPage(desk: desk, lesson: part.value.map { .init(id: $0.id, title: $0.lesson.title) }) }
        .navigationDestination(item: $watches) { LessonView(place: $0) { watches = $0 } }
        .refreshable { await load() }.task { await load() }.says(say).accessibilityIdentifier("taught-lesson")
    }
    @ViewBuilder private var finished: some View {
        SectionTitle(title: "Who has finished")
        FetchedPart(part: watchers, again: loadWatchers) { all in
            if all.isEmpty { EmptyCard(symbol: "person.2", words: "No students have joined yet.") } else {
                LazyVStack(spacing: 0) {
                    ForEach(all.indices, id: \.self) { i in
                        HStack(spacing: Space.m) {
                            NameMark(name: all[i].name ?? "")
                            Group { if let n = all[i].name { Text(verbatim: n) } else { Text("Former member") } }.type(.body).foregroundStyle(Color.ink)
                            Spacer(minLength: Space.s)
                            Group { if all[i].isDone { Label("Done", systemImage: "checkmark.circle.fill").foregroundStyle(Color.right) } else if let p = all[i].percent, p > 0 { Text("\(Text(Double(p) / 100, format: .percent.precision(.fractionLength(0)))) watched") } else { Text("Not started") } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                        }
                        .padding(.horizontal, Space.l).frame(minHeight: Size.row).accessibilityElement(children: .combine)
                        if i < all.count - 1 { RowLine(inset: 72) }
                    }
                }
                .rows()
            }
        }
    }
    private func load() async {
        do { let l = try await desk.lesson(id); withAnimation(Motion.settle) { part = .init(value: l) } } catch { if let t = SignInTrouble(error, google: false) { part = .init(value: part.value, trouble: t) } }
        await loadWatchers()
    }
    private func loadWatchers() async {
        do { watchers = .init(value: try await desk.ask { try await $0.watchers(ofLesson: id, of: desk.room.id, token: $1) }) } catch { if let t = SignInTrouble(error, google: false) { watchers = .init(value: watchers.value, trouble: t) } }
    }
    private func publish() { isBusy = true; Task { do { let l = try await desk.publish(lesson: id); withAnimation(Motion.settle) { part = .init(value: l) }; say("Published. The course was told.") } catch { say(error) }; isBusy = false } }
    /// The student's page needs the course in the list of courses; one that was just started is not there yet.
    private func watch() { Task { if model.courses.course(desk.room.id) == nil { await model.courses.load() }; watches = LessonPlace(course: desk.room.id, lesson: id) } }
}

private struct StudentsProgressPage: View {
    let desk: ClassDesk
    @State private var part = Fetched<CourseProgress>()
    var body: some View {
        SmallPage(title: "Students' progress", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: part, again: load) { p in
                if p.students.isEmpty { EmptyCard(symbol: "person.2", words: "No students with access yet.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(p.students.indices, id: \.self) { i in
                            row(p.students[i], of: p.lessons); if i < p.students.count - 1 { RowLine(inset: 72) }
                        }
                    }
                    .rows()
                }
            }
        }
        .refreshable { await load() }.task { await load() }.accessibilityIdentifier("students-page")
    }
    private func row(_ s: StudentProgress, of lessons: Int) -> some View {
        HStack(alignment: .top, spacing: Space.m) {
            NameMark(name: s.name ?? "")
            VStack(alignment: .leading, spacing: Space.xs) {
                Group { if let n = s.name { Text(verbatim: n) } else { Text("Former member") } }.type(.headline).foregroundStyle(Color.ink)
                ProgressLine(part: lessons == 0 ? 0 : min(1, Double(s.lessons) / Double(lessons))).accessibilityHidden(true)
                Text("Lessons: \(s.lessons) of \(lessons)").type(.detail, digits: true).foregroundStyle(Color.muted)
                HStack(spacing: Space.m) {
                    Text("Exams finished: \(s.exams)")
                    if let d = s.last { Text("Last here \(Text(d, format: .dateTime.day().month()))") }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    private func load() async {
        do { let p = try await desk.ask { try await $0.progress(in: desk.room.id, token: $1) }; withAnimation(Motion.settle) { part = .init(value: p) } } catch { if let t = SignInTrouble(error, google: false) { part = .init(value: part.value, trouble: t) } }
    }
}

// MARK: Forms

struct LessonSheet: View {
    let desk: ClassDesk, lesson: TaughtLesson?, created: ((TaughtLesson) async throws -> Void)?, saved: (TaughtLesson) -> Void
    @Environment(AppModel.self) private var model
    @State private var d: LessonDraft
    @State private var chooses = false
    @State private var chosen: PhotosPickerItem?
    @State private var picture: Data?
    @State private var pictureFailed = false
    @State private var film = VideoToSend()
    @State private var filmsOpen = false
    @State private var filmChosen: PhotosPickerItem?
    @State private var files = false
    /// What the server has by now. When a later step fails, trying again goes on with this lesson and makes no second one.
    @State private var made: TaughtLesson?
    @State private var base: LessonDraft?
    @State private var isJoined = false
    @State private var sentPicture: Data?
    private let first: LessonDraft?, start: LessonDraft
    /// `created` runs once for a new lesson, before its video goes up.
    init(desk: ClassDesk, lesson: TaughtLesson?, begins: LessonDraft = LessonDraft(), created: ((TaughtLesson) async throws -> Void)? = nil, saved: @escaping (TaughtLesson) -> Void) {
        self.desk = desk; self.lesson = lesson; self.created = created; self.saved = saved
        let old = lesson.map { LessonDraft($0, sections: desk.lessons.value?.sections ?? []) }; first = old
        var s = old ?? begins; if s.kind == .nothing, lesson?.upload != nil { s.kind = .upload } // its upload never finished: the form opens on it again
        start = s; _d = State(initialValue: s); _base = State(initialValue: old)
    }
    private var isChanged: Bool { d != start || picture != nil || film.file != nil || made != nil }
    private var isReady: Bool { d.isReady(from: first, hasVideo: film.file != nil || film.isSent) && !(d.kind == .upload && film.isBusy) }
    var body: some View {
        PlanSheet(title: lesson == nil ? "Add a lesson" : "Edit lesson", save: lesson == nil ? "Add a lesson" : "Save", canSave: isReady && isChanged, isChanged: isChanged, canStop: film.share != nil && !film.isSent) {
            do { try await work() } catch { if Task.isCancelled { throw CancellationError() }; throw error }
        } fields: {
            PlanField(name: "Title", limit: 160, text: $d.title).accessibilityIdentifier("lesson-name")
            PlanField(name: "Text (optional)", limit: 20_000, text: $d.text, isLong: true).accessibilityIdentifier("lesson-text")
            video
            if let all = desk.lessons.value?.sections, !all.isEmpty {
                PlanLine(name: "Section") {
                    Picker(selection: $d.section) { Text("No section (first part)").tag(String?.none); ForEach(all, id: \.id) { Text(verbatim: $0.title).tag(String?.some($0.id)) } } label: { Text("Section") }.pickerStyle(.menu).tint(Color.brand).accessibilityIdentifier("lesson-section")
                }
            }
            if d.kind != .nothing { thumbnail }
            option("Free preview", "Anyone can watch this lesson from the course's page in the shop, before enrolling. Its resources stay for enrolled students.", $d.isPreview, "lesson-preview")
            if first?.publishes != true { option("Publish now and tell the course", "Off: it stays a draft that only you see.", $d.publishes, "lesson-publish") }
        }
        .photosPicker(isPresented: $chooses, selection: $chosen, matching: .images)
        .onChange(of: chosen) { _, c in
            guard let c else { return }; chosen = nil
            Task { if let p = await Pages.pictures([c]).first, let small = await Pages.lessonPicture(p) { withAnimation(Motion.settle) { picture = small; pictureFailed = false } } else { pictureFailed = true } }
        }
        .onChange(of: film.seconds) { _, s in if let s { d.seconds = s } }
        .onDisappear { film.clear() }
    }
    /// The lesson first, its video next, and only then it is published: nobody opens a lesson whose video is not there yet.
    private func work() async throws {
        let sends = d.kind == .upload && film.file != nil && !film.isSent
        var now = d; if sends, base?.publishes != true { now.publishes = false }
        var l: TaughtLesson
        if let old = base, let known = made ?? lesson { l = now == old ? known : try await desk.save(lesson: now, from: old, as: known.id) } else { l = try await desk.save(lesson: now, from: nil, as: nil) }
        base = now; made = l
        if lesson == nil, let created, !isJoined { try await created(l); isJoined = true }
        if let picture, picture != sentPicture { l = try await desk.set(picture: picture, lesson: l.id); sentPicture = picture; made = l }
        // The picture out of the video is only a help: without it the lesson is still whole.
        else if sends, picture == nil, let f = film.frame, f != sentPicture, let with = try? await desk.set(picture: f, lesson: l.id) { l = with; sentPicture = f; made = l }
        if sends, let file = film.file {
            let up = film; up.share = up.share ?? 0
            UIApplication.shared.isIdleTimerDisabled = true; let hold = UIApplication.shared.beginBackgroundTask()
            defer { UIApplication.shared.isIdleTimerDisabled = false; UIApplication.shared.endBackgroundTask(hold) }
            l = try await desk.upload(video: file, lesson: l.id) { part in Task { @MainActor in if up.file == file { up.share = max(up.share ?? 0, part) } } }
            up.isSent = true; made = l
        }
        if d.publishes, l.lesson.isDraft { l = try await desk.publish(lesson: l.id); made = l; base?.publishes = true }
        saved(l)
    }
    @ViewBuilder private var video: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Video").type(.headline)
            FlowRow(spacing: Space.s) { ForEach(LessonDraft.Kind.allCases, id: \.self) { k in Choice(text: Text(k.name), isOn: d.kind == k) { withAnimation(Motion.quick) { d.kind = k; if k != first?.kind { d.address = "" } else { d.address = first?.address ?? "" } } }.accessibilityIdentifier("kind-\(k.rawValue)") } }
            if d.dropsVideo(from: first) { Text("The video uploaded to this lesson is deleted when you save.").type(.detail).foregroundStyle(Color.wrong) }
            if d.kind == .upload { upload }
            if d.kind == .embed || d.kind == .file {
                PlanField(name: d.kind == .embed ? "Video link" : "Link to the video file", limit: 2048, text: $d.address).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("lesson-link")
                Text(d.kind == .embed ? "A YouTube, Vimeo or Google Drive link. It plays in that site's own player." : "An https link that ends in .mp4 or .webm. It plays in Spectrelo's own player.").type(.detail).foregroundStyle(Color.muted)
                if d.kind == .embed { Text("YouTube is best for free and preview lessons. For paid lessons, upload the video so only enrolled students can watch.").type(.detail).foregroundStyle(Color.muted) }
                PlanField(name: "Length in minutes (shown on the course page)", limit: 4, text: $d.minutes, isNumber: true).accessibilityIdentifier("lesson-minutes")
            }
            if d.kind == .file { Toggle(isOn: $d.hasRight) { Text("I have the right to share this video with my students.").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("lesson-right") }
        }
    }
    @ViewBuilder private var upload: some View {
        let all = desk.lessons.value, most = all?.videoLimit ?? 300
        if first?.kind == .upload, film.step == .none { Text("This lesson has a video. A new one takes its place.").type(.detail).foregroundStyle(Color.muted) }
        if let u = lesson?.upload, u.size > 0, u.received > 0, film.step == .none { Text("An earlier upload stopped at \(Text(Double(u.received) / Double(u.size), format: .percent.precision(.fractionLength(0)))). Choose the same video to add it again.").type(.detail).foregroundStyle(Color.ink) }
        switch film.step {
        case .none: EmptyView()
        case .reading: HStack(spacing: Space.m) { ProgressView(); Text("Getting the video ready").type(.body) }.accessibilityElement(children: .combine)
        case .shrinking(let p): VStack(alignment: .leading, spacing: Space.xs) { Text("Making it ready for every device, \(Text(p, format: .percent.precision(.fractionLength(0))))").type(.body, digits: true); ProgressLine(part: p) }
        case .failed: Text(film.why).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("film-failed")
        case .ready: chosenFilm
        }
        if film.isBusy { Button { film.clear() } label: { Text("Stop") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("film-stop") } else if film.share == nil || film.isSent {
            HStack(spacing: Space.s) {
                Button { if model.isDemo { film.takeMadeUp(most: most * 1_048_576) } else { filmsOpen = true } } label: { Label("From Photos", systemImage: "photo.on.rectangle") }.accessibilityIdentifier("film-photos")
                Button { files = true } label: { Label("From Files", systemImage: "folder") }.accessibilityIdentifier("film-files")
            }
            .buttonStyle(MainButton(fill: .card, text: .ink))
        }
        Text("Up to \(most) MB a video and \(max(1, (all?.courseLimit ?? 2048) / 1024)) GB a course. It plays in Spectrelo's own player, only for people in this course.").type(.detail, digits: true).foregroundStyle(Color.muted)
            .photosPicker(isPresented: $filmsOpen, selection: $filmChosen, matching: .videos, preferredItemEncoding: .current)
            .onChange(of: filmChosen) { _, c in guard let c else { return }; filmChosen = nil; film.take(c, most: most * 1_048_576) }
            .fileImporter(isPresented: $files, allowedContentTypes: [.mpeg4Movie, .quickTimeMovie, .movie, UTType(filenameExtension: "webm")].compactMap { $0 }) { r in if case .success(let u) = r { film.take(u, most: most * 1_048_576) } }
    }
    private var chosenFilm: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(spacing: Space.m) {
                if let f = film.frame, let i = UIImage(data: f) { Image(uiImage: i).resizable().scaledToFill().frame(width: 96, height: 54).clipShape(.rect(cornerRadius: Space.s)).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 0) {
                    Text("Your video is ready to go up").type(.headline)
                    Group { if let s = film.seconds { Text("\(Text(clock: s)), \(Text(Int64(film.size), format: .byteCount(style: .file)))") } else { Text(Int64(film.size), format: .byteCount(style: .file)) } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                }
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("film-ready")
            if let p = film.share {
                if film.isSent { Label("The video is there", systemImage: "checkmark.circle.fill").type(.detail).foregroundStyle(Color.right) } else {
                    Text("Adding, \(Text(p, format: .percent.precision(.fractionLength(0))))").type(.detail, digits: true); ProgressLine(part: p)
                    Text("Keep Spectrelo open until it is done. If it stops, it goes on from the same place.").type(.detail).foregroundStyle(Color.muted)
                }
            }
        }
        .card(Space.m)
    }
    private var thumbnail: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("Picture for the lesson (optional)").type(.headline)
            if let picture, let i = UIImage(data: picture) { Image(uiImage: i).resizable().scaledToFill().aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: Size.inner)).accessibilityLabel(Text("Picture for the lesson (optional)")) }
            Button { chooses = true } label: { Label(picture == nil ? "Choose a photo" : "Choose another", systemImage: "photo") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("lesson-picture")
            if pictureFailed { Text("This photo cannot be used. Choose another one.").type(.detail).foregroundStyle(Color.wrong) }
        }
    }
    private func option(_ name: LocalizedStringResource, _ line: LocalizedStringResource, _ on: Binding<Bool>, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Toggle(isOn: on) { Text(name).type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier(id)
            Text(line).type(.detail).foregroundStyle(Color.muted)
        }
    }
}
extension LessonDraft.Kind {
    var name: LocalizedStringResource { switch self { case .nothing: "No video"; case .upload: "Video from this phone"; case .embed: "YouTube, Vimeo or Drive link"; case .file: "Link to an MP4 or WebM file" } }
}

/// Dragged inside its own heading; which heading a lesson stands under is chosen in its form.
private struct LessonOrderSheet: View {
    let desk: ClassDesk, saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var groups: [Shelf] = []
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    private struct Shelf: Identifiable, Equatable { let id: String, title: String?; var lessons: [TaughtLesson] }
    private var first: [Shelf] { (desk.lessons.value?.groups ?? []).map { Shelf(id: $0.section?.id ?? "", title: $0.section?.title, lessons: $0.lessons) }.filter { !$0.lessons.isEmpty } }
    var body: some View {
        NavigationStack {
            List {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).listRowBackground(Color.card) }
                ForEach($groups) { $g in
                    Section {
                        ForEach(g.lessons) { l in
                            Text(verbatim: l.lesson.title).type(.body).foregroundStyle(Color.ink).frame(minHeight: Size.tap).accessibilityIdentifier("sort-\(l.id)").accessibilityActions {
                                let i = g.lessons.firstIndex(of: l) ?? 0
                                if i > 0 { Button("Move up") { g.lessons.swapAt(i, i - 1) } }
                                if i < g.lessons.count - 1 { Button("Move down") { g.lessons.swapAt(i, i + 1) } }
                            }
                        }
                        .onMove { g.lessons.move(fromOffsets: $0, toOffset: $1) }
                    } header: { if let t = g.title { Text(verbatim: t).type(.detail).foregroundStyle(Color.muted) } }
                    .listRowBackground(Color.card)
                }
            }
            .environment(\.editMode, .constant(.active)).scrollContentBackground(.hidden).background(Color.paper).disabled(isBusy)
            .navigationTitle(Text("Order")).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(isBusy) }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() }.disabled(isBusy || groups == first).accessibilityIdentifier("order-save") }
            }
            .sensoryFeedback(.impact(weight: .medium), trigger: groups)
        }
        .onAppear { if groups.isEmpty { groups = first } }.interactiveDismissDisabled(isBusy || groups != first)
    }
    private func save() {
        isBusy = true; trouble = nil
        Task { do { for (g, old) in zip(groups, first) where g != old { try await desk.arrange(g.lessons.map(\.id)) }; await desk.loadLessons(); saved(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

private struct SectionsSheet: View {
    let desk: ClassDesk, saved: () -> Void
    @State private var all: [SectionDraft]
    private let first: [SectionDraft]
    init(desk: ClassDesk, saved: @escaping () -> Void) { self.desk = desk; self.saved = saved; let a = (desk.lessons.value?.sections ?? []).map { SectionDraft($0) }; first = a; _all = State(initialValue: a) }
    var body: some View {
        PlanSheet(title: "Sections", save: "Save sections", canSave: all != first && all.allSatisfy(\.isReady), isChanged: all != first) { try await desk.save(sections: all); saved() } fields: {
            Text("Group lessons under headings, such as weeks or topics. Lessons in no section come first, with no heading.").type(.detail).foregroundStyle(Color.muted)
            ForEach($all) { $s in
                let i = all.firstIndex { $0.id == s.id } ?? 0
                HStack(alignment: .bottom, spacing: Space.xs) {
                    PlanField(name: "Section name", limit: 120, text: $s.title).accessibilityIdentifier("section-\(i)")
                    Menu {
                        if i > 0 { Button("Move up", systemImage: "arrow.up") { withAnimation(Motion.settle) { all.swapAt(i, i - 1) } } }
                        if i < all.count - 1 { Button("Move down", systemImage: "arrow.down") { withAnimation(Motion.settle) { all.swapAt(i, i + 1) } } }
                        Button("Remove section", systemImage: "trash", role: .destructive) { withAnimation(Motion.settle) { all.removeAll { $0.id == s.id } } }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.row).contentShape(.rect) }.accessibilityLabel(Text("More")).accessibilityIdentifier("section-more-\(i)")
                }
            }
            if first.contains(where: { f in !all.contains { $0.id == f.id } }) { Text("Lessons of a removed section stand in the first part again.").type(.detail).foregroundStyle(Color.muted) }
            if all.count < 50 { Button { withAnimation(Motion.settle) { all.append(SectionDraft()) } } label: { Label("Add a section", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-section") }
        }
    }
}
