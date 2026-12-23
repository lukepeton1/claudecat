import SwiftUI
import UIKit
import CoreMotion

/// Runs the world in step with the screen, and reads how the phone is tilted.
@MainActor
final class ClimbGame: NSObject, ObservableObject {
    @Published var world = ClimbWorld(seed: .random(in: 1...999_999))
    @Published var title = true
    /// Where a finger is holding: -1 left, 1 right, nil when nothing is touched.
    var touch: Double?
    var paused = false
    private(set) var best = Store.climbBest
    /// Lets automated checks watch the game play itself.
    let demo = UserDefaults.standard.bool(forKey: "game")
    private let motion = CMMotionManager()
    private let soft = UIImpactFeedbackGenerator(style: .light), hard = UIImpactFeedbackGenerator(style: .rigid)
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var spare = 0.0

    func start() {
        guard link == nil else { return }
        if demo { title = false }
        if motion.isAccelerometerAvailable {
            motion.accelerometerUpdateInterval = 1.0 / 60
            motion.startAccelerometerUpdates()
        }
        let l = CADisplayLink(target: self, selector: #selector(frame))
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() {
        link?.invalidate()
        link = nil
        last = 0
        motion.stopAccelerometerUpdates()
    }
    func play() {
        let view = world.view
        best = Store.climbBest
        world = ClimbWorld(seed: .random(in: 1...999_999))
        world.view = view
        title = false
    }

    private var steer: Double {
        if title || demo { return world.autopilot() }
        if let touch { return touch }
        let tilt = motion.accelerometerData?.acceleration.x ?? 0
        return abs(tilt) < 0.03 ? 0 : max(-1, min(1, tilt * 3))
    }

    @objc private func frame(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0, !paused else { return }
        if world.over && world.overFor > 1 && !title && !demo { return } // nothing left to draw
        spare += min(0.05, l.timestamp - last)
        var w = world
        w.events = []
        while spare >= ClimbWorld.step {
            spare -= ClimbWorld.step
            w.tick(steer)
        }
        if !title { feel(w.events, w) }
        if w.over && w.overFor > 1.5 && (title || demo) {
            let view = w.view
            w = ClimbWorld(seed: .random(in: 1...999_999))
            w.view = view
        }
        world = w
    }
    private func feel(_ events: [String], _ w: ClimbWorld) {
        for e in Set(events) {
            switch e {
            case "jump": soft.impactOccurred(intensity: 0.6)
            case "boost": hard.impactOccurred()
            case "crunch": soft.impactOccurred()
            case "oops": UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case "over":
                if !demo { Store.climbBest = max(Store.climbBest, w.score) }
                UINotificationFeedbackGenerator().notificationOccurred(w.score > best && !demo ? .success : .error)
            default: break
            }
        }
    }
}

/// An endless cat tree. The cat bounces by itself; you steer.
struct ClimbView: View {
    /// A real chat that needs you. The game stops for it, but never jumps to it by itself.
    var waiting: String?
    var close: () -> Void
    @StateObject private var game = ClimbGame()
    @Environment(\.displayScale) private var scale
    @GestureState private var finger: CGFloat?

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ClimbScene(world: game.world, best: game.best, scale: scale)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).updating($finger) { g, x, _ in x = g.location.x })
                    .onChange(of: finger) { _, x in game.touch = x.map { $0 < geo.size.width / 2 ? -1 : 1 } }
                    .onChange(of: geo.size, initial: true) { _, s in if s.width > 1 { game.world.view = 10 * s.height / s.width } }
                if waiting != nil { stop } else if game.title { titleCard } else if game.world.over { overCard }
            }
        }
        .ignoresSafeArea()
        .overlay(alignment: .top) {
            HStack {
                Button(action: close) {
                    Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).background(Circle().fill(Color.black.opacity(0.3)))
                }
                .buttonStyle(.plain).accessibilityLabel("Close")
                Spacer()
                if !game.title {
                    Text("\(game.world.score)").font(.system(size: 26, weight: .heavy, design: .monospaced)).shadow(color: .black.opacity(0.4), radius: 0, y: 2)
                }
            }
            .padding(.horizontal, 16).padding(.top, 4)
        }
        .foregroundStyle(Color.ink)
        .background(Color.bg.ignoresSafeArea())
        .statusBarHidden()
        .onAppear { game.paused = waiting != nil; game.start() }
        .onDisappear { game.stop() }
        .onChange(of: waiting) { _, w in game.paused = w != nil }
    }

    private func panel<V: View>(@ViewBuilder _ content: () -> V) -> some View {
        VStack(spacing: 12, content: content).multilineTextAlignment(.center).padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.5))
    }
    private func big(_ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).font(.headline).foregroundStyle(Color.bg).padding(.horizontal, 34).frame(height: 52).background(Capsule().fill(Color.ink))
        }
        .buttonStyle(.plain).padding(.top, 8)
    }
    private var titleCard: some View {
        panel {
            Text("CAT TREE").font(.system(size: 42, weight: .heavy, design: .monospaced))
            Text("Tilt your phone to steer,\nor hold the left or right side").font(.system(size: 15, weight: .medium, design: .monospaced))
            big("Play") { game.play() }
            if game.best > 0 { Text("Best \(game.best)").font(.system(size: 15, design: .monospaced)) }
        }
    }
    private var overCard: some View {
        let score = game.world.score, record = score > game.best && game.best > 0
        return panel {
            Text("\(score)").font(.system(size: 60, weight: .heavy, design: .monospaced))
            Text(record ? "New best!" : "Best \(max(score, game.best))").font(.system(size: 17, weight: .semibold, design: .monospaced))
                .foregroundStyle(record ? Color.good : .ink)
            big("Again") { game.play() }
        }
        .transition(.opacity)
    }
    private var stop: some View {
        panel {
            Text("Paused").font(.title2.bold())
            Text("\(waiting ?? "") needs you.").lineLimit(3)
            big("Go and answer", close)
        }
    }
}

