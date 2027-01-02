import SpectreloCore
import SwiftUI

extension BoardPeriod {
    var name: LocalizedStringResource { switch self { case .hour: "This hour"; case .day: "Today"; case .week: "This week"; case .month: "This month"; case .all: "All time" } }
    /// Five of them stand side by side.
    var short: LocalizedStringResource { switch self { case .hour: "Hour"; case .week: "Week"; case .month: "Month"; default: name } }
}
extension BoardLine {
    /// "Place 3, 12 points", with the board and its time: what a door to it says.
    func standing(_ language: String) -> Text? {
        guard let p = me.place else { return nil }
        return Text("\(Text(verbatim: name(in: language))) · \(Text(opensWith.name)): \(Text("place \(p)")), \(Text("\(me.points) points"))")
    }
}

/// The leaderboards open to this student. `first`: the one a page led to. `chapter`: from a result, that chapter alone, of all time.
struct LeaderboardPage: View {
    var first: String?
    var chapter: String?
    @Environment(AppModel.self) private var model
    @State private var list = Loaded<BoardList>()
    @State private var chosen: String?
    var body: some View {
        let l = model.language.rawValue, boards = list.value?.boards ?? []
        let asked = chosen ?? first, board = asked.map { a in boards.first { $0.id == a } } ?? list.value?.first
        SmallPage(title: "Leaderboard", line: Text("One point for each question you get right the first time you meet it.")) {
            if let t = list.trouble { TroubleCard(trouble: t) { Task { await load() } } }
            if let v = list.value {
                if v.isAdmin { Text("You are signed in with an admin account. Admins are not counted on leaderboards.").type(.body).foregroundStyle(Color.ink).card().accessibilityIdentifier("board-admin") }
                if boards.count > 1 {
                    FlowRow(spacing: Space.s) { ForEach(boards) { b in Choice(text: Text(verbatim: b.name(in: l)), isOn: b.id == board?.id) { chosen = b.id }.accessibilityIdentifier("board-\(b.id)") } }
                }
                if let board { BoardView(line: board, chapter: board.id == first && board.hasChapters ? chapter : nil).id(board.id) } else { none(isShut: asked != nil || !boards.isEmpty) }
            } else if list.trouble == nil { WaitingRows(hasPicture: false) }
        }
        .task(id: model.saved?.user.id) { await load() }
    }
    private func none(isShut: Bool) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            (isShut ? Text("That leaderboard is not open for you now.") : Text("No leaderboard is open now")).type(.heading).foregroundStyle(Color.ink)
            Text("You can still take exams in Practice.").type(.body).foregroundStyle(Color.muted)
            NavigationLink { PracticePage() } label: { Text("Go to Practice") }.buttonStyle(MainButton(fill: .paper, text: .ink))
        }
        .card().accessibilityIdentifier("no-board")
    }
    private func load() async { do { list.take(try await model.exams.ask { try await $0.leaderboards(token: $1) }) } catch { list.fail(error) } }
}

