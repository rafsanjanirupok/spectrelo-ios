import SpectreloCore
import SwiftUI

/// Books kept on this phone for reading without internet: what is here, what is on its way, and what went wrong.
@Observable
final class KeptModel {
    private(set) var books: [String: KeptFiles.Entry] = [:]
    /// How much of a book has come, from 0 to 1.
    private(set) var coming: [String: Double] = [:]
    private(set) var trouble: [String: LocalizedStringResource] = [:]
    /// How much is here of a book that came only in part.
    private(set) var halves: [String: Double] = [:]
    /// Why a book could not be saved, as far as a whole folder cares.
    enum Wrong { case offline, noRoom, other }
    private(set) var wrong: [String: Wrong] = [:]
    /// A whole folder on its way, one book after another: what is left of it, and how many there were.
    private(set) var many: (left: [String], of: Int)?
    @ObservationIgnored private var row: Task<Void, Never>?
    @ObservationIgnored private var files: KeptFiles?
    @ObservationIgnored private var owner = ""
    @ObservationIgnored private var going: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var paused: Set<String> = []
    @ObservationIgnored private var holds: [String: UIBackgroundTaskIdentifier] = [:]

    var size: Int { books.values.map(\.bytes).reduce(0, +) }

    func enter(_ files: KeptFiles?, owner: String) {
        row?.cancel(); row = nil; many = nil; wrong = [:]; going.values.forEach { $0.cancel() }; going = [:]; coming = [:]; trouble = [:]
        self.files = files; self.owner = owner
        show(files?.open(for: owner) ?? []); look(); lookAtHalves()
    }
    private func lookAtHalves() { let new = (files?.halves() ?? [:]).filter { going[$0.key] == nil }; if new != halves { withAnimation(Motion.quick) { halves = new } } }
    private func show(_ all: [KeptFiles.Entry]) { let new = Dictionary(uniqueKeysWithValues: all.map { ($0.id, $0) }); if new != books { withAnimation(Motion.settle) { books = new } } }

    /// Whether it opens without internet now. One whose time is over is deleted by this.
    @discardableResult func state(_ id: String) -> KeptBook.State? {
        guard books[id] != nil else { return nil }
        let s = files?.state(id, at: .now); if s == .ended || s == nil { books[id] = nil }
        return s
    }
    func look() { for id in books.keys { state(id) } }
    /// The last day it opens without going online.
    func lastDay(_ id: String) -> Date? { books[id].map { b in let far = b.book.checked.addingTimeInterval(Double(KeptBook.days) * 86_400); return min(far, b.book.until ?? far) } }

    /// The server's newest list of this student's books: what is no longer theirs is deleted.
    func settle(_ shelf: Shelf) { guard let files, !books.isEmpty || !files.halves().isEmpty else { return }; show(files.settle(shelf, for: owner, at: ServerClock.shared.latest ?? .now)); lookAtHalves() }
    func settle(own all: [OwnFile]) { guard let files, hasOwn else { return }; show(files.settle(own: all, for: owner, at: ServerClock.shared.latest ?? .now)); lookAtHalves() }
    var hasOwn: Bool { books.values.contains(where: \.isOwn) || halves.keys.contains { $0.hasPrefix("own-") } }
    /// The server's newest answer for one book.
    func renew(_ o: OpenEbook, _ answer: Data) {
        guard let b = books[o.ebook.id] else { return }
        if !o.ebook.mayKeep || o.ebook.version != b.book.version { remove(b.id) } else { files?.renew(b.id, answer) }
    }
    func mark(_ id: String, _ marks: [Int]) { if books[id] != nil { files?.mark(id, marks) } }
    func read(_ id: String) -> (OpenEbook, Pieces)? { state(id) == .opens ? try? files?.read(id) : nil }
    func file(_ id: String) -> Pieces? { state(id) == .opens ? try? files?.file(id) : nil }
    func remove(_ id: String) { files?.remove(id); withAnimation(Motion.settle) { books[id] = nil } }

