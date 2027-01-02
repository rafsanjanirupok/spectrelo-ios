import SwiftUI

/// How long the start took and how evenly the pictures come while a page is scrolled. Runs only in trial builds
/// ("SpectreloTrial" in Info.plist; it goes with the build that replaces the older app) and stays on the phone: the last line of Settings shows it.
@Observable
final class Pace: NSObject {
    struct Run: Equatable {
        var worst = 0.0, late = 0, count = 0
        mutating func add(_ gap: Double) { count += 1; worst = max(worst, gap); if gap > 0.034 { late += 1 } } // two pictures of a 60 Hz screen missed
    }
    static let shared = Pace(), isTrial = Bundle.main.object(forInfoDictionaryKey: "SpectreloTrial") as? Bool ?? false
    /// Milliseconds from the birth of the process, and from the app's own first line, to the first page.
    private(set) var launch = 0
    private(set) var own = 0
    private(set) var runs: [String: Run] = [:]
    /// The phone may begin a process long before it is opened; the first number then says nothing.
    @ObservationIgnored private let warmed = ProcessInfo.processInfo.environment["ActivePrewarm"] == "1"
    @ObservationIgnored private let began = Date.now
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last = 0.0
    @ObservationIgnored private var run = Run()

    func arrived() {
        guard own == 0 else { return }
        own = Int(Date.now.timeIntervalSince(began) * 1000)
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard !warmed, sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return }
        let born = info.kp_proc.p_un.__p_starttime
        launch = Int((Date.now.timeIntervalSince1970 - Double(born.tv_sec) - Double(born.tv_usec) / 1e6) * 1000)
    }
    /// A test measures several swipes as one; a page at rest between them must not end that.
    @ObservationIgnored var isHeld = false
    func start() {
        guard link == nil else { return }
        last = 0; run = Run()
        link = CADisplayLink(target: self, selector: #selector(tick)); link?.add(to: .main, forMode: .common)
    }
    @discardableResult func stop(_ page: String) -> Run {
        guard let link else { return run }
        link.invalidate(); self.link = nil
        var all = runs[page] ?? Run(); all.worst = max(all.worst, run.worst); all.late += run.late; all.count += run.count
        if run.count > 0 { runs[page] = all }
        return run
    }
    @objc private func tick(_ l: CADisplayLink) { if last > 0 { run.add(l.timestamp - last) }; last = l.timestamp }

    var line: String {
        let start = "Start \(own) ms" + (launch > 0 ? " (\(launch) with the system's part)" : "")
        return ([start] + runs.sorted { $0.key < $1.key }.map { "\($0.key): longest pause \(Int($0.value.worst * 1000)) ms, \($0.value.late) of \($0.value.count) late" }).joined(separator: "\n")
    }
}

/// Measures while a finger or its swing moves the page.
struct Paced: ViewModifier {
    let page: String
    func body(content: Content) -> some View {
        if Pace.isTrial {
            content.onScrollPhaseChange { _, now in if Pace.shared.isHeld { return }; if now == .idle { Pace.shared.stop(page) } else { Pace.shared.start() } }
                .onDisappear { Pace.shared.stop(page) }
        } else { content }
    }
}

#if DEBUG
/// For the tests, with -pace: one press begins, the next ends and says the numbers.
struct PaceButton: View {
    @State private var words = "-"
    var body: some View {
        if ProcessInfo.processInfo.arguments.contains("-pace") {
            Button {
                if words == "on" { Pace.shared.isHeld = false; let r = Pace.shared.stop("Test"); words = "\(Pace.shared.launch) \(Pace.shared.own) \(Int(r.worst * 1000)) \(r.late) \(r.count)" } else { Pace.shared.stop("Test"); Pace.shared.isHeld = true; Pace.shared.start(); words = "on" }
            } label: { Color.gray.opacity(0.03).frame(width: 44, height: 44) }.accessibilityLabel(Text(verbatim: words)).accessibilityIdentifier("pace")
        }
    }
}
#endif
