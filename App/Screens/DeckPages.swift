import SpectreloCore
import SwiftUI
import UniformTypeIdentifiers

/// Questions from a file of the student's own: chosen, looked at, then added. Nothing is added before it was shown.
struct DeckInSheet: View {
    @State var course: String?
    @State var topic: String?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var picks = false
    @State private var file: Deck.File?
    @State private var seen: Deck.Preview?
    @State private var columns = Deck.Columns()
    @State private var hasHeader = true
    /// One for each file and place: sent again after a lost answer, the questions are added once.
    @State private var key = UUID()
    @State private var added: Deck.Added?
    @State private var isBusy = false
    @State private var says: LocalizedStringResource?
    @State private var trouble: SignInTrouble?

    var body: some View {
        let practice = PracticeModel.shared
        NavigationStack {
            SmallPage(title: "Add from a file", line: Text("Anki, a table, or a file you saved from here")) {
                if let added { done(added) } else {
                    Button { says = nil; if model.isDemo { take(Self.madeUp()) } else { picks = true } } label: {
                        LinkRow(symbol: "doc.badge.plus", subject: .physics, title: file.map { TypeStyle.own($0.name) } ?? "Choose a file") { Text("Up to 5 MB, or 50 MB for an Anki package. Pictures and sounds stay out.") }
                    }
                    .buttonStyle(PressStyle()).accessibilityIdentifier("deck-choose")
                    place(practice)
                    if let seen {
                        if seen.format == .csv { table(seen) }
                        if !seen.asksColumns { found(seen) }
                    }
                    if let says { Text(says).type(.body).foregroundStyle(Color.wrong).accessibilityIdentifier("deck-says") }
                    if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                    Text("The file is read to show it, and again to add it. Spectrelo does not keep it.").type(.caption).foregroundStyle(Color.muted)
                }
            }
            .foot { foot }
            .disabled(isBusy)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand)
        .fileImporter(isPresented: $picks, allowedContentTypes: Self.types) { r in if case .success(let u) = r { take(u) } }
        .task { if course == nil, practice.inUse.count == 1 { course = practice.inUse[0].id } }
        .task(id: course) { await practice.loadTopics(of: course) }
        .onDisappear { drop() }
        .interactiveDismissDisabled(isBusy)
        .sensoryFeedback(.success, trigger: added?.count) { _, new in new != nil }
    }