    /// The student does not want it: also what came so far goes.
    func stop(_ id: String) { going[id]?.cancel(); going[id] = nil; files?.remove(id); lookAtHalves(); withAnimation(Motion.quick) { coming[id] = nil } }
    /// The system gives an app that is not on the screen about half a minute. What came stays, and the rest comes when the app is open again.
    private func pause(_ id: String) { paused.insert(id); going[id]?.cancel(); going[id] = nil; coming[id] = nil; lookAtHalves(); release(id) }
    private func release(_ id: String) { if let h = holds.removeValue(forKey: id) { UIApplication.shared.endBackgroundTask(h) } }
    /// `ask`: what the server says about the book now, and its file.
    func keep(_ id: String, _ ask: @escaping () async throws -> (Data, Pieces)) {
        bring(id) { files, owner, tell in let (answer, pieces) = try await ask(); return try await files.keep(pieces, answer: answer, for: owner, at: ServerClock.shared.latest ?? .now, room: Self.room(), progress: tell) }
    }
    func keep(own f: OwnFile, _ ask: @escaping () async throws -> Pieces) {
        bring(KeptBook.id(of: f)) { files, owner, tell in let pieces = try await ask(); return try await files.keep(pieces, own: f, for: owner, at: ServerClock.shared.latest ?? .now, room: Self.room(), progress: tell) }
    }
    private func bring(_ id: String, _ work: @escaping (KeptFiles, String, @escaping @Sendable (Double) -> Void) async throws -> KeptFiles.Entry) {
        guard let files, going[id] == nil, books[id] == nil else { return }
        let owner = owner; trouble[id] = nil; wrong[id] = nil; withAnimation(Motion.quick) { coming[id] = halves[id] ?? 0; halves[id] = nil }
        paused.remove(id); release(id); holds[id] = UIApplication.shared.beginBackgroundTask { [weak self] in self?.pause(id) }
        going[id] = Task {
            do {
                let e = try await work(files, owner) { part in Task { @MainActor in if self.coming[id] != nil { self.coming[id] = max(part, self.coming[id] ?? 0) } } }
                guard !Task.isCancelled else { if paused.remove(id) != nil { books[id] = e } else { files.remove(id) }; return } // stopped at the very end
                withAnimation(Motion.settle) { books[id] = e; coming[id] = nil }
            } catch {
                guard !Task.isCancelled else { return }
                if case Pieces.Trouble.refused = error { files.remove(id) }
                withAnimation(Motion.quick) { coming[id] = nil; trouble[id] = Self.words(error); wrong[id] = Self.kind(error) }
            }
            going[id] = nil; lookAtHalves(); release(id)
        }
    }
    /// One after another. A book that cannot be saved is passed over; no room or no internet ends it, and what is here stays.
    /// `begin`: what one book needs to start.
    func keepAll(_ ids: [String], _ begin: @escaping (String) -> Void) {
        guard many == nil, !ids.isEmpty else { return }
        many = (ids, ids.count)
        row = Task {
            while let id = many?.left.first {
                begin(id); await ends(id)
                guard !Task.isCancelled else { return } // stopped
                if paused.contains(id) || wrong[id] == .offline || wrong[id] == .noRoom { break }
                many?.left.removeFirst()
            }
            withAnimation(Motion.quick) { many = nil }
        }
    }
    /// Waits until this book is here, or is not coming.
    func ends(_ id: String) async { await going[id]?.value }
    func stopAll() { let id = many?.left.first; row?.cancel(); row = nil; withAnimation(Motion.quick) { many = nil }; if let id { stop(id) } }
    private static func kind(_ error: any Error) -> Wrong {
        switch error { case KeptFiles.Trouble.noRoom: .noRoom; case Pieces.Trouble.offline, APIError.offline: .offline; default: .other }
    }
    private static func room() -> Int? { (try? URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage.map(Int.init) }
    private static func words(_ error: any Error) -> LocalizedStringResource {
        switch error {
        case KeptFiles.Trouble.noRoom: "There is not enough free space on this phone."
        case KeptFiles.Trouble.notAllowed: "This book cannot be saved now."
        case Pieces.Trouble.offline: "The internet went away. What came so far is kept, and the rest comes when you are online."
        case Pieces.Trouble.refused: "This book is not open to you now."
        default: ReaderModel.words(error)
        }
    }
}

/// A kept book that does not open just now, and why.
enum KeptTrouble: Error { case asksForInternet, ended }

/// On a book's page: save it, how far it is, and that it is here.
struct KeepRow: View {
    let ebook: Ebook
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    @State private var asks = false
    var body: some View {
        let kept = model.kept, id = ebook.id
        VStack(alignment: .leading, spacing: Space.s) {
            if let b = kept.books[id] {
                HStack(spacing: Space.m) {
                    Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(Color.right).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Also opens without internet").type(.headline).foregroundStyle(Color.ink)
                        KeptUntil(id: id, bytes: b.bytes)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).accessibilityIdentifier("kept")
                    Button { asks = true } label: { Image(systemName: "trash").font(.body).foregroundStyle(Color.muted).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                        .accessibilityLabel(Text("Remove from this phone")).accessibilityIdentifier("unkeep")
                        .confirmationDialog(Text("Remove from this phone? The book stays yours and opens with internet."), isPresented: $asks, titleVisibility: .visible) { Button("Remove from this phone", role: .destructive) { kept.remove(id) } }
                }
            } else if let part = kept.coming[id] {
                HStack(spacing: Space.m) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        Text("Saving, \(Text(part, format: .percent.precision(.fractionLength(0))))").type(.headline, digits: true).foregroundStyle(Color.ink)
                        ProgressLine(part: part)
                    }
                    .accessibilityElement(children: .combine)
                    Button { kept.stop(id) } label: { Text("Stop").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("stop-keeping")
                }
            } else {
                Button { model.keep(ebook) } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: "arrow.down.circle").font(.title3).foregroundStyle(Color.brand)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(kept.halves[id] == nil ? "Save for reading without internet" : "Save the rest").type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            if let h = kept.halves[id] { Text("\(Text(h, format: .percent.precision(.fractionLength(0)))) is here").type(.detail, digits: true).foregroundStyle(Color.muted) }
                            else if ebook.bytes > 0 { Text(Int64(ebook.bytes), format: .byteCount(style: .file)).type(.detail, digits: true).foregroundStyle(Color.muted) }
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).accessibilityIdentifier("keep")
            }
            if let t = kept.trouble[id] { Text(t).type(.detail).foregroundStyle(Color.wrong).accessibilityIdentifier("keep-trouble") }
        }
        .card(Space.m).padding(.top, Space.m)
        .sensoryFeedback(.success, trigger: kept.books[id] != nil) { _, new in new }
        .onAppear { kept.state(id) }
    }
}

