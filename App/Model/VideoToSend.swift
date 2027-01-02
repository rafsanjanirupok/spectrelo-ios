import AVFoundation
import PhotosUI
import SpectreloCore
import SwiftUI

/// A video chosen for a lesson: made ready for every device, with its length and a picture, and how far it has gone up.
@Observable final class VideoToSend {
    enum Step: Equatable { case none, reading, shrinking(Double), ready, failed }
    private(set) var step = Step.none
    private(set) var why: LocalizedStringResource = "This video cannot be used. Choose another one."
    private(set) var file: URL?
    private(set) var seconds: Int?
    private(set) var frame: Data?
    private(set) var size = 0
    /// While it goes up, and after it stopped on the way.
    var share: Double?
    /// It is there. What came after may still have to be tried again.
    var isSent = false
    @ObservationIgnored private var going: Task<Void, Never>?
    @ObservationIgnored private var round = 0

    var isBusy: Bool { switch step { case .reading, .shrinking: true; default: false } }

    func take(_ item: PhotosPickerItem, most: Int) { start(most) { try await item.loadTransferable(type: PickedFilm.self)?.url } }
    func take(_ url: URL, most: Int) { start(most) { try await PickedFilm.keep(url) } }
    /// For the pictures and the tests.
    func takeMadeUp(most: Int) { start(most) { let u = PickedFilm.place("mp4"); try await MadeUpFilm.mp4(seconds: 4, hue: 1).write(to: u); return u } }
    func clear() {
        round += 1; going?.cancel(); going = nil
        if let file { try? FileManager.default.removeItem(at: file) }
        file = nil; seconds = nil; frame = nil; size = 0; share = nil; isSent = false; step = .none
    }

    private func start(_ most: Int, _ get: @escaping () async throws -> URL?) {
        clear(); let me = round; step = .reading
        going = Task {
            do {
                guard let raw = try await get() else { throw Refused.unusable }
                guard me == round else { try? FileManager.default.removeItem(at: raw); return }
                let made = try await ready(raw, most: most, me); if made != raw { try? FileManager.default.removeItem(at: raw) }
                guard me == round else { try? FileManager.default.removeItem(at: made); return }
                await look(at: made); guard me == round else { try? FileManager.default.removeItem(at: made); return }
                file = made; size = Self.size(made); withAnimation(Motion.settle) { step = .ready }
            } catch {
                guard me == round else { return }
                why = error as? Refused == .tooLarge ? "This video is too long to fit. Make it shorter, or add it in parts." : "This video cannot be used. Choose another one."
                withAnimation(Motion.quick) { step = .failed }
            }
        }
    }
    private enum Refused: Error { case unusable, tooLarge }
    private static func size(_ u: URL) -> Int { (try? FileManager.default.attributesOfItem(atPath: u.path())[.size] as? Int) ?? 0 }

    /// A phone films in a form that some computers cannot play. Only a video that every browser plays goes up as it is.
    private func ready(_ raw: URL, most: Int, _ me: Int) async throws -> URL {
        let ending = raw.pathExtension.lowercased()
        if ending == "webm" { guard Self.size(raw) <= most else { throw Refused.tooLarge }; return raw }
        let asset = AVURLAsset(url: raw)
        guard let track = try await asset.loadTracks(withMediaType: .video).first else { throw Refused.unusable }
        let isPlain = try await track.load(.formatDescriptions).allSatisfy { $0.mediaSubType == .h264 }
        if isPlain, Self.size(raw) <= most {
            if ending == "mp4" { return raw }
            if let u = try? await export(asset, AVAssetExportPresetPassthrough, me), Self.size(u) <= most { return u }
        }
        for quality in [AVAssetExportPreset1920x1080, AVAssetExportPreset1280x720, AVAssetExportPreset960x540, AVAssetExportPreset640x480] {
            try Task.checkCancellation()
            guard let s = AVAssetExportSession(asset: asset, presetName: quality) else { continue }
            s.outputFileType = .mp4
            if let guess = try? await s.estimatedOutputFileLengthInBytes, guess > Int64(most) { continue }
            let u = try await export(asset, quality, me); if Self.size(u) <= most { return u }
            try? FileManager.default.removeItem(at: u)
        }
        throw Refused.tooLarge
    }
    private func export(_ asset: AVURLAsset, _ quality: String, _ me: Int) async throws -> URL {
        guard let s = AVAssetExportSession(asset: asset, presetName: quality) else { throw Refused.unusable }
        s.shouldOptimizeForNetworkUse = true
        let out = PickedFilm.place("mp4"), states = s.states(updateInterval: 0.3)
        let watch = Task { for await state in states { if case .exporting(let p) = state, me == round { step = .shrinking(p.fractionCompleted) } } }
        defer { watch.cancel() }
        do { try await s.export(to: out, as: .mp4) } catch { try? FileManager.default.removeItem(at: out); throw error }
        return out
    }
    /// Its length, and a picture from a little after the start, where there is more to see than a black frame.
    private func look(at u: URL) async {
        let asset = AVURLAsset(url: u)
        guard let d = try? await asset.load(.duration), d.isNumeric, d.seconds >= 1 else { return }
        seconds = Int(d.seconds.rounded())
        let g = AVAssetImageGenerator(asset: asset); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1280, height: 1280)
        if let i = try? await g.image(at: CMTime(seconds: d.seconds / 10, preferredTimescale: 600)).image { frame = await Pages.lessonPicture(UIImage(cgImage: i)) }
    }
}

/// A copy of one's own: the place it was chosen from closes again.
nonisolated struct PickedFilm: Transferable, Sendable {
    let url: URL
    static var transferRepresentation: some TransferRepresentation { FileRepresentation(importedContentType: .movie) { PickedFilm(url: try copy($0.file)) } }
    static func place(_ ending: String) -> URL { URL.temporaryDirectory.appending(path: "film-\(UUID().uuidString).\(ending)") }
    static func copy(_ u: URL) throws -> URL { let to = place(u.pathExtension.lowercased()); try FileManager.default.copyItem(at: u, to: to); return to }
    @concurrent static func keep(_ u: URL) async throws -> URL {
        let has = u.startAccessingSecurityScopedResource(); defer { if has { u.stopAccessingSecurityScopedResource() } }
        return try copy(u)
    }
}
