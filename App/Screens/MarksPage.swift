import SpectreloCore
import SwiftUI

/// Marks and GPA, worked out from what the student enters. Not official, not a forecast, and seen by nobody else.
struct MarksPage: View {
    @State private var opened: String?
    @State private var showsArchived = false
    /// A college that counts in credits: the first one saved makes it so.
    @State private var withCredits = false
    @State private var draft: SubjectDraft?
    @State private var earlier: TermDraft?
    @Environment(AppModel.self) private var model

    /// One line for the row that opens this page.
    static func line(_ g: GradeBook) -> Text {
        if let v = g.bySubject?.gpa ?? g.gpa { return Text("\(Text(mark: v)) of \(g.scale)") }
        return Text("Your GPA, your target and letter grades")
    }
    var body: some View {
        let learning = LearningModel.shared, w = learning.words
        SmallPage(title: "Marks and GPA", line: Text("Worked out from what you enter. Not official, and not a forecast. Only you see this page.")) {
            PocketLine()
            if model.hasSamples, !model.isDemo { SampleNote() }
            if let g = learning.grades.value {
                if g.isEmpty {
                    VStack(alignment: .leading, spacing: Space.xs) { Text(w.pick("Add a course first", year: "Add a subject first")).type(.headline).foregroundStyle(Color.ink); Text(w.pick("Your marks are kept by course.", year: "Your marks are kept by subject.")).type(.body).foregroundStyle(Color.muted) }.card()
                    Button { draft = SubjectDraft(new: .subject, course: nil) } label: { Text(w.pick("Add course", year: "Add subject")) }.buttonStyle(MainButton())
                } else {
                    GpaCard(book: g, w: w, addEarlier: { earlier = TermDraft(.past(scale: g.scale, needsCredits: g.bySubject == nil)) })
                    if !g.courses.isEmpty { SectionTitle(title: w.pick("Own courses", year: "Subjects")); rows(g.courses, g, w) }
                    if !g.archived.isEmpty {
                        Button { withAnimation(Motion.settle) { showsArchived.toggle() } } label: {
                            HStack { Text(w.pick("Archived courses (\(g.archived.count))", year: "Archived subjects (\(g.archived.count))")).type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(showsArchived ? 180 : 0)).accessibilityHidden(true) }.frame(minHeight: Size.tap).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityValue(showsArchived ? Text("Open") : Text("Closed")).accessibilityIdentifier("marks-archived")
                        if showsArchived { rows(g.archived, g, w) }
                    }
                    if g.bySubject != nil, !withCredits, learning.studies?.type == .college, learning.studies?.country != "BD" { Button { withAnimation(Motion.settle) { withCredits = true } } label: { Text("My college uses credits").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("use-credits") }
                    LettersPart(book: g, w: w).id("\(g.letters.map(\.letter)) \(g.scale)")
                }
            } else if learning.grades.trouble == nil { WaitingRows() }
            if let t = learning.grades.trouble { TroubleCard(trouble: t) { Task { await learning.loadSubjects() } } }
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable { await learning.loadSubjects() }
        .task(id: LearningModel.key(model)) { learning.follow(model); await learning.loadSubjects() }
        .sheet(item: $draft) { d in DraftEditor(given: d) { await learning.loadSubjects() } }
        .sheet(item: $earlier) { TermSheet(draft: $0) }
    }
    private func rows(_ all: [GradeBook.Course], _ g: GradeBook, _ w: TermWords) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { c in
                CourseMarks(course: c, book: g, w: w, withCredits: withCredits, isOpen: opened == c.id, toggle: { withAnimation(Motion.settle) { opened = opened == c.id ? nil : c.id } }, add: { draft = SubjectDraft(new: .mark, course: c.id, date: studyDay(.now, in: model.zone)) })
                if c.id != all.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
}

/// The GPA or what to do to get one, every semester or year under it, the target, and the scale all of it is on.
private struct GpaCard: View {
    let book: GradeBook, w: TermWords, addEarlier: () -> Void
    @State private var trouble: SignInTrouble?
    @State private var asks = false
    @State private var question: (scale: Int, clears: Int)?
    private var hasTerms: Bool { book.bySubject == nil && book.terms.contains { $0.term != nil } }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            VStack(alignment: .leading, spacing: 0) {
                Text(hasTerms ? "CGPA" : book.bySubject != nil && book.scale == 100 ? "Average mark" : "GPA").type(.headline).foregroundStyle(Color.ink)
                if let s = book.bySubject {
                    if let g = s.gpa {
                        figure(g); Text("Plain average of \(s.subjects) subjects").type(.detail).foregroundStyle(Color.muted)
                        if book.scale == 5 { Text("Your board counts the fourth subject and a failed subject differently.").type(.detail).foregroundStyle(Color.muted) }
                    } else if !book.courses.isEmpty { Text("Add a mark to see how you are doing in a subject; for your GPA, open a subject below and enter its final grade.").type(.body).foregroundStyle(Color.muted) }
                } else if let g = book.gpa { figure(g); Text("From \(Text(credits: book.credits))").type(.detail).foregroundStyle(Color.muted) }
                else { Text("Add a mark to see how you are doing in a course; for your GPA, open a finished course below and enter its credits and final grade.").type(.body).foregroundStyle(Color.muted) }
            }
            .accessibilityElement(children: .combine).accessibilityIdentifier("gpa-figure")
            if let s = book.bySubject { if !s.years.isEmpty { table(Text("Study year"), Text("Subjects"), s.years.map { ($0.term, $0.name, $0.subjects.map { Text($0, format: .number) } ?? Text(verbatim: "–"), $0.gpa) }, total: false) } }
            else if hasTerms { table(Text(w.pick("Semester", year: "Study year", block: "Block")), Text("Credits"), book.terms.map { ($0.term, $0.name, Text(mark: $0.credits ?? 0), $0.gpa) }, total: true) }
            if book.keptOut > 0 { KeptOutCard(count: book.keptOut) }
            if book.bySubject == nil, book.gpa != nil || book.target != nil { TargetPart(book: book, w: w, hasTerms: hasTerms) }
            if hasTerms || LearningModel.shared.studies?.offersTerms == true {
                Button(action: addEarlier) { Label { Text(w.pick("Add an earlier semester", year: "Add an earlier year", block: "Add an earlier block")) } icon: { Image(systemName: "plus") }.type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("add-earlier")
            }
            VStack(alignment: .leading, spacing: Space.xs) {
                Text(w.pick("Your GPA is out of", year: "Final grades are out of")).type(.detail).foregroundStyle(Color.muted)
                Picker(selection: Binding { book.scale } set: { set($0) }) { ForEach(GradeBook.scales, id: \.self) { Text($0, format: .number).tag($0) } } label: { Text(w.pick("Your GPA is out of", year: "Final grades are out of")) }.pickerStyle(.segmented).accessibilityIdentifier("scale")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .card()
        // The server counts what a lower scale would clear, and clears it only after a yes.
        .confirmationDialog("Change the scale and clear grades?", isPresented: $asks, titleVisibility: .visible, presenting: question) { q in Button("Clear and change", role: .destructive) { set(q.scale, clear: q.clears) } } message: { q in
            Text("\(q.clears) values do not fit the new scale and will be cleared: final grades, semester GPAs, your target or letter grades. Archived courses and courses in Trash count too. Nothing is converted to the new scale. Your credits and marks stay.")
        }
    }
    private func figure(_ n: Double) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Space.xs) { Text(mark: n).type(.display).foregroundStyle(Color.ink); Text(verbatim: "/ \(book.scale)").type(.headline, digits: true).foregroundStyle(Color.muted) }.environment(\.layoutDirection, .leftToRight)
    }
    private func table(_ first: Text, _ second: Text, _ rows: [(id: String?, name: String?, middle: Text, gpa: Double?)], total: Bool) -> some View {
        Grid(alignment: .trailing, horizontalSpacing: Space.m, verticalSpacing: 0) {
            GridRow { first.gridColumnAlignment(.leading); second; Text(book.bySubject != nil && book.scale == 100 ? "Average mark" : "GPA") }.type(.detail).foregroundStyle(Color.muted).padding(.bottom, Space.xs)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                Divider()
                GridRow {
                    if let id = r.id { NavigationLink { FinishTermPage(id: id) } label: { Text(verbatim: r.name ?? "").type(.body).foregroundStyle(Color.brand).multilineTextAlignment(.leading).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("gpa-of-\(id)") }
                    else { Text(w.pick("No semester", year: "No year", block: "No block")).type(.body).foregroundStyle(Color.ink).frame(minHeight: Size.tap) }
                    r.middle.type(.body, digits: true).foregroundStyle(Color.ink)
                    Text(mark: r.gpa ?? 0).type(.headline, digits: true).foregroundStyle(Color.ink)
                }
            }
            if total, let g = book.gpa { Divider(); GridRow { Text("CGPA"); Text(mark: book.credits); Text(mark: g) }.type(.headline, digits: true).foregroundStyle(Color.ink).frame(minHeight: Size.tap) }
        }
    }
    private func set(_ n: Int, clear: Int? = nil) {
        guard n != book.scale else { return }; trouble = nil
        Task {
            do { try await LearningModel.shared.setScale(n, clear: clear); await LearningModel.shared.loadSubjects() }
            catch let e as APIError where e.problem?.code == "confirm_required" { question = (n, e.problem?.clears ?? 0); asks = true }
            catch { trouble = SignInTrouble(error, google: false) }
        }
    }
}

/// The saved target, and what it takes: in the next credits, and on average in all that is left. Worked out here, stored nowhere.
private struct TargetPart: View {
    let book: GradeBook, w: TermWords, hasTerms: Bool
    @State private var isEditing = false
    @State private var target = ""
    @State private var degree = ""
    @State private var next: String?
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    private var title: LocalizedStringResource { hasTerms ? "Target CGPA" : "Target GPA" }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            if isEditing {
                Text(title).type(.headline).foregroundStyle(Color.ink)
                field(WritingBox(title: "GPA to aim for", text: $target, keys: .decimalPad)).accessibilityIdentifier("goal-gpa")
                field(WritingBox(title: "Credits in the whole degree", text: $degree, keys: .decimalPad)).accessibilityIdentifier("goal-degree")
                Text("Optional. Your university can tell you.").type(.detail).foregroundStyle(Color.muted)
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                HStack(spacing: Space.s) {
                    Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || !fits).accessibilityIdentifier("goal-save")
                    Button { withAnimation(Motion.settle) { isEditing = false } } label: { Text("Cancel") }.buttonStyle(MainButton(fill: .paper, text: .ink))
                }
            } else if let t = book.target {
                HStack { Text("\(Text(title)): \(Text(mark: t))").type(.headline, digits: true).foregroundStyle(Color.ink); Spacer(minLength: 0); Button { edit() } label: { Text("Edit").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("goal-edit") }
                if let left = book.left, left <= 0 { Text("All credits of your degree are already counted.").type(.body).foregroundStyle(Color.ink) } else {
                    let typed = next ?? TypedNumber.text(book.ahead), n = TypedNumber(typed).value.flatMap { $0 > 0 && $0 <= 1000 ? $0 : nil }
                    field(WritingBox(title: hasTerms ? w.pick("Credits next semester", year: "Credits next semester", block: "Credits next block") : "Credits still to take", text: Binding { typed } set: { next = $0 }, keys: .decimalPad)).accessibilityIdentifier("goal-credits")
                    VStack(alignment: .leading, spacing: Space.s) {
                        if let n, let a = book.aim(over: n) { say(a, t, n, whole: book.left == n).accessibilityIdentifier("goal-answer") }
                        if let left = book.left, left != n, let a = book.aim(over: left) { say(a, t, left, whole: true).accessibilityIdentifier("goal-rest") }
                    }
                    .type(.body, digits: true).foregroundStyle(Color.ink)
                }
            } else { Button { edit() } label: { Text("Set a target") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("goal") }
        }
        .padding(.top, Space.s)
    }
    /// A box on a card stands out by a line around it.
    private func field(_ b: WritingBox) -> some View { b.overlay(alignment: .bottom) { RoundedRectangle(cornerRadius: Size.inner).strokeBorder(Color.muted.opacity(0.35)).frame(height: 56).allowsHitTesting(false) } }
    private func say(_ a: GradeBook.Aim, _ t: Double, _ n: Double, whole: Bool) -> Text {
        switch a {
        case .reached: Text("Your GPA stays at \(Text(mark: t)) or above, whatever you get in those credits.")
        case .average(let need): whole ? Text("On average over all \(Text(credits: n)) left in your degree: \(Text(mark: need)).") : Text("To finish at \(Text(mark: t)), you need an average of \(Text(mark: need)) over the next \(Text(credits: n)).")
        case .out(let best): whole ? Text("\(Text(mark: t)) is out of reach. With the top grade in all \(Text(credits: n)) left, the highest possible is \(Text(mark: best)).") : Text("\(Text(mark: t)) cannot be reached in the next \(Text(credits: n)) alone. The highest possible after them is \(Text(mark: best)).")
        }
    }
    private func edit() { target = TypedNumber.text(book.target); degree = TypedNumber.text(book.degree); trouble = nil; withAnimation(Motion.settle) { isEditing = true } }
    private var fits: Bool { func ok(_ t: String, _ most: Double) -> Bool { switch TypedNumber(t) { case .none: true; case .wrong: false; case .number(let n): n <= most } }; return ok(target, Double(book.scale)) && ok(degree, 1000) }
    private func save() {
        func value(_ t: String) -> Double? { TypedNumber(t).value.flatMap { $0 > 0 ? $0 : nil } }
        isBusy = true; trouble = nil
        Task { do { try await LearningModel.shared.setTarget(value(target), degree: value(degree), scale: book.scale); withAnimation(Motion.settle) { isEditing = false; next = nil } } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// One subject: how it stands, and once tapped what the rest has to bring, its marks, credits and final grade.
private struct CourseMarks: View {
    let course: GradeBook.Course, book: GradeBook, w: TermWords, withCredits: Bool, isOpen: Bool, toggle: () -> Void, add: () -> Void
    @State private var form: FinalGrade?
    @State private var isBusy = false
    @State private var saved = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        let plain = book.bySubject != nil && !withCredits
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(spacing: Space.m) {
                    Capsule().fill(Subject(written: course.name).light).frame(width: 6, height: 36).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) { Text(verbatim: course.name).type(.headline).foregroundStyle(Color.ink); FlowRow(spacing: Space.s) { facts }.type(.detail, digits: true).foregroundStyle(Color.muted) }.multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true)
                }
                .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect).accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed")).accessibilityIdentifier("marks-of-\(course.id)")
            if isOpen {
                VStack(alignment: .leading, spacing: Space.m) {
                    MarkSummary(course: course, scale: book.scale)
                    if let m = course.marked, m.counted < m.count { Text("\(m.count - m.counted) marks have no weight, so they are left out.").type(.detail).foregroundStyle(Color.muted) }
                    HStack(spacing: Space.l) {
                        Button(action: add) { Label("Add a mark", systemImage: "plus").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("marks-add-\(course.id)")
                        NavigationLink { SubjectPage(id: course.id, name: course.name, first: .marks) } label: { Text("See the marks").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("marks-see-\(course.id)")
                    }
                    .buttonStyle(.plain)
                    Text(w.pick("When the course is finished", year: "When the result is out")).type(.headline).foregroundStyle(Color.ink)
                    Text(plain ? "A subject counts in your average once it has a final grade." : "A course counts in your GPA once it has both, also after you archive it.").type(.detail).foregroundStyle(Color.muted)
                    GradeBoxes(course: course, book: book, typed: Binding { form?.typed ?? .init() } set: { var f = form ?? FinalGrade(course); f.typed = $0; form = f; saved = false }, withCredits: withCredits)
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text(saved ? "Saved" : "Save") } }.buttonStyle(MainButton()).disabled(isBusy || form?.isChanged != true || form?.isWrong(in: book) == true).accessibilityIdentifier("marks-save-\(course.id)")
                }
                .padding(.horizontal, Space.l).padding(.bottom, Space.l)
            }
        }
    }
    @ViewBuilder private var facts: some View {
        if let p = course.marked?.percent { Text("\(Text(p / 100, format: .percent.precision(.fractionLength(0...1)))) so far") } else { Text("No marks yet") }
        if let g = course.grade { Text("Final grade \(Text(mark: g))") }
        if let p = course.labMarked?.percent { Text("Lab \(Text(p / 100, format: .percent.precision(.fractionLength(0...1))))") }
        if course.hasLab, let g = course.labGrade { Text("Lab grade \(Text(mark: g))") }
        if course.isOut { Text("not counted") }
    }
    private func save() {
        guard let f = form else { return }; isBusy = true; trouble = nil; let b = book
        Task {
            do { try await LearningModel.shared.change { try await $0.save(f, in: b, token: $1) }; if form == f { form = nil }; saved = true }
            catch { trouble = SignInTrouble(error, google: false); if (error as? APIError)?.problem?.code == "scale_changed" { await LearningModel.shared.loadSubjects() } }
            isBusy = false
        }
    }
}

