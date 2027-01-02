import SpectreloCore
import SwiftUI

// What an approved tutor sees: their courses, and everything they do with one of them. The server alone says who may.

struct TeachingPage: View {
    @Environment(AppModel.self) private var model
    @State private var opened: ClassRoom?
    @State private var starts = false
    @State private var invited = false
    @State private var began = false
    @State private var say = Say()
    var body: some View {
        let user = model.saved?.user
        ClassesDoor {
            SmallPage(title: "Teaching", line: Text("Your own courses: lessons, students and price")) {
                if user?.isTutor == true { courses }
                else if user?.tutorStatus == "suspended" { notice("pause.circle", "Your tutor tools are paused", Text("Your tutor account is suspended, so you cannot create courses or post notices in them. Your students can still read what is there. If you think this is a mistake, write to us.")) }
                else if user?.tutorNeedsPassword == true { notice("key", "Choose a stronger password first", Text("You are an admin, so you can teach here. Tutors need a password of at least 10 characters. Change yours in Settings and you are a tutor at once.")) }
                else {
                    notice("graduationcap", "Tutors join by invitation", Text("The Spectrelo team invites the tutors. If you were sent an invitation, copy the link in that email and add it here."))
                    Button { invited = true } label: { Text("Add my invitation") }.buttonStyle(MainButton()).accessibilityIdentifier("add-invitation")
                }
            }
            .refreshable { await load() }.task { await load(); begin() }
        }
        .navigationDestination(item: $opened) { TaughtCoursePage(desk: model.classes.desk($0)) }
        .sheet(isPresented: $invited) { InvitationSheet { say("You are a tutor now. Create your first course here."); Task { await load() } } }
        .sheet(isPresented: $starts) { StartCourseSheet { opened = $0 } }.says(say)
    }
    private func load() async { await model.refresh(); if model.saved?.user.isTutor == true { await model.classes.loadTaught() } }
    /// The pictures and the tests open the first course at once.
    private func begin() { if !began { began = true; if model.isDemo, UserDefaults.standard.string(forKey: "screen") == "taught" { opened = model.classes.taught.value?.first } } }
    @ViewBuilder private var courses: some View {
        FetchedPart(part: model.classes.taught, again: model.classes.loadTaught) { all in
            if all.isEmpty { FirstSteps { starts = true } } else {
                ForEach(all) { c in Button { opened = c } label: { TaughtCourseCard(room: c) }.buttonStyle(PressStyle()).accessibilityIdentifier("taught-\(c.id)") }
                Button { starts = true } label: { Label("Create a course", systemImage: "plus") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("start-course")
            }
        }
        if !model.classes.takenDown.isEmpty {
            VStack(alignment: .leading, spacing: Space.s) {
                Label("Taken down by Spectrelo", systemImage: "nosign").type(.headline).foregroundStyle(Color.ink)
                Text("Students cannot open these courses, and they still count towards your limit of 5. If you think this is a mistake, write to us.").type(.detail).foregroundStyle(Color.muted)
                ForEach(model.classes.takenDown) { Text(verbatim: $0.name).type(.body).foregroundStyle(Color.ink) }
            }
            .card()
        }
    }
    private func notice(_ symbol: String, _ title: LocalizedStringResource, _ line: Text) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Image(systemName: symbol).font(.largeTitle).foregroundStyle(Color.brand).accessibilityHidden(true)
            Text(title).type(.heading).foregroundStyle(Color.ink)
            line.type(.body).foregroundStyle(Color.muted)
        }
        .card()
    }
}

