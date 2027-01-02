import SpectreloCore
import SwiftUI

/// The syllabus of one subject: its file, what was found in it, and the reading that goes on while its page is open.
@Observable
final class SyllabusDesk {
    /// Ticks and corrections stay while the app is open, so a look at the original does not lose them.
    private static var drafts: [String: SyllabusDraft] = [:]
    let course: String
    private(set) var data: CourseSyllabus?
    /// Nothing is said before the server answered: without internet the chapters below work as before.
    private(set) var hasCome = false
    private(set) var choice: AIChoice?
    private(set) var isReading = false
    var trouble: AITrouble?
    private(set) var added: AddedTopics?
    /// Put in the trash just now.
    private(set) var removed: String?
    private(set) var refused: SignInTrouble?
    private(set) var isBusy = false
    var draft = SyllabusDraft() { didSet { if let key { Self.drafts[key] = draft } } }

    init(course: String) { self.course = course }
    private var key: String? { data.map { "\($0.file.id):\($0.file.version)" } }
    var units: [CourseSyllabus.Unit] { data?.reading?.units ?? [] }
    var reportID: String { "syllabus:\(key ?? "")" }

    private func take(_ d: CourseSyllabus?) {
        let old = key
        withAnimation(Motion.settle) { data = d }
        hasCome = true
        if key != old { draft = key.flatMap { Self.drafts[$0] } ?? SyllabusDraft(); added = nil; trouble = nil }
    }
    func load(_ app: AppModel) async {
        let id = course
        do { take(try await LearningModel.shared.ask { try await $0.syllabus(of: id, token: $1) }) } catch {}
        if data != nil, choice == nil { choice = try? await app.aiChoice() }
    }
    /// A new file is still being read by the server.
    func follow(_ app: AppModel) async { while !Task.isCancelled, data?.file.isWorking == true { try? await Task.sleep(for: .seconds(4)); if !Task.isCancelled { await load(app) } } }

    func chose(_ c: AIChoice) { choice = c }
    /// Our own code has read before this; AI goes on only with what that left, one part at a time, and stops with the page.
    func read(_ app: AppModel) {
        guard !isReading, choice?.standing == .ready else { return }
        isReading = true
        trouble = nil
        let id = course
        Task { [weak self] in
            var again = true
            while let me = self, me.isReading {
                do {
                    let d = try await LearningModel.shared.ask { try await $0.readSyllabus(of: id, token: $1) }
                    me.take(d)
                    if d.reading?.isFinished != false { break }
                } catch {
                    // A part that did not come is asked for once more.
                    if again, (error as? APIError)?.problem?.code == "ai_provider_error" { again = false; continue }
                    me.trouble = AITrouble(error)
                    break
                }
            }
            self?.isReading = false
            if let c = try? await app.aiChoice() { self?.choice = c }
        }
    }
    func stop() { isReading = false }

    func add(_ app: AppModel) async throws {
        let all = draft.chosen(of: units), id = course
        let a = try await LearningModel.shared.ask { try await $0.add(all, to: id, token: $1) }
        if let key { Self.drafts[key] = nil }
        await load(app)
        draft = SyllabusDraft()
        withAnimation(Motion.settle) { added = a }
    }
    func undo(_ app: AppModel) async {
        guard let a = added else { return }
        let id = course
        await work { try await LearningModel.shared.ask { try await $0.undo(topics: a.ids, in: id, token: $1) }; withAnimation(Motion.settle) { self.added = nil }; await self.load(app) }
    }
    func remove(_ app: AppModel) async {
        guard let f = data?.file.id else { return }
        await work { try await app.files.ask { try await $0.trash(file: f, token: $1) }; self.removed = f; await self.load(app); await app.files.load() }
    }
    func bringBack(_ app: AppModel) async {
        guard let f = removed else { return }
        await work { try await app.files.ask { try await $0.restore(file: f, token: $1) }; self.removed = nil; await self.load(app); await app.files.load() }
    }
    func forget() { withAnimation(Motion.quick) { removed = nil; added = nil } }
    private func work(_ w: () async throws -> Void) async {
        guard !isBusy else { return }
        isBusy = true
        refused = nil
        do { try await w() } catch { refused = SignInTrouble(error, google: false) }
        isBusy = false
    }
}