/// Draws one moment of the climb. It gets its own copy of the world, so every change is drawn.
struct ClimbScene: View {
    var world: ClimbWorld
    var best: Int
    var scale: CGFloat

    /// The sky on the way up: day, sunset, night, space, and round again.
    private static let skies: [(top: (Double, Double, Double), low: (Double, Double, Double))] = [
        ((0.36, 0.66, 0.88), (0.78, 0.91, 0.96)), ((0.27, 0.25, 0.47), (0.93, 0.56, 0.43)),
        ((0.06, 0.08, 0.20), (0.19, 0.25, 0.46)), ((0.05, 0.05, 0.08), (0.16, 0.09, 0.23)),
    ]
    private static func sky(_ y: Double, _ part: KeyPath<(top: (Double, Double, Double), low: (Double, Double, Double)), (Double, Double, Double)>) -> Color {
        let p = max(0, y) / 70, i = Int(p), t = p - Double(i)
        let a = skies[i % 4][keyPath: part], b = skies[(i + 1) % 4][keyPath: part]
        return Color(red: a.0 + (b.0 - a.0) * t, green: a.1 + (b.1 - a.1) * t, blue: a.2 + (b.2 - a.2) * t)
    }

    var body: some View {
        let w = world, scale = scale, best = best
        Canvas { ctx, size in
            guard size.width > 1, size.height > 1 else { return }
            func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
            func box(_ x: CGFloat, _ y: CGFloat, _ bw: CGFloat, _ bh: CGFloat, _ c: Color) {
                let l = snap(x), t = snap(y)
                ctx.fill(Path(CGRect(x: l, y: t, width: snap(x + bw) - l, height: snap(y + bh) - t)), with: .color(c))
            }
            let u = size.width / 10, b = u / 5 // one unit, and one fat pixel
            func sy(_ y: Double) -> CGFloat { size.height - CGFloat(y - w.camera) * u }

            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Self.sky(w.camera, \.top), Self.sky(w.camera, \.low)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // Far things slide past slowly: clouds by day, stars by night.
            let dark = min(1, max(0, (w.camera - 75) / 50))
            for (rate, every) in [(0.25, 3.1), (0.45, 5.3)] {
                let from = Int((w.camera * rate) / every) - 1
                for i in from...(from + Int(w.view / every) + 2) where i >= 0 {
                    let x = CGFloat((i * 37 + 11) % 100) / 100 * size.width - u, y = size.height - CGFloat(Double(i) * every - w.camera * rate) * u
                    if dark < 1 {
                        box(x, y, b * 12, b * 2, .white.opacity(0.35 * (1 - dark))); box(x + b * 3, y - b * 2, b * 6, b * 2, .white.opacity(0.35 * (1 - dark)))
                    }
                    if dark > 0 { for k in 0..<4 { box(CGFloat((i * 53 + k * 29) % 97) / 97 * size.width, y + CGFloat(k) * u * 0.8, b / 2, b / 2, .white.opacity(0.8 * dark)) } }
                }
            }
            // The tree's trunk, wound with rope.
            let trunk = u * 1.1, tx = size.width / 2 - trunk / 2
            box(tx, 0, trunk, size.height, Color(hex: 0xC9A477).opacity(0.38))
            var r = floor(w.camera * 2) / 2
            while r < w.camera + w.view + 1 { box(tx, sy(r), trunk, b * 0.6, Color(hex: 0x7A5A38).opacity(0.38)); r += 0.5 }

            if best > 0 {
                let y = sy(Double(best) / 10)
                if y > 0 && y < size.height {
                    for i in 0..<12 { box(CGFloat(i) * size.width / 12, y, size.width / 24, b * 0.5, .white.opacity(0.7)) }
                    ctx.draw(Text("Best").font(.system(size: 13, weight: .bold, design: .monospaced)).foregroundStyle(.white), at: CGPoint(x: size.width - 30, y: y - 12))
                }
            }

            for s in w.shelves {
                let x = CGFloat(s.x - s.half) * u, wide = CGFloat(s.half * 2) * u
                var y = sy(s.y)
                switch s.kind {
                case .shelf, .sliding, .yarn:
                    let carpet = s.kind == .sliding ? 0x4FA3D9 : s.kind == .yarn ? 0x9C6BD3 : 0xE8835C as UInt
                    box(x + b, y + b * 1.5, wide - b * 2, b, Color(hex: 0x6B4A2F))
                    box(x, y, wide, b * 1.5, Color(hex: carpet))
                    box(x, y, wide, b * 0.5, .white.opacity(0.3))
                    for k in stride(from: 0, to: Int(wide / b), by: 2) { box(x + CGFloat(k) * b, y + b * 1.5, b * 0.6, b * 0.5, Color(hex: carpet)) }
                    if s.kind == .yarn {
                        ClimbArt.draw(ctx, "yarn", CGRect(x: CGFloat(s.x) * u - u * 0.45, y: y - u * 0.62, width: u * 0.9, height: u * 0.7), snap)
                    }
                case .cardboard:
                    let gap = CGFloat(s.broken) * u * 3
                    y += CGFloat(s.broken * s.broken) * u * 22
                    let fade = max(0, 1 - s.broken * 2)
                    for side in [0, 1] as [CGFloat] {
                        let left = x + side * wide / 2 + (side * 2 - 1) * gap
                        box(left, y, wide / 2, b * 2, Color(hex: 0xC8925A).opacity(fade))
                        box(left, y, wide / 2, b * 0.6, Color(hex: 0xE0B27E).opacity(fade))
                    }
                    if s.broken == 0 { box(x + wide / 2 - b * 0.7, y, b * 1.4, b * 2, Color(hex: 0xF0DDB8)) }
                }
            }
            for c in w.cucumbers where !c.hit {
                let y = sy(c.y) + sin(w.clock * 3 + c.x) * u * 0.1
                ClimbArt.draw(ctx, "cucumber", CGRect(x: CGFloat(c.x) * u - u * 0.75, y: y - u * 0.7, width: u * 1.5, height: u * 0.7), snap)
            }
            for p in w.puffs { box(CGFloat(p.x) * u, sy(p.y), b * 0.8, b * 0.8, .white.opacity(max(0, min(1, p.life * 2.5)))) }

            // The cat, squashed for a moment as it lands. Near an edge it shows on both sides.
            let cell = u * 1.9 / CGFloat(CatFrames.width)
            let squash = w.landed < 0.12 ? 0.8 : 1.0
            let pose = w.hurt || w.over ? "confused" : w.landed < 0.12 ? "peek" : "walk"
            for shift in [0.0, -10, 10] {
                let x = CGFloat(w.x + shift) * u
                guard x > -u * 1.2, x < size.width + u * 1.2 else { continue }
                var c = ctx
                c.translateBy(x: x, y: sy(w.y) + b * 0.3)
                c.scaleBy(x: 2 - squash, y: squash)
                CatView.paint(c, pose: pose, frame: w.vy > 0 ? 1 : 0, cell: cell, scale: scale, flipped: w.facing < 0 && pose == "walk",
                              at: CGPoint(x: -cell * CGFloat(CatFrames.width) / 2, y: -cell * CGFloat(CatFrames.height)))
            }
        }
        .accessibilityLabel("Height \(world.score)")
    }
}