/// The student's own table of letters. Never shown as anyone's official one.
private struct LettersPart: View {
    let book: GradeBook, w: TermWords
    private struct Row: Identifiable, Equatable { let id = UUID(); var letter = "", points = "" }
    @State private var isOpen = false
    @State private var rows: [Row] = []
    @State private var isBusy = false
    @State private var saved = false
    @State private var trouble: SignInTrouble?
    init(book: GradeBook, w: TermWords) { self.book = book; self.w = w; _rows = State(initialValue: book.letters.map { Row(letter: $0.letter, points: TypedNumber.text($0.points)) }) }
    private var read: [GradeBook.Letter]? {
        let all = rows.compactMap { r -> GradeBook.Letter? in let l = r.letter.trimmingCharacters(in: .whitespaces); guard !l.isEmpty, let p = TypedNumber(r.points).value, p <= Double(book.scale) else { return nil }; return .init(letter: String(l.prefix(8)), points: p) }
        return all.count == rows.count && Set(all.map { $0.letter.lowercased() }).count == all.count ? all : nil
    }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.m) {
            Button { withAnimation(Motion.settle) { isOpen.toggle() } } label: {
                HStack { Text("Letter grades").type(.headline).foregroundStyle(Color.ink); Spacer(minLength: 0); Image(systemName: "chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted).rotationEffect(.degrees(isOpen ? 180 : 0)).accessibilityHidden(true) }.frame(minHeight: Size.tap).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(isOpen ? Text("Open") : Text("Closed")).accessibilityIdentifier("letters")
            if isOpen {
                Text(w.pick("Write your own university’s table here. Then you can type a letter as a final grade.", year: "Write your board’s or school’s table here. Then you can type a letter as a final grade.")).type(.body).foregroundStyle(Color.muted)
                ForEach(Array($rows.enumerated()), id: \.element.id) { i, $r in
                    HStack(spacing: Space.s) {
                        cell(Text("Letter \(i + 1)"), $r.letter, .asciiCapable).accessibilityIdentifier("letter-\(i)"); cell(Text("Points for letter \(i + 1)"), $r.points, .decimalPad).accessibilityIdentifier("points-\(i)")
                        Button { let id = r.id; withAnimation(Motion.settle) { rows.removeAll { $0.id == id } }; saved = false } label: { Image(systemName: "trash").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap) }.buttonStyle(.plain).accessibilityLabel(Text("Remove \(r.letter.isEmpty ? "\(i + 1)" : r.letter)"))
                    }
                }
                Button { withAnimation(Motion.settle) { rows.append(Row()) } } label: { Label("Add a letter", systemImage: "plus") }.buttonStyle(MainButton(fill: .paper, text: .ink)).disabled(rows.count >= 20).accessibilityIdentifier("letter-add")
                if rows.isEmpty, book.scale == 4 || book.scale == 5 { Button { withAnimation(Motion.settle) { rows = example } } label: { Text("Fill in an example") }.buttonStyle(MainButton(fill: .paper, text: .ink)).accessibilityIdentifier("letter-example") }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                if !rows.isEmpty || !book.letters.isEmpty { Button { save() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text(saved ? "Saved" : "Save") } }.buttonStyle(MainButton()).disabled(isBusy || read == nil).accessibilityIdentifier("letter-save") }
            }
        }
        .card()
    }
    private func cell(_ name: Text, _ text: Binding<String>, _ keys: UIKeyboardType) -> some View {
        TextField(text: text) { name }.type(.body, digits: true).foregroundStyle(Color.ink).keyboardType(keys).autocorrectionDisabled().textInputAutocapitalization(.characters).padding(.horizontal, Space.m).frame(minHeight: 48).background(Color.paper, in: .rect(cornerRadius: Size.inner)).environment(\.layoutDirection, .leftToRight).accessibilityLabel(name)
    }
    private var example: [Row] {
        let t: [(String, Double)] = book.scale == 5 ? [("A+", 5), ("A", 4), ("A-", 3.5), ("B", 3), ("C", 2), ("D", 1), ("F", 0)]
            : [("A+", 4), ("A", 3.75), ("A-", 3.5), ("B+", 3.25), ("B", 3), ("B-", 2.75), ("C+", 2.5), ("C", 2.25), ("D", 2), ("F", 0)]
        return t.map { Row(letter: $0.0, points: TypedNumber.text($0.1)) }
    }
    private func save() { guard let l = read else { return }; isBusy = true; trouble = nil; Task { do { try await LearningModel.shared.setLetters(l, scale: book.scale); saved = true } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false } }
}
