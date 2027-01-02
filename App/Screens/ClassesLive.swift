import SpectreloCore
import SwiftUI

/// Live classes of the student's courses in the next seven days. Nothing is drawn when there are none.
struct LiveSoonPart: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let live = model.classes.live
        if let l = live.value, !l.isEmpty { SectionTitle(title: "Live classes"); LiveRows(all: l) }
        else if let t = live.trouble, model.classes.all.trouble == nil { SectionTitle(title: "Live classes"); TroubleCard(trouble: t) { Task { await model.classes.loadLive() } } }
    }
}

/// On Today: a class that runs now or starts within the hour, with the way in.
struct LiveNowPart: View {
    let now: Date
    @Environment(AppModel.self) private var model
    var body: some View {
        let near = model.classes.owner != ClassesModel.owner(in: model) ? [] : (model.classes.live.value ?? []).filter { l in switch l.state(at: now) { case .live, .open: true; case .scheduled: l.starts.timeIntervalSince(now) <= 3600; default: false } }
        if !near.isEmpty { LiveRows(all: near).accessibilityElement(children: .contain).accessibilityIdentifier("live-near") }
    }
}

/// The live classes of one course, for the course's own page.
struct LiveClassesPart: View {
    let course: String
    @Environment(AppModel.self) private var model
    @State private var live = Fetched<[LiveClass]>()
    var body: some View {
        ClassesDoor {
            FetchedPart(part: live, again: load) { all in
                if all.isEmpty { EmptyCard(symbol: "video", words: "No live classes yet. When your tutor plans one, its day and hour stand here.") } else { LiveRows(all: all) }
            }
            .task(id: course) { await load() }
        }
    }
    private func load() async { do { live = .init(value: try await model.classes.ask { try await $0.live(in: course, token: $1) }) } catch { live.trouble = SignInTrouble(error, google: false) } }
}

private struct LiveRows: View {
    let all: [LiveClass]
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    var body: some View {
        TimelineView(.everyMinute) { t in
            let soon = all.filter { $0.ends > t.date && $0.state(at: t.date) != .ended }.sorted { $0.starts < $1.starts }, past = all.filter { l in !soon.contains(l) }.sorted { $0.starts > $1.starts }
            VStack(alignment: .leading, spacing: Space.m) {
                ForEach(soon) { card($0, t.date) }
                if !past.isEmpty { Text("Earlier").type(.headline).foregroundStyle(Color.muted).accessibilityAddTraits(.isHeader); ForEach(past) { card($0, t.date) } }
                if model.zone.secondsFromGMT() != TimeZone.current.secondsFromGMT() { Text("Times are those of your account: \(Text(verbatim: (model.zone.localizedName(for: .generic, locale: locale) ?? model.zone.identifier).alone))").type(.caption).foregroundStyle(Color.muted) }
            }
        }
    }
    private func card(_ l: LiveClass, _ now: Date) -> some View {
        let s = l.state(at: now)
        return VStack(alignment: .leading, spacing: Space.xs) {
            HStack(alignment: .firstTextBaseline, spacing: Space.s) {
                Text(verbatim: l.title).type(.headline).foregroundStyle(Color.ink)
                Spacer(minLength: 0)
                switch s {
                case .live: Text("Live now").type(.caption).foregroundStyle(Color.wrong)
                case .cancelled: Text("Cancelled").type(.caption).foregroundStyle(Color.muted)
                default: EmptyView()
                }
            }
            if let c = l.courseName { Text(verbatim: c).type(.detail).foregroundStyle(Color.muted) }
            Text("\(Text(l.starts, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute().in(model.zone))), \(l.minutes) min").type(.detail, digits: true).strikethrough(s == .cancelled).foregroundStyle(Color.muted)
            if let n = l.note { Text(verbatim: n).type(.body).foregroundStyle(Color.ink) }
            switch s {
            case .host_gone: Text("Not available: the tutor can no longer run this class.").type(.detail).foregroundStyle(Color.muted)
            case .taken_down: Text("This live class was taken down.").type(.detail).foregroundStyle(Color.muted)
            case .ended: if let r = l.recording { Label { Text("Recording: \(Text(verbatim: r.alone))") } icon: { Image(systemName: "play.rectangle") }.type(.detail).foregroundStyle(Color.ink) }
            case .live, .open:
                if let c = l.course { JoinLive(id: l.id, course: c, courseName: l.courseName ?? "") }
            case .scheduled: if let o = l.joinOpens { Text("You can join from \(Text(o, format: .dateTime.hour().minute().in(model.zone)))").type(.detail, digits: true).foregroundStyle(Color.muted) }
            default: EmptyView()
            }
        }
        .card(Space.m).accessibilityElement(children: s == .live || s == .open ? .contain : .combine).accessibilityIdentifier("live-\(l.id)")
    }
}

/// The tutor's own meeting, or Spectrelo's room. The app says where a link leads before the student leaves; it is kept nowhere.
struct JoinLive: View {
    let id: String, course: String, courseName: String
    private struct Room: Identifiable { let id = UUID(); let pass: LiveRoomPass; init(_ p: LiveRoomPass) { pass = p } }
    @State private var room: Room?
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var isAsking = false
    @State private var meeting: URL?
    @State private var trouble: LocalizedStringResource?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Button(action: ask) { if isAsking { ProgressView().tint(Color.onBrand) } else { Text("Join") } }.buttonStyle(MainButton()).disabled(isAsking).accessibilityIdentifier("join-\(id)")
            if let trouble { Text(trouble).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("join-trouble") }
        }
        .padding(.top, Space.xs)
        .fullScreenCover(item: $room) { LiveRoomPage(pass: $0.pass, course: course, courseName: courseName) }
        .alert(Text("Join the live class"), isPresented: Binding { meeting != nil } set: { if !$0 { meeting = nil } }, presenting: meeting) { u in
            Button("Open the meeting") { openURL(u) }
            Button("Cancel", role: .cancel) {}
        } message: { u in let host = (u.host() ?? "").alone; Text("You are leaving Spectrelo for \(host).") }
    }
    private func ask() {
        isAsking = true; trouble = nil
        Task {
            do {
                switch try await model.classes.ask({ [id, course] in try await $0.join(live: id, in: course, token: $1) }) { case .meeting(let u): meeting = u; case .room(let p): room = Room(p) }
            } catch {
                if (error as? APIError)?.problem?.code == "not_open" { trouble = "This live class is not open to join right now." }
                else if let t = SignInTrouble(error, google: false) { trouble = t.fromServer.map(TypeStyle.own) ?? t.words ?? "That did not work. Try again." }
            }
            isAsking = false
        }
    }
}
