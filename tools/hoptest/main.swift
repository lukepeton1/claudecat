// Plays every piece and the first levels by searching through button presses, to prove each can be finished.
import Foundation

struct Node { var world: HopWorld; var cost: Int }
let moves: [HopWorld.Input] = [.init(right: true, jump: true), .init(right: true), .init(), .init(left: true), .init(left: true, jump: true), .init(jump: true)]

func solve(_ start: HopWorld, limit: Int = 120000) -> (Bool, Double) {
    var buckets: [Int: [HopWorld]] = [:]
    func rank(_ w: HopWorld) -> Int { Int((w.box - w.x) * 2 + w.clock * 3) }
    buckets[rank(start)] = [start]
    var seen = Set<String>(), tried = 0, far = 0.0
    while let k = buckets.keys.min(), tried < limit {
        let w = buckets[k]!.removeLast()
        if buckets[k]!.isEmpty { buckets[k] = nil }
        for m in moves {
            var n = w
            for _ in 0..<12 { n.tick(m); if n.phase == .cleared { return (true, n.x) } }
            tried += 1
            if n.falls > 0 { continue }
            far = max(far, n.x)
            let key = "\(Int(n.x * 3)),\(Int(n.y * 3)),\(Int(n.vy / 3)),\(Int(n.vx / 3)),\(n.grounded),\(Int(n.clock * 2) % 8)"
            if seen.insert(key).inserted { buckets[rank(n), default: []].append(n) }
        }
    }
    return (false, far)
}

var bad = 0
for i in HopWorld.pieces.indices {
    let rows = HopWorld.pieces[i].rows
    if Set(rows.map(\.count)).count != 1 { print("piece \(i): rows differ in length"); bad += 1; continue }
    let (ok, far) = solve(HopWorld(level: 1, order: [i]))
    if !ok { bad += 1 }
    print("piece \(i): \(ok ? "ok" : "CANNOT BE FINISHED, reached \(String(format: "%.1f", far))")")
}
for l in 1...25 {
    let w = HopWorld(level: l)
    let (ok, far) = solve(w)
    if !ok { bad += 1; print("level \(l): CANNOT BE FINISHED, reached \(far) of \(w.width)") }
}
print("levels 1-25 checked")
// Mashing buttons at random must never get the cat stuck in a wall or off the map.
var rng = SystemRandomNumberGenerator()
for l in 1...10 {
    var w = HopWorld(level: l)
    for _ in 0..<4000 {
        let m = moves.randomElement(using: &rng)!
        for _ in 0..<10 { w.tick(m) }
        let inside = w.tile(Int(floor(w.x)), Int(floor(w.y - 0.4))) == .solid
        if inside || w.x < 0 || w.x > Double(w.width) || w.y > 14 || w.x.isNaN { bad += 1; print("level \(l): cat ended up at \(w.x), \(w.y)"); break }
    }
}
// How far the simple autopilot gets, for the title screen.
var auto = HopWorld(level: 1); var t = 0
while auto.phase == .playing && t < 120 * 90 { auto.tick(auto.autopilot()); t += 1 }
print("autopilot level 1: \(auto.phase == .cleared ? "finished" : "stopped at \(Int(auto.x)) of \(auto.width)") in \(t / 120)s, \(auto.falls) falls, \(auto.caught) fish")
print(bad == 0 ? "ALL GOOD" : "\(bad) PROBLEMS")
exit(bad == 0 ? 0 : 1)
