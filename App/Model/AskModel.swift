import SpectreloCore
import SwiftUI

extension AppModel {
    /// AI goes only through our own server, which holds the student's yes, the daily limit and the budget. In the pictures nothing is asked at all.
    func ai<T: Sendable>(_ work: (API, String) async throws -> T) async throws -> T { if isDemo { return try await work(AskDesk.madeUp(language).api(), "made-up") }; return try await call(work) }
    func aiChoice() async throws -> AIChoice { isDemo ? .shown(on: UserDefaults.standard.string(forKey: "ai") != "off") : try await call { try await $0.ai(token: $1) } }
}

/// Why an answer did not come, in our own words.
struct AITrouble: Equatable {
    let words: LocalizedStringResource, step: String
    static func == (a: AITrouble, b: AITrouble) -> Bool { a.step == b.step }
    /// The connection broke while the answer was being written: it may have been made all the same.
    let isLost: Bool
    init?(_ e: any Error) {
        if e is CancellationError { return nil }
        let code = (e as? APIError)?.problem?.code
        let known: LocalizedStringResource? = switch code {
        case "ai_off", "ai_consent_required": "AI is off. You can turn it on in Settings."
        case "ai_paused": "AI is paused for everyone right now. Please try again later."
        case "ai_unavailable", "ai_not_connected": "AI is not connected yet. Everything else works as usual."
        case "ai_daily_cap": "You have used all your AI requests for today. New ones come tomorrow."
        case "ai_busy": "Many students are asking at once. Please try again in a minute."
        case "ai_provider_quota", "ai_all_busy", "ai_budget", "ai_resting": "AI help is resting until tomorrow. Everything else works as usual."
        case "ai_provider_error": "No answer came. Please try again in a moment."
        case "enrollment_required": "Say in Settings what you study, under Your studies. Then try again."
        case "ai_syllabus_daily": "You have used what AI can read of your syllabus today. What was found is kept: you can add it now and read the rest tomorrow."
        case "ai_syllabus_share": "Many syllabi were read today, so reading with AI rests until tomorrow. What was found is kept, and you can still add topics or paste a list."
        case "syllabus_busy": "This syllabus is being read already. Wait a moment, then try again."
        case "syllabus_no_text": "The text of this file could not be read. Add the topics yourself, or add clear photos of the pages."
        case "no_text": "This page has no words that can be read."
        case "quote_not_found": "These words were not found on the page. Please choose another part."
        default: nil
        }
        switch e {
        case APIError.offline: isLost = true
        case APIError.unreadable: isLost = true
        case let a as APIError: isLost = (a.status ?? 0) >= 500 && code == nil
        default: isLost = false
        }
        if let known { words = known; step = code ?? ""; return }
        guard let t = SignInTrouble(e, google: false) else { return nil }
        words = t.fromServer.map(TypeStyle.own) ?? t.words ?? "That did not work. Try again."; step = t.step
    }
}

/// One conversation with the assistant, and the list of the earlier ones.
@Observable
final class AskDesk {
    static let draft = "ask-draft"
    private static var made: [AppLanguage: MadeUpAssistant] = [:]
    static func madeUp(_ l: AppLanguage) -> MadeUpAssistant { if let m = made[l] { return m }; let m = MadeUpAssistant(language: l.rawValue); made[l] = m; return m }

    private(set) var choice: AIChoice?
    private(set) var talks = Loaded<[AskTalk]>()
    private(set) var files: [AskFile] = []
    /// Recordings that were made into text; the assistant looks only through those that are included.
    private(set) var recordings: [AskRecording] = []
    private(set) var talk: AskTalk?
    /// Asked, and not answered yet.
    private(set) var asking: String?
    /// The "not found" a general explanation is being written for.
    private(set) var explaining: String?
    var trouble: AITrouble?
    var place = AskIn.all
    var words = "" { didSet { UserDefaults.standard.set(words, forKey: Self.draft) } }
    /// An answer for a conversation that was left is not shown in the next one.
    @ObservationIgnored private var round = 0