enum ClimbArt {
    private static let colors: [Character: UInt] = ["g": 0x3F9B5A, "l": 0x7CCB7F, "d": 0x2B6E3F, "p": 0xF08FB0, "q": 0xC95F86, "r": 0xF9C3D5]
    private static let art: [String: [String]] = [
        "yarn": ["..pppp..", ".prrqpp.", "prqpprqp", "pqprqppp", "qpqpprqq", ".qqppqq.", "..qqqq.."],
        "cucumber": ["...gggggggg..", ".gglllllllgg.", "gllglllgllllg", "gglllgllllggd", ".dggggggggdd.", "...dddddddd.."],
    ]
    static func draw(_ ctx: GraphicsContext, _ name: String, _ r: CGRect, _ snap: (CGFloat) -> CGFloat) {
        let rows = art[name]!
        let cw = r.width / CGFloat(rows[0].count), ch = r.height / CGFloat(rows.count)
        for (j, row) in rows.enumerated() {
            for (i, c) in row.enumerated() {
                guard let color = colors[c] else { continue }
                let l = snap(r.minX + CGFloat(i) * cw), t = snap(r.minY + CGFloat(j) * ch)
                ctx.fill(Path(CGRect(x: l, y: t, width: snap(r.minX + CGFloat(i + 1) * cw) - l, height: snap(r.minY + CGFloat(j + 1) * ch) - t)), with: .color(Color(hex: color)))
            }
        }
    }
}
