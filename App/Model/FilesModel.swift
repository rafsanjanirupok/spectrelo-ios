import SpectreloCore
import SwiftUI

/// The student's own files: the list, what is on its way up, and the place in each.
@Observable
final class FilesModel {
    typealias Door = @Sendable () async throws -> (API, String)
    struct Sending { var name: String, part = 0.0, trouble: SignInTrouble? = nil, form: UploadForm.File, renews: OwnFile? = nil, place = FilePlace() }
    private(set) var all: [OwnFile]?
    private(set) var trouble: SignInTrouble?
    private(set) var isOpen = false
    /// One file at a time.
    private(set) var sending: Sending?
    private(set) var arrived: String?
    /// Taken out just now: it can come back.
    private(set) var gone: OwnFile?
    /// Told each time the account said which files there are.
    @ObservationIgnored var settled: ([OwnFile]) -> Void = { _ in }
    @ObservationIgnored private var door: Door = { throw CancellationError() }
    @ObservationIgnored private var round = 0
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var placing: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var unsent: [String: (page: Int, of: Int)] = [:]
    @ObservationIgnored private var unsentWords: [String: (cfi: String, part: Double)] = [:]
    @ObservationIgnored private var marks: [String: [FileMark]] = [:]
    @ObservationIgnored private var totals = ReadingTotals()

    func enter(_ door: @escaping Door) { clear(); self.door = door; isOpen = true }
    func enterMadeUp(language: AppLanguage) { let api = MadeUpFiles(language: language.rawValue).api(language: language.rawValue); clear(); door = { (api, "made-up") }; isOpen = true }
    func clear() {
        round += 1; going?.cancel(); going = nil; placing.values.forEach { $0.cancel() }; placing = [:]; unsent = [:]; unsentWords = [:]; marks = [:]; totals = ReadingTotals()
        all = nil; trouble = nil; sending = nil; arrived = nil; gone = nil; isOpen = false; door = { throw CancellationError() }
    }
    func ask<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { let (api, token) = try await door(); return try await work(api, token) }