/// In a folder: all that may be saved in it and in the folders inside it, with one tap.
struct KeepFolder: View {
    let books: [Ebook]
    @Environment(AppModel.self) private var model
    var body: some View {
        let kept = model.kept, may = books.filter { $0.mayKeep && $0.access == .full && !$0.isAnimated }, left = may.filter { kept.books[$0.id] == nil }
        if let m = kept.many, books.contains(where: { $0.id == m.left.first }) {
            HStack(spacing: Space.m) {
                VStack(alignment: .leading, spacing: Space.xs) {
                    Text("Saving \(m.of - m.left.count + 1) of \(m.of)").type(.headline, digits: true).foregroundStyle(Color.ink)
                    ProgressLine(part: (Double(m.of - m.left.count) + (m.left.first.flatMap { kept.coming[$0] } ?? 0)) / Double(m.of))
                }
                .accessibilityElement(children: .combine).accessibilityIdentifier("folder-saving")
                Button { kept.stopAll() } label: { Text("Stop").type(.headline).foregroundStyle(Color.brand).frame(minHeight: Size.tap).contentShape(.rect) }.buttonStyle(.plain).accessibilityIdentifier("stop-folder")
            }
            .card(Space.m)
        } else if !may.isEmpty, left.isEmpty {
            Label { may.count < books.count ? Text("\(may.count) of these \(books.count) books can be saved, and they also open without internet") : Text("This whole folder also opens without internet") } icon: { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.right).accessibilityHidden(true) }
                .type(.detail, digits: true).foregroundStyle(Color.ink).frame(maxWidth: .infinity, minHeight: Size.tap, alignment: .leading).accessibilityIdentifier("folder-saved")
        } else if !left.isEmpty {
            let wrong = left.compactMap { kept.wrong[$0.id] }
            VStack(alignment: .leading, spacing: Space.xs) {
                if let w = wrong.first(where: { $0 != .other }) ?? wrong.first {
                    Text(w == .noRoom ? "There is not enough free space on this phone." : w == .offline ? "The internet went away. What was saved before that is on this phone." : "Some of the books could not be saved.").type(.detail).foregroundStyle(Color.wrong)
                }
                Button { start(left) } label: {
                    HStack(spacing: Space.m) {
                        Image(systemName: "arrow.down.circle").font(.title3).foregroundStyle(Color.brand).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("Save this folder for reading without internet").type(.headline).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            BooksAndSize(count: left.count, bytes: left.map(\.bytes).reduce(0, +))
                        }
                        Spacer(minLength: 0)
                    }
                    .frame(minHeight: Size.tap).contentShape(.rect)
                }
                .buttonStyle(PressStyle()).disabled(kept.many != nil).accessibilityIdentifier("save-folder")
            }
            .card(Space.m)
        }
    }
    private func start(_ left: [Ebook]) {
        let all = left.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }, by = Dictionary(all.map { ($0.id, $0) }) { a, _ in a }
        model.kept.keepAll(all.map(\.id)) { if let e = by[$0] { model.keep(e) } }
    }
}
/// "3 books · 4.2 MB"
struct BooksAndSize: View {
    let count: Int, bytes: Int
    var body: some View { Text("\(Text("\(count) books")) · \(Text(Int64(bytes), format: .byteCount(style: .file)))").type(.detail, digits: true).foregroundStyle(Color.muted) }
}
/// Takes saved books off this phone, after asking.
struct RemoveKept: View {
    let ids: [String], isFolder: Bool
    var then: () -> Void = {}
    @Environment(AppModel.self) private var model
    @State private var asks = false
    var body: some View {
        Button(role: .destructive) { asks = true } label: { Text(isFolder ? "Remove this folder" : "Remove all").type(.headline).foregroundStyle(Color.wrong).frame(maxWidth: .infinity, minHeight: Size.tap).contentShape(.rect) }.accessibilityIdentifier("remove-kept")
            .confirmationDialog(Text("Remove from this phone? The books stay yours and open with internet."), isPresented: $asks, titleVisibility: .visible) { Button(isFolder ? "Remove this folder" : "Remove all", role: .destructive) { ids.forEach { model.kept.remove($0) }; then() } }
    }
}

