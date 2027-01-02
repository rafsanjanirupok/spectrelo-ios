import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

/// The student's own weekly classes, day by day. A class can be left out or moved for one day only.
struct TimetablePage: View {
    @State private var first: String?
    @State private var week = Loaded<TimetableWeek>()
    @State private var draft: Writing?
    @State private var moves: OwnHour?
    @State private var trouble: SignInTrouble?
    @State private var clash: ClassClash?
    @State private var picks = false
    @State private var file: Taken?
    @State private var isBadFile = false
    @State private var showsLink = false
    @Environment(AppModel.self) private var model
    private struct Writing: Identifiable { let id = UUID(); let draft: WeeklyClassDraft }
    private struct Taken: Identifiable { let id = UUID(); let file: CalendarFile }
    var body: some View {
        let plan = model.planner, start = model.saved?.user.weekStart ?? 1, days = PlanDate.week(of: first ?? plan.today, from: start)
        SmallPage(title: "My timetable", line: Text("\(Text(plan: days[0], .dateTime.day().month(.wide))) – \(Text(plan: days[6], .dateTime.day().month(.wide)))")) {
            HStack(spacing: Space.s) {
                step("chevron.backward", "The week before") { first = PlanDate.adding(-7, to: days[0]) }
                Button { first = nil } label: { Text("This week").type(.headline).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).foregroundStyle(Color.brand).disabled(days.contains(plan.today))
                step("chevron.forward", "The week after") { first = PlanDate.adding(7, to: days[0]) }
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if isBadFile { Text("This file cannot be read. Choose an .ics file of up to 1 MB.").type(.body).foregroundStyle(Color.wrong) }
            if let t = week.trouble { TroubleCard(trouble: t) { Task { await load(days) } } }
            if let c = clash { Label { Text("It falls on \(c.title), \(Text(plan: c.date, .dateTime.weekday(.wide).day().month())), \(Text(planTime: c.start)) – \(Text(planTime: c.end)).") } icon: { Image(systemName: "exclamationmark.triangle") }.type(.detail).foregroundStyle(Color.ink).card().accessibilityIdentifier("clash") }
            if let w = week.value {
                if w.classes.isEmpty { EmptyCard(symbol: "calendar.day.timeline.left", words: "Add your weekly lessons and labs, or bring them from a calendar file.") }
                ForEach(days, id: \.self) { d in
                    let hours = w.hours(on: d)
                    if !hours.isEmpty {
                        DayHead(day: d, isToday: d == plan.today)
                        VStack(spacing: 0) { ForEach(hours) { h in row(h, w); if h.id != hours.last?.id { RowLine(inset: Space.l) } } }.rows()
                    }
                }
                if !w.classes.isEmpty, w.hours.isEmpty { Text("No classes this week.").type(.body).foregroundStyle(Color.muted).card() }
            } else if week.trouble == nil { WaitingRows(hasPicture: false) }
            SectionTitle(title: "Calendars")
            VStack(spacing: 0) {
                Button { picks = true } label: { LinkRow(symbol: "square.and.arrow.down", subject: .physics, title: "Bring classes from a calendar file") { Text("An .ics file of up to 1 MB") } }.accessibilityIdentifier("take-calendar"); RowLine(inset: 72)
                Button { showsLink = true } label: { LinkRow(symbol: "calendar.badge.plus", subject: .physics, title: "Show it in the phone's calendar") { Text("With a private link that stays up to date") } }.accessibilityIdentifier("calendar-link")
            }
            .buttonStyle(.plain).rows()
        }
        .foot { Button { var d = WeeklyClassDraft(weekday: PlanDate.weekday(plan.today), from: plan.today); if let k = plan.studies?.profile.firstClass { d.type = k }; draft = Writing(draft: d) } label: { Label("Add a class", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-class") }
        .refreshable { await load(days) }
        .task(id: "\(days[0]) \(plan.round)") { LearningModel.shared.follow(model); await load(days); await plan.loadCourses(); await plan.loadStudyType() }
        .sheet(item: $draft) { w in ClassForm(draft: w.draft) { c in clash = c.first; await load(days) } }
        .sheet(item: $moves) { h in MoveForm(hour: h) { await load(days) } }
        .sheet(item: $file) { t in TakeForm(file: t.file) { await load(days); await model.day.load() } }
        .sheet(isPresented: $showsLink) { CalendarLinkSheet() }
        .fileImporter(isPresented: $picks, allowedContentTypes: [.calendarEvent, UTType("com.apple.ical.ics") ?? .calendarEvent, .text]) { r in if case .success(let u) = r { take(u) } }
    }
    private func step(_ symbol: String, _ name: LocalizedStringResource, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Image(systemName: symbol).font(.headline).foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text(name))
    }
    private func row(_ h: OwnHour, _ w: TimetableWeek) -> some View {
        HStack(spacing: 0) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: 0) { Text(planTime: h.start).foregroundStyle(Color.ink); Text(planTime: h.end).foregroundStyle(Color.muted) }.type(.detail, digits: true).frame(minWidth: 64, alignment: .leading)
                VStack(alignment: .leading, spacing: 0) {
                    Text(verbatim: h.title).type(.headline).foregroundStyle(Color.ink).strikethrough(h.isOff)
                    HStack(spacing: Space.s) { ClassKindText(type: h.type); if let g = h.group { Text("Group \(g)") }; if let p = h.place { Text(verbatim: p).lineLimit(1) } }.type(.detail).foregroundStyle(Color.muted)
                    if h.isOff { Text("Cancelled").type(.caption).foregroundStyle(Color.wrong) } else if h.isMoved { Text("Moved").type(.caption).foregroundStyle(Color.brand) }
                    if w.clashes(h) { Text("Overlaps another class").type(.caption).foregroundStyle(Color.wrong) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine).accessibilityIdentifier("hour-\(h.id)")
            Menu {
                if h.isOff || h.isMoved { Button { act { try await $0.usual(h, token: $1) } } label: { Label("Back to its usual time", systemImage: "arrow.uturn.backward") } }
                if !h.isOff {
                    Button { moves = h } label: { Label("Move this one", systemImage: "clock.arrow.2.circlepath") }
                    Button { act { try await $0.cancel(h, token: $1) } } label: { Label("Cancel this one", systemImage: "xmark.circle") }
                }
                if let c = w.classes.first(where: { $0.id == h.entry }) { Button { draft = Writing(draft: WeeklyClassDraft(c)) } label: { Label("Change every week", systemImage: "pencil") } }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More for \(h.title)")).accessibilityIdentifier("more-hour-\(h.id)")
        }
        .padding(.leading, Space.l).padding(.trailing, Space.xs)
    }
    private func act(_ work: @escaping (API, String) async throws -> Void) {
        trouble = nil; let days = PlanDate.week(of: first ?? model.planner.today, from: model.saved?.user.weekStart ?? 1)
        Task { do { try await model.planner.ask(work); await load(days); await model.day.load() } catch { trouble = SignInTrouble(error, google: false) } }
    }
    private func load(_ days: [String]) async { do { week.take(try await model.planner.ask { try await $0.timetable(from: days[0], to: days[6], token: $1) }) } catch { week.fail(error) } }
    private func take(_ u: URL) {
        trouble = nil; isBadFile = false; let may = u.startAccessingSecurityScopedResource(); defer { if may { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u), d.count <= CalendarFile.largest, let text = String(data: d, encoding: .utf8) else { isBadFile = true; return }
        Task { do { file = Taken(file: try await model.planner.ask { try await $0.look(calendar: text, token: $1) }) } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

private struct DayHead: View {
    let day: String, isToday: Bool
    var body: some View {
        HStack { Text(plan: day, .dateTime.weekday(.wide).day().month()).type(.title).foregroundStyle(Color.ink); Spacer(); if isToday { Text("Today").type(.detail).foregroundStyle(Color.brand) } }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isHeader)
    }
}

/// The frame of the sheets of this page.
struct ClassSheet<Fields: View>: View {
    let title: LocalizedStringResource, button: LocalizedStringResource, canSave: Bool, save: () async throws -> Void
    @ViewBuilder let fields: Fields
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text(title).type(.title); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                fields
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { isBusy = true; trouble = nil; Task { do { try await save(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text(button) } }
                    .buttonStyle(MainButton()).disabled(isBusy || !canSave).accessibilityIdentifier("class-save")
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy)
    }
}

struct ClassForm: View {
    @State var draft: WeeklyClassDraft
    let saved: ([ClassClash]) async -> Void
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    private var studies: Enrollment? { model.planner.studies }
    var body: some View {
        ClassSheet(title: draft.id == nil ? "New class" : "Edit the class", button: "Save", canSave: draft.canSave, save: { let c = try await model.planner.ask { try await $0.save(class: draft, token: $1) }; await saved(c); await model.day.load() }) {
            WritingBox(title: "Name of the class", text: $draft.title).accessibilityIdentifier("class-title")
            line("Day") { Picker(selection: $draft.weekday) { ForEach(1...7, id: \.self) { Text(verbatim: weekday($0)).tag($0) } } label: { Text("Day") }.labelsHidden() }
            DatePicker(selection: Binding(clock: $draft.start), displayedComponents: .hourAndMinute) { Text("Starts").type(.body) }.planClock()
            DatePicker(selection: Binding(clock: $draft.end), displayedComponents: .hourAndMinute) { Text("Ends").type(.body) }.planClock()
            if !draft.endsAfterStart { Text("The class must end after it starts.").type(.detail).foregroundStyle(Color.wrong) }
            line("Kind") { Picker(selection: $draft.kind) { ForEach(WeeklyClass.Kind.order(for: studies, chosen: draft.kind), id: \.self) { Text($0.words(for: studies?.type)).tag($0) } } label: { Text("Kind") }.labelsHidden() }
            if let all = model.planner.courses?.filter({ !$0.isArchived }), !all.isEmpty {
                line("Subject") { Picker(selection: $draft.course) { Text("No subject").tag(String?.none); ForEach(all) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Subject") }.labelsHidden() }
            }
            WritingBox(title: "Room or place, if you like", text: $draft.place)
            WritingBox(title: "Group (optional)", text: $draft.group.limited(40)).accessibilityIdentifier("class-group")
            Picker(selection: $draft.every) { Text("Every week").tag(1); Text("Every other week").tag(2) } label: { Text("How often") }.pickerStyle(.segmented).accessibilityIdentifier("class-every")
            DatePicker(selection: Binding(planDay: $draft.from), displayedComponents: .date) { if draft.every > 1 { Text("First class on or after").type(.body) } else { Text("From").type(.body) } }.planClock()
            if draft.every > 1 {
                let next = draft.next(3, from: model.planner.today).compactMap(PlanDate.date).map { d in var f: Date.FormatStyle = .dateTime.day().month(.abbreviated); f.timeZone = .gmt; f.locale = locale; return d.formatted(f) }
                if !next.isEmpty { Text("Next classes: \(next.formatted(.list(type: .and).locale(locale)))").type(.detail).foregroundStyle(Color.muted).accessibilityIdentifier("class-next") }
            }
            Toggle(isOn: Binding { draft.until != nil } set: { draft.until = $0 ? PlanDate.adding(112, to: draft.from) : nil }) { Text("It has a last day").type(.body) }.tint(Color.brand).frame(minHeight: Size.tap)
            if let u = draft.until { DatePicker(selection: Binding { PlanDate.date(u) ?? .now } set: { draft.until = PlanDate.text($0) }, displayedComponents: .date) { Text("Last day").type(.body) }.planClock() }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let id = draft.id {
                Button(role: .destructive) { asks = true } label: { Text("Delete the class").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("class-delete")
                    .confirmationDialog("Delete this class?", isPresented: $asks, titleVisibility: .visible) {
                        Button("Delete", role: .destructive) { Task { do { try await model.planner.ask { try await $0.delete(class: id, token: $1) }; await saved([]); await model.day.load(); dismiss() } catch { trouble = SignInTrouble(error, google: false) } } }
                    } message: { Text("Every week of this class and its changes are removed. Your tasks and notes stay.") }
            }
        }
    }
    private func line(_ name: LocalizedStringResource, @ViewBuilder _ value: () -> some View) -> some View { HStack { Text(name).type(.body); Spacer(); value() }.frame(minHeight: Size.tap) }
    /// 1 is Monday; the phone's list begins with Sunday.
    private func weekday(_ n: Int) -> String { var c = Calendar(identifier: .gregorian); c.locale = locale; return c.standaloneWeekdaySymbols[n % 7] }
}

private struct MoveForm: View {
    let hour: OwnHour, saved: () async -> Void
    @State private var start = "09:00"
    @State private var end = "10:00"
    @Environment(AppModel.self) private var model
    var body: some View {
        ClassSheet(title: "Move this one", button: "Move", canSave: end > start, save: { try await model.planner.ask { try await $0.move(hour, start: start, end: end, token: $1) }; await saved(); await model.day.load() }) {
            Text(verbatim: hour.title).type(.headline)
            Text("Only the class on \(Text(plan: hour.day, .dateTime.weekday(.wide).day().month())) changes.").type(.body).foregroundStyle(Color.muted)
            DatePicker(selection: Binding(clock: $start), displayedComponents: .hourAndMinute) { Text("Starts").type(.body) }.planClock()
            DatePicker(selection: Binding(clock: $end), displayedComponents: .hourAndMinute) { Text("Ends").type(.body) }.planClock()
            if end <= start { Text("The class must end after it starts.").type(.detail).foregroundStyle(Color.wrong) }
        }
        .onAppear { start = hour.start; end = hour.end }
    }
}

/// What the file holds, before anything is saved.
private struct TakeForm: View {
    let file: CalendarFile, saved: () async -> Void
    @Environment(AppModel.self) private var model
    var body: some View {
        let new = file.entries.count { !$0.isThere }
        ClassSheet(title: "From the calendar file", button: "Add these", canSave: new + file.singles.count > 0, save: { try await model.planner.ask { try await $0.take(calendar: file, token: $1) }; await saved() }) {
            Text("\(new) weekly classes and \(file.singles.count) single events, which become tasks.").type(.body, digits: true)
            if file.skipped > 0 { Text("Left out, because the app cannot follow them: \(file.skipped)").type(.detail, digits: true).foregroundStyle(Color.muted) }
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(Array(file.entries.enumerated()), id: \.offset) { _, e in
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: e.title).type(.headline); Text("\(Text(planTime: e.start)) – \(Text(planTime: e.end))").type(.detail, digits: true).foregroundStyle(Color.muted); if e.isThere { Text("Already in your timetable").type(.caption).foregroundStyle(Color.muted) } }
                }
                ForEach(Array(file.singles.enumerated()), id: \.offset) { _, t in
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: t.title).type(.headline); if let d = t.due { Text(plan: d, .dateTime.day().month().year()).type(.detail).foregroundStyle(Color.muted) } }
                }
            }
            .card()
        }
    }
}

private struct CalendarLinkSheet: View {
    @State private var link: CalendarLink?
    @State private var trouble: SignInTrouble?
    @State private var asks = false
    @State private var isNew = false
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text("In the phone's calendar").type(.title); Spacer(); Button { dismiss() } label: { Text("Close").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                Text("Calendar apps can follow this private link and stay up to date. It shows your classes and exams.").type(.body)
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if let link {
                    Button { openURL(link.webcal) } label: { Label("Open in the calendar", systemImage: "calendar") }.buttonStyle(MainButton()).accessibilityIdentifier("open-calendar")
                    ShareLink(item: link.url) { Label("Share or copy the link", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                    if isNew { Label("New link made", systemImage: "checkmark").type(.detail).foregroundStyle(Color.right) }
                    Button { asks = true } label: { Text("Make a new link").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
                        .confirmationDialog("Make a new link?", isPresented: $asks, titleVisibility: .visible) { Button("Make a new link", role: .destructive) { load(new: true) } } message: { Text("The old link stops working. Calendars that follow it need the new one.") }
                } else if trouble == nil { ProgressView().frame(maxWidth: .infinity) }
                Text("Anyone with this link can see your timetable. Make a new one if you shared it by mistake.").type(.detail).foregroundStyle(Color.muted)
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .task { load(new: false) }
    }
    private func load(new: Bool) { trouble = nil; Task { do { link = try await model.planner.ask { try await $0.calendarLink(isNew: new, token: $1) }; isNew = new } catch { trouble = SignInTrouble(error, google: false) } } }
}

extension Binding where Value == Date {
    init(clock b: Binding<String>) { self.init(planTime: Binding<String?> { b.wrappedValue } set: { b.wrappedValue = $0 ?? b.wrappedValue }) }
}
/// A kind this app does not know is shown by its own word.
struct ClassKindText: View {
    let type: String
    var body: some View { if let k = WeeklyClass.Kind(rawValue: type) { Text(k.words(for: LearningModel.shared.studies?.type)) } else { Text(verbatim: type) } }
}
extension WeeklyClass.Kind {
    /// School says "Lesson" and "Practical"; who prepares for an exam goes to a class.
    func words(for t: StudyType?) -> LocalizedStringResource {
        let isSchool = t == .school, isExam = t == .admission || t == .professional || t == .own
        return switch self {
        case .lecture: isSchool ? "Lesson" : isExam ? "Class" : "Lecture"
        case .lab: isSchool ? "Practical" : "Lab"
        case .tutorial: isSchool ? "Extra class" : isExam ? "Doubt session" : "Tutorial"
        case .period: "Period"; case .coaching: "Coaching"; case .seminar: "Seminar"; case .studio: "Studio"; case .workshop: "Workshop"; case .self_study: "Self-study"
        case .ward: "Ward or clinical class"; case .other: "Other"
        }
    }
}
