import CoreGraphics
import Foundation

/// A book's pages as pictures, drawn from a file that is read in pieces. One queue of its own does all of it: Apple's PDF
/// document is not made for two at a time, and reading waits for the network.
public final class BookPages: @unchecked Sendable {
    /// The colour of the paper. The page is recoloured as it is drawn, so nothing is laid over it while it moves.
    public enum Tone: String, CaseIterable, Sendable { case light, sepia, dark
        public var paper: UInt32 { switch self { case .light: 0xFFFFFF; case .sepia: 0xF6ECD6; case .dark: 0x111318 } }
    }
    public enum Trouble: Error, Equatable, Sendable { case file(Pieces.Trouble), unreadable, locked }
    public struct Entry: Equatable, Sendable {
        public let title: String, page: Int, depth: Int
        public init(title: String, page: Int, depth: Int = 0) { self.title = title; self.page = page; self.depth = depth }
    }

    private let pieces: Pieces, queue = DispatchQueue(label: "book-pages", qos: .userInitiated)
    // Only on the queue.
    private var document: CGPDFDocument?
    private var sizes: [Int: CGSize] = [:]
    private var password = ""

    public init(_ pieces: Pieces) { self.pieces = pieces }

    /// How many pages the file has. A file with a password asks for it; it is kept nowhere.
    public func open(password: String = "") async throws -> Int {
        do { try await pieces.warm() } catch let t as Pieces.Trouble { throw Trouble.file(t) }
        return try await work { self.password = password; return try self.whole { $0.numberOfPages } }
    }
    /// A page's size as it is read, turned pages turned.
    public func size(of page: Int) async throws -> CGSize { try await work { try self.whole { try self.size(page, $0) } } }
    /// The contents list inside the file, for a book the server has none for.
    public func contents() async throws -> [Entry] { try await work { try self.whole { Self.entries($0.outline as? [String: Any], depth: 0) } } }

    /// One page on white, so many points of the screen wide. `part` (0 to 1 on both sides, from the top) draws only that
    /// piece of the page, for a sharp picture when it is made larger. Nothing is drawn when the task was given up meanwhile.
    public func picture(_ page: Int, width: Int, part: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), tone: Tone = .light) async throws -> CGImage {
        let gone = Flag()
        return try await withTaskCancellationHandler {
            try await work {
                if gone.isUp { throw CancellationError() }
                return try self.whole { try self.draw(page, $0, width, part, tone) }
            }
        } onCancel: { gone.raise() }
    }

    // MARK: On the queue

    private final class Flag: @unchecked Sendable { private let lock = NSLock(); private var up = false; func raise() { lock.withLock { up = true } }; var isUp: Bool { lock.withLock { up } } }

    private func work<T: Sendable>(_ job: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { c in queue.async { c.resume(with: Result { try job() }) } }
    }

    /// Runs a job on the document. When a piece did not come, Apple's reader goes on with a hole in the page and remembers
    /// it: such a page is never shown, and the document is opened afresh the next time.
    private func whole<T>(_ job: (CGPDFDocument) throws -> T) throws -> T {
        let before = pieces.misses
        func check() throws { if pieces.misses != before { document = nil; throw Trouble.file(pieces.trouble ?? .offline) } }
        let d = try document ?? {
            let d = Self.make(pieces); try check()
            guard let d else { throw Trouble.unreadable }
            guard d.isUnlocked || d.unlockWithPassword("") || d.unlockWithPassword(password) else { throw Trouble.locked }
            guard d.numberOfPages > 0 else { throw Trouble.unreadable }
            document = d; return d
        }()
        let result = Result { try job(d) }
        try check(); return try result.get()
    }

    private static func make(_ p: Pieces) -> CGPDFDocument? {
        var calls = CGDataProviderDirectCallbacks(version: 0, getBytePointer: nil, releaseBytePointer: nil, getBytesAtPosition: { info, buffer, at, count in
            let d = Unmanaged<Pieces>.fromOpaque(info!).takeUnretainedValue().read(Int(at), count)
            d.withUnsafeBytes { if let from = $0.baseAddress { buffer.copyMemory(from: from, byteCount: $0.count) } }
            return d.count
        }, releaseInfo: { Unmanaged<Pieces>.fromOpaque($0!).release() })
        return CGDataProvider(directInfo: Unmanaged.passRetained(p).toOpaque(), size: off_t(p.length), callbacks: &calls).flatMap(CGPDFDocument.init)
    }

    private func size(_ n: Int, _ d: CGPDFDocument) throws -> CGSize {
        if let s = sizes[n] { return s }
        guard let p = d.page(at: n) else { throw Trouble.unreadable }
        let box = p.getBoxRect(.cropBox), turned = p.rotationAngle % 180 != 0
        guard box.width >= 1, box.height >= 1 else { throw Trouble.unreadable }
        let s = turned ? CGSize(width: box.height, height: box.width) : box.size
        sizes[n] = s; return s
    }

    private func draw(_ n: Int, _ d: CGPDFDocument, _ width: Int, _ part: CGRect, _ tone: Tone) throws -> CGImage {
        let size = try size(n, d), scale = CGFloat(max(1, min(width, 8192))) / size.width
        let w = Int((size.width * scale * part.width).rounded()), h = Int((size.height * scale * part.height).rounded())
        guard w > 0, h > 0, w * h <= 40_000_000, let page = d.page(at: n), let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { throw Trouble.unreadable }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        c.interpolationQuality = .high
        c.saveGState()
        c.translateBy(x: -part.minX * size.width * scale, y: -(1 - part.maxY) * size.height * scale)
        c.scaleBy(x: scale, y: scale)
        c.concatenate(page.getDrawingTransform(.cropBox, rect: CGRect(origin: .zero, size: size), rotate: 0, preserveAspectRatio: true))
        c.clip(to: page.getBoxRect(.cropBox))
        c.drawPDFPage(page)
        c.restoreGState()
        func wash(_ hex: UInt32, _ mode: CGBlendMode) {
            c.setBlendMode(mode); c.setFillColor(CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h))
        }
        switch tone {
        case .light: break
        case .sepia: wash(tone.paper, .multiply)
        case .dark:
            // Light and dark change places; a colour keeps its kind, as on the website: a blue line stays blue.
            let day = c.makeImage()
            wash(0xFFFFFF, .difference)
            if let day { c.setBlendMode(.hue); c.draw(day, in: CGRect(x: 0, y: 0, width: w, height: h)) }
            wash(0xDCDEE6, .multiply); wash(tone.paper, .screen)
        }
        guard let image = c.makeImage() else { throw Trouble.unreadable }
        return image
    }

    private static func entries(_ d: [String: Any]?, depth: Int) -> [Entry] {
        guard let d, depth < 6 else { return [] }
        var all: [Entry] = []
        if depth > 0, let t = (d[kCGPDFOutlineTitle as String] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty, let p = d[kCGPDFOutlineDestination as String] as? Int, p > 0 { all.append(Entry(title: t, page: p, depth: depth - 1)) }
        for child in d[kCGPDFOutlineChildren as String] as? [[String: Any]] ?? [] { all += entries(child, depth: depth + 1) }
        return all
    }
}
