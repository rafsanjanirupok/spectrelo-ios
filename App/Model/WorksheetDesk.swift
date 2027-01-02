import SpectreloCore
import SwiftUI

/// One worksheet on the screen. What is written is kept on the phone until the server has it; two devices never overwrite each other.
@Observable
final class WorksheetDesk {
    enum State { case saved, saving, offline, failed }
    nonisolated static let store = "worksheets-waiting"
    let id: String
    private(set) var sheet = Loaded<Worksheet>()
    private(set) var answers: Worksheet.Answers = [:]
    private(set) var state = State.saved
    /// Goes up when answers of another device came in; `both`: parts where the two were put together.
    private(set) var merges = 0
    private(set) var both = 0
    @ObservationIgnored private var server: Worksheet.Answers = [:]
    @ObservationIgnored private var version = 0
    @ObservationIgnored private var soon: Task<Void, Never>?
    @ObservationIgnored private var isSending = false
    init(_ id: String) { self.id = id }

    func load() async {
        do { take(try await PracticeModel.shared.ask { [id] in try await $0.worksheet(id, token: $1) }); write() } catch { sheet.fail(error) }
    }
    /// The sheet as the server has it now, with what is written here put into it.
    func take(_ new: Worksheet) {
        let isFirst = sheet.value == nil, kept = isFirst ? waiting : nil
        let base = kept?.base ?? (isFirst ? new.answers : server), mine = kept?.answers ?? (isFirst ? new.answers : answers)
        let all = Worksheet.merge(base: base, mine: mine, theirs: new.answers)
        let hadOwn = !Worksheet.same(new.clean(mine), new.clean(base)), changed = !Worksheet.same(new.clean(all.answers), new.clean(mine))
        server = new.answers; version = new.version; answers = all.answers; sheet.take(new)
        if hadOwn, changed || !all.both.isEmpty { both = all.both.count; merges += 1 }
    }
    func give(_ part: String, _ change: (inout Worksheet.Answer) -> Void) { change(&answers[part, default: .init()]); write() }
    /// At once, when the page or the app is left.
    func flush() { soon?.cancel(); Task { await send() } }
    func write() {
        guard let s = sheet.value else { return }
        soon?.cancel()
        guard !Worksheet.same(s.clean(answers), s.clean(server)) else { waiting = nil; state = .saved; return }
        waiting = .init(base: server, answers: answers); state = .saving
        soon = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(800)); guard !Task.isCancelled, let self else { return }
            Task { await self.send() } // a send that has begun is not stopped by the next letter
        }
    }
    private func send() async {
        guard !isSending else { return }
        isSending = true; defer { isSending = false }
        for _ in 0..<6 {
            guard let s = sheet.value else { return }
            let mine = s.clean(answers)
            if Worksheet.same(mine, s.clean(server)) { waiting = nil; state = .saved; return }
            state = .saving; let v = version
            do {
                let kept = try await PracticeModel.shared.ask { [id] in try await $0.answer(worksheet: id, mine, version: v, token: $1) }
                server = kept.answers; version = max(version, kept.version)
                if !Worksheet.same(s.clean(answers), s.clean(server)) { waiting = .init(base: server, answers: answers) }
            } catch let e as APIError where e.problem?.code == "version_conflict" {
                guard let new = try? await PracticeModel.shared.ask({ [id] in try await $0.worksheet(id, token: $1) }) else { state = .failed; return }
                take(new)
            } catch { state = error as? APIError == .offline ? .offline : .failed; return }
        }
        state = .failed
    }
    private var waiting: WorksheetWaiting? {
        get { (UserDefaults.standard.dictionary(forKey: Self.store)?[id] as? Data).flatMap { try? JSONDecoder().decode(WorksheetWaiting.self, from: $0) } }
        set {
            var all = UserDefaults.standard.dictionary(forKey: Self.store) ?? [:]
            guard newValue != nil || all[id] != nil else { return }
            all[id] = newValue.flatMap { try? JSONEncoder().encode($0) }; UserDefaults.standard.set(all, forKey: Self.store)
        }
    }
}