/// One board. Everyone is "A student" until they choose to show their first name.
private struct BoardView: View {
    private struct Asked: Hashable { var period: BoardPeriod, part: String?, chapter: String? }
    let line: BoardLine
    @State private var asked: Asked
    @State private var board: Leaderboard?
    @State private var trouble: SignInTrouble?
    @State private var showsName = false
    @State private var isSaving = false
    @Environment(AppModel.self) private var model
    init(line: BoardLine, chapter: String?) {
        self.line = line
        _asked = State(initialValue: Asked(period: chapter != nil && line.periods.contains(.all) ? .all : line.opensWith, part: nil, chapter: chapter))
    }
    private var now: BoardLine { board?.line ?? line }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if !now.isSeen { join } else {
                choices
                if let board { rows(board) } else if trouble == nil { WaitingRows(hasPicture: false) }
            }
            if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } }
        }
        .task(id: asked) { await load(); await waitForNext() }
        .sensoryFeedback(.selection, trigger: asked)
    }

    // MARK: What is asked

    @ViewBuilder private var choices: some View {
        let shown = board?.period ?? asked.period
        if now.periods.count > 1 {
            Picker(selection: Binding { shown } set: { asked.period = $0 }) { ForEach(now.periods, id: \.self) { Text($0.short).tag($0) } } label: { Text("Period") }.pickerStyle(.segmented).accessibilityIdentifier("board-period")
        } else { Text(shown.name).type(.heading).foregroundStyle(Color.ink) }
        if line.hasChapters || line.parts.count > 1 {
            Menu { what } label: {
                HStack(spacing: Space.xs) { part.type(.headline).lineLimit(2).multilineTextAlignment(.leading); Image(systemName: "chevron.down").font(.caption.bold()).accessibilityHidden(true) }
                    .foregroundStyle(Color.ink).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).background(Color.card, in: .capsule)
            }
            .accessibilityIdentifier("board-part")
        }
    }
    @ViewBuilder private var what: some View {
        let l = model.language.rawValue, chapters = line.hasChapters ? model.exams.list?.chapters ?? [] : []
        Button { asked.part = nil; asked.chapter = nil } label: { Text(line.hasChapters ? "All chapters together" : "All subjects") }
        ForEach(line.parts) { p in
            let under = chapters.filter { $0.subject.server == p.id }
            if under.isEmpty { Button { asked.part = p.id; asked.chapter = nil } label: { Text(verbatim: p.name(in: l)) } } else {
                Menu {
                    Button("The whole subject") { asked.part = p.id; asked.chapter = nil }
                    ForEach(under) { c in Button { asked.part = p.id; asked.chapter = c.id } label: { Text(verbatim: c.title) } }
                } label: { Text(verbatim: p.name(in: l)) }
            }
        }
    }
    private var part: Text {
        if let id = asked.chapter { return Text(verbatim: model.exams.list?.chapters.first { $0.id == id }?.title ?? "…") }
        if let id = asked.part, let p = line.parts.first(where: { $0.id == id }) { return Text(verbatim: p.name(in: model.language.rawValue)) }
        return line.hasChapters ? Text("All chapters together") : Text("All subjects")
    }

    // MARK: The answer

    @ViewBuilder private func rows(_ b: Leaderboard) -> some View {
        if let u = b.until {
            let again = Text("It starts again \(Text(u, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())).")
            (b.period == .week ? Text("\(again) \(Text("The week starts on Saturday."))") : again).type(.detail, digits: true).foregroundStyle(Color.muted)
        }
        if !b.isAdmin {
            VStack(alignment: .leading, spacing: 0) {
                if let p = b.me.place {
                    Text("Your place: \(Text(p, format: .number)), with \(Text("\(b.me.points) points"))").type(.headline, digits: true).foregroundStyle(Color.ink)
                    if let s = b.me.seconds { Text("Time taken: \(Text(spent: s))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                } else { Text("You have no points here yet.").type(.headline).foregroundStyle(Color.ink) }
            }
            .card().accessibilityElement(children: .combine).accessibilityIdentifier("board-me")
        }
        if b.rows.isEmpty {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Nobody has points here yet").type(.heading).foregroundStyle(Color.ink)
                Text("Nobody has handed in an exam with points in this time. Be the first.").type(.body).foregroundStyle(Color.muted)
                exam
            }
            .card()
        } else {
            LazyVStack(spacing: 0) {
                ForEach(Array(b.rows.enumerated()), id: \.offset) { i, r in row(r); if i < b.rows.count - 1 { RowLine(inset: 64) } }
            }
            .rows()
        }
        Text("You earn one point for each question you get right the first time it comes up in one of your exams; after that the same question earns nothing.").type(.detail).foregroundStyle(Color.muted)
        Text("The time is the total of the exams that earned the points. It changes nobody’s place.").type(.detail).foregroundStyle(Color.muted)
        if !b.isAdmin {
            Toggle(isOn: Binding { showsName } set: { show($0) }) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Show my first name").type(.headline).foregroundStyle(Color.ink)
                    (showsName ? Text("On: other students see the first word of your name, your points and your total time, and nothing else about you.") : Text("Off: your points and total time are listed, and other students see “A student”.")).type(.detail).foregroundStyle(Color.muted)
                }
            }
            .tint(.brand).disabled(isSaving).padding(.horizontal, Space.l).padding(.vertical, Space.m).rows().accessibilityIdentifier("show-name")
        }
    }
    private func row(_ r: Leaderboard.Row) -> some View {
        let isHigh = (1...3).contains(r.place), name = r.name.map { Text(verbatim: $0) } ?? Text("A student")
        return HStack(spacing: Space.m) {
            Text(r.place, format: .number).type(.headline, digits: true).foregroundStyle(isHigh ? Color.night : .muted).minimumScaleFactor(0.6).lineLimit(1).frame(width: 36, height: 36)
                .background { if isHigh { Circle().fill([Subject.physics, .maths, .biology][r.place - 1].light) } }
            (r.isMe ? Text("\(name) \(Text("(you)"))") : name).type(r.isMe ? .headline : .body).foregroundStyle(r.isMe ? Color.brand : .ink)
            Spacer(minLength: Space.s)
            VStack(alignment: .trailing, spacing: 0) {
                Text("\(r.points) points").type(.headline, digits: true).foregroundStyle(r.isMe ? Color.brand : .ink)
                if let s = r.seconds { Text("in \(Text(spent: s))").type(.detail, digits: true).foregroundStyle(Color.muted) }
            }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
    }
    private var join: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("For students who took part").type(.heading).foregroundStyle(Color.ink)
            Text("Hand in one exam here and you can see this leaderboard.").type(.body).foregroundStyle(Color.muted)
            exam
        }
        .card().accessibilityIdentifier("board-join")
    }
    /// The exams this board counts.
    @ViewBuilder private var exam: some View {
        if line.id == BoardLine.chapters { Button { model.showsYou = false; model.tab = .exams } label: { Text("Take an exam") }.buttonStyle(MainButton()).accessibilityIdentifier("board-exam") }
        else { NavigationLink { BankPageView(page: model.exams.free?.banks.contains { $0.id == line.id } == true ? .freeOf(line.id) : .bankOf(line.id)) } label: { Text("Take an exam") }.buttonStyle(MainButton()).accessibilityIdentifier("board-exam") }
    }

    // MARK: Asking

    private func load() async {
        let a = asked
        do {
            if model.exams.list == nil { Task { await model.exams.load() } } // the names of the chapters
            let b = try await model.exams.ask { try await $0.leaderboard(line.id, period: a.period, part: a.part, chapter: a.chapter, token: $1) }
            guard a == asked, !Task.isCancelled else { return }
            withAnimation(Motion.quick) { board = b; trouble = nil }; if !isSaving { showsName = b.showsName }
        } catch { if a == asked, let t = SignInTrouble(error, google: false) { trouble = t } }
    }
    /// The hour or the day ends while the page is open: then the new one is read.
    private func waitForNext() async {
        while !Task.isCancelled, trouble == nil, let wait = board?.startsAgainIn {
            try? await Task.sleep(for: .seconds(wait)); if !Task.isCancelled { await load() }
        }
    }
    private func show(_ on: Bool) {
        showsName = on; isSaving = true
        Task {
            do { try await model.exams.ask { try await $0.showName(on, token: $1) } } catch { showsName = !on; trouble = SignInTrouble(error, google: false) }
            isSaving = false; if trouble == nil { await load() }
        }
    }
}

/// The way from the exams to their leaderboard. Nothing while that board is off.
struct BoardDoor: View {
    let key: String
    /// Opens on this chapter.
    var chapter: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        if let b = model.exams.boards?.boards.first(where: { $0.id == key }) {
            NavigationLink { LeaderboardPage(first: key, chapter: chapter) } label: { LinkRow(symbol: "trophy.fill", subject: .bangla, title: "Leaderboard") { b.standing(model.language.rawValue) ?? Text("See who has the most points, and your own place.") } }
                .buttonStyle(.plain).accessibilityIdentifier("board-door")
        }
    }
}
extension Text {
    /// "3 min 20 s", and from an hour on without the seconds.
    init(spent s: Int) {
        let units: Set<Duration.UnitsFormatStyle.Unit> = s >= 3600 ? [.hours, .minutes] : [.minutes, .seconds]
        self.init(Duration.seconds(s), format: .units(allowed: units, width: .abbreviated))
    }
}
