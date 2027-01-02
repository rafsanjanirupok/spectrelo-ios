import SpectreloCore
import SwiftUI

// A tutor's live classes: planned, moved, called off, and afterwards joined to their recording.

struct TaughtLivePage: View {
    let desk: ClassDesk
    private struct Edited: Identifiable { let id: String, live: TaughtLive? }
    @State private var edits: Edited?
    @State private var cancels: TaughtLive?
    @State private var records: TaughtLive?
    @State private var opened: TaughtLessonsPage.Opened?
    /// Recordings that are saved as a lesson but not joined to their class yet: trying again must not make a second lesson.
    @State private var loose: [String: String] = [:]
    @State private var say = Say()
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    var body: some View {
        SmallPage(title: "Live classes", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: desk.live, again: desk.loadLive) { all in
                Button { edits = Edited(id: "new", live: nil) } label: { Label("Plan a live class", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("plan-live")
                if all.isEmpty { EmptyCard(symbol: "video", words: "No live classes yet. Plan one, and your students get a Join button at the right time.") } else { list(all) }
            }
        }
        .navigationDestination(item: $opened) { TaughtLessonPage(desk: desk, id: $0.id) }
        .sheet(item: $edits) { e in LiveSheet(desk: desk, live: e.live) { if e.live == nil { say("Planned. The course was told.") } else { say("Saved") } } }
        .sheet(item: $records) { l in sheet(for: l) }
        .confirmationDialog(Text("Cancel this live class?"), isPresented: isCancelling, titleVisibility: .visible, presenting: cancels) { l in
            Button("Cancel the live class", role: .destructive) { cancel(l) }
            Button("Keep it", role: .cancel) {}
        } message: { _ in Text("Students are told it will not take place. This cannot be undone.") }
        .refreshable { await desk.loadLive() }.says(say).accessibilityIdentifier("taught-live")
        .task { await desk.loadLive(); if desk.lessons.value == nil { await desk.loadLessons() } }
    }
    private var isCancelling: Binding<Bool> { Binding { cancels != nil } set: { if !$0 { cancels = nil } } }
    private func cancel(_ l: TaughtLive) { Task { do { try await desk.cancel(live: l.id) } catch { say(error) } } }
    private func sheet(for l: TaughtLive) -> some View {
        var joins: ((TaughtLesson) async throws -> Void)?
        if l.recording == nil { joins = { try await link($0, l.id) } }
        return LessonSheet(desk: desk, lesson: nil, begins: recording(of: l), created: joins) { finish($0, l) }
    }
    private func list(_ all: [TaughtLive]) -> some View {
        TimelineView(.everyMinute) { t in
            let soon = all.filter { $0.live.ends > t.date && $0.live.state(at: t.date) != .ended }.sorted { $0.live.starts < $1.live.starts }
            let past = all.filter { l in !soon.contains(l) }.sorted { $0.live.starts > $1.live.starts }
            VStack(alignment: .leading, spacing: Space.m) {
                if !soon.isEmpty { SectionTitle(title: "Coming up"); ForEach(soon) { card($0, t.date) } }
                if !past.isEmpty { SectionTitle(title: "Earlier"); ForEach(past) { card($0, t.date) } }
                Text("Times are those of your account: \(Text(verbatim: (model.zone.localizedName(for: .generic, locale: locale) ?? model.zone.identifier).alone))").type(.caption).foregroundStyle(Color.muted)
            }
        }
    }
    private func card(_ l: TaughtLive, _ now: Date) -> some View {
        let s = l.live.state(at: now)
        return VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(verbatim: l.live.title).type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                if s == .live { Text("Live now").type(.caption).foregroundStyle(Color.wrong) } else if s == .cancelled { Text("Cancelled").type(.caption).foregroundStyle(Color.muted) }
            }
            Text("\(Text(l.live.starts, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute().in(model.zone))), \(l.live.minutes) min").type(.detail, digits: true).strikethrough(s == .cancelled).foregroundStyle(Color.muted)
            if l.isOpenToChange(at: now) { (l.live.isOurRoom ? Text("In the live room of Spectrelo") : Text("In your own meeting on \(Text(verbatim: (l.live.host ?? "").alone))")).type(.detail).foregroundStyle(Color.muted) }
            if let n = l.live.note { Text(verbatim: n).type(.body).foregroundStyle(Color.ink) }
            if s == .taken_down { Text("Spectrelo has taken this live class down.").type(.detail).foregroundStyle(Color.wrong); if let r = l.reason { Text(verbatim: r).type(.body).foregroundStyle(Color.ink) } }
            if s == .live || s == .open { JoinLive(id: l.id, course: desk.room.id, courseName: desk.room.name) }
            else if s == .scheduled, let o = l.live.joinOpens { Text("You can join from \(Text(o, format: .dateTime.hour().minute().in(model.zone)))").type(.detail, digits: true).foregroundStyle(Color.muted) }
            if s == .ended { film(l) }
            if l.isOpenToChange(at: now) {
                HStack(spacing: Space.s) {
                    small("Edit", "pencil", "edit-\(l.id)") { edits = Edited(id: l.id, live: l) }
                    small("Cancel class", "xmark", "cancel-\(l.id)") { cancels = l }
                }
            }
        }
        .card(Space.m).accessibilityElement(children: .contain).accessibilityIdentifier("taught-live-\(l.id)")
    }
    private func small(_ name: LocalizedStringResource, _ symbol: String, _ id: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label { Text(name) } icon: { Image(systemName: symbol) } }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier(id)
    }

    // MARK: The recording
    @ViewBuilder private func film(_ l: TaughtLive) -> some View {
        if let r = l.recording {
            Button { opened = .init(id: r.lesson) } label: { Label { Text("Recording: \(Text(verbatim: r.title.alone))") } icon: { Image(systemName: "play.rectangle") }.type(.body).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("film-\(l.id)")
            small("Replace the recording", "arrow.triangle.2.circlepath", "record-\(l.id)") { records = l }
        } else if let d = l.draft { small("Finish adding the recording", "square.and.arrow.up", "record-\(l.id)") { opened = .init(id: d.lesson) } }
        else if let lesson = loose[l.id] { small("Join the recording to this class", "link", "record-\(l.id)") { join(lesson, l.id) } }
        else { small("Add the recording", "plus", "record-\(l.id)") { records = l } }
    }
    /// The lesson is named in the language the tutor reads the app in, as on the website.
    private func recording(of l: TaughtLive) -> LessonDraft {
        var name: LocalizedStringResource = "Recording: \(l.live.title)"; name.locale = locale
        var d = LessonDraft(); d.title = String(String(localized: name).prefix(160)); d.kind = .upload; d.publishes = true; return d
    }
    /// A first recording is joined as soon as its lesson stands, before the video goes up. A new one takes the old one's place only when it is out, so students keep what they have.
    private func link(_ lesson: TaughtLesson, _ live: String) async throws { loose[live] = lesson.id; try await desk.set(recording: lesson.id, ofLive: live); loose[live] = nil }
    private func finish(_ lesson: TaughtLesson, _ l: TaughtLive) {
        if l.recording == nil { Task { await desk.loadLive() }; say(lesson.lesson.isDraft ? "Saved as a draft" : "Recording added") }
        else if lesson.lesson.isDraft { say("Saved as a draft. Your students keep the earlier recording.") } else { join(lesson.id, l.id) }
    }
    private func join(_ lesson: String, _ live: String) {
        loose[live] = lesson
        Task { do { try await desk.set(recording: lesson, ofLive: live); loose[live] = nil; say("Recording added") } catch { say(error) } }
    }
}