struct KeptUntil: View {
    let id: String, bytes: Int
    @Environment(AppModel.self) private var model
    @Environment(\.locale) private var locale
    var body: some View {
        let size = Text(Int64(bytes), format: .byteCount(style: .file))
        Group { if let d = model.kept.lastDay(id) { d > .now ? Text("\(size), until \(d.formatted(.dateTime.day().month(.wide).locale(locale)))") : Text("Go online once to read on") } }
            .type(.detail, digits: true).foregroundStyle(Color.muted)
    }
}

/// In the reader, when its button was pressed: how far the saving is, that it is here, or what went wrong.
struct KeepWord: View {
    let ebook: Ebook
    @Environment(AppModel.self) private var model
    var body: some View {
        let kept = model.kept, id = ebook.id
        Group {
            if kept.books[id] != nil { Label("Also opens without internet", systemImage: "checkmark.circle.fill").accessibilityIdentifier("kept") }
            else if let part = kept.coming[id] { Text("Saving, \(Text(part, format: .percent.precision(.fractionLength(0))))").type(.headline, digits: true) }
            else if let t = kept.trouble[id] { Text(t).accessibilityIdentifier("keep-trouble") }
        }
        .type(.headline).multilineTextAlignment(.center).padding(.horizontal, Space.l).padding(.vertical, Space.s).frame(minHeight: Size.tap).glassEffect(.regular, in: .rect(cornerRadius: 22))
    }
}

