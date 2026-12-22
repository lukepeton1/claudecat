import SwiftUI
import UIKit

/// Runs the world in step with the screen.
@MainActor
final class HopGame: NSObject, ObservableObject {
    @Published var world = HopWorld(level: Store.hopLevel)
    @Published var title = !UserDefaults.standard.bool(forKey: "game")
    var input = HopWorld.Input()
    var paused = false
    /// Lets automated checks watch the game play itself.
    private let demo = UserDefaults.standard.bool(forKey: "game")
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var spare = 0.0
    private var frames = 0

    func start() {
        guard link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(frame))
        l.add(to: .main, forMode: .common)
        link = l
    }
    func stop() {
        link?.invalidate()
        link = nil
        last = 0
    }
    func play() {
        world = HopWorld(level: Store.hopLevel)
        title = false
    }

    @objc private func frame(_ l: CADisplayLink) {
        defer { last = l.timestamp }
        guard last > 0, !paused else { return }
        spare += min(0.05, l.timestamp - last)
        var w = world
        w.events = []
        while spare >= HopWorld.step {
            spare -= HopWorld.step
            w.tick(title || demo ? w.autopilot() : input)
        }
        if !title { feel(w.events) }
        #if DEBUG
        frames += 1
        if demo && frames % 60 == 0 { try? "\(frames) frames, now \(l.timestamp), x \(w.x)".write(toFile: "/tmp/hop.txt", atomically: true, encoding: .utf8) }
        #endif
        if w.phase == .cleared && w.clearedFor > 1.5 {
            if title { w = HopWorld(level: w.level) } else {
                Store.hopFish += w.caught
                Store.hopLevel = w.level + 1
                w = HopWorld(level: w.level + 1)
            }
        }
        world = w
    }
    private func feel(_ events: [String]) {
        for e in Set(events) {
            switch e {
            case "fish": UIImpactFeedbackGenerator(style: .light).impactOccurred()
            case "stomp": UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
            case "oops": UINotificationFeedbackGenerator().notificationOccurred(.warning)
            case "clear": UINotificationFeedbackGenerator().notificationOccurred(.success)
            default: break
            }
        }
    }
}

/// A small platformer: get the cat to its cardboard box.
struct HopView: View {
    /// A real chat that needs you. The game stops for it, but never jumps to it by itself.
    var waiting: String?
    var close: () -> Void
    @StateObject private var game = HopGame()
    @Environment(\.displayScale) private var scale
    @GestureState private var pad: CGFloat? // where a thumb is on the arrows
    @GestureState private var jump = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Button(action: close) { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
                Spacer()
                Text("Level \(game.world.level)").font(.system(size: 17, weight: .bold, design: .monospaced))
                Spacer()
                HStack(spacing: 5) {
                    Text("\(game.world.caught)").font(.system(size: 17, weight: .bold, design: .monospaced))
                    HopArt.view("fish").frame(width: 24, height: 13)
                }
                .frame(width: 60, alignment: .trailing)
            }
            .padding(.horizontal, 14).frame(height: 48)

            ZStack {
                HopScene(world: game.world, scale: scale)
                if game.world.phase == .cleared && !game.title { banner("It fits!") }
                if game.title { titleCard }
                if let waiting { stop(waiting) }
            }
            .clipped()