    @ViewBuilder private var foot: some View {
        if added != nil { Button { dismiss() } label: { Text("Done") }.buttonStyle(MainButton()).accessibilityIdentifier("deck-done") }
        else if let seen, !seen.asksColumns, !isStale { Button { add() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Add \(seen.count) questions") } }.buttonStyle(MainButton()).disabled(seen.count == 0).accessibilityIdentifier("deck-add") }
        else { Button { look() } label: { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Show what is inside") } }.buttonStyle(MainButton()).disabled(file == nil || course == nil || seen != nil && (columns[.front] == nil || columns[.back] == nil)).accessibilityIdentifier("deck-look") }
    }
    /// The columns were changed since the file was shown.
    private var isStale: Bool { seen.map { $0.format == .csv && ($0.columns != columns || $0.hasHeader != hasHeader) } ?? false }

    private func place(_ practice: PracticeModel) -> some View {
        VStack(spacing: 0) {
            Picker(selection: Binding { course } set: { course = $0; topic = nil; seen = nil; key = UUID() }) {
                if course == nil { Text("Choose a subject").tag(String?.none) }
                ForEach(practice.inUse) { Text(verbatim: $0.name).tag(String?.some($0.id)) }
            } label: { Text("Subject").type(.body) }.frame(minHeight: Size.row).accessibilityIdentifier("deck-course")
            if let all = course.flatMap({ practice.topics[$0] }), !all.isEmpty {
                RowLine(inset: 0)
                Picker(selection: Binding { topic } set: { topic = $0; key = UUID() }) { Text("No chapter").tag(String?.none); ForEach(all, id: \.id) { Text(verbatim: $0.name).tag(String?.some($0.id)) } } label: { Text("Chapter").type(.body) }.frame(minHeight: Size.row)
            }
        }
        .pickerStyle(.navigationLink).padding(.horizontal, Space.l).rows()
    }
    private func table(_ p: Deck.Preview) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Which column is which?").type(.headline).foregroundStyle(Color.ink).padding(.vertical, Space.m).accessibilityAddTraits(.isHeader)
            ForEach(Deck.Columns.Side.allCases, id: \.self) { s in
                Picker(selection: $columns[s]) { Text("None").tag(Int?.none); ForEach(p.names.indices, id: \.self) { Text(verbatim: p.names[$0]).tag(Int?.some($0)) } } label: { Text(name(s)).type(.body) }
                    .pickerStyle(.menu).frame(minHeight: Size.row).accessibilityIdentifier("deck-\(s.rawValue)")
                RowLine(inset: 0)
            }
            Toggle(isOn: $hasHeader) { Text("The first row holds names").type(.body) }.frame(minHeight: Size.row)
        }
        .padding(.horizontal, Space.l).rows()
    }
    private func name(_ s: Deck.Columns.Side) -> LocalizedStringResource { switch s { case .front: "Question"; case .back: "Answer"; case .tags: "Tags"; case .topic: "Chapter" } }
    @ViewBuilder private func found(_ p: Deck.Preview) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(p.count > 0 ? "\(p.count) questions can be added" : "Nothing in this file can be added.").type(.heading, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("deck-count")
            ForEach(p.kinds, id: \.kind) { k in Text("\(Text(k.kind.name)): \(k.count)").type(.detail, digits: true).foregroundStyle(Color.muted) }
            Skipped(skipped: p.skipped)
            if p.mediaSkipped > 0 { Text("Pictures and sounds left out: \(p.mediaSkipped)").type(.detail).foregroundStyle(Color.muted) }
            ForEach(p.warnings, id: \.kind) { w in Text(words(w.kind, w.count)).type(.detail).foregroundStyle(Color.muted) }
            if p.hasBlanks { Text("Each note becomes one question, with all its blanks hidden together.").type(.detail).foregroundStyle(Color.muted) }
        }
        .card()
        if !p.sample.isEmpty {
            SectionTitle(title: "The first ones")
            VStack(spacing: 0) {
                ForEach(p.sample.indices, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: p.sample[i].stem).type(.headline).foregroundStyle(Color.ink).lineLimit(3)
                        if let a = p.sample[i].answer, !a.isEmpty { Text(verbatim: a).type(.detail).foregroundStyle(Color.muted).lineLimit(2) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, Space.l).padding(.vertical, Space.m)
                    if i < p.sample.count - 1 { RowLine(inset: Space.l) }
                }
            }
            .rows()
        }
    }
    private func words(_ w: Deck.Warning, _ n: Int) -> LocalizedStringResource {
        switch w {
        case .extra_fields: "Some notes had more than two fields. Only the first two are used."
        case .tags_trimmed: "Notes whose tags were shortened: \(n)"
        case .topic_unmatched: "Notes whose chapter this subject does not have: \(n)"
        }
    }
    private func done(_ a: Deck.Added) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Label { Text(a.wasDone ? "These \(a.count) questions were added already" : "\(a.count) questions added") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.right) }.type(.heading, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("deck-added")
            Skipped(skipped: a.skipped)
        }
        .card()
    }

    private func take(_ u: URL) {
        let has = u.startAccessingSecurityScopedResource(); defer { if has { u.stopAccessingSecurityScopedResource() } }
        guard Deck.endings.contains(u.pathExtension.lowercased()) else { says = "This kind of file cannot be read. Choose a text file, a CSV table, an Anki package or a file you saved from here."; return }
        guard ((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) <= Deck.most(u.pathExtension) else { says = "This file is too large."; return }
        let mine = URL.temporaryDirectory.appending(path: UUID().uuidString + "." + u.pathExtension)
        do { try FileManager.default.copyItem(at: u, to: mine) } catch { says = "This file cannot be read. Add it again, or another copy."; return }
        drop(); file = .init(url: mine, name: u.lastPathComponent); seen = nil; columns = .init(); hasHeader = true; key = UUID(); trouble = nil
    }
    private func drop() { if let file { try? FileManager.default.removeItem(at: file.url) } }
    private func look() {
        guard let file, let course else { return }
        let again = seen != nil
        work { let p = try await PracticeModel.shared.ask { [columns, hasHeader] in try await $0.deckPreview(file, course: course, columns: again ? columns : nil, header: again ? hasHeader : nil, token: $1) }; seen = p; columns = p.columns; hasHeader = p.hasHeader; if again { key = UUID() } }
    }
    private func add() {
        guard let file, let course, let seen else { return }
        let isTable = seen.format == .csv
        work { let a = try await PracticeModel.shared.ask { [columns, hasHeader, topic, key] in try await $0.addDeck(file, course: course, topic: topic, columns: isTable ? columns : nil, header: isTable ? hasHeader : nil, key: key, token: $1) }; withAnimation(Motion.settle) { added = a }; PracticeModel.shared.changed(); await PracticeModel.shared.loadCourses() }
    }
    private func work(_ w: @escaping () async throws -> Void) {
        isBusy = true; trouble = nil; says = nil
        Task { do { try await w() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    private static let types: [UTType] = [.plainText, .commaSeparatedText, .tabSeparatedText, .json] + [UTType(filenameExtension: "apkg")].compactMap { $0 }
    /// For the pictures and tests: a table with nothing real in it.
    private static func madeUp() -> URL { let u = URL.temporaryDirectory.appending(path: "cards.csv"); try? Data("Question,Answer\n".utf8).write(to: u); return u }
}

private struct Skipped: View {
    let skipped: [Deck.Skip: Int]
    var body: some View {
        ForEach(Deck.Skip.allCases.filter { skipped[$0] != nil }, id: \.self) { s in Text(words(s, skipped[s] ?? 0)).type(.detail, digits: true).foregroundStyle(Color.muted) }
    }
    private func words(_ s: Deck.Skip, _ n: Int) -> LocalizedStringResource {
        switch s {
        case .duplicate: "Already in this subject, or twice in the file: \(n)"
        case .empty: "Empty, or only a picture: \(n)"
        case .too_long: "Too long for a question: \(n)"
        case .invalid: "Do not fit the rules for questions: \(n)"
        case .invalid_cloze: "With broken blanks: \(n)"
        }
    }
}

/// The questions chosen in the bank, as a file to keep or to open elsewhere.
struct DeckOutSheet: View {
    let filter: OwnQuestionFilter
    @Environment(\.dismiss) private var dismiss
    @State private var busy: Deck.SaveAs?
    @State private var saved: Deck.Saved?
    @State private var file: URL?
    @State private var trouble: SignInTrouble?
    var body: some View {
        NavigationStack {
            SmallPage(title: "Save as a file", line: Text("The subject, chapter, kind, state and words chosen now")) {
                // The server knows no choice of flagged ones here.
                if filter.onlyFlagged { Text("The file also holds the questions you did not flag.").type(.body).foregroundStyle(Color.ink) }
                VStack(spacing: 0) {
                    ForEach(Deck.SaveAs.allCases, id: \.self) { f in
                        Button { save(f) } label: {
                            HStack { Text(name(f)).type(.headline).foregroundStyle(Color.ink); Spacer(); if busy == f { ProgressView() } else { Image(systemName: "arrow.down.circle").foregroundStyle(Color.brand).accessibilityHidden(true) } }
                                .padding(.horizontal, Space.l).frame(minHeight: Size.row).contentShape(.rect)
                        }
                        .buttonStyle(.plain).disabled(busy != nil).accessibilityIdentifier("save-\(f.rawValue)")
                        if f != Deck.SaveAs.allCases.last { RowLine(inset: Space.l) }
                    }
                }
                .rows()
                if let saved {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if saved.count == 0 { Text("None of these questions can go into this file.").type(.body).foregroundStyle(Color.ink) }
                        else if let file {
                            Text("\(saved.count) questions are in the file").type(.headline, digits: true).foregroundStyle(Color.ink)
                            ShareLink(item: file) { Label("Save or share the file", systemImage: "square.and.arrow.up").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("deck-share")
                        }
                        ForEach(Deck.Left.allCases.filter { saved.left[$0] != nil }, id: \.self) { l in Text(words(l, saved.left[l] ?? 0)).type(.detail, digits: true).foregroundStyle(Color.muted) }
                    }
                    .card()
                }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Text("Share only what you have the right to share.").type(.caption).foregroundStyle(Color.muted)
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand).presentationDetents([.medium, .large]).onDisappear { drop() }
    }
    private func name(_ f: Deck.SaveAs) -> LocalizedStringResource { switch f { case .csv: "Table (CSV)"; case .anki: "Text for Anki"; case .own: "Spectrelo file" } }
    private func words(_ l: Deck.Left, _ n: Int) -> LocalizedStringResource {
        switch l {
        case .images: "Left out, with pictures: \(n)"
        case .matching_sets: "Left out, matching sets: \(n)"
        case .calculations: "Left out, calculations: \(n)"
        case .cases: "Left out, part of a case: \(n)"
        case .statements: "Left out, true and false statements: \(n)"
        case .structured: "Left out, written in parts: \(n)"
        }
    }
    private func drop() { if let file { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }; file = nil }
    private func save(_ f: Deck.SaveAs) {
        busy = f; trouble = nil
        Task {
            do {
                let s = try await PracticeModel.shared.ask { [filter] in try await $0.saveDeck(filter, as: f, token: $1) }
                drop()
                if s.count > 0 {
                    // A folder of its own, so the file keeps its name.
                    let folder = URL.temporaryDirectory.appending(path: UUID().uuidString); try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                    let u = folder.appending(path: s.name); try Data(s.content.utf8).write(to: u, options: .completeFileProtection); file = u
                }
                withAnimation(Motion.settle) { saved = s }
            } catch { trouble = SignInTrouble(error, google: false) }
            busy = nil
        }
    }
}