/// The emailed invitation, used by the account it was sent to.
private struct InvitationSheet: View {
    let done: () -> Void
    @Environment(AppModel.self) private var model
    @State private var words = ""
    @State private var refused: LocalizedStringResource?
    var body: some View {
        PlanSheet(title: "Add my invitation", save: "Become a tutor", canSave: inviteCode(in: words) != nil, isChanged: false) {
            refused = nil; guard let code = inviteCode(in: words) else { return }
            do { try await model.classes.ask { try await $0.accept(invite: code, token: $1) }; done() }
            catch { guard let why = Self.why((error as? APIError)?.problem?.code) else { throw error }; refused = why; throw CancellationError() }
        } fields: {
            Text("Copy the link in the invitation email and paste it here. It works only for the email address it was sent to.").type(.body).foregroundStyle(Color.muted)
            PlanField(name: "Link in the email", limit: 2048, text: $words).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().privacySensitive().accessibilityIdentifier("invitation-link")
            if !words.isEmpty, inviteCode(in: words) == nil { Text("Paste the whole link.").type(.detail).foregroundStyle(Color.muted) }
            if let refused { Text(refused).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("invitation-refused") }
        }
        .onChange(of: words) { refused = nil }
    }
    private static func why(_ code: String?) -> LocalizedStringResource? {
        switch code {
        case "invite_invalid": "This invitation link is not valid. Paste the whole link from the email, or ask the Spectrelo team for a new one."
        case "invite_expired": "This invitation has expired. Ask the Spectrelo team for a new one."
        case "invite_revoked": "This invitation was withdrawn. Ask the Spectrelo team for a new one."
        case "invite_used": "This invitation has already been used. Ask the Spectrelo team for a new one."
        case "invite_other_account": "This invitation is for another account. Sign out, then sign in with the email address it was sent to."
        case "tutor_suspended": "Your tutor account is paused, so this invitation cannot be used."
        case "stronger_password_needed": "Tutors need a password of at least 10 characters. Change yours in Settings, then come back here."
        default: nil
        }
    }
}

/// What teaching here is made of, for a tutor with no course yet.
private struct FirstSteps: View {
    let start: () -> Void
    private let steps: [LocalizedStringResource] = ["Create a course.", "Add lessons: a video, text and files.", "Invite your students with a link or a code."]
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Start teaching").type(.heading).foregroundStyle(Color.ink)
            ForEach(steps.indices, id: \.self) { i in
                HStack(alignment: .firstTextBaseline, spacing: Space.m) { Text(i + 1, format: .number).type(.headline, digits: true).foregroundStyle(Color.brand); Text(steps[i]).type(.body).foregroundStyle(Color.ink) }.accessibilityElement(children: .combine)
            }
            Button(action: start) { Text("Create your first course") }.buttonStyle(MainButton()).accessibilityIdentifier("start-course")
        }
        .card()
    }
}

/// "৳1,500", or that it is free.
struct PriceMark: View {
    let price: Money?
    @Environment(\.locale) private var locale
    var body: some View {
        Group { if let price { Text(verbatim: price.text(locale)) } else { Text("Free") } }
            .type(.caption, digits: true).foregroundStyle(Color.ink).padding(.horizontal, Space.m).padding(.vertical, Space.xs).background(Color.track, in: .capsule)
    }
}
private struct TaughtCourseCard: View {
    let room: ClassRoom
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            HStack(alignment: .top, spacing: Space.m) { Text(verbatim: room.name).type(.heading).foregroundStyle(Color.ink); Spacer(minLength: 0); PriceMark(price: room.taught?.price) }
            Text("Students: \(room.students)").type(.detail, digits: true).foregroundStyle(Color.muted)
            if let t = room.taught {
                if t.waiting > 0 { Label("Waiting for access: \(t.waiting)", systemImage: "clock").type(.headline, digits: true).foregroundStyle(Color.brand) }
                if t.toMark > 0 { Label("Exams to mark: \(t.toMark)", systemImage: "checklist").type(.headline, digits: true).foregroundStyle(Color.brand) }
            }
        }
        .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading).card().accessibilityElement(children: .combine)
    }
}

