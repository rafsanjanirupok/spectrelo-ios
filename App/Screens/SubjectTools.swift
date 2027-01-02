import SpectreloCore
import SwiftUI

/// The year or semester a subject belongs to, or a new one.
struct TermChoice: View {
    @Binding var term: String?
    @State private var asks = false
    @State private var name = ""
    @State private var trouble: SignInTrouble?
    var body: some View {
        let w = LearningModel.shared.words, all = LearningModel.shared.terms.filter { !$0.isFinished || $0.id == term }
        let title = w == .plain ? LocalizedStringResource("Term (optional)") : w.pick("Semester (optional)", year: "School year (optional)", block: "Block (optional)")
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).type(.detail).foregroundStyle(Color.muted).accessibilityHidden(true)
            Menu {
                Picker(selection: $term) { Text("No term").tag(String?.none); ForEach(all) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text(title) }
                Button("New study term", systemImage: "plus") { name = ""; asks = true }
            } label: {
                HStack(spacing: Space.m) {
                    Group { if let t = all.first(where: { $0.id == term }) { Text(verbatim: t.name) } else { Text("No term") } }.type(.body).foregroundStyle(Color.ink)
                    Spacer(); Image(systemName: "chevron.up.chevron.down").font(.footnote.weight(.semibold)).foregroundStyle(Color.muted)
                }
                .padding(.horizontal, Space.l).frame(minHeight: 56).background(Color.card, in: .rect(cornerRadius: Size.inner))
            }
            .accessibilityLabel(Text(title)).accessibilityIdentifier("term")
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
        }
        .alert(Text("New study term"), isPresented: $asks) {
            TextField(text: $name) { Text("For example: Year 2") }.accessibilityIdentifier("term-new")
            Button("Add") { add() }; Button("Cancel", role: .cancel) {}
        } message: { Text("Terms group subjects, for example “Year 2” or “Semester 3”.") }
    }
    private func add() {
        let n = name.trimmingCharacters(in: .whitespacesAndNewlines); guard !n.isEmpty else { return }
        trouble = nil; Task { do { term = try await LearningModel.shared.add(term: n).id } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

/// How often a chapter was read through, and one more or one less.
struct RoundChip: View {
    let chapter: SubjectChapter, changed: () async -> Void
    @State private var isBusy = false
    var body: some View {
        let n = chapter.rounds
        Menu {
            if let d = chapter.roundOn { Text("Round \(n) finished on \(Text(plan: d, .dateTime.day().month()))") } else { Text("No round finished yet") }
            if n < 20 { Button("Finished round \(n + 1)", systemImage: "checkmark") { set(n + 1) } }
            if n > 0 { Button("Undo the last round", systemImage: "arrow.uturn.backward") { set(n - 1) } }
            Divider()
            Picker(selection: Binding { chapter.covered } set: { cover($0) }) { ForEach(Covered.allCases, id: \.self) { c in Label { Text(c.name) } icon: { Image(systemName: c.symbol) }.tag(Covered?.some(c)) } } label: { Text("How far are you?") }
            if chapter.covered != nil { Button("Take the mark away", systemImage: "xmark") { cover(nil) } }
        } label: {
            HStack(spacing: Space.xs) {
            if let c = chapter.covered, c != .notStarted { Image(systemName: c.symbol).font(.footnote.weight(.semibold)).foregroundStyle(Color.right).accessibilityHidden(true) }
            Text("R\(n)").type(.detail, digits: true).foregroundStyle(n > 0 ? Color.onBrand : .muted).padding(.horizontal, Space.s).padding(.vertical, Space.xs).background(n > 0 ? Color.brand : .paper, in: .capsule).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect)
            }
        }
        .disabled(isBusy).padding(.trailing, Space.s).accessibilityLabel(Text("Reading rounds of \(Text(verbatim: chapter.name)): \(n)")).accessibilityValue(Text(chapter.covered?.name ?? "How far are you?")).accessibilityIdentifier("round-\(chapter.id)")
    }
    private func cover(_ c: Covered?) { isBusy = true; Task { try? await LearningModel.shared.ask { try await $0.cover(chapter: chapter.id, c, token: $1) }; await changed(); isBusy = false } }
    private func set(_ n: Int) { isBusy = true; Task { try? await LearningModel.shared.ask { try await $0.read(chapter: chapter.id, rounds: n, token: $1) }; await changed(); isBusy = false } }
}

/// The reading round under way, with the days left until the next exam.
struct RoundLine: View {
    let round: (number: Int, left: Int), total: Int, exam: SubjectMark?
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text("Round \(round.number): \(round.left) of \(total) chapters left").type(.headline, digits: true).foregroundStyle(Color.ink)
            if let exam {
                let days = PlanDate.days(from: studyDay(.now, in: model.zone), to: exam.date)
                if days == 0 { Text("\(Text(verbatim: exam.name.alone)) is today").type(.detail).foregroundStyle(Color.muted) } else {
                    Text("Days until \(Text(verbatim: exam.name.alone)): \(days). About \(Int((Double(round.left) / Double(days)).rounded(.up))) chapters a day.").type(.detail, digits: true).foregroundStyle(Color.muted)
                }
            }
        }
        .card().accessibilityElement(children: .combine).accessibilityIdentifier("round-line")
    }
}

