import SwiftUI
import WidgetKit
import AppIntents

struct Entry: TimelineEntry {
    var date = Date()
    var state: ServerState?
    var online = true
    var flash: Flash?
    var draft = Draft()
    var taps = 0
    var focus: String?
    var paired = true
}

/// Fills whatever space it is given, so buttons always fit the widget.
struct CellLabel: View {
    enum Style { case plain, main, outline, picked }
    var text: String
    var sub = ""
    var style = Style.plain
    var tinted = false
    var leading = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        VStack(alignment: leading ? .leading : .center, spacing: 1) {
            Text(text).font(.system(size: 14, weight: .semibold))
                .lineLimit(sub.isEmpty ? 2 : 1).minimumScaleFactor(0.75)
                .multilineTextAlignment(leading ? .leading : .center)
            if !sub.isEmpty { Text(sub).font(.system(size: 11)).foregroundStyle(Color.dim).lineLimit(1) }
        }
        .padding(.horizontal, leading ? 12 : 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: leading ? .leading : .center)
        .foregroundStyle(style == .main && !tinted ? Color.bg : Color.ink)
        .background(shape.fill(style == .main ? Color.white.opacity(tinted ? 0.35 : 0.96)
                               : style == .outline ? Color.clear
                               : style == .picked ? Color.accent.opacity(0.22) : Color.white.opacity(0.11)))
        .overlay(shape.strokeBorder(style == .picked ? Color.accent : style == .outline ? Color.white.opacity(0.22) : .clear, lineWidth: 1.5))
        .contentShape(shape)
    }
}

struct WidgetBody: View {
    var e: Entry
    var family: WidgetFamily
    var tinted = false
    /// Set when drawing to a picture, which cannot include links.
    var picture = false

    private var large: Bool { family == .systemLarge }
    private var prompts: [Prompt] { e.state?.prompts ?? [] }
    private var prompt: Prompt? { e.state?.current(e.focus) }
    private let row: CGFloat = 40

    var body: some View {
        Group {
            if family == .systemSmall { small }
            else if !e.paired { calm("Set up", .dim, "", "Not connected yet", "Open the app to connect", "sit") }
            else if let f = e.flash { result(f) }
            else if !e.online { stale }
            else if let p = prompt { asking(p) }
            else if let n = e.state?.notices?.first {
                calm("Needs you at the PC", .accent, n.project, n.text, "This one can't be answered from here", "confused")
            } else if let jobs = e.state?.jobs, !jobs.isEmpty { work(jobs) }
            else { idle }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, large ? 14 : 12)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .foregroundStyle(Color.ink)
    }

    // MARK: Pieces

    private func cell<I: AppIntent>(_ text: String, _ style: CellLabel.Style = .plain, sub: String = "", leading: Bool = false, _ intent: I) -> some View {
        Button(intent: intent) { CellLabel(text: text, sub: sub, style: style, tinted: tinted, leading: leading) }.buttonStyle(.plain)
    }
    @ViewBuilder private func open(_ text: String, _ style: CellLabel.Style = .outline, _ id: String = "") -> some View {
        if picture { CellLabel(text: text, style: style, tinted: tinted) } else { Link(destination: URL(string: "claudecat://prompt/\(id)")!) { CellLabel(text: text, style: style, tinted: tinted) } }
    }
    private func cat(_ pose: String) -> some View {
        Button(intent: PetIntent()) {
            CatView(pose: pose, frame: e.taps, tinted: tinted)
                .offset(y: e.taps % 2 == 0 ? 0 : -4)
                .id(e.taps)
                .transition(.push(from: .bottom))
        }
        .buttonStyle(.plain)
    }

