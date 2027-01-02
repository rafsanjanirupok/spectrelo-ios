import SwiftUI

/// One page, as large as fits, made larger with two fingers or two taps. Apple's scroll view does the work; at its own size it
/// lets the finger through to the pages around it.
struct PageZoom: UIViewRepresentable {
    let image: UIImage?, shape: CGFloat
    /// Where on the screen's width the tap was, 0 to 1 from the left.
    let tapped: (CGFloat) -> Void
    /// A sharp piece of the page: the whole page's width in pixels, and which part (0 to 1).
    let sharp: (Int, CGRect) async -> UIImage?
    var paint: [PagePaint] = []
    /// What marking needs; nil where a page cannot be marked.
    var marking: PageMarking?

    func makeUIView(context: Context) -> PageScroll { PageScroll() }
    func updateUIView(_ v: PageScroll, context: Context) {
        v.tapped = tapped; v.sharp = sharp; v.shape = shape; v.marking = marking; v.paint = paint
        if v.picture.image !== image { v.picture.image = image; v.dropSharp(); v.sharpen(); v.colour() }
    }
}

/// Colour over a piece of a page, 0 to 1 from the top left.
struct PagePaint: Equatable { let place: CGRect, colour: UIColor }
/// One finger marks: at once when it is on, else after resting on the page.
struct PageMarking {
    let isOn: Bool
    /// From where the finger came down to where it is.
    let dragged: (CGPoint, CGPoint) -> Void
    /// A tap; true when there was a mark under it.
    let touched: (CGPoint) -> Bool
}

