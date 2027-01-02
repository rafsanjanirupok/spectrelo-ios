import SpectreloCore
import SwiftUI

extension TermWords {
    /// School and college say "year", medicine says "block"; everyone else says "semester".
    func pick(_ semester: LocalizedStringResource, year: LocalizedStringResource, block: LocalizedStringResource? = nil) -> LocalizedStringResource {
        switch self { case .year: year; case .block: block ?? semester; case .semester, .plain: semester }
    }
}

/// A box to tick, with its words.
struct TickLine: View {
    let text: Text
    @Binding var isOn: Bool
    var body: some View {
        Button { withAnimation(Motion.quick) { isOn.toggle() } } label: {
            HStack(spacing: Space.m) {
                Image(systemName: isOn ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(isOn ? Color.brand : .muted).contentTransition(.symbolEffect(.replace))
                text.type(.body).foregroundStyle(Color.ink).multilineTextAlignment(.leading); Spacer(minLength: 0)
            }
            .frame(minHeight: Size.tap).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// What can be done with a semester that is still open. Finishing is the one that matters, so it stands by itself.
struct TermHead: View {
    let term: StudyTerm, isEmpty: Bool, write: (TermDraft) -> Void, start: () -> Void
    @State private var trouble: SignInTrouble?
    var body: some View {
        let learning = LearningModel.shared, w = learning.words
        VStack(alignment: .leading, spacing: 0) {
            Text(verbatim: term.name).type(.heading).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
            HStack(spacing: Space.s) {
                if !isEmpty { NavigationLink { FinishTermPage(id: term.id) } label: { Label { Text(w.pick("Finish semester", year: "Finish the year", block: "Finish block")) } icon: { Image(systemName: "checkmark") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("finish-\(term.id)") }
                Spacer(minLength: 0)
                Menu {
                    Button { write(TermDraft(term)) } label: { Label { Text(w.pick("Edit semester", year: "Edit year", block: "Edit block")) } icon: { Image(systemName: "pencil") } }
                    if term.isCurrent { Button(action: start) { Label { Text(w.pick("Start a new semester", year: "Start a new year", block: "Start a new block")) } icon: { Image(systemName: "calendar.badge.plus") } } } else { CurrentButton(term: term) { trouble = $0 } }
                    NavigationLink { MonthPage(term: term.id) } label: { Label("Calendar", systemImage: "calendar") }
                    if isEmpty { DropTerm(term: term) { trouble = $0 } }
                } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                    .accessibilityLabel(Text("More for \(term.name)")).accessibilityIdentifier("term-more-\(term.id)")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if isEmpty { Text(w.pick("No courses in this semester yet.", year: "No subjects in this year yet.", block: "No courses in this block yet.")).type(.body).foregroundStyle(Color.muted).card() }
        }
        .padding(.top, Space.m)
    }
}
private struct CurrentButton: View {
    let term: StudyTerm, failed: (SignInTrouble?) -> Void
    var body: some View {
        let w = LearningModel.shared.words
        Button { Task { do { try await LearningModel.shared.change { try await $0.makeCurrent(term: term.id, token: $1) } } catch { failed(SignInTrouble(error, google: false)) } } } label: {
            Label { Text(w.pick("Make this the current one", year: "Make this the current year")) } icon: { Image(systemName: "checkmark.circle") }
        }
        .accessibilityIdentifier("make-current")
    }
}
private struct DropTerm: View {
    let term: StudyTerm, failed: (SignInTrouble?) -> Void
    var body: some View { Button(role: .destructive) { Task { do { try await LearningModel.shared.change { try await $0.delete(term: term.id, token: $1) } } catch { failed(SignInTrouble(error, google: false)) } } } label: { Label("Move to trash", systemImage: "trash") } }
}

/// The finished ones, folded; each opens to its subjects, which stay readable.
struct PastTerms: View {
    let terms: [StudyTerm]
    @State private var isOpen = false
    @State private var opened: String?
    @State private var trouble: SignInTrouble?
    var body: some View {
        let learning = LearningModel.shared, w = learning.words, book = learning.grades.value
        if !terms.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(Motion.settle) { isOpen.toggle() } } label: { head(Text(w.pick("Past semesters (\(terms.count))", year: "Past years (\(terms.count))", block: "Past blocks (\(terms.count))")), nil, isOpen) }
                    .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed")).accessibilityIdentifier("past-terms")
                if isOpen {
                    ForEach(terms) { t in
                        let on = opened == t.id || terms.count == 1, mine = book?.all.filter { $0.term == t.id } ?? []
                        RowLine(inset: Space.l)
                        Button { withAnimation(Motion.settle) { opened = on ? nil : t.id } } label: { head(Text(verbatim: t.name), facts(t, mine.count, book, w), on) }.buttonStyle(.plain).accessibilityIdentifier("past-\(t.id)")
                        if on { inside(t, mine, w) }
                    }
                }
            }
            .rows()
        }
    }
    private func head(_ name: Text, _ line: Text?, _ on: Bool) -> some View {
        HStack(spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) { name.type(.headline).foregroundStyle(Color.ink); line?.type(.detail, digits: true).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(on ? 180 : 0)).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
    }
    private func facts(_ t: StudyTerm, _ count: Int, _ book: GradeBook?, _ w: TermWords) -> Text {
        let many = Text(w.pick("\(count) own courses", year: "\(count) subjects"))
        if let x = book?.terms.first(where: { $0.term == t.id }), let g = x.gpa { return Text("\(many) · GPA \(Text(mark: g)) · \(Text(credits: x.credits ?? 0))") }
        if let y = book?.bySubject?.years.first(where: { $0.term == t.id }), let g = y.gpa { return Text("\(many) · GPA \(Text(mark: g))") }
        return many
    }
    @ViewBuilder private func inside(_ t: StudyTerm, _ mine: [GradeBook.Course], _ w: TermWords) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            ForEach(mine) { c in
                NavigationLink { SubjectPage(id: c.id, name: c.name) } label: {
                    HStack(spacing: Space.m) { Capsule().fill(Subject(written: c.name).light).frame(width: 6, height: 24).accessibilityHidden(true); Text(verbatim: c.name).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.forward").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).accessibilityHidden(true) }.frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(.plain).accessibilityIdentifier("past-subject-\(c.id)")
            }
            FlowRow(spacing: Space.l) {
                NavigationLink { FinishTermPage(id: t.id) } label: { act(t.isFinished ? Text("Grades") : Text(w.pick("Finish semester", year: "Finish the year", block: "Finish block"))) }.accessibilityIdentifier("grades-\(t.id)")
                NavigationLink { MonthPage(term: t.id) } label: { act(Text("Calendar")) }.accessibilityIdentifier("calendar-\(t.id)")
                if t.isFinished { Button { change { try await $0.reopen(term: t.id, token: $1) } } label: { act(Text("Reopen")) }.accessibilityIdentifier("reopen-\(t.id)") } else { Button { change { try await $0.makeCurrent(term: t.id, token: $1) } } label: { act(Text(w.pick("Make this the current one", year: "Make this the current year"))) } }
                if mine.isEmpty { Button { change { try await $0.delete(term: t.id, token: $1) } } label: { act(Text("Move to trash")) } }
            }
            .buttonStyle(.plain)
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .padding(.horizontal, Space.l).padding(.bottom, Space.m)
    }
    private func act(_ t: Text) -> some View { t.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }
    private func change(_ work: @escaping @Sendable (API, String) async throws -> Void) { trouble = nil; Task { do { try await LearningModel.shared.change(work) } catch { trouble = SignInTrouble(error, google: false) } } }
}

extension Text {
    /// A grade as people write it: up to two places.
    init(mark n: Double) { self.init(n, format: .number.precision(.fractionLength(0...2))) }
    init(credits n: Double) { self = n == n.rounded() && abs(n) < 1e6 ? Text("\(Int(n)) credits") : Text("\(Text(mark: n)) credits") }
}

/// Start one, change one, or add one from before. Dates are never needed.
struct TermSheet: View {
    @State var draft: TermDraft
    /// Subjects without a semester, offered to the first one.
    var loose = 0
    /// School and college, after an earlier year: the class in Settings moves on with it.
    var moves = false
    var started: () -> Void = {}
    @State private var movesUp = true
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let w = LearningModel.shared.words, next = moves && draft.kind == .start ? LearningModel.shared.studies?.nextYear : nil
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.l) {
                    Text(line(w)).type(.body).foregroundStyle(Color.muted)
                    WritingBox(title: "Name", text: $draft.name).accessibilityIdentifier("term-name")
                    if case .past(let scale, let needs) = draft.kind {
                        WritingBox(title: w.pick("Semester GPA", year: "GPA of the year", block: "Block GPA"), text: $draft.gpa, keys: .decimalPad).accessibilityIdentifier("term-gpa")
                        if needs { WritingBox(title: "Credits", text: $draft.credits, keys: .decimalPad).accessibilityIdentifier("term-credits") }
                        Text("Your GPA is out of \(scale)").type(.detail).foregroundStyle(Color.muted)
                    } else {
                        OwnDay(title: "Starts (optional)", day: $draft.starts); OwnDay(title: "Ends (optional)", day: $draft.ends)
                    }
                    if loose > 0, draft.kind == .start { TickLine(text: Text(w.pick("Put my \(loose) courses in it", year: "Put my \(loose) subjects in it")), isOn: $draft.takesLoose).accessibilityIdentifier("take-loose") }
                    if let next { TickLine(text: LearningModel.shared.studies?.type == .school ? Text("I am in class \(next) now") : Text("I am in year \(next) now"), isOn: $movesUp).accessibilityIdentifier("move-up") }
                    if moves, draft.kind == .start, next == nil { Button { dismiss(); model.opensSettings = .studies; model.showsYou = true } label: { Text("Moving on to college, admission or university? Change your studies in Settings").type(.body).foregroundStyle(Color.brand).multilineTextAlignment(.leading).frame(minHeight: Size.tap) }.buttonStyle(.plain) }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                }
                .page()
            }
            .scrollDismissesKeyboard(.interactively).softEdges().background(Color.paper).navigationTitle(Text(title(w))).navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")) }
                ToolbarItem(placement: .confirmationAction) { Button { save(next) } label: { if isBusy { ProgressView() } else { Text(action) } }.disabled(isBusy || !draft.canSave).accessibilityIdentifier("term-save") }
            }
        }
        .interactiveDismissDisabled(isBusy).onAppear { if loose > 0 { draft.takesLoose = true } }
    }
    private var action: LocalizedStringResource { switch draft.kind { case .start: "Start"; case .edit: "Save"; case .past: "Add" } }
    private func title(_ w: TermWords) -> LocalizedStringResource {
        switch draft.kind {
        case .start: w.pick("Start a new semester", year: "Start a new year", block: "Start a new block"); case .edit: w.pick("Edit semester", year: "Edit year", block: "Edit block")
        case .past: w.pick("Add an earlier semester", year: "Add an earlier year", block: "Add an earlier block")
        }
    }
    private func line(_ w: TermWords) -> LocalizedStringResource {
        switch draft.kind {
        case .start: w.pick("New courses will go here. Nothing in your other semesters changes.", year: "New subjects will go here. Nothing in your other years changes.", block: "New courses will go here. Nothing in your other blocks changes.")
        case .edit: "The dates help the calendar open in the right place."
        case .past: w.pick("For a semester from before you used Spectrelo. Its GPA and credits are enough.", year: "For a year from before you used Spectrelo. Its GPA is enough.", block: "For a block from before you used Spectrelo. Its GPA and credits are enough.")
        }
    }
    private func save(_ next: Int?) {
        isBusy = true; trouble = nil; let d = draft, up = movesUp ? next : nil
        Task {
            do {
                try await LearningModel.shared.change { _ = try await $0.save(d, token: $1) }
                if let up { try? await LearningModel.shared.moveUp(to: up) }
                dismiss(); started()
            } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}
/// A day that may stay empty.
private struct OwnDay: View {
    let title: LocalizedStringResource
    @Binding var day: String?
    @Environment(AppModel.self) private var model
    var body: some View {
        HStack(spacing: Space.s) {
            if day != nil {
                DatePicker(selection: Binding { day.flatMap { studyDate($0, in: model.zone) } ?? .now } set: { day = studyDay($0, in: model.zone) }, displayedComponents: .date) { Text(title).type(.body).foregroundStyle(Color.ink) }.environment(\.timeZone, model.zone)
                Button { withAnimation(Motion.quick) { day = nil } } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap) }.buttonStyle(.plain).accessibilityLabel(Text("No date"))
            } else {
                Text(title).type(.body).foregroundStyle(Color.ink); Spacer(minLength: 0)
                Button { withAnimation(Motion.quick) { day = studyDay(.now, in: model.zone) } } label: { Text("Choose").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityLabel(Text(title))
            }
        }
        .padding(.leading, Space.l).padding(.trailing, Space.s).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner))
    }
}