    /// What it is, which chat it is from, and a way to the next one.
    private func top(_ status: String, _ color: Color, _ chat: String, back: String? = nil) -> some View {
        HStack(spacing: 6) {
            if let back {
                Button(intent: ChooseIntent(back, "back")) {
                    Text("‹ Back").font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.13)))
                }
                .buttonStyle(.plain)
            }
            Text(status).fontWeight(.bold).foregroundStyle(color).layoutPriority(2)
            Text(chat).foregroundStyle(Color.dim).truncationMode(.tail).layoutPriority(1)
            Spacer(minLength: 0)
            if prompts.count > 1, let p = prompt, let i = prompts.firstIndex(where: { $0.id == p.id }) {
                Button(intent: NextPromptIntent()) {
                    Text("\(i + 1)/\(prompts.count) ›").font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(height: 22)
                        .background(Capsule().fill(Color.white.opacity(0.13)))
                }
                .buttonStyle(.plain).layoutPriority(3)
            } else if prompt != nil, let n = e.state?.busy, n > 0 {
                Text("+\(n) working").foregroundStyle(Color.dim)
            }
        }
        .font(.system(size: 12)).lineLimit(1).frame(height: 22)
    }

    /// Large widgets have room for the cat to look over the edge of the buttons.
    private func heading(_ text: String, lines: Int, _ pose: String = "peek") -> some View {
        HStack(alignment: .bottom, spacing: 8) {
            Text(text).font(.system(size: large ? 18 : 16, weight: .semibold)).lineLimit(lines).minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, maxHeight: large ? .infinity : nil, alignment: .leading)
            if large { cat(pose).frame(width: 74, height: 63) }
        }
    }

    // MARK: Asking

    @ViewBuilder private func asking(_ p: Prompt) -> some View {
        switch p.kind {
        case "question": question(p)
        case "permission", "plan": permission(p)
        case "form":
            VStack(spacing: 8) {
                top("Form", .accent, p.project)
                heading(p.title, lines: large ? 5 : 3).frame(maxHeight: .infinity)
                HStack(spacing: 8) { cell("Decline", .outline, DecideIntent(p.id, "deny")); open("Fill it in ↗", .main, p.id) }.frame(height: row)
            }
        default:
            VStack(spacing: 8) {
                top("Finished", .good, p.project)
                heading(p.title, lines: large ? 5 : 2, "happy").frame(maxHeight: .infinity)
                if large {
                    cell("Continue", .plain, ReplyIntent(p.id, "Continue.")).frame(height: row)
                    cell("Commit the changes", .plain, ReplyIntent(p.id, "Commit the changes.")).frame(height: row)
                }
                HStack(spacing: 8) { cell("Nothing else", .outline, DecideIntent(p.id, "skip")); open("Next task ↗", .main, p.id) }.frame(height: row)
            }
        }
    }

    @ViewBuilder private func question(_ p: Prompt) -> some View {
        let qs = p.questions ?? []
        let d = e.draft.id == p.id ? e.draft : Draft(id: p.id)
        if !qs.isEmpty {
            let at = min(d.index, qs.count - 1)
            let q = qs[at]
            VStack(spacing: large ? 8 : 6) {
                top(qs.count > 1 ? "\(at + 1) of \(qs.count)" : q.multiSelect ? "Pick any" : "Question", .accent, p.project,
                    back: at > 0 ? p.id : nil)
                heading(q.question, lines: large ? 3 : 1).frame(height: large ? 62 : 20)
                if large { listed(p, q, d) } else { grid(p, q, d) }
            }
        }
    }

    private func option(_ p: Prompt, _ q: Question, _ d: Draft, _ o: Option, sub: Bool) -> some View {
        let on = d.picked.contains(o.label) || d.answers[q.question] == o.label
        return cell((q.multiSelect ? (on ? "✓ " : "") : "") + o.label, on ? .picked : .plain, sub: sub ? o.description : "", leading: sub,
                    ChooseIntent(p.id, "pick", o.label))
    }

    private func listed(_ p: Prompt, _ q: Question, _ d: Draft) -> some View {
        VStack(spacing: 6) {
            ForEach(q.options.prefix(5), id: \.label) { option(p, q, d, $0, sub: true).frame(maxHeight: 46) }
            HStack(spacing: 6) {
                open("Something else ↗", .outline, p.id)
                if q.multiSelect { cell("Send \(d.picked.count)", .main, ChooseIntent(p.id, "next")) }
            }
            .frame(maxHeight: row)
        }
    }

    /// Medium: every choice, "Other" and "Send" share one even grid that fills the space.
    private func grid(_ p: Prompt, _ q: Question, _ d: Draft) -> some View {
        let options = Array(q.options.prefix(4))
        let total = options.count + 1 + (q.multiSelect ? 1 : 0)
        let columns = total <= 4 ? 2 : 3
        return VStack(spacing: 6) {
            ForEach(Array(stride(from: 0, to: total, by: columns)), id: \.self) { start in
                HStack(spacing: 6) {
                    ForEach(start..<min(start + columns, total), id: \.self) { i in
                        if i < options.count { option(p, q, d, options[i], sub: false) }
                        else if i == options.count { open("Other ↗", .outline, p.id) }
                        else { cell("Send \(d.picked.count)", .main, ChooseIntent(p.id, "next")) }
                    }
                }
            }
        }
        .frame(maxHeight: .infinity)
    }

    private func permission(_ p: Prompt) -> some View {
        let long = p.long ?? false
        let always = p.canAlways ?? false
        return VStack(spacing: 8) {
            top(large ? (long ? "Needs a read" : "Needs approval") : p.title, .accent, p.project)
            if large { heading(p.title, lines: 2).frame(maxHeight: 66) }
            Text(p.detail ?? "")
                .font(.system(size: large ? 13 : 12, design: .monospaced))
                .minimumScaleFactor(0.7)
                .padding(.horizontal, 10).padding(.vertical, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.28)))
            if large, let note = p.note, !note.isEmpty {
                Text(note).font(.system(size: 12)).foregroundStyle(Color.dim).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
            }
            if long {
                // No approving what you have not read.
                HStack(spacing: 8) {
                    cell("Deny", .outline, DecideIntent(p.id, "deny"))
                    open(p.kind == "plan" ? "Read the plan ↗" : "Read it all ↗", .main, p.id)
                }
                .frame(height: row)
            } else if large {
                cell("Allow once", .main, DecideIntent(p.id, "allow")).frame(height: row)
                HStack(spacing: 8) {
                    cell("Deny", .outline, DecideIntent(p.id, "deny"))
                    if always { cell("Always allow", .plain, DecideIntent(p.id, "always")) }
                }
                .frame(height: row)
            } else {
                HStack(spacing: 8) {
                    cell("Deny", .outline, DecideIntent(p.id, "deny"))
                    if always { cell("Always", .plain, DecideIntent(p.id, "always")) }
                    cell("Allow once", .main, DecideIntent(p.id, "allow"))
                }
                .frame(height: row)
            }
        }
    }

    // MARK: Not asking

    private func calm(_ status: String, _ color: Color, _ chat: String, _ title: String, _ sub: String, _ pose: String,
                      button: AnyView? = nil) -> some View {
        Group {
            if large {
                VStack(spacing: 8) {
                    top(status, color, chat)
                    cat(pose).frame(maxHeight: .infinity).padding(.horizontal, 30)
                    Text(title).font(.system(size: 18, weight: .semibold)).lineLimit(3).multilineTextAlignment(.center)
                    if !sub.isEmpty { Text(sub).font(.system(size: 13)).foregroundStyle(Color.dim).lineLimit(2).multilineTextAlignment(.center) }
                    if let button { button.frame(height: row).padding(.top, 4) }
                }
            } else {
                HStack(spacing: 14) {
                    cat(pose).frame(width: 112)
                    VStack(alignment: .leading, spacing: 3) {
                        top(status, color, chat)
                        Text(title).font(.system(size: 16, weight: .semibold)).lineLimit(2).minimumScaleFactor(0.8)
                        if !sub.isEmpty { Text(sub).font(.system(size: 12)).foregroundStyle(Color.dim).lineLimit(2).minimumScaleFactor(0.85) }
                        Spacer(minLength: 2)
                        if let button { button.frame(height: 36) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func result(_ f: Flash) -> some View {
        let sent = f.kind == "sent", failed = f.kind == "failed"
        return calm(sent ? "Sent" : failed ? "Not sent" : "Closed", sent ? .good : failed ? .bad : .dim, "",
                    f.text, prompts.isEmpty ? "" : "\(prompts.count) more waiting", sent ? "happy" : failed ? "worried" : "confused",
                    button: AnyView(cell(prompts.isEmpty ? "OK" : "Next ›", prompts.isEmpty ? .plain : .main, DismissIntent())))
    }

    private var stale: some View {
        calm("Offline", .bad, "", "Can't reach your PC", "Is it awake, with Tailscale on?", "wait",
             button: AnyView(cell("Check now", .main, DismissIntent())))
    }

    /// What each chat is doing. The clocks tick by themselves, without a refresh.
    private func work(_ jobs: [Job]) -> some View {
        let busy = jobs.filter(\.working).count
        let away = e.state?.away ?? false
        let shown = Array(jobs.prefix(large ? 4 : 3))
        let roomy = large || shown.count < 3
        let head = HStack(spacing: 6) {
            Text(busy > 0 ? "\(busy) working" : "All done").fontWeight(.bold).foregroundStyle(busy > 0 ? Color.accent : .good)
            if jobs.count > shown.count { Text("+\(jobs.count - shown.count) more").foregroundStyle(Color.dim) }
            Spacer(minLength: 0)
            Button(intent: AwayIntent(!away)) {
                Text(away ? "Away on" : "Away off").font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(height: 22)
                    .foregroundStyle(away && !tinted ? Color.bg : Color.ink)
                    .background(Capsule().fill(away ? (tinted ? Color.white.opacity(0.35) : Color.accent) : Color.white.opacity(0.13)))
            }
            .buttonStyle(.plain)
        }
        .font(.system(size: 12)).lineLimit(1).frame(height: 22)
        let list = VStack(spacing: large ? 8 : 5) {
            ForEach(shown) { j in
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(j.project).font(.system(size: 14, weight: .semibold)).lineLimit(1)
                        if roomy {
                            Text(j.working ? (j.step.isEmpty ? "Thinking" : j.step) : "Finished").font(.system(size: 11)).foregroundStyle(Color.dim).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 4)
                    if j.working {
                        Text(j.start, style: .timer).font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .multilineTextAlignment(.trailing).foregroundStyle(Color.accent).frame(width: 58, alignment: .trailing)
                    } else { Text("✓").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.good) }
                }
                .padding(.horizontal, 10)
                .frame(maxWidth: .infinity, maxHeight: large ? 48 : 42)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.09)))
            }
        }
        return Group {
            if large {
                VStack(spacing: 8) { head; cat(busy > 0 ? "type" : "happy").frame(maxHeight: .infinity); list }
            } else {
                HStack(spacing: 10) {
                    cat(busy > 0 ? "type" : "happy").frame(width: 84)
                    VStack(spacing: 6) { head; list.frame(maxHeight: .infinity) }
                }
            }
        }
    }

    private var idle: some View {
        let status = e.state?.activity.status ?? "idle"
        let away = e.state?.away ?? false
        let phone = e.state?.toPhone ?? false
        return calm(status == "working" ? "Working" : status == "done" ? "Done" : "Idle", status == "done" ? .good : .dim, e.state?.activity.project ?? "",
                    status == "working" ? "Claude is on it" : status == "done" ? "Claude finished" : "All quiet",
                    phone ? "Questions come here" : "You're at your PC",
                    status == "working" ? "type" : status == "done" ? "happy" : "sleep",
                    button: AnyView(cell(away ? "I'm back" : "I'm stepping away", .plain, AwayIntent(!away))))
    }

    private var small: some View {
        let n = prompts.count + (e.state?.notices?.count ?? 0)
        let jobs = e.state?.jobs ?? []
        let busy = jobs.filter(\.working)
        return VStack(spacing: 4) {
            cat(!e.online ? "wait" : n > 0 ? "peek" : !busy.isEmpty ? "type" : jobs.isEmpty ? "sleep" : "happy").frame(maxHeight: .infinity)
            if e.online, n == 0, let j = busy.first {
                Text(busy.count == 1 ? j.project : "\(busy.count) working").font(.system(size: 13, weight: .bold)).lineLimit(1)
                Text(j.start, style: .timer).font(.system(size: 13, weight: .semibold)).monospacedDigit().multilineTextAlignment(.center).foregroundStyle(Color.accent)
            } else {
                Text(!e.online ? "PC offline" : n > 0 ? "\(n) waiting" : jobs.isEmpty ? "All quiet" : "All done")
                    .font(.system(size: 14, weight: .bold)).foregroundStyle(n > 0 && e.online ? Color.accent : Color.dim)
            }
        }
    }
}