private struct LiveSheet: View {
    let desk: ClassDesk, live: TaughtLive?, saved: () -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var d: LiveDraft
    @State private var isOther: Bool
    @State private var other: String
    private let first: LiveDraft, began: Bool, from: Date
    init(desk: ClassDesk, live: TaughtLive?, saved: @escaping () -> Void) {
        self.desk = desk; self.live = live; self.saved = saved
        let hour = Date(timeIntervalSinceReferenceDate: (Date.now.timeIntervalSinceReferenceDate / 3600).rounded(.up) * 3600 + 3600)
        let d = live.map { LiveDraft($0) } ?? LiveDraft(starts: hour); first = d; began = live.map { $0.live.starts <= .now } ?? false; from = min(d.starts, .now)
        _d = State(initialValue: d); _isOther = State(initialValue: !LiveDraft.lengths.contains(d.minutes)); _other = State(initialValue: String(d.minutes))
    }
    var body: some View {
        PlanSheet(title: live == nil ? "Plan a live class" : "Change the live class", save: live == nil ? "Plan it and tell the course" : "Save", canSave: d.isReady && (live == nil || d != first), isChanged: d != first) {
            try await desk.save(live: d, from: live == nil ? nil : first, as: live?.id); saved()
        } fields: {
            PlanField(name: "Title", limit: 160, text: $d.title).accessibilityIdentifier("live-title")
            when
            place
            PlanField(name: "Note (optional)", limit: 1000, text: $d.note, isLong: true).accessibilityIdentifier("live-note")
            if !d.isRoom { Text("Do not put the meeting link in the note: students can read it at any time.").type(.detail).foregroundStyle(Color.muted) }
        }
    }
    private var when: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            DatePicker(selection: $d.starts, in: from...Date.now.addingTimeInterval(365 * 86_400)) { Text("Starts").type(.body) }.environment(\.timeZone, model.zone).disabled(began).accessibilityIdentifier("live-start")
            if began { Text("The class has started, so its start can no longer change.").type(.detail).foregroundStyle(Color.muted) }
            Text("Times are those of your account: \(Text(verbatim: (model.zone.localizedName(for: .generic, locale: locale) ?? model.zone.identifier).alone))").type(.caption).foregroundStyle(Color.muted)
            PlanLine(name: "Length") {
                Picker(selection: Binding { isOther ? 0 : d.minutes } set: { n in isOther = n == 0; if n > 0 { d.minutes = n; other = String(n) } }) {
                    ForEach(LiveDraft.lengths, id: \.self) { Text("\($0) min").tag($0) }
                    Text("Another length").tag(0)
                } label: { Text("Length") }.pickerStyle(.menu).tint(Color.brand).accessibilityIdentifier("live-length")
            }
            if isOther { PlanField(name: "Minutes (5 to 480)", limit: 3, text: Binding { other } set: { t in other = t; d.minutes = Int(TypedNumber(t).value ?? 0) }, isNumber: true).accessibilityIdentifier("live-minutes") }
        }
        .card()
    }
    @ViewBuilder private var place: some View {
        Text("Where the class happens").type(.headline).foregroundStyle(Color.ink)
        FlowRow(spacing: Space.s) {
            Choice(text: Text("Live room of Spectrelo"), isOn: d.isRoom) { d.isRoom = true }.accessibilityIdentifier("live-room")
            Choice(text: Text("My own meeting link"), isOn: !d.isRoom) { d.isRoom = false }.accessibilityIdentifier("live-link")
        }
        if d.isRoom { Text("It opens inside Spectrelo for people with access. You are the host, and students join muted.").type(.detail).foregroundStyle(Color.muted) } else {
            PlanField(name: "Meeting link", limit: 2048, text: $d.link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("live-address")
            Text("The full address, starting with https://. Students get it only from 10 minutes before the start, and see where it leads before they leave Spectrelo.").type(.detail).foregroundStyle(Color.muted)
        }
    }
}