/// Free, or an amount and its currency.
struct PriceFields: View {
    @Binding var price: PriceDraft
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Text("Price").type(.headline)
            FlowRow(spacing: Space.s) {
                Choice(text: Text("Free"), isOn: !price.isPaid) { price.isPaid = false }.accessibilityIdentifier("price-free")
                Choice(text: Text("Has a price"), isOn: price.isPaid) { price.isPaid = true }.accessibilityIdentifier("price-paid")
            }
            if price.isPaid {
                HStack(spacing: Space.m) {
                    TextField(text: $price.amount) { Text("Amount") }.type(.body, digits: true).keyboardType(.decimalPad).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox().accessibilityIdentifier("price-amount")
                    Picker(selection: $price.currency) { ForEach(PriceDraft.currencies, id: \.self) { Text(verbatim: $0).tag($0) } } label: { Text("Currency") }.pickerStyle(.menu).tint(Color.brand).accessibilityIdentifier("price-currency")
                }
                if !price.amount.isEmpty, price.minor == nil { Text("Write an amount from 1 to 1,000,000, with at most two decimals.").type(.detail).foregroundStyle(Color.wrong) }
                Text("Spectrelo handles no money here. You give each student access by hand: whoever joins waits at the top of People until you do.").type(.detail).foregroundStyle(Color.muted)
            }
        }
        .foregroundStyle(Color.ink)
    }
}
private struct StartCourseSheet: View {
    let started: (ClassRoom) -> Void
    @Environment(AppModel.self) private var model
    @State private var d = CourseDraft()
    var body: some View {
        PlanSheet(title: "Create a course", save: "Create the course", canSave: d.isReady, isChanged: d != CourseDraft()) {
            let r = try await model.classes.start(course: d); started(r); Task { await model.courses.load() }
        } fields: {
            PlanField(name: "Course name", limit: 80, text: $d.name).accessibilityIdentifier("course-name")
            PlanField(name: "Term (optional)", limit: 60, text: $d.term)
            PriceFields(price: $d.price)
            if d.price.isPaid { Text("Questions and answers start switched off in a course with a price. You switch them on when you want them.").type(.detail).foregroundStyle(Color.muted) }
        }
    }
}

// MARK: One course