/// Checked chapter lists: whole subjects with their chapters, or chapters for one subject.
struct ReadyChapters: View {
    let subject: String?, added: () async -> Void
    /// The list the search found stands first.
    private let first: String?, showsOthers: Bool
    init(subject: String?, first: String? = nil, showsOthers: Bool = false, added: @escaping () async -> Void) { self.subject = subject; self.first = first; self.showsOthers = showsOthers; self.added = added }
    @State private var all = Loaded<[ChapterList]>()
    @State private var chosen: Set<String> = []
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @State private var nothingNew = false
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            SmallPage(title: "Start with a chapter list", line: subject == nil ? Text("Choose your subjects. Each one is added with its chapters, and you can change them later.") : Text("Choose lists to add their chapters to this subject. Chapters you already have are not added twice.")) {
                if let lists = all.value {
                    let some = lists.filter { subject == nil || $0.space == nil }, fit = some.filter { $0.id == first } + some.filter { $0.id != first }
                    if fit.isEmpty { EmptyCard(symbol: "list.number", words: "There are no lists to add right now.") }
                    ForEach(fit.filter(\.isFront)) { row($0) }
                    let others = fit.filter { !$0.isFront }
                    if !others.isEmpty { OtherLevels(levels: others.map(\.levels), names: others.map(\.course), isOpen: showsOthers) { ForEach(others) { row($0) } } }
                } else if let t = all.trouble { TroubleCard(trouble: t) { Task { await load() } } } else { WaitingRows() }
                Text("Lists from your classes appear here once they are checked. The others are in the class, under Chapter lists.").type(.detail).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
            .foot {
                VStack(spacing: Space.xs) {
                    if nothingNew { Text("You already have all of these chapters.").type(.detail).foregroundStyle(Color.muted) }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Button { take() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else if chosen.isEmpty { Text("Choose a list") } else { Text("Add the chosen lists: \(chosen.count)") } }
                        .buttonStyle(MainButton()).disabled(isBusy || chosen.isEmpty).accessibilityIdentifier("take-chapters")
                }
            }
        }
        .task { await load() }
    }
    private func row(_ l: ChapterList) -> some View {
        let isOn = chosen.contains(l.id), isThere = subject == nil && l.toAdd == 0
        return VStack(alignment: .leading, spacing: Space.xs) {
            Button { nothingNew = false; if isOn { chosen.remove(l.id) } else if chosen.count < 20 { chosen.insert(l.id) } } label: {
                HStack(alignment: .top, spacing: Space.m) {
                    Image(systemName: isThere ? "checkmark" : isOn ? "checkmark.square.fill" : "square").font(.title3).foregroundStyle(isOn ? Color.brand : .muted)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: l.course).type(.headline).foregroundStyle(Color.ink)
                        if let p = l.programme { Text(verbatim: p).type(.detail).foregroundStyle(Color.muted) }
                        if !l.isFront { LevelMark(levels: l.levels).padding(.vertical, Space.xs) }
                        if isThere { Text("Already in your subjects").type(.detail).foregroundStyle(Color.muted) } else { Text("Chapters: \(l.chapters.count)").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    Spacer(minLength: 0)
                }
                .multilineTextAlignment(.leading).frame(minHeight: Size.tap).contentShape(.rect)
            }
            .buttonStyle(.plain).disabled(isThere).accessibilityAddTraits(isOn ? .isSelected : []).accessibilityIdentifier("ready-\(l.id)")
            DisclosureGroup { VStack(alignment: .leading, spacing: Space.xs) { ForEach(Array(l.chapters.enumerated()), id: \.offset) { _, c in Text(verbatim: c).type(.body).foregroundStyle(Color.ink).frame(maxWidth: .infinity, alignment: .leading) } } } label: { Text("Show chapters").type(.detail).foregroundStyle(Color.brand).frame(minHeight: Size.tap) }
        }
        .card()
    }
    private func load() async { do { all.take(try await LearningModel.shared.ask { try await $0.readyChapters(token: $1) }) } catch { all.fail(error) } }
    private func take() {
        let lists = (all.value ?? []).filter { chosen.contains($0.id) }, into = subject; isBusy = true; trouble = nil
        Task {
            do { let n = try await LearningModel.shared.ask { try await $0.take(lists, into: into, token: $1) }; await added(); if n > 0 { dismiss() } else { nothingNew = true; chosen = []; await load() } } catch { trouble = SignInTrouble(error, google: false) }
            isBusy = false
        }
    }
}

