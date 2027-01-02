import SpectreloCore
import SwiftUI

/// The pages inside a class.
enum ClassPart: String, Hashable, Identifiable {
    case notices, polls, routine, people, questions, files, chapters, attendance, groups
    /// Only a course has these.
    case exams, live
    /// Only for the class rep.
    case reports
    var id: String { rawValue }
    init?(screen: String?) { switch screen { case "class-question": self = .questions; case "class-group": self = .groups; case let s? where s.hasPrefix("class-"): self.init(rawValue: String(s.dropFirst(6))); default: return nil } }
}

/// One class: what is next, what is new, and the way to everything else.
struct ClassView: View {
    let desk: ClassDesk
    var first: ClassPart?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var part: ClassPart?
    @State private var notice: ClassNotice?
    @State private var say = Say()
    @State private var leaves = false
    @State private var reports = false
    @State private var edits = false
    @State private var closes = false
    @State private var began = false

    var body: some View {
        let room = desk.room, notices = desk.notices.value ?? [], new = notices.count { !$0.isRead }, open = (desk.polls.value ?? []).filter { !$0.isClosed && $0.hidden == nil }
        SmallPage(title: TypeStyle.own(room.name), line: room.line.isEmpty ? Text("People: \(room.people ?? 1)") : Text(verbatim: room.line)) {
            if desk.isNew { welcome }
            if room.isRep { RepPart(desk: desk, open: { part = $0 }, say: $say) }
            NextHour(hours: desk.hours.value ?? []) { part = .routine }
            SectionTitle(title: "Notices", trailing: new > 0 ? Text("\(new) new") : nil, isFirst: true)
            FetchedPart(part: desk.notices, again: desk.loadNotices) { all in
                if all.isEmpty { EmptyCard(symbol: "bell", words: "No notices yet. When your class rep posts one, it appears here.") } else {
                    ClassNoticeRows(notices: Array(all.prefix(3))) { notice = $0 }
                    if all.count > 3 { Button { part = .notices } label: { Text("All notices") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("all-notices") }
                }
            }
            if !open.isEmpty { SectionTitle(title: "Polls"); ForEach(open) { PollCard(poll: $0, desk: desk, say: $say) } }
            SectionTitle(title: "In this class")
            VStack(spacing: 0) {
                row(.routine, "calendar", .physics, "Routine", Text("The next two weeks, day by day")); RowLine(inset: 72)
                if room.hasTalk { row(.questions, "bubble.left.and.bubble.right.fill", .chemistry, "Questions and answers", Text("Ask your classmates")); RowLine(inset: 72) }
                row(.files, "folder.fill", .ict, "Files", Text("What the class shares")); RowLine(inset: 72)
                if room.hasGroups { row(.groups, "person.3.fill", .bangla, "Study groups", Text("Study with a few classmates")); RowLine(inset: 72) }
                row(.chapters, "list.number", .maths, "Chapter lists", Text("Take over the chapters of a subject")); RowLine(inset: 72)
                if room.hasAttendance { row(.attendance, "checkmark.seal.fill", .biology, "Attendance", Text("Only your own")); RowLine(inset: 72) }
                if room.hasTalk { row(.polls, "chart.bar.fill", .english, "Polls", Text("Open and closed")); RowLine(inset: 72) }
                row(.people, "person.2.fill", .biology, "People", room.people.map { Text($0, format: .number) } ?? Text("Your classmates"))
            }
            .buttonStyle(.plain).rows()
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    if room.isRep { Button("Class details", systemImage: "pencil") { edits = true }.accessibilityIdentifier("class-details") } else { Button("Report this class", systemImage: "exclamationmark.bubble") { reports = true } }
                    Button("Leave class", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { leaves = true }
                    if room.isRep { Button("Close class", systemImage: "archivebox", role: .destructive) { closes = true }.accessibilityIdentifier("close-class") }
                } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("class-more")
            }
        }
        .confirmationDialog(Text("Leave this class?"), isPresented: $leaves, titleVisibility: .visible) { Button("Leave class", role: .destructive) { leave() } } message: { Text("You can join again later with the class code.") }
        .confirmationDialog(Text("What is wrong with it?"), isPresented: $reports, titleVisibility: .visible) {
            ForEach(ReportReason.allCases, id: \.self) { r in Button { Task { do { try await desk.report(.room, r); say("Thank you. We look at it.") } catch { say(error) } } } label: { Text(r.words) } }
        }
        .confirmationDialog(Text("Close this class for everyone?"), isPresented: $closes, titleVisibility: .visible) { Button("Close class", role: .destructive) { Task { do { try await model.classes.close(desk.room); dismiss() } catch { say(error) } } } } message: { Text("Nobody can open it any more.") }
        .sheet(isPresented: $edits) { ClassDetailsSheet(desk: desk) }
        .navigationDestination(item: $part) { page($0) }
        .navigationDestination(item: $notice) { ClassNoticeView(id: $0.id, desk: desk) }
        .refreshable { await desk.start(); if room.isRep { await desk.loadRoom() } }
        .task {
            await desk.start(); if desk.room.isRep { await desk.loadRoom() }
            if !began { began = true; if UserDefaults.standard.string(forKey: "screen") == "class-notice", first == nil, model.isDemo { notice = desk.notices.value?.first } else { part = first } }
        }
        .says(say)
    }
    @ViewBuilder private func page(_ p: ClassPart) -> some View {
        switch p { case .notices: ClassNoticesPage(desk: desk); case .polls: PollsPage(desk: desk); case .routine: RoutinePage(desk: desk); case .people: PeoplePage(desk: desk)
        case .questions: QuestionsPage(desk: desk); case .files: ClassFilesPage(desk: desk); case .chapters: ChapterListsPage(desk: desk); case .attendance: AttendancePage(desk: desk); case .groups: GroupsPage(desk: desk); case .reports: ReportsPage(desk: desk); case .exams, .live: EmptyView() }
    }
    private func row(_ p: ClassPart, _ symbol: String, _ colour: Subject, _ title: LocalizedStringResource, _ line: Text) -> some View {
        Button { part = p } label: { LinkRow(symbol: symbol, subject: colour, title: title) { line } }.accessibilityIdentifier("open-\(p.rawValue)")
    }
    private var welcome: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            HStack(alignment: .top) {
                Text("Welcome, you are in").type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
                Button { withAnimation(Motion.settle) { desk.isNew = false } } label: { Image(systemName: "xmark").font(.headline).foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.accessibilityLabel(Text("Close")).accessibilityIdentifier("welcome-close")
            }
            Text("Your classmates see your name in the list now. Read the notices first, then look at the routine.").type(.body).foregroundStyle(Color.muted)
            Button { part = .people } label: { Text("See who is here") }.buttonStyle(MainButton()).accessibilityIdentifier("who")
        }
        .card().transition(.opacity)
    }
    private func leave() { Task { do { try await model.classes.leave(desk.room); dismiss() } catch { say(error) } } }
}