struct TaughtCoursePage: View {
    let desk: ClassDesk
    private enum Part: String, Identifiable, Hashable { case lessons, live, exams, people, files, notices, polls, questions, reports; var id: String { rawValue } }
    private enum Sheet: String, Identifiable { case notice, poll, about; var id: String { rawValue } }
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var part: Part?
    @State private var sheet: Sheet?
    @State private var closes = false
    @State private var say = Say()
    var body: some View {
        let room = desk.room, taught = room.taught
        SmallPage(title: TypeStyle.own(room.name), line: Text("Students: \(room.students)")) {
            if taught == nil { WaitingRows(count: 5) } else { parts(room, taught) }
        }
        .toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { Button("Close course", systemImage: "archivebox", role: .destructive) { closes = true }.accessibilityIdentifier("close-course") } label: { Image(systemName: "ellipsis") }.accessibilityLabel(Text("More")).accessibilityIdentifier("taught-more") } }
        .confirmationDialog(Text("Close this course for everyone?"), isPresented: $closes, titleVisibility: .visible) {
            Button("Close course", role: .destructive) { Task { do { try await model.classes.close(desk.room); dismiss(); await model.courses.load() } catch { say(error) } } }
        } message: { Text("Nobody can open it any more.") }
        .navigationDestination(item: $part) { page($0) }
        .sheet(item: $sheet) { s in switch s { case .notice: NoticeSheet(desk: desk); case .poll: PollSheet(desk: desk); case .about: CourseAboutSheet(desk: desk) { say("Saved") } } }
        .refreshable { await desk.loadRoom() }.task { await desk.loadRoom() }.says(say).accessibilityIdentifier("taught-page")
    }
    /// Nothing is offered before the server said that this course is theirs to run.
    @ViewBuilder private func parts(_ room: ClassRoom, _ taught: TaughtCourse?) -> some View {
        if let a = room.about { Text(verbatim: a).type(.body).foregroundStyle(Color.ink) }
        if (taught?.waiting ?? 0) + (taught?.toMark ?? 0) + room.reports > 0 {
            VStack(spacing: 0) {
                if let n = taught?.waiting, n > 0 { row(.people, "clock.fill", .bangla, "Waiting for access", Text("Students: \(n)"), id: "waiting"); if room.reports + (taught?.toMark ?? 0) > 0 { RowLine(inset: 72) } }
                if let n = taught?.toMark, n > 0 { row(.exams, "pencil.and.list.clipboard", .maths, "Written answers wait for your marks", Text("Papers to mark: \(n)"), id: "to-mark"); if room.reports > 0 { RowLine(inset: 72) } }
                if room.reports > 0 { row(.reports, "exclamationmark.bubble.fill", .physics, "Reported", Text("Reported: \(room.reports)")) }
            }
            .buttonStyle(.plain).rows()
        }
        VStack(spacing: 0) {
            row(.lessons, "play.rectangle.fill", .physics, "Lessons", Text("Videos, text, sections and their order")); RowLine(inset: 72)
            row(.live, "video.fill", .chemistry, "Live classes", Text("Plan one, change it, add the recording")); RowLine(inset: 72)
            row(.exams, "checklist", .maths, "Exams", Text("Questions, results and marks")); RowLine(inset: 72)
            row(.people, "person.2.fill", .biology, "People", Text("Invite, give access, choose an assistant")); RowLine(inset: 72)
            row(.files, "folder.fill", .ict, "Resources", Text("Files and links, for the course or one lesson")); RowLine(inset: 72)
            row(.notices, "bell.fill", .english, "Notices", Text("What you told the course, and who has read it"))
            if room.hasTalk { RowLine(inset: 72); row(.questions, "bubble.left.and.bubble.right.fill", .chemistry, "Questions", Text("What your students ask")); RowLine(inset: 72); row(.polls, "chart.bar.fill", .maths, "Polls", Text("Open and closed")) }
        }
        .buttonStyle(.plain).rows()
        VStack(spacing: 0) {
            act("post-notice", "megaphone.fill", .english, "Post a notice", Text("Tell the whole course at once")) { sheet = .notice }
            if room.hasTalk, room.asks { RowLine(inset: 72); act("new-poll", "chart.bar.fill", .maths, "Start a poll", Text("Let everyone choose a day, a topic or a place")) { sheet = .poll } }
            RowLine(inset: 72); act("course-about", "tag.fill", .bangla, "Price and details", Text(taught?.price == nil ? "Free, and what students learn here" : "The price, and what students learn here")) { sheet = .about }
        }
        .buttonStyle(.plain).rows()
        switches(room)
    }
    @ViewBuilder private func page(_ p: Part) -> some View {
        switch p {
        case .lessons: TaughtLessonsPage(desk: desk); case .live: TaughtLivePage(desk: desk); case .exams: TaughtExamsPage(desk: desk); case .people: CoursePeoplePage(desk: desk); case .files: ClassFilesPage(desk: desk); case .polls: PollsPage(desk: desk).task { await desk.loadPolls() }
        case .notices: ClassNoticesPage(desk: desk).task { await desk.loadNotices() }; case .questions: QuestionsPage(desk: desk); case .reports: ReportsPage(desk: desk)
        }
    }
    private func row(_ p: Part, _ symbol: String, _ colour: Subject, _ title: LocalizedStringResource, _ line: Text, id: String? = nil) -> some View { act(id ?? "open-\(p.rawValue)", symbol, colour, title, line) { part = p } }
    private func act(_ id: String, _ symbol: String, _ colour: Subject, _ title: LocalizedStringResource, _ line: Text, _ go: @escaping () -> Void) -> some View {
        Button(action: go) { LinkRow(symbol: symbol, subject: colour, title: title) { line } }.accessibilityIdentifier(id)
    }
    private func switches(_ room: ClassRoom) -> some View {
        VStack(alignment: .leading, spacing: Space.l) {
            if room.hasTalk { CourseSwitchLine(desk: desk, kind: .questions, isOn: room.asks, name: "Questions and answers in this course", line: "Students with access ask. Your answers are marked as the tutor's.", say: $say) }
            CourseSwitchLine(desk: desk, kind: .saving, isOn: room.taught?.letsSave == true, name: "Students may keep the videos", line: "Off: the videos play only here. A video on a screen can still be recorded, so this is a courtesy, not a lock.", say: $say)
            if room.taught?.price == nil { CourseSwitchLine(desk: desk, kind: .listed, isOn: room.taught?.isListed == true, name: "Show this course in Courses and batches", line: "Anyone signed in finds it there and joins for free, without your invitation. Whoever is in already stays when you turn it off.", say: $say) }
        }
        .card()
    }
}