/// Every subject's credits and grade on one page, or the whole at once. Later the same page corrects them.
struct FinishTermPage: View {
    let id: String
    @State private var form: TermFinish?
    @State private var isGone = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var starts = false
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let learning = LearningModel.shared, w = learning.words
        SmallPage(title: title(w), line: form?.term.isFinished == false ? Text("Enter what you have. You can leave boxes empty and add the grades when results are out.") : Text(verbatim: "")) {
            if let f = Binding($form) { fields(f, w) }
            else if isGone { EmptyCard(symbol: "calendar", words: w.pick("This semester is no longer here", year: "This year is no longer here", block: "This block is no longer here")) }
            else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { WaitingRows() }
        }
        .scrollDismissesKeyboard(.interactively)
        .task(id: LearningModel.key(model)) { await load() }
        .sheet(isPresented: $starts, onDismiss: { dismiss() }) { TermSheet(draft: TermDraft(.start, name: StudyTerm.next(after: form?.term.name)), moves: w == .year) }
    }
    private func title(_ w: TermWords) -> LocalizedStringResource {
        guard let t = form?.term else { return w.pick("Finish semester", year: "Finish the year", block: "Finish block") }
        return t.isFinished ? "Grades of \(t.name)" : "Finish \(t.name)"
    }
    @ViewBuilder private func fields(_ f: Binding<TermFinish>, _ w: TermWords) -> some View {
        let v = f.wrappedValue
        if v.book.keptOut > 0 { KeptOutCard(count: v.book.keptOut) { await load() } }
        if !v.courses.isEmpty {
            Picker(selection: f.byTotal.animation(Motion.quick)) { Text(w.pick("Each course", year: "Each subject")).tag(false); Text(w.pick("Only the semester GPA", year: "Only the GPA of the year", block: "Only the block GPA")).tag(true) } label: { Text("How to enter grades") }.pickerStyle(.segmented).accessibilityIdentifier("finish-way")
        }
        if v.byTotal {
            Text(v.bySubject ? "The GPA on your result sheet. Subjects are then not counted one by one." : "The GPA and credits on your result sheet. Courses are then not counted one by one.").type(.body).foregroundStyle(Color.muted)
            WritingBox(title: w.pick("Semester GPA", year: "GPA of the year", block: "Block GPA"), text: f.gpa, keys: .decimalPad).accessibilityIdentifier("finish-gpa")
            if !v.bySubject { WritingBox(title: "Credits", text: f.credits, keys: .decimalPad).accessibilityIdentifier("finish-credits") }
            Text("Your GPA is out of \(v.book.scale)").type(.detail).foregroundStyle(Color.muted)
            if v.isHalf { Text("Enter both the GPA and the credits.").type(.detail).foregroundStyle(Color.muted) }
        } else {
            ForEach(v.courses) { c in GradeBoxes(course: c, book: v.book, typed: Binding { f.wrappedValue.typed[c.id] ?? .init() } set: { f.wrappedValue.typed[c.id] = $0 }, showsName: true) }
            if !v.bySubject || v.book.scale == 5 { Text(v.bySubject ? "This is a plain average. Your board counts the fourth subject and a failed subject differently: tick “Do not count”, or type the GPA from your result sheet." : "Tick “Do not count” for a course you took again, so that only one of them counts.").type(.detail).foregroundStyle(Color.muted) }
            Group {
                if let r = v.result { v.bySubject ? Text("Average \(Text(mark: r.gpa)) · \(Text("\(r.count) subjects"))") : Text("GPA \(Text(mark: r.gpa)) · \(Text(credits: r.credits))") }
                else { Text(v.bySubject ? "The average appears here once a subject has a final grade." : w.pick("The semester GPA appears here once a course has credits and a grade.", year: "The semester GPA appears here once a course has credits and a grade.", block: "The block GPA appears here once a course has credits and a grade.")) }
            }
            .type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("finish-result")
        }
        if v.isWrong, !v.isHalf { Text("A number does not fit. Check the boxes.").type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("finish-wrong") }
        if !v.term.isFinished { Text(w.pick("Unfinished topics and tasks are no problem. Everything stays readable under “Past semesters”, and you can reopen it.", year: "Unfinished chapters and tasks are no problem. Everything stays readable under “Past years”, and you can reopen it.", block: "Unfinished topics and tasks are no problem. Everything stays readable under “Past blocks”, and you can reopen it.")).type(.detail).foregroundStyle(Color.muted) }
        if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        Button { send(v) } label: { if isBusy { ProgressView().tint(Color.onBrand) } else if v.term.isFinished { Text("Save") } else { Text(w.pick("Finish semester", year: "Finish the year", block: "Finish block")) } }.buttonStyle(MainButton()).disabled(isBusy || v.isWrong).accessibilityIdentifier("finish-send")
    }
    private func load() async {
        let learning = LearningModel.shared; learning.follow(model); trouble = nil
        do {
            let (terms, book) = try await learning.ask { async let t = $0.terms(token: $1), b = $0.gradeBook(token: $1); return try await (t, b) }
            guard let t = terms.first(where: { $0.id == id }) else { isGone = true; return }
            // What was typed stays when only the book behind it was asked for again.
            var new = TermFinish(t, book); if let old = form { new.typed = old.typed; new.byTotal = old.byTotal; new.gpa = old.gpa; new.credits = old.credits }
            form = new
        } catch { trouble = SignInTrouble(error, google: false) }
    }
    private func send(_ f: TermFinish) {
        isBusy = true; trouble = nil
        Task {
            do {
                try await LearningModel.shared.change { try await $0.finish(f, token: $1) }
                let learning = LearningModel.shared
                // No other one is open: the next is offered at once.
                if !f.term.isFinished, learning.terms.open(using: learning.subjects.value ?? []).isEmpty { starts = true } else { dismiss() }
            } catch {
                trouble = SignInTrouble(error, google: false)
                if (error as? APIError)?.problem?.code == "scale_changed" { let t = trouble; await load(); trouble = t }
            }
            isBusy = false
        }
    }
}