/// The hour that comes next, or that goes on now.
private struct NextHour: View {
    let hours: [ClassHour], open: () -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        TimelineView(.everyMinute) { t in
            let clock = DayClock(model.zone), today = clock.date(t.date), now = clock.time(t.date)
            if let h = ClassHour.next(in: hours, today: today, now: now) {
                let isNow = h.day == today && (h.starts ?? "99") <= now
                Button(action: open) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text(isNow ? "Class now" : "Next class").type(.detail).foregroundStyle(isNow ? Color.brand : .muted)
                        Text(verbatim: h.title).type(.heading).foregroundStyle(Color.ink)
                        if let s = clock.moment(h.starts ?? "00:00", on: h.day) { Text(s, format: h.starts == nil ? .dateTime.weekday(.wide).day().month().in(model.zone) : .dateTime.weekday(.wide).day().month().hour().minute().in(model.zone)).type(.detail, digits: true).foregroundStyle(Color.muted) }
                        if let r = h.room { RoomText(room: r).type(.detail).foregroundStyle(Color.muted) }
                    }
                    .multilineTextAlignment(.leading).card().accessibilityElement(children: .combine)
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("next-hour")
            }
        }
    }
}

/// "204" gets the word in front of it; "Lab 2" stays as it was typed.
struct RoomText: View {
    let room: String
    var body: some View { if room.wholeMatch(of: /\p{L}{0,2}[-\s]?\p{Nd}[\p{L}\p{Nd}.\-]{0,5}/) != nil { Text("Room \(Text(verbatim: room.alone))") } else { Text(verbatim: room) } }
}

