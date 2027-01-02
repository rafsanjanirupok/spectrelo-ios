import SpectreloCore
import SwiftUI

// What a class rep sees on top of everybody's class: inviting, writing notices and polls, and looking after the people.

/// Starting a class, or changing what it is called.
struct ClassDetailsSheet: View {
    var desk: ClassDesk?
    var started: (ClassRoom) -> Void = { _ in }
    @Environment(AppModel.self) private var model
    @State private var d: ClassDetails
    @State private var first: ClassDetails
    init(desk: ClassDesk? = nil, started: @escaping (ClassRoom) -> Void = { _ in }) { self.desk = desk; self.started = started; let d = desk.map { ClassDetails($0.room) } ?? ClassDetails(); _d = State(initialValue: d); _first = State(initialValue: d) }
    var body: some View {
        PlanSheet(title: desk == nil ? "Start a class" : "Class details", save: desk == nil ? "Start the class" : "Save", canSave: d.isReady && (desk == nil || d != first), isChanged: d != first) {
            if let desk { try await desk.change(to: d) } else { started(try await model.classes.start(d)) }
        } fields: {
            if desk == nil { Text("You become its class rep: you invite your classmates and write the notices.").type(.body).foregroundStyle(Color.muted) }
            PlanField(name: "Class name", limit: 80, text: $d.name).accessibilityIdentifier("class-name")
            PlanField(name: "Department (optional)", limit: 120, text: $d.department)
            PlanField(name: "Semester or year (optional)", limit: 60, text: $d.term)
            if desk != nil {
                PlanField(name: "University", limit: 200, text: $d.university)
                VStack(alignment: .leading, spacing: Space.xs) {
                    Toggle(isOn: $d.takesFiles) { Text("Members may add files").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("takes-files")
                    Text("Each file stays hidden from the class until a class rep lets it through.").type(.detail).foregroundStyle(Color.muted)
                }
                .card()
            }
        }
    }
}

/// The code and the link. "Compact" stands in the class itself.
struct InviteCard: View {
    let desk: ClassDesk
    @Binding var say: Say
    @State private var asks = false
    @State private var isBusy = false
    var body: some View {
        if let code = desk.room.code {
            let name = desk.room.name.alone, link = ClassInvite.link(code).absoluteString
            VStack(alignment: .leading, spacing: Space.m) {
                Text(desk.room.isCourse ? "Invite your students" : "Invite your classmates").type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Group {
                    if !desk.room.isCourse { Text("Whoever has the code or the link can join, so send it only to your class.") }
                    else if desk.room.taught?.price != nil { Text("Send the link or the code to your students. Whoever joins with it waits until you give them access, at the top of People.") }
                    else { Text("Whoever has the code or the link can join, so send it only to your students.") }
                }
                .type(.detail).foregroundStyle(Color.muted)
                HStack(spacing: Space.m) {
                    Text(verbatim: code).type(.title, digits: true).foregroundStyle(Color.ink).textSelection(.enabled).environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("class-code")
                    Spacer(minLength: 0)
                    Button { UIPasteboard.general.string = code; say("Code copied") } label: { Image(systemName: "doc.on.doc").font(.headline).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Copy the code")).accessibilityIdentifier("copy-code")
                    Button { asks = true } label: { Group { if isBusy { ProgressView() } else { Image(systemName: "arrow.triangle.2.circlepath").font(.headline).foregroundStyle(Color.brand) } }.frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isBusy).accessibilityLabel(Text("Make a new code")).accessibilityIdentifier("new-code")
                }
                ShareLink(item: desk.room.isCourse ? String(localized: "Join my course “\(name)” on Spectrelo: \(link)\nOr open Spectrelo and type the code \(code).") : String(localized: "Join our class “\(name)” on Spectrelo. Notices, the routine and files are in one place: \(link)\nOr open Spectrelo and type the code \(code).")) { Label("Send the invitation", systemImage: "square.and.arrow.up") }.buttonStyle(MainButton()).accessibilityIdentifier("send-invite")
            }
            .card()
            .confirmationDialog(Text("Make a new code?"), isPresented: $asks, titleVisibility: .visible) {
                Button("Make a new code") { isBusy = true; Task { do { try await desk.newCode(); say("There is a new code") } catch { say(error) }; isBusy = false } }
            } message: { Text(desk.room.isCourse ? "The old code and link stop working at once. Students already in the course stay in." : "The old code and link stop working at once. People already in the class stay in.") }
        }
    }
}

/// The class rep's work, first in the class.
struct RepPart: View {
    let desk: ClassDesk, open: (ClassPart) -> Void
    @Binding var say: Say
    private enum Sheet: String, Identifiable { case notice, poll, roll; var id: String { rawValue } }
    @State private var sheet: Sheet?
    var body: some View {
        let room = desk.room
        if (room.people ?? 0) < 5 { InviteCard(desk: desk, say: $say) }
        SectionTitle(title: "For the class rep", isFirst: (room.people ?? 0) >= 5)
        VStack(spacing: 0) {
            if room.waiting > 0 { row("files-waiting", "tray.full.fill", .ict, "Files that wait for you", Text("Waiting: \(room.waiting)")) { open(.files) }; RowLine(inset: 72) }
            if room.reports > 0 { row("reports", "exclamationmark.bubble.fill", .physics, "Reported", Text("Reported: \(room.reports)")) { open(.reports) }; RowLine(inset: 72) }
            row("post-notice", "megaphone.fill", .english, "Post a notice", Text("Tell the whole class at once")) { sheet = .notice }
            if room.hasTalk { RowLine(inset: 72); row("new-poll", "chart.bar.fill", .chemistry, "Start a poll", Text("Let everyone choose a day, a topic or a place")) { sheet = .poll } }
            if room.hasAttendance { RowLine(inset: 72); row("take-roll", "checkmark.seal.fill", .biology, "Take attendance", Text("Mark who came to today's class")) { sheet = .roll } }
            if (room.people ?? 0) >= 5 { RowLine(inset: 72); row("invite", "person.badge.plus", .maths, "Invite classmates", Text("With a code or a link")) { open(.people) } }
        }
        .buttonStyle(.plain).rows()
        .sheet(item: $sheet) { s in switch s { case .notice: NoticeSheet(desk: desk); case .poll: PollSheet(desk: desk); case .roll: RollSheetView(desk: desk) } }
    }
    private func row(_ id: String, _ symbol: String, _ colour: Subject, _ title: LocalizedStringResource, _ line: Text, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { LinkRow(symbol: symbol, subject: colour, title: title) { line } }.accessibilityIdentifier(id)
    }
}

// MARK: Notices

extension ClassNotice.Level {
    var name: LocalizedStringResource { switch self { case .normal: "Normal"; case .pinned: "Pinned"; case .urgent: "Urgent" } }
    var line: LocalizedStringResource { switch self { case .normal: "Stands in the list, newest first."; case .pinned: "Stays at the top of the notices."; case .urgent: "Also sent once as an alert and an email, to those who switched them on." } }
}

struct NoticeSheet: View {
    let desk: ClassDesk
    var notice: ClassNotice?
    @Environment(AppModel.self) private var model
    @State private var d: NoticeDraft
    @State private var first: NoticeDraft
    init(desk: ClassDesk, notice: ClassNotice? = nil) { self.desk = desk; self.notice = notice; let d = notice.map(NoticeDraft.init) ?? desk.noticeDraft ?? NoticeDraft(); _d = State(initialValue: d); _first = State(initialValue: notice == nil ? NoticeDraft() : d) }
    var body: some View {
        PlanSheet(title: notice == nil ? "New notice" : "Change the notice", save: notice == nil ? "Post notice" : "Save", canSave: d.isReady && d != first, isChanged: d != first) {
            try await desk.save(d, as: notice?.id); if notice == nil { first = d; desk.noticeDraft = nil }
        } fields: {
            if notice != nil { Text("It is marked as changed, and the earlier wording stays visible.").type(.detail).foregroundStyle(Color.muted) }
            PlanField(name: "Title", limit: 160, text: $d.title).accessibilityIdentifier("notice-title")
            PlanField(name: "What should everyone know?", limit: 5000, text: $d.body, isLong: true).accessibilityIdentifier("notice-body")
            Text("What is it about?").type(.headline)
            FlowRow(spacing: Space.s) { ForEach(ClassNotice.Kind.allCases, id: \.self) { k in Choice(text: Text(k.words), isOn: d.kind == k) { d.kind = k } } }
            Text("How important is it?").type(.headline)
            FlowRow(spacing: Space.s) { ForEach(ClassNotice.Level.allCases, id: \.self) { l in Choice(text: Text(l.name), isOn: d.level == l) { d.level = l }.accessibilityIdentifier("level-\(l.rawValue)") } }
            Text(d.level.line).type(.detail).foregroundStyle(Color.muted)
            VStack(alignment: .leading, spacing: Space.s) {
                Toggle(isOn: Binding { d.deadline != nil } set: { d.deadline = $0 ? Date.now.addingTimeInterval(86_400) : nil }) { Text("It has a last day").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                if let day = Binding($d.deadline) { DatePicker(selection: day) { Text("Until").type(.body) }.environment(\.timeZone, model.zone) }
                Toggle(isOn: $d.asksAnswer) { Text("Ask everyone to confirm").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("notice-asks")
                Text(desk.room.isCourse ? "Each student presses “I have read this”, and you see who has not." : "Each classmate presses “I have read this”, and you see who has not.").type(.detail).foregroundStyle(Color.muted)
            }
            .card()
        }
        .onDisappear { if notice == nil, d != first { desk.noticeDraft = d } }
    }
}

/// Under a notice, for the class rep: who has read it, and what can be done with it.
struct RepNoticePart: View {
    let notice: ClassNotice, desk: ClassDesk
    var body: some View {
        if let a = notice.audience, let r = notice.reads {
            NavigationLink { ReadersPage(id: notice.id, desk: desk) } label: {
                LinkRow(symbol: "eye.fill", subject: .physics, title: "Who has read it") { if notice.asksAnswer, let c = notice.answers { Text("Read by \(r) of \(a), confirmed by \(c)") } else { Text("Read by \(r) of \(a)") } }
            }
            .buttonStyle(.plain).rows().accessibilityIdentifier("readers")
        }
    }
}
struct RepNoticeMenu: View {
    let notice: ClassNotice, desk: ClassDesk
    @Binding var say: Say
    let gone: () -> Void
    @State private var edits = false
    @State private var removes = false
    var body: some View {
        Menu {
            Button("Change", systemImage: "pencil") { edits = true }.accessibilityIdentifier("change-notice")
            Button("Remind those who have not read it", systemImage: "bell.badge") { nudge() }.accessibilityIdentifier("nudge")
            Button("Remove", systemImage: "trash", role: .destructive) { removes = true }.accessibilityIdentifier("remove-notice")
        } label: { Image(systemName: "ellipsis") }
            .accessibilityLabel(Text("More")).accessibilityIdentifier("notice-more")
            .sheet(isPresented: $edits) { NoticeSheet(desk: desk, notice: notice) }
            .confirmationDialog(Text("Remove this notice?"), isPresented: $removes, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { Task { do { try await desk.remove(notice: notice.id); gone() } catch { say(error) } } }
            } message: { Text("It goes for everyone, and you cannot bring it back.") }
    }
    private func nudge() {
        Task { do { let n = try await desk.nudge(notice.id); if n.unread == 0 { say("Everyone has read it.") } else if n.alerted == 0 { say("Nobody who still has to read it has alerts switched on.") } else { say("Reminded: \(n.alerted)") } } catch { say(error) } }
    }
}

struct ReadersPage: View {
    let id: String, desk: ClassDesk
    @Environment(AppModel.self) private var model
    var body: some View {
        SmallPage(title: "Who has read it", line: Text(desk.room.isCourse ? "Your students do not see this." : "Only class reps see this.")) {
            FetchedPart(part: desk.readers[id] ?? .init(), again: { await desk.loadReaders(of: id) }) { all in
                let not = all.filter { $0.read == nil }, has = all.filter { $0.read != nil }
                if all.isEmpty { EmptyCard(symbol: "person.2", words: desk.room.isCourse ? "Nobody has joined the course yet." : "Nobody else is in the class yet.") }
                if !not.isEmpty { SectionTitle(title: "Not read yet", trailing: Text(not.count, format: .number), isFirst: true); rows(not) }
                if !has.isEmpty { SectionTitle(title: "Has read it", trailing: Text(has.count, format: .number), isFirst: not.isEmpty); rows(has) }
            }
        }
        .refreshable { await desk.loadReaders(of: id) }.task { await desk.loadReaders(of: id) }
    }
    private func rows(_ all: [NoticeReader]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(all) { r in
                HStack(spacing: Space.m) {
                    NameMark(name: r.name)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: r.name).type(.headline).foregroundStyle(Color.ink)
                        if let a = r.answered { Text("Confirmed \(Text(a, format: day))").type(.detail, digits: true).foregroundStyle(Color.right) } else if let d = r.read { Text(d, format: day).type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
                if r.id != all.last?.id { RowLine(inset: 72) }
            }
        }
        .rows()
    }
    private var day: Date.FormatStyle { .dateTime.day().month().hour().minute().in(model.zone) }
}

// MARK: Polls

struct PollSheet: View {
    let desk: ClassDesk
    @Environment(AppModel.self) private var model
    @State private var d = PollDraft()
    var body: some View {
        PlanSheet(title: "New poll", save: "Start poll", canSave: d.isReady, isChanged: d != PollDraft()) { try await desk.start(poll: d) } fields: {
            Text("Ask one question and let everyone choose. A poll cannot be changed after it starts.").type(.body).foregroundStyle(Color.muted)
            PlanField(name: "Question", limit: 200, text: $d.question).accessibilityIdentifier("poll-question")
            Text("Choices (2 to 8)").type(.headline)
            ForEach(d.options.indices, id: \.self) { i in
                HStack(spacing: Space.s) {
                    TextField(text: option(i)) { Text("Choice \(i + 1)") }.type(.body).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier("poll-option-\(i)")
                    if d.options.count > 2 { Button { withAnimation(Motion.quick) { _ = d.options.remove(at: i) } } label: { Image(systemName: "minus.circle.fill").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Remove choice \(i + 1)")) }
                }
            }
            if d.options.count < PollDraft.most { Button { withAnimation(Motion.quick) { d.options.append("") } } label: { Label("Add a choice", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("poll-add") }
            if d.hasTwins { Text("Two choices are the same. Change one of them.").type(.detail).foregroundStyle(Color.wrong) }
            VStack(spacing: Space.s) {
                Toggle(isOn: Binding { d.closes != nil } set: { d.closes = $0 ? Date.now.addingTimeInterval(86_400) : nil }) { Text("Closes by itself").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                if let c = Binding($d.closes) { DatePicker(selection: c, in: Date.now.addingTimeInterval(300)...) { Text("When").type(.body) }.environment(\.timeZone, model.zone) }
            }
            .card()
        }
    }
    /// A line that was just taken away may still be asked for once.
    private func option(_ i: Int) -> Binding<String> { Binding { d.options.indices.contains(i) ? d.options[i] : "" } set: { if d.options.indices.contains(i) { d.options[i] = String($0.prefix(120)) } } }
}
/// Under an open poll, for whoever runs the class.
struct ClosePollButton: View {
    let poll: Poll, desk: ClassDesk
    @Binding var say: Say
    @State private var asks = false
    var body: some View {
        Button { asks = true } label: { Text("Close poll").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("close-poll")
            .confirmationDialog(Text("Close this poll now?"), isPresented: $asks, titleVisibility: .visible) {
                Button("Close poll") { Task { do { try await desk.close(poll: poll.id) } catch { say(error) } } }
            } message: { Text("Nobody can choose any more, and everyone sees the votes.") }
    }
}

// MARK: People

/// Beside each classmate, for the class rep.
struct RepPersonMenu: View {
    let person: ClassMate, desk: ClassDesk
    @Binding var say: Say
    @State private var turns = false
    @State private var removes = false
    var body: some View {
        let name = person.name.alone, isRep = person.role == .rep
        Menu {
            Button(isRep ? "Remove as class rep" : "Make class rep", systemImage: isRep ? "person.badge.minus" : "person.badge.shield.checkmark") { turns = true }
            if !isRep { Button("Remove from class", systemImage: "person.fill.xmark", role: .destructive) { removes = true } }
        } label: { Image(systemName: "slider.horizontal.3").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("Manage \(name)")).accessibilityIdentifier("manage-\(person.id)")
            .confirmationDialog(isRep ? Text("Remove \(name) as class rep?") : Text("Make \(name) a class rep?"), isPresented: $turns, titleVisibility: .visible) {
                Button(isRep ? "Remove as class rep" : "Make class rep") { act("Role changed") { try await desk.set(rep: !isRep, person.id) } }
            } message: { if isRep { Text("They stay in the class as a member.") } else { Text("A class rep can do everything you can: invite, post notices, set the routine, take attendance and see everyone's record, let files through, remove people and posts, choose other class reps and close the class.") } }
            .confirmationDialog(Text("Remove \(name)?"), isPresented: $removes, titleVisibility: .visible) {
                Button("Remove from class", role: .destructive) { act("Removed from the class") { try await desk.remove(person: person.id) } }
            } message: { Text("They leave the class and cannot come back with its code.") }
    }
    private func act(_ done: LocalizedStringResource, _ work: @escaping () async throws -> Void) { Task { do { try await work(); say(done) } catch { say(error) } } }
}

// MARK: What was reported

struct ReportsPage: View {
    let desk: ClassDesk
    @State private var say = Say()
    @State private var busy: String?
    @State private var removes: ClassReport?
    var body: some View {
        SmallPage(title: "Reported", line: Text(desk.room.isCourse ? "Only you see this. You do not see who reported." : "Only class reps see this. You do not see who reported.")) {
            FetchedPart(part: desk.reported, again: desk.loadReports) { all in
                if all.isEmpty { EmptyCard(symbol: "checkmark.circle", words: "Nothing is reported now.") }
                ForEach(all) { card($0) }
            }
        }
        .refreshable { await desk.loadReports() }.task { await desk.loadReports() }.says(say)
        .confirmationDialog(Text("Remove it for everyone?"), isPresented: Binding { removes != nil } set: { if !$0 { removes = nil } }, titleVisibility: .visible, presenting: removes) { r in Button("Remove", role: .destructive) { settle(r, true) } } message: { r in Text(verbatim: r.title) }
    }
    private func card(_ r: ClassReport) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text(r.kind == .file ? "File" : r.kind == .question ? "Question" : "Answer").type(.caption).foregroundStyle(Color.brand)
            Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink)
            if !r.body.isEmpty { Text(verbatim: r.body).type(.body).foregroundStyle(Color.ink) }
            if let a = r.author { Text("Written or shared by \(Text(verbatim: a.alone))").type(.detail).foregroundStyle(Color.muted) }
            FlowRow(spacing: Space.s) { Text("Times reported: \(r.count)"); ForEach(r.reasons, id: \.self) { Text($0.words) } }.type(.detail, digits: true).foregroundStyle(Color.muted)
            if let q = r.question { NavigationLink { QuestionView(id: q, desk: desk) } label: { Text("Open the question").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("open-question") }
            else if r.file != nil { NavigationLink { ClassFilesPage(desk: desk) } label: { Text("Look at the files").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
            HStack(spacing: Space.s) {
                Button { settle(r, false) } label: { Text("Keep it") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("keep-\(r.id)")
                Button { removes = r } label: { Text("Remove") }.buttonStyle(MainButton(fill: .track, text: .wrong)).accessibilityIdentifier("drop-\(r.id)")
            }
            .disabled(busy != nil)
        }
        .card()
    }
    private func settle(_ r: ClassReport, _ out: Bool) { busy = r.id; Task { do { try await desk.settle(r, removes: out); say(out ? "Removed" : desk.room.isCourse ? "Kept in the course" : "Kept in the class") } catch { say(error) }; busy = nil } }
}