/// Credits, final grade, those of the lab, and "Do not count".
struct GradeBoxes: View {
    let course: GradeBook.Course, book: GradeBook
    @Binding var typed: TermFinish.Typed
    var showsName = false
    /// A college that counts in credits although the country's do not.
    var withCredits = false
    var body: some View {
        let plain = book.bySubject != nil && !withCredits
        VStack(alignment: .leading, spacing: Space.m) {
            if showsName { HStack(spacing: Space.m) { Capsule().fill(Subject(written: course.name).light).frame(width: 6, height: 24).accessibilityHidden(true); Text(verbatim: course.name).type(.headline).foregroundStyle(typed.isOut ?? course.isOut ? Color.muted : .ink) } }
            HStack(alignment: .bottom, spacing: Space.m) {
                if !plain { box("Credits", $typed.credits, course.credits, "credits") }
                box("Final grade", $typed.grade, course.grade, "grade", letters: true)
            }
            if course.hasLab, !plain { HStack(alignment: .bottom, spacing: Space.m) { box("Lab credits", $typed.labCredits, course.labCredits, "lab-credits"); box("Lab grade", $typed.labGrade, course.labGrade, "lab-grade", letters: true) } }
            TickLine(text: Text("Do not count"), isOn: Binding { typed.isOut ?? course.isOut } set: { typed.isOut = $0 }).accessibilityIdentifier("out-\(course.id)")
        }
        .card()
    }
    private func box(_ title: LocalizedStringResource, _ text: Binding<String?>, _ known: Double?, _ id: String, letters: Bool = false) -> some View {
        WritingBox(title: title, text: Binding { text.wrappedValue ?? TypedNumber.text(known) } set: { text.wrappedValue = $0 == TypedNumber.text(known) ? nil : $0 }, keys: letters && !book.letters.isEmpty ? .default : .decimalPad).accessibilityIdentifier("\(id)-\(course.id)")
    }
}

/// The one question about subjects that were put away before such ones counted.
struct KeptOutCard: View {
    let count: Int
    var answered: () async -> Void = {}
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Text("\(count) archived courses are left out of your GPA, as before. Count them?").type(.body).foregroundStyle(Color.ink)
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            HStack(spacing: Space.s) {
                Button { say(true) } label: { Text("Count") }.buttonStyle(MainButton()).accessibilityIdentifier("count-them")
                Button { say(false) } label: { Text("Leave out") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("leave-out")
            }
            .disabled(isBusy)
        }
        .card()
    }
    private func say(_ yes: Bool) { isBusy = true; trouble = nil; Task { do { try await LearningModel.shared.count(archived: yes); await answered() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}
