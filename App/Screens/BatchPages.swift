import SpectreloCore
import SwiftUI

enum BatchPlace: Hashable { case home(String), room(BatchRoom, batch: String), threads(String), part(ClassPart, course: String, name: String) }

struct BatchPlaceView: View {
    let place: BatchPlace
    var body: some View {
        switch place {
        case .home(let id): BatchHome(id: id)
        case .room(let r, let b): BatchTalkPage(room: r, batch: b)
        case .threads(let b): MentorInbox(batch: b)
        case .part(let p, let id, let name): CourseDoor(part: p, id: id, name: name)
        }
    }
}

/// A course's own options come with the course; until they are here its name is enough to open the page.
private struct CourseDoor: View {
    let part: ClassPart, id: String, name: String
    @Environment(AppModel.self) private var model
    var body: some View { ClassesDoor { CoursePart(part: part, room: model.courses.course(id).map(ClassRoom.init) ?? ClassRoom(course: id, name: name)) }.task { if model.courses.all == nil { await model.courses.load() } } }
}

/// Questions, files, notices and the rest of a course: the pages of a class.
private struct CoursePart: View {
    let part: ClassPart, room: ClassRoom
    @Environment(AppModel.self) private var model
    var body: some View {
        let desk = model.classes.desk(room)
        page(desk).task(id: room) { if desk.room != room, desk.room.taught == nil { desk.room = room } }
    }
    @ViewBuilder private func page(_ desk: ClassDesk) -> some View {
        switch part {
        case .questions: QuestionsPage(desk: desk)
        case .files: ClassFilesPage(desk: desk)
        case .chapters: ChapterListsPage(desk: desk)
        case .exams: CourseExamsPage(course: room.id, name: room.name, subject: room.colour)
        case .live: SmallPage(title: "Live classes", line: Text(verbatim: room.name)) { LiveClassesPart(course: room.id); TimedExamsPart(course: room.id) }
        default: ClassNoticesPage(desk: desk).task { await desk.loadNotices() }
        }
    }
}

/// The batch's own picture, wide over its name. Nothing stands there when it has none.
private struct BatchPicture: View {
    let batch: Batch
    @Environment(AppModel.self) private var model
    @State private var picture: UIImage?
    var body: some View {
        if batch.cover != nil {
            Color.card.aspectRatio(16 / 9, contentMode: .fit)
                .overlay { if let picture { Image(uiImage: picture).resizable().scaledToFill().transition(.opacity) } }
                .clipShape(.rect(cornerRadius: Size.inner)).accessibilityHidden(true)
                .task(id: batch.cover) { let p = await model.shop.cover(batch.id, at: batch.cover); withAnimation(.easeOut(duration: 0.2)) { picture = p } }
        }
    }
}

