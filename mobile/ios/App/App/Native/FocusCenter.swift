import ActivityKit
import UIKit
import Capacitor
import UserNotifications

/// The Focus session as this device knows it (the same rules as Android's FocusController.kt): wall-clock times only, so
/// nothing is lost when the app is closed. The Live Activity shows it, a scheduled notification ends it.
struct FocusState: Codable {
    var status = "idle" // idle | running | paused | finished
    var sessionId: String?
    var title = ""
    var course: String?
    var startedAtMs: Int64 = 0
    var endsAtMs: Int64?
    var pausedAtMs: Int64?
    var pausedTotalMs: Int64 = 0
    var sound = "chime"
    var vibrate = true
    var finishedAtMs: Int64?

    var active: Bool { status == "running" || status == "paused" }
    func remaining(_ now: Int64) -> Int64? { endsAtMs.map { max(0, $0 - (status == "paused" ? pausedAtMs ?? now : now)) } }
    func elapsed(_ now: Int64) -> Int64 {
        if status == "idle" && finishedAtMs == nil { return 0 }
        return max(0, (status == "paused" ? pausedAtMs ?? now : finishedAtMs ?? now) - startedAtMs - pausedTotalMs)
    }
}

struct FocusPress: Codable {
    let action: String
    let atEpochMs: Int64
    let sessionId: String?
    let minutes: Int?
    var key: String { "\(action)|\(atEpochMs)|\(sessionId ?? "")" }
}

@MainActor
final class FocusCenter {
    static let shared = FocusCenter()
    weak var plugin: FocusServicePlugin?
    private let store = UserDefaults.standard
    private let endId = "71002" // a number, so the reminders plugin can hand its tap to the page
    private var launchRoute: String?
    private var activityWork: Task<Void, Never>?
    private var endTimer: Task<Void, Never>?