/// Exams with a time that are open or open soon, beside the live classes of a course, each with the time that is left.
struct TimedExamsPart: View {
    let course: String
    @Environment(AppModel.self) private var model
    var body: some View {
        TimelineView(.everyMinute) { t in
            let near = (model.courses.exams[course] ?? []).filter { e in
                guard e.status == .open || e.status == .scheduled, let c = e.closesAt, c > t.date else { return false }
                return e.opensAt.map { $0.timeIntervalSince(t.date) < 14 * 86_400 } ?? true
            }
            if !near.isEmpty {
                VStack(alignment: .leading, spacing: Space.m) { SectionTitle(title: "Exams"); VStack(spacing: 0) { ForEach(near) { e in row(e, t.date); if e.id != near.last?.id { RowLine(inset: 72) } } }.buttonStyle(.plain).rows() }
            }
        }
        .task(id: course) { try? await model.courses.loadExams(of: course) }
    }
    private func row(_ e: CourseExam, _ now: Date) -> some View {
        NavigationLink(value: CourseExamPlace(course: course, exam: e.id)) {
            LinkRow(symbol: "checklist", subject: .maths, title: TypeStyle.own(e.title)) {
                if let o = e.opensAt, o > now { Text("Opens in \(left(o, now))") } else if let c = e.closesAt { Text("Open now, closes in \(left(c, now))") }
            }
        }
        .accessibilityIdentifier("timed-\(e.id)")
    }
    private func left(_ to: Date, _ now: Date) -> Text { Text(Duration.seconds(max(60, to.timeIntervalSince(now))), format: .units(allowed: [.days, .hours, .minutes], width: .wide, maximumUnitCount: 2)) }
}