/// The student's batches: first in the courses half of the Books tab, and in My learning.
struct BatchRows: View {
    let list: BatchList
    var isFirst = true
    var body: some View {
        if !list.mine.isEmpty {
            SectionTitle(title: "My batches", isFirst: isFirst)
            VStack(spacing: 0) { ForEach(list.mine) { b in NavigationLink(value: BatchPlace.home(b.id)) { BatchLink(batch: b) }.accessibilityIdentifier("batch-\(b.id)"); if b.id != list.mine.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows()
        }
        if !list.waiting.isEmpty {
            SectionTitle(title: "Pre-registered", isFirst: isFirst && list.mine.isEmpty)
            VStack(spacing: 0) { ForEach(list.waiting) { b in WaitingRow(batch: b); if b.id != list.waiting.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows()
        }
        if !list.mentoring.isEmpty {
            SectionTitle(title: "Batches you mentor")
            VStack(spacing: 0) { ForEach(list.mentoring) { b in NavigationLink(value: BatchPlace.threads(b.id)) { LinkRow(symbol: "tray.fill", subject: .chemistry, title: TypeStyle.own(b.title)) { Text("Messages from students") } }; if b.id != list.mentoring.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows()
        }
    }
    private struct WaitingRow: View {
        let batch: BatchRow
        @Environment(AppModel.self) private var model
        var body: some View {
            Button { model.getIt(batch.id, or: batch.title) } label: {
                LinkRow(symbol: "clock.fill", subject: .ict, title: TypeStyle.own(batch.title)) {
                    if let d = batch.enrolls, d > .now { Text("Enrolling opens on \(Text(d, format: .dateTime.day().month(.wide))). Come back then to enroll.") } else { Text("You are pre-registered") }
                }
            }
            .accessibilityIdentifier("waiting-\(batch.id)")
        }
    }
}

/// One batch as a row, with its days. The same on Today, in My learning and in the Books tab.
struct BatchLink: View {
    let batch: BatchRow
    var body: some View {
        LinkRow(symbol: "person.3.fill", subject: .physics, title: TypeStyle.own(batch.title)) {
            switch batch.state {
            case .over: Text("Ended, open to read")
            case .later: if let s = batch.starts { Text("Starts \(Text(s, format: .dateTime.day().month(.wide)))") } else { Text("Not open yet") }
            case .running:
                if let s = batch.starts, let e = batch.ends { Text("Runs from \(day(s)) to \(day(e))") } else if let e = batch.ends { Text("Until \(Text(e, format: .dateTime.day().month(.wide).year()))") } else if let e = batch.endLabel { Text(verbatim: e) } else { Text("Running") }
            }
        }
    }
    private func day(_ d: Date) -> Text { Text(d, format: .dateTime.day().month(.abbreviated).year()) }
}

/// A batch's home.
private struct BatchHome: View {
    let id: String
    @Environment(AppModel.self) private var model
    @State private var trouble: SignInTrouble?
    private var batch: Batch? { model.courses.homes[id] }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                if let b = batch { page(b) } else if trouble == nil { WaitingRows() }
                if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
            }
            .page()
        }
        .refreshable { await load() }
        .softEdges().background(Color.paper).navigationTitle(Text("Batch")).navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .tabBar)
        .foot { if let h = batch?.home, let n = h.next { NavigationLink(value: LessonPlace(course: h.id, lesson: n.id)) { Label { h.done > 0 ? Text("Go on with the course") : Text("Start the course") } icon: { Image(systemName: "play.fill") } }.buttonStyle(MainButton()).accessibilityIdentifier("go-on-batch") } }
        .task { await load(); await model.planner.loadReadyCards() }
    }

    @ViewBuilder private func page(_ b: Batch) -> some View {
        BatchPicture(batch: b)
        VStack(alignment: .leading, spacing: Space.xs) {
            if let s = b.stage { stage(s).type(.caption).foregroundStyle(Color.brand) }
            Text(verbatim: b.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            if let s = b.starts, let e = b.ends { Text("\(day(s)) to \(day(e))").type(.detail, digits: true).foregroundStyle(Color.muted) }
            if let l = b.endLabel { Text(verbatim: l).type(.detail).foregroundStyle(Color.muted) }
        }
        if let u = b.readableUntil { Text("This batch has ended. You can read it until \(day(u)).").type(.body).foregroundStyle(Color.ink).card() }
        if let m = b.month { MonthLine(month: m).card() } else if let u = b.paidUntil { Text("Paid up to \(day(u)).").type(.body).foregroundStyle(Color.ink).card() }
        if b.home == nil, let s = b.starts, s > .now { Text("You are enrolled. The batch starts on \(day(s)): lessons, live classes and the batch chat open then.").type(.body).foregroundStyle(Color.ink).card() }
        else if b.home == nil, b.books == nil, b.banks.isEmpty { Text("The batch's course is not open to you yet. If you have just enrolled, it opens in a moment.").type(.body).foregroundStyle(Color.ink).card() }

        if let h = b.home { live(h) }
        if let inside = b.inside { if !inside.isEmpty { BatchInside(batch: b, groups: inside) } } else if b.books != nil || !b.banks.isEmpty {
            SectionTitle(title: "What is inside")
            VStack(spacing: 0) {
                ForEach(b.banks) { k in
                    NavigationLink(value: BankPage.bank) { LinkRow(symbol: k.kind == "engineering" ? "compass.drawing" : "checklist", subject: .maths, title: k.kind == "engineering" ? "Engineering exams" : "Exams") { Text("\(k.counts.mcq) MCQ, \(k.counts.cq) written") } }.accessibilityIdentifier("batch-bank-\(k.id)")
                    if b.books != nil || k.id != b.banks.last?.id { RowLine(inset: 72) }
                }
                if let e = b.books { Button { openBooks(e) } label: { LinkRow(symbol: "book.closed.fill", subject: .biology, title: "Chapter ebooks") { Text("\(e.count) ebooks") } }.accessibilityIdentifier("batch-books") }
            }
            .buttonStyle(.plain).rows()
        }
        let plans = (model.planner.ready?.mine ?? []).filter { $0.batchID == b.id }
        if !plans.isEmpty {
            SectionTitle(title: "Ready study plans")
            ForEach(plans) { p in NavigationLink(value: PlanPlace.readyPlan(p.id)) { PlanProgressRow(name: p.name, part: p.part, line: ReadyRow.line(p)) }.buttonStyle(.plain).rows().accessibilityIdentifier("batch-plan-\(p.id)") }
        }
        if let h = b.home {
            if h.lessons > 0 {
                VStack(alignment: .leading, spacing: Space.s) {
                    (h.done == h.lessons ? Text("Course completed") : Text("\(h.done) of \(h.lessons) lessons done")).type(.headline, digits: true).foregroundStyle(Color.ink)
                    ProgressLine(part: Double(h.done) / Double(h.lessons))
                    if let n = h.next { Text("Up next: \(Text(verbatim: n.title))").type(.detail).foregroundStyle(Color.muted) }
                }
                .card()
            }
            if let p = h.plan { VStack(alignment: .leading, spacing: Space.xs) { Text("This week's plan").type(.caption).foregroundStyle(Color.muted); Text(verbatim: p.title).type(.headline).foregroundStyle(Color.ink); Text(verbatim: p.body).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) }.card() }
        }
        if let m = b.mentor {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .top, spacing: Space.m) {
                    Text(verbatim: String(m.prefix(1))).type(.heading).foregroundStyle(Color.night).frame(width: 48, height: 48).background(Subject.physics.light, in: .circle).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) { Text("Your mentor").type(.caption).foregroundStyle(Color.muted); Text(verbatim: m).type(.headline).foregroundStyle(Color.ink); if let a = b.about { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted) } }
                }
                if b.home != nil, !b.isAdmin, b.hasMentorTalk { NavigationLink(value: BatchPlace.room(.mentor, batch: b.id)) { Label("Ask your mentor", systemImage: "bubble.left.fill").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.track, in: .capsule).contentShape(.capsule) }.buttonStyle(PressStyle()).accessibilityIdentifier("ask-mentor") }
            }
            .card()
        }
        if let h = b.home {
            SectionTitle(title: "Lessons and chat")
            VStack(spacing: 0) {
                if !b.isAdmin, b.hasChat { door(.room(.all, batch: b.id), "batch-chat", "bubble.left.and.bubble.right.fill", .physics, "Batch chat", b.mentor == nil ? Text("Everyone in the batch") : Text("Everyone in the batch and your mentor")) }
                if !b.isAdmin, b.hasMentorTalk, b.mentor == nil { door(.room(.mentor, batch: b.id), "write-to-us", "bubble.left.fill", .bangla, "Write to us", Text("Only you and Spectrelo see this.")) }
                if !b.isAdmin, h.hasQuestions { door(.part(.questions, course: h.id, name: h.name), "batch-questions", "questionmark.bubble.fill", .chemistry, "Group questions", Text("Ask, and help others")) }
                if h.hasFiles { door(.part(.files, course: h.id, name: h.name), "batch-files", "folder.fill", .maths, "Resources", Text("Files for this batch")) }
                if h.hasNotices { door(.part(.notices, course: h.id, name: h.name), "batch-notices", "bell.fill", .english, "Notices", Text("What your teachers announce")) }
                Button { openCourse(h) } label: { LinkRow(symbol: "play.rectangle.fill", subject: .ict, title: "Lessons and exams") { Text(verbatim: h.name) } }.accessibilityIdentifier("batch-course")
            }
            .buttonStyle(.plain).rows()
            if !h.recordings.isEmpty {
                SectionTitle(title: "Recordings", trailing: Text(h.recordings.count, format: .number))
                VStack(spacing: 0) { ForEach(h.recordings) { r in NavigationLink(value: LessonPlace(course: h.id, lesson: r.id)) { LinkRow(symbol: "play.circle.fill", subject: .chemistry, title: TypeStyle.own(r.title)) { if let d = r.held { day(d) } } }; if r.id != h.recordings.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows()
            }
        }
    }
    @ViewBuilder private func door(_ to: BatchPlace, _ id: String, _ symbol: String, _ colour: Subject, _ title: LocalizedStringResource, _ line: Text) -> some View {
        NavigationLink(value: to) { LinkRow(symbol: symbol, subject: colour, title: title) { line } }.accessibilityIdentifier(id); RowLine(inset: 72)
    }
    @ViewBuilder private func live(_ h: Batch.Home) -> some View {
        if let l = h.live {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Next live class").type(.caption).foregroundStyle(Color.muted)
                Text(verbatim: l.title).type(.headline).foregroundStyle(Color.ink)
                TimelineView(.periodic(from: .now, by: 30)) { t in
                    if l.starts > t.date { Text("\(Text(l.starts, format: .dateTime.weekday(.wide).day().month().hour().minute())), \(Text(l.starts, format: .relative(presentation: .named)))") } else { Text("On now") }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            .card()
        }
    }
    private func stage(_ s: Batch.Stage) -> Text { switch s { case .prereg: Text("Pre-registration"); case .enrolling: Text("Enrolling now"); case .running: Text("Running"); case .ended: Text("Ended, open to read") } }
    private func day(_ d: Date) -> Text { Text(d, format: .dateTime.day().month(.wide).year()) }
    private func openBooks(_ b: Batch.Books) {
        Task {
            if model.hasOwnBooks, !model.shelf.isLoaded { await model.loadShelf() }
            model.courses.isChosen = false; model.shelf.opensFolder = b.folder ?? ""; model.tab = .books
        }
    }
    private func openCourse(_ h: Batch.Home) { Task { if model.courses.course(h.id) == nil { await model.courses.load() }; if let c = model.courses.course(h.id) { model.courses.pushes = c } } }
    private func load() async { do { try await model.courses.loadBatch(id); trouble = nil } catch { if !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } } }
}

