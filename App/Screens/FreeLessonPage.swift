import AVKit
import SpectreloCore
import SwiftUI

/// On a course's page in the shop: a lesson to watch before enrolling.
struct FreeLessonDoor: View {
    let product: Product, lesson: ProductDetails.Lesson
    @State private var opens = false
    var body: some View {
        Button { opens = true } label: {
            LinkRow(symbol: lesson.video == true ? "play.fill" : "text.alignleft", subject: Subject(written: product.title), title: TypeStyle.own(lesson.title)) {
                if let s = lesson.seconds { Text("Free lesson, \(max(1, s / 60)) min") } else { Text("Free lesson") }
            }
        }
        .buttonStyle(PressStyle()).accessibilityIdentifier("free-\(lesson.id)")
        .sheet(isPresented: $opens) { FreeLessonPage(product: product, id: lesson.id, title: lesson.title) }
    }
}

private struct FreeLessonPage: View {
    let product: Product, id: String, title: String
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var lesson: FreeLesson?
    @State private var player: AVPlayer?
    @State private var tube: YouTubeFilm?
    @State private var trouble: SignInTrouble?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.m) {
                    if let l = lesson {
                        film(l)
                        Text(verbatim: l.title).type(.title).foregroundStyle(Color.ink).accessibilityAddTraits(.isHeader)
                        if let b = l.body { Text(verbatim: b).type(.body).foregroundStyle(Color.ink).textSelection(.enabled).accessibilityIdentifier("free-words") }
                        Text("This lesson is free. The closed lessons open when you enroll.").type(.detail).foregroundStyle(Color.muted)
                    } else if let trouble { TroubleCard(trouble: trouble) { Task { await load() } } } else { ProgressView().frame(maxWidth: .infinity, minHeight: 240) }
                }
                .page()
            }
            .background(Color.paper).softEdges().navigationTitle(Text("Free lesson")).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Close", systemImage: "xmark", role: .close) { dismiss() } } }
        }
        .tint(.brand).task { await load() }.onDisappear { player?.pause(); if let tube, !tube.isFull { tube.close(); self.tube = nil } }
    }
    @ViewBuilder private func film(_ l: FreeLesson) -> some View {
        if let tube { YouTubeStage(film: tube, picture: nil) { EmptyView() }.clipShape(.rect(cornerRadius: Size.inner)) }
        else if case .theirs(let h, let u) = l.video { TheirPlayer(host: h, url: u, title: l.title, start: 0) { _, _, _, _ in }.aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: Size.inner)) }
        else if let player { VideoPlayer(player: player).aspectRatio(16 / 9, contentMode: .fit).clipShape(.rect(cornerRadius: Size.inner)) }
        else if l.video == .unknown { Text("This video cannot be played in the app yet.").type(.body).foregroundStyle(Color.ink).card() }
    }
    private func load() async {
        trouble = nil
        do {
            let l = try await model.shop.free(id, of: product.id); lesson = l
            if tube == nil, YouTubeFilm.isClean, case .theirs(.youtube, let u) = l.video { tube = YouTubeFilm(u, title: l.title, from: 0) }
            if let u = l.film { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback); player = AVPlayer(url: u) }
        } catch { trouble = SignInTrouble(error, google: false) }
    }
}
