import Foundation

/// The rules of the platformer, with no drawing in them. Distances are in tiles, y points down.
struct HopWorld {
    static let rows = 12
    static let ground = 10 // the row whose top the cat stands on

    enum Tile: Character { case empty = ".", solid = "#", ledge = "=", cactus = "^" }
    enum Phase { case playing, cleared }
    struct Input { var left = false, right = false, jump = false }
    struct Fish { var x: Double, y: Double, taken = false }
    struct Vacuum { var x: Double, y: Double, dir: Double, flat: Double = 0, gone = false }
    struct Puff { var x: Double, y: Double, vx: Double, vy: Double, life: Double }

    var level: Int
    var tiles: [[Tile]] // [row][column]
    var width: Int
    var fish: [Fish] = []
    var vacuums: [Vacuum] = []
    var puffs: [Puff] = []
    var box: Double // where the cardboard box is

    // The cat: x is its middle, y its feet.
    var x = 2.5, y = Double(ground), vx = 0.0, vy = 0.0
    var facing = 1.0
    var grounded = true
    var phase = Phase.playing
    var clock = 0.0
    var clearedFor = 0.0
    var hurtFor = 0.0
    var caught = 0
    var falls = 0
    /// Things that just happened, for sounds and buzzes.
    var events: [String] = []

    private var safe = (x: 2.5, y: Double(ground))
    private var coyote = 0.0
    private var buffered = 0.0
    private var heldJump = false
    private var rising = false

    static let half = 0.34, tall = 0.86
    static let run = 6.2, gravity = 46.0, leap = 15.8

    // MARK: Levels

    /// Every piece starts and ends on flat ground, so they fit together in any order. `v` is a vacuum, `o` a fish.
    static let pieces: [(level: Int, rows: [String])] = [
        (1, ["............", "............", "............", "............", "...o.o.o....", "............", "############", "############"]),
        (1, ["............", "............", "............", "....oo......", "............", "............", "####..######", "####..######"]),
        (1, ["............", "............", "............", "....oo......", "....##......", "..######....", "############", "############"]),
        (1, ["............", "............", "...ooo......", "............", "..=====.....", "............", "############", "############"]),
        (1, ["............", "............", "............", "............", "............", "......v.....", "############", "############"]),
        (2, ["............", "............", "............", ".....oo.....", "............", "............", "####...#####", "####...#####"]),
        (2, ["..............", "..............", "....o...o.....", "..............", "...===.===....", "..............", "##..........##", "##..........##"]),
        (2, ["............", "............", "............", "....o.......", "............", "....^.......", "############", "############"]),
        (2, ["..............", ".......oo.....", "..............", "......====....", "..............", "..===.........", "##############", "##############"]),
        (3, ["............", "............", "............", "............", "....#..o....", "....#...v...", "############", "############"]),
        (3, ["..............", "..............", "......o.......", "..............", "....#####.....", "...######.v...", "##############", "##############"]),
        (3, ["............", "............", "............", "...o....o...", "............", "...^....^...", "############", "############"]),
        (4, ["................", "................", ".....o..........", "..........oo....", "....===.........", ".........===....", "###...........##", "###...........##"]),
        (4, ["..............", "..............", "..............", ".....o..o.....", "..............", "....^^..v.....", "##############", "##############"]),
        (5, ["................", "........o.......", "................", ".......==.......", "...==......==...", "................", "##............##", "##............##"]),
    ]

    static func piece(_ rows: [String]) -> [String] {
        Array(repeating: String(repeating: ".", count: rows[0].count), count: Self.rows - rows.count) + rows
    }

    init(level: Int) {
        // The same level number always gives the same level.
        var seed = UInt64(level) &* 0x9E3779B97F4A7C15 | 1
        func roll(_ n: Int) -> Int {
            seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17
            return Int(seed >> 33) % n
        }
        let pool = Self.pieces.indices.filter { Self.pieces[$0].level <= max(1, level) }
        var order: [Int] = []
        for _ in 0..<min(12, 4 + level) {
            var pick = pool[roll(pool.count)]
            if pick == order.last { pick = pool[(pool.firstIndex(of: pick)! + 1) % pool.count] }
            order.append(pick)
        }
        self.init(level: level, order: order)
    }

