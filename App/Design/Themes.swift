// Written by scripts/themes.py. Change the colours there.
import SpectreloCore

extension Palette {
    static let light = Palette(paper: 0xFFFFFF, card: 0xF3F5FB, ink: 0x141A33, muted: 0x4D5573, track: 0xD8DDED, field: 0x3447C9, brand: 0x3447C9, onBrand: 0xFFFFFF, night: 0x141A33, gem: 0xEEF1FF, right: 0x1A6B3C, wrong: 0xB42E24, mutedStrong: 0x2C3350, trackStrong: 0x4D5573, brandStrong: 0x24349C,
        lights: [.physics: 0xFFD166, .chemistry: 0xFF8FA3, .maths: 0x7EE8D0, .biology: 0xB7E36A, .ict: 0x8CC8FF, .bangla: 0xFFB27A, .english: 0xC9B2FF],
        texts: [.physics: 0x815E0E, .chemistry: 0xCA1637, .maths: 0x14715C, .biology: 0x4D6D14, .ict: 0x1468B5, .bangla: 0xA04E12, .english: 0x713EEA])
    static let dark = Palette(paper: 0x0F1220, card: 0x171C30, ink: 0xE9ECF8, muted: 0xAAB2D0, track: 0x2B3350, field: 0x2C3BA8, brand: 0x9AA6F5, onBrand: 0x0F1220, night: 0x141A33, gem: 0xEEF1FF, right: 0x5CC98A, wrong: 0xF07A70, mutedStrong: 0xD8DDF0, trackStrong: 0x8790B2, brandStrong: 0xBCC4FA,
        lights: [.physics: 0xFFD166, .chemistry: 0xFF8FA3, .maths: 0x7EE8D0, .biology: 0xB7E36A, .ict: 0x8CC8FF, .bangla: 0xFFB27A, .english: 0xC9B2FF],
        texts: [.physics: 0xFFD166, .chemistry: 0xFF8FA3, .maths: 0x7EE8D0, .biology: 0xB7E36A, .ict: 0x8CC8FF, .bangla: 0xFFB27A, .english: 0xC9B2FF])
    static let paperLight = Palette(paper: 0xFBF6EC, card: 0xF2EADB, ink: 0x2B2520, muted: 0x5C5248, track: 0xE3D7C3, field: 0x953F25, brand: 0x953F25, onBrand: 0xFFFFFF, night: 0x2B2520, gem: 0xFBF6EC, right: 0x2A6234, wrong: 0xA3263D, mutedStrong: 0x3F3730, trackStrong: 0x5C5248, brandStrong: 0x7A321B,
        lights: [.physics: 0xE8C268, .chemistry: 0xE7A08C, .maths: 0xA9CDB4, .biology: 0xC6CC82, .ict: 0xA9C3D8, .bangla: 0xE3B184, .english: 0xC8B6D6],
        texts: [.physics: 0x775912, .chemistry: 0xA33F22, .maths: 0x3D684A, .biology: 0x5F6429, .ict: 0x3C6384, .bangla: 0x8B5220, .english: 0x73508F])
    static let paperDark = Palette(paper: 0x1D1A16, card: 0x28241E, ink: 0xEFE6D6, muted: 0xBFB4A2, track: 0x3B352D, field: 0x5E2A19, brand: 0xE8A07F, onBrand: 0x1D1A16, night: 0x2B2520, gem: 0xF3EAD8, right: 0x86C995, wrong: 0xF39A9F, mutedStrong: 0xE0D6C4, trackStrong: 0xA99C88, brandStrong: 0xF4C2A8,
        lights: [.physics: 0xE3BE68, .chemistry: 0xE2A08D, .maths: 0xA4C8AF, .biology: 0xC1C780, .ict: 0xA4BED3, .bangla: 0xDEAD82, .english: 0xC4B2D2],
        texts: [.physics: 0xE3BE68, .chemistry: 0xE2A08D, .maths: 0xA4C8AF, .biology: 0xC1C780, .ict: 0xA4BED3, .bangla: 0xDEAD82, .english: 0xC4B2D2])
    static let desert = Palette(paper: 0xF8ECDB, card: 0xEFDEC5, ink: 0x2F2217, muted: 0x5A4532, track: 0xDFC9A8, field: 0x87345F, brand: 0x87345F, onBrand: 0xFFFFFF, night: 0x2F2217, gem: 0xFFF1DC, right: 0x33601F, wrong: 0x962224, mutedStrong: 0x3E2E20, trackStrong: 0x5A4532, brandStrong: 0x63234A,
        lights: [.physics: 0xFFCB57, .chemistry: 0xFFA58C, .maths: 0xA6DCC0, .biology: 0xD2DA74, .ict: 0xA8D3EE, .bangla: 0xFFBC7D, .english: 0xDDBDEB],
        texts: [.physics: 0x73530D, .chemistry: 0xA33212, .maths: 0x286545, .biology: 0x555B18, .ict: 0x1A5D87, .bangla: 0x87490F, .english: 0x8533A9])
    static let night = Palette(paper: 0x0A1A36, card: 0x10264D, ink: 0xE7EEFF, muted: 0xA9BDE2, track: 0x1F3D6E, field: 0x16356B, brand: 0x7CC4FF, onBrand: 0x0A1A36, night: 0x0A1A36, gem: 0xE4F1FF, right: 0x72D9A0, wrong: 0xFFA0A0, mutedStrong: 0xD3DEF5, trackStrong: 0x94ACD6, brandStrong: 0xB5DCFF,
        lights: [.physics: 0xFFCF6B, .chemistry: 0xFF97A6, .maths: 0x78E2D2, .biology: 0xB4DD74, .ict: 0x7CC4FF, .bangla: 0xFFB07C, .english: 0xBFB0FF],
        texts: [.physics: 0xFFCF6B, .chemistry: 0xFF97A6, .maths: 0x78E2D2, .biology: 0xB4DD74, .ict: 0x7CC4FF, .bangla: 0xFFB07C, .english: 0xBFB0FF])
    static let vice = Palette(paper: 0x150A2E, card: 0x24123F, ink: 0xFFF4EA, muted: 0xCBB9E3, track: 0x40296B, field: 0x5A1B8C, brand: 0xFF4F9A, onBrand: 0x1A0A24, night: 0x1D0838, gem: 0xFFF0F8, right: 0x5FE0A0, wrong: 0xFF8A7A, mutedStrong: 0xEADFF7, trackStrong: 0xA892D6, brandStrong: 0xFF8FBE,
        lights: [.physics: 0xFFE15A, .chemistry: 0xFF7FBB, .maths: 0x4DEDE0, .biology: 0xB9FA62, .ict: 0x6CC4FF, .bangla: 0xFFA65C, .english: 0xC79BFF],
        texts: [.physics: 0xFFE15A, .chemistry: 0xFF7FBB, .maths: 0x4DEDE0, .biology: 0xB9FA62, .ict: 0x6CC4FF, .bangla: 0xFFA65C, .english: 0xC79BFF])
    static let roseLight = Palette(paper: 0xFFF5F6, card: 0xFDE5EA, ink: 0x33202A, muted: 0x654B56, track: 0xF3CBD4, field: 0xA12D57, brand: 0xA12D57, onBrand: 0xFFFFFF, night: 0x33202A, gem: 0xFFF0F3, right: 0x256038, wrong: 0xA8231F, mutedStrong: 0x47313C, trackStrong: 0x71545E, brandStrong: 0x7F1F42,
        lights: [.physics: 0xFFD98C, .chemistry: 0xFFB0C1, .maths: 0xA5E0D0, .biology: 0xD0DF8C, .ict: 0xB0D3F5, .bangla: 0xFFC39C, .english: 0xDEC2F5],
        texts: [.physics: 0x7E590E, .chemistry: 0xBA1538, .maths: 0x256B58, .biology: 0x57641C, .ict: 0x1661AA, .bangla: 0x9A4711, .english: 0x8924DB])
    static let roseDark = Palette(paper: 0x27141D, card: 0x38202B, ink: 0xF8E8EA, muted: 0xCDB2BA, track: 0x553342, field: 0x7F1F42, brand: 0xF2A0B5, onBrand: 0x27141D, night: 0x33202A, gem: 0xFFF0F3, right: 0x86CC98, wrong: 0xFF9A85, mutedStrong: 0xE7D2D7, trackStrong: 0xB69FA7, brandStrong: 0xFAC6D3,
        lights: [.physics: 0xF8D084, .chemistry: 0xF9A9BB, .maths: 0x9DDACA, .biology: 0xC9D985, .ict: 0xA8CCEF, .bangla: 0xF8BB94, .english: 0xD8BAF0],
        texts: [.physics: 0xF8D084, .chemistry: 0xF9A9BB, .maths: 0x9DDACA, .biology: 0xC9D985, .ict: 0xA8CCEF, .bangla: 0xF8BB94, .english: 0xD8BAF0])
    static let plumLight = Palette(paper: 0xFCF5EF, card: 0xF4E6E1, ink: 0x2E1530, muted: 0x5F4459, track: 0xE2CBC8, field: 0x7A2468, brand: 0x7A2468, onBrand: 0xFFFFFF, night: 0x2E1530, gem: 0xFCF5EF, right: 0x22603F, wrong: 0xA8222C, mutedStrong: 0x422840, trackStrong: 0x6A4E61, brandStrong: 0x5C174E,
        lights: [.physics: 0xF0C566, .chemistry: 0xEFA3BD, .maths: 0x9FDDD2, .biology: 0xC8D97C, .ict: 0xA3C6F2, .bangla: 0xF2B483, .english: 0xCDB0F5],
        texts: [.physics: 0x78560D, .chemistry: 0xB11F51, .maths: 0x25685C, .biology: 0x56621D, .ict: 0x1A5EB5, .bangla: 0x944A10, .english: 0x7728E4])
    static let plumDark = Palette(paper: 0x220F29, card: 0x33193D, ink: 0xFBEEF4, muted: 0xCFB5D3, track: 0x53305F, field: 0x5C174E, brand: 0xF3B3A6, onBrand: 0x220F29, night: 0x2E1530, gem: 0xFCF5EF, right: 0x85D3A0, wrong: 0xFF8F9C, mutedStrong: 0xE9D7E7, trackStrong: 0xB7A1BB, brandStrong: 0xFBD3CA,
        lights: [.physics: 0xF0C566, .chemistry: 0xEFA3BD, .maths: 0x9FDDD2, .biology: 0xC8D97C, .ict: 0xA3C6F2, .bangla: 0xF2B483, .english: 0xCDB0F5],
        texts: [.physics: 0xF0C566, .chemistry: 0xEFA3BD, .maths: 0x9FDDD2, .biology: 0xC8D97C, .ict: 0xA3C6F2, .bangla: 0xF2B483, .english: 0xCDB0F5])
}

extension Theme {
    /// (by day, by night). A theme with one look borrows the other side from Light or Dark: an open book may be light in Night, or dark in Light.
    var looks: (Palette, Palette) {
        switch self {
        case .system: (.light, .dark)
        case .light: (.light, .dark)
        case .dark: (.light, .dark)
        case .paper: (.paperLight, .paperDark)
        case .desert: (.desert, .dark)
        case .night: (.light, .night)
        case .vice: (.light, .vice)
        case .rose: (.roseLight, .roseDark)
        case .plum: (.plumLight, .plumDark)
        }
    }
}
