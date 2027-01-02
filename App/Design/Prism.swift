import SpectreloCore
import SwiftUI

/// Spectrelo's own picture, from the icon: one beam goes in, colours come out. Everything here is drawn from the
/// leading side; Arabic mirrors it.
nonisolated struct PrismGeometry: Equatable {
    var size: CGSize
    /// The middle of the prism and half its diagonal, as parts of the size.
    var x = 0.317, y = 0.528, reach = 0.248
    /// Where the light meets the far edge, top to bottom.
    var top = 0.04, bottom = 0.96
    /// Where the bands stop spreading and run level, as rows of one height. nil: they spread all the way.
    var level: Double?
    /// How far the light of a band that is not done may come.
    var room = 0.59

    var center: CGPoint { CGPoint(x: size.width * x, y: size.height * y) }
    var radius: CGFloat { size.height * reach }

    /// A point on the prism's far side: 0 at the top, 1 at the bottom.
    func mouth(_ t: Double) -> CGPoint {
        let p = t * 2 - 1, wide = 0.62
        return CGPoint(x: center.x + radius * (1 - abs(p) * wide), y: center.y + radius * p * wide)
    }
    func edge(_ t: Double) -> CGFloat { size.height * (top + (bottom - top) * t) }

    /// The height at which a label sits in the middle of a band, `inset` from the far edge.
    func labelY(_ band: Band, inset: CGFloat) -> CGFloat {
        func height(_ t: Double) -> CGFloat {
            let m = mouth(t), k = (size.width - inset - m.x) / max(size.width - m.x, 1)
            return m.y + (edge(t) - m.y) * k
        }
        return (height(band.start) + height(band.end)) / 2
    }
}

nonisolated struct BandShape: Shape {
    var start: Double, end: Double
    /// 0: still inside the prism, 1: at the edge.
    var open: Double
    var geometry: PrismGeometry
    private var level: Double? { geometry.level }

    var animatableData: AnimatablePair<AnimatablePair<Double, Double>, Double> {
        get { AnimatablePair(AnimatablePair(start, end), open) }
        set { start = newValue.first.first; end = newValue.first.second; open = newValue.second }
    }

    func path(in rect: CGRect) -> Path {
        var g = geometry; g.size = rect.size
        let a = g.mouth(start), b = g.mouth(end)
        if let level {
            func out(_ m: CGPoint, _ x: CGFloat, _ t: Double) -> CGPoint { CGPoint(x: m.x + (x - m.x) * open, y: m.y + (g.edge(t) - m.y) * open) }
            var p = Path()
            p.addLines([a, out(a, rect.width * level, start), out(a, rect.width, start), out(b, rect.width, end), out(b, rect.width * level, end), b])
            if start < 0.5, end > 0.5 { p.addLine(to: g.mouth(0.5)) }
            p.closeSubpath()
            return p
        }
        func far(_ m: CGPoint, _ t: Double) -> CGPoint { CGPoint(x: m.x + (rect.width - m.x) * open, y: m.y + (g.edge(t) - m.y) * open) }
        var p = Path()
        p.move(to: a); p.addLine(to: far(a, start)); p.addLine(to: far(b, end)); p.addLine(to: b)
        if start < 0.5, end > 0.5 { p.addLine(to: g.mouth(0.5)) }
        p.closeSubpath()
        return p
    }
}

nonisolated struct BeamShape: Shape {
    var arrive: Double
    var geometry: PrismGeometry
    var animatableData: Double { get { arrive } set { arrive = newValue } }

    func path(in rect: CGRect) -> Path {
        var g = geometry; g.size = rect.size
        let c = g.center, r = g.radius, far = CGPoint(x: c.x - r * 0.35, y: c.y - r * 0.5), low = CGPoint(x: c.x - r * 0.55, y: c.y + r * 0.1)
        var p = Path()
        p.move(to: CGPoint(x: 0, y: c.y - r * 0.92)); p.addLine(to: CGPoint(x: far.x * arrive, y: c.y - r * 0.92 + (far.y - c.y + r * 0.92) * arrive))
        p.addLine(to: CGPoint(x: low.x * arrive, y: c.y - r * 0.32 + (low.y - c.y + r * 0.32) * arrive)); p.addLine(to: CGPoint(x: 0, y: c.y - r * 0.32))
        p.closeSubpath()
        return p
    }
}

/// The beam, the prism and the bands. A band shines near the prism from the start and reaches the edge as `lit` goes to 1.
struct PrismView: View {
    let bands: [Band]
    var geometry = PrismGeometry(size: .zero)
    /// A band that is not done stops before its name, so the name always stands on the wall. Off: it may grow all the way.
    var hasNames = true
    /// Plays the arrival of the light once.
    var arrives = true
    /// The white beam from the side. Off where the light comes from above.
    var hasBeam = true
    @State private var beam = 0.0
    @State private var open = 0.0
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        ZStack {
            ForEach(Array(bands.enumerated()), id: \.element.id) { place, band in
                BandShape(start: band.start, end: band.end, open: open, geometry: geometry)
                    .fill(light(band))
                    .animation(still ? nil : Motion.light.delay(0.18 + Double(place) * 0.07), value: open)
            }
            if hasBeam { BeamShape(arrive: beam, geometry: geometry).fill(.white) }
            GeometryReader { box in
                let side = box.size.height * geometry.reach * 1.5
                RoundedRectangle(cornerRadius: side * 0.1, style: .continuous).fill(Color.gem).frame(width: side, height: side)
                    .rotationEffect(.degrees(45)).position(x: box.size.width * geometry.x, y: box.size.height * geometry.y)
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .flipsForRightToLeftLayoutDirection(true)
        .accessibilityHidden(true)
        .onAppear {
            guard arrives, !still else { beam = 1; open = 1; return }
            withAnimation(.easeOut(duration: 0.32)) { beam = 1 }
            open = 1
        }
    }

    private func light(_ band: Band) -> LinearGradient {
        let from = geometry.x + 0.1, reach = band.lit >= 1 ? 1 : from + ((hasNames ? geometry.room : 1) - from) * band.lit, fade = geometry.level != nil ? 0.11 : hasNames ? 0.08 + 0.18 * (1 - band.lit) : 0.42 * (1 - band.lit)
        return LinearGradient(stops: [
            .init(color: band.subject.light, location: band.lit > 0 ? reach : from),
            .init(color: band.subject.light.opacity(band.lit >= 1 ? 1 : 0.1), location: min(1, reach + fade + 0.001)),
        ], startPoint: .leading, endPoint: .trailing)
    }
}
