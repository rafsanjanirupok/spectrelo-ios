import AVKit
import QuickLook
import SpectreloCore
import SwiftUI

/// Opens the files of a class, a course or a lesson: a PDF in the reader, a picture on its own page, a video or a recording in
/// the player. Any other kind opens only where files may be saved, for the system's own page offers to share what it shows.
@Observable
final class FileOpener {
    struct Film: Identifiable { let id = UUID(); let player: AVPlayer, loader: VideoLoader, title: String, isSound: Bool }
    struct Copy: Identifiable { let id = UUID(); let url: URL }
    var paper: Book?
    var picture: ClassPicture?
    var film: Film?
    var copy: Copy?
    var look: URL?
    var say = Say()
    private(set) var busy: String?
    typealias Door = () async throws -> (API, String)

    func open(_ f: Lesson.File, in place: String, subject: Subject, door: @escaping Door) {
        work(f.id) { [self] in
            let (api, token) = try await door(), o = try await api.open(file: f.id, of: place, token: token)
            switch o.kind {
            case "pdf": paper = Book(o, course: place, subject: subject)
            case "image":
                if let i = await UIImage(data: try await api.bytes(of: o, token: token))?.byPreparingForDisplay() { picture = .init(image: i) } else { say("This file cannot be shown on an iPhone.") }
            case "video", "audio":
                let p = try api.pieces(of: o, course: place, token: token), sound = o.kind == "audio"
                guard let t = Self.type(o.mime, sound), sound ? true : VideoLoader.canPlay(try await p.bytes(0, 16)) else { say(o.maySave ? "An iPhone cannot play this kind of file. Save it to open it elsewhere." : "An iPhone cannot play this kind of file. It opens on a computer."); return }
                let l = VideoLoader(p, type: t); film = Film(player: AVPlayer(playerItem: AVPlayerItem(asset: l.asset)), loader: l, title: o.title, isSound: sound)
            default:
                guard o.maySave else { say("This kind of file cannot be shown in the app, and the tutor has not allowed saving files in this course."); return }
                let u = try await api.copy(of: o, token: token)
                if QLPreviewController.canPreview(u as NSURL) { look = u } else { copy = Copy(url: u) }
            }
        }
    }
    /// The server decides again whether a copy may be kept.
    func save(_ f: Lesson.File, in place: String, door: @escaping Door) {
        work(f.id) { [self] in
            let (api, token) = try await door(), o = try await api.open(file: f.id, of: place, token: token)
            guard o.maySave else { say("The tutor has not allowed saving files in this course."); return }
            copy = Copy(url: try await api.copy(of: o, token: token))
        }
    }
    func save(film l: Lesson, in place: String, door: @escaping Door) { work(l.id) { [self] in let (api, token) = try await door(); copy = Copy(url: try await api.copy(ofLesson: l, course: place, token: token)) } }

    private func work(_ id: String, _ job: @escaping () async throws -> Void) {
        guard busy == nil else { return }
        busy = id; Task { do { try await job() } catch { say(error) }; busy = nil }
    }
    private static func type(_ mime: String, _ isSound: Bool) -> AVFileType? {
        switch mime.lowercased().split(separator: ";").first.map(String.init) ?? "" {
        case "audio/mpeg", "audio/mp3": .mp3
        case "audio/mp4", "audio/x-m4a", "audio/m4a", "audio/aac": .m4a
        case "audio/wav", "audio/x-wav", "audio/wave": .wav
        case "video/quicktime": .mov
        case let m where m.contains("webm") || m.contains("ogg"): nil
        default: isSound ? .m4a : .mp4
        }
    }
}

extension View {
    /// Everything a file can open, over this page.
    func opens(_ o: FileOpener, in space: Namespace.ID) -> some View {
        @Bindable var o = o
        return reader($o.paper, in: space)
            .fullScreenCover(item: $o.picture) { ClassPictureView(image: $0.image) }
            .fullScreenCover(item: $o.film) { FilePlayer(film: $0) }
            .sheet(item: $o.copy) { SystemShare(url: $0.url).presentationDetents([.medium, .large]) }
            .quickLookPreview($o.look)
            .says(o.say)
    }
}

/// A video or a recording among the files.
private struct FilePlayer: View {
    let film: FileOpener.Film
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            VideoPlayer(player: film.player) { if film.isSound { VStack(spacing: Space.m) { Image(systemName: "waveform").font(.largeTitle); Text(verbatim: film.title).type(.heading).multilineTextAlignment(.center) }.foregroundStyle(.white).padding(Space.l).allowsHitTesting(false) } }.ignoresSafeArea()
        }
        .overlay(alignment: .topTrailing) { Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: Size.tap, height: Size.tap).contentShape(.circle).glassEffect(.regular.interactive(), in: .circle) }.foregroundStyle(.white).padding(Space.l).accessibilityLabel(Text("Close")).accessibilityIdentifier("close-film") }
        .onAppear { try? AVAudioSession.sharedInstance().setCategory(.playback); film.player.play() }
        .onDisappear { film.player.pause(); film.player.replaceCurrentItem(with: nil) }
    }
}

private struct SystemShare: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// One file or link as a row. Tapping opens it; where the tutor allows it, a second button keeps a copy.
struct FileRow<More: View>: View {
    let file: Lesson.File, opener: FileOpener, space: Namespace.ID, maySave: Bool
    var by: String?
    var isWaiting = false
    let open: () -> Void, save: () -> Void
    @ViewBuilder let more: More
    @Environment(\.openURL) private var openURL
    private var symbol: String { file.isLink ? "arrow.up.forward.square" : file.mime.hasPrefix("image/") ? "photo" : file.mime.hasPrefix("video/") ? "play.rectangle" : file.mime.hasPrefix("audio/") ? "waveform" : "doc.text" }
    var body: some View {
        HStack(spacing: 0) {
            Button { if file.isLink { if let u = file.link { openURL(u) } } else { open() } } label: {
                HStack(spacing: Space.m) {
                    Image(systemName: symbol).font(.title3).foregroundStyle(Color.brand).frame(width: 32).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 0) {
                        Text(verbatim: file.title).type(.headline).foregroundStyle(Color.ink)
                        Group {
                            if file.isLink { LeavesFor(file.host) } else { Text(Int64(file.size), format: .byteCount(style: .file)) }
                            if let by { Text("Shared by \(Text(verbatim: by.alone))") }
                            if isWaiting { Text("Only you see it until your class rep lets it through.").foregroundStyle(Color.brand) }
                            if let n = file.note { Text(verbatim: n) }
                        }
                        .type(.detail).foregroundStyle(Color.muted)
                    }
                    .multilineTextAlignment(.leading)
                    Spacer(minLength: 0)
                    if opener.busy == file.id { ProgressView() }
                }
                .contentShape(.rect).accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain).disabled(file.isLink ? file.link == nil : opener.busy != nil).matchedTransitionSource(id: "paper-\(file.id)", in: space).accessibilityIdentifier("file-\(file.id)")
            if maySave, !file.isLink {
                Button(action: save) { Image(systemName: "square.and.arrow.down").foregroundStyle(Color.brand).frame(width: Size.tap, height: Size.tap).contentShape(.rect) }
                    .buttonStyle(.plain).disabled(opener.busy != nil).accessibilityLabel(Text("Save a copy: \(Text(verbatim: file.title.alone))")).accessibilityIdentifier("save-\(file.id)")
            }
            more
        }
        .padding(.leading, Space.l).padding(.trailing, Space.xs).padding(.vertical, Space.s).frame(minHeight: Size.row)
    }
}