/// What goes along when a subject is deleted, before it is.
struct DeleteSubject: View {
    let subject: OwnSubject, archive: () -> Void, delete: () -> Void
    @State private var loss = Loaded<SubjectLoss>()
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Text("Delete \(Text(verbatim: subject.name.alone))?").type(.title)
                if let l = loss.value {
                    if l.isNothing { Text("This subject is empty, so nothing else is affected.").type(.body) } else {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            Text("This goes along:").type(.headline)
                            if l.chapters > 0 { Text("Chapters: \(l.chapters)").type(.body, digits: true) }
                            if l.questions > 0 { Text("Questions: \(l.questions)").type(.body, digits: true) }
                            if l.answers > 0 { Text("Answers in your history: \(l.answers)").type(.body, digits: true) }
                            if l.notes > 0 { Text("Notes: \(l.notes)").type(.body, digits: true) }
                            if l.doubts > 0 { Text("Doubts: \(l.doubts)").type(.body, digits: true) }
                        }
                        .accessibilityElement(children: .combine).accessibilityIdentifier("loss")
                    }
                } else if loss.trouble == nil { ProgressView().frame(maxWidth: .infinity) }
                Text("It stays in the trash for 30 days, then it is gone for good. The archive hides it and keeps everything.").type(.body).foregroundStyle(Color.muted)
                Button { archive(); dismiss() } label: { Text("Put away in the archive") }.buttonStyle(MainButton()).accessibilityIdentifier("archive-instead")
                Button(role: .destructive) { delete(); dismiss() } label: { Text("Delete") }.buttonStyle(MainButton(fill: .card, text: .wrong)).accessibilityIdentifier("delete-now")
                Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain)
            }
            .foregroundStyle(Color.ink).padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
        .task { let id = subject.id; do { loss.take(try await LearningModel.shared.ask { try await $0.loss(of: id, token: $1) }) } catch { loss.fail(error) } }
    }
}
