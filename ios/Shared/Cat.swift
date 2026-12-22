import SwiftUI

extension Color {
    init(hex: UInt) {
        self.init(red: Double((hex >> 16) & 255) / 255, green: Double((hex >> 8) & 255) / 255, blue: Double(hex & 255) / 255)
    }
    static let bg = Color(hex: 0x17181D), panel = Color(hex: 0x2A2C36), ink = Color(hex: 0xF5F5F7)
    static let dim = Color(hex: 0xA6A8B3), line = Color(hex: 0x5B5E6C), accent = Color(hex: 0xE8835C)
    static let good = Color(hex: 0x7EE2A0), bad = Color(hex: 0xFF8F86)
}

struct CatView: View {
    @Environment(\.displayScale) private var scale
    var pose: String
    var frame: Int = 0
    /// Tinted Home Screens keep only opacity, so shades replace colors.
    var tinted = false

    private static let shades: [Character: Color] = [
        "w": .white, "s": .white.opacity(0.7), "o": .white.opacity(0.45), "n": .white.opacity(0.4),
        "k": .white.opacity(0.35), "m": .white.opacity(0.55), "b": .white.opacity(0.6),
    ]

    private static let colors: [Character: Color] = [
        "w": .ink, "s": Color(hex: 0xC9CAD3), "o": .accent, "n": .accent, "d": .bg,
        "k": .line, "m": Color(hex: 0x8A8D9B), "b": Color(hex: 0x8EC5FF),
    ]

    var body: some View {
        Canvas { ctx, size in
            let frames = CatFrames.poses[pose] ?? CatFrames.poses["sit"]!
            let rows = frames[abs(frame) % frames.count]
            let s = min(size.width / CGFloat(CatFrames.width), size.height / CGFloat(CatFrames.height))
            let x0 = (size.width - s * CGFloat(CatFrames.width)) / 2
            let y0 = (size.height - s * CGFloat(CatFrames.height)) / 2
            for (y, row) in rows.enumerated() {
                for (x, c) in row.enumerated() {
                    guard let color = (tinted ? Self.shades : Self.colors)[c] else { continue }
                    // Snapped to screen pixels, so there are no seams between blocks.
                    func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
                    let l = snap(x0 + CGFloat(x) * s), t = snap(y0 + CGFloat(y) * s)
                    let r = snap(x0 + CGFloat(x + 1) * s), b = snap(y0 + CGFloat(y + 1) * s)
                    ctx.fill(Path(CGRect(x: l, y: t, width: r - l, height: b - t)), with: .color(color))
                }
            }
        }
        .aspectRatio(CGFloat(CatFrames.width) / CGFloat(CatFrames.height), contentMode: .fit)
        .accessibilityLabel("Pixel cat, \(pose)")
    }
}
