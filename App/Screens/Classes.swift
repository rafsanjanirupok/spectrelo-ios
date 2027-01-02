import SpectreloCore
import SwiftUI

/// The student's classes, and the way into another one.
struct ClassesPage: View {
    /// From an invite link: the join page opens with it.
    var code: String?
    @Environment(AppModel.self) private var model
    @State private var opened: ClassRoom?
    @State private var joins = false
    @State private var starts = false
    @State private var say = Say()
    @State private var began = false
    @State private var first: ClassPart?
    /// The pictures and the tests open one page of the first class at once.
    private var asked: String? { UserDefaults.standard.string(forKey: "screen").flatMap { $0.hasPrefix("class") ? $0 : nil } }

    var body: some View {
        ClassesDoor {
            let classes = model.classes
            SmallPage(title: "My classes", line: Text("Notices, routine, files and questions of each class")) {
                if classes.isMadeUp, !model.isDemo { SampleNote() }
                FetchedPart(part: classes.all, again: classes.load) { all in
                    if all.isEmpty { nothing } else {
                        VStack(spacing: 0) {
                            ForEach(all) { c in
                                Button { first = nil; opened = c } label: { ClassRow(room: c) }.buttonStyle(.plain).accessibilityIdentifier("class-\(c.id)")
                                if c.id != all.last?.id { RowLine(inset: 72) }
                            }
                        }
                        .rows()
                        Button { joins = true } label: { Label("Join a class", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("join-class")
                        startButton
                    }
                }
                LiveSoonPart()
            }
            .refreshable { await classes.load(); await classes.loadLive() }
            .task { await classes.load(); begin(); await classes.loadLive() }
        }
        .navigationDestination(item: $opened) { ClassView(desk: model.classes.desk($0), first: first) }
        .sheet(isPresented: $starts) { ClassDetailsSheet { r in first = nil; opened = r } }
        .sheet(isPresented: $joins) { JoinSheet { came($0, $1) } }
        .says(say)
    }
    private var nothing: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Image(systemName: "person.3.fill").font(.largeTitle).foregroundStyle(Color.brand).accessibilityHidden(true)
            Text("You are not in a class yet").type(.heading).foregroundStyle(Color.ink)
            Text("Your class rep has a code or an invite link. With it you see the notices, the routine and the files of your class, and you can ask your classmates.").type(.body).foregroundStyle(Color.muted)
            Button { joins = true } label: { Text("Join a class") }.buttonStyle(MainButton()).accessibilityIdentifier("join-class")
            Text("Does your class have no class rep on Spectrelo yet? Start it yourself and invite the others.").type(.body).foregroundStyle(Color.muted)
            startButton
        }
        .card()
    }
    private var startButton: some View { Button { starts = true } label: { Text("Start a class") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("start-class") }
    private func begin() {
        guard !began else { return }
        began = true
        if let code { model.classes.code = code; joins = true; return }
        guard let asked, asked != "classes" else { return }
        if asked == "class-join" { joins = true } else { first = ClassPart(screen: asked); opened = model.classes.all.value?.first }
    }
    private func came(_ j: Joined, _ isNew: Bool) {
        first = nil
        switch j {
        case .room(let r): if !isNew { say("You are in this class already.") }; opened = r
        case .course(let id, _): Task { await model.courses.load(); model.courses.isChosen = true; model.courses.opens = model.courses.course(id); model.showsYou = false; model.tab = .books }
        }
    }
}

struct ClassRow: View {
    let room: ClassRoom
    var body: some View {
        HStack(spacing: Space.m) {
            Image(systemName: "person.3.fill").font(.footnote.weight(.semibold)).foregroundStyle(Color.night).frame(width: Size.tap, height: Size.tap).background(room.colour.light, in: .circle).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: room.name).type(.headline).foregroundStyle(Color.ink)
                if !room.line.isEmpty { Text(verbatim: room.line).type(.detail).foregroundStyle(Color.muted) } else if let n = room.people { Text("People: \(n)").type(.detail, digits: true).foregroundStyle(Color.muted) }
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
    }
}
extension ClassRoom { var colour: Subject { Subject(written: department ?? name) } }

/// The first classes on Today. The page around it puts the title above.
struct MyClassesPart: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        ClassesDoor {
            let classes = model.classes
            FetchedPart(part: classes.all, again: classes.load) { all in
                VStack(spacing: 0) {
                    ForEach(all.prefix(3)) { c in
                        NavigationLink { ClassView(desk: classes.desk(c)) } label: { ClassRow(room: c) }.accessibilityIdentifier("class-\(c.id)")
                        RowLine(inset: 72)
                    }
                    NavigationLink { ClassesPage() } label: {
                        LinkRow(symbol: all.isEmpty ? "person.badge.plus" : "list.bullet", subject: .english, title: all.isEmpty ? "Join a class" : "All classes") { all.isEmpty ? Text("With a code or link from your class rep") : Text("Open a class or join another") }
                    }
                    .accessibilityIdentifier("my-classes")
                }
                .buttonStyle(.plain).rows()
            }
            .task { if classes.all.value == nil { await classes.load() } }
        }
    }
}

