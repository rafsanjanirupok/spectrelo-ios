import SpectreloCore
import SwiftUI

/// Ready plans: what the student follows, and what can be started.
struct ReadyPlansPage: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let plan = model.planner
        SmallPage(title: "Ready study plans", line: Text("Plans we made, for you to follow")) {
            if plan.isMadeUp, !model.isDemo { SampleNote() }
            PlanStatus()
            if let r = plan.ready {
                if !r.mine.isEmpty { SectionTitle(title: "Yours") }
                ForEach(r.mine) { p in
                    ReadyNotice(plan: p, end: nil)
                    NavigationLink(value: PlanPlace.readyPlan(p.id)) { PlanProgressRow(name: p.name, part: p.part, line: ReadyRow.line(p)) }.buttonStyle(.plain).rows().accessibilityIdentifier("ready-\(p.id)")
                }
                if !r.offered.isEmpty { SectionTitle(title: "Plans you can start"); ForEach(r.offered) { o in OfferCard(offer: o) } }
                if r.mine.isEmpty, r.offered.isEmpty { PlanEmpty(title: "No ready plans now", line: "A plan of your batch, or one we offer to everyone, stands here when there is one.") }
            } else if plan.trouble == nil { WaitingRows() }
        }
        .refreshable { await load() }.task { await load() }
    }
    private func load() async { await model.planner.arrive { await model.day.load() } }
}
enum ReadyRow {
    static func line(_ r: ReadyPlan) -> Text {
        switch r.state {
        case .paused: Text("Paused")
        case .ended: Text("Ended")
        case .running: r.day == 0 ? Text("Begins on \(Text(plan: r.start, .dateTime.day().month(.wide)))") : Text("Day \(r.day) of \(r.days)")
        }
    }
}
/// Look first, then start: its line about itself and its length are all the server tells before.
private struct OfferCard: View {
    let offer: ReadyPlan.Offer
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(verbatim: offer.name).type(.headline).foregroundStyle(Color.ink); Text("\(offer.days) days").type(.detail, digits: true).foregroundStyle(Color.muted)
                if let n = offer.note, !n.isEmpty { Text(verbatim: n).type(.body).foregroundStyle(Color.muted) }
            }
            PlanButton(title: "Start this plan") { try await model.planner.start(offer); await model.day.load() }.accessibilityIdentifier("ready-start-\(offer.id)")
        }
        .card()
    }
}

/// What the student has to know about a plan now: it is paused, it moved, or it does not fit any more.
struct ReadyNotice: View {
    let plan: ReadyPlan, end: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        if plan.state == .paused {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("\(plan.name) is paused").type(.headline).foregroundStyle(Color.ink); Text("Nothing is due until you go on.").type(.body).foregroundStyle(Color.muted)
                PlanButton(title: "Go on") { try await press(.resume) }.accessibilityIdentifier("ready-resume")
            }
            .card()
        } else if let s = plan.stuck {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("\(plan.name) does not fit any more").type(.headline).foregroundStyle(Color.ink)
                Text("Days the rest needs: \(s.need). Days left: \(s.left).").type(.body, digits: true).foregroundStyle(Color.ink)
                if let end { Text("The end is \(Text(plan: end, .dateTime.day().month(.wide))).").type(.body).foregroundStyle(Color.ink) }
                Text("Nothing was moved and nothing was taken out.").type(.detail).foregroundStyle(Color.muted)
                if let b = s.busiest { Text("Fitted in, the fullest day takes \(Text(planMinutes: b)).").type(.detail).foregroundStyle(Color.muted); PlanButton(title: "Fit the rest into the days left") { try await press(.fit) } }
                PlanButton(title: "Leave it as it is", isMain: false) { try await press(.leave) }
            }
            .card()
        } else if let n = plan.notice {
            VStack(alignment: .leading, spacing: Space.m) {
                Text(verbatim: plan.name).type(.headline).foregroundStyle(Color.ink)
                VStack(alignment: .leading, spacing: 0) {
                    switch n.kind { case "missed": Text("You missed some days, so the rest moved. Days moved: \(n.by)"); case "paused": Text("The plan moved for your pause. Days moved: \(n.by)"); case "back": Text("It is open again, and the plan moved. Days moved: \(n.by)"); default: Text("The plan moved. Days moved: \(n.by)") }
                    n.kind == "missed" ? Text("Day \(n.day) is for today.") : Text("You go on with day \(n.day).")
                }
                .type(.body, digits: true).foregroundStyle(Color.muted)
                if n.canUndo { PlanButton(title: "Undo", isMain: false) { try await press(.undo) } }
                PlanButton(title: "Close this message", isMain: false) { try await press(.seen) }
            }
            .card()
        }
    }
    private func press(_ p: ReadyPress) async throws { await model.day.load(); try await model.planner.press(p, on: plan.id); await model.day.load() }
}

