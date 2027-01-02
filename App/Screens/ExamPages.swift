import SpectreloCore
import SwiftUI

/// Every exam handed in, newest first. Behind the bar's button and the boxes on Today.
struct ResultsView: View {
    var home = ExamHome.chapters
    @State private var isWritten = false
    @State private var shown = false
    @Environment(AppModel.self) private var model
    @State private var rows: [Exam] = []
    @State private var next: Int? = 1
    @State private var isLoaded = false
    @State private var trouble: SignInTrouble?
    @State private var desk: ExamDesk?
    var body: some View {
        SmallPage(title: home != .chapters ? "Past exams" : "My results", line: Text("Every exam you handed in")) {
            if home != .chapters { Picker(selection: $isWritten) { Text("MCQ").tag(false); Text("CQ and written").tag(true) } label: { Text("Kind of exam") }.pickerStyle(.segmented).accessibilityIdentifier("kind") }
            if rows.isEmpty, isLoaded { Text("Your results stand here after the first exam.").type(.body).foregroundStyle(Color.muted).card() }
            if !rows.isEmpty {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { e in
                        Button { desk = ExamDesk(.past(e.id, home), exams: model.exams) } label: { ExamRow(subject: e.subject, percent: e.result?.percent, title: home == .free ? e.freeName(model.language) : e.name) { line(e) } }
                            .buttonStyle(.plain).accessibilityIdentifier("past-\(e.id)").onAppear { if e.id == rows.last?.id { Task { await more() } } }
                        if e.id != rows.last?.id { RowLine(inset: 72) }
                    }
                }
                .rows()
            }
            if let trouble { TroubleCard(trouble: trouble) { Task { await more() } } } else if !isLoaded { WaitingRows() }
        }
        .task(id: isWritten) { if shown != isWritten { shown = isWritten; rows = []; next = 1; isLoaded = false }; if !isLoaded { await more() } }
        .modifier(DeskCover(desk: $desk))
    }
    @ViewBuilder private func line(_ e: Exam) -> some View {
        if let r = e.result {
            let day = Text(r.at, format: .dateTime.day().month(.abbreviated))
            if let b = e.bank, b.isWritten {
                if b.total == 0, let c = b.checks, c.right + c.partly + c.wrong > 0 { Text("\(Text("Right: \(c.right), partly: \(c.partly), wrong: \(c.wrong)")), \(day)") } else if let s = r.score { b.isForTeacher ? Text("\(Text(s, format: .number)) of \(Text(b.total, format: .number)), \(day)") : Text("Own marks: \(Text(s, format: .number)) of \(Text(b.total, format: .number)), \(day)") } else { b.isForTeacher ? Text("With the teacher, \(day)") : Text("Not all parts are marked, \(day)") }
            } else { Text("\(Int(r.score ?? 0)) of \(e.count) right, \(day)") }
        }
    }
    private func more() async {
        guard let page = next else { return }
        next = nil; trouble = nil
        let isWritten = isWritten
        do {
            let p = try await model.exams.ask { home != .chapters ? try await $0.bankHistory(written: isWritten, page: page, of: home, token: $1) : try await $0.examHistory(page: page, token: $1) }
            guard isWritten == self.isWritten else { return }
            let known = Set(rows.map(\.id)); rows += p.rows.filter { !known.contains($0.id) }; next = p.next; isLoaded = true
        } catch { if isWritten == self.isWritten { next = page; trouble = SignInTrouble(error, google: false) } }
    }
}

/// The questions the last answers leave wrong or skipped.
struct AgainView: View {
    @Environment(AppModel.self) private var model
    @State private var which = ExamRetry.Which.both
    @State private var desk: ExamDesk?
    var body: some View {
        SmallPage(title: "Try again", line: Text("What you got wrong or skipped. A right answer takes it off the list.")) {
            Picker(selection: $which.animation(Motion.quick)) { Text("Both").tag(ExamRetry.Which.both); Text("Wrong").tag(ExamRetry.Which.wrong); Text("Left out").tag(ExamRetry.Which.skipped) } label: { Text("Try again") }.pickerStyle(.segmented)
            if let c = model.exams.counts {
                let all = ExamRetry(which)
                if c.count(all) == 0 { Text("Nothing left here. Well done.").type(.body).foregroundStyle(Color.muted).card() } else {
                    row(all, Text("All chapters"), c, subject: nil).rows()
                    if c.wrong + c.skipped > c.max { Text("One exam holds up to \(c.max) questions.").type(.detail, digits: true).foregroundStyle(Color.muted) }
                    ForEach(c.subjects.filter { c.count(ExamRetry(which, subject: $0.subject)) > 0 }, id: \.subject) { s in
                        SectionTitle(title: s.subject.name)
                        VStack(spacing: 0) {
                            row(ExamRetry(which, subject: s.subject), Text("The whole subject"), c, subject: s.subject)
                            ForEach(s.chapters.filter { c.count(ExamRetry(which, chapter: $0.id)) > 0 }) { ch in RowLine(inset: Space.l); row(ExamRetry(which, chapter: ch.id), Text(verbatim: ch.title), c, subject: s.subject) }
                        }
                        .rows()
                    }
                }
            } else if let t = model.exams.trouble { TroubleCard(trouble: t) { Task { await model.exams.load() } } } else { WaitingRows() }
        }
        .task { await model.exams.load() }
        .modifier(DeskCover(desk: $desk))
    }
    private func row(_ r: ExamRetry, _ title: Text, _ c: RetryCounts, subject: Subject?) -> some View {
        Button { desk = ExamDesk(.retry(r, count: c.count(r)), exams: model.exams) } label: {
            HStack(spacing: Space.m) {
                title.type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Text("\(c.count(r)) questions").type(.detail, digits: true).foregroundStyle(Color.muted)
                Image(systemName: "play.fill").font(.footnote).foregroundStyle(subject?.text ?? .brand).accessibilityHidden(true)
            }
            .padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.row).contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityIdentifier("retry-\(r.chapter ?? r.subject?.rawValue ?? "all")")
    }
}

