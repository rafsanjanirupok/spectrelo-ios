import SpectreloCore
import SwiftUI

/// Everything for today in one list, in the website's order: what is late, then by the clock, then what has no time.
struct DayList: View {
    let study: StudyModel, day: DayModel
    @Environment(AppModel.self) private var model
    @State private var allLate = false
    @State private var adds = false
    @State private var plans = false
    @State private var changes: RemindersPage.Writing?
    @State private var trouble: SignInTrouble?
    /// A reminder for another day is not in this list: said here instead.
    @State private var set: Date?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            let tasks = day.shown?.day.tasks ?? []
            SectionTitle(title: HomeSection.today.name, trailing: tasks.isEmpty ? nil : Text("\(tasks.count(where: \.isDone)) of \(tasks.count) done"))
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let book = day.shown { list(book) } else if let t = day.trouble { TroubleCard(trouble: t) { Task { await day.load() } } } else { WaitingRows(count: 1) }
            if let set { Label { Text("Reminder set for \(Text(set, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()))") } icon: { Image(systemName: "checkmark.circle.fill") }.type(.detail).foregroundStyle(Color.right).transition(.opacity) }
            Button { adds = true } label: { Label("Add a task or a reminder", systemImage: "plus").type(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule) }
                .buttonStyle(PressStyle()).disabled(day.shown == nil).accessibilityIdentifier("add")
                .sheet(isPresented: $adds) { AddSheet(day: day) { at in withAnimation(Motion.settle) { set = DayClock(day.zone).date(at) == day.shown?.day.date ? nil : at } } }
                .task { await Knocks.shared.look() }
            if model.isDemo || (model.saved != nil && !day.isMadeUp) {
                Button { plans = true } label: { Label("Plan my day", systemImage: "sparkles").type(.headline).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.button).background(Color.card, in: .capsule) }
                    .buttonStyle(PressStyle()).disabled(day.shown == nil).accessibilityIdentifier("plan-day")
                    .sheet(isPresented: $plans) { PlanMyDaySheet(day: day) }
            }
        }
        .sheet(item: $changes) { ReminderSheet(draft: $0.draft) }
    }

    @ViewBuilder private func list(_ book: DayBook) -> some View {
        let rows = book.rows(in: day.zone, allLate: allLate)
        if model.isDemo, model.showsPins { // the student's own line: a made-up one never stands in a real account
            Label("Little by little, every day.", systemImage: "pin").type(.detail).foregroundStyle(Color.muted).accessibilityHint(Text("Your own line"))
        }
        if !book.missing.isEmpty { Label("Not everything of today could be loaded. Pull down to try again.", systemImage: "exclamationmark.triangle").type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("missing") }
        if rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.xs) { Text("Nothing planned for today").type(.headline).foregroundStyle(Color.ink); Text("Add a task, or simply start the timer.").type(.body).foregroundStyle(Color.muted) }.card().accessibilityElement(children: .combine).accessibilityIdentifier("free-day")
        } else {
            VStack(spacing: 0) {
                ForEach(rows) { r in
                    row(r, book.day.date)
                    if r.id != rows.last?.id { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
        if book.reminders.contains(where: { $0.due > .now }), Knocks.shared.status == .notDetermined {
            Button { Task { await Knocks.shared.ask(); day.show() } } label: { Label("Ring on this phone when a reminder is due", systemImage: "bell").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("ask-reminders")
        }
    }

    @ViewBuilder private func row(_ r: DayBook.Row, _ date: String) -> some View {
        switch r {
        case .task(let t, let late): TaskRow(task: t, session: day.session(t), isLate: late, tick: { study.tick(t.id, !t.isDone) }, start: study.running?.id == t.id ? nil : { study.start(day.session(t)) })
        case .event(let e): EventRow(event: e, at: e.start.flatMap { DayClock(day.zone).moment($0, on: date) })
        case .reminder(let n, let late):
            HStack(spacing: 0) {
                Button { day.tick(n, !day.isDone(n)) } label: {
                    TickRow(isDone: day.isDone(n), colour: .brand, title: n.title) { if late { Text("Late").foregroundStyle(Color.wrong) } else { Label { Text(n.due, format: .dateTime.hour().minute()) } icon: { Image(systemName: "bell") }.foregroundStyle(Color.muted) } }
                }
                .buttonStyle(.plain).accessibilityAddTraits(day.isDone(n) ? .isSelected : []).accessibilityIdentifier("reminder-\(n.id)")
                if !day.isDone(n) {
                    Menu {
                        Button("In 10 minutes") { later(n, .ten) }; Button("In 1 hour") { later(n, .hour) }; Button("Tomorrow at 9") { later(n, .tomorrow) }
                        Divider(); Button("Change", systemImage: "pencil") { changes = RemindersPage.Writing(draft: ReminderDraft(n)) }; Button("Delete", systemImage: "trash", role: .destructive) { trouble = nil; Task { do { try await day.delete(n) } catch { trouble = SignInTrouble(error, google: false) } } }
                    } label: { Image(systemName: "clock.arrow.circlepath").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .accessibilityLabel(Text("Remind me later")).padding(.trailing, Space.xs)
                }
            }
        case .more(let n): Button { withAnimation(Motion.settle) { allLate = true } } label: { Text("Show \(n) more late tasks").type(.detail).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
        }
    }
    private func later(_ r: Reminder, _ s: API.Snooze) { trouble = nil; Task { do { try await day.snooze(r.id, s) } catch { trouble = SignInTrouble(error, google: false) } } }
}

private struct TickRow<Under: View>: View {
    let isDone: Bool, colour: Color, title: String
    @ViewBuilder let under: Under
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title2)
                .symbolRenderingMode(.palette).foregroundStyle(isDone ? Color.night : Color.muted, colour).contentTransition(.symbolEffect(.replace))
            VStack(alignment: .leading, spacing: 0) { Text(verbatim: title).type(.headline).foregroundStyle(Color.ink); under.type(.detail, digits: true) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
        }
        .padding(.leading, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
    }
}

private struct TaskRow: View {
    let task: StudyTask, session: Session, isLate: Bool, tick: () -> Void, start: (() -> Void)?
    var body: some View {
        let s = session
        HStack(spacing: 0) {
            Button(action: tick) {
                TickRow(isDone: task.isDone, colour: s.subject.light, title: task.title) {
                    HStack(spacing: Space.s) {
                        if isLate { Text("Late").foregroundStyle(Color.wrong) }
                        if let c = task.course { Text(verbatim: c.name).foregroundStyle(s.subject.text).lineLimit(1) }
                        if let m = task.minutes { Text("\(m) min").foregroundStyle(Color.muted).fixedSize() }
                    }
                }
            }
            .buttonStyle(.plain).accessibilityAddTraits(task.isDone ? .isSelected : []).accessibilityIdentifier("task-\(task.id)")
            if task.leadsSomewhere { OpenStep(id: task.id, title: task.title) }
            if !task.isDone, let start {
                Button(action: start) { Image(systemName: "play.circle").font(.title2).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                    .buttonStyle(.plain).padding(.trailing, Space.s).accessibilityLabel(Text("Study this now")).accessibilityIdentifier("study-\(task.id)")
            }
        }
    }
}

/// A class, a deadline or an exam: nothing to tick, only when and where.
private struct EventRow: View {
    let event: DayEvent, at: Date?
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: ["lecture": "person.2", "live": "video", "deadline": "calendar.badge.exclamationmark", "exam": "pencil.and.list.clipboard"][event.kind.rawValue]!).font(.headline).foregroundStyle(Color.brand).frame(width: 28).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: event.title).type(.headline).foregroundStyle(Color.ink).strikethrough(event.isOff)
                HStack(spacing: Space.s) {
                    if event.isOff { Text("Not today").foregroundStyle(Color.wrong) } else if let at { Text(at, format: .dateTime.hour().minute()).fixedSize() }
                    if let p = event.place, !p.isEmpty { Text(verbatim: p).lineLimit(1) }
                }
                .type(.detail, digits: true).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
    }
}

private struct AddSheet: View {
    let day: DayModel, reminded: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var isBell = false
    @State private var title = ""
    @State private var minutes: Int? = 25
    @State private var subject: String?
    @State private var at = Date.now + 3600
    /// The same through every try, so a lost answer never makes two tasks.
    @State private var id = UUID().uuidString.lowercased()
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var writes: Bool
    private var words: String { title.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isBusy).accessibilityIdentifier("add-cancel") }
                Picker(selection: $isBell.animation(Motion.quick)) { Text("Task").tag(false); Text("Reminder").tag(true) } label: { Text("Task or reminder") }.pickerStyle(.segmented)
                TextField(text: $title, axis: .vertical) { isBell ? Text("Remind me of") : Text("What do you want to do?") }.type(.body).lineLimit(1...3).focused($writes).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner))
                    .onChange(of: title) { if title.count > 200 { title = String(title.prefix(200)) } }.accessibilityIdentifier("add-title")
                if isBell {
                    DatePicker(selection: $at, in: Date.now...) { Text("When").type(.body) }.environment(\.timeZone, day.zone)
                    if Knocks.shared.status == .denied { Text("Notifications are off for this app, so it will not ring. You can allow them in the phone's Settings.").type(.detail).foregroundStyle(Color.muted) }
                } else {
                    HStack { Text("How long").type(.body); Spacer(); Picker(selection: $minutes) { Text("Not sure").tag(Int?.none); ForEach([15, 25, 40, 60, 90, 120], id: \.self) { Text("\($0) min").tag(Int?.some($0)) } } label: { Text("How long") }.accessibilityIdentifier("add-minutes") }
                    if !day.subjects.isEmpty { HStack { Text("Subject").type(.body); Spacer(); Picker(selection: $subject) { Text("None").tag(String?.none); ForEach(day.subjects, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") } } }
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { isBell ? Text("Remind me") : Text("Add to today") } }.buttonStyle(MainButton()).disabled(isBusy || words.isEmpty).accessibilityIdentifier("add-save")
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || !words.isEmpty)
        .onAppear { writes = true }.task { await day.loadSubjects() }
    }
    private func save() {
        isBusy = true; trouble = nil
        Task {
            do {
                if isBell {
                    try await day.remind(words, at: at); reminded(at)
                    if Knocks.shared.status == .notDetermined { await Knocks.shared.ask(); day.show() } // the moment that explains why
                } else {
                    let date = day.book?.day.date ?? DayClock(day.zone).date(.now)
                    try await day.add(StudyTask(id: id, title: words, course: day.subjects.first { $0.id == subject }, minutes: minutes, dueDate: date))
                }
                dismiss()
            } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

// MARK: Notices

struct NoticeRows: View {
    let notices: [Notice]
    var body: some View {
        VStack(spacing: 0) {
            ForEach(notices) { n in
                NavigationLink(value: n) {
                    HStack(spacing: Space.m) {
                        Circle().fill(n.isRead ? .clear : Color.wrong).frame(width: 9, height: 9).accessibilityLabel(n.isRead ? Text(verbatim: "") : Text("New"))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: n.title).type(.headline).foregroundStyle(Color.ink)
                            HStack(spacing: Space.s) { if n.isUrgent { Text("Urgent").foregroundStyle(Color.wrong) }; Text(verbatim: n.home).lineLimit(1); if let at = n.at { Text(at, format: .relative(presentation: .named)).fixedSize() } }.type(.detail).foregroundStyle(Color.muted)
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

struct NoticesView: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let day = model.day, all = day.notices ?? []
        SmallPage(title: "Notices", line: Text("\(all.count { !$0.isRead }) new")) {
            if day.isMadeUp, !model.isDemo { SampleNote() }
            if !all.isEmpty { NoticeRows(notices: all) } else if day.notices != nil { Text("No notices yet. What your classes and courses announce stands here.").type(.body).foregroundStyle(Color.muted).card() }
            else if let t = day.noticeTrouble { TroubleCard(trouble: t) { Task { await day.load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 200) }
        }
        .refreshable { await day.load() }
    }
}

struct NoticeView: View {
    let notice: Notice
    @Environment(AppModel.self) private var model
    @State private var whole: Notice?
    @State private var trouble: SignInTrouble?
    @State private var isBusy = false
    var body: some View {
        let n = whole ?? notice, now = model.day.notices?.first { $0.id == notice.id } ?? n
        SmallPage(title: TypeStyle.own(n.title), line: Text(verbatim: [n.home, n.author].compactMap { $0 }.joined(separator: " · "))) {
            if let d = n.deadline { Label { Text("Until \(Text(d, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute()))") } icon: { Image(systemName: "calendar") }.type(.headline).foregroundStyle(Color.ink) }
            if let w = whole { Text(verbatim: w.body ?? w.excerpt ?? "").type(.body).foregroundStyle(Color.ink).textSelection(.enabled) } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 120) }
            if n.asksAnswer, whole != nil {
                if now.isAnswered { Label("You answered that you have read it", systemImage: "checkmark.circle.fill").type(.headline).foregroundStyle(Color.right) } else {
                    Button { answer() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("I have read this") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("answer")
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                }
            }
        }
        .task { await load() }
    }
    private func load() async { trouble = nil; do { whole = try await model.day.open(notice) } catch { trouble = SignInTrouble(error, google: false) } }
    private func answer() { isBusy = true; trouble = nil; Task { do { try await model.day.answer(notice) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}
