import SpectreloCore
import SwiftUI

/// Lines the student writes for themselves.
struct LinesPage: View {
    @AppStorage("show-pinned") private var shows = true
    @State private var trouble: SignInTrouble?
    @State private var writes: Writing?
    @State private var turn = 0
    @State private var gone: OwnLine?
    @Environment(AppModel.self) private var model
    private struct Writing: Identifiable { let id = UUID(); let line: OwnLine? }
    var body: some View {
        let l = LearningModel.shared, all = l.lines.value ?? [], pinned = all.filter(\.isPinned), rest = all.filter { !$0.isPinned }
        SmallPage(title: "Reflections", line: Text("Lines you write for yourself. Pin up to 3 and one shows on Today, a different one each day.")) {
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            if let t = l.lines.trouble { TroubleCard(trouble: t) { Task { await l.loadLines() } } }
            if l.lines.value == nil { if l.lines.trouble == nil { WaitingRows(hasPicture: false) } } else if all.isEmpty { EmptyCard(symbol: "quote.opening", words: "Write a line that reminds you why you study. Pin it and it shows on Today.") }
            if !pinned.isEmpty { SectionTitle(title: "Pinned", trailing: Text("\(pinned.count) of 3")); rows(pinned, mayPin: true) }
            if !rest.isEmpty { SectionTitle(title: "Your lines"); rows(rest, mayPin: pinned.count < OwnLine.most); if pinned.count >= OwnLine.most { Text("You can pin up to 3 lines. Unpin one first.").type(.detail).foregroundStyle(Color.muted) } }
            Button { writes = Writing(line: nil) } label: { Label("Write a line", systemImage: "plus") }.buttonStyle(MainButton()).accessibilityIdentifier("write-line")
            if !pinned.isEmpty { Toggle(isOn: $shows) { Text("Show my pinned lines on Today").type(.body).foregroundStyle(Color.ink) }.tint(Color.brand).padding(.horizontal, Space.l).frame(minHeight: Size.row).rows().accessibilityIdentifier("show-pinned") }
            AwayList(turn: "lines \(turn) \(LearningModel.key(model))", list: { try await l.ask { try await $0.awayLines(token: $1) } }, bring: { id in try await l.ask { try await $0.put(line: id, away: false, token: $1) } }) { await l.loadLines() }
        }
        .foot {
            if let gone {
                HStack(spacing: Space.m) {
                    Text("Deleted: \(Text(verbatim: gone.text))").type(.detail).foregroundStyle(Color.ink).lineLimit(1); Spacer(minLength: 0)
                    Button { act { try await $0.restore(line: gone.id, token: $1) }; self.gone = nil } label: { Text("Undo").type(.headline).foregroundStyle(Color.brand).frame(minWidth: Size.tap, minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("undo-line")
                }
                .padding(.leading, Space.l).padding(.trailing, Space.s).padding(.vertical, Space.xs).glassEffect(in: .rect(cornerRadius: Size.panel)).transition(.opacity)
                .task(id: gone.id) { try? await Task.sleep(for: .seconds(8)); if !Task.isCancelled { withAnimation(Motion.quick) { self.gone = nil } } }
            }
        }
        .refreshable { await l.loadLines(); turn += 1 }
        .task(id: LearningModel.key(model)) { l.follow(model); await l.loadLines() }
        .sheet(item: $writes) { LineSheet(line: $0.line, mayPin: pinned.count < OwnLine.most || $0.line?.isPinned == true) }
    }
    private func rows(_ all: [OwnLine], mayPin: Bool) -> some View {
        VStack(spacing: 0) {
            ForEach(all) { r in
                HStack(spacing: 0) {
                    Button { writes = Writing(line: r) } label: {
                        VStack(alignment: .leading, spacing: 0) { Text(verbatim: r.text).type(.body).foregroundStyle(Color.ink); Text(r.kind.words).type(.caption).foregroundStyle(Color.muted) }
                            .multilineTextAlignment(.leading).padding(.vertical, Space.m).frame(maxWidth: .infinity, minHeight: Size.row, alignment: .leading).contentShape(.rect)
                    }
                    .buttonStyle(.plain).accessibilityIdentifier("line-\(r.id)")
                    Button { act { try await $0.pin(line: r.id, !r.isPinned, token: $1) } } label: { Image(systemName: r.isPinned ? "pin.fill" : "pin").foregroundStyle(r.isPinned || mayPin ? Color.brand : .muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .buttonStyle(.plain).disabled(!r.isPinned && !mayPin).accessibilityLabel(r.isPinned ? Text("Unpin") : Text("Pin to Today")).accessibilityIdentifier("pin-\(r.id)")
                    Menu {
                        Button { writes = Writing(line: r) } label: { Label("Edit", systemImage: "pencil") }
                        Button { act { try await $0.put(line: r.id, away: true, token: $1) } } label: { Label("Put away in the archive", systemImage: "archivebox") }
                        Button(role: .destructive) { act { try await $0.delete(line: r.id, token: $1) } then: { withAnimation(Motion.quick) { gone = r } } } label: { Label("Delete", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .accessibilityLabel(Text("More for \(r.text)")).accessibilityIdentifier("more-\(r.id)")
                }
                .padding(.leading, Space.l).padding(.trailing, Space.xs)
                if r.id != all.last?.id { RowLine(inset: Space.l) }
            }
        }
        .rows()
    }
    private func act(_ work: @escaping (API, String) async throws -> Void, then: (() -> Void)? = nil) {
        trouble = nil
        Task { do { try await LearningModel.shared.ask(work); await LearningModel.shared.loadLines(); turn += 1; then?() } catch { trouble = SignInTrouble(error, google: false) } }
    }
}

private struct LineSheet: View {
    let line: OwnLine?, mayPin: Bool
    @State private var text = ""
    @State private var kind = OwnLine.Kind.reflection
    @State private var isPinned = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    @FocusState private var types: Bool
    @Environment(\.dismiss) private var dismiss
    private var words: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                HStack { Text(line == nil ? "New line" : "Edit line").type(.title).foregroundStyle(Color.ink); Spacer(); Button { dismiss() } label: { Text("Cancel").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain) }
                TextField(text: $text, axis: .vertical) { Text("Why I'm studying this…") }.type(.body).lineLimit(3...10).focused($types).padding(Space.l).background(Color.card, in: .rect(cornerRadius: Size.inner)).accessibilityIdentifier("line-text")
                if words.count > OwnLine.longest - 60 { Text("\(words.count) of \(OwnLine.longest) characters").type(.caption, digits: true).foregroundStyle(words.count > OwnLine.longest ? Color.wrong : .muted) }
                Picker(selection: $kind) { ForEach(OwnLine.Kind.allCases, id: \.self) { Text($0.words).tag($0) } } label: { Text("Kind") }.pickerStyle(.segmented)
                Toggle(isOn: $isPinned) { Text("Pin to Today").type(.body).foregroundStyle(Color.ink) }.tint(Color.brand).disabled(!mayPin).frame(minHeight: Size.tap).accessibilityIdentifier("line-pin")
                if !mayPin { Text("You can pin up to 3 lines. Unpin one first.").type(.detail).foregroundStyle(Color.muted) }
                if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
                Button(action: send) { if isBusy { ProgressView().tint(Color.onBrand) } else { Text("Save") } }.buttonStyle(MainButton()).disabled(isBusy || words.isEmpty || words.count > OwnLine.longest).accessibilityIdentifier("line-save")
            }
            .padding(Space.xl)
        }
        .background(Color.paper).presentationDetents([.medium, .large]).presentationDragIndicator(.visible).interactiveDismissDisabled(isBusy || words != (line?.text ?? ""))
        .onAppear { if let line { text = line.text; kind = line.kind; isPinned = line.isPinned } else { types = true } }
    }
    private func send() {
        isBusy = true; trouble = nil; let w = words, k = kind, p = isPinned, id = line?.id
        Task { do { try await LearningModel.shared.ask { try await $0.save(line: id, text: w, kind: k, isPinned: p, token: $1) }; await LearningModel.shared.loadLines(); dismiss() } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}

/// On Today: the pinned line of the day.
struct PinnedLine: View {
    let now: Date
    @AppStorage("show-pinned") private var shows = true
    @Environment(AppModel.self) private var model
    var body: some View {
        if shows, let r = OwnLine.today(of: LearningModel.shared.lines.value ?? [], day: DayClock(model.zone).date(now)) {
            NavigationLink { LinesPage() } label: {
                HStack(spacing: Space.m) {
                    Text(verbatim: r.text).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "pin.fill").font(.footnote).foregroundStyle(Color.brand).accessibilityHidden(true)
                }
                .card().contentShape(.rect)
            }
            .buttonStyle(PressStyle()).accessibilityHint(Text("Your pinned line")).accessibilityIdentifier("pinned-line")
        }
    }
}

extension OwnLine.Kind { var words: LocalizedStringResource { switch self { case .reflection: "Reflection"; case .motivation: "Motivational line" } } }
