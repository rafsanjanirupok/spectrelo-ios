import AVKit
import SpectreloCore
import SwiftUI

/// Apple's own player for a course's own video: ten seconds back and on, speed, full screen, the small window, AirPlay and the
/// buttons of the Lock Screen, all as the phone's owner knows them.
struct LessonFilm: UIViewControllerRepresentable {
    let desk: LessonDesk, player: AVPlayer
    /// The student's name and email, where the server asks for them: under the player's buttons, also in full screen.
    var mark: FilmMark?

    final class Keeper: NSObject, AVPlayerViewControllerDelegate {
        let desk: LessonDesk
        init(_ d: LessonDesk) { desk = d }
        /// Kept while it is the small window, also after the page is gone.
        var held: AVPlayerViewController?
        func playerViewControllerWillStartPictureInPicture(_ c: AVPlayerViewController) { held = c; desk.courses.small = desk; desk.keeper = self }
        func playerViewControllerDidStopPictureInPicture(_ c: AVPlayerViewController) {
            held = nil; desk.keeper = nil
            if desk.courses.small === desk { desk.courses.small = nil; if !desk.isSeen { desk.stop() } }
        }
        func playerViewController(_ c: AVPlayerViewController, restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
            if !desk.isSeen { desk.isSeen = true; desk.courses.wanted = desk.place }
            Task { try? await Task.sleep(for: .milliseconds(400)); done(true) }
        }
    }
    func makeCoordinator() -> Keeper { desk.keeper as? Keeper ?? Keeper(desk) }

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback) // heard also when the phone is on silent, as every video
        let c = AVPlayerViewController()
        c.player = player; c.delegate = context.coordinator
        c.allowsPictureInPicturePlayback = true; c.canStartPictureInPictureAutomaticallyFromInline = true; c.exitsFullScreenWhenPlaybackEnds = true
        c.speeds = [0.5, 0.75, 1, 1.25, 1.5, 1.75, 2].map { AVPlaybackSpeed(rate: $0, localizedName: Double($0).formatted() + "×") }
        c.view.backgroundColor = .black; c.view.accessibilityIdentifier = "film"
        write(on: c)
        return c
    }
    func updateUIViewController(_ c: AVPlayerViewController, context: Context) { if c.player !== player { c.player = player }; write(on: c) }
    private func write(on c: AVPlayerViewController) {
        guard let over = c.contentOverlayView else { return }
        if mark == nil { over.subviews.forEach { $0.removeFromSuperview() } }
        guard let mark, over.subviews.isEmpty else { return }
        let v = UIHostingConfiguration { mark }.margins(.all, 0).makeContentView()
        v.backgroundColor = .clear; v.isUserInteractionEnabled = false; v.frame = over.bounds; v.autoresizingMask = [.flexibleWidth, .flexibleHeight]; over.addSubview(v)
    }
}

/// The picture on a row or a card: the video's own, its length, and how much of it was seen.
struct LessonPicture: View {
    let lesson: Lesson, subject: Subject, width: CGFloat?
    @Environment(AppModel.self) private var model
    @State private var image: UIImage?
    var body: some View {
        ZStack {
            Rectangle().fill(subject.light)
            if let image { Image(uiImage: image).resizable().scaledToFill() } else { Image(systemName: lesson.video == .none ? "text.alignleft" : "play.fill").font(.title3).foregroundStyle(Color.night) }
        }
        .aspectRatio(16 / 9, contentMode: .fit).frame(width: width)
        .overlay(alignment: .bottomTrailing) {
            if let s = lesson.seconds, s > 0 { Text(clock: s).type(.caption, digits: true).foregroundStyle(.white).padding(.horizontal, Space.xs).background(Color.night.opacity(0.86), in: .rect(cornerRadius: Space.xs)).padding(Space.xs).dynamicTypeSize(...DynamicTypeSize.large) }
        }
        .overlay(alignment: .bottomLeading) {
            if let p = lesson.percent, p > 0, !lesson.isDone { GeometryReader { b in Rectangle().fill(Color.brand).frame(width: b.size.width * Double(p) / 100, height: 4).frame(maxHeight: .infinity, alignment: .bottom) } }
        }
        .clipShape(.rect(cornerRadius: Space.s)).accessibilityHidden(true)
        .task(id: lesson.picture) { let i = await model.courses.picture(lesson); withAnimation(.easeOut(duration: 0.2)) { image = i } }
    }
}