/// Under an own file: on its way to this phone, here, or what went wrong.
struct KeptLine: View {
    let id: String
    @Environment(AppModel.self) private var model
    var body: some View {
        if let b = model.kept.books[id] {
            HStack(spacing: Space.xs) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.right).accessibilityLabel(Text("Also opens without internet")); KeptUntil(id: id, bytes: b.bytes) }.type(.detail).accessibilityElement(children: .combine).accessibilityIdentifier("kept-\(id)")
        } else if let part = model.kept.coming[id] {
            VStack(alignment: .leading, spacing: Space.xs) { Text("Saving, \(Text(part, format: .percent.precision(.fractionLength(0))))").type(.detail, digits: true).foregroundStyle(Color.muted); ProgressLine(part: part) }.accessibilityElement(children: .combine)
        } else if let t = model.kept.trouble[id] { Text(t).type(.detail).foregroundStyle(Color.wrong) }
    }
}

/// Settings: everything that is saved here, with its size, in the folders the books have on the shelf. The student's own files stand on their own.
struct KeptPage: View {
    var folder: Shelf.Folder?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        let shelf = model.shelf.part(.kept, kept: model.kept) ?? Shelf(), counts = shelf.counts, sizes = shelf.sums { model.kept.books[$0.id]?.bytes ?? 0 }
        let folders = shelf.folders(in: folder?.id).filter { counts[$0.id] != nil }
        let known = Set(shelf.ebooks.filter { e in !shelf.loose.contains { $0.id == e.id } }.map(\.id))
        let all = Self.sorted(model.kept.books.values), own = all.filter(\.isOwn)
        let here = folder.map { f in let ids = Set(shelf.ebooks(in: f.id).map(\.id)); return all.filter { ids.contains($0.id) } } ?? all.filter { !$0.isOwn && !known.contains($0.id) }
        let under = folder.map { f in let ids = Set(shelf.all(under: f.id).map(\.id)); return all.filter { ids.contains($0.id) } } ?? all
        SettingsList(title: folder.map { TypeStyle.own($0.name) } ?? "Books on this phone") {
            Section {
                if all.isEmpty { Text("Nothing is saved here yet. Open a book and tap “Save for reading without internet”.").type(.body).foregroundStyle(Color.muted) }
                ForEach(folders) { f in
                    NavigationLink { KeptPage(folder: f) } label: {
                        HStack(spacing: Space.m) {
                            Image(systemName: "folder.fill").foregroundStyle(Color.brand).accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 0) { Text(verbatim: f.name).type(.body).foregroundStyle(Color.ink); BooksAndSize(count: counts[f.id] ?? 0, bytes: sizes[f.id] ?? 0) }
                        }
                    }
                    .accessibilityIdentifier("kept-folder-\(f.id)")
                }
                ForEach(here) { row($0) }
            } header: { if !under.isEmpty { Text(Int64(under.map(\.bytes).reduce(0, +)), format: .byteCount(style: .file)).type(.caption, digits: true) } } footer: {
                if folder == nil { Text("Saved books open for 30 days without internet. Each time you go online, the 30 days begin again. A book closes when your time with it ends. Signing out removes them all.").type(.caption).foregroundStyle(Color.muted) }
            }
            if folder == nil, !own.isEmpty { Section { ForEach(own) { row($0) } } header: { Text("My files").type(.caption) } }
            if under.count > 1 { Section { RemoveKept(ids: under.map(\.id), isFolder: folder != nil) { if folder != nil { dismiss() } } } }
        }
        .onAppear { model.kept.look() }
    }
    private static func sorted(_ all: some Sequence<KeptFiles.Entry>) -> [KeptFiles.Entry] { all.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } }
    private func row(_ b: KeptFiles.Entry) -> some View {
        HStack(spacing: Space.m) {
            if let book = model.shelf.books.first(where: { $0.id == b.id }) { BookCover(book: book, width: 38).accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 0) { Text(verbatim: b.title).type(.body).foregroundStyle(Color.ink); KeptUntil(id: b.id, bytes: b.bytes) }.frame(maxWidth: .infinity, alignment: .leading)
            Button { model.kept.remove(b.id) } label: { Image(systemName: "trash").foregroundStyle(Color.wrong).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }.buttonStyle(.borderless).accessibilityLabel(Text("Remove from this phone"))
        }
    }
}
