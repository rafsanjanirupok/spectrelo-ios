import ActivityKit
import os
import SpectreloCore
import SwiftUI
import UserNotifications

/// The study timer outside the app: the Dynamic Island and Lock Screen while it runs, a notification when its time is over.
/// It always follows the clock in `StudyModel`; nothing else starts or ends it.
final class FocusOutside {
    static let knock = "focus-over"
    private var work: Task<Void, Never>?, bell: Task<Void, Never>?

    /// Shows this clock, or takes everything away. One after the other: a quick second tap never overtakes the first.
    func show(_ clock: StudyClock?, language: AppLanguage, rings: Bool) {
        let before = work, now = Date.now
        let words = clock.map { state($0, $0.session, language, now) }
        let end = clock.flatMap { $0.isRunning && !$0.isOver(at: now) ? $0.end(at: now) : nil }, isOpen = clock?.isOpen == true
        work = Task {
            await before?.value
            await Self.live(words, end: end)
        }
        let shown = work, last = bell
        bell = Task { await last?.value; await shown?.value; await ring(words, at: rings && !isOpen ? end : nil) }
    }

    /// Everything asked for so far is shown. A button outside waits for it: the app may sleep again right after.
    func settled() async { await work?.value }

    private func state(_ c: StudyClock, _ s: Session, _ language: AppLanguage, _ now: Date) -> FocusAttributes.ContentState {
        func told(_ r: LocalizedStringResource) -> String { var r = r; r.locale = language.locale; return String(localized: r) }
        let end = c.end(at: now), colour = Themes.shared.now.looks.1.lights[s.subject]!
        return .init(start: end.addingTimeInterval(-c.length), end: end, left: c.isRunning ? nil : c.isOpen ? c.elapsed(at: now) : c.length - c.elapsed(at: now), isOpen: c.isOpen, title: s.title ?? told(s.subject.name), subject: s.course ?? told(s.subject.name), colour: colour,
                     words: ["pause": told("Pause"), "go": told("Go on"), "more": told("+5 min"), "done": told("I am done"), "paused": told("Paused"), "over": told("Time is over"), "body": told("You can finish, or take five more minutes.")],
                     language: language.locale.identifier, isRightToLeft: language.isRightToLeft)
    }

    /// Away from the main actor from start to end: Xcode 27 lets no activity cross over to it.
    @concurrent private nonisolated static func live(_ s: FocusAttributes.ContentState?, end: Date?) async {
        let running = Activity<FocusAttributes>.activities, log = Logger(subsystem: "com.spectrelo.focus", category: "island")
        log.notice("cards \(running.count), of them alive \(running.count(where: { $0.activityState == .active || $0.activityState == .stale })), to show: \(s == nil ? "none" : s?.left == nil ? "running" : "paused", privacy: .public)")
        guard let s else { for a in running { await a.end(nil, dismissalPolicy: .immediate) }; return }
        // From its end on the system calls the card old, and it says that the time is over.
        let content = ActivityContent(state: s, staleDate: s.left == nil ? end ?? .now : nil)
        if let a = running.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
            // The card must really have taken it: seen in the simulator, it can stay as it was. Then it is told once more.
            for i in 1...2 {
                await a.update(content)
                for _ in 0..<10 where !took(a.content.state, s) { try? await Task.sleep(for: .milliseconds(150)) }
                log.notice("told \(i), the card now says \(a.content.state.left == nil ? "running" : "paused", privacy: .public)")
                if took(a.content.state, s) { return }
            }
        }
        else if ActivityAuthorizationInfo().areActivitiesEnabled { _ = try? Activity.request(attributes: FocusAttributes(), content: content) }
    }

    private nonisolated static func took(_ card: FocusAttributes.ContentState, _ s: FocusAttributes.ContentState) -> Bool {
        (card.left == nil) == (s.left == nil) && abs(card.end.timeIntervalSince(s.end)) < 1
    }

    private func ring(_ s: FocusAttributes.ContentState?, at end: Date?) async {
        let centre = UNUserNotificationCenter.current()
        centre.removePendingNotificationRequests(withIdentifiers: [Self.knock])
        guard let s, let end, end > .now, await centre.notificationSettings().authorizationStatus == .authorized else {
            if s == nil { centre.removeDeliveredNotifications(withIdentifiers: [Self.knock]) }
            return
        }
        let n = UNMutableNotificationContent()
        n.title = s.words["over"]!; n.subtitle = s.title; n.body = s.words["body"]!; n.sound = EndSounds.forNotification
        try? await centre.add(UNNotificationRequest(identifier: Self.knock, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: end.timeIntervalSinceNow, repeats: false)))
    }
}

