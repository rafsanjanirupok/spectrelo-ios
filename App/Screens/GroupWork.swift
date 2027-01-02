import SpectreloCore
import SwiftUI

/// The three parts of a study group.
enum GroupPart: CaseIterable {
    case talk, todo, times
    var name: LocalizedStringResource { switch self { case .talk: "Messages"; case .todo: "To do"; case .times: "Find a time" } }
}

/// What the group has to do: who does what, and by when.
struct GroupTasksPart: View {
    let table: GroupDesk
    @Binding var say: Say
    @State private var edited: Edited?
    struct Edited: Identifiable { let id = UUID(); let draft: GroupTaskDraft }
    var body: some View {
        FetchedPart(part: table.tasks, again: table.loadTasks) { all in
            if all.isEmpty { EmptyCard(symbol: "checklist", words: "Nothing to do yet. Write down who does what, and by when. Everyone in the group can add, change and tick.") }
            else { VStack(spacing: 0) { ForEach(all) { t in row(t); if t.id != all.last?.id { RowLine(inset: 60) } } }.rows() }
            Button { edited = Edited(draft: GroupTaskDraft()) } label: { Label("Add a to-do", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-group-task")
        }
        .task { await table.loadTasks() }
        .sheet(item: $edited) { GroupTaskForm(table: table, draft: $0.draft) }
    }
    private func row(_ t: GroupTask) -> some View {
        HStack(alignment: .top, spacing: 0) {
            Button { act { try await table.tick(t) } } label: { Image(systemName: t.isDone ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(t.isDone ? Color.brand : .muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel(Text(verbatim: t.title)).accessibilityAddTraits(t.isDone ? .isSelected : []).accessibilityIdentifier("tick-\(t.id)")
            VStack(alignment: .leading, spacing: Space.xs) {
                if let h = t.hidden { HiddenLine(id: h, name: t.author, desk: table.desk, say: $say) } else { Text(verbatim: t.title).type(.headline).foregroundStyle(t.isDone ? Color.muted : .ink).strikethrough(t.isDone) }
                HStack(spacing: Space.s) {
                    if let o = t.owner { if o.isMe { Text("You") } else { Text(verbatim: o.name) } } else { Text("Nobody yet") }
                    if let d = t.due { Text("by \(Text(plan: d, .dateTime.day().month()))") }
                }
                .type(.detail).foregroundStyle(Color.muted)
            }
            .padding(.vertical, Space.s).frame(maxWidth: .infinity, alignment: .leading)
            Button { edited = Edited(draft: GroupTaskDraft(t)) } label: { Image(systemName: "pencil").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .buttonStyle(.plain).accessibilityLabel(Text("Change")).accessibilityIdentifier("change-\(t.id)")
            if !t.isMine || t.mayRemove { ThingMenu(thing: .groupTask(t.id, in: table.id), name: t.author, isMine: t.isMine, desk: table.desk, say: $say, removal: "Remove this to-do?", remove: only(t.mayRemove) { try await table.remove(task: t.id) }) }
        }
        .padding(.horizontal, Space.s).padding(.vertical, Space.xs)
    }
    private func act(_ work: @escaping () async throws -> Void) { Task { do { try await work() } catch { say(error) } } }
}

private struct GroupTaskForm: View {
    let table: GroupDesk
    @State var draft: GroupTaskDraft
    var body: some View {
        ClassSheet(title: draft.id == nil ? "Add a to-do" : "Change the to-do", button: "Save", canSave: draft.canSave, save: { try await table.save(draft) }) {
            if !draft.keepsWords { WritingBox(title: "What has to be done", text: $draft.title).accessibilityIdentifier("group-task-title") }
            HStack {
                Text("Who does it").type(.body); Spacer()
                Picker(selection: $draft.owner) {
                    Text("Nobody yet").tag(String?.none)
                    ForEach(table.people.value ?? []) { m in Group { if m.isMe { Text("You") } else { Text(verbatim: m.name) } }.tag(String?.some(m.id)) }
                } label: { Text("Who does it") }.labelsHidden()
            }
            .frame(minHeight: Size.tap)
            Toggle(isOn: Binding { draft.due != nil } set: { draft.due = $0 ? PlanDate.adding(3, to: PlanDate.text(.now)) : nil }) { Text("It has a last day").type(.body) }.tint(Color.brand).frame(minHeight: Size.tap)
            if let d = draft.due { DatePicker(selection: Binding { PlanDate.date(d) ?? .now } set: { draft.due = PlanDate.text($0) }, displayedComponents: .date) { Text("Last day").type(.body) }.planClock() }
        }
    }
}

/// The group looks for a time: each person ticks what suits them, and whoever asked settles on one.
struct GroupTimesPart: View {
    let table: GroupDesk
    @Binding var say: Say
    @State private var asks = false
    var body: some View {
        FetchedPart(part: table.meetings, again: table.loadMeetings) { all in
            if all.isEmpty { EmptyCard(symbol: "calendar", words: "Looking for a time to meet? Offer a few times, and everyone ticks the ones that suit them.") }
            ForEach(all) { MeetingCard(meeting: $0, table: table, say: $say) }
            Button { asks = true } label: { Label("Ask for a time", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("ask-time")
        }
        .task { await table.loadMeetings() }
        .sheet(isPresented: $asks) { MeetingForm(table: table) }
    }
}

private struct MeetingCard: View {
    let meeting: GroupMeeting, table: GroupDesk
    @Binding var say: Say
    @State private var isBusy = false
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    private func when(_ d: Date) -> Text { Text(d, format: .dateTime.weekday(.abbreviated).day().month().hour().minute().in(model.zone)) }
    var body: some View {
        let m = meeting
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    if let h = m.hidden { HiddenLine(id: h, name: m.author, desk: table.desk, say: $say) } else { Text(verbatim: m.title).type(.headline).foregroundStyle(Color.ink) }
                    Text("Asked by \(Text(verbatim: (m.author ?? "—").alone))").type(.detail).foregroundStyle(Color.muted)
                }
                Spacer(minLength: 0)
                if !m.isMine || m.mayManage { ThingMenu(thing: .meeting(m.id, in: table.id), name: m.author, isMine: m.isMine, desk: table.desk, say: $say, removal: "Remove this, with everyone's ticks?", remove: only(m.mayManage) { try await table.remove(meeting: m.id) }) }
            }
            if let s = m.settled, let at = s.at { Label { Text("Chosen: \(when(at))").type(.headline) } icon: { Image(systemName: "calendar.badge.checkmark") }.foregroundStyle(Color.brand).accessibilityIdentifier("chosen-time") } else {
                Text("Tick every time that suits you. The group sees your name.").type(.detail).foregroundStyle(Color.muted)
            }
            ForEach(m.times) { t in
                HStack(alignment: .top, spacing: Space.s) {
                    Button { tick(t) } label: {
                        HStack(alignment: .top, spacing: Space.m) {
                            Image(systemName: t.isMine ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(t.isMine ? Color.brand : .muted)
                            VStack(alignment: .leading, spacing: Space.xs) {
                                if let at = t.at { when(at).type(.body).foregroundStyle(Color.ink) }
                                if t.names.isEmpty { Text("No ticks yet").type(.detail).foregroundStyle(Color.muted) } else { Text("Suits: \(t.names.map(\.alone).formatted(.list(type: .and).locale(locale)))").type(.detail).foregroundStyle(Color.muted) }
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(minHeight: Size.tap).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(isBusy).accessibilityAddTraits(t.isMine ? .isSelected : []).accessibilityIdentifier("time-\(t.id)")
                    if m.mayManage {
                        let isChosen = t.id == m.chosen
                        Button { act { try await table.settle(isChosen ? nil : t.id, in: m.id) } } label: { Text(isChosen ? "Undo" : "Choose").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
                            .buttonStyle(.plain).disabled(isBusy).accessibilityIdentifier("choose-\(t.id)")
                    }
                }
            }
        }
        .card()
    }
    private func tick(_ t: GroupMeeting.Time) { var on = meeting.mine; if t.isMine { on.remove(t.id) } else { on.insert(t.id) }; let all = on; act { try await table.tick(all, in: meeting.id) } }
    /// One answer at a time: each one is the whole of it.
    private func act(_ work: @escaping () async throws -> Void) { isBusy = true; Task { do { try await work() } catch { say(error) }; isBusy = false } }
}

private struct MeetingForm: View {
    let table: GroupDesk
    @State private var title = ""
    @State private var times: [Offered] = [Offered(days: 1), Offered(days: 2)]
    @Environment(AppModel.self) private var model
    struct Offered: Identifiable {
        let id = UUID(); var at: Date
        /// A whole hour, some days from now.
        init(days: Int) { let d = Date.now.addingTimeInterval(Double(days) * 86_400).timeIntervalSinceReferenceDate; at = Date(timeIntervalSinceReferenceDate: (d / 3600).rounded(.up) * 3600) }
    }
    private var words: String { String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(160)) }
    private var isPast: Bool { times.contains { $0.at <= .now } }
    var body: some View {
        ClassSheet(title: "Ask for a time", button: "Ask the group", canSave: words.count >= 2 && !times.isEmpty && !isPast, save: { try await table.ask(meeting: words, times: times.map(\.at)) }) {
            WritingBox(title: "What is it for?", text: $title).accessibilityIdentifier("meeting-title")
            Text("Times to choose from, up to 10").type(.headline)
            ForEach($times) { $t in
                HStack {
                    DatePicker(selection: $t.at, in: Date.now...Date.now.addingTimeInterval(360 * 86_400)) { Text("Time") }.labelsHidden().environment(\.timeZone, model.zone)
                    Spacer()
                    if times.count > 1 { Button { times.removeAll { $0.id == t.id } } label: { Image(systemName: "xmark").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text("Remove this time")) }
                }
            }
            if times.count < 10 { Button { times.append(Offered(days: times.count + 1)) } label: { Label("Add a time", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("add-time") }
            if isPast { Text("Choose times that are still to come.").type(.detail).foregroundStyle(Color.wrong) }
        }
    }
}
