import Foundation

/// The rules of the climbing game, with no drawing in them, so an automatic player can test them.
/// The field is 10 wide and endless. `y` grows upwards and is where the cat's feet are.
struct ClimbWorld {
    enum Kind { case shelf, sliding, cardboard, yarn }
    struct Shelf { var x: Double, y: Double, half: Double, kind: Kind, speed = 0.0, broken = 0.0 }
    struct Cucumber { var x: Double, y: Double, speed: Double, hit = false }
    struct Puff { var x: Double, y: Double, vx: Double, vy: Double, life: Double }

    static let width = 10.0, step = 1.0 / 120
    static let gravity = 30.0, leap = 17.0, boost = 29.0, run = 10.0

    var x = 5.0, y = 0.0, vx = 0.0, vy = leap
    var facing = 1.0
    var clock = 0.0
    /// How much of the tower fits on the screen, and the height of the screen's bottom edge.
    var view = 18.0, camera = -3.0
    var top = 0.0
    var over = false
    var overFor = 0.0
    var hurt = false
    var landed = 1.0 // time since the last bounce
    var shelves: [Shelf] = [Shelf(x: 5, y: 0, half: 5, kind: .shelf)]
    var cucumbers: [Cucumber] = []
    var puffs: [Puff] = []
    /// What just happened, for the vibrations: jump, boost, crunch, oops, over.
    var events: [String] = []
    var score: Int { Int(top * 10) }
    private var built = 0.0
    private var seed: UInt64

    init(seed: UInt64) {
        self.seed = seed &* 0x9E3779B97F4A7C15 | 1
        build()
    }

    private mutating func roll(_ r: ClosedRange<Double>) -> Double {
        seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
        return r.lowerBound + (r.upperBound - r.lowerBound) * Double(seed >> 11) / Double(1 << 53)
    }

    /// Adds shelves above the screen. Every shelf that lasts is within one jump of the last such shelf, so there is always a way up.
    private mutating func build() {
        while built < camera + view + 8 {
            let hard = min(1, built / 220)
            let last = built
            built += roll((1.5 + hard * 0.9)...(2.3 + hard * 1.2))
            let half = 1.05 - hard * 0.25
            let x = roll(half...(Self.width - half))
            let luck = roll(0...1)
            var s = Shelf(x: x, y: built, half: half, kind: .shelf)
            if luck < 0.07 && built > 12 { s.kind = .yarn }
            else if luck < 0.07 + hard * 0.5 { s.kind = .sliding; s.speed = roll(1.4...(2 + hard * 1.6)) * (roll(0...1) < 0.5 ? -1 : 1) }
            shelves.append(s)
            // Never under the way up.
            cucumbers.removeAll { s.y - $0.y < 5 && (s.kind == .sliding || abs(Self.way($0.x, x)) < 2.6) }
            // Extras: a second way up that only holds once, and now and then something no cat likes.
            let beside = Self.wrap(x + 5 + roll(-1...1))
            let clear = !shelves.contains { $0.y < built && built - $0.y < 5 && ($0.kind == .sliding || abs(Self.way($0.x, beside)) < 2.2) }
            if roll(0...1) < 0.35 {
                shelves.append(Shelf(x: min(max(beside, half), Self.width - half), y: last + (built - last) * 0.5, half: half, kind: .cardboard))
            } else if clear && built > 45 && s.kind == .shelf && roll(0...1) < 0.15 + hard * 0.35 {
                cucumbers.append(Cucumber(x: beside, y: built + 0.4, speed: 0))
            }
        }
    }

    static func wrap(_ x: Double) -> Double { x < 0 ? x + width : x >= width ? x - width : x }
    /// The shortest way from one place to another, as you can leave one side and come in on the other.
    static func way(_ from: Double, _ to: Double) -> Double {
        let d = to - from
        return d > width / 2 ? d - width : d < -width / 2 ? d + width : d
    }

