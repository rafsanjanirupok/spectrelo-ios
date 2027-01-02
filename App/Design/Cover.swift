import SpectreloCore
import SwiftUI

/// A drawn cover: the subject's light and one line pattern. Real covers replace it where a book has one.
struct Cover: View {
    enum Motif { case waves, lattice, field, orbit }
    let title: LocalizedStringResource
    let subject: Subject
    let motif: Motif
    var width: CGFloat = 108

    var body: some View {
        subject.light
            .overlay { Canvas { context, size in Self.draw(motif, in: &context, size: size) }.flipsForRightToLeftLayoutDirection(true) }
            .overlay(alignment: .topLeading) {
                Text(title).font(Font(TypeStyle.font(width * 0.125) as CTFont)).lineSpacing(-1).foregroundStyle(Color.night)
                    .multilineTextAlignment(.leading).minimumScaleFactor(0.7).lineLimit(3)
                    .padding(.horizontal, width * 0.095).padding(.top, width * 0.1).frame(maxHeight: width * 0.62, alignment: .top)
            }
            .frame(width: width, height: width * 1.42)
            .clipShape(.rect(cornerRadius: max(8, width * 0.1)))
            .accessibilityElement().accessibilityLabel(Text(title))
    }

    fileprivate static func draw(_ motif: Motif, in context: inout GraphicsContext, size: CGSize) {
        let w = size.width, h = size.height, ink = GraphicsContext.Shading.color(.night), line = StrokeStyle(lineWidth: max(1.2, w * 0.016), lineCap: .round)
        switch motif {
        case .waves:
            for i in 1..<9 { let r = w * 0.115 * CGFloat(i); context.stroke(Path(ellipseIn: CGRect(x: w - r, y: h * 0.9 - r, width: 2 * r, height: 2 * r)), with: ink, style: line) }
        case .lattice:
            let s = w * 0.15
            for row in 0..<5 { for column in -1..<5 {
                let c = CGPoint(x: CGFloat(column) * s * 1.732 + (row.isMultiple(of: 2) ? 0 : s * 0.866) + s * 0.4, y: h * 0.52 + CGFloat(row) * s * 1.5)
                var p = Path()
                for k in 0..<6 { let a = CGFloat(k) * .pi / 3 + .pi / 6, q = CGPoint(x: c.x + s * cos(a), y: c.y + s * sin(a)); if k == 0 { p.move(to: q) } else { p.addLine(to: q) } }
                p.closeSubpath()
                if (row * 2 + column + 6).isMultiple(of: 5) { context.fill(p, with: ink) }
                context.stroke(p, with: ink, style: line)
            } }
        case .field:
            for i in 0..<8 { let f = CGFloat(i)
                var p = Path(); p.move(to: CGPoint(x: 0, y: h * (0.98 - f * 0.055)))
                p.addCurve(to: CGPoint(x: w, y: h * (0.5 + f * 0.05)), control1: CGPoint(x: w * 0.4, y: h * (1.02 - f * 0.1)), control2: CGPoint(x: w * 0.55, y: h * (0.5 + f * 0.075)))
                context.stroke(p, with: ink, style: line) }
        case .orbit:
            let c = CGPoint(x: w * 0.56, y: h * 0.72)
            for i in 0..<6 { let a = CGFloat(i) * .pi / 6
                let p = Path(ellipseIn: CGRect(x: -w * 0.36, y: -w * 0.13, width: w * 0.72, height: w * 0.26)).applying(CGAffineTransform(rotationAngle: a).concatenating(CGAffineTransform(translationX: c.x, y: c.y)))
                context.stroke(p, with: ink, style: line) }
            context.fill(Path(ellipseIn: CGRect(x: c.x - w * 0.055, y: c.y - w * 0.055, width: w * 0.11, height: w * 0.11)), with: ink)
        }
    }
}

/// The subject's line drawing at the foot of a question. It fades in, and stays away where there is no room for it.
struct MotifArt: View {
    let motif: Cover.Motif, ground: Color
    var body: some View {
        Canvas { context, size in
            guard size.height >= 90 else { return }
            let tall = size.width * 1.42
            context.opacity = 0.32; context.translateBy(x: 0, y: size.height - tall)
            Cover.draw(motif, in: &context, size: CGSize(width: size.width, height: tall))
        }
        .flipsForRightToLeftLayoutDirection(true)
        .overlay { LinearGradient(stops: [.init(color: ground, location: 0), .init(color: ground.opacity(0), location: 0.6)], startPoint: .top, endPoint: .bottom) }
        .clipped().accessibilityHidden(true)
    }
}