/// Kept questions. A bookmark taken off here stays in sight until the page is opened again, so a slip can be put right.
struct SavedQuestionsView: View {
    var home = ExamHome.chapters
    @Environment(AppModel.self) private var model
    @State private var sort = BookmarkSort.newest
    @State private var subject: Subject?
    @State private var rows: [ExamQuestion] = []
    @State private var next: Int? = 1
    @State private var isLoaded = false
    @State private var trouble: SignInTrouble?
    var body: some View {
        SmallPage(title: "Bookmarks", line: Text("Questions you kept")) {
            if home == .chapters { HStack {
                Menu { Picker(selection: $subject) { Text("All subjects").tag(Subject?.none); ForEach([Subject.physics, .chemistry, .maths], id: \.self) { Text($0.name).tag(Subject?.some($0)) } } label: { Text("Subject") } } label: { ChipFace(text: subject.map { Text($0.name) } ?? Text("All subjects")) }.accessibilityIdentifier("saved-subject")
                Menu { Picker(selection: $sort) { Text("Newest first").tag(BookmarkSort.newest); Text("Oldest first").tag(BookmarkSort.oldest); Text("By chapter").tag(BookmarkSort.chapter) } label: { Text("Order") } } label: { ChipFace(text: sort == .newest ? Text("Newest first") : sort == .oldest ? Text("Oldest first") : Text("By chapter")) }.accessibilityIdentifier("saved-order")
            } }
            if rows.isEmpty, isLoaded { Text("Tap the bookmark beside a question to keep it here.").type(.body).foregroundStyle(Color.muted).card() }
            LazyVStack(spacing: Space.m) {
                ForEach(rows) { q in
                    ReviewCard(question: q, number: nil, pick: nil, exams: model.exams) { QuestionTools(question: q, isOn: q.isBookmarked) { keep(q.id, $0) } }
                        .onAppear { if q.id == rows.last?.id { Task { await more() } } }
                }
            }
            if let trouble { TroubleCard(trouble: trouble) { Task { await more() } } } else if !isLoaded { WaitingRows() }
        }
        .overlay { OwnMark() }.modifier(NobodyWatches())
        .task(id: "\(sort) \(subject?.rawValue ?? "")") { rows = []; next = 1; isLoaded = false; await more() }
    }
    private func more() async {
        guard let page = next else { return }
        next = nil; trouble = nil
        let sort = sort, subject = subject
        do {
            let p = try await model.exams.ask { home != .chapters ? try await $0.bankBookmarks(page: page, of: home, token: $1) : try await $0.examBookmarks(sort, subject: subject, chapter: nil, page: page, token: $1) }
            guard sort == self.sort, subject == self.subject else { return }
            let known = Set(rows.map(\.id)); rows += p.rows.filter { !known.contains($0.id) }; next = p.next; isLoaded = true
        } catch { if sort == self.sort, subject == self.subject { next = page; trouble = SignInTrouble(error, google: false) } }
    }
    private func keep(_ id: String, _ on: Bool) {
        func set(_ v: Bool) { if let i = rows.firstIndex(where: { $0.id == id }) { rows[i].isBookmarked = v } }
        set(on); Task { do { try await model.exams.ask { try await $0.bookmark(id, on, of: home, token: $1) } } catch { set(!on) } }
    }
}

private struct ChipFace: View {
    let text: Text
    var body: some View { HStack(spacing: Space.xs) { text.type(.headline); Image(systemName: "chevron.down").font(.caption.bold()).accessibilityHidden(true) }.foregroundStyle(Color.ink).padding(.horizontal, Space.l).frame(minHeight: Size.tap).background(Color.card, in: .capsule) }
}
