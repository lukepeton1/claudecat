import SwiftUI
import UIKit

/// Everything waiting for you, as a stack of cards. Swipe one away, or answer it and the next slides up.
struct Deck: View {
    @ObservedObject var model: Model
    @Binding var hidden: Bool
    var finished: () -> Void

    @State private var cards: [Prompt] = []
    @State private var gone: Set<String> = [] // answered here, while the PC catches up
    @State private var busy: String?
    @State private var error: String?
    @State private var stamp: Stamp?
    @State private var drag: CGSize = .zero
    @State private var sideways: Bool?
    @State private var exit: CGSize?
    @State private var shake: CGFloat = 0

    /// Automated checks slow the animations down enough to photograph them.
    private let pace = UserDefaults.standard.bool(forKey: "demo") ? 6.0 : 1.0

    var body: some View {
        ZStack {
            if !hidden && !cards.isEmpty {
                Color.black.opacity(0.35).ignoresSafeArea().transition(.opacity)
                VStack(spacing: 8) {
                    bar
                    stack
                }
                .padding(.horizontal, 14).padding(.bottom, 8)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .onAppear { sync(); demo() }
        .onChange(of: model.state?.prompts) { _, _ in sync() }
        .onChange(of: model.focus) { _, id in bringForward(id) }
    }

    private var bar: some View {
        HStack {
            Text(cards.count == 1 ? "1 waiting" : "\(cards.count) waiting").font(.subheadline.weight(.semibold)).foregroundStyle(Color.dim)
                .contentTransition(.numericText())
            Spacer()
            Button { hide() } label: {
                Image(systemName: "chevron.down").font(.headline).frame(width: 44, height: 36).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Hide for now")
        }
        .padding(.leading, 6)
    }

    private var stack: some View {
        let lift = min(1, abs((exit ?? drag).width) / 220 + abs(exit?.height ?? 0) / 500)
        return ZStack(alignment: .top) {
            ForEach(Array(cards.prefix(3).enumerated()), id: \.element.id) { i, p in
                let depth = i == 0 ? 0 : CGFloat(i) - lift
                PromptCard(prompt: p, busy: busy == p.id, error: i == 0 ? error : nil) { a, kind in resolve(p, a, kind) }
                    .overlay { if i == 0, let stamp { StampView(stamp: stamp, pace: pace) } }
                    .overlay(alignment: drag.width > 0 ? .topLeading : .topTrailing) { if i == 0 { swipeLabel(p) } }
                    .overlay { if i > 0 { RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.black.opacity(0.22 * depth)) } }
                    .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
                    .scaleEffect(1 - depth * 0.055, anchor: .top)
                    .offset(y: -depth * 13)
                    .offset(i == 0 ? (exit ?? CGSize(width: drag.width + shake, height: 0)) : .zero)
                    .rotationEffect(.degrees(i == 0 ? Double((exit ?? drag).width) / 28 : 0), anchor: .bottom)
                    .allowsHitTesting(i == 0 && busy == nil)
                    .zIndex(-Double(i))
                    .transition(.asymmetric(insertion: .move(edge: .bottom).combined(with: .opacity), removal: .opacity))
            }
        }
        .padding(.top, cards.count > 2 ? 26 : cards.count > 1 ? 13 : 0)
        .simultaneousGesture(swipe)
    }

    // MARK: Swiping

    private var swipe: some Gesture {
        DragGesture(minimumDistance: 16)
            .onChanged { g in
                guard busy == nil else { return }
                // Up and down still scrolls the card.
                if sideways == nil { sideways = abs(g.translation.width) > abs(g.translation.height) * 1.2 }
                if sideways == true { drag = CGSize(width: g.translation.width, height: 0) }
            }
            .onEnded { g in
                let across = sideways == true
                sideways = nil
                guard across, busy == nil, let p = cards.first else { return }
                let x = g.predictedEndTranslation.width
                if abs(x) < 190 { withAnimation(.spring(response: 0.35, dampingFraction: 0.7)) { drag = .zero }; return }
                let off = CGSize(width: x > 0 ? 620 : -620, height: 30)
                if p.kind == "done" { dismiss(p, off) } else { later(off) }
            }
    }
    private func swipeLabel(_ p: Prompt) -> some View {
        let seen: Double = exit == nil ? min(1, max(0, Double(abs(drag.width) - 40) / 80)) : 0
        return Text(p.kind == "done" ? "Dismiss" : "Later").font(.headline).foregroundStyle(Color.bg)
            .padding(.horizontal, 14).padding(.vertical, 8).background(Capsule().fill(Color.ink))
            .padding(18).opacity(seen)
    }

    /// Swiping never answers a question. It only puts it behind the others, or out of the way.
    private func later(_ off: CGSize) {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        Task {
            withAnimation(.easeOut(duration: 0.2)) { exit = off }
            try? await Task.sleep(for: .seconds(0.2))
            if cards.count > 1 {
                withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { cards.append(cards.removeFirst()); reset() }
            } else { hide() }
        }
    }
    private func dismiss(_ p: Prompt, _ off: CGSize) {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        busy = p.id
        gone.insert(p.id)
        Task {
            await leave(p, off)
            if case .failed = await model.answer(Answer(id: p.id, action: "skip")) {
                gone.remove(p.id) // it comes back, because the PC never heard
                sync()
            }
        }
    }
    private func hide() {
        withAnimation(.spring(response: 0.4, dampingFraction: 0.85)) { hidden = true }
        Task { try? await Task.sleep(for: .seconds(0.4)); reset() }
    }

    // MARK: Answering

    private func resolve(_ p: Prompt, _ a: Answer, _ kind: Stamp.Kind) {
        guard busy == nil else { return }
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        busy = p.id
        error = nil
        Task {
            let outcome = await model.answer(a)
            if case .failed(let why) = outcome {
                busy = nil
                UINotificationFeedbackGenerator().notificationOccurred(.error)
                withAnimation { error = why }
                withAnimation(.linear(duration: 0.06).repeatCount(5, autoreverses: true)) { shake = 9 }
                try? await Task.sleep(for: .seconds(0.32))
                withAnimation(.spring) { shake = 0 }
                return
            }
            gone.insert(p.id)
            if case .closed = outcome { stamp = Stamp(kind: .closed) } else if kind != .dismiss { stamp = Stamp(kind: kind) }
            if stamp != nil {
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                try? await Task.sleep(for: .seconds(0.75 * pace))
            } else { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
            await leave(p, CGSize(width: 0, height: -900))
        }
    }

    /// The card flies off and the one behind springs into its place.
    private func leave(_ p: Prompt, _ off: CGSize) async {
        withAnimation(.easeIn(duration: 0.26 * pace)) { exit = off }
        try? await Task.sleep(for: .seconds(0.24 * pace))
        let last = cards.count == 1
        withAnimation(.spring(response: 0.42 * pace, dampingFraction: 0.72)) {
            cards.removeAll { $0.id == p.id }
            reset()
        }
        if last { finished() }
    }
    private func reset() {
        exit = nil
        drag = .zero
        stamp = nil
        busy = nil
        error = nil
    }

    // MARK: Keeping up with the PC

    private func sync() {
        guard let now = model.state?.prompts else { return }
        let ids = Set(now.map(\.id))
        gone.formIntersection(ids)
        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
            // Settled elsewhere. A card that is mid-animation finishes it first.
            cards.removeAll { !ids.contains($0.id) && $0.id != busy }
            for p in now where !gone.contains(p.id) && !cards.contains(where: { $0.id == p.id }) {
                // Never swap the card you are looking at. New questions go next, finished chats last.
                if p.kind == "done" { cards.append(p) }
                else { cards.insert(p, at: cards.isEmpty ? 0 : max(1, cards.lastIndex { $0.kind != "done" }.map { $0 + 1 } ?? 1)) }
                hidden = false
            }
        }
        if let id = model.focus, cards.first?.id != id { bringForward(id) }
    }
    private func bringForward(_ id: String?) {
        guard let id, busy == nil, let i = cards.firstIndex(where: { $0.id == id }) else { return }
        withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) {
            cards.insert(cards.remove(at: i), at: 0)
            hidden = false
        }
        model.focus = nil
    }

    private func demo() {
        guard UserDefaults.standard.bool(forKey: "demo") else { return }
        Task {
            while true {
                try? await Task.sleep(for: .seconds(14))
                guard busy == nil, let p = cards.first else { continue }
                if let q = p.questions?.first { resolve(p, Answer(id: p.id, action: "answer", answers: [q.question: q.options[0].label]), .sent) }
                else { resolve(p, Answer(id: p.id, action: p.kind == "done" ? "skip" : "allow"), p.kind == "done" ? .dismiss : .sent) }
            }
        }
    }
}

struct Stamp: Equatable {
    enum Kind { case sent, denied, closed, dismiss }
    var kind: Kind
}

/// A ring draws itself, the mark ticks in, and the cat is pleased.
struct StampView: View {
    var stamp: Stamp
    var pace: Double
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var ring: CGFloat = 0
    @State private var mark: CGFloat = 0
    @State private var pop = false
    @State private var burst = false

