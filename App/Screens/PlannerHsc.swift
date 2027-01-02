import SpectreloCore
import SwiftUI

/// The website's subjects by key; one added later keeps the name it was given.
enum HscWords {
    static func subject(_ key: String) -> Subject { switch key { case "physics": .physics; case "chemistry": .chemistry; case "biology": .biology; case "higher_math": .maths; default: Subject(written: key) } }
    static func name(_ key: String) -> Text { ["physics", "chemistry", "biology", "higher_math"].contains(key) ? Text(subject(key).name) : Text(verbatim: key) }
    static func paper(_ p: HscSubject.Paper) -> Text { p.number == 1 ? Text("First paper") : p.number == 2 ? Text("Second paper") : Text(verbatim: p.name) }
}

/// The student's HSC plan, or the way to one.
struct HscPlannerPage: View {
    @Environment(AppModel.self) private var model
    @State private var asks = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let plan = model.planner, card = plan.hscPlan, p = card.flatMap { plan.saved[$0.id] }
        SmallPage(title: "HSC planner", line: p.map { Text("Until \(Text(plan: $0.end, .dateTime.day().month(.wide)))") } ?? Text("Choose chapters and hours, get a plan for each day")) {
            if plan.isMadeUp, !model.isDemo { SampleNote() }
            PlanStatus()
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let p {
                let over = p.examDate <= plan.today
                if p.missed > 0, !over {
                    VStack(alignment: .leading, spacing: Space.m) {
                        Text("Sessions you missed: \(p.missed)").type(.headline).foregroundStyle(Color.ink)
                        Text("That is fine. Share the time that is left over your chapters again, or move only what you missed to the coming days.").type(.body).foregroundStyle(Color.muted)
                        PlanButton(title: "Share the time again") { await model.day.load(); try await plan.shareAgain(p.id); await model.day.load() }.accessibilityIdentifier("hsc-share")
                        if p.canCatchUp { PlanButton(title: "Move what I missed", isMain: false) { await model.day.load(); try await plan.catchUp(p.id); await model.day.load() } }
                    }
                    .card()
                }
                if over { VStack(alignment: .leading, spacing: Space.m) { Text("This plan has ended").type(.headline).foregroundStyle(Color.ink); NavigationLink(value: PlanPlace.hscChapters) { Text("Make a new plan") }.buttonStyle(MainButton()) }.card() }
                PlanHead(plan: p)
                SubjectsDone(plan: p)
                HStack(spacing: Space.m) {
                    if !over { NavigationLink(value: PlanPlace.hscChapters) { Text("Change the plan") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("hsc-change") }
                    NavigationLink(value: PlanPlace.hscAll) { Text("All chapters") }.buttonStyle(MainButton(fill: .track, text: .ink)).accessibilityIdentifier("hsc-all")
                }
                PlanDays(plan: p)
                Button(role: .destructive) { asks = true } label: { Label("Delete the plan", systemImage: "trash").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("hsc-delete")
                    .confirmationDialog(Text("Delete this plan?"), isPresented: $asks, titleVisibility: .visible) { Button("Delete", role: .destructive) { trouble = nil; Task { do { try await plan.delete(plan: p.id); await model.day.load() } catch { trouble = SignInTrouble(error, google: false) } } } } message: { Text("Its unfinished sessions leave your days too. What you finished stays.") }
            } else if plan.cards != nil, card == nil {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Tick your chapters and say how much time you have. You get a plan that says what to study on each day.").type(.body).foregroundStyle(Color.ink)
                    NavigationLink(value: PlanPlace.hscChapters) { Text("Make my plan") }.buttonStyle(MainButton()).accessibilityIdentifier("hsc-make")
                }
                .card()
                NavigationLink(value: PlanPlace.hscAll) { LinkRow(symbol: "list.bullet", subject: .chemistry, title: "All chapters") { Text("With their exams and your books") } }.buttonStyle(.plain).rows().accessibilityIdentifier("hsc-all")
            } else if plan.trouble == nil { WaitingRows() }
            else { Button { Task { await load() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
        }
        .refreshable { await model.day.load(); await load() }
        .task(id: "\(plan.changes) \(card?.id ?? "")") { await load() }
    }
    private func load() async { let plan = model.planner; await plan.loadCards(); if let id = plan.hscPlan?.id { await plan.loadSaved(id) } }
}
private struct SubjectsDone: View {
    let plan: PlanSaved
    var body: some View {
        SectionTitle(title: "By subject")
        VStack(alignment: .leading, spacing: Space.m) {
            ForEach(plan.bySubject, id: \.subject) { s in
                VStack(alignment: .leading, spacing: Space.xs) {
                    HStack { HscWords.name(s.subject).type(.headline).foregroundStyle(HscWords.subject(s.subject).text); Spacer(); Text("Chapters: \(s.finished) of \(s.chapters)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    ProgressLine(part: s.total == 0 ? 0 : Double(s.done) / Double(s.total))
                }
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }
}

/// Step 1 of a plan: the chapters, each with its importance.
struct HscPickPage: View {
    @Environment(AppModel.self) private var model
    @State private var words = ""
    var body: some View {
        let plan = model.planner, i = plan.hscInputs ?? HscInputs(), old = running
        SmallPage(title: old == nil ? "What do you want to study?" : "Change the plan", line: Text("Chapters chosen: \(i.chapters.count)")) {
            PlanStatus()
            if old != nil { Text("What you finished stays. The rest is shared out again from today.").type(.body).foregroundStyle(Color.muted) }
            if let all = plan.hsc {
                HscSearch(words: $words)
                ForEach(HscSearch.found(all, words)) { s in
                    let keys = s.chapters.map(\.key), on = keys.filter { k in i.chapters.contains { $0.key == k } }.count
                    HStack { HscWords.name(s.subject).type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader); Spacer(); Button { choose(keys, on < keys.count) } label: { (on < keys.count ? Text("Choose all") : Text("Clear")).type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("hsc-every-\(s.subject)") }.padding(.top, Space.m)
                    ForEach(s.papers) { p in
                        if s.papers.count > 1 { HscWords.paper(p).type(.detail).foregroundStyle(Color.muted) }
                        VStack(spacing: 0) { ForEach(p.chapters) { c in pick(c, i, s); if c.id != p.chapters.last?.id { RowLine(inset: Space.l) } } }.rows()
                    }
                }
                if all.isEmpty { PlanEmpty(title: "No HSC chapters yet", line: "Chapters stand here as soon as they are added.") } else if HscSearch.found(all, words).isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted).card() }
                Text("Long chapters and chapters you mark high get more time.").type(.detail).foregroundStyle(Color.muted)
            } else if plan.trouble == nil { WaitingRows() }
            else { Button { Task { await plan.loadHsc() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
        }
        .foot { NavigationLink(value: PlanPlace.hscTime) { Text("Next") }.buttonStyle(MainButton()).disabled(i.chapters.isEmpty).accessibilityIdentifier("hsc-next") }
        .task { if plan.hscInputs == nil { plan.hscInputs = old.map { HscInputs($0, today: plan.today) } ?? HscInputs() }; await plan.loadHsc() }
    }
    private var running: PlanSaved? { model.planner.runningHsc }
    private func choose(_ keys: [String], _ on: Bool) { var i = model.planner.hscInputs ?? HscInputs(); if on { for k in keys where !i.chapters.contains(where: { $0.key == k }) { i.chapters.append(.init(key: k)) } } else { i.chapters.removeAll { keys.contains($0.key) } }; model.planner.hscInputs = i }
    private func pick(_ c: HscSubject.Chapter, _ i: HscInputs, _ s: HscSubject) -> some View {
        let mine = i.chapters.first { $0.key == c.key }
        return HStack(spacing: Space.s) {
            Button { var n = i; n.toggle(c.key); model.planner.hscInputs = n } label: {
                HStack(spacing: Space.m) { Image(systemName: mine == nil ? "circle" : "checkmark.circle.fill").font(.title2).foregroundStyle(mine == nil ? Color.muted : .brand); Text(verbatim: c.name).type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0) }.padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityAddTraits(mine == nil ? [] : .isSelected).accessibilityIdentifier("hsc-pick-\(c.key)")
            if let mine { Picker(selection: Binding { mine.importance } set: { v in if let k = model.planner.hscInputs?.chapters.firstIndex(where: { $0.key == c.key }) { model.planner.hscInputs?.chapters[k].importance = v } }) { Text("Low").tag(1); Text("Normal").tag(2); Text("High").tag(3) } label: { Text("Importance") }.accessibilityLabel(Text("Importance")) }
        }
        .padding(.horizontal, Space.l)
    }
}
extension PlannerModel { var runningHsc: PlanSaved? { hscPlan.flatMap { $0.isComing ? saved[$0.id] : nil } } }

struct HscSearch: View {
    @Binding var words: String
    var body: some View { TextField(text: $words) { Text("Search chapters") }.type(.body).padding(.horizontal, Space.l).frame(minHeight: Size.button).background(Color.card, in: .rect(cornerRadius: Size.inner)).wholeBox().autocorrectionDisabled().accessibilityIdentifier("hsc-search") }
    static func found(_ all: [HscSubject], _ words: String) -> [HscSubject] { let w = words.trimmingCharacters(in: .whitespaces); return w.isEmpty ? all : all.compactMap { $0.only { $0.name.localizedStandardContains(w) } } }
}

/// Step 2: how much time there is.
struct HscTimePage: View {
    @Environment(AppModel.self) private var model
    @State private var isDone = false
    /// What the plan was made with: the choices are put away once it stands.
    @State private var used: HscInputs?
    var body: some View {
        let plan = model.planner, old = plan.runningHsc, i = used ?? plan.hscInputs ?? HscInputs(), hours = i.hoursInAll(from: plan.today), days = i.hours == 0 ? 0 : hours / i.hours, starts = old == nil || i.start != nil
        SmallPage(title: "How much time do you have?", line: Text("Chapters: \(i.chapters.count), study days: \(days), hours: \(hours)")) {
            if isDone {
                Label("Your plan is ready", systemImage: "checkmark.circle.fill").type(.headline).foregroundStyle(Color.right).accessibilityIdentifier("hsc-made")
                NavigationLink(value: PlanPlace.hsc) { Text("Open the plan") }.buttonStyle(MainButton())
            } else {
                VStack(spacing: Space.s) {
                    if starts { DatePicker(selection: Binding { PlanDate.date(i.start ?? plan.today) ?? .now } set: { d in set { $0.start = PlanDate.text(d) } }, in: PlanDate.date(plan.today)!...PlanDate.date(PlanDate.adding(364, to: plan.today))!, displayedComponents: .date) { Text("First day").type(.body) }.planClock().frame(minHeight: Size.tap) }
                    Stepper(value: bind(\.days, i), in: (old == nil ? 7 : 1)...240) { line(old == nil ? "How many days?" : "How many more days?", i.days) }.frame(minHeight: Size.tap).accessibilityIdentifier("hsc-days")
                    Stepper(value: bind(\.perWeek, i), in: 3...7) { line("Study days a week", i.perWeek) }.frame(minHeight: Size.tap)
                    Stepper(value: bind(\.hours, i), in: 1...12) { line("Hours on a study day", i.hours) }.frame(minHeight: Size.tap).accessibilityIdentifier("hsc-hours")
                }
                .card()
                FlowRow(spacing: Space.s) { ForEach([30, 60, 90, 120, 180], id: \.self) { d in Choice(text: Text("\(d) days"), isOn: i.days == d) { set { $0.days = d } } } }
                Text("Last day: \(Text(plan: PlanDate.adding(i.days - 1, to: i.start ?? plan.today), .dateTime.weekday(.wide).day().month(.wide)))").type(.body).foregroundStyle(Color.ink)
                SectionTitle(title: "Which chapter comes first?")
                Picker(selection: bind(\.bySelection, i)) { Text("Subjects take turns").tag(false); Text("As I chose them").tag(true) } label: { Text("Which chapter comes first?") }.pickerStyle(.segmented)
                Text(i.bySelection ? "In the order you chose them. Each chapter is finished before the next." : "The first chapter of each subject, then the second, and so on. Each chapter is finished before the next.").type(.detail).foregroundStyle(Color.muted)
                if hours < open(i, old) { Text("Not enough time: each chapter needs at least one hour. Add days or hours, or take chapters out.").type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("hsc-short") }
            }
        }
        .foot { if !isDone { PlanButton(title: old == nil ? "Make my plan" : "Save", isOff: i.chapters.isEmpty || hours < open(i, old)) { await model.day.load(); try await plan.saveHsc(i, plan: old?.id); used = i; withAnimation(Motion.settle) { isDone = true }; await model.day.load() }.accessibilityIdentifier("hsc-save") } }
    }
    /// What is finished needs no time any more.
    private func open(_ i: HscInputs, _ old: PlanSaved?) -> Int { let done = Set((old?.chapters ?? []).filter(\.isFinished).compactMap(\.key)); return i.chapters.count { !done.contains($0.key) } }
    private func line(_ name: LocalizedStringResource, _ n: Int) -> some View { HStack { Text(name).type(.body); Spacer(); Text(n, format: .number).type(.headline, digits: true) } }
    private func set(_ change: (inout HscInputs) -> Void) { var i = model.planner.hscInputs ?? HscInputs(); change(&i); model.planner.hscInputs = i }
    private func bind<V>(_ k: WritableKeyPath<HscInputs, V>, _ i: HscInputs) -> Binding<V> { Binding { i[keyPath: k] } set: { v in set { $0[keyPath: k] = v } } }
}

/// Every chapter of the syllabus, with how far it is and its best exam.
struct HscAllPage: View {
    @Environment(AppModel.self) private var model
    @State private var words = ""
    var body: some View {
        let plan = model.planner, states = Dictionary((plan.runningHsc?.chapters ?? []).compactMap { c in c.key.map { ($0, c) } }) { $1 }
        SmallPage(title: "All chapters", line: Text("With their exams and your books")) {
            PlanStatus()
            if let all = plan.hsc {
                HscSearch(words: $words)
                ForEach(HscSearch.found(all, words)) { s in
                    HscWords.name(s.subject).type(.heading).foregroundStyle(Color.ink).padding(.top, Space.m).accessibilityAddTraits(.isHeader)
                    ForEach(s.papers) { p in
                        if s.papers.count > 1 { HscWords.paper(p).type(.detail).foregroundStyle(Color.muted) }
                        VStack(spacing: 0) {
                            ForEach(p.chapters) { c in
                                NavigationLink(value: PlanPlace.hscChapter(c.key)) {
                                    ExamRow(subject: HscWords.subject(s.subject), percent: best(c), title: Text(verbatim: c.name)) {
                                        if let st = states[c.key] { if st.isFinished { Text("Finished") } else if let n = st.next { Text("Next: \(Text(plan: n, .dateTime.day().month(.abbreviated)))") } else { Text("In your plan") } } else if c.exam != nil || c.mySets > 0 { Text("Has an exam") }
                                    }
                                }
                                .buttonStyle(.plain).accessibilityIdentifier("hsc-chapter-\(c.key)")
                                if c.id != p.chapters.last?.id { RowLine(inset: 72) }
                            }
                        }
                        .rows()
                    }
                }
                if all.isEmpty { PlanEmpty(title: "No HSC chapters yet", line: "Chapters stand here as soon as they are added.") } else if HscSearch.found(all, words).isEmpty { Text("Nothing found").type(.body).foregroundStyle(Color.muted).card() }
            } else if plan.trouble == nil { WaitingRows() }
            else { Button { Task { await plan.loadHsc() } } label: { Text("Try again") }.buttonStyle(MainButton()) }
        }
        .task { await plan.loadHsc(); await plan.loadCards(); if let id = plan.hscPlan?.id { await plan.loadSaved(id) } }
    }
    private func best(_ c: HscSubject.Chapter) -> Int? { let own = c.exam.flatMap { id in model.exams.list?.chapters.first { $0.id == id }?.best }; return [own, c.myBest].compactMap { $0 }.max() }
}

/// One chapter: its days in the plan, the student's books on it, its exam.
struct HscChapterPage: View {
    let key: String
    @Environment(AppModel.self) private var model
    @State private var holds: HscHolds?
    @State private var reads: Book?
    @Namespace private var space
    @State private var desk: ExamDesk?
    var body: some View {
        let plan = model.planner, found = plan.hsc?.lazy.compactMap { s in s.chapters.first { $0.key == key }.map { (s, $0) } }.first, saved = plan.runningHsc, topic = saved?.topics.first { $0.chapter == key }?.id, rows = saved?.tasks.filter { $0.topic == topic && topic != nil } ?? []
        SmallPage(title: found.map { TypeStyle.own($0.1.name) } ?? "Chapter", line: found.map { HscWords.name($0.0.subject) } ?? Text(verbatim: "")) {
            PlanStatus()
            SectionTitle(title: "In your plan", isFirst: true)
            if rows.isEmpty { Text("This chapter is not in your plan.").type(.body).foregroundStyle(Color.muted).card() } else {
                VStack(spacing: 0) { ForEach(rows) { r in tick(r, plan); if r.id != rows.last?.id { RowLine(inset: Space.l) } } }.rows()
            }
            let exam = found?.1.exam.flatMap { id in model.exams.list?.chapters.first { $0.id == id } }
            SectionTitle(title: "Exam")
            if let exam {
                Button { desk = ExamDesk(.chapter(exam), exams: model.exams) } label: { ExamRow(subject: exam.subject, percent: exam.best, title: Text(verbatim: exam.title)) { if let n = exam.count { Text("\(n) questions") } } }.buttonStyle(.plain).rows().accessibilityIdentifier("hsc-exam")
            } else if (holds?.mine ?? []).allSatisfy({ $0.sets == 0 && $0.exams.isEmpty }), (holds?.others ?? []).allSatisfy({ !$0.hasExams }) { Text("There is no exam for this chapter yet.").type(.body).foregroundStyle(Color.muted).card() }
            ForEach(holds?.mine ?? []) { g in
                let books = g.books.compactMap { id in model.books.first { $0.id == id } }
                if !books.isEmpty || g.sets > 0 || !g.exams.isEmpty {
                    SectionTitle(title: TypeStyle.own(g.name))
                    VStack(spacing: 0) {
                        ForEach(books) { b in NavigationLink(value: b) { row("book.closed", Text(b.title)) }.buttonStyle(.plain); RowLine(inset: Space.l) }
                        if g.sets > 0 { Button { model.tab = .exams } label: { row("checklist", Text("Exam bank sets: \(g.sets)")) }.buttonStyle(.plain) }
                        ForEach(g.exams, id: \.self) { e in HStack(spacing: Space.m) { Image(systemName: "pencil.and.list.clipboard").foregroundStyle(Color.brand).frame(width: 28); Text(verbatim: e).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0) }.padding(.horizontal, Space.l).frame(minHeight: Size.row) }
                    }
                    .rows()
                }
            }
            more(topic: found?.1.topic ?? topic, paper: found.flatMap { f in f.0.papers.first { $0.chapters.contains { $0.key == key } }?.id })
        }
        .modifier(DeskCover(desk: $desk)).reader($reads, in: space)
        .task { if model.files.all == nil { await model.files.load() } }
        .task { if plan.hsc == nil { await plan.loadHsc() }; await plan.loadCards(); if let id = plan.hscPlan?.id { await plan.loadSaved(id) } }
        .task { holds = await plan.held(key) }
    }
    /// What others have for the chapter, every other ebook of it, and the student's own files set to it.
    @ViewBuilder private func more(topic: String?, paper: String?) -> some View {
        let offers = holds?.others ?? [], shown = Set((holds?.mine ?? []).flatMap(\.books) + offers.flatMap(\.books))
        let rest = model.books.filter { b in !shown.contains(b.id) && b.ebook?.chapter != nil && (b.ebook?.chapter == key || b.ebook?.chapter == paper.map { "list:" + $0 }) }
        let own = topic == nil ? [] : (model.files.all ?? []).filter { $0.chapter?.id == topic }
        ForEach(offers) { o in
            let books = o.books.compactMap { id in model.books.first { $0.id == id } }
            if o.hasExams || !books.isEmpty {
                SectionTitle(title: TypeStyle.own(o.name))
                VStack(spacing: 0) {
                    ForEach(books) { b in NavigationLink(value: b) { row("book", Text("\(Text(b.title)), first pages")) }.buttonStyle(.plain); if b.id != books.last?.id || o.hasExams { RowLine(inset: Space.l) } }
                    if o.hasExams { Button { model.getIt(nil, or: o.name) } label: { row("lock", Text("Exams in it: \(o.mcq + o.cq + o.exams)")) }.buttonStyle(.plain).accessibilityIdentifier("hsc-locked-\(o.id)") }
                }
                .rows()
            }
        }
        if !rest.isEmpty {
            SectionTitle(title: "Books for this chapter")
            VStack(spacing: 0) { ForEach(rest) { b in NavigationLink(value: b) { row("book.closed", Text(b.title)) }.buttonStyle(.plain); if b.id != rest.last?.id { RowLine(inset: Space.l) } } }.rows()
        }
        if !own.isEmpty {
            SectionTitle(title: "Your own files")
            VStack(spacing: 0) { ForEach(own) { f in Button { reads = Book(f) } label: { row("doc.text", Text(verbatim: f.title)) }.buttonStyle(.plain).disabled(!f.opens).accessibilityIdentifier("hsc-own-\(f.id)"); if f.id != own.last?.id { RowLine(inset: Space.l) } } }.rows()
        }
    }
    private func row(_ symbol: String, _ t: Text) -> some View { HStack(spacing: Space.m) { Image(systemName: symbol).foregroundStyle(Color.brand).frame(width: 28).accessibilityHidden(true); t.type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Color.muted).accessibilityHidden(true) }.padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect) }
    private func tick(_ r: PlanSaved.Row, _ plan: PlannerModel) -> some View {
        let done = plan.isDone(r.id, r.isDone)
        return Button { plan.tick(r.id, !done) } label: {
            HStack(spacing: Space.m) { Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(done ? Color.brand : .muted); (r.due.map { Text(plan: $0, .dateTime.weekday(.wide).day().month(.wide)) } ?? Text("No date")).type(.body).foregroundStyle(Color.ink); Spacer(); if let m = r.minutes { Text(planMinutes: m).type(.detail, digits: true).foregroundStyle(Color.muted) } }.padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(done ? .isSelected : [])
    }
}