/// Whether this phone may knock, and what a tap on a notification opens.
@Observable
final class Knocks: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Knocks()
    private(set) var status = UNAuthorizationStatus.notDetermined
    /// Counts up when a notification or the island asks for the timer.
    var timer = 0
    /// Counts up when a reminder was tapped: Today opens.
    var today = 0
    /// Reminders ring on this phone; the student's choice in Settings.
    var tells: Bool = UserDefaults.standard.object(forKey: "reminder-rings") as? Bool ?? true { didSet { UserDefaults.standard.set(tells, forKey: "reminder-rings") } }
    /// The buttons under a reminder: done, or later. Set by the app, which knows the account.
    @ObservationIgnored var act: ((_ reminder: String, _ later: Bool) async -> Void)?
    @ObservationIgnored private var work: Task<Void, Never>?

    /// Replaces all reminders that wait on this phone. What the account has is what rings, in the app's language.
    func tell(_ all: [DayBook.Knock], _ language: AppLanguage) {
        func told(_ r: LocalizedStringResource) -> String { var r = r; r.locale = language.locale; return String(localized: r) }
        let words = [told("Done"), told("In 1 hour"), told("You asked to be reminded.")], all = tells ? all : [], before = work
        work = Task { await before?.value; await Self.replace(all, words) }
    }
    /// Away from the main actor from start to end: nothing of the system's own has to cross over.
    @concurrent private nonisolated static func replace(_ all: [DayBook.Knock], _ words: [String]) async {
        let c = UNUserNotificationCenter.current()
        c.setNotificationCategories([UNNotificationCategory(identifier: "reminder", actions: [UNNotificationAction(identifier: "done", title: words[0]), UNNotificationAction(identifier: "later", title: words[1])], intentIdentifiers: [])])
        c.removePendingNotificationRequests(withIdentifiers: await c.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(API.bell) })
        guard await c.notificationSettings().authorizationStatus == .authorized else { return }
        for k in all where k.at > .now {
            let n = UNMutableNotificationContent(); n.title = k.title; n.body = k.body ?? words[2]; n.sound = .default; n.categoryIdentifier = "reminder"; n.threadIdentifier = "reminders"
            try? await c.add(UNNotificationRequest(identifier: k.id, content: n, trigger: UNTimeIntervalNotificationTrigger(timeInterval: max(1, k.at.timeIntervalSinceNow), repeats: false)))
        }
    }

    func begin() { UNUserNotificationCenter.current().delegate = self }
    func look() async { status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus }
    /// Apple's own question, asked once, only after the student tapped a line that says what it is for.
    func ask() async { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]); await look() }

    private func answered(_ id: String, _ button: String) async {
        if id == FocusOutside.knock { timer += 1; return }
        guard id.hasPrefix(API.bell) else { return }
        let reminder = String(id.dropFirst(API.bell.count))
        switch button { case "done": await act?(reminder, false); case "later": await act?(reminder, true); default: today += 1 }
    }

    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }
    nonisolated func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let id = r.notification.request.identifier, button = r.actionIdentifier
        await answered(id, button)
    }
}
