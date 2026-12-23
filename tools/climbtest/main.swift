// Plays the climbing game many times without a phone, to prove there is always a way up.
import Foundation

var bad = 0
var heights: [Double] = []
for seed in 1...300 {
    var w = ClimbWorld(seed: UInt64(seed))
    w.view = 16 + Double(seed % 5)
    var lasting: [Double: Bool] = [:]
    var t = 0
    while !w.over && w.top < 400 && t < 120 * 600 {
        w.tick(w.autopilot())
        w.events = []
        t += 1
        if t % 60 == 0 { for s in w.shelves where s.kind != .cardboard { lasting[s.y] = true } }
        if w.x.isNaN || w.x < 0 || w.x > 10 || w.shelves.count > 60 { bad += 1; print("seed \(seed): broke at \(w.x), \(w.y)"); break }
    }
    if !w.over && w.top < 400 { bad += 1; print("seed \(seed): stuck at \(w.top)") }
    heights.append(w.top)
    // One jump reaches 4.8 high. Leave a clear margin.
    let ys = lasting.keys.sorted()
    for (a, b) in zip(ys, ys.dropFirst()) where b - a > 3.9 { bad += 1; print("seed \(seed): a gap of \(b - a) at \(a)") }
}
heights.sort()
print("reached: worst \(Int(heights[0])), middle \(Int(heights[150])), all the way to 400: \(heights.filter { $0 >= 400 }.count) of 300")
if heights[150] < 150 { bad += 1; print("too hard for the automatic player") }
// Doing nothing, or leaning on one side, must end in a normal way too.
for steer in [0.0, 1, -1] {
    var w = ClimbWorld(seed: 9), t = 0
    while !w.over && t < 120 * 120 { w.tick(steer); w.events = []; t += 1 }
    print("steer \(steer): height \(Int(w.top)), \(w.over ? "fell" : "still bouncing") after \(t / 120)s")
}
print(bad == 0 ? "ALL GOOD" : "\(bad) PROBLEMS")
exit(bad == 0 ? 0 : 1)
