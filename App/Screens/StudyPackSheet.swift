import SpectreloCore
import SwiftUI

struct PackFrom: Identifiable, Equatable { let wish: PackWish, title: String; var id: String { title } }

/// An outline, key words and draft cards from a few pages or from a recording.
struct StudyPackSheet: View {
    let title: String
    /// Opens a page of the file, or a moment of the recording.
    let open: (StudyPack.Place) -> Void
    @State private var wish: PackWish
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    init(from: PackFrom, open: @escaping (StudyPack.Place) -> Void) { title = from.title; self.open = open; _wish = State(initialValue: from.wish) }
    var body: some View {
        NavigationStack {
            SmallPage(title: "Study pack", line: Text(verbatim: title)) {
                if case .file(_, let n) = wish.from { pages(of: n) }
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("How many draft cards?").type(.headline).foregroundStyle(Color.ink)
                    Picker(selection: $wish.cards) { ForEach(PackWish.counts, id: \.self) { n in if n == 0 { Text("None").tag(n) } else { Text(n, format: .number).tag(n) } } } label: { Text("How many draft cards?") }.pickerStyle(.segmented)
                }
                PracticeCoursePick(course: $wish.course, none: "No subject")
                if !wish.isReady, wish.hasGoodPages { Text("Choose the subject the cards belong to.").type(.detail).foregroundStyle(Color.muted) }
                AIAsk(title: "Make the study pack", id: "make-pack", line: Text("You get an outline, key words and cards. Every line names the place it comes from.")) { [wish] api, key, _ in try await api.studyPack(wish, token: key) } shown: { pack, again in
                    PackPart(pack: pack) { p in dismiss(); open(p) }
                    again
                }
                .disabled(!wish.isReady).opacity(wish.isReady ? 1 : 0.5)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityLabel(Text("Close")).accessibilityIdentifier("pack-close") } }
        }
        .task { let p = PracticeModel.shared; p.follow(model); await p.loadCourses(); if wish.course == nil, p.inUse.count == 1 { wish.course = p.inUse[0].id } }
    }
    private func pages(of n: Int?) -> some View {
        VStack(alignment: .leading, spacing: Space.s) {
            Stepper(value: $wish.first, in: 1...(n ?? 5000)) { Text("From page \(wish.first)").type(.body, digits: true) }.accessibilityIdentifier("pack-first")
            Stepper(value: $wish.last, in: 1...(n ?? 5000)) { Text("To page \(wish.last)").type(.body, digits: true) }.accessibilityIdentifier("pack-last")
            Text("At most 10 pages at a time.").type(.detail).foregroundStyle(wish.hasGoodPages ? Color.muted : .wrong)
        }
        .foregroundStyle(Color.ink).card()
        .onChange(of: wish.first) { _, f in if wish.last < f { wish.last = f } else if wish.last - f >= PackWish.mostPages { wish.last = f + PackWish.mostPages - 1 } }
        .onChange(of: wish.last) { _, l in if l < wish.first { wish.first = l } else if l - wish.first >= PackWish.mostPages { wish.first = l - PackWish.mostPages + 1 } }
    }
}