    init() { words = UserDefaults.standard.string(forKey: Self.draft) ?? "" }
    var standing: AIChoice.Standing? { choice?.standing }
    var canAsk: Bool { let n = words.trimmingCharacters(in: .whitespacesAndNewlines).count; return asking == nil && explaining == nil && standing == .ready && (2...1000).contains(n) }

    func load(_ app: AppModel) async {
        trouble = nil
        do { choice = try await app.aiChoice() } catch { trouble = AITrouble(error) }
        await loadTalks(app); if let f = try? await app.ai({ try await $0.askFiles(token: $1) }) { files = f }
        if let r = try? await app.ai({ try await $0.askRecordings(token: $1) }) { recordings = r }
    }
    func loadTalks(_ app: AppModel) async { do { talks.take(try await app.ai { try await $0.askTalks(token: $1) }) } catch { talks.fail(error) } }
    func chose(_ c: AIChoice) { choice = c }
    func include(_ r: AskRecording, _ on: Bool, _ app: AppModel) async {
        do { let new = try await app.ai { try await $0.include(recording: r.id, on, token: $1) }; if let i = recordings.firstIndex(where: { $0.id == r.id }) { recordings[i] = new }; if !on, place == .recording(r.id) { place = .all } } catch { trouble = AITrouble(error) }
    }

    func begin() { round += 1; talk = nil; asking = nil; explaining = nil; trouble = nil }
    func open(_ t: AskTalk, _ app: AppModel) async {
        begin(); let me = round; talk = t; place = t.askedIn ?? .all
        do { let full = try await app.ai { try await $0.askTalk(t.id, token: $1) }; if me == round { talk = full } } catch { if me == round { trouble = AITrouble(error) } }
    }

    func ask(_ app: AppModel) async {
        let q = words.trimmingCharacters(in: .whitespacesAndNewlines); guard canAsk else { return }
        let me = round, before = talk, known = Set((talks.value ?? []).map(\.id)); asking = q; words = ""; trouble = nil
        do {
            let a = try await app.ai { [place] in try await $0.ask(q, in: place, talk: before?.id, token: $1) }
            if me == round { var t = a.talk; t.messages = (before?.messages ?? []) + a.new; withAnimation(Motion.settle) { asking = nil; talk = t } } // in one step: what is drawn with the answer is not locked any more
        } catch {
            guard me == round else { return }
            var why = AITrouble(error)
            // The answer may stand there although it did not arrive: look first, so the same question is not paid for twice.
            if why?.isLost == true {
                if let b = before { if let t = try? await app.ai({ try await $0.askTalk(b.id, token: $1) }), t.messages.count > b.messages.count, me == round { talk = t; why = nil } }
                else if let l = try? await app.ai({ try await $0.askTalks(token: $1) }), let n = l.first(where: { !known.contains($0.id) && q.hasPrefix($0.title.replacingOccurrences(of: "…", with: "")) }), let t = try? await app.ai({ try await $0.askTalk(n.id, token: $1) }), me == round { talk = t; why = nil }
            }
            if me == round, why != nil { trouble = why; if words.isEmpty { words = q } }
        }
        if me == round { asking = nil }
        await after(app)
    }
    func explain(_ m: AskMessage, _ app: AppModel) async {
        guard let t = talk, explaining == nil, asking == nil else { return }
        let me = round; explaining = m.id; trouble = nil
        do { let g = try await app.ai { try await $0.askGenerally(after: m.id, talk: t.id, token: $1) }; if me == round, talk?.messages.contains(where: { $0.id == g.id }) == false { withAnimation(Motion.settle) { explaining = nil; talk?.messages.append(g) } } }
        catch { if me == round { trouble = AITrouble(error) } }
        if me == round { explaining = nil }
        await after(app)
    }
    /// What is left of today, and the list with the new one.
    private func after(_ app: AppModel) async { if let c = try? await app.aiChoice() { choice = c }; await loadTalks(app) }

    /// nil: all of them.
    func forget(_ id: String?, _ app: AppModel) async throws {
        try await app.ai { try await $0.forget(talk: id, token: $1) }
        withAnimation(Motion.settle) { talks.value?.removeAll { id == nil || $0.id == id } }; if id == nil || talk?.id == id { begin() }
    }
}
