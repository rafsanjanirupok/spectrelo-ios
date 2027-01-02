@preconcurrency import AVFoundation

/// Hands a course's own video to Apple's player. The player asks for bytes, and they are fetched with the student's sign-in,
/// a stretch at a time; an address that runs out is renewed underneath, so the video never stops for it.
public final class VideoLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    /// Films in this wrapping (WebM) are not played by Apple's player.
    public static func canPlay(_ head: Data) -> Bool { Array(head.prefix(4)) != [0x1A, 0x45, 0xDF, 0xA3] }

    /// The player keeps this only weakly: whoever plays the video holds on to the loader.
    public let asset: AVURLAsset
    /// Why the last bytes did not come.
    public var trouble: Pieces.Trouble? { pieces.trouble }
    private let pieces: Pieces, queue = DispatchQueue(label: "video-bytes", qos: .userInitiated)
    private var running: [ObjectIdentifier: Task<Void, Never>] = [:] // only on the queue
    private struct Held: @unchecked Sendable { let r: AVAssetResourceLoadingRequest }

    private let type: AVFileType
    public init(_ pieces: Pieces, type: AVFileType = .mp4) {
        self.pieces = pieces; self.type = type; asset = AVURLAsset(url: URL(string: "spectrelo-video://lesson/film.mp4")!)
        super.init()
        asset.resourceLoader.setDelegate(self, queue: queue)
    }

    public func resourceLoader(_ l: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource r: AVAssetResourceLoadingRequest) -> Bool {
        if let i = r.contentInformationRequest { i.contentType = type.rawValue; i.contentLength = Int64(pieces.length); i.isByteRangeAccessSupported = true }
        guard let d = r.dataRequest else { r.finishLoading(); return true }
        let held = Held(r: r), id = ObjectIdentifier(r)
        var at = Int(d.requestedOffset), much = 2 * Pieces.size
        let end = d.requestsAllDataToEndOfResource ? pieces.length : min(pieces.length, at + d.requestedLength)
        running[id] = Task { [pieces, queue, weak self] in
            var trouble: (any Error)?
            do {
                while at < end {
                    let some = try await pieces.bytes(at, min(much, end - at)); try Task.checkCancellation()
                    queue.sync { if !held.r.isCancelled { held.r.dataRequest?.respond(with: some) } }
                    at += some.count; much = min(much * 2, 8 * Pieces.size) // a small first bite, so the picture comes soon
                }
            } catch { trouble = error }
            let why = trouble
            queue.async {
                if !held.r.isCancelled, !held.r.isFinished { if let why { held.r.finishLoading(with: why) } else { held.r.finishLoading() } }
                self?.running[id] = nil
            }
        }
        return true
    }
    public func resourceLoader(_ l: AVAssetResourceLoader, didCancel r: AVAssetResourceLoadingRequest) { running.removeValue(forKey: ObjectIdentifier(r))?.cancel() }
}