/// It moves at once and goes back when the server says no.
private struct CourseSwitchLine: View {
    let desk: ClassDesk, kind: CourseSwitch, isOn: Bool, name: LocalizedStringResource, line: LocalizedStringResource
    @Binding var say: Say
    @State private var asked: Bool?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Toggle(isOn: Binding { asked ?? isOn } set: { turn($0) }) { Text(name).type(.body).foregroundStyle(Color.ink) }.frame(minHeight: Size.tap).tint(Color.brand).disabled(asked != nil).accessibilityIdentifier("switch-\(kind.rawValue)")
            Text(line).type(.detail).foregroundStyle(Color.muted)
        }
    }
    private func turn(_ on: Bool) { asked = on; Task { do { try await desk.turn(kind, on) } catch { say(error) }; asked = nil } }
}

private struct CourseAboutSheet: View {
    let desk: ClassDesk, saved: () -> Void
    @State private var d: CourseAbout
    @State private var asks = false
    @State private var agreed = false
    private let first: CourseAbout
    init(desk: ClassDesk, saved: @escaping () -> Void) { self.desk = desk; self.saved = saved; let d = CourseAbout(desk.room); first = d; _d = State(initialValue: d) }
    var body: some View {
        let turn = d.turn(from: first)
        PlanSheet(title: "Price and details", save: "Save", canSave: d.isReady && d != first && (turn == nil || agreed), isChanged: d != first) { try await desk.change(from: first, to: d); saved() } fields: {
            PlanField(name: "What students learn here", limit: 1000, text: $d.about, isLong: true).accessibilityIdentifier("course-about-text")
            Text("People who wait for access see this too.").type(.detail).foregroundStyle(Color.muted)
            PriceFields(price: $d.price)
            // A price that comes or goes changes what people in the course can open: it is said here and agreed to before saving.
            if let turn {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text(turn == .toPaid ? "Give this course a price?" : "Make this course free?").type(.headline)
                    Group {
                        if turn == .toPaid { Text("Everyone already in the course keeps access. Whoever joins from now on waits until you give them access.") }
                        else if let n = desk.room.taught?.waiting, n > 0 { Text("Everyone in the course gets access, also those who wait now: \(n).") } else { Text("Everyone in the course gets access.") }
                    }
                    .type(.body, digits: true).foregroundStyle(Color.muted)
                    Toggle(isOn: $agreed) { Text("Yes, change it").type(.body) }.frame(minHeight: Size.tap).tint(Color.brand).accessibilityIdentifier("price-agree")
                }
                .card()
            }
        }
        .onChange(of: d.price.isPaid) { agreed = false }
    }
}

// MARK: People