final class PageScroll: UIScrollView, UIScrollViewDelegate {
    let picture = UIImageView()
    var tapped: (CGFloat) -> Void = { _ in }
    var sharp: (Int, CGRect) async -> UIImage? = { _, _ in nil }
    var shape: CGFloat = 1.414 { didSet { if shape != oldValue { fitted = .zero; setNeedsLayout() } } }
    var marking: PageMarking? { didSet {
        let isOn = marking?.isOn == true
        pen.isEnabled = isOn; rest.isEnabled = marking != nil && !isOn || rest.state == .began || rest.state == .changed
        panGestureRecognizer.minimumNumberOfTouches = isOn ? 2 : 1 // two fingers still move an enlarged page
    } }
    var paint: [PagePaint] = [] { didSet { if paint != oldValue { colour() } } }
    private let holder = UIView(), piece = UIImageView(), over = UIView()
    private let pen = UIPanGestureRecognizer(), rest = UILongPressGestureRecognizer()
    private var start = CGPoint.zero
    private var fitted = CGSize.zero, work: Task<Void, Never>?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self; maximumZoomScale = 4; minimumZoomScale = 1
        showsVerticalScrollIndicator = false; showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never; backgroundColor = .clear; isAccessibilityElement = false
        picture.contentMode = .scaleAspectFit
        holder.addSubview(picture); holder.addSubview(piece); holder.addSubview(over); addSubview(holder); over.isUserInteractionEnabled = false
        let two = UITapGestureRecognizer(target: self, action: #selector(twice)); two.numberOfTapsRequired = 2
        let one = UITapGestureRecognizer(target: self, action: #selector(once)); one.require(toFail: two)
        addGestureRecognizer(two); addGestureRecognizer(one)
        pen.maximumNumberOfTouches = 1; pen.isEnabled = false; pen.addTarget(self, action: #selector(strokes)); addGestureRecognizer(pen)
        rest.minimumPressDuration = 0.4; rest.isEnabled = false; rest.addTarget(self, action: #selector(strokes)); addGestureRecognizer(rest)
    }
    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard bounds.width > 0, bounds.height > 0 else { return }
        if fitted != bounds.size { // new, or the phone was turned
            fitted = bounds.size; setZoomScale(1, animated: false); dropSharp()
            let w = min(bounds.width, bounds.height / shape)
            holder.frame = CGRect(x: 0, y: 0, width: w, height: w * shape); picture.frame = holder.bounds; contentSize = holder.frame.size; colour()
        }
        centre()
    }
    private func centre() {
        let x = max(0, (bounds.width - holder.frame.width) / 2), y = max(0, (bounds.height - holder.frame.height) / 2), to = UIEdgeInsets(top: y, left: x, bottom: y, right: x)
        if contentInset != to { contentInset = to }
        if zoomScale == 1, !isDragging { contentOffset = CGPoint(x: -x, y: -y) }
    }

    func viewForZooming(in s: UIScrollView) -> UIView? { holder }
    func scrollViewDidZoom(_ s: UIScrollView) { centre() }
    func scrollViewDidEndZooming(_ s: UIScrollView, with v: UIView?, atScale: CGFloat) { sharpen() }
    func scrollViewDidEndDragging(_ s: UIScrollView, willDecelerate: Bool) { if !willDecelerate { sharpen() } }
    func scrollViewDidEndDecelerating(_ s: UIScrollView) { sharpen() }

    // MARK: Marks

    /// Where the page itself is: its picture may be narrower or lower than its room.
    private var page: CGRect {
        guard let s = picture.image?.size, s.width > 0, s.height > 0, holder.bounds.width > 0 else { return holder.bounds }
        let all = holder.bounds, k = min(all.width / s.width, all.height / s.height), w = s.width * k, h = s.height * k
        return CGRect(x: (all.width - w) / 2, y: (all.height - h) / 2, width: w, height: h)
    }
    private func place(_ p: CGPoint) -> CGPoint { let b = page; return CGPoint(x: min(1, max(0, (p.x - b.minX) / b.width)), y: min(1, max(0, (p.y - b.minY) / b.height))) }
    func colour() {
        let b = page
        while over.subviews.count > paint.count { over.subviews.last?.removeFromSuperview() }
        while over.subviews.count < paint.count { let v = UIView(); v.layer.cornerRadius = 2; over.addSubview(v) }
        for (v, p) in zip(over.subviews, paint) {
            v.frame = CGRect(x: b.minX + p.place.minX * b.width, y: b.minY + p.place.minY * b.height, width: p.place.width * b.width, height: p.place.height * b.height); v.backgroundColor = p.colour
        }
    }
    @objc private func strokes(_ g: UIGestureRecognizer) {
        let at = g.location(in: holder)
        switch g.state {
        case .began:
            // The pan starts late: the words begin where the finger came down.
            if let p = g as? UIPanGestureRecognizer { let t = p.translation(in: holder); start = CGPoint(x: at.x - t.x, y: at.y - t.y) } else { start = at; UISelectionFeedbackGenerator().selectionChanged() }
            marking?.dragged(place(start), place(at))
        case .changed, .ended: marking?.dragged(place(start), place(at))
        default: break
        }
    }

    @objc private func once(_ g: UITapGestureRecognizer) {
        if let m = marking {
            let at = place(g.location(in: holder))
            if m.touched(at) { return }
            if m.isOn { m.dragged(at, at); return } // one word
        }
        tapped(zoomScale > 1.01 ? 0.5 : (g.location(in: self).x - bounds.minX) / max(1, bounds.width))
    }
    @objc private func twice(_ g: UITapGestureRecognizer) {
        guard zoomScale <= 1.01 else { return setZoomScale(1, animated: true) }
        let at = g.location(in: holder), size = CGSize(width: bounds.width / 2.2, height: bounds.height / 2.2)
        zoom(to: CGRect(x: at.x - size.width / 2, y: at.y - size.height / 2, width: size.width, height: size.height), animated: true)
    }

    func dropSharp() { work?.cancel(); piece.image = nil }
    /// Draws what is seen at the size it is seen, once the page rests.
    func sharpen() {
        work?.cancel()
        let pixels = holder.bounds.width * zoomScale * traitCollection.displayScale
        guard let image = picture.image, zoomScale > 1.01, pixels > image.size.width * image.scale * 1.15 else { piece.image = nil; return }
        let seen = convert(bounds, to: holder).intersection(holder.bounds), all = holder.bounds.size
        guard !seen.isEmpty else { return }
        let part = CGRect(x: seen.minX / all.width, y: seen.minY / all.height, width: seen.width / all.width, height: seen.height / all.height)
        work = Task { [weak self, sharp] in
            guard let i = await sharp(Int(pixels), part), !Task.isCancelled, let self else { return }
            piece.frame = seen; piece.image = i
        }
    }
}