    func load() async {
        let me = round
        if all == nil, let l = try? await ask({ try await $0.last().ownFiles(token: $1) }), me == round, all == nil { all = l }
        do {
            let l = try await ask { try await $0.ownFiles(token: $1) }; guard me == round else { return }
            settled(l); tellReading()
            // What was read here and is not told yet is newer.
            let new = l.map { f in var f = f; if let u = unsent[f.id] { f.page = u.page }; if let u = unsentWords[f.id] { f.cfi = u.cfi; f.progress = u.part }; return f }
            if new != all { withAnimation(Motion.settle) { all = new } }; trouble = nil
        } catch is CancellationError {} catch { if me == round { trouble = SignInTrouble(error, google: false) } }
    }
    /// The server is still reading a new file: asked again until it is ready.
    func follow() async { while !Task.isCancelled, all?.contains(where: { $0.state == .working }) == true { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await load() } } }

    // MARK: Adding

    func add(_ form: UploadForm.File, title: String, renews: OwnFile? = nil, place: FilePlace = FilePlace()) {
        guard going == nil else { return }
        let me = round; withAnimation(Motion.quick) { sending = Sending(name: title, form: form, renews: renews, place: place); arrived = nil }
        going = Task {
            let hold = UIApplication.shared.beginBackgroundTask(); defer { UIApplication.shared.endBackgroundTask(hold) }
            do {
                let tell: @Sendable (Double) -> Void = { part in Task { @MainActor in if me == self.round, self.sending != nil { self.sending?.part = max(self.sending?.part ?? 0, part) } } }
                let f = try await ask { api, token in
                    if let renews { return try await api.renew(renews, with: form, token: token, progress: tell) }
                    return try await api.add(form, title: title, place: place, token: token, progress: tell)
                }
                guard me == round, !Task.isCancelled else { return }
                withAnimation(Motion.settle) { all = [f] + (all ?? []).filter { $0.id != f.id }; sending = nil; arrived = f.id }
                clean(form)
            } catch {
                guard me == round, !Task.isCancelled else { return }
                withAnimation(Motion.quick) { sending?.trouble = SignInTrouble(error, google: false) }
            }
            going = nil
        }
    }
    func again() { if let s = sending, s.trouble != nil { add(s.form, title: s.name, renews: s.renews, place: s.place) } }
    func stop() { going?.cancel(); going = nil; if let f = sending?.form { clean(f) }; withAnimation(Motion.quick) { sending = nil } }
    private func clean(_ f: UploadForm.File) { if case .file(let u) = f.source { try? FileManager.default.removeItem(at: u) } }

    /// A copy of one's own: the place it was chosen from closes again. nil in `form`: why not.
    static func copy(_ u: URL) -> (form: UploadForm.File?, title: String, trouble: LocalizedStringResource?) {
        let has = u.startAccessingSecurityScopedResource(); defer { if has { u.stopAccessingSecurityScopedResource() } }
        let title = u.deletingPathExtension().lastPathComponent, isBook = u.pathExtension.lowercased() == "epub", end = isBook ? "epub" : "pdf"
        guard (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 <= OwnFilesPage.most else { return (nil, title, "This file is too large. A file can have up to 300 MB.") }
        let mine = URL.temporaryDirectory.appending(path: UUID().uuidString + "." + end)
        do { try FileManager.default.copyItem(at: u, to: mine) } catch { return (nil, title, "This file cannot be read. Add it again, or another copy.") }
        return (.init(field: "file", name: "file." + end, type: isBook ? "application/epub+zip" : "application/pdf", source: .file(mine)), title, nil)
    }

    // MARK: One file

    func change(_ f: OwnFile, _ title: String, course: String?, chapter: String?) async throws {
        try await ask { try await $0.change(file: f.id, title: title, course: course, chapter: chapter, token: $1) }
        if let i = all?.firstIndex(where: { $0.id == f.id }) { all?[i].title = title }; await load()
    }
    func addLink(_ title: String, _ address: String, course: String?) async throws { try await ask { try await $0.addLink(title, address, course: course, token: $1) }; await load() }
    func putAway(_ f: OwnFile) async {
        do { try await ask { try await $0.put(file: f.id, away: true, token: $1) }; withAnimation(Motion.settle) { all?.removeAll { $0.id == f.id } }; trouble = nil } catch { trouble = SignInTrouble(error, google: false) }
    }
    func trash(_ f: OwnFile) async {
        do { try await ask { try await $0.trash(file: f.id, token: $1) }; withAnimation(Motion.settle) { all?.removeAll { $0.id == f.id }; gone = f }; trouble = nil }
        catch { trouble = SignInTrouble(error, google: false) }
    }
    func bringBack() async {
        guard let f = gone else { return }
        do { try await ask { try await $0.restore(file: f.id, token: $1) }; withAnimation(Motion.settle) { gone = nil }; await load() } catch { trouble = SignInTrouble(error, google: false) }
    }
    func forgetGone() { withAnimation(Motion.quick) { gone = nil } }

    // MARK: Reading

    /// The file as it is now, its pages, and the marked ones.
    func open(_ f: OwnFile) async throws -> (file: OwnFile, pieces: Pieces, marks: [Int], lights: [FileMark]) {
        let now = all?.first { $0.id == f.id } ?? f
        let pieces = try await ask { try $0.pieces(of: now, token: $1) }
        var m = try? await ask { try await $0.marks(in: now, token: $1) }
        if m == nil { m = try? await ask { try await $0.last().marks(in: now, token: $1) } } // without internet: as they were last seen
        let every = m ?? []; marks[f.id] = every.filter { $0.isBookmark && $0.version == now.versionID }
        return (now, pieces, Set((marks[f.id] ?? []).compactMap(\.page)).sorted(), every.filter { !$0.isBookmark })
    }
    func turned(_ id: String, to page: Int, of pages: Int) {
        if let i = all?.firstIndex(where: { $0.id == id }) { all?[i].page = page; all?[i].pages = pages }
        unsent[id] = (page, pages); send(id, after: .seconds(4))
    }
    func send(_ id: String, after wait: Duration) {
        guard unsent[id] != nil else { return }
        placing[id]?.cancel(); let me = round
        placing[id] = Task {
            try? await Task.sleep(for: wait); guard !Task.isCancelled, me == round, let p = unsent[id], let f = all?.first(where: { $0.id == id }) else { return }
            do { try await ask { try await $0.keepPlace(file: f, page: p.page, of: p.of, token: $1) }; if me == round, let u = unsent[id], u == p { unsent[id] = nil } } catch {} // told at the next turn or the next opening
        }
    }
    /// The same for an EPUB, whose places have no page numbers.
    func read(_ id: String, at cfi: String, part: Double) {
        if let i = all?.firstIndex(where: { $0.id == id }) { all?[i].cfi = cfi; all?[i].progress = part }
        unsentWords[id] = (cfi, part); sendWords(id, after: .seconds(4))
    }
    func sendWords(_ id: String, after wait: Duration) {
        guard unsentWords[id] != nil else { return }
        placing[id]?.cancel(); let me = round
        placing[id] = Task {
            try? await Task.sleep(for: wait); guard !Task.isCancelled, me == round, let p = unsentWords[id], let f = all?.first(where: { $0.id == id }) else { return }
            do { try await ask { try await $0.keepPlace(file: f, cfi: p.cfi, part: p.part, token: $1) }; if me == round, let u = unsentWords[id], u == p { unsentWords[id] = nil } } catch {}
        }
    }
    /// The time read so far. What did not arrive goes with the next total, or when the files are next loaded.
    func tell(_ r: ReadingSoFar) { totals.put(r); tellReading() }
    private func tellReading() {
        guard !totals.waiting.isEmpty else { return }
        let me = round, now = totals, hold = UIApplication.shared.beginBackgroundTask()
        Task {
            defer { UIApplication.shared.endBackgroundTask(hold) }
            guard let done = try? await ask({ await $0.send(now, token: $1) }), me == round else { return }
            for r in done { totals.arrived(r) }
        }
    }
    func bookmarks(_ id: String) -> [FileMark] { marks[id] ?? [] }
    /// A free book was taken: it stands with the others.
    func took(_ f: OwnFile) { withAnimation(Motion.settle) { all = [f] + (all ?? []).filter { $0.id != f.id } } }
    func mark(_ id: String, _ page: Int, _ on: Bool) {
        let me = round; guard let f = all?.first(where: { $0.id == id }) else { return }
        let before = placing["mark-" + id]
        placing["mark-" + id] = Task {
            await before?.value; guard me == round else { return }
            if on { if let m = try? await ask({ try await $0.mark(page, in: f, token: $1) }), me == round { marks[id, default: []].append(m) } }
            else { for m in marks[id] ?? [] where m.page == page { if (try? await ask { try await $0.unmark(m.id, token: $1) }) != nil { marks[id]?.removeAll { $0.id == m.id } } } }
        }
    }
}
