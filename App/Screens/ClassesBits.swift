import SpectreloCore
import SwiftUI

/// Opens the classes of whoever uses the app now, before anything of them is drawn.
struct ClassesDoor<Content: View>: View {
    @Environment(AppModel.self) private var model
    @ViewBuilder let content: Content
    var body: some View {
        if model.classes.owner == ClassesModel.owner(in: model) { content } else { Color.clear.frame(height: 1).onAppear { model.classes.ready(for: model) } }
    }
}

/// What the server gave, what it said instead, or the wait for it.
struct FetchedPart<T, Content: View>: View {
    let part: Fetched<T>, again: () async -> Void
    @ViewBuilder let content: (T) -> Content
    var body: some View {
        if let v = part.value {
            if let t = part.trouble { TroubleText(trouble: t).foregroundStyle(Color.wrong) }
            content(v)
        } else if let t = part.trouble { TroubleCard(trouble: t) { Task { await again() } } } else { WaitingRows() }
    }
}

struct EmptyCard: View {
    let symbol: String, words: LocalizedStringResource
    var body: some View {
        HStack(spacing: Space.m) { Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).accessibilityHidden(true); Text(words).type(.body).foregroundStyle(Color.muted) }.card()
    }
}

/// A short answer at the foot of a page for four seconds, also spoken.
struct Say: Equatable {
    private(set) var words: LocalizedStringResource?, count = 0
    mutating func callAsFunction(_ w: LocalizedStringResource) { words = w; count += 1 }
    mutating func callAsFunction(_ e: any Error) { if let t = SignInTrouble(e, google: false), let w = t.fromServer.map(TypeStyle.own) ?? t.words { self(w) } }
    static func == (a: Say, b: Say) -> Bool { a.count == b.count }
}
private struct SaidAtFoot: ViewModifier {
    let say: Say
    @State private var shows = false
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) { if shows, let w = say.words { Text(w).type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.center).padding(.horizontal, Space.l).padding(.vertical, Space.m).glassEffect(in: .rect(cornerRadius: Size.inner)).padding(Space.l).transition(.move(edge: .bottom).combined(with: .opacity)) } }
            .task(id: say.count) {
                guard say.count > 0, let w = say.words else { return }
                withAnimation(Motion.settle) { shows = true }; AccessibilityNotification.Announcement(String(localized: w)).post()
                try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { withAnimation(Motion.settle) { shows = false } }
            }
    }
}
extension View { func says(_ s: Say) -> some View { modifier(SaidAtFoot(say: s)) } }

/// The work, when it is allowed. (`may ? { … } : nil` stops the compiler.)
func only(_ may: Bool, _ work: @escaping () async throws -> Void) -> (() async throws -> Void)? { may ? work : nil }

/// The three dots beside what somebody wrote: report it, hide its writer, or take back what is one's own.
struct ThingMenu: View {
    let thing: ClassThing, name: String?, isMine: Bool, desk: ClassDesk
    @Binding var say: Say
    var removal: LocalizedStringResource?
    var remove: (() async throws -> Void)?
    @State private var reports = false
    @State private var hides = false
    @State private var removes = false
    private var mayHide: Bool { !isMine && thing.canHide && name != nil }
    var body: some View {
        if remove != nil || !isMine {
            Menu {
                if remove != nil { Button("Remove", systemImage: "trash", role: .destructive) { removes = true } }
                if !isMine { Button("Report", systemImage: "exclamationmark.bubble") { reports = true } }
                if mayHide { Button("Hide this person", systemImage: "eye.slash") { hides = true } }
            } label: { Image(systemName: "ellipsis").foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                .accessibilityLabel(name.map { Text("More: \(Text(verbatim: $0.alone))") } ?? Text("More")).accessibilityIdentifier("more")
                .confirmationDialog(Text("What is wrong with it?"), isPresented: $reports, titleVisibility: .visible) {
                    ForEach(ReportReason.allCases, id: \.self) { r in Button { act("Thank you. We look at it.") { try await desk.report(thing, r) } } label: { Text(r.words) } }
                }
                .confirmationDialog(Text("Hide \(Text(verbatim: (name ?? "").alone))?"), isPresented: $hides, titleVisibility: .visible) {
                    Button { act("Hidden. They are not told.") { try await desk.hide(thing) } } label: { Text("Hide") }
                } message: { Text("You do not see what they write in study groups, questions, answers and polls. They are not told.") }
                .confirmationDialog(removal.map { Text($0) } ?? Text("Remove"), isPresented: $removes, titleVisibility: .visible) {
                    Button("Remove", role: .destructive) { act(nil) { try await remove?() } }
                } message: { Text("It goes for everyone, and you cannot bring it back.") }
        }
    }
    private func act(_ done: LocalizedStringResource?, _ work: @escaping () async throws -> Void) { Task { do { try await work(); if let done { say(done) } } catch { say(error) } } }
}

/// In place of what a hidden person wrote.
struct HiddenLine: View {
    let id: String, name: String?, desk: ClassDesk
    @Binding var say: Say
    @State private var isBusy = false
    var body: some View {
        HStack(spacing: Space.s) {
            Label { Text("You hid \(Text(verbatim: (name ?? "—").alone)).").type(.detail) } icon: { Image(systemName: "eye.slash") }.foregroundStyle(Color.muted)
            Spacer(minLength: 0)
            Button { isBusy = true; Task { do { try await desk.classes.unhide(id); say("You see what they write again.") } catch { say(error) }; isBusy = false } } label: { if isBusy { ProgressView() } else { Text("Stop hiding").type(.headline).foregroundStyle(Color.brand) } }
                .frame(minHeight: Size.tap).disabled(isBusy).accessibilityIdentifier("unhide")
        }
    }
}

/// The first letter of a name on its own colour.
struct NameMark: View {
    let name: String
    var body: some View { Text(verbatim: String(name.prefix(1))).type(.headline).foregroundStyle(Color.night).frame(width: Size.tap, height: Size.tap).background(Subject(written: name).light, in: .circle).dynamicTypeSize(...DynamicTypeSize.xxLarge).accessibilityHidden(true) }
}

/// Under a link that opens another app: where it goes.
struct LeavesFor: View {
    private let place: String
    init(_ host: String?) { place = (host ?? "").alone }
    var body: some View { Text("Leaves the app: \(Text(verbatim: place))") }
}
