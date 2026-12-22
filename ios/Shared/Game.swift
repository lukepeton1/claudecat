import SwiftUI
#if canImport(UIKit)
import UIKit
#endif

/// Everything the game knows. Moves on once per frame.
final class KnockEngine {
    struct Thing {
        var kind: String
        var x: CGFloat, y: CGFloat
        var vx: CGFloat = 0, vy: CGFloat = 0
        var turn: Double = 0
        var flying = false
    }
    struct Bit { var x: CGFloat, y: CGFloat, vx: CGFloat, vy: CGFloat, color: Character, size: CGFloat }
    enum Phase { case ready, playing, over }

    var phase = Phase.ready
    var things: [Thing] = []
    var bits: [Bit] = []
    var rubble: [Bit] = []
    var score = 0
    var lives = 3
    var word = ""
    var wordFor: CGFloat = 0
    var pose = "ready"
    var poseFor: CGFloat = 0
    var clock: CGFloat = 0
    var overFor: CGFloat = 0
    private var rest: CGFloat = 0
    private var next: CGFloat = 0.6
    private var last: Date?
    var size = CGSize(width: 390, height: 760)
    var paused = false

    var shelf: CGFloat { size.height * 0.56 }
    var floor: CGFloat { size.height - 46 }
    var speed: CGFloat { min(430, 165 + CGFloat(score) * 4.5) }
    static let breakables = ["mug", "plant", "vase", "books", "lamp", "glass", "duck", "clock"]
    static let reach: ClosedRange<CGFloat> = 112...190

    func advance(to now: Date, in area: CGSize) {
        size = area
        defer { last = now }
        guard let last, !paused else { return }
        let dt = CGFloat(min(0.04, max(0, now.timeIntervalSince(last))))
        clock += dt
        rest = max(0, rest - dt)
        wordFor = max(0, wordFor - dt)
        poseFor = max(0, poseFor - dt)
        if poseFor == 0 { pose = "ready" }
        if phase == .over { overFor += dt }

        if phase == .playing {
            next -= dt
            if next <= 0 {
                let treat = score > 4 && Int.random(in: 0..<9) == 0
                things.append(Thing(kind: treat ? "fish" : Self.breakables.randomElement()!, x: size.width + 30, y: shelf))
                next = CGFloat.random(in: 0.75...1.6) * max(0.55, 1 - CGFloat(score) / 130)
            }
        }
        for i in things.indices {
            if things[i].flying {
                things[i].vy += 1500 * dt
                things[i].x += things[i].vx * dt
                things[i].y += things[i].vy * dt
                things[i].turn += Double(things[i].vx) * Double(dt) * 1.4
            } else if phase == .playing { things[i].x -= speed * dt }
        }
        for t in things where t.flying && t.y >= floor { smash(t) }
        things.removeAll { $0.flying && ($0.y >= floor || $0.x > size.width + 80) }
        if let i = things.firstIndex(where: { !$0.flying && $0.x < Self.reach.lowerBound }) { arrive(i) }

        for i in bits.indices {
            bits[i].vy += 1300 * dt
            bits[i].x += bits[i].vx * dt
            bits[i].y += bits[i].vy * dt
        }
        // Whatever lands stays there, so the mess is your score.
        rubble += bits.filter { $0.y >= floor }.map { b in var b = b; b.y = floor + CGFloat.random(in: 0...30); return b }
        bits.removeAll { $0.y >= floor }
        if rubble.count > 260 { rubble.removeFirst(rubble.count - 260) }
    }