struct CoursePeoplePage: View {
    let desk: ClassDesk
    @State private var say = Say()
    @State private var text = ""
    @State private var busy: Set<String> = []
    var body: some View {
        let isPaid = desk.room.taught?.price != nil
        SmallPage(title: "People", line: Text(verbatim: desk.room.name)) {
            FetchedPart(part: desk.people, again: desk.loadPeople) { all in
                let waits = isPaid ? all.filter { !$0.runs && $0.hasAccess == false } : []
                if !waits.isEmpty { waiting(waits) }
                InviteCard(desk: desk, say: $say)
                if all.count <= 1 { EmptyCard(symbol: "person.2", words: "Nobody has joined yet. Your students stand here as they join, and you can make one of them an assistant.") } else {
                    let shown = text.isEmpty ? all : all.filter { $0.name.localizedStandardContains(text) }
                    SectionTitle(title: "In the course", trailing: Text(all.count, format: .number))
                    if all.count > 8 { FindField(text: $text, name: "Find a student") }
                    if shown.isEmpty { EmptyCard(symbol: "person", words: "No one by that name.") } else {
                        LazyVStack(spacing: 0) { ForEach(shown) { m in person(m, isPaid); if m.id != shown.last?.id { RowLine(inset: 72) } } }.rows()
                    }
                }
            }
        }
        .refreshable { await desk.loadPeople() }.task { await desk.loadPeople() }.says(say)
    }
    /// They stand first, and one tap lets each of them in.
    private func waiting(_ all: [ClassMate]) -> some View {
        VStack(alignment: .leading, spacing: Space.m) {
            SectionTitle(title: "Waiting for access", trailing: Text(all.count, format: .number), isFirst: true)
            VStack(spacing: 0) {
                ForEach(all) { m in
                    HStack(spacing: Space.m) {
                        NameMark(name: m.name)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: m.name).type(.headline).foregroundStyle(Color.ink)
                            if let d = m.joined { Text("Joined \(Text(d, format: .dateTime.day().month()))").type(.detail, digits: true).foregroundStyle(Color.muted) }
                        }
                        Spacer(minLength: 0)
                        Button { give(m) } label: { Group { if busy.contains(m.id) { ProgressView() } else { Text("Give access").type(.headline).foregroundStyle(Color.brand) } }.frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).disabled(busy.contains(m.id)).accessibilityIdentifier("give-\(m.id)")
                    }
                    .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row)
                    if m.id != all.last?.id { RowLine(inset: 72) }
                }
            }
            .rows()
        }
    }
    private func person(_ m: ClassMate, _ isPaid: Bool) -> some View {
        HStack(spacing: Space.m) {
            NameMark(name: m.name)
            VStack(alignment: .leading, spacing: 0) {
                Text(verbatim: m.name).type(.headline).foregroundStyle(Color.ink)
                Group {
                    if m.isMe { Text("You") } else if m.runs { Text("Tutor") } else if m.role == .assistant { Text("Assistant") }
                    if isPaid, !m.runs, m.hasAccess == false { Text("Waiting for access").foregroundStyle(Color.brand) }
                }
                .type(.detail).foregroundStyle(Color.muted)
            }
            Spacer(minLength: 0)
            if !m.isMe { CoursePersonMenu(person: m, isPaid: isPaid, desk: desk, say: $say) }
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).accessibilityElement(children: .contain).accessibilityIdentifier("person-\(m.id)")
    }
    private func give(_ m: ClassMate) { busy.insert(m.id); Task { do { try await desk.set(access: true, m.id); say("Access given") } catch { say(error) }; busy.remove(m.id) } }
}

