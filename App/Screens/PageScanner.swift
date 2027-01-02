import PhotosUI
import SwiftUI
import VisionKit

/// Paper to pictures: Apple's own scanner, which finds the edges of a page. Not every device has it.
struct PageScanner: UIViewControllerRepresentable {
    let done: ([UIImage]) -> Void
    @Environment(\.dismiss) private var dismiss
    static var isHere: Bool { VNDocumentCameraViewController.isSupported }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController { let c = VNDocumentCameraViewController(); c.delegate = context.coordinator; return c }
    func updateUIViewController(_ c: VNDocumentCameraViewController, context: Context) { context.coordinator.scanner = self }
    func makeCoordinator() -> Hand { Hand(self) }
    final class Hand: NSObject, VNDocumentCameraViewControllerDelegate {
        var scanner: PageScanner
        init(_ s: PageScanner) { scanner = s }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) { let all = (0..<scan.pageCount).map { scan.imageOfPage(at: $0) }; scanner.dismiss(); scanner.done(all) }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { scanner.dismiss() }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError e: any Error) { scanner.dismiss() }
    }
}

enum Pages {
    /// As sharp as handwriting needs, and no larger.
    nonisolated static func fitted(_ i: UIImage, side: CGFloat = 2000) -> UIImage {
        let k = min(1, side / max(i.size.width * i.scale, i.size.height * i.scale, 1)), size = CGSize(width: (i.size.width * i.scale * k).rounded(), height: (i.size.height * i.scale * k).rounded())
        let f = UIGraphicsImageRendererFormat(); f.scale = 1; f.opaque = true
        return UIGraphicsImageRenderer(size: size, format: f).image { _ in UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size)); i.draw(in: CGRect(origin: .zero, size: size)) }
    }
    /// One PDF, a page for each picture. Drawn anew, so a photo's place and time do not go along.
    @concurrent static func pdf(_ all: [UIImage], to url: URL) async throws {
        let r = UIGraphicsPDFRenderer(bounds: CGRect(x: 0, y: 0, width: 595, height: 842))
        try r.writePDF(to: url) { c in
            for i in all { autoreleasepool {
                guard let d = fitted(i).jpegData(compressionQuality: 0.72), let small = UIImage(data: d) else { return }
                let page = CGRect(x: 0, y: 0, width: 595, height: 595 * small.size.height / max(1, small.size.width))
                c.beginPage(withBounds: page, pageInfo: [:]); small.draw(in: page)
            } }
        }
    }
    @concurrent static func jpegs(_ all: [UIImage]) async -> [Data] { all.compactMap { i in autoreleasepool { fitted(i).jpegData(compressionQuality: 0.72) } } }
    /// A lesson's picture: at most 1280 points wide and 600 KB, whatever the photo was.
    @concurrent static func lessonPicture(_ i: UIImage) async -> Data? {
        let part = min(1, 1280 / max(1, i.size.width * i.scale)), size = CGSize(width: (i.size.width * i.scale * part).rounded(), height: (i.size.height * i.scale * part).rounded())
        let format = UIGraphicsImageRendererFormat(); format.scale = 1; format.opaque = true
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in i.draw(in: CGRect(origin: .zero, size: size)) }
        for q in [0.82, 0.65, 0.45, 0.25] { if let d = small.jpegData(compressionQuality: q), d.count <= 600 * 1024 { return d } }
        return nil
    }
    static func pictures(_ items: [PhotosPickerItem]) async -> [UIImage] {
        var all: [UIImage] = []
        for i in items { if let d = try? await i.loadTransferable(type: Data.self), let p = UIImage(data: d) { all.append(p) } }
        return all
    }
}
