// Draws widget states and the game to one picture, so layouts can be checked without a phone.
import SwiftUI
import WidgetKit
import AppKit

func q(_ text: String, _ options: [String], multi: Bool = false) -> Question {
    Question(question: text, header: "", multiSelect: multi, options: options.map { Option(label: $0, description: "What picking \($0.lowercased()) means") })
}
let chat = "Build a small website for me"
let one = Prompt(id: "1", kind: "question", project: chat, title: "", questions: [
    q("What kind of site?", ["Portfolio", "Shop", "Blog", "Something playful and long"]), q("Which pages?", ["Home", "About", "Contact", "Blog"], multi: true),
    q("What background color do you want?", ["White", "Light gray", "Dark"])])
let two = Prompt(id: "2", kind: "question", project: chat, title: "", questions: [q("Use TypeScript?", ["Yes", "No"])])
let cmd = Prompt(id: "3", kind: "permission", project: chat, title: "Run this command?", detail: "npm install --save-dev typescript @types/node eslint prettier vitest\nnpm run build && npm test", long: false, note: "Install the tools", canAlways: true)
let plan = Prompt(id: "4", kind: "plan", project: chat, title: "Approve this plan?", detail: String(repeating: "1. Set up the project and pages. ", count: 20), long: true)
let done = Prompt(id: "5", kind: "done", project: chat, title: "The site is built and all 14 tests pass. You can open it at localhost:3000 whenever you like.")
let form = Prompt(id: "6", kind: "form", project: chat, title: "The database tool needs your connection details", fields: [])
func st(_ p: [Prompt], _ status: String = "idle", away: Bool = false, notices: [Notice] = []) -> ServerState {
    ServerState(away: away, activity: Doing(status: status, project: status == "idle" ? "" : chat, text: ""), prompts: p, notices: notices)
}
var entries: [Entry] = [
    Entry(state: st([one]), draft: Draft(id: "1", index: 2)), Entry(state: st([one, two])),
    Entry(state: st([one]), draft: Draft(id: "1", index: 1, picked: ["Home", "Blog"])), Entry(state: st([two])),
    Entry(state: st([cmd])), Entry(state: st([plan])), Entry(state: st([done])), Entry(state: st([form])),
    Entry(state: st([], "idle")), Entry(state: st([], "working", away: true)), Entry(online: false),
    Entry(state: st([two]), flash: Flash(kind: "sent", text: "Light gray", at: Date())),
    Entry(state: st([], notices: [Notice(id: "n", project: chat, text: "Sign in to continue")])), Entry(paired: false),
]
let t0 = Date().timeIntervalSince1970 * 1000
func job(_ n: String, _ step: String, _ min: Double, done: Bool = false) -> Job { Job(id: n, project: n, status: done ? "done" : "working", step: step, since: t0 - min * 60000) }
func working(_ j: [Job], _ p: [Prompt] = [], away: Bool = false) -> ServerState { var s = st(p, away: away); s.tasks = j; return s }
let jobs = [job("Build a small website for me", "Edited index.html", 4.3), job("Fix the login bug", "Run the test suite", 12.1), job("Tidy my notes", "", 1), job("Rename the photos", "", 30, done: true)]
let busy = [Entry(state: working([jobs[0]])), Entry(state: working(Array(jobs[0...1]), away: true)), Entry(state: working(jobs)), Entry(state: working([jobs[3]])), Entry(state: working([jobs[1]], [cmd]))]
func frame(_ e: Entry, _ f: WidgetFamily, _ w: CGFloat, _ h: CGFloat, tinted: Bool = false) -> some View {
    WidgetBody(e: e, family: f, tinted: tinted, picture: true).frame(width: w, height: h).background(tinted ? Color(hex: 0x3A4A5A) : Color.bg)
        .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
}
@MainActor func save<V: View>(_ v: V, _ name: String, _ scale: CGFloat) {
    let r = ImageRenderer(content: v.environment(\.colorScheme, .dark))
    r.scale = scale
    let rep = NSBitmapImageRep(cgImage: r.cgImage!)
    try! rep.representation(using: .jpeg, properties: [.compressionFactor: 0.8])!.write(to: URL(fileURLWithPath: name))
}
let page = Color(hex: 0x45506A)
typealias Pic = (Entry, WidgetFamily, CGFloat, CGFloat)
func m(_ e: Entry) -> Pic { (e, .systemMedium, 342, 162) }
func l(_ e: Entry) -> Pic { (e, .systemLarge, 342, 358) }
func s(_ e: Entry) -> Pic { (e, .systemSmall, 162, 162) }
struct Row: View {
    var pics: [Pic]
    var body: some View {
        HStack(spacing: 12) { ForEach(pics.indices, id: \.self) { i in frame(pics[i].0, pics[i].1, pics[i].2, pics[i].3) } }
    }
}
struct Sheet: View {
    var rows: [[Pic]]
    var body: some View {
        VStack(spacing: 12) { ForEach(rows.indices, id: \.self) { Row(pics: rows[$0]) } }.padding(12).background(page)
    }
}
struct Cards: View {
    var list: [Entry]
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(0..<3, id: \.self) { c in
                VStack(spacing: 12) {
                    ForEach(Array(stride(from: c, to: list.count, by: 3)), id: \.self) { i in
                        LockCard(e: list[i], picture: true).frame(width: 371).background(Color.bg).clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .overlay(alignment: .bottomTrailing) { GeometryReader { g in Text("\(Int(g.size.height))").font(.system(size: 9)).foregroundStyle(Color.white).position(x: g.size.width - 14, y: g.size.height - 7) } }
                    }
                }
            }
        }.padding(12).background(page)
    }
}
struct Games: View {
    var engines: [KnockEngine]
    var body: some View {
        HStack(spacing: 12) { ForEach(engines.indices, id: \.self) { i in KnockItOff(close: {}, engine: engines[i]).frame(width: 393, height: 760) } }
    }
}
let shelf: CGFloat = 760 * 0.56
func midGame() -> KnockEngine {
    let g = KnockEngine()
    g.phase = .playing; g.score = 23; g.lives = 2; g.pose = "swat"; g.poseFor = 1; g.word = "Whoosh!"; g.wordFor = 1
    var v = KnockEngine.Thing(kind: "vase", x: 250, y: shelf - 130)
    v.turn = 40; v.flying = true
    g.things = [v, .init(kind: "plant", x: 215, y: shelf), .init(kind: "fish", x: 290, y: shelf), .init(kind: "duck", x: 360, y: shelf)]
    let colors: [Character] = ["r", "w", "g", "t", "b", "y", "p", "k"]
    for i in 0..<120 {
        let x = CGFloat(120 + (i * 53) % 260), y = CGFloat(716 + (i % 7) * 4)
        g.rubble.append(.init(x: x, y: y, vx: 0, vy: 0, color: colors[i % 8], size: i % 3 == 0 ? 8 : 4))
    }
    return g
}
func endGame() -> KnockEngine {
    let g = KnockEngine()
    g.phase = .over; g.score = 41; g.lives = 0; g.word = "The duck won."
    for (i, k) in ["mug", "books", "lamp", "glass", "clock"].enumerated() { g.things.append(.init(kind: k, x: 170 + CGFloat(i) * 48, y: shelf)) }
    return g
}
MainActor.assumeIsolated {
    save(Sheet(rows: [[m(busy[0]), m(busy[1])], [m(busy[2]), m(busy[3])], [m(busy[4]), m(entries[0])], [l(busy[1]), l(busy[2])], [s(busy[0]), s(busy[2]), s(busy[3])]]), "work.jpg", 1.5)
    save(Cards(list: [entries[0], entries[1], entries[2], entries[3], entries[4], entries[5], entries[6], entries[7], entries[8], entries[10], entries[11], entries[12], busy[0], busy[2], busy[3]]), "cards.jpg", 1.4)
    save(Games(engines: [KnockEngine(), midGame(), endGame()]), "game.jpg", 1.2)
}
