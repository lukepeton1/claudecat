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
        let scale = scale, pose = pose, frame = frame, tinted = tinted
        Canvas { ctx, size in
            let s = min(size.width / CGFloat(CatFrames.width), size.height / CGFloat(CatFrames.height))
            Self.paint(ctx, pose: pose, frame: frame, cell: s, scale: scale, tinted: tinted,
                       at: CGPoint(x: (size.width - s * CGFloat(CatFrames.width)) / 2, y: (size.height - s * CGFloat(CatFrames.height)) / 2))
        }
        .aspectRatio(CGFloat(CatFrames.width) / CGFloat(CatFrames.height), contentMode: .fit)
        .accessibilityLabel("Pixel cat, \(pose)")
    }

    /// Draws one frame with its top left corner at `at`.
    static func paint(_ ctx: GraphicsContext, pose: String, frame: Int, cell s: CGFloat, scale: CGFloat, tinted: Bool = false, flipped: Bool = false, at o: CGPoint) {
        let frames = CatFrames.poses[pose] ?? CatFrames.poses["sit"]!
        // Snapped to screen pixels, so there are no seams between blocks.
        func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
        for (y, row) in frames[abs(frame) % frames.count].enumerated() {
            for (i, c) in row.enumerated() {
                guard let color = (tinted ? shades : colors)[c] else { continue }
                let x = flipped ? CatFrames.width - 1 - i : i
                let l = snap(o.x + CGFloat(x) * s), t = snap(o.y + CGFloat(y) * s)
                ctx.fill(Path(CGRect(x: l, y: t, width: snap(o.x + CGFloat(x + 1) * s) - l, height: snap(o.y + CGFloat(y + 1) * s) - t)), with: .color(color))
            }
        }
    }
}
