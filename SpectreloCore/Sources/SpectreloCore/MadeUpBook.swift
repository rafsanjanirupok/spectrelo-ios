import CoreGraphics
import CoreText
import Foundation

/// A book nobody wrote: for samples, pictures and tests. Never a page of a real one.
public enum MadeUpBook {
    /// The server's name for "may be kept".
    public static let keeps = "may_keep"
    static let chapters = ["The idea in short", "Worked examples", "Questions to try", "Answers explained"]
    private static let text = "This page is made up. It stands here to show how a book looks when it is open: the size of the letters, the space around them and the colour of the paper. A wave carries energy from one place to another, but the water itself only moves up and down. Count the tops that pass you in one second and you know the frequency. Measure from one top to the next and you know the wavelength. Multiply the two and you have the speed."

    /// What a search in it would find: every page has the same text.
    public static func hits(for words: String, pages: Int) -> BookHits {
        guard let r = text.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) else { return BookHits(data: [], total: 0, truncated: false) }
        let s = Snippet(before: "…" + text[..<r.lowerBound].suffix(40), match: String(text[r]), after: text[r.upperBound...].prefix(60) + "…")
        return BookHits(data: (1...max(1, min(pages, 30))).map { .init(page: $0, snippet: s) }, total: pages, truncated: pages > 30)
    }

    public static func pdf(title: String, pages: Int, password: String? = nil) -> Data {
        let out = NSMutableData(), size = CGRect(x: 0, y: 0, width: 420, height: 594)
        var box = size
        guard pages > 0, let c = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: &box, password.map { [kCGPDFContextUserPassword as String: $0, kCGPDFContextOwnerPassword as String: $0] as CFDictionary }) else { return Data() }
        func write(_ s: String, _ font: String, _ points: CGFloat, _ frame: CGRect, grey: CGFloat = 0.1) {
            let words = NSAttributedString(string: s, attributes: [NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, points, nil), NSAttributedString.Key(kCTForegroundColorAttributeName as String): CGColor(gray: grey, alpha: 1)])
            CTFrameDraw(CTFramesetterCreateFrame(CTFramesetterCreateWithAttributedString(words), CFRange(), CGPath(rect: frame, transform: nil), nil), c)
        }
        let each = max(1, pages / chapters.count)
        for n in 1...pages {
            c.beginPage(mediaBox: &box)
            let chapter = min((n - 1) / each, chapters.count - 1), isFirst = (n - 1) % each == 0 && (n - 1) / each < chapters.count
            write(title, "Inter-Medium", 10, CGRect(x: 40, y: 548, width: 340, height: 18), grey: 0.45)
            write(isFirst ? chapters[chapter] : "\(chapters[chapter]), part \((n - 1) % each + 1)", "Inter-Bold", isFirst ? 28 : 17, CGRect(x: 40, y: 468, width: 340, height: 66))
            c.setStrokeColor(CGColor(srgbRed: 0.36, green: 0.42, blue: 0.95, alpha: 1)); c.setLineWidth(2)
            for k in 0..<3 {
                let path = CGMutablePath(); let high = CGFloat(14 + 9 * ((n + k) % 4)), long = CGFloat(40 + 14 * ((n + k) % 3))
                for x in stride(from: CGFloat(0), through: 340, by: 4) { let p = CGPoint(x: 40 + x, y: 400 - CGFloat(k) * 12 + high * sin(x / long * .pi)); x == 0 ? path.move(to: p) : path.addLine(to: p) }
                c.addPath(path); c.strokePath()
            }
            write(text + "\n\n" + String(text.dropFirst(22)), "Inter-Regular", 13, CGRect(x: 40, y: 60, width: 340, height: 270))
            write("\(n)", "Inter-Medium", 11, CGRect(x: 40, y: 26, width: 340, height: 18), grey: 0.45)
            c.endPage()
        }
        let list = chapters.enumerated().filter { $0.offset * each < pages }.map { [kCGPDFOutlineTitle as String: $0.element, kCGPDFOutlineDestination as String: $0.offset * each + 1] as [String: Any] }
        c.setOutline([kCGPDFOutlineChildren as String: list])
        c.closePDF(); return out as Data
    }
}
extension CGContext { func setOutline(_ d: [String: Any]) { CGPDFContextSetOutline(self, d as CFDictionary) } }
