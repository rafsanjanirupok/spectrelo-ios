import SpectreloCore
import SwiftUI

/// Every reminder in one place: due now, coming, done. Each can be changed, put off, opened again or deleted.
struct RemindersPage: View {
    @Environment(AppModel.self) private var model
    @State private var draft: Writing?
    @State private var trouble: SignInTrouble?
    @State private var allDone = false
    struct Writing: Identifiable { let id = UUID(); var draft: ReminderDraft }

    var body: some View {
        let day = model.day
        SmallPage(title: "Reminders", line: Text("Things to remember, those due first.")) {
            if day.isMadeUp, !model.isDemo { SampleNote() }
            if let t = trouble ?? day.bellTrouble { TroubleCard(trouble: t) { trouble = nil; Task { await day.loadBells() } } }
            if let all = day.bells {
                let open = all.filter { $0.doneAt == nil && !day.isDone($0) }, done = all.filter { $0.doneAt != nil || day.isDone($0) }, due = open.filter { $0.due <= .now }, ahead = open.filter { $0.due > .now }
                if all.isEmpty { EmptyCard(symbol: "bell", words: "No reminders yet. Add one for a time, or before a task or an exam.") }
                if !due.isEmpty { SectionTitle(title: "Due now"); list(due) }
                if !ahead.isEmpty { SectionTitle(title: "Coming up"); list(ahead) }
                if !done.isEmpty { SectionTitle(title: "Done"); list(allDone ? done : Array(done.prefix(5))) }
                if done.count > 5, !allDone { Button { withAnimation(Motion.settle) { allDone = true } } label: { Text("Show all").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
            } else if day.bellTrouble == nil { WaitingRows() }
            QuietHoursLine()
        }
        .foot { Button { draft = Writing(draft: ReminderDraft(at: .now + 3600)) } label: { Label("Add a reminder", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("bell-add") }
        .sheet(item: $draft) { ReminderSheet(draft: $0.draft) }
        .task { await day.loadBells() }
        .refreshable { await day.loadBells() }
    }

    private func list(_ all: [Reminder]) -> some View {
        VStack(spacing: 0) { ForEach(all) { r in row(r); if r.id != all.last?.id { RowLine(inset: 56) } } }.rows()
    }
    private func row(_ r: Reminder) -> some View {
        let day = model.day, isDone = r.doneAt != nil || day.isDone(r)
        return HStack(spacing: 0) {
            Button { act { try await day.set(r, done: !isDone) } } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(isDone ? Color.right : Color.muted).contentTransition(.symbolEffect(.replace))
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: r.title).type(.headline).foregroundStyle(Color.ink)
                        if let b = r.body { Text(verbatim: b).type(.detail).foregroundStyle(Color.muted).lineLimit(2) }
                        HStack(spacing: Space.s) {
                            Text(r.due, format: .dateTime.weekday().day().month().hour().minute()).foregroundStyle(!isDone && r.due <= .now ? Color.wrong : Color.muted)
                            if r.kind == "task" { Text("Before a task") } else if r.kind == "assessment" { Text("Before an exam") }
                            if r.isMoved == true { Text("After quiet hours") }
                        }
                        .type(.detail, digits: true).foregroundStyle(Color.muted).lineLimit(1)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                }
                .padding(.leading, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain).accessibilityAddTraits(isDone ? .isSelected : []).accessibilityIdentifier("bell-\(r.id)")
            Menu {
                if !isDone {
                    Button("In 10 minutes") { act { try await day.snooze(r.id, .ten) } }; Button("In 1 hour") { act { try await day.snooze(r.id, .hour) } }; Button("Tomorrow at 9") { act { try await day.snooze(r.id, .tomorrow) } }
                    Divider()
                }
                Button("Change", systemImage: "pencil") { draft = Writing(draft: ReminderDraft(r)) }.accessibilityIdentifier("bell-change")
                Button("Delete", systemImage: "trash", role: .destructive) { act { try await day.delete(r) } }.accessibilityIdentifier("bell-delete")
            } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(Text("More: \(r.title)")).accessibilityIdentifier("bell-more-\(r.id)")
        }
    }
    private func act(_ work: @escaping () async throws -> Void) { trouble = nil; Task { do { try await work() } catch { trouble = SignInTrouble(error, google: false) } } }
}

/// A new reminder, or one being changed.
struct ReminderSheet: View {
    @State var draft: ReminderDraft
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var things: [ComingThing]?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text(draft.id == nil ? "New reminder" : "Change the reminder").type(.title).foregroundStyle(Color.ink); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(isBusy) }
                field("Remind me of", $draft.title, 200).accessibilityIdentifier("bell-title")
                field("Details, if you like", $draft.details, 2000)
                Picker(selection: $draft.isBefore.animation(Motion.quick)) { Text("At a time").tag(false); Text("Before a task or exam").tag(true) } label: { Text("When") }.pickerStyle(.segmented).accessibilityIdentifier("bell-when")
                if draft.isBefore { before } else { DatePicker(selection: $draft.at) { Text("When").type(.body) }.environment(\.timeZone, model.day.zone) }
                if Knocks.shared.status == .denied { Text("Notifications are off for this app, so it will not ring. You can allow them in the phone's Settings.").type(.detail).foregroundStyle(Color.muted) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(action: save) { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || !draft.canSave).accessibilityIdentifier("bell-save")
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || !draft.title.isEmpty)
        .task { things = await model.day.comingThings() }
    }
    @ViewBuilder private var before: some View {
        if let things {
            if things.isEmpty, draft.thing == nil { Text("Add a task with a date, or an exam, first.").type(.body).foregroundStyle(Color.muted) } else {
                HStack {
                    Text("Task or exam").type(.body); Spacer()
                    Picker(selection: $draft.thing) {
                        Text("Choose").tag(String?.none)
                        ForEach(things) { Text(verbatim: $0.title).tag(String?.some($0.id)) }
                        if let t = draft.thing, !things.contains(where: { $0.id == t }) { Text("The one chosen before").tag(String?.some(t)) }
                    } label: { Text("Task or exam") }
                }
                .onChange(of: draft.thing) { if let t = things.first(where: { $0.id == draft.thing }) { draft.kind = t.kind } }
                FlowRow(spacing: Space.s) { ForEach(ReminderDraft.befores, id: \.self) { m in Choice(text: Self.told(m), isOn: draft.minutes == m) { draft.minutes = m } } }
                Text("It moves when the date changes. Something with a date only counts as 9 in the morning.").type(.detail).foregroundStyle(Color.muted)
            }
        } else { WaitingRows(count: 1, hasPicture: false) }
    }
    static func told(_ m: Int) -> Text { m < 60 ? Text("\(m) minutes before") : m < 1440 ? Text("\(m / 60) hours before") : Text("\(m / 1440) days before") }
    private func field(_ hint: LocalizedStringResource, _ text: Binding<String>, _ most: Int) -> some View {
        TextField(text: text, axis: .vertical) { Text(hint) }.type(.body).lineLimit(1...5).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox()
            .onChange(of: text.wrappedValue) { if text.wrappedValue.count > most { text.wrappedValue = String(text.wrappedValue.prefix(most)) } }
    }
    private func save() {
        isBusy = true; trouble = nil
        Task {
            do { try await model.day.save(draft); if Knocks.shared.status == .notDetermined { await Knocks.shared.ask(); model.day.show() }; dismiss() } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

/// One line that leads to the quiet hours and says how they stand.
private struct QuietHoursLine: View {
    @Environment(AppModel.self) private var model
    @State private var opens = false
    var body: some View {
        if let u = model.saved?.user {
            Button { opens = true } label: {
                LinkRow(symbol: "moon.fill", subject: .ict, title: "Quiet hours") { if let a = u.quietStart, let b = u.quietEnd { Text("Nothing rings from \(Text(verbatim: String(a.prefix(5)))) to \(Text(verbatim: String(b.prefix(5))))") } else { Text("Off") } }
            }
            .buttonStyle(.plain).rows().accessibilityIdentifier("quiet-hours")
            .sheet(isPresented: $opens) { List { QuietHours() }.scrollContentBackground(.hidden).background(Color.paper).presentationDetents([.medium]).presentationDragIndicator(.visible) }
        }
    }
}

/// Also a part of Settings, Notifications. Kept on the account, so the website has them too.
struct QuietHours: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let u = model.saved?.user, isOn = u?.quietStart != nil
        Section {
            Toggle(isOn: Binding { isOn } set: { model.change(.quiet, to: $0 ? .text("22:00-07:00") : .nothing); if !$0 { model.day.show() } }) { Text("Quiet hours").type(.body) }.accessibilityIdentifier("quiet")
            if isOn {
                DatePicker(selection: time(u?.quietStart ?? "22:00") { put($0, u?.quietEnd ?? "07:00") }, displayedComponents: .hourAndMinute) { Text("From").type(.body) }
                DatePicker(selection: time(u?.quietEnd ?? "07:00") { put(u?.quietStart ?? "22:00", $0) }, displayedComponents: .hourAndMinute) { Text("Until").type(.body) }
            }
        } footer: { Text("Reminders that fall in quiet hours wait until they end.").type(.caption).foregroundStyle(Color.muted) }
        .listRowBackground(Color.card)
    }
    /// The server takes no quiet hours that end when they begin.
    private func put(_ from: String, _ to: String) { let a = String(from.prefix(5)), b = String(to.prefix(5)); if a != b { model.change(.quiet, to: .text("\(a)-\(b)")) } }
    private func time(_ s: String, _ set: @escaping (String) -> Void) -> Binding<Date> {
        let c = Calendar(identifier: .gregorian), p = s.split(separator: ":").compactMap { Int($0) }
        return Binding { c.date(bySettingHour: p.first ?? 22, minute: p.count > 1 ? p[1] : 0, second: 0, of: .now) ?? .now } set: { let d = c.dateComponents([.hour, .minute], from: $0); set(String(format: "%02d:%02d", d.hour!, d.minute!)) }
    }
}

/// How many reviews and new questions a day at most. Kept on the account.
struct DailyLimits: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let u = model.saved?.user
        List {
            Section {
                limit("Reviews a day", .reviewCap, u?.reviewCap, [10, 20, 30, 40, 50, 75, 100, 150, 200, 300, 500])
                limit("New questions a day", .newCap, u?.newCap, [5, 10, 15, 20, 30, 40, 50, 75, 100, 200])
            } footer: { Text("A limit never changes what is due: the number stays the same everywhere. Practice you start on a chapter has no limit.").type(.caption).foregroundStyle(Color.muted) }
            .listRowBackground(Color.card)
        }
        .scrollContentBackground(.hidden).background(Color.paper).navigationTitle(Text("Daily limits")).navigationBarTitleDisplayMode(.inline)
    }
    private func limit(_ name: LocalizedStringResource, _ s: Setting, _ now: Int?, _ steps: [Int]) -> some View {
        Picker(selection: Binding { now } set: { model.change(s, to: $0.map(SettingValue.number) ?? .nothing) }) {
            Text("No limit").tag(Int?.none)
            ForEach(Set(steps + [now].compactMap { $0 }).sorted(), id: \.self) { Text($0, format: .number).tag(Int?.some($0)) }
        } label: { Text(name).type(.body) }
        .accessibilityIdentifier("limit-\(s.rawValue)")
    }
}
