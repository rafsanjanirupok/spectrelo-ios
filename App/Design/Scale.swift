// Written by scripts/scale.py. Do not edit here.
import CoreGraphics

/// Every gap and inset in the app is one of these.
enum Space {
    static let xs: CGFloat = 4
    static let s: CGFloat = 8
    static let m: CGFloat = 12
    static let l: CGFloat = 16
    static let xl: CGFloat = 24
    static let xxl: CGFloat = 32
    /// The edge every title, heading and card starts from.
    static let page = l
}

enum Size {
    static let panel: CGFloat = 28
    static let inner: CGFloat = 20
    static let tap: CGFloat = 44
    static let button: CGFloat = 52
    static let row: CGFloat = 60
}

/// size, weight, how much tighter Latin letters stand, and the line for Latin and for Bangla and Arabic.
extension TypeStyle {
    var spec: (size: CGFloat, weight: String, tracking: CGFloat, line: CGFloat, tall: CGFloat) {
        switch self {
        case .display: (34, "Bold", -0.7, 1.1, 1.35)
        case .title: (28, "Bold", -0.5, 1.15, 1.36)
        case .heading: (22, "Bold", -0.35, 1.2, 1.38)
        case .headline: (17, "SemiBold", 0, 1.3, 1.42)
        case .body: (17, "Regular", 0, 1.4, 1.5)
        case .detail: (15, "Regular", 0, 1.35, 1.46)
        case .caption: (13, "Medium", 0, 1.3, 1.46)
        }
    }
}
