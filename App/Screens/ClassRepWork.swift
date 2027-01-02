import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

// MARK: Routine

/// The hours that come back every week.
struct SlotsPage: View {
    let desk: ClassDesk
    @State private var edits: RoutineSlot?
    @State private var say = Say()
    var body: some View {
        SmallPage(title: "Weekly timetable", line: Text("These classes come back every week, and everyone sees them.")) {
            FetchedPart(part: desk.slots, again: desk.loadSlots) { all in
                if all.isEmpty { EmptyCard(symbol: "calendar.badge.plus", words: "Nothing is in it yet. Add the first class of the week.") }
                ForEach(Array(Set(all.map(\.weekday))).sorted(), id: \.self) { w in
                    RoutineSlot.name(of: w).type(.heading).foregroundStyle(Color.ink).padding(.top, Space.s).accessibilityAddTraits(.isHeader)
                    let day = all.filter { $0.weekday == w }.sorted { $0.starts < $1.starts }
                    VStack(spacing: 0) {
                        ForEach(day) { s in
                            Button { edits = s } label: { row(s) }.buttonStyle(.plain).accessibilityIdentifier("slot-\(s.title)")
                            if s.id != day.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                }
                Button { edits = RoutineSlot(weekday: all.last?.weekday ?? 1) } label: { Label("Add a weekly class", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("add-slot")
            }
        }
        .refreshable { await desk.loadSlots() }.task { await desk.loadSlots() }.says(say)
        .sheet(item: $edits) { SlotSheet(slot: $0, desk: desk) }
    }
    private func row(_ s: RoutineSlot) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) { Text(planTime: s.starts).foregroundStyle(Color.ink); Text(planTime: s.ends).foregroundStyle(Color.muted) }.type(.detail, digits: true).frame(minWidth: 72, alignment: .leading)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: s.title).type(.headline).foregroundStyle(Color.ink)
                if !s.teacher.isEmpty { Text(verbatim: s.teacher).type(.detail).foregroundStyle(Color.muted) }
                if !s.room.isEmpty { RoomText(room: s.room).type(.detail).foregroundStyle(Color.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "pencil").foregroundStyle(Color.brand).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
extension RoutineSlot {
    /// The name of a weekday in the app's language: 5 January 2026 was a Monday.
    static func name(of w: Int) -> Text { Text(plan: PlanDate.adding(w - 1, to: "2026-01-05"), .dateTime.weekday(.wide)) }
}

struct SlotSheet: View {
    let desk: ClassDesk
    @State private var s: RoutineSlot
    @State private var first: RoutineSlot
    @State private var removes = false
    @State private var trouble: SignInTrouble?
    @Environment(\.dismiss) private var dismiss
    init(slot: RoutineSlot, desk: ClassDesk) { self.desk = desk; _s = State(initialValue: slot); _first = State(initialValue: slot) }
    var body: some View {
        PlanSheet(title: s.id == nil ? "Add a weekly class" : "Change the class", save: "Save", canSave: s.isReady && s != first, isChanged: s != first) { try await desk.save(s) } fields: {
            PlanField(name: "Subject", limit: 120, text: $s.title).accessibilityIdentifier("slot-title")
            VStack(spacing: Space.s) {
                PlanLine(name: "Day") { Picker(selection: $s.weekday) { ForEach(1...7, id: \.self) { RoutineSlot.name(of: $0).tag($0) } } label: { Text("Day") } }
                HourPair(starts: $s.starts, ends: $s.ends)
            }
            .card()
            PlanField(name: "Teacher (optional)", limit: 120, text: $s.teacher)
            PlanField(name: "Room (optional)", limit: 60, text: $s.room)
            PlanField(name: "Link for online classes (optional)", limit: 500, text: $s.link).textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
            PlanField(name: "Note (optional)", limit: 300, text: $s.note, isLong: true)
            if let id = s.id {
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(role: .destructive) { removes = true } label: { Label("Remove from the timetable", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("remove-slot")
                    .confirmationDialog(Text("Remove \(first.title.alone) from every week?"), isPresented: $removes, titleVisibility: .visible) {
                        Button("Remove", role: .destructive) { Task { do { try await desk.remove(slot: id); dismiss() } catch { trouble = SignInTrouble(error, google: false) } } }
                    }
            }
        }
    }
}
/// From when to when, with a word when the end comes first.
private struct HourPair: View {
    @Binding var starts: String
    @Binding var ends: String
    var body: some View {
        DatePicker(selection: Binding(clock: $starts), displayedComponents: .hourAndMinute) { Text("Starts").type(.body) }.planClock()
        DatePicker(selection: Binding(clock: $ends), displayedComponents: .hourAndMinute) { Text("Ends").type(.body) }.planClock()
        if ends <= starts { Text("The class must end after it starts.").type(.detail).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, alignment: .leading) }
    }
}

/// One day that differs from the week: a class that is cancelled, moved, or extra.
struct RoutineChangeSheet: View {
    let desk: ClassDesk, name: String?
    @State private var c: RoutineChange
    @State private var first: RoutineChange
    @Environment(AppModel.self) private var model
    init(change: RoutineChange, name: String? = nil, desk: ClassDesk) { self.desk = desk; self.name = name; _c = State(initialValue: change); _first = State(initialValue: change) }
    var body: some View {
        let title: LocalizedStringResource = switch c.kind { case .cancelled: "Cancel this class"; case .moved: "Move this class"; case .extra: "Extra class" }
        let save: LocalizedStringResource = switch c.kind { case .cancelled: "Cancel the class"; case .moved: "Move the class"; case .extra: "Add the extra class" }
        PlanSheet(title: title, save: save, canSave: c.isReady, isChanged: c != first) { try await desk.save(c) } fields: {
            if let name { Text("\(name.alone), \(Text(plan: c.day, .dateTime.weekday(.wide).day().month(.wide)))").type(.headline).foregroundStyle(Color.ink) }
            if c.kind == .extra { PlanField(name: "Subject", limit: 120, text: $c.title).accessibilityIdentifier("extra-title") }
            if c.kind != .cancelled {
                VStack(spacing: Space.s) {
                    let today = DayClock(model.zone).date(.now), days = PlanDate.date(today)!...PlanDate.date(PlanDate.adding(180, to: today))!
                    DatePicker(selection: Binding(planDay: c.kind == .extra ? $c.day : $c.newDay), in: days, displayedComponents: .date) { if c.kind == .extra { Text("Day").type(.body) } else { Text("New day").type(.body) } }.planClock()
                    HourPair(starts: $c.starts, ends: $c.ends)
                }
                .card()
                PlanField(name: "Room (optional)", limit: 60, text: $c.room)
            }
            PlanField(name: "Reason (everyone sees it)", limit: 300, text: $c.note, isLong: true).accessibilityIdentifier("change-note")
        }
    }
}
/// The three dots on an hour, for the class rep.
struct RepHourMenu: View {
    let hour: ClassHour, desk: ClassDesk
    @Binding var say: Say
    @State private var change: RoutineChange?
    var body: some View {
        Menu {
            if hour.state == .normal, hour.slot != nil {
                Button("Move this class", systemImage: "arrow.right.circle") { change = RoutineChange(.moved, of: hour) }
                Button("Cancel this class", systemImage: "xmark.circle") { change = RoutineChange(.cancelled, of: hour) }
            } else if let c = hour.change {
                Button(hour.state == .extra ? "Remove the extra class" : "Put it back as it was", systemImage: "arrow.uturn.backward") { Task { do { try await desk.undo(change: c); say(hour.state == .extra ? "Removed" : "Back as it was") } catch { say(error) } } }
            }
        } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("Change \(hour.title.alone)")).accessibilityIdentifier("hour-menu")
            .sheet(isPresented: Binding { change != nil } set: { if !$0 { change = nil } }) { if let change { RoutineChangeSheet(change: change, name: hour.title, desk: desk) } }
    }
}

// MARK: Attendance

/// The sheets of the whole class, under the class rep's own record.
struct RollsPart: View {
    let desk: ClassDesk
    @Binding var say: Say
    @State private var takes = false
    @State private var opened: RollSheet?
    @State private var busy: String?
    @State private var table: URL?
    @State private var isMaking = false
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button { takes = true } label: { Label("Take attendance", systemImage: "checkmark.seal") }.buttonStyle(MainButton()).accessibilityIdentifier("take-roll")
            FetchedPart(part: desk.rolls, again: { await desk.loadRolls() }) { r in
                if r.sheets.isEmpty { EmptyCard(symbol: "checkmark.seal", words: "No attendance yet. Mark here who came to each class; each person then sees their own record.") } else {
                    SectionTitle(title: "The class's attendance")
                    LazyVStack(spacing: 0) {
                        ForEach(r.sheets) { s in
                            Button { open(s) } label: { row(s) }.buttonStyle(.plain).disabled(busy != nil).accessibilityIdentifier("sheet-\(s.title)")
                            if s.id != r.sheets.last?.id { RowLine(inset: Space.l) }
                        }
                    }
                    .rows()
                    if r.hasMore { Button { Task { await desk.loadRolls(most: r.sheets.count + 60) } } label: { Text("Show older classes") }.buttonStyle(MainButton(fill: .card, text: .ink)) }
                    if let table { ShareLink(item: table) { Label("Save or share the table", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("share-table") } else {
                        Button { make() } label: { Group { if isMaking { ProgressView() } else { Label("Make a table for a spreadsheet", systemImage: "tablecells") } }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isMaking).accessibilityIdentifier("make-table")
                    }
                }
            }
            SectionTitle(title: "Your attendance")
        }
        .task { await desk.loadRolls() }
        .sheet(isPresented: $takes) { RollSheetView(desk: desk) }
        .sheet(item: $opened) { RollSheetView(desk: desk, sheet: $0) }
        .onChange(of: desk.rolls.value) { drop() }.onDisappear { drop() }
    }
    private func row(_ s: RollSheet) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(verbatim: s.title).type(.headline).foregroundStyle(Color.ink)
                HStack(spacing: Space.xs) { Text(plan: s.day, .dateTime.weekday(.wide).day().month(.wide)); if let t = s.starts { Text(planTime: t) } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                FlowRow(spacing: Space.m) { ForEach(RollSheet.Mark.allCases.filter { (s.counts[$0] ?? 0) > 0 }, id: \.self) { m in Label { Text(s.counts[m] ?? 0, format: .number).foregroundStyle(Color.ink) } icon: { Image(systemName: m.symbol).foregroundStyle(m.colour).accessibilityLabel(Text(m.words)) }.type(.detail, digits: true) } }
            }
            Spacer(minLength: 0)
            if busy == s.id { ProgressView() } else { Image(systemName: "pencil").foregroundStyle(Color.brand).accessibilityHidden(true) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
    private func open(_ s: RollSheet) { busy = s.id; Task { do { opened = try await desk.open(roll: s.id) } catch { say(error) }; busy = nil } }
    private func make() { isMaking = true; Task { do { table = try await desk.rollTable() } catch { say(error) }; isMaking = false } }
    private func drop() { if let table { try? FileManager.default.removeItem(at: table) }; table = nil }
}

/// Everyone starts as present; only those who were late, absent or excused are touched.
struct RollSheetView: View {
    let desk: ClassDesk
    var sheet: RollSheet?
    @State private var d: RollDraft?
    @State private var first: RollDraft?
    @State private var other = false
    @State private var removes = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        PlanSheet(title: sheet == nil ? "Take attendance" : "Change attendance", save: "Save", canSave: d?.isReady == true && d != first, isChanged: d != first) {
            if let d { try await desk.save(d); if sheet == nil { desk.roll = nil }; first = d }
        } fields: {
            if let draft = Binding($d) { fields(draft) } else if let t = desk.people.trouble { TroubleCard(trouble: t) { Task { await begin() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: Size.row) }
        }
        .task { await begin() }
        .onDisappear { if sheet == nil { desk.roll = d == first ? nil : d } }
    }
    @ViewBuilder private func fields(_ draft: Binding<RollDraft>) -> some View {
        let v = draft.wrappedValue, today = DayClock(model.zone).date(.now), hours = taught(on: v.day), people = desk.people.value ?? []
        DatePicker(selection: Binding(planDay: draft.day), in: ...PlanDate.date(today)!, displayedComponents: .date) { Text("Date").type(.body) }.planClock().card()
        Text("Which class?").type(.headline)
        if !hours.isEmpty {
            FlowRow(spacing: Space.s) {
                ForEach(hours, id: \.self) { h in Choice(text: Text("\(Text(planTime: h.starts)) \(h.title.alone)"), isOn: !other && v.title == h.title && v.starts == h.starts) { other = false; d?.title = h.title; d?.starts = h.starts } }
                Choice(text: Text("Another class"), isOn: other) { other = true }.accessibilityIdentifier("other-class")
            }
        }
        if hours.isEmpty || other || !hours.contains(where: { $0.title == v.title }) && !v.title.isEmpty {
            PlanField(name: "Subject", limit: 120, text: draft.title).accessibilityIdentifier("roll-title")
            VStack(spacing: Space.s) {
                Toggle(isOn: Binding { v.starts != nil } set: { d?.starts = $0 ? "09:00" : nil }) { Text("At a set time").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand)
                if v.starts != nil { DatePicker(selection: Binding(planTime: draft.starts), displayedComponents: .hourAndMinute) { Text("Time").type(.body) }.planClock() }
            }
            .card()
        }
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Who came?").type(.headline)
            Text(sheet == nil ? "Everyone starts as present. Change only those who were late, absent or excused." : "Someone who joined later has no mark until you choose one.").type(.detail).foregroundStyle(Color.muted)
            FlowRow(spacing: Space.m) { ForEach(RollSheet.Mark.allCases, id: \.self) { m in Label { Text("\(Text(m.words)): \(v.count(m))") } icon: { Image(systemName: m.symbol).foregroundStyle(m.colour) }.type(.detail, digits: true) } }.padding(.top, Space.xs)
        }
        LazyVStack(spacing: 0) {
            ForEach(people) { p in
                PersonMark(name: p.name, mark: v.marks[p.id]) { d?.marks[p.id] = $0 }.accessibilityElement(children: .contain).accessibilityIdentifier("mark-\(p.id)")
                if p.id != people.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
        if let sheet {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            Button(role: .destructive) { removes = true } label: { Label("Remove this sheet", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("remove-roll")
                .confirmationDialog(Text("Remove this attendance sheet?"), isPresented: $removes, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) { Task { do { try await desk.remove(roll: sheet.id); dismiss() } catch { trouble = SignInTrouble(error, google: false) } } }
                } message: { Text("Everyone's marks for this class are deleted for good. You cannot bring them back.") }
        }
    }
    private struct Hour: Hashable { let title: String, starts: String }
    /// What the routine says of that day: a moved or an extra class too, as far as the app knows that day.
    private func taught(on day: String) -> [Hour] {
        let known = (desk.hours.value ?? []).filter { $0.day == day && !$0.isOff }.compactMap { h in h.starts.map { Hour(title: h.title, starts: $0) } }
        if day >= DayClock(model.zone).date(.now) { return known }
        return (desk.slots.value ?? []).filter { $0.weekday == PlanDate.weekday(day) }.sorted { $0.starts < $1.starts }.map { Hour(title: $0.title, starts: $0.starts) }
    }
    private func begin() async {
        async let a: Void = desk.loadPeople(), b: Void = desk.loadSlots(); _ = await (a, b)
        guard d == nil, let people = desk.people.value else { return }
        if let sheet { let v = RollDraft(sheet); d = v; first = v; return }
        let new = RollDraft(day: DayClock(model.zone).date(.now), people: people); first = new
        // What was begun before goes on, without those who left since.
        if var old = desk.roll { old.marks = new.marks.merging(old.marks.filter { new.marks[$0.key] != nil }) { $1 }; d = old } else { d = new }
    }
}
private struct PersonMark: View {
    let name: String, mark: RollSheet.Mark?, set: (RollSheet.Mark) -> Void
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) { Text(verbatim: name).type(.headline).foregroundStyle(Color.ink).lineLimit(1).frame(minWidth: 96, alignment: .leading); Spacer(minLength: 0); marks }
            VStack(alignment: .leading, spacing: 0) { Text(verbatim: name).type(.headline).foregroundStyle(Color.ink); marks }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading)
    }
    private var marks: some View {
        HStack(spacing: 0) {
            ForEach(RollSheet.Mark.allCases, id: \.self) { m in
                Button { set(m) } label: { Image(systemName: m.symbol).font(.title2).foregroundStyle(mark == m ? m.colour : Color.muted.opacity(0.35)).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                    .buttonStyle(.plain).accessibilityLabel(Text("\(name.alone): \(Text(m.words))")).accessibilityAddTraits(mark == m ? .isSelected : []).accessibilityIdentifier("\(m.rawValue)")
            }
        }
    }
}

// MARK: Files and chapter lists

/// A file from the phone for the whole class.
struct ShareFileSheet: View {
    let desk: ClassDesk
    var startsIn: String?
    let done: () -> Void
    @State private var file: UploadForm.File?
    @State private var title = ""
    @State private var label = ""
    @State private var lesson: String?
    @State private var picks = false
    @State private var says: LocalizedStringResource?
    /// What the server takes, with the name it knows each by.
    private static let kinds = ["pdf": "application/pdf", "txt": "text/plain", "doc": "application/msword", "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "ppt": "application/vnd.ms-powerpoint",
                                "pptx": "application/vnd.openxmlformats-officedocument.presentationml.presentation", "xls": "application/vnd.ms-excel", "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
                                "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp"]
    var body: some View {
        let labels = Array(Set((desk.files.value ?? []).compactMap(\.label))).sorted()
        PlanSheet(title: desk.room.isCourse ? "Add a file" : "Share a file", save: desk.room.isCourse ? "Add" : "Share", canSave: file != nil, isChanged: file != nil) {
            if let file { try await desk.share(file, title: title.trimmingCharacters(in: .whitespacesAndNewlines), label: label.trimmingCharacters(in: .whitespacesAndNewlines), lesson: lesson); done() }
        } fields: {
            Button { picks = true } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: file == nil ? "doc.badge.plus" : "doc.fill").font(.title2).foregroundStyle(Color.brand).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        if let file { Text(verbatim: file.name).type(.headline).foregroundStyle(Color.ink) } else { Text("Choose a file").type(.headline).foregroundStyle(Color.ink) }
                        Text("PDF, Word, PowerPoint, Excel, text or a picture, up to 20 MB").type(.detail).foregroundStyle(Color.muted)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .card()
            }
            .buttonStyle(PressStyle()).accessibilityIdentifier("choose-file")
            if let says { Text(says).type(.detail).foregroundStyle(Color.wrong) }
            PlanField(name: "Title", limit: 160, text: $title)
            if desk.room.isCourse { LessonPick(desk: desk, lesson: $lesson) } else { PlanField(name: "Subject or topic (optional)", limit: 80, text: $label) }
            if !desk.room.isCourse, !labels.isEmpty { FlowRow(spacing: Space.s) { ForEach(labels, id: \.self) { l in Choice(text: Text(verbatim: l), isOn: label == l) { label = label == l ? "" : l } } } }
            if !desk.room.isRep, !desk.room.isCourse { Text("Only you and the class reps see it until a class rep lets it through.").type(.detail).foregroundStyle(Color.muted) }
            if let p = desk.sending { ProgressLine(part: p).accessibilityLabel(Text("Sending the file")).accessibilityValue(Text(p, format: .percent.precision(.fractionLength(0)))) }
        }
        .fileImporter(isPresented: $picks, allowedContentTypes: Self.kinds.keys.compactMap { UTType(filenameExtension: $0) }) { r in if case .success(let u) = r { take(u) } }
        .onAppear { if lesson == nil { lesson = startsIn } }.onDisappear { drop() }
    }
    private func take(_ u: URL) {
        let has = u.startAccessingSecurityScopedResource(); defer { if has { u.stopAccessingSecurityScopedResource() } }
        says = nil
        guard let kind = Self.kinds[u.pathExtension.lowercased()] else { says = "This kind of file cannot be shared here."; return }
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= 20 * 1_048_576 else { says = "This file is too large. A file can have up to 20 MB."; return }
        let mine = URL.temporaryDirectory.appending(path: UUID().uuidString + "." + u.pathExtension.lowercased())
        do { try FileManager.default.copyItem(at: u, to: mine) } catch { says = "This file cannot be read. Add it again, or another copy."; return }
        drop(); file = UploadForm.File(field: "file", name: u.lastPathComponent, type: kind, source: .file(mine))
        if title.isEmpty { title = String(u.deletingPathExtension().lastPathComponent.prefix(160)) }
    }
    private func drop() { if case .file(let u)? = file?.source { try? FileManager.default.removeItem(at: u) }; file = nil }
}

/// The names of one of the student's own subjects and its chapters, for the class.
struct ShareChaptersSheet: View {
    let desk: ClassDesk, done: () -> Void
    @State private var chosen: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        let all = PracticeModel.shared.inUse
        PlanSheet(title: "Share a chapter list", save: "Share", canSave: chosen != nil, isChanged: chosen != nil) { if let chosen { try await desk.share(chaptersOf: chosen); done() } } fields: {
            Text("Only the name of the subject, the names and sizes of its chapters, and your name are shared. Your notes, answers and progress stay private.").type(.body).foregroundStyle(Color.muted)
            if all.isEmpty { EmptyCard(symbol: "books.vertical", words: "You have no subjects yet. Add one with its chapters first.") } else {
                Text("Which subject?").type(.headline)
                FlowRow(spacing: Space.s) { ForEach(all, id: \.id) { c in Choice(text: Text(verbatim: c.name), isOn: chosen == c.id) { chosen = c.id }.accessibilityIdentifier("share-\(c.id)") } }
                if let chosen, let t = PracticeModel.shared.topics[chosen] { if t.isEmpty { Text("This subject has no chapters yet. Add them first.").type(.detail).foregroundStyle(Color.wrong) } else { Text("Everyone in the class sees these names. You can take the list away later, but not change it.").type(.detail).foregroundStyle(Color.muted); Text(verbatim: t.map(\.name).joined(separator: " · ")).type(.detail).foregroundStyle(Color.ink) } }
            }
        }
        .task { PracticeModel.shared.follow(model); await PracticeModel.shared.loadCourses() }
        .task(id: chosen) { await PracticeModel.shared.loadTopics(of: chosen) }
    }
}
/// What a class rep, or whoever shared it, does with a list.
struct ChapterListWork: View {
    let list: ChapterList, desk: ClassDesk
    @Binding var say: Say
    @State private var checks = false
    @State private var removes = false
    var body: some View {
        if desk.room.isRep || list.isMine {
            FlowRow(spacing: Space.l) {
                if desk.room.isRep {
                    if list.check == nil { button("Mark as checked", "checkmark.seal") { checks = true }.accessibilityIdentifier("check-\(list.id)") } else { button("Take the check off", "seal") { act("The check is taken off") { try await desk.set(checked: false, list.id) } } }
                }
                button("Remove", "trash") { removes = true }.accessibilityIdentifier("drop-\(list.id)")
            }
            .confirmationDialog(Text("Have you checked this list?"), isPresented: $checks, titleVisibility: .visible) {
                Button("Mark as checked") { act("Marked as checked") { try await desk.set(checked: true, list.id) } }
            } message: { Text("Only mark it after comparing the chapters with what your class is taught. Everyone in the class sees your name and today's date on it.") }
            .confirmationDialog(Text("Remove \(list.course.alone)?"), isPresented: $removes, titleVisibility: .visible) {
                Button("Remove", role: .destructive) { act("Removed") { try await desk.remove(chapters: list.id) } }
            } message: { Text("It is no longer shared here. Whoever added the chapters already keeps them.") }
        }
    }
    private func button(_ t: LocalizedStringResource, _ symbol: String, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { Label { Text(t) } icon: { Image(systemName: symbol) }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
    }
    private func act(_ words: LocalizedStringResource, _ work: @escaping () async throws -> Void) { Task { do { try await work(); say(words) } catch { say(error) } } }
}