struct ReadyPlanDetail: View {
    let id: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var earlier = false
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let plan = model.planner, page = plan.readyPages[id]
        SmallPage(title: page.map { TypeStyle.own($0.card.name) } ?? "Study plan", line: page.map { ReadyRow.line($0.card) } ?? Text(verbatim: "")) {
            PlanStatus()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let page {
                let c = page.card, over = page.list.filter { ($0.date ?? "9") < page.today }, coming = page.list.filter { ($0.date ?? "9") >= page.today }
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("\(c.done) of \(c.total) done").type(.headline, digits: true).foregroundStyle(Color.ink); ProgressLine(part: c.part)
                    Text("The last day is \(Text(plan: c.last, .dateTime.day().month(.wide)))").type(.detail).foregroundStyle(Color.muted)
                    if let n = page.note, !n.isEmpty { Text(verbatim: n).type(.body).foregroundStyle(Color.ink) }
                    if c.state == .ended { Text("You do not have this batch now. What you finished stays here.").type(.body).foregroundStyle(Color.muted) }
                }
                .card()
                ReadyNotice(plan: c, end: page.end)
                if page.canStartOver, page.lateDays > 0 {
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text("Some days were over when you came, so you are on the same day as everyone. Days over: \(page.lateDays)").type(.body).foregroundStyle(Color.ink)
                        PlanButton(title: "Start from day 1 instead", isMain: false) { try await model.planner.press(.fromStart, on: id); await model.day.load() }
                    }
                    .card()
                }
                if !over.isEmpty { Button { withAnimation(Motion.settle) { earlier.toggle() } } label: { (earlier ? Text("Show less") : Text("Earlier days: \(over.count)")).type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                ForEach(Array((earlier ? over + coming : coming).enumerated()), id: \.offset) { _, d in ReadyDay(day: d, today: page.today, isHeld: c.state != .running) }
                if c.state == .running { VStack(alignment: .leading, spacing: Space.s) { PlanButton(title: "Pause the plan", isMain: false) { await model.day.load(); try await model.planner.press(.pause, on: id); await model.day.load() }.accessibilityIdentifier("ready-pause"); Text("Nothing is due while it is paused. When you go on, what is not finished moves later. Live classes and exams keep their dates.").type(.detail).foregroundStyle(Color.muted) } }
                Button(role: .destructive) { asks = true } label: { Text("Stop this plan").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("ready-stop")
                    .confirmationDialog(Text("Stop this plan?"), isPresented: $asks, titleVisibility: .visible) { Button("Stop this plan", role: .destructive) { trouble = nil; Task { do { try await plan.delete(plan: c.plan); await model.day.load(); dismiss() } catch { trouble = SignInTrouble(error, google: false) } } } } message: { Text("Its sessions leave your days. You can take it back right after.") }
            } else if let t = plan.trouble { TroubleCard(trouble: t) { Task { await plan.loadReady(id) } } } else { WaitingRows() }
        }
        .refreshable { await model.day.load(); await plan.loadReady(id) }.task { await plan.loadReady(id) }
    }
}
private struct ReadyDay: View {
    let day: ReadyPlanPage.Day, today: String, isHeld: Bool
    @Environment(AppModel.self) private var model
    var body: some View {
        let plan = model.planner
        HStack(alignment: .firstTextBaseline) {
            (day.date == today ? Text("Today") : day.date.map { Text(plan: $0, .dateTime.weekday(.wide).day().month(.wide)) } ?? Text("No date")).type(.heading).foregroundStyle(day.date == today ? Color.brand : .ink).accessibilityAddTraits(.isHeader)
            Spacer(); if let n = day.day { Text("Day \(n)").type(.detail, digits: true).foregroundStyle(Color.muted) }
        }
        .padding(.top, Space.s)
        VStack(spacing: 0) {
            ForEach(day.items) { i in
                let done = plan.isDone(i.id, i.isDone)
                HStack(spacing: 0) {
                    Button { plan.tick(i.id, !done) } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(done ? Color.brand : .muted).contentTransition(.symbolEffect(.replace))
                            VStack(alignment: .leading, spacing: 0) {
                                Text(verbatim: i.title).type(.headline).foregroundStyle(done ? Color.muted : .ink)
                                FlowRow(spacing: Space.s) { Text(kind(i.kind)); if let t = i.time { Text(planTime: t) }; if let m = i.minutes { Text("\(m) min") }; if !i.isOpen, i.kind != "note", !done { Text("Not open to you now").foregroundStyle(Color.wrong) } }.type(.detail, digits: true).foregroundStyle(Color.muted)
                                if let n = i.note, !n.isEmpty { Text(verbatim: n).type(.detail).foregroundStyle(Color.muted) }
                            }
                            .multilineTextAlignment(.leading)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
                    }
                    .buttonStyle(.plain).disabled(isHeld).accessibilityAddTraits(done ? .isSelected : []).accessibilityIdentifier("ready-item-\(i.id)")
                    if i.isOpen, !done, i.kind != "note" { OpenStep(id: i.id, title: i.title) }
                }
                if i.id != day.items.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
    private func kind(_ k: String) -> LocalizedStringResource { switch k { case "ebook": "Ebook"; case "bank_set": "Exam set"; case "practice": "MCQ exam"; case "exam": "Exam"; case "live": "Live class"; case "lesson": "Lesson"; default: "To do" } }
}