// MARK: Notices

extension ClassNotice.Kind { var words: LocalizedStringResource { switch self { case .class: "Class"; case .exam: "Exam"; case .assignment: "Assignment"; case .fee: "Fee"; case .event: "Event"; case .other: "Other" } } }

struct ClassNoticeRows: View {
    let notices: [ClassNotice]
    var reach: [String: NoticeReach] = [:]
    let open: (ClassNotice) -> Void
    var body: some View {
        VStack(spacing: 0) {
            ForEach(notices) { n in
                Button { open(n) } label: {
                    HStack(spacing: Space.m) {
                        Circle().fill(n.isRead ? .clear : Color.wrong).frame(width: 9, height: 9).accessibilityLabel(n.isRead ? Text(verbatim: "") : Text("New"))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: n.title).type(.headline).foregroundStyle(Color.ink)
                            HStack(spacing: Space.s) {
                                if n.level == .urgent { Text("Urgent").foregroundStyle(Color.wrong) } else if n.level == .pinned { Label("Pinned", systemImage: "pin.fill").labelStyle(.titleOnly) }
                                Text(n.kind.words); if let at = n.at { Text(at, format: .relative(presentation: .named)) }
                            }
                            .type(.detail).foregroundStyle(Color.muted)
                            if let r = reach[n.id], r.people > 0 { Label { Text("Read by \(r.reads) of \(r.people)") } icon: { Image(systemName: "eye") }.type(.detail, digits: true).foregroundStyle(Color.muted).contentTransition(.numericText()) }
                            if n.asksAnswer, !n.isAnswered, !n.isMine { Text("Asks for your answer").type(.detail).foregroundStyle(Color.brand) }
                        }
                        .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
                }
                .buttonStyle(.plain).accessibilityIdentifier("notice-\(n.id)")
                if n.id != notices.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

struct ClassNoticesPage: View {
    let desk: ClassDesk
    @State private var opened: ClassNotice?
    @State private var kind: ClassNotice.Kind?
    @State private var words = ""
    @State private var writes = false
    var body: some View {
        SmallPage(title: "Notices", line: Text(verbatim: desk.room.name)) {
            if desk.room.mayPost { Button { writes = true } label: { Label("Post a notice", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("post-notice") }
            FetchedPart(part: desk.notices, again: desk.loadNotices) { all in
                let kinds = ClassNotice.Kind.allCases.filter { k in all.contains { $0.kind == k } }, w = words.trimmingCharacters(in: .whitespaces), shown = all.filter { n in (kind == nil || n.kind == kind) && (w.isEmpty || [n.title, n.body ?? n.excerpt ?? ""].contains { $0.localizedStandardContains(w) }) }
                if all.count > 5 || !words.isEmpty { FindField(text: $words, name: "Search in the notices") }
                if kinds.count > 1 { FlowRow(spacing: Space.s) { Choice(text: Text("All"), isOn: kind == nil) { kind = nil }; ForEach(kinds, id: \.self) { k in Choice(text: Text(k.words), isOn: kind == k) { kind = k } } } }
                if shown.isEmpty, !w.isEmpty { EmptyCard(symbol: "magnifyingglass", words: "No notice has these words.") } else if shown.isEmpty { EmptyCard(symbol: "bell", words: desk.room.isCourse ? desk.room.mayPost ? "No notices yet. What you post, your students see here." : "No notices yet. When your tutor posts one, it appears here." : "No notices yet. When your class rep posts one, it appears here.") } else { ClassNoticeRows(notices: shown, reach: desk.reach) { opened = $0 } }
            }
        }
        .navigationDestination(item: $opened) { ClassNoticeView(id: $0.id, desk: desk) }
        .sheet(isPresented: $writes) { NoticeSheet(desk: desk) }
        .refreshable { await desk.loadNotices(); await desk.loadReach() }
        .task { await desk.loadReach() }
    }
}

struct ClassNoticeView: View {
    let id: String, desk: ClassDesk
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var trouble: SignInTrouble?
    @State private var isBusy = false
    @State private var say = Say()
    var body: some View {
        let day = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).hour().minute().in(model.zone)
        if let n = desk.notices.value?.first(where: { $0.id == id }) {
            SmallPage(title: TypeStyle.own(n.title), line: Text(verbatim: [String(localized: n.kind.words), n.author?.alone].compactMap { $0 }.joined(separator: " · "))) {
                if n.level == .urgent { Label("Urgent", systemImage: "exclamationmark.circle.fill").type(.headline).foregroundStyle(Color.wrong) }
                if let d = n.deadline { Label { Text("Until \(Text(d, format: day))") } icon: { Image(systemName: "calendar") }.type(.headline).foregroundStyle(Color.ink) }
                if let l = n.liveAt { Label { if n.isLiveOff { Text("This live class was cancelled") } else { Text("Live class: \(Text(l, format: day))") } } icon: { Image(systemName: "video") }.type(.headline).foregroundStyle(Color.ink) }
                if let b = n.body ?? n.excerpt { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading) }
                if n.body == nil, trouble == nil { ProgressView().frame(maxWidth: .infinity) }
                if let trouble { TroubleCard(trouble: trouble) { Task { await open() } } }
                if n.asksAnswer, !n.isMine, !desk.room.isRep {
                    if n.isAnswered { Label("You answered that you have read it", systemImage: "checkmark.circle.fill").type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("answered") } else {
                        Text(desk.room.isCourse ? "Your tutor asked everyone to confirm they have seen this." : "Your class rep asked everyone to confirm they have seen this.").type(.detail).foregroundStyle(Color.muted)
                        Button { answer() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("I have read this") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("answer")
                    }
                }
                if desk.room.mayPost { RepNoticePart(notice: n, desk: desk) }
                if let at = n.at { Text("Posted \(Text(at, format: day))").type(.caption, digits: true).foregroundStyle(Color.muted) }
                if !n.versions.isEmpty {
                    DisclosureGroup {
                        ForEach(Array(n.versions.enumerated()), id: \.offset) { _, v in
                            VStack(alignment: .leading, spacing: Space.xs) {
                                if let at = v.at { Text("Until \(Text(at, format: day))").type(.caption, digits: true).foregroundStyle(Color.muted) }
                                Text(verbatim: v.title).type(.headline).foregroundStyle(Color.ink); Text(verbatim: v.body).type(.body).foregroundStyle(Color.muted)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading).padding(.top, Space.s)
                        }
                    } label: { Text("Earlier wording").type(.headline).foregroundStyle(Color.ink).frame(minHeight: Size.tap) }.card(Space.m)
                }
            }
            .toolbar { if desk.room.isRep || desk.room.helps && n.isMine { ToolbarItem(placement: .topBarTrailing) { RepNoticeMenu(notice: n, desk: desk, say: $say) { dismiss() } } } else if !n.isMine { ToolbarItem(placement: .topBarTrailing) { ThingMenu(thing: .notice(id), name: nil, isMine: false, desk: desk, say: $say) } } }
            .task { if n.body == nil || !n.isRead { await open() } }.says(say)
        } else { SmallPage(title: "Notices", line: Text(verbatim: "")) { EmptyCard(symbol: "bell", words: "This notice is no longer here.") } }
    }
    private func open() async {
        trouble = nil
        do { try await desk.read(id); if !model.classes.isMadeUp { await model.day.load() } } catch { trouble = SignInTrouble(error, google: false) } // the bell on Today counts it too
    }
    private func answer() { isBusy = true; Task { do { try await desk.answer(id); say("Your answer is saved") } catch { say(error) }; isBusy = false } }
}

// MARK: Polls

struct PollCard: View {
    let poll: Poll, desk: ClassDesk
    @Binding var say: Say
    @Environment(AppModel.self) private var model
    @State private var busy: String?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            if let h = poll.hidden { HiddenLine(id: h, name: poll.author, desk: desk, say: $say) } else {
                HStack(alignment: .top, spacing: 0) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: poll.question).type(.headline).foregroundStyle(Color.ink)
                        Text(verbatim: poll.author ?? "—").type(.detail).foregroundStyle(Color.muted)
                    }
                    Spacer(minLength: 0)
                    ThingMenu(thing: .poll(poll.id), name: poll.author, isMine: poll.isMine, desk: desk, say: $say, removal: "Remove this poll?", remove: only(poll.mayManage) { try await desk.remove(poll: poll.id) })
                }
                ForEach(poll.options) { o in
                    if poll.isClosed { line(o) } else {
                        Button { vote(o) } label: { line(o) }.buttonStyle(PressStyle()).disabled(busy != nil).accessibilityAddTraits(poll.mine == o.id ? .isSelected : []).accessibilityIdentifier("option-\(o.id)")
                    }
                }
                Group {
                    if let t = poll.total { Text("Votes in all: \(t)") } else { Text("You see the votes after you choose. Your name is not shown with your choice.") }
                    if poll.isClosed { Text("This poll is closed.") } else if let c = poll.closes { Text("Closes \(Text(c, format: .dateTime.weekday(.wide).day().month().hour().minute().in(model.zone)))") }
                }
                .type(.caption, digits: true).foregroundStyle(Color.muted)
                if poll.mayManage, !poll.isClosed { ClosePollButton(poll: poll, desk: desk, say: $say) }
            }
        }
        .card(Space.m).accessibilityElement(children: .contain).accessibilityIdentifier("poll-\(poll.id)")
    }
    private func line(_ o: Poll.Option) -> some View {
        let isMine = poll.mine == o.id
        return HStack(spacing: Space.s) {
            Image(systemName: isMine ? "checkmark.circle.fill" : "circle").foregroundStyle(isMine ? Color.brand : .muted).opacity(poll.isClosed && !isMine ? 0 : 1).accessibilityHidden(true)
            Text(verbatim: o.label).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            if busy == o.id { ProgressView() } else if let v = o.votes { Text(v, format: .number).type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityLabel(Text("Votes: \(v)")) }
        }
        .padding(.horizontal, Space.m).padding(.vertical, Space.s).frame(minHeight: Size.tap)
        .background(alignment: .leading) { if let part = poll.part(o) { GeometryReader { b in Rectangle().fill(Color.brand.opacity(0.18)).frame(width: b.size.width * part) } } }
        .background(Color.track).clipShape(.rect(cornerRadius: Size.inner)).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private func vote(_ o: Poll.Option) {
        guard poll.mine != o.id else { return }
        busy = o.id
        Task { do { try await desk.vote(o.id, in: poll.id); say("Your choice is saved") } catch { say(error); if case APIError.refused(422, _) = error { await desk.loadPolls() } }; busy = nil }
    }
}