/// A talk in a batch. It looks for new words every fifteen seconds while it is open, as the website does.
private struct BatchTalkPage: View {
    let room: BatchRoom, batch: String
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @State private var talk: BatchTalk?
    @State private var older: [BatchTalk.Message] = []
    @State private var hasOlder = false
    @State private var text = ""
    @State private var isSending = false
    @State private var isReading = false
    @State private var trouble: SignInTrouble?
    @State private var said: LocalizedStringResource?
    @State private var reported: BatchTalk.Message?
    @State private var leaving: BatchTalk.Message?
    @State private var quieted: BatchTalk.Message?
    @State private var place = ScrollPosition(edge: .bottom)
    @FocusState private var writes: Bool
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var key: String { "\(batch)/\(room)" }
    private var title: LocalizedStringResource { switch room { case .all: "Batch chat"; case .mentor: talk?.isNamed == false ? "Write to us" : "Your mentor"; case .student: "Conversation" } }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Space.s) {
                hint
                if let t = talk {
                    let all = older + t.messages
                    if hasOlder { Button { Task { await before(all.first?.id) } } label: { Group { if isReading { ProgressView() } else { Text("Older messages") } }.type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isReading) }
                    if all.isEmpty { Text("No messages yet. Say hello.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 120) }
                    ForEach(all) { m in bubble(m, isMentor: t.isMentor) }
                } else if trouble == nil { WaitingRows() }
            }
            .page()
        }
        .scrollPosition($place).defaultScrollAnchor(.bottom).scrollDismissesKeyboard(.interactively)
        .softEdges().background(Color.paper).navigationTitle(Text(title)).navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .tabBar)
        .foot {
            VStack(spacing: Space.s) {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong).padding(Space.m).glassEffect(.regular, in: .rect(cornerRadius: Size.inner)) }
                if let said { Text(said).type(.detail).foregroundStyle(Color.ink).padding(Space.m).glassEffect(.regular, in: .capsule).transition(.opacity) }
                if talk?.mayPost == true { writing } else if talk != nil { Text("You cannot write here now. You can still read.").type(.detail).foregroundStyle(Color.ink).padding(Space.m).frame(maxWidth: .infinity).glassEffect(.regular, in: .rect(cornerRadius: Size.inner)) }
            }
        }
        .task { text = model.courses.begun[key] ?? ""; while !Task.isCancelled { if phase != .background { await load() }; try? await Task.sleep(for: .seconds(15)) } }
        .task(id: said?.key) { if said != nil { try? await Task.sleep(for: .seconds(5)); if !Task.isCancelled { withAnimation(Motion.quick) { said = nil } } } }
        .onChange(of: text) { if text.count > 2000 { text = String(text.prefix(2000)) }; model.courses.begun[key] = text }
        .confirmationDialog(Text("What is wrong with it?"), isPresented: Binding { reported != nil } set: { if !$0 { reported = nil } }, titleVisibility: .visible, presenting: reported) { m in ForEach(ReportReason.allCases, id: \.self) { r in Button { act("Thank you. We look at it.") { try await $0.reportMessage(m.id, of: batch, r, token: $1) } } label: { Text(r.words) } } }
        .confirmationDialog(Text("Remove this message?"), isPresented: Binding { leaving != nil } set: { if !$0 { leaving = nil } }, titleVisibility: .visible, presenting: leaving) { m in Button("Remove", role: .destructive) { act(nil) { try await $0.removeMessage(m.id, of: batch, token: $1) } } }
        .confirmationDialog(Text("Stop this student writing for 3 months?"), isPresented: Binding { quieted != nil } set: { if !$0 { quieted = nil } }, titleVisibility: .visible, presenting: quieted) { m in Button("Stop for 3 months", role: .destructive) { act("They cannot write in this batch for 3 months.") { try await $0.quiet(m.id, of: batch, token: $1) } } }
    }
    @ViewBuilder private var hint: some View {
        switch room {
        case .all: (talk?.isNamed == false ? Text("Everyone in the batch. Your name shows on what you write.") : Text("Everyone in the batch and your mentor. Your name shows on what you write.")).type(.detail).foregroundStyle(Color.muted)
        case .mentor: (talk?.isNamed == false ? Text("Only you and Spectrelo see this.") : Text("Only you, your mentor and the Spectrelo team see this.")).type(.detail).foregroundStyle(Color.muted)
        case .student: EmptyView()
        }
    }
    private var writing: some View {
        HStack(alignment: .bottom, spacing: Space.s) {
            TextField(text: $text, axis: .vertical) { Text("Write a message") }.type(.body).lineLimit(1...5).focused($writes).padding(.horizontal, Space.l).padding(.vertical, Space.m).accessibilityIdentifier("write-message")
            Button { send() } label: { Group { if isSending { ProgressView().tint(Color.onBrand) } else { Image(systemName: "arrow.up").font(.headline) } }.foregroundStyle(Color.onBrand).frame(width: Size.tap, height: Size.tap).background(Color.brand.opacity(words.isEmpty ? 0.4 : 1), in: .circle).contentShape(.circle) }
                .buttonStyle(PressStyle()).disabled(words.isEmpty || isSending).padding(Space.xs).accessibilityLabel(Text("Send")).accessibilityIdentifier("send-message")
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 28))
    }
    private func bubble(_ m: BatchTalk.Message, isMentor: Bool) -> some View {
        HStack(spacing: 0) {
            if m.isMine { Spacer(minLength: 48) }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: Space.xs) {
                    if !m.isMine { (m.author.map { Text(verbatim: $0) } ?? Text("Former member")).type(.detail).foregroundStyle(Color.ink) }
                    if m.isMentor, !m.isMine { Text("Mentor").type(.caption).foregroundStyle(Color.night).padding(.horizontal, Space.s).background(Subject.physics.light, in: .capsule) }
                    if let at = m.at { Text(at, format: Calendar.current.isDateInToday(at) ? .dateTime.hour().minute() : .dateTime.day().month().hour().minute()).type(.caption, digits: true).foregroundStyle(m.isMine ? Color.onBrand.opacity(0.85) : .muted) }
                }
                if let b = m.body { Text(verbatim: b).type(.body).foregroundStyle(m.isMine ? Color.onBrand : .ink) } else { Text("Message removed").type(.body).italic().foregroundStyle(m.isMine ? Color.onBrand.opacity(0.85) : .muted) }
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).background(m.isMine ? Color.brand : .card, in: .rect(cornerRadius: Size.inner)).contentShape(.contextMenuPreview, .rect(cornerRadius: Size.inner))
            .contextMenu {
                if let b = m.body {
                    Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = b }
                    if !m.isMine { Button("Report", systemImage: "exclamationmark.bubble") { reported = m } }
                    if isMentor, !m.isMine, !m.isMentor { Button("Stop for 3 months", systemImage: "speaker.slash") { quieted = m } }
                    if m.mayRemove { Button("Remove", systemImage: "trash", role: .destructive) { leaving = m } }
                }
            }
            if !m.isMine { Spacer(minLength: 48) }
        }
        .accessibilityElement(children: .combine).accessibilityIdentifier("message-\(m.id)").transition(.opacity)
    }
    private func load() async {
        do {
            let new = try await model.courses.ask { try await $0.talk(room, of: batch, token: $1) }, isFirst = talk == nil, last = talk?.messages.last?.id
            if isFirst { hasOlder = new.hasOlder } else if let t = talk, let f = new.messages.first?.id { older += t.messages.prefix { $0.id < f } } // what slid out of the newest hundred
            trouble = nil; guard new != talk else { return }
            withAnimation(isFirst ? nil : Motion.quick) { talk = new }
            if !isFirst, new.messages.last?.id != last { withAnimation(Motion.settle) { place.scrollTo(edge: .bottom) } }
        } catch { if talk == nil, !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } }
    }
    private func before(_ id: String?) async {
        guard let id, !isReading else { return }
        isReading = true; defer { isReading = false }
        do { let t = try await model.courses.ask { try await $0.talk(room, of: batch, before: id, token: $1) }; place.scrollTo(id: id, anchor: .top); older = t.messages + older; hasOlder = t.hasOlder } catch { trouble = SignInTrouble(error, google: false) }
    }
    private func send() {
        let w = words; isSending = true; trouble = nil
        Task { do { try await model.courses.ask { try await $0.say(w, in: room, of: batch, token: $1) }; text = ""; await load() } catch { trouble = SignInTrouble(error, google: false) }; isSending = false }
    }
    private func act(_ thanks: LocalizedStringResource?, _ work: @escaping (API, String) async throws -> Void) {
        trouble = nil
        Task { do { try await model.courses.ask(work); older = []; talk = nil; await load(); if let thanks { withAnimation(Motion.quick) { said = thanks } } } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

/// The mentor's inbox: one row for each student who wrote.
private struct MentorInbox: View {
    let batch: String
    @Environment(AppModel.self) private var model
    @State private var all: [MentorThread]?
    @State private var trouble: SignInTrouble?
    var body: some View {
        SmallPage(title: "Messages from students", line: Text("One conversation for each student")) {
            NavigationLink(value: BatchPlace.room(.all, batch: batch)) { LinkRow(symbol: "bubble.left.and.bubble.right.fill", subject: .physics, title: "Batch chat") { Text("Everyone in the batch") }.rows() }.buttonStyle(PressStyle())
            if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
            if let all {
                if all.isEmpty { Text("No student has written yet.").type(.body).foregroundStyle(Color.muted).frame(maxWidth: .infinity, minHeight: 120) } else {
                    VStack(spacing: 0) {
                        ForEach(all) { t in
                            NavigationLink(value: BatchPlace.room(.student(t.id), batch: batch)) { LinkRow(symbol: "person.fill", subject: .ict, title: t.student.map { TypeStyle.own($0) } ?? "Former member") { if let l = t.last { (t.isLastMine ? Text("You: \(Text(verbatim: l))") : Text(verbatim: l)).lineLimit(1) } else if let at = t.at { Text(at, format: .relative(presentation: .named)) } } }
                            if t.id != all.last?.id { RowLine(inset: 72) }
                        }
                    }
                    .buttonStyle(.plain).rows()
                }
            } else if trouble == nil { WaitingRows() }
        }
        .refreshable { await load() }.task { await load() }
    }
    private func load() async { do { all = try await model.courses.ask { try await $0.threads(of: batch, token: $1) }; trouble = nil } catch { if !(error is CancellationError) { trouble = SignInTrouble(error, google: false) } } }
}
