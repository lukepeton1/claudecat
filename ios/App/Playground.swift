import SwiftUI
import UIKit

/// The cat wanders about. Tap to make it hop; grab it and throw it.
struct Playground: View {
    var pose: String
    @State private var pos = CGPoint.zero
    @State private var vel = CGVector.zero
    @State private var held = false
    @State private var target: CGFloat?
    @State private var mood: String?
    @State private var moodEnds = Date.distantPast
    @State private var frame = 0
    @State private var ticks = 0

    private let size = CGSize(width: 130, height: 110)
    private let timer = Timer.publish(every: 1.0 / 60, on: .main, in: .common).autoconnect()

    var body: some View {
        GeometryReader { geo in
            let floor = geo.size.height - size.height / 2
            CatView(pose: shown, frame: frame)
                .frame(width: size.width, height: size.height)
                .scaleEffect(x: shown == "walk" && vel.dx < 0 ? -1 : 1, y: 1)
                .contentShape(Rectangle())
                .position(pos)
                .gesture(
                    DragGesture(minimumDistance: 4, coordinateSpace: .named("play"))
                        .onChanged { g in held = true; target = nil; pos = g.location; vel = .zero }
                        .onEnded { g in
                            held = false
                            vel = CGVector(dx: (g.predictedEndLocation.x - g.location.x) / 14,
                                           dy: (g.predictedEndLocation.y - g.location.y) / 14)
                        }
                )
                .onTapGesture {
                    vel.dy = -11
                    feel("happy", 1.2)
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                }
                .onAppear { pos = CGPoint(x: geo.size.width / 2, y: floor) }
                .onReceive(timer) { _ in step(width: geo.size.width, floor: floor) }
        }
        .coordinateSpace(name: "play")
    }

    private var shown: String {
        if held { return "confused" }
        if let mood { return mood }
        return target == nil ? pose : "walk"
    }

    private func feel(_ m: String, _ seconds: Double) { mood = m; moodEnds = Date().addingTimeInterval(seconds) }

    private let thud = UIImpactFeedbackGenerator(style: .heavy)
    /// The harder it hits, the harder you feel it. Strolling into a wall is silent.
    private func slam(_ speed: CGFloat) {
        guard abs(speed) > 3 else { return }
        thud.impactOccurred(intensity: min(1, 0.3 + abs(speed) / 35))
        thud.prepare()
        feel("worried", 0.4)
    }

    private func step(width: CGFloat, floor: CGFloat) {
        ticks += 1
        let rate = shown == "walk" ? 10 : shown == "sleep" ? 45 : 24
        if ticks % rate == 0 { frame += 1 }
        if Date() > moodEnds { mood = nil }
        if held { return }
        let half = size.width / 2
        if pos.y < floor || vel.dy < 0 {
            vel.dy += 0.6
        }
        pos.x += vel.dx
        pos.y += vel.dy
        if pos.x < half || pos.x > width - half { slam(vel.dx); vel.dx = -vel.dx * 0.6; pos.x = min(max(pos.x, half), width - half) }
        if pos.y < 0 { slam(vel.dy); pos.y = 0; vel.dy = 0 }
        if pos.y >= floor {
            pos.y = floor
            if vel.dy > 6 { slam(vel.dy); vel.dy = -vel.dy * 0.35; feel("worried", 0.6) } else { vel.dy = 0 }
            if let t = target {
                vel.dx = t > pos.x ? 1.2 : -1.2
                if abs(t - pos.x) < 3 { target = nil; vel.dx = 0 }
            } else {
                vel.dx *= 0.85
                // Now and then, go somewhere else; a long quiet spell ends in a nap.
                if ticks % 360 == 0 && pose == "sit" {
                    if Bool.random() { target = CGFloat.random(in: half...max(half, width - half)) }
                    else { feel("sleep", 5) }
                }
            }
        }
    }
}
