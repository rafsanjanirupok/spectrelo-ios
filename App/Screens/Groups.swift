import SpectreloCore
import SwiftUI

/// Study groups of a class: one's own first, then those one can join.
struct GroupsPage: View {
    let desk: ClassDesk
    @Environment(AppModel.self) private var model
    @State private var opened: StudyGroup?
    @State private var starts = false
    @State private var say = Say()
    @State private var began = false
    var body: some View {
        SmallPage(title: "Study groups", line: Text("Anyone in the class can join a group. Only the people in it read what is written there.")) {
            FetchedPart(part: desk.groups, again: desk.loadGroups) { all in
                let mine = all.filter(\.isJoined), others = all.filter { !$0.isJoined }
                if all.isEmpty { EmptyCard(symbol: "person.3", words: "No groups yet. Start one, and your classmates can join.") }
                if !mine.isEmpty { SectionTitle(title: "Your groups", isFirst: true); rows(mine) }
                if !others.isEmpty { SectionTitle(title: "Other groups in this class", isFirst: mine.isEmpty); rows(others) }
                Button { starts = true } label: { Label("Start a group", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("start-group")
            }
        }
        .navigationDestination(item: $opened) { GroupView(table: desk.table($0.id)) }
        .alert(Text("Start a group"), isPresented: $starts) {
            TextField(text: desk.draft("group")) { Text("Name of the group") }.accessibilityIdentifier("group-name")
            Button("Start group") { start() }.accessibilityIdentifier("start-now"); Button("Cancel", role: .cancel) {}
        } message: { Text("Everyone in the class sees this name, and that you started it.") }
        .refreshable { await desk.loadGroups() }.says(say)
        .task { await desk.loadGroups(); if !began { began = true; if model.isDemo, UserDefaults.standard.string(forKey: "screen") == "class-group" { opened = desk.groups.value?.first } } }
    }
    private func rows(_ all: [StudyGroup]) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { g in
                Button { opened = g } label: {
                    LinkRow(symbol: "person.3.fill", subject: Subject(written: g.name), title: TypeStyle.own(g.name)) { if g.isFull, !g.isJoined { Text("Full, \(g.people) people") } else { Text("People: \(g.people)") } }
                }
                .accessibilityIdentifier("group-\(g.id)")
                if g.id != all.last?.id { RowLine(inset: 72) }
            }
        }
        .buttonStyle(.plain).rows()
    }
    private func start() {
        let name = String((desk.drafts["group"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(80))
        guard name.count >= 2 else { say("A name has at least two letters."); return }
        Task { do { let g = try await desk.start(group: name); desk.drafts["group"] = nil; opened = g } catch { say(error) } }
    }
}

/// One group. From outside: who is in it and the way in. From inside: its messages.
struct GroupView: View {
    let table: GroupDesk
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var say = Say()
    @State private var isBusy = false
    @State private var leaves = false
    @State private var closes = false
    @State private var part = GroupPart.talk
    @State private var showsPeople = false
    @State private var trouble: SignInTrouble?
    private var desk: ClassDesk { table.desk }
    var body: some View {
        Group {
            if let g = table.group { if g.isJoined { inside(g) } else { outside(g) } } else { SmallPage(title: "Study groups", line: Text(verbatim: desk.room.name)) { EmptyCard(symbol: "person.3", words: "This study group is no longer here. It may have been closed.") } }
        }
        .toolbar {
            if let g = table.group {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if g.isJoined { Button("People", systemImage: "person.2") { showsPeople = true }.accessibilityIdentifier("group-people") }
                    if g.isJoined { Button("Leave group", systemImage: "rectangle.portrait.and.arrow.right") { leaves = true }.accessibilityIdentifier("leave-group") }
                    if g.mayClose { Button("Close group", systemImage: "xmark.bin", role: .destructive) { closes = true }.accessibilityIdentifier("close-group") }
                    if !g.isMine { ThingMenu(thing: .group(g.id), name: nil, isMine: false, desk: desk, say: $say) }
                }
            }
        }
        .confirmationDialog(Text("Leave this group?"), isPresented: $leaves, titleVisibility: .visible) { Button("Leave group", role: .destructive) { Task { do { try await table.leave(); dismiss() } catch { say(error) } } } } message: { Text("What you wrote stays in the group. You can join again while there is room.") }
        .confirmationDialog(Text("Close this group for everyone?"), isPresented: $closes, titleVisibility: .visible) { Button("Close group", role: .destructive) { Task { do { try await table.close(); dismiss() } catch { say(error) } } } } message: { Text("Its messages, to-dos and times go for everyone, and you cannot bring them back.") }
        .sheet(isPresented: $showsPeople) { NavigationStack { SmallPage(title: "People", line: Text(verbatim: table.group?.name ?? "")) { people }.toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { showsPeople = false } } } }.presentationDetents([.medium, .large]) }
        // New messages come by themselves while the group is on the screen, as often as on the website.
        .task(id: phase == .active) { guard phase == .active else { return }; repeat { await table.load(); try? await Task.sleep(for: .seconds(30)) } while !Task.isCancelled }
        .says(say)
    }
    private var people: some View {
        FetchedPart(part: table.people, again: table.load) { all in
            VStack(spacing: 0) {
                ForEach(all) { m in
                    HStack(spacing: Space.m) {
                        NameMark(name: m.name); Text(verbatim: m.name).type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0)
                        if m.isMe { Text("You").type(.detail).foregroundStyle(Color.muted) } else if m.isInCharge { Text("In charge").type(.detail).foregroundStyle(Color.brand) }
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .combine)
                    if m.id != all.last?.id { RowLine(inset: 72) }
                }
            }
            .rows()
        }
    }
    private func outside(_ g: StudyGroup) -> some View {
        SmallPage(title: TypeStyle.own(g.name), line: g.startedBy.map { Text("Started by \(Text(verbatim: $0.alone))") } ?? Text(verbatim: desk.room.name)) {
            if g.isFull { EmptyCard(symbol: "person.3.fill", words: "This group is full. You can join when someone leaves.") } else {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("You will see everything in the group, also what was written before you came, and the group sees that you joined.").type(.body).foregroundStyle(Color.muted)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { join() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Join this group") } }.buttonStyle(MainButton()).disabled(isBusy).accessibilityIdentifier("join-group")
                }
                .card()
            }
            SectionTitle(title: "People", trailing: Text(g.people, format: .number)); people
        }
    }
    private func inside(_ g: StudyGroup) -> some View {
        ScrollView {
            VStack(spacing: Space.s) {
                Picker(selection: $part) { ForEach(GroupPart.allCases, id: \.self) { Text($0.name).tag($0) } } label: { Text("Parts of the group") }.pickerStyle(.segmented).padding(.bottom, Space.s).accessibilityIdentifier("group-parts")
                switch part { case .talk: talk; case .todo: GroupTasksPart(table: table, say: $say); case .times: GroupTimesPart(table: table, say: $say) }
            }
            .page()
        }
        .defaultScrollAnchor(part == .talk ? .bottom : .top).scrollDismissesKeyboard(.interactively).background(Color.paper).navigationTitle(Text(verbatim: g.name)).navigationBarTitleDisplayMode(.inline).toolbarVisibility(.hidden, for: .tabBar)
        .foot { if part == .talk { Composer(table: table) } }
    }
    private var talk: some View {
                FetchedPart(part: table.talk, again: table.load) { t in
                    if t.hasMore { Button { Task { do { try await table.older() } catch { say(error) } } } label: { Text("Show older messages").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap) } }
                    if t.lines.isEmpty { EmptyCard(symbol: "bubble.left.and.bubble.right", words: "No messages yet. Write the first one.") }
                    ForEach(t.lines) { l in
                        switch l {
                        case .message(let m): MessageRow(message: m, table: table, say: $say)
                        case .came(let v): move(v.isMe ? Text("You joined") : Text("\(Text(verbatim: (v.name ?? "—").alone)) joined"))
                        case .left(let v): move(Text("\(Text(verbatim: (v.name ?? "—").alone)) left the group"))
                        }
                    }
                }
    }
    private func move(_ t: Text) -> some View { t.type(.caption).foregroundStyle(Color.muted).frame(maxWidth: .infinity) }
    private func join() { isBusy = true; trouble = nil; Task { do { try await table.join() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}

private struct MessageRow: View {
    let message: GroupMessage, table: GroupDesk
    @Binding var say: Say
    var body: some View {
        let m = message
        if let h = m.hidden { HiddenLine(id: h, name: m.author, desk: table.desk, say: $say).padding(.horizontal, Space.m) } else {
            HStack(alignment: .top, spacing: 0) {
                if m.isMine { Spacer(minLength: Space.xl) }
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack(spacing: Space.s) {
                        if !m.isMine { WriterText(name: m.author).type(.detail).foregroundStyle(Color.ink) }
                        if let at = m.at { Text(at, format: .relative(presentation: .named)).type(.caption).foregroundStyle(Color.muted) }
                    }
                    if let b = m.body { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled) } else { Text("Message removed").type(.body).foregroundStyle(Color.muted) }
                }
                .padding(.vertical, Space.s).padding(.leading, Space.l).accessibilityElement(children: .combine)
                if !m.isMine || m.mayRemove { ThingMenu(thing: .message(m.id, in: table.id), name: m.author, isMine: m.isMine, desk: table.desk, say: $say, removal: "Remove this message?", remove: only(m.mayRemove) { try await table.remove(m.id) }) } else { Spacer(minLength: Space.l).frame(width: Space.l) }
                if !m.isMine { Spacer(minLength: Space.xl) }
            }
            .background(alignment: .center) { HStack(spacing: 0) { if m.isMine { Color.clear.frame(width: Space.xl) }; RoundedRectangle(cornerRadius: Size.inner).fill(m.isMine ? Color.brand.opacity(0.16) : .card); if !m.isMine { Color.clear.frame(width: Space.xl) } } }
            .accessibilityElement(children: .contain).accessibilityIdentifier("message-\(m.id)")
        }
    }
}