    func tap() {
        if paused { return }
        switch phase {
        case .ready: begin()
        case .over: if overFor > 0.6 { begin() }
        case .playing:
            guard rest == 0 else { return }
            pose = "swat"; poseFor = 0.16
            rest = 0.2
            guard let i = things.firstIndex(where: { !$0.flying && Self.reach.contains($0.x) }) else { rest = 0.42; return }
            let near = abs(things[i].x - 150) < 14
            things[i].flying = true
            things[i].vx = near ? 330 : CGFloat.random(in: 120...220)
            things[i].vy = near ? -820 : CGFloat.random(in: -520 ... -380)
            if things[i].kind == "fish" { say("Not the fish!"); buzz(1); return }
            score += near ? 2 : 1
            if near { say(["Whoosh!", "Perfect!", "Bye!", "Oops :)", "It slipped!"].randomElement()!) }
            buzz(near ? 1 : 0)
        }
    }
    func begin() {
        things = []; bits = []; rubble = []
        score = 0; lives = 3; next = 0.4; overFor = 0
        word = ""; wordFor = 0
        phase = .playing
    }
    private func arrive(_ i: Int) {
        let t = things.remove(at: i)
        if t.kind == "fish" {
            score += 3
            lives = min(3, lives + 1)
            pose = "happy"; poseFor = 0.7
            say("Yum!")
            return
        }
        lives -= 1
        pose = "worried"; poseFor = 0.6
        smash(Thing(kind: t.kind, x: t.x + 14, y: shelf - 20))
        buzz(2)
        if lives <= 0 {
            phase = .over
            overFor = 0
            Store.best = max(Store.best, score)
            word = ["Bonked by a \(t.kind == "books" ? "book" : t.kind).", "The \(t.kind) won.", "Nap time."].randomElement()!
        } else { say("Bonk!") }
    }
    private func say(_ s: String) { word = s; wordFor = 0.8 }
    private func smash(_ t: Thing) {
        let art = KnockArt.things[t.kind]!
        let colors = art.joined().filter { $0 != "." }
        for _ in 0..<14 {
            bits.append(Bit(x: t.x + .random(in: -12...12), y: t.y - .random(in: 2...16), vx: .random(in: -170...170), vy: .random(in: -330 ... -60),
                            color: colors.randomElement()!, size: [4, 4, 8].randomElement()!))
        }
    }
    private func buzz(_ level: Int) {
        #if canImport(UIKit)
        if level == 2 { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        else { UIImpactFeedbackGenerator(style: level == 1 ? .medium : .light).impactOccurred() }
        #endif
    }
}

enum KnockArt {
    static let palette: [Character: Color] = [
        "r": Color(hex: 0xD96459), "w": .ink, "g": Color(hex: 0x6FBF73), "t": Color(hex: 0xC27A52), "b": Color(hex: 0x5B8DEF),
        "y": Color(hex: 0xF2C14E), "k": Color(hex: 0x8A8D9B), "c": Color(hex: 0xA9DDF0), "o": .accent, "d": .bg, "p": Color(hex: 0xB58CE0),
    ]
    static let things: [String: [String]] = [
        "mug": [".rrrrrr..", ".rrrrrrrr", ".rwwrrr.r", ".rwwrrr.r", ".rrrrrrrr", ".rrrrrr.."],
        "plant": ["..g...g..", "g.gg.gg.g", ".ggggggg.", "..ggggg..", "...ggg...", ".ttttttt.", "..ttttt..", "..ttttt.."],
        "vase": ["..ppp..", "...p...", "..ppp..", ".ppppp.", "ppwwppp", "ppppppp", ".ppppp.", "..ppp.."],
        "books": [".yyyyyyyy.", ".ywwwwwwy.", "bbbbbbbbb.", "bwwwwwwwb.", "rrrrrrrrrr", "rwwwwwwwwr"],
        "lamp": ["..yyyy..", ".yyyyyy.", "yyyyyyyy", "...kk...", "...kk...", "...kk...", "..kkkk.."],
        "glass": ["c.....c", "c.....c", "cbbbbbc", "cbbbbbc", "cbbbbbc", "ccccccc"],
        "duck": ["...yyy..", "..ydyy..", "ooyyyy..", "...yyyyy", ".yyyyyyy", "..yyyyy."],
        "clock": [".r...r.", "..rrr..", ".rwdwr.", "rwwdwwr", "rwwddwr", ".rwwwr.", "..r.r.."],
        "fish": ["...cccc...c", ".ccccccc.cc", "cdcccccccc.", ".ccccccc.cc", "...cccc...c"],
    ]
    static func draw(_ ctx: GraphicsContext, _ kind: String, at p: CGPoint, turn: Double = 0, unit u: CGFloat = 5) {
        let art = things[kind]!
        let w = CGFloat(art[0].count) * u, h = CGFloat(art.count) * u
        var c = ctx
        c.translateBy(x: p.x.rounded(), y: (p.y - h / 2).rounded())
        c.rotate(by: .degrees(turn))
        for (j, row) in art.enumerated() {
            for (i, ch) in row.enumerated() where ch != "." {
                c.fill(Path(CGRect(x: CGFloat(i) * u - w / 2, y: CGFloat(j) * u - h / 2, width: u + (turn == 0 ? 0 : 0.5), height: u + (turn == 0 ? 0 : 0.5))), with: .color(palette[ch]!))
            }
        }
    }
}

/// Things slide along the shelf toward the cat. Tap to knock them off. That's it.
struct KnockItOff: View {
    /// A real chat that needs you. The game stops for it, but never jumps to it by itself.
    var waiting: String?
    var close: () -> Void
    @State var engine = KnockEngine()

    var body: some View {
        GeometryReader { geo in
            TimelineView(.animation) { t in
                let _ = { engine.paused = waiting != nil; engine.advance(to: t.date, in: geo.size) }()
                ZStack {
                    room()
                    CatView(pose: engine.pose, frame: engine.pose == "swat" ? 1 : Int(engine.clock * 1.6)).frame(width: 130, height: 110)
                        .position(x: 79, y: engine.shelf - 45)
                    words
                }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in if g.translation == .zero { engine.tap() } })
            }
            VStack {
                HStack {
                    Button(action: close) { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44).contentShape(Rectangle()) }.buttonStyle(.plain)
                    Spacer()
                }
                .padding(.horizontal, 10).padding(.top, 6)
                Spacer()
            }
            if let waiting { stop(waiting).frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .foregroundStyle(Color.ink)
        .background(Color(hex: 0x23263A).ignoresSafeArea())
        .onAppear { if UserDefaults.standard.bool(forKey: "game") { engine.begin() } } // for automated checks
    }

