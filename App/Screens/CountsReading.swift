import SpectreloCore
import SwiftUI
import UIKit.UIGestureRecognizerSubclass

extension EnvironmentValues {
    /// The book was opened beside the study timer, which already counts these minutes.
    @Entry var isBesideTimer = false
}

extension View {
    /// Counts the time a file of the student's own is really read. `place`: turning a page counts as a touch, also with VoiceOver.
    func countsReading(_ book: Book, isReady: Bool, place: AnyHashable) -> some View { modifier(CountsReading(book: book, isReady: isReady, place: place)) }
}

private struct CountsReading: ViewModifier {
    let book: Book, isReady: Bool, place: AnyHashable
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var phase
    @Environment(\.isBesideTimer) private var isBesideTimer
    @State private var time: ReadingTime?
    private var file: String? { isReady && !isBesideTimer ? book.own?.id : nil }

    func body(content: Content) -> some View {
        content
            .background { Touches { time?.touch() }.accessibilityHidden(true) }
            .task(id: file) {
                guard let file else { return }
                let files = model.files, t = time ?? ReadingTime(file: file) { files.tell($0) }
                time = t; if phase != .active { t.seen(false) }
                var n = 0
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(1)); guard !Task.isCancelled else { return }
                    t.tick(); n += 1; if n % ReadingTime.pace == 0 { t.say() }
                }
            }
            .onChange(of: place) { time?.touch() }
            .onChange(of: phase) { time?.seen(phase == .active) }
            .onDisappear { time?.leave(); time = nil }
    }
}

/// Sees every touch in the window, also in a sheet over the book and in the web view of an EPUB, and takes none of them.
private struct Touches: UIViewRepresentable {
    let touched: () -> Void
    func makeUIView(context: Context) -> Watch {
        let v = Watch(), f = v.finger; v.isUserInteractionEnabled = false
        f.touched = touched; f.cancelsTouchesInView = false; f.delaysTouchesEnded = false; f.delegate = f; return v
    }
    func updateUIView(_ v: Watch, context: Context) { v.finger.touched = touched }
    static func dismantleUIView(_ v: Watch, coordinator: ()) { v.finger.view?.removeGestureRecognizer(v.finger) }

    final class Watch: UIView {
        let finger = Finger(target: nil, action: nil)
        override func didMoveToWindow() {
            super.didMoveToWindow()
            finger.view?.removeGestureRecognizer(finger); window?.addGestureRecognizer(finger)
        }
    }
    /// Never recognises anything, so every other gesture goes on as before.
    final class Finger: UIGestureRecognizer, UIGestureRecognizerDelegate {
        var touched: () -> Void = {}
        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) { touched(); state = .failed }
        override func canPrevent(_ other: UIGestureRecognizer) -> Bool { false }
        override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }
}