struct PollsPage: View {
    let desk: ClassDesk
    @State private var say = Say()
    @State private var writes = false
    var body: some View {
        SmallPage(title: "Polls", line: Text("You can change your choice until the poll closes.")) {
            if desk.room.isRep { Button { writes = true } label: { Label("Start a poll", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("new-poll") }
            FetchedPart(part: desk.polls, again: desk.loadPolls) { all in
                let closed = all.filter(\.isClosed)
                if all.isEmpty { EmptyCard(symbol: "chart.bar", words: desk.room.isCourse ? "No polls yet. When your tutor asks something, you choose here." : "No polls yet. When your class rep asks something, you choose here.") }
                ForEach(all.filter { !$0.isClosed }) { PollCard(poll: $0, desk: desk, say: $say) }
                if !closed.isEmpty { SectionTitle(title: "Closed polls"); ForEach(closed) { PollCard(poll: $0, desk: desk, say: $say) } }
            }
        }
        .sheet(isPresented: $writes) { PollSheet(desk: desk) }
        .refreshable { await desk.loadPolls() }.says(say)
    }
}

// MARK: Routine and people

struct RoutinePage: View {
    let desk: ClassDesk
    @Environment(AppModel.self) private var model
    @State private var say = Say()
    @State private var adds = false
    var body: some View {
        let clock = DayClock(model.zone)
        SmallPage(title: "Routine", line: Text("The next two weeks, day by day")) {
            if desk.room.isRep {
                NavigationLink { SlotsPage(desk: desk) } label: { LinkRow(symbol: "calendar.badge.clock", subject: .physics, title: "Weekly timetable") { Text("Add, change and remove the classes of the week") } }.buttonStyle(.plain).rows().accessibilityIdentifier("weekly")
                Button { adds = true } label: { Label("Add an extra class", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-extra")
            }
            FetchedPart(part: desk.hours, again: desk.loadHours) { all in
                if all.isEmpty { EmptyCard(symbol: "calendar", words: "No routine yet. When your class rep adds one, it appears here.") }
                ForEach(ClassHour.byDay(all), id: \.day) { d in
                    HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                        if d.day == clock.date(.now) { Text("Today").type(.heading).foregroundStyle(Color.ink) } else if d.day == clock.date(.now + 86400) { Text("Tomorrow").type(.heading).foregroundStyle(Color.ink) }
                        if let m = clock.moment("12:00", on: d.day) { Text(m, format: .dateTime.weekday(.wide).day().month(.wide).in(model.zone)).type(.headline, digits: true).foregroundStyle(Color.muted) }
                    }
                    .padding(.top, Space.s).accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
                    ForEach(d.hours) { h in HourCard(hour: h, clock: clock, desk: desk.room.isRep ? desk : nil, say: $say) }
                }
            }
        }
        .sheet(isPresented: $adds) { RoutineChangeSheet(change: RoutineChange(extra: clock.date(.now)), desk: desk) }
        .refreshable { await desk.loadHours() }.says(say)
    }
}

private struct HourCard: View {
    let hour: ClassHour, clock: DayClock
    /// For the class rep: the hour can be moved, cancelled and put back.
    var desk: ClassDesk?
    @Binding var say: Say
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    var body: some View {
        let h = hour
        VStack(alignment: .leading, spacing: Space.xs) {
            FlowRow(spacing: Space.s) {
                if let s = time(h.starts) { if let e = time(h.ends) { Text("\(s) to \(e)").type(.detail, digits: true).strikethrough(h.isOff).foregroundStyle(Color.ink) } else { s.type(.detail, digits: true).foregroundStyle(Color.ink) } }
                if let w = badge { Text(w).type(.caption).foregroundStyle(h.isOff ? Color.wrong : .brand) }
            }
            HStack(alignment: .top, spacing: 0) {
                Text(verbatim: h.title).type(.headline).strikethrough(h.isOff).foregroundStyle(h.isOff ? Color.muted : .ink)
                if let desk, h.slot != nil || h.change != nil { Spacer(minLength: 0); RepHourMenu(hour: h, desk: desk, say: $say) }
            }
            if let t = h.teacher { Text(verbatim: t).type(.detail).foregroundStyle(Color.muted) }
            if let r = h.room { RoomText(room: r).type(.detail).foregroundStyle(Color.muted) }
            if let to = h.to { Text("Moved to \(spot(to))").type(.detail, digits: true).foregroundStyle(Color.brand) }
            if let f = h.from { Text("Moved from \(spot(f))").type(.detail, digits: true).foregroundStyle(Color.muted) }
            if let n = h.note { Text(verbatim: n).type(.detail).foregroundStyle(Color.ink) }
            if let l = h.link, !h.isOff { Button { openURL(l) } label: { Label { LeavesFor(l.host()) } icon: { Image(systemName: "arrow.up.forward.square") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) } }
        }
        .card(Space.m).accessibilityElement(children: h.link == nil && desk == nil ? .combine : .contain).accessibilityIdentifier("hour-\(h.id)")
    }
    private func time(_ t: String?) -> Text? { t.flatMap { clock.moment($0, on: hour.day) }.map { Text($0, format: .dateTime.hour().minute().in(model.zone)) } }
    private func spot(_ s: ClassHour.Spot) -> Text {
        let f = Date.FormatStyle.dateTime.weekday(.wide).day().month(.wide).in(model.zone)
        return clock.moment(s.starts ?? "12:00", on: s.day).map { Text($0, format: s.starts == nil ? f : f.hour().minute()) } ?? Text(verbatim: s.day)
    }
    private var badge: LocalizedStringResource? { switch hour.state { case .normal: nil; case .cancelled: "Cancelled"; case .moved_away: "Moved"; case .moved_here: "Moved here"; case .extra: "Extra class" } }
}

struct PeoplePage: View {
    let desk: ClassDesk
    @State private var say = Say()
    @State private var text = ""
    var body: some View {
        SmallPage(title: "People", line: Text(verbatim: desk.room.name)) {
            if desk.room.isRep { InviteCard(desk: desk, say: $say) }
            FetchedPart(part: desk.people, again: desk.loadPeople) { all in
                let shown = text.isEmpty ? all : all.filter { $0.name.localizedStandardContains(text) }
                if all.count > 12 { TextField(text: $text) { Text("Find a classmate") }.type(.body).autocorrectionDisabled().padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.card, in: .capsule).wholeBox().accessibilityIdentifier("find-person") }
                if shown.isEmpty { EmptyCard(symbol: "person", words: "No one by that name.") } else {
                    LazyVStack(spacing: 0) {
                        ForEach(shown) { m in
                            HStack(spacing: Space.m) {
                                NameMark(name: m.name)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: m.name).type(.headline).foregroundStyle(Color.ink)
                                    if m.isMe { Text("You").type(.detail).foregroundStyle(Color.muted) } else if m.hidden != nil { Text("Hidden").type(.detail).foregroundStyle(Color.muted) } else if m.role != .member { Text(m.role == .rep ? "Class rep" : "Assistant").type(.detail).foregroundStyle(Color.brand) }
                                }
                                Spacer(minLength: 0)
                                if let h = m.hidden {
                                    Button { Task { do { try await desk.classes.unhide(h); say("You see what they write again.") } catch { say(error) } } } label: { Text("Stop hiding").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }.accessibilityLabel(Text("Stop hiding \(Text(verbatim: m.name.alone))")).accessibilityIdentifier("unhide")
                                } else { if desk.room.isRep, !m.isMe { RepPersonMenu(person: m, desk: desk, say: $say) }; ThingMenu(thing: .person(m.id), name: m.name, isMine: m.isMe, desk: desk, say: $say) }
                            }
                            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .contain).accessibilityIdentifier("person-\(m.id)")
                            if m.id != shown.last?.id { RowLine(inset: 72) }
                        }
                    }
                    .rows()
                }
            }
        }
        .refreshable { await desk.loadPeople() }.task { await desk.loadPeople() }.says(say)
    }
}