    init(level: Int, order: [Int]) {
        self.level = level
        let pad = Self.piece(["......", "......"].map { $0.replacingOccurrences(of: ".", with: "#") })
        let parts = [pad] + order.map { Self.piece(Self.pieces[$0].rows) } + [pad]
        tiles = (0..<Self.rows).map { r in parts.flatMap { Array($0[r]) }.map { Tile(rawValue: $0) ?? .empty } }
        width = tiles[0].count
        box = Double(width) - 2.5
        var column = 0
        for p in parts {
            for (r, line) in p.enumerated() {
                for (c, ch) in line.enumerated() {
                    let cx = Double(column + c) + 0.5
                    if ch == "o" { fish.append(Fish(x: cx, y: Double(r) + 0.5)) }
                    if ch == "v" { vacuums.append(Vacuum(x: cx, y: Double(r) + 1, dir: -1)) }
                }
            }
            column += p[0].count
        }
    }

    func tile(_ column: Int, _ row: Int) -> Tile {
        if column < 0 || column >= width { return .solid }
        if row < 0 || row >= Self.rows { return .empty }
        return tiles[row][column]
    }

    // MARK: Moving on

    /// Always in small equal steps, so a slow phone plays the same game.
    static let step = 1.0 / 120

    mutating func tick(_ input: Input) {
        let dt = Self.step
        clock += dt
        for i in puffs.indices {
            puffs[i].vy += 20 * dt
            puffs[i].x += puffs[i].vx * dt
            puffs[i].y += puffs[i].vy * dt
            puffs[i].life -= dt
        }
        puffs.removeAll { $0.life <= 0 }
        for i in vacuums.indices { moveVacuum(i, dt) }
        vacuums.removeAll { $0.gone }
        hurtFor = max(0, hurtFor - dt)
        if phase == .cleared { clearedFor += dt }

        let playing = phase == .playing
        let want = playing ? (input.right ? 1.0 : 0) - (input.left ? 1.0 : 0) : 0
        let pull = (want == 0 ? 60.0 : 48.0) * (grounded ? 1 : 0.75) * dt
        let goal = want * Self.run
        vx = vx < goal ? min(goal, vx + pull) : max(goal, vx - pull)
        if want != 0 { facing = want }

        // Forgiving jumps: slightly late off an edge, or slightly early before landing, both count.
        if input.jump && !heldJump && playing { buffered = 0.12 }
        heldJump = input.jump
        coyote = grounded ? 0.09 : max(0, coyote - dt)
        buffered = max(0, buffered - dt)
        if buffered > 0 && coyote > 0 {
            vy = -Self.leap
            buffered = 0; coyote = 0
            grounded = false; rising = true
            events.append("jump")
        }
        if rising && !input.jump && vy < 0 { vy *= 0.5; rising = false } // a short tap is a short hop
        if vy >= 0 { rising = false }
        vy = min(19, vy + Self.gravity * dt)

        slide(vx * dt)
        fall(vy * dt)
        if grounded { rememberSafeSpot() }
        if playing { touch() }
        if y > Double(Self.rows) + 1.5 { oops() }
    }

    private func blocked(_ x: Double, _ y: Double) -> Bool {
        for c in Int(floor(x - Self.half))...Int(floor(x + Self.half - 1e-9)) {
            for r in Int(floor(y - Self.tall))...Int(floor(y - 1e-9)) where tile(c, r) == .solid { return true }
        }
        return false
    }

    private mutating func slide(_ dx: Double) {
        if !blocked(x + dx, y) { x += dx; return }
        if dx > 0 { x = floor(x + dx + Self.half) - Self.half - 1e-6 } else if dx < 0 { x = ceil(x + dx - Self.half) + Self.half + 1e-6 }
        vx = 0
    }