private struct CoursePersonMenu: View {
    let person: ClassMate, isPaid: Bool, desk: ClassDesk
    @Binding var say: Say
    @State private var helps = false
    @State private var closes = false
    @State private var removes = false
    var body: some View {
        let name = person.name.alone, isHelper = person.role == .assistant, isIn = person.hasAccess != false
        Menu {
            if isPaid, !person.runs { if isIn { Button("Remove access", systemImage: "lock") { closes = true } } else { Button("Give access", systemImage: "lock.open") { act("Access given") { try await desk.set(access: true, person.id) } } } }
            if !person.runs, isHelper || isIn { Button(isHelper ? "Remove as assistant" : "Make assistant", systemImage: isHelper ? "person.badge.minus" : "person.badge.shield.checkmark") { helps = true } }
            if !person.runs { Button("Remove from course", systemImage: "person.fill.xmark", role: .destructive) { removes = true } }
        } label: { Image(systemName: "ellipsis").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
            .accessibilityLabel(Text("Manage \(name)")).accessibilityIdentifier("manage-\(person.id)")
            .confirmationDialog(isHelper ? Text("Remove \(name) as assistant?") : Text("Make \(name) an assistant?"), isPresented: $helps, titleVisibility: .visible) {
                Button(isHelper ? "Remove as assistant" : "Make assistant") { act("Role changed") { try await desk.set(assistant: !isHelper, person.id) } }
            } message: {
                if isHelper { Text("They stay in the course as a student. What they posted stays too.") }
                else { Text("An assistant can post notices, see who has read them, and add files and links. They change only what they added. They do not see answers, marks, the code or who waits, and cannot change lessons, exams, live classes, people or the price.") }
            }
            .confirmationDialog(Text("Remove access for \(name)?"), isPresented: $closes, titleVisibility: .visible) {
                Button("Remove access", role: .destructive) { act("Access removed") { try await desk.set(access: false, person.id) } }
            } message: { Text("They no longer see the lessons, exams, resources or notices. Their progress is kept.") }
            .confirmationDialog(Text("Remove \(name)?"), isPresented: $removes, titleVisibility: .visible) {
                Button("Remove from course", role: .destructive) { act("Removed from the course") { try await desk.remove(person: person.id) } }
            } message: { Text("They leave the course and cannot come back with its code.") }
    }
    private func act(_ done: LocalizedStringResource, _ work: @escaping () async throws -> Void) { Task { do { try await work(); say(done) } catch { say(error) } } }
}

// MARK: Resources

/// A file from the phone, or a page somewhere else.
struct AddResource: View {
    let desk: ClassDesk, file: () -> Void, link: () -> Void
    var body: some View {
        HStack(spacing: Space.s) {
            Button(action: file) { Label("Add a file", systemImage: "doc.badge.plus") }.buttonStyle(MainButton()).accessibilityIdentifier("share-file")
            Button(action: link) { Label("Add a link", systemImage: "link") }.buttonStyle(MainButton(fill: .card, text: .ink)).accessibilityIdentifier("add-link")
        }
    }
}
/// The lesson something belongs to; without one it is for the whole course.
struct LessonPick: View {
    let desk: ClassDesk
    @Binding var lesson: String?
    var body: some View {
        PlanLine(name: "For") {
            Picker(selection: $lesson) {
                Text("Whole course").tag(String?.none)
                ForEach(desk.lessons.value?.rows ?? []) { l in (l.lesson.isDraft ? Text("\(Text(verbatim: l.lesson.title)) (draft)") : Text(verbatim: l.lesson.title)).tag(String?.some(l.id)) }
            } label: { Text("For") }.pickerStyle(.menu).tint(Color.brand).accessibilityIdentifier("resource-lesson")
        }
        .task { if desk.lessons.value == nil { await desk.loadLessons() } }
    }
}
struct ResourceSheet: View {
    let desk: ClassDesk, file: ClassFile?, saved: () -> Void
    @State private var d: ResourceDraft
    private let first: ResourceDraft
    init(desk: ClassDesk, file: ClassFile? = nil, lesson: String? = nil, saved: @escaping () -> Void) { self.desk = desk; self.file = file; self.saved = saved; var d = file.map(ResourceDraft.init) ?? ResourceDraft(); if file == nil { d.lesson = lesson }; first = d; _d = State(initialValue: d) }
    var body: some View {
        PlanSheet(title: file == nil ? "Add a link" : "Change the resource", save: file == nil ? "Add" : "Save", canSave: d.isReady && d != first, isChanged: d != first) { try await desk.save(d, as: file?.id); saved() } fields: {
            PlanField(name: "Title", limit: 160, text: $d.title).accessibilityIdentifier("resource-title")
            if d.isLink {
                PlanField(name: "Web address", limit: 2048, text: $d.link).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().accessibilityIdentifier("resource-link")
                Text("It starts with https://").type(.detail).foregroundStyle(Color.muted)
                PlanField(name: "Short note (optional)", limit: 300, text: $d.note)
            }
            LessonPick(desk: desk, lesson: $d.lesson)
        }
    }
}