/// A code or a whole invite message: whatever the class rep sent works.
struct JoinSheet: View {
    let came: (Joined, Bool) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var writes: Bool
    var body: some View {
        @Bindable var classes = model.classes
        let isEmpty = InviteCode.find(in: classes.code).isEmpty
        NavigationStack {
            SmallPage(title: "Join a class", line: Text("A code or link from your class rep or from a tutor works here.")) {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Code or invite link").type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
                    TextField(text: $classes.code, axis: .vertical) { Text("Code or invite link") }.type(.heading).lineLimit(1...4).focused($writes).autocorrectionDisabled().textInputAutocapitalization(.characters).keyboardType(.asciiCapable)
                        .padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).environment(\.layoutDirection, .leftToRight).accessibilityIdentifier("code")
                    PasteButton(payloadType: String.self) { if let t = $0.first { model.classes.code = InviteCode.find(in: t); trouble = nil } }.buttonBorderShape(.capsule).tint(.brand).frame(minHeight: Size.tap)
                    Text("Paste the link, or type the eight letters and numbers. Capitals, spaces and dashes do not matter.").type(.detail).foregroundStyle(Color.muted)
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button { join() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Join") } }.buttonStyle(MainButton()).disabled(isBusy || isEmpty).accessibilityIdentifier("join")
                Text("Your classmates see your name. Your marks and your plan stay with you.").type(.detail).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy)
        .onAppear { if classes.code.isEmpty { writes = true } }
        .onChange(of: classes.code) { _, now in if now.contains("\n") { model.classes.code = InviteCode.find(in: now) } } // the return key of a field that grows
    }
    private func join() {
        isBusy = true; trouble = nil
        Task { do { let j = try await model.classes.join(); dismiss(); came(j.joined, j.isNew) } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// The people this student hid, from every class. Also for Settings.
struct HiddenPeoplePage: View {
    @Environment(AppModel.self) private var model
    @State private var say = Say()
    @State private var busy: String?
    var body: some View {
        ClassesDoor {
            let classes = model.classes
            SmallPage(title: "People I have hidden", line: Text("You do not see what they write in study groups, questions, answers and polls. They are not told.")) {
                FetchedPart(part: classes.hidden, again: classes.loadHidden) { all in
                    if all.isEmpty { EmptyCard(symbol: "eye", words: "You have not hidden anyone.") } else {
                        VStack(spacing: 0) {
                            ForEach(all) { p in
                                HStack(spacing: Space.m) {
                                    NameMark(name: p.name); Text(verbatim: p.name).type(.headline).foregroundStyle(Color.ink)
                                    Spacer(minLength: 0)
                                    Button { free(p) } label: { if busy == p.id { ProgressView() } else { Text("Stop hiding").type(.headline).foregroundStyle(Color.brand) } }
                                        .frame(minHeight: Size.tap).disabled(busy != nil).accessibilityLabel(Text("Stop hiding \(Text(verbatim: p.name.alone))")).accessibilityIdentifier("unhide-\(p.id)")
                                }
                                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row)
                                if p.id != all.last?.id { RowLine(inset: 72) }
                            }
                        }
                        .rows()
                    }
                }
            }
            .refreshable { await classes.loadHidden() }.task { await classes.loadHidden() }
        }
        .says(say)
    }
    private func free(_ p: HiddenPerson) { busy = p.id; Task { do { try await model.classes.unhide(p.id); say("You see what they write again.") } catch { say(error) }; busy = nil } }
}