            controls.frame(height: 190)
        }
        .foregroundStyle(Color.ink)
        .background(Color(hex: 0x15161B).ignoresSafeArea())
        .onAppear { game.paused = waiting != nil; game.start() }
        .onDisappear { game.stop() }
        .onChange(of: waiting) { _, w in game.paused = w != nil }
        .onChange(of: pad) { _, x in
            game.input.left = x.map { $0 < Self.half } ?? false
            game.input.right = x.map { $0 >= Self.half } ?? false
        }
        .onChange(of: jump) { _, j in game.input.jump = j }
    }

    private static let half: CGFloat = 92

    /// One pad for both arrows, so a thumb can slide between them. The rest of the bottom is the jump button.
    private var controls: some View {
        HStack(spacing: 18) {
            HStack(spacing: 8) {
                key("arrowtriangle.left.fill", on: game.input.left).frame(width: Self.half - 4)
                key("arrowtriangle.right.fill", on: game.input.right).frame(width: Self.half - 4)
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).updating($pad) { g, x, _ in x = g.location.x })
            key("arrow.up", on: jump, accent: true)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).updating($jump) { _, j, _ in j = true })
        }
        .padding(.horizontal, 18).padding(.top, 18).padding(.bottom, 26)
        .opacity(game.title || waiting != nil ? 0.35 : 1)
        .allowsHitTesting(!game.title && waiting == nil)
    }
    private func key(_ icon: String, on: Bool, accent: Bool = false) -> some View {
        RoundedRectangle(cornerRadius: 22, style: .continuous)
            .fill(accent ? Color.accent.opacity(on ? 1 : 0.85) : Color.white.opacity(on ? 0.28 : 0.12))
            .overlay(Image(systemName: icon).font(.system(size: 28, weight: .bold)).foregroundStyle(accent ? Color.bg : .ink))
            .scaleEffect(on ? 0.95 : 1)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var titleCard: some View {
        VStack(spacing: 12) {
            Text("IF IT FITS").font(.system(size: 34, weight: .heavy, design: .monospaced))
            Text("Get the cat to its box").font(.system(size: 15, weight: .medium, design: .monospaced))
            Button { game.play() } label: {
                Text(Store.hopLevel > 1 ? "Play level \(Store.hopLevel)" : "Play").font(.headline).foregroundStyle(Color.bg)
                    .padding(.horizontal, 34).frame(height: 50).background(Capsule().fill(Color.ink))
            }
            .buttonStyle(.plain).padding(.top, 6)
            if Store.hopFish > 0 { Text("\(Store.hopFish) fish so far").font(.system(size: 13, design: .monospaced)) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.opacity(0.45))
    }
    private func banner(_ t: String) -> some View {
        Text(t).font(.system(size: 30, weight: .heavy, design: .monospaced)).padding(.horizontal, 22).padding(.vertical, 12)
            .background(Capsule().fill(Color.black.opacity(0.55))).offset(y: -70)
            .transition(.scale.combined(with: .opacity))
    }
    private func stop(_ chat: String) -> some View {
        VStack(spacing: 14) {
            Text("Paused").font(.title2.bold())
            Text("\(chat) needs you.").multilineTextAlignment(.center).lineLimit(3)
            Button(action: close) {
                Text("Go and answer").font(.headline).foregroundStyle(Color.bg).padding(.horizontal, 28).frame(height: 48).background(Capsule().fill(Color.ink))
            }
            .buttonStyle(.plain)
        }
        .padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color.black.opacity(0.65))
    }
}

/// Draws one moment of the world. It gets its own copy, so every change is drawn.
struct HopScene: View {
    var world: HopWorld
    var scale: CGFloat

    private struct Look { var top: UInt, bottom: UInt, far: UInt, near: UInt, soil: UInt, turf: UInt }
    private static let looks = [
        Look(top: 0x6FB7E9, bottom: 0xCBE9F7, far: 0x9CCBE6, near: 0x7FB59A, soil: 0x8A5D45, turf: 0x7CBF6B),
        Look(top: 0x3D3A6B, bottom: 0xF08F6B, far: 0x7A5583, near: 0x553F6B, soil: 0x4A3550, turf: 0xE8835C),
        Look(top: 0x0F1430, bottom: 0x2C3A6B, far: 0x1E2850, near: 0x17203F, soil: 0x33406B, turf: 0x7F93D6),
        Look(top: 0x8FD3C8, bottom: 0xF6EBC9, far: 0xA9D8C3, near: 0xE0B98C, soil: 0xA3704A, turf: 0xF2C66D),
    ]