    private(set) var state: FocusState {
        get { read("focus.state") ?? FocusState() }
        set { write("focus.state", newValue) }
    }
    private(set) var presses: [FocusPress] {
        get { read("focus.presses") ?? [] }
        set { write("focus.presses", newValue) }
    }
    private var labels: [String: String] {
        get { store.dictionary(forKey: "focus.labels") as? [String: String] ?? [:] }
        set { store.set(newValue, forKey: "focus.labels") }
    }
    private func read<T: Decodable>(_ key: String) -> T? { store.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) } }
    private func write<T: Encodable>(_ key: String, _ value: T) { store.set(try? JSONEncoder().encode(value), forKey: key) }
    nonisolated static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    // MARK: Changes

    @discardableResult func start(_ s: FocusState) -> FocusState { save(s) }

    @discardableResult func pause(pressed: Bool = false) -> FocusState {
        var s = state
        let now = Self.now
        guard s.status == "running", (s.endsAtMs ?? .max) > now else { return s }
        s.status = "paused"
        s.pausedAtMs = now
        return save(s, press: pressed ? "pause" : nil, at: now)
    }

    @discardableResult func resume(pressed: Bool = false) -> FocusState {
        var s = state
        let now = Self.now
        guard s.status == "paused" else { return s }
        let gap = max(0, now - (s.pausedAtMs ?? now))
        s.status = "running"
        s.endsAtMs = s.endsAtMs.map { $0 + gap }
        s.pausedTotalMs += gap
        s.pausedAtMs = nil
        return save(s, press: pressed ? "resume" : nil, at: now)
    }

    @discardableResult func extend(_ minutes: Int, pressed: Bool = false) -> FocusState {
        var s = state
        let now = Self.now
        guard s.active, let end = s.endsAtMs, minutes > 0 else { return s }
        s.endsAtMs = (s.status == "running" ? max(end, now) : end) + Int64(minutes) * 60_000
        return save(s, press: pressed ? "extend" : nil, at: now, minutes: minutes)
    }

    @discardableResult func stop(pressed: Bool = false) -> FocusState {
        var s = state
        let now = Self.now
        guard s.active else { return s }
        s.status = "idle"
        s.finishedAtMs = now
        return save(s, press: pressed ? "stop" : nil, at: now)
    }

    func clear() {
        state = FocusState()
        presses = [] // unsent button presses belong to the account that signed out
        apply()
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [endId])
    }

    /// A button on the Lock Screen or in the Dynamic Island. Waits for the picture to change before the system lets go.
    func press(_ action: String) async {
        checkEnd()
        switch action {
        case "pause": pause(pressed: true)
        case "resume": resume(pressed: true)
        case "extend": extend(5, pressed: true)
        case "stop": stop(pressed: true)
        default: break
        }
        await activityWork?.value
    }

    /// The notification has already told the student; this records it and takes the timer off the Lock Screen.
    func checkEnd() {
        var s = state
        guard s.status == "running", let end = s.endsAtMs, end <= Self.now else { return }
        s.status = "finished"
        s.finishedAtMs = end
        state = s
        showActivity()
        journal(FocusPress(action: "complete", atEpochMs: end, sessionId: s.sessionId, minutes: nil))
        plugin?.send("focusState", status())
    }

    func ack(_ keys: Set<String>) -> Int {
        presses = presses.filter { !keys.contains($0.key) }
        return presses.count
    }

    func takePresses() -> [FocusPress] { defer { presses = [] }; return presses }

    func configure(_ new: [String: String]) {
        guard new != labels else { return }
        labels = new
        if state.active { apply() }
    }

    func open(route: String) {
        if let plugin { plugin.send("route", ["route": route], keep: true) } else { launchRoute = route }
    }

    func attach(_ plugin: FocusServicePlugin) {
        self.plugin = plugin
        checkEnd()
        if let route = launchRoute { launchRoute = nil; open(route: route) }
    }

    func status() -> [String: Any] {
        let s = state, now = Self.now
        return ["status": s.status, "sessionId": s.sessionId ?? NSNull(), "title": s.title, "course": s.course ?? NSNull(),
                "startedAtMs": s.startedAtMs, "endsAtMs": s.endsAtMs ?? NSNull(), "pausedAtMs": s.pausedAtMs ?? NSNull(),
                "pausedTotalMs": s.pausedTotalMs, "sound": s.sound, "vibrate": s.vibrate, "finishedAtMs": s.finishedAtMs ?? NSNull(),
                "remainingMs": s.remaining(now) ?? NSNull(), "elapsedMs": s.elapsed(now), "exactAlarm": true, "pendingActions": presses.count]
    }

    // MARK: What the student sees

    private func save(_ s: FocusState, press: String? = nil, at now: Int64 = 0, minutes: Int? = nil) -> FocusState {
        state = s
        apply()
        if let press { journal(FocusPress(action: press, atEpochMs: now, sessionId: s.sessionId, minutes: minutes)) }
        plugin?.send("focusState", status())
        return s
    }

    private func journal(_ press: FocusPress) {
        presses.append(press)
        plugin?.send("focusActions", ["count": presses.count], keep: true)
    }

    private func apply() {
        scheduleEnd()
        showActivity()
    }

    private func scheduleEnd() {
        let center = UNUserNotificationCenter.current(), s = state
        center.removePendingNotificationRequests(withIdentifiers: [endId])
        endTimer?.cancel()
        guard s.status == "running", let end = s.endsAtMs, end > Self.now else { return }
        // While the app is open the page is told at that moment too; when it is not, the notification does it.
        endTimer = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(max(0, end - Self.now) + 200))
            if !Task.isCancelled { self?.checkEnd() }
        }
        let content = UNMutableNotificationContent()
        content.title = labels["completeTitle"] ?? "Focus complete"
        let minutes = Double(end - s.startedAtMs - s.pausedTotalMs) / 60_000
        let time = Duration.seconds(max(60, minutes.rounded() * 60)).formatted(.units(allowed: [.hours, .minutes], width: .wide).locale(Locale(identifier: labels["locale"] ?? "en")))
        content.body = (labels["completeBody"] ?? "Time studied: {time}").replacingOccurrences(of: "{time}", with: time)
        if s.sound != "none" { content.sound = .default }
        content.threadIdentifier = "focus"
        content.userInfo = ["cap_extra": ["route": "/focus"]]
        let wait = max(1, Double(end - Self.now) / 1000)
        center.add(UNNotificationRequest(identifier: endId, content: content, trigger: UNTimeIntervalNotificationTrigger(timeInterval: wait, repeats: false)))
    }

    private func showActivity() {
        let s = state, words = labels, before = activityWork
        activityWork = Task {
            await before?.value // one change at a time, in order
            let running = Activity<FocusAttributes>.activities
            guard s.active else {
                for a in running { await a.end(nil, dismissalPolicy: .immediate) }
                return
            }
            let date = { (ms: Int64) in Date(timeIntervalSince1970: Double(ms) / 1000) }
            let keep = ["pause", "resume", "extend", "stop", "paused", "completeTitle", "focusTitle", "locale"]
            let content = ActivityContent(state: FocusAttributes.ContentState(
                start: date(s.startedAtMs + s.pausedTotalMs), end: s.endsAtMs.map(date), pausedAt: s.status == "paused" ? date(s.pausedAtMs ?? Self.now) : nil,
                course: s.course, labels: words.filter { keep.contains($0.key) }, rtl: words["locale"]?.hasPrefix("ar") == true
            ), staleDate: s.status == "running" ? s.endsAtMs.map(date) : nil)
            if let first = running.first(where: { $0.activityState == .active || $0.activityState == .stale }) {
                await first.update(content)
                for extra in running where extra.id != first.id { await extra.end(nil, dismissalPolicy: .immediate) }
            } else if ActivityAuthorizationInfo().areActivitiesEnabled {
                _ = try? Activity.request(attributes: FocusAttributes(), content: content)
            }
        }
    }
}