private struct Composer: View {
    let table: GroupDesk
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let draft = table.desk.draft("group-\(table.id)"), words = draft.wrappedValue.trimmingCharacters(in: .whitespacesAndNewlines)
        VStack(alignment: .leading, spacing: Space.xs) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            HStack(alignment: .bottom, spacing: Space.s) {
                TextField(text: draft, axis: .vertical) { Text("Your message") }.type(.body).lineLimit(1...5).padding(.horizontal, Space.l).padding(.vertical, Space.m).frame(minHeight: Size.button).glassEffect(.regular, in: .rect(cornerRadius: Size.inner))
                    .onChange(of: draft.wrappedValue) { _, now in if now.count > 2000 { draft.wrappedValue = String(now.prefix(2000)) } }.accessibilityIdentifier("message")
                Button { send(words) } label: { Group { if isBusy { ProgressView().tint(Color.onBrand) } else { Image(systemName: "arrow.up").font(.headline) } }.foregroundStyle(Color.onBrand).frame(width: Size.button, height: Size.button).background(Color.brand, in: .circle) }
                    .buttonStyle(PressStyle()).disabled(isBusy || words.isEmpty).opacity(words.isEmpty ? 0.45 : 1).accessibilityLabel(Text("Send")).accessibilityIdentifier("send")
            }
        }
    }
    private func send(_ words: String) {
        isBusy = true; trouble = nil; let key = "group-\(table.id)"
        Task { do { try await table.say(words); table.desk.drafts[key] = nil } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