    private mutating func fall(_ dy: Double) {
        let was = y
        let next = y + dy
        grounded = false
        if dy >= 0 {
            let row = Int(floor(next))
            for c in Int(floor(x - Self.half))...Int(floor(x + Self.half - 1e-9)) {
                let t = tile(c, row)
                // Ledges only hold the cat when it comes from above.
                if (t == .solid || t == .ledge) && was <= Double(row) + 1e-6 {
                    if vy > 9 { dust(4) }
                    y = Double(row)
                    vy = 0
                    grounded = true
                    return
                }
            }
            y = next
        } else if blocked(x, next) {
            y = floor(next - Self.tall) + 1 + Self.tall
            vy = 0
        } else { y = next }
    }

    private mutating func moveVacuum(_ i: Int, _ dt: Double) {
        if vacuums[i].flat > 0 {
            vacuums[i].flat -= dt
            if vacuums[i].flat <= 0 { vacuums[i].gone = true }
            return
        }
        let v = vacuums[i]
        let ahead = v.x + v.dir * 0.45
        let floorTile = tile(Int(floor(ahead)), Int(v.y)), wall = tile(Int(floor(ahead)), Int(v.y) - 1)
        if wall != .empty || floorTile == .empty || floorTile == .cactus { vacuums[i].dir *= -1 }
        else { vacuums[i].x += v.dir * 1.5 * dt }
    }

    private mutating func touch() {
        for i in fish.indices where !fish[i].taken && abs(fish[i].x - x) < 0.7 && abs(fish[i].y - (y - 0.45)) < 0.75 {
            fish[i].taken = true
            caught += 1
            events.append("fish")
        }
        for i in vacuums.indices where vacuums[i].flat == 0 && abs(vacuums[i].x - x) < 0.72 {
            let top = vacuums[i].y - 0.55
            guard y > top && y - Self.tall < vacuums[i].y else { continue }
            if vy > 0 && y < vacuums[i].y - 0.05 {
                vacuums[i].flat = 0.35
                vy = -11
                grounded = false
                events.append("stomp")
                dust(8)
            } else { return oops() }
        }
        for c in Int(floor(x - 0.2))...Int(floor(x + 0.2)) {
            for r in Int(floor(y - Self.tall * 0.8))...Int(floor(y - 0.05)) where tile(c, r) == .cactus && y > Double(r) + 0.3 { return oops() }
        }
        if x > box - 0.5 && y > Double(Self.ground) - 1.2 {
            phase = .cleared
            clearedFor = 0
            events.append("clear")
        }
    }

    /// No lives to lose. The cat goes back to the last calm bit of ground.
    private mutating func oops() {
        dust(10)
        falls += 1
        events.append("oops")
        x = safe.x; y = safe.y
        vx = 0; vy = 0
        hurtFor = 0.8
        buffered = 0
        grounded = true
    }

    private mutating func rememberSafeSpot() {
        let c = Int(floor(x)), r = Int(y)
        guard phase == .playing, ((c - 1)...(c + 1)).allSatisfy({ tile($0, r) == .solid && tile($0, r - 1) == .empty }),
              !vacuums.contains(where: { abs($0.x - x) < 3.5 }) else { return }
        safe = (Double(c) + 0.5, y)
    }

    private mutating func dust(_ n: Int) {
        for i in 0..<n {
            let a = Double(i) / Double(max(1, n - 1)) * 2 - 1
            puffs.append(Puff(x: x + a * 0.3, y: y - 0.05, vx: a * 3.5, vy: -2 - Double(i % 3), life: 0.35))
        }
    }

    /// A simple player: run right, and jump when something is in the way. Used behind the title and in tests.
    func autopilot() -> Input {
        var i = Input(right: true)
        let feet = Int(floor(y - 0.01)), here = Int(floor(x))
        let near = (1...2).contains { tile(here + $0, feet) == .solid || tile(here + $0, feet) == .cactus }
        let gap = grounded && (tile(Int(floor(x + 0.75)), Int(y)) == .empty)
        let pest = vacuums.contains { $0.flat == 0 && $0.x > x && $0.x - x < 2.1 && abs($0.y - y) < 1 }
        if grounded { i.jump = (near || gap || pest) && !heldJump } else { i.jump = vy < 0 }
        return i
    }
}