private struct PackPart: View {
    let pack: StudyPack, open: (StudyPack.Place) -> Void
    @Environment(AppModel.self) private var model
    @State private var chosen: Set<Int>
    @State private var hasTerms = false
    @State private var hasNote = false
    @State private var isBusy = false
    @State private var trouble: SignInTrouble?
    init(pack: StudyPack, open: @escaping (StudyPack.Place) -> Void) { self.pack = pack; self.open = open; _chosen = State(initialValue: Set(pack.terms.indices)) }
    var body: some View {
        VStack(alignment: .leading, spacing: Space.l) {
            SectionTitle(title: "Outline")
            if pack.outline.isEmpty { Text("No line could be checked against your pages.").type(.body).foregroundStyle(Color.muted) } else {
                VStack(alignment: .leading, spacing: Space.xs) {
                    ForEach(Array(pack.outline.enumerated()), id: \.offset) { _, l in
                        VStack(alignment: .leading, spacing: 0) {
                            Text(verbatim: l.text).type(l.isUnder ? .body : .headline).foregroundStyle(Color.ink).textSelection(.enabled)
                            place(l.place)
                        }
                        .padding(.leading, l.isUnder ? Space.l : 0)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading).card()
                Button { saveNote() } label: { if hasNote { Label("Saved as a note", systemImage: "checkmark") } else { Text("Save as a note") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(hasNote || isBusy).accessibilityIdentifier("pack-note")
            }
            SectionTitle(title: "Key words")
            if pack.terms.isEmpty { Text("No key word could be checked against your pages.").type(.body).foregroundStyle(Color.muted) } else {
                VStack(spacing: 0) {
                    ForEach(Array(pack.terms.enumerated()), id: \.offset) { i, t in
                        Button { if !chosen.insert(i).inserted { chosen.remove(i) } } label: {
                            HStack(alignment: .firstTextBaseline, spacing: Space.m) {
                                Image(systemName: chosen.contains(i) ? "checkmark.circle.fill" : "circle").foregroundStyle(chosen.contains(i) ? Color.brand : .muted)
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(verbatim: t.term).type(.headline).foregroundStyle(Color.ink)
                                    Text(verbatim: t.meaning).type(.body).foregroundStyle(Color.muted)
                                    Text(verbatim: cite(t.place)).type(.caption, digits: true).foregroundStyle(Color.muted)
                                }
                                .multilineTextAlignment(.leading)
                                Spacer(minLength: 0)
                            }
                            .padding(Space.m).contentShape(.rect)
                        }
                        .buttonStyle(PressStyle()).disabled(hasTerms).accessibilityAddTraits(chosen.contains(i) ? .isSelected : [])
                        if i < pack.terms.count - 1 { RowLine(inset: Space.l) }
                    }
                }
                .rows()
                Button { saveTerms() } label: { if hasTerms { Label("Added to your glossary", systemImage: "checkmark") } else { Text("Add to my glossary: \(chosen.count)") } }.buttonStyle(MainButton(fill: .card, text: .ink)).disabled(hasTerms || chosen.isEmpty || isBusy).accessibilityIdentifier("pack-terms")
            }
            if let trouble { TroubleText(trouble: trouble).foregroundStyle(Color.wrong) }
            SectionTitle(title: "Draft cards")
            if pack.cards == 0 { Text("No cards were made.").type(.body).foregroundStyle(Color.muted) } else {
                VStack(alignment: .leading, spacing: Space.m) {
                    Text("Cards that wait for you: \(pack.cards)").type(.headline, digits: true).foregroundStyle(Color.ink).accessibilityIdentifier("pack-cards")
                    Text("They are not asked anywhere until you accept them.").type(.detail).foregroundStyle(Color.muted)
                    NavigationLink { DraftsPage() } label: { Text("Check the drafts") }.buttonStyle(MainButton())
                }
                .card()
            }
            AIFoot(feature: .other, id: "pack:\(pack.from)", answer: pack.words)
        }
    }
    private func cite(_ p: StudyPack.Place) -> String {
        switch p {
        case .second(let s): return Duration.seconds(s).formatted(.time(pattern: s >= 3600 ? .hourMinuteSecond : .minuteSecond).locale(model.language.locale))
        case .page(let n): var r: LocalizedStringResource = "Page \(n)"; r.locale = model.language.locale; return String(localized: r)
        }
    }
    private func place(_ p: StudyPack.Place) -> some View { Button { open(p) } label: { Text(verbatim: cite(p)).type(.caption, digits: true).foregroundStyle(Color.brand).frame(minHeight: 32).contentShape(.rect) }.buttonStyle(PressStyle()) }
    private func saveNote() {
        var r: LocalizedStringResource = "Outline: \(pack.title)"; r.locale = model.language.locale
        let title = String(String(localized: r).prefix(160)), body = pack.note(cite), course = pack.course; isBusy = true; trouble = nil
        Task { do { try await PracticeModel.shared.ask { try await $0.note(title, body: body, course: course, token: $1) }; hasNote = true } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
    private func saveTerms() {
        let t = pack.terms.indices.filter(chosen.contains).map { pack.terms[$0] }, course = pack.course; isBusy = true; trouble = nil
        Task { do { try await model.ai { try await $0.keep(terms: t, course: course, token: $1) }; hasTerms = true } catch { trouble = SignInTrouble(error, google: false) }; isBusy = false }
    }
}