    /// Always in small equal steps, so a slow phone plays the same game. `steer` goes from -1, left, to 1, right.
    mutating func tick(_ steer: Double) {
        let dt = Self.step
        clock += dt
        landed += dt
        for i in puffs.indices {
            puffs[i].vy -= 14 * dt
            puffs[i].x += puffs[i].vx * dt
            puffs[i].y += puffs[i].vy * dt
            puffs[i].life -= dt
        }
        puffs.removeAll { $0.life <= 0 }
        for i in shelves.indices {
            if shelves[i].kind == .sliding {
                shelves[i].x += shelves[i].speed * dt
                let s = shelves[i]
                if s.x < s.half { shelves[i].speed = abs(s.speed) } else if s.x > Self.width - s.half { shelves[i].speed = -abs(s.speed) }
            }
            if shelves[i].broken > 0 { shelves[i].broken += dt }
        }
        if over { overFor += dt; return }

        let push = min(1, max(-1, steer))
        vx += (push * Self.run - vx) * min(1, dt * 11)
        if abs(vx) > 0.8 { facing = vx < 0 ? -1 : 1 }
        x = Self.wrap(x + vx * dt)
        let before = y
        vy -= Self.gravity * dt
        y += vy * dt

        if !hurt && vy < 0 {
            for i in shelves.indices where shelves[i].broken == 0 {
                let s = shelves[i]
                guard before >= s.y, y <= s.y, abs(Self.way(x, s.x)) < s.half + 0.35 || s.half >= 5 else { continue }
                y = s.y
                vy = s.kind == .yarn ? Self.boost : Self.leap
                landed = 0
                if s.kind == .cardboard { shelves[i].broken = dt; puff(s.x, s.y, 9) } else { puff(x, y, 3) }
                events.append(s.kind == .yarn ? "boost" : s.kind == .cardboard ? "crunch" : "jump")
                break
            }
        }
        if !hurt {
            for i in cucumbers.indices where !cucumbers[i].hit {
                let c = cucumbers[i]
                guard abs(Self.way(x, c.x)) < 0.85, y < c.y + 0.7, y + 1.1 > c.y else { continue }
                if vy < 0 && before > c.y + 0.35 { // landing on it is fine
                    cucumbers[i].hit = true
                    vy = Self.leap
                    landed = 0
                    events.append("crunch")
                    puff(c.x, c.y, 8)
                } else if vy < Self.leap { // a yarn boost bowls straight past
                    hurt = true
                    vy = 7
                    events.append("oops")
                }
            }
        }
        top = max(top, y)
        camera = max(camera, y - view * 0.48)
        build()
        let floor = camera - 3
        shelves.removeAll { $0.y < floor || $0.broken > 0.5 }
        cucumbers.removeAll { $0.y < floor || $0.hit }
        if y < camera - 1.6 { over = true; events.append("over") }
    }

    private mutating func puff(_ x: Double, _ y: Double, _ n: Int) {
        for _ in 0..<n { puffs.append(Puff(x: x + roll(-0.6...0.6), y: y, vx: roll(-3...3), vy: roll(0...3), life: roll(0.2...0.45))) }
    }

    /// Plays by itself behind the title and in the tests: aims for the highest shelf it can still reach.
    func autopilot() -> Double {
        let peak = y + (vy > 0 ? vy * vy / (2 * Self.gravity) : 0)
        // Bolder at some times than others, so it never repeats one hopeless jump for ever.
        let nerve = [0.65, 0.85, 0.5, 0.75][Int(clock / 3) % 4]
        var best: (Double, Double)?
        for s in shelves where s.broken == 0 && s.y < peak - (vy > 0 ? 0.4 : 0) {
            // The time until the feet come down to that shelf.
            let root = vy * vy + 2 * Self.gravity * (y - s.y)
            guard root >= 0 else { continue }
            let time = (vy + root.squareRoot()) / Self.gravity
            let there = s.kind == .sliding ? min(max(s.x + s.speed * time, s.half), Self.width - s.half) : s.x
            let d = Self.way(x, there)
            guard abs(d) < max(0, time - 0.12) * Self.run * nerve + s.half else { continue }
            let worry = cucumbers.contains { abs(Self.way($0.x, there)) < 2 && abs($0.y - s.y) < 2.5 }
            let worth = s.y - (s.kind == .cardboard ? 1.5 : 0) - (worry ? 1.5 : 0) + (s.kind == .yarn ? 3 : 0)
            if best == nil || worth > best!.0 { best = (worth, d) }
        }
        guard let d = best?.1 else { return 0 }
        return max(-1, min(1, (d - vx * 0.08) * 1.6))
    }
}