    private func room() -> some View {
        // Hand the drawing its own copies. SwiftUI redraws a Canvas only when what it is given changes,
        // and the engine is always the same object.
        let clock = engine.clock, shelf = engine.shelf, floor = engine.floor
        let things = engine.things, pieces = engine.rubble + engine.bits
        return Canvas { ctx, size in
            func box(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ c: Color) {
                ctx.fill(Path(CGRect(x: x.rounded(), y: y.rounded(), width: w.rounded(), height: h.rounded())), with: .color(c))
            }
            // Wallpaper stripes, then the window with a moon and slow clouds.
            for i in stride(from: CGFloat(0), to: size.width, by: 48) { box(i, 0, 24, size.height, Color(hex: 0x262A40)) }
            let wx = size.width * 0.5 - 20, wy = shelf - 330, ww: CGFloat = 176, wh: CGFloat = 184
            box(wx - 10, wy - 10, ww + 20, wh + 20, Color(hex: 0x6B4A3E))
            box(wx, wy, ww, wh, Color(hex: 0x141A33))
            for (i, s) in [(20, 30), (60, 110), (96, 24), (140, 130), (30, 150), (118, 90)].enumerated() {
                if Int(clock * 1.5 + CGFloat(i)) % 5 != 0 { box(wx + CGFloat(s.0), wy + CGFloat(s.1), 4, 4, .white.opacity(0.8)) }
            }
            for (j, half) in [2, 3, 4, 4, 3, 2].enumerated() { box(wx + 126 - CGFloat(half) * 6, wy + 34 + CGFloat(j) * 6, CGFloat(half) * 12, 6, Color(hex: 0xF7EBC8)) }
            var pane = ctx
            pane.clip(to: Path(CGRect(x: wx, y: wy, width: ww, height: wh)))
            for (k, y) in [CGFloat(64), 118].enumerated() {
                let x = (clock * (k == 0 ? 9 : 6) + CGFloat(k) * 90).truncatingRemainder(dividingBy: ww + 90) - 80
                pane.fill(Path(CGRect(x: (wx + x).rounded(), y: wy + y, width: 72, height: 12)), with: .color(Color(hex: 0x3A4468)))
                pane.fill(Path(CGRect(x: (wx + x + 16).rounded(), y: wy + y - 8, width: 36, height: 8)), with: .color(Color(hex: 0x3A4468)))
            }
            box(wx + ww / 2 - 4, wy, 8, wh, Color(hex: 0x6B4A3E))
            box(wx, wy + wh / 2 - 4, ww, 8, Color(hex: 0x6B4A3E))
            // Shelf, floor and everything you have broken so far.
            box(0, shelf, size.width, 14, Color(hex: 0xA86F4E))
            box(0, shelf + 14, size.width, 5, Color(hex: 0x7A4E38))
            for x in [size.width * 0.18, size.width * 0.8] { box(x, shelf + 19, 12, 30, Color(hex: 0x7A4E38)) }
            box(0, floor - 6, size.width, size.height - floor + 60, Color(hex: 0x3B2D35))
            box(0, floor - 6, size.width, 5, Color(hex: 0x4E3B43))
            for b in pieces { box(b.x, b.y - b.size, b.size, b.size, KnockArt.palette[b.color]!) }
            for t in things { KnockArt.draw(ctx, t.kind, at: CGPoint(x: t.x, y: t.y), turn: t.turn) }
        }
        .ignoresSafeArea()
    }

    private var words: some View {
        VStack(spacing: 6) {
            Text("\(engine.score)").font(.system(size: 44, weight: .heavy, design: .monospaced))
            Text(String(repeating: "♥", count: max(0, engine.lives))).font(.system(size: 18)).foregroundStyle(Color.bad).frame(height: 22)
            if engine.phase == .playing {
                Text(engine.wordFor > 0 ? engine.word : " ").font(.system(size: 18, weight: .bold, design: .monospaced)).foregroundStyle(Color.accent)
            }
            Spacer()
            if engine.phase != .playing {
                VStack(spacing: 6) {
                    Text(engine.phase == .ready ? "KNOCK IT OFF" : engine.word).font(.system(size: 24, weight: .heavy, design: .monospaced)).multilineTextAlignment(.center)
                    Text(engine.phase == .ready ? "Tap to swat. Let the fish come to you." : "Best \(Store.best). Tap to go again.")
                        .font(.system(size: 14, design: .monospaced)).foregroundStyle(Color.dim).multilineTextAlignment(.center)
                }
                .padding(.horizontal, 20).padding(.bottom, 110)
            }
        }
        .padding(.top, 14)
    }

    private func stop(_ chat: String) -> some View {
        VStack(spacing: 14) {
            Text("Paused").font(.title2.bold())
            Text("\(chat) needs you.").multilineTextAlignment(.center)
            Button(action: close) {
                Text("Go and answer").font(.headline).foregroundStyle(Color.bg).frame(maxWidth: .infinity, minHeight: 48)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.ink))
            }
            .buttonStyle(.plain)
        }
        .padding(22).frame(width: 310)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.panel))
        .shadow(radius: 20)
    }
}