    private var color: Color { stamp.kind == .sent ? .good : stamp.kind == .denied ? .bad : .dim }

    var body: some View {
        ZStack {
            Color(hex: 0x22242D).opacity(0.94)
            VStack(spacing: 18) {
                ZStack {
                    if !still && stamp.kind == .sent {
                        ForEach(0..<14, id: \.self) { i in
                            let a = Double(i) / 14 * 2 * .pi, far = i % 2 == 0 ? 104.0 : 82.0
                            Rectangle().fill([Color.good, .accent, .ink][i % 3]).frame(width: 9, height: 9)
                                .offset(x: burst ? cos(a) * far : 0, y: burst ? sin(a) * far : 0)
                                .scaleEffect(burst ? 0.3 : 1).opacity(burst ? 0 : 1)
                        }
                        .opacity(mark > 0 ? 1 : 0)
                    }
                    Circle().trim(from: 0, to: ring).stroke(color, style: StrokeStyle(lineWidth: 7, lineCap: .round)).rotationEffect(.degrees(-90))
                    Mark(cross: stamp.kind != .sent).trim(from: 0, to: mark).stroke(color, style: StrokeStyle(lineWidth: 9, lineCap: .round, lineJoin: .round)).padding(28)
                }
                .frame(width: 104, height: 104).scaleEffect(pop ? 1 : 0.8)
                Text(stamp.kind == .sent ? "Sent" : stamp.kind == .denied ? "Denied" : "Already settled").font(.title3.bold())
                CatView(pose: stamp.kind == .closed ? "confused" : "happy", frame: pop ? 1 : 0).frame(width: 84, height: 71).offset(y: pop ? 0 : 16)
            }
        }
        .transition(.opacity.animation(.easeOut(duration: 0.12)))
        .onAppear {
            withAnimation(.easeOut(duration: 0.28 * pace)) { ring = 1 }
            withAnimation(.easeOut(duration: 0.2 * pace).delay(0.2 * pace)) { mark = 1 }
            withAnimation(.spring(response: 0.32 * pace, dampingFraction: 0.5).delay(0.16 * pace)) { pop = true }
            withAnimation(.easeOut(duration: 0.42 * pace).delay(0.26 * pace)) { burst = true }
        }
    }
    private struct Mark: Shape {
        var cross: Bool
        func path(in r: CGRect) -> Path {
            var p = Path()
            if cross {
                p.move(to: CGPoint(x: r.minX, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
                p.move(to: CGPoint(x: r.maxX, y: r.minY)); p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
            } else {
                p.move(to: CGPoint(x: r.minX, y: r.midY + r.height * 0.06))
                p.addLine(to: CGPoint(x: r.minX + r.width * 0.36, y: r.maxY - r.height * 0.1))
                p.addLine(to: CGPoint(x: r.maxX, y: r.minY + r.height * 0.12))
            }
            return p
        }
    }
}