    var body: some View {
        let w = world, scale = scale
        Canvas { ctx, size in
            func snap(_ v: CGFloat) -> CGFloat { (v * scale).rounded() / scale }
            func box(_ x: CGFloat, _ y: CGFloat, _ bw: CGFloat, _ bh: CGFloat, _ c: Color) {
                let l = snap(x), t = snap(y)
                ctx.fill(Path(CGRect(x: l, y: t, width: snap(x + bw) - l, height: snap(y + bh) - t)), with: .color(c))
            }
            guard size.width > 1, size.height > 1 else { return }
            let look = Self.looks[(w.level - 1) % Self.looks.count]
            let u = size.height / CGFloat(HopWorld.rows) // one tile
            let across = size.width / u
            let camera = max(0, min(CGFloat(w.width) - across, CGFloat(w.x) - across * 0.4))
            func sx(_ x: Double) -> CGFloat { (CGFloat(x) - camera) * u }

            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(
                Gradient(colors: [Color(hex: look.top), Color(hex: look.bottom)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            // Clouds and two rows of blocky hills, each sliding slower the further away it is.
            let b = u / 4
            for i in 0..<9 {
                let x = CGFloat(i) * 6.3 * u - camera * u * 0.15, y = u * CGFloat(1 + (i * 7) % 4)
                box(x, y, b * 11, b * 2, .white.opacity(0.35)); box(x + b * 2, y - b * 2, b * 6, b * 2, .white.opacity(0.35))
            }
            for (speed, color, base, seed) in [(CGFloat(0.3), look.far, 5.6, 3), (0.55, look.near, 7.6, 5)] {
                for i in 0..<60 {
                    let x = CGFloat(i) * 1.5 * u - camera * u * speed
                    if x > size.width || x < -u * 2 { continue }
                    let y = CGFloat(base) * u + CGFloat((i * i * seed + i * 5) % 7) * b
                    box(x, y, u * 1.5, size.height - y, Color(hex: color))
                }
            }

            for r in 0..<HopWorld.rows {
                for c in max(0, Int(camera))...min(w.width - 1, Int(camera + across) + 1) {
                    let x = sx(Double(c)), y = CGFloat(r) * u
                    switch w.tile(c, r) {
                    case .solid:
                        box(x, y, u, u, Color(hex: look.soil))
                        let k = (c * 7 + r * 13) % 5
                        box(x + b * CGFloat(k % 3), y + b * CGFloat(1 + k % 3), b, b, .black.opacity(0.12))
                        if w.tile(c, r - 1) != .solid {
                            box(x, y, u, b, Color(hex: look.turf)); box(x + b * CGFloat(k % 4), y + b, b, b / 2, Color(hex: look.turf))
                        }
                    case .ledge:
                        box(x, y, u, b * 1.4, Color(hex: 0xC98B5E)); box(x, y + b * 1.4, u, b * 0.5, Color(hex: 0x8A5A3C))
                    case .cactus: HopArt.draw(ctx, "cactus", CGRect(x: x + u * 0.12, y: y + u * 0.05, width: u * 0.76, height: u * 0.95), snap)
                    case .empty: break
                    }
                }
            }
            for f in w.fish where !f.taken {
                HopArt.draw(ctx, "fish", CGRect(x: sx(f.x) - u * 0.36, y: CGFloat(f.y) * u - u * 0.2 + sin(w.clock * 4 + f.x) * u * 0.07, width: u * 0.72, height: u * 0.4), snap)
            }
            for v in w.vacuums {
                let h = v.flat > 0 ? 0.18 : 0.56
                HopArt.draw(ctx, "vacuum", CGRect(x: sx(v.x) - u * 0.46, y: (CGFloat(v.y) - h) * u, width: u * 0.92, height: h * u), snap)
            }
            // The cat stands in front of the box's back flaps and behind its front, so it really gets in.
            let bx = sx(w.box), by = CGFloat(HopWorld.ground) * u
            box(bx - u * 0.72, by - u * 0.95, u * 1.44, u * 0.95, Color(hex: 0x8F6238))
            let blink = w.hurtFor > 0 && Int(w.hurtFor * 12) % 2 == 0
            if !blink {
                let cell = u * 1.25 / CGFloat(CatFrames.height), done = w.phase == .cleared
                let still = abs(w.vx) < 0.6
                let pose = done ? "happy" : !w.grounded ? "walk" : still ? "sit" : "walk"
                let frame = done ? Int(w.clock * 5) : !w.grounded ? 1 : still ? Int(w.clock * 1.5) : Int(w.clock * 10)
                let x = done ? bx : sx(w.x), hop = done ? abs(sin(w.clock * 9)) * u * 0.25 + u * 0.25 : 0
                CatView.paint(ctx, pose: pose, frame: frame, cell: cell, scale: scale, flipped: w.facing < 0 && pose == "walk",
                              at: CGPoint(x: x - cell * CGFloat(CatFrames.width) / 2, y: (done ? by : CGFloat(w.y) * u) - cell * CGFloat(CatFrames.height) - hop))
            }
            box(bx - u * 0.8, by - u * 0.62, u * 1.6, u * 0.62, Color(hex: 0xC8925A))
            box(bx - u * 0.8, by - u * 0.62, u * 1.6, b * 0.5, Color(hex: 0xE0B27E))
            box(bx - b * 0.6, by - u * 0.62, b * 1.2, u * 0.62, Color(hex: 0xE9CFA5))
            for p in w.puffs { box(sx(p.x), CGFloat(p.y) * u, b * 0.7, b * 0.7, .white.opacity(max(0, p.life * 2.5))) }
        }
        .accessibilityLabel("Level \(world.level)")
    }
}

enum HopArt {
    private static let colors: [Character: UInt] = ["c": 0x8FE0EE, "d": 0x17181D, "g": 0x3F9B5A, "l": 0x6CC57F, "p": 0xF08FB0, "k": 0x3C3F4C, "m": 0x8A8D9B, "r": 0xE8544A, "w": 0xF5F5F7]
    private static let art: [String: [String]] = [
        "fish": ["...cccc...c", ".ccccccc.cc", "cdcccccccc.", ".ccccccc.cc", "...cccc...c"],
        "cactus": ["....p....", "...lgg...", "l..lgg..g", "l..lgg..g", "lllggg..g", "...lggggg", "...lgg...", "...lgg...", "...lgg..."],
        "vacuum": ["...kkkkk...", "..kmmmmmk..", ".kmmrrmmmk.", "kmmmmmmmmmk", "kkkkkkkkkkk", ".w.k...k.w."],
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
    static func view(_ name: String) -> some View {
        Canvas { ctx, size in draw(ctx, name, CGRect(origin: .zero, size: size)) { ($0 * 3).rounded() / 3 } }
    }
}