/// JS: web/src/native/focus.ts, the same plugin name and answers as on Android.
@objc(FocusServicePlugin)
final class FocusServicePlugin: CAPInstancePlugin, CAPBridgedPlugin {
    let identifier = "FocusServicePlugin"
    let jsName = "FocusService"
    let pluginMethods: [CAPPluginMethod] = ["start", "pause", "resume", "extend", "stop", "clear", "status", "takeActions", "peekActions", "ackActions", "configure", "exactAlarmStatus", "openExactAlarmSettings", "openNotificationSettings"].map { CAPPluginMethod(name: $0, returnType: CAPPluginReturnPromise) }

    override func load() { Task { @MainActor in FocusCenter.shared.attach(self) } }

    func send(_ event: String, _ data: [String: Any], keep: Bool = false) { notifyListeners(event, data: data, retainUntilConsumed: keep) }

    private func answer(_ call: CAPPluginCall, _ work: @escaping @MainActor (FocusCenter) -> Void) {
        Task { @MainActor in
            work(.shared)
            var status = FocusCenter.shared.status()
            let allowed = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            status["notificationsEnabled"] = allowed == .authorized || allowed == .provisional
            call.resolve(status)
        }
    }

    @objc func start(_ call: CAPPluginCall) {
        let time = { (key: String) in (call.options?[key] as? NSNumber)?.int64Value }
        let end = time("endsAtEpochMs"), paused = time("pausedAtEpochMs")
        if let end, end <= FocusCenter.now, paused == nil { return call.reject("endsAtEpochMs is in the past", "INVALID_END") }
        var s = FocusState()
        s.status = paused == nil ? "running" : "paused"
        s.sessionId = call.getString("sessionId")
        s.title = call.getString("title") ?? ""
        s.course = call.getString("course")
        s.startedAtMs = time("startedAtEpochMs") ?? FocusCenter.now
        s.endsAtMs = end
        s.pausedAtMs = paused
        s.pausedTotalMs = time("pausedTotalMs") ?? 0
        s.sound = call.getString("sound").flatMap { ["none", "chime", "bell"].contains($0) ? $0 : nil } ?? "chime"
        s.vibrate = call.getBool("vibrate") ?? true
        answer(call) { [s] in $0.start(s) }
    }

    @objc func pause(_ call: CAPPluginCall) { answer(call) { $0.pause() } }
    @objc func resume(_ call: CAPPluginCall) { answer(call) { $0.resume() } }
    @objc func stop(_ call: CAPPluginCall) { answer(call) { $0.stop() } }
    @objc func clear(_ call: CAPPluginCall) { answer(call) { $0.clear() } }
    @objc func status(_ call: CAPPluginCall) { answer(call) { $0.checkEnd() } }

    @objc func extend(_ call: CAPPluginCall) {
        let minutes = call.getInt("minutes") ?? 5
        guard (1...240).contains(minutes) else { return call.reject("minutes must be 1 to 240", "INVALID_MINUTES") }
        answer(call) { $0.extend(minutes) }
    }

    private func json(_ list: [FocusPress]) -> [[String: Any]] {
        list.map { ["action": $0.action, "atEpochMs": $0.atEpochMs, "sessionId": $0.sessionId ?? NSNull(), "minutes": $0.minutes ?? NSNull()] }
    }

    @objc func takeActions(_ call: CAPPluginCall) { Task { @MainActor in call.resolve(["actions": self.json(FocusCenter.shared.takePresses())]) } }
    @objc func peekActions(_ call: CAPPluginCall) { Task { @MainActor in call.resolve(["actions": self.json(FocusCenter.shared.presses)]) } }

    @objc func ackActions(_ call: CAPPluginCall) {
        let keys = Set((call.getArray("keys") ?? []).compactMap { $0 as? String })
        Task { @MainActor in call.resolve(["pendingActions": FocusCenter.shared.ack(keys)]) }
    }

    @objc func configure(_ call: CAPPluginCall) {
        let labels = (call.getObject("labels") ?? [:]).compactMapValues { $0 as? String }
        Task { @MainActor in FocusCenter.shared.configure(labels); call.resolve() }
    }

    @objc func exactAlarmStatus(_ call: CAPPluginCall) { call.resolve(["exact": true, "canRequest": false]) }
    @objc func openExactAlarmSettings(_ call: CAPPluginCall) { call.resolve(["exact": true]) }

    @objc func openNotificationSettings(_ call: CAPPluginCall) {
        DispatchQueue.main.async {
            if let url = URL(string: UIApplication.openNotificationSettingsURLString) { UIApplication.shared.open(url) }
            call.resolve()
        }
    }
}
