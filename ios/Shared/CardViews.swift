import SwiftUI
import AppIntents

/// What the Live Activity says, shared by the Lock Screen card and the Dynamic Island.
struct CardInfo {
    var e: Entry
    var state: ServerState? { e.state }
    var prompt: Prompt? { e.state?.current(e.focus) }
    var draft: Draft { e.draft.id == prompt?.id ? e.draft : Draft(id: prompt?.id ?? "") }
    var questions: [Question] { prompt?.questions ?? [] }
    var at: Int { max(0, min(draft.index, questions.count - 1)) }
    var jobs: [Job] { state?.jobs ?? [] }
    var working: [Job] { jobs.filter(\.working) }
    var waiting: Int { state?.prompts.count ?? 0 }

    var pose: String {
        if !e.online { return "wait" }
        if let f = e.flash { return f.kind == "sent" ? "happy" : "worried" }
        if let p = prompt { return p.kind == "done" ? "happy" : "peek" }
        if state?.notices?.first != nil { return "confused" }
        return !working.isEmpty ? "type" : jobs.isEmpty ? "sleep" : "happy"
    }
    var status: (String, Color) {
        if !e.online { return ("Paused", .dim) }
        if let f = e.flash { return f.kind == "sent" ? ("Sent", .good) : ("Not sent", .bad) }
        if let p = prompt {
            switch p.kind {
            case "question": return (questions.count > 1 ? "Question \(at + 1) of \(questions.count)" : "Question", .accent)
            case "permission": return ("Approve?", .accent)
            case "plan": return ("Plan ready", .accent)
            case "form": return ("Needs details", .accent)
            default: return ("Finished", .good)
            }
        }
        if state?.notices?.first != nil { return ("At your PC", .accent) }
        if working.count > 1 { return ("\(working.count) working", .accent) }
        return !working.isEmpty ? ("Working", .accent) : jobs.isEmpty ? ("All quiet", .dim) : ("All done", .good)
    }
    var chat: String {
        if !e.online { return "Open ClaudeCat to resume" }
        if let f = e.flash { return f.text }
        if let p = prompt { return p.project }
        if let n = state?.notices?.first { return n.project }
        if jobs.count > 1 { return "" }
        return jobs.first?.project ?? "Nothing needs you"
    }
    /// Opens the Claude chat this card is about.
    var chatLink: URL? {
        guard e.online, e.flash == nil else { return nil }
        let id = prompt != nil ? prompt?.opens : state?.notices?.first != nil ? state?.notices?.first?.opens : jobs.count == 1 ? jobs.first?.opens : nil
        return id.map { ChatLink.own($0, prompt: prompt?.id) }
    }
    var link: URL { URL(string: "claudecat://prompt/\(prompt?.id ?? "")")! }
}

/// The part under the heading. Only as tall as it needs to be.
struct CardBody: View {
    var e: Entry
    var picture = false
    var lines = 2 // of a finished chat's message
    private var info: CardInfo { CardInfo(e: e) }
    private let tall: CGFloat = 34

    var body: some View {
        VStack(spacing: 6) {
            if !e.online || e.flash != nil { EmptyView() }
            else if let p = info.prompt { asking(p) }
            else if let n = info.state?.notices?.first { line(n.text) }
            else if info.jobs.count == 1, let j = info.jobs.first { if j.working { line(j.step.isEmpty ? "Thinking" : j.step, soft: true) } }
            else { ForEach(info.jobs.prefix(3)) { job($0) } }
        }
    }

    private func line(_ t: String, lines: Int = 1, soft: Bool = false) -> some View {
        Text(t).font(.system(size: soft ? 14 : 16, weight: soft ? .medium : .semibold)).foregroundStyle(soft ? Color.dim : .ink)
            .lineLimit(lines).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
    }
    private func button<I: AppIntent>(_ t: String, _ s: CellLabel.Style, _ i: I) -> some View {
        Button(intent: i) { CellLabel(text: t, style: s) }.buttonStyle(.plain).frame(height: tall)
    }
    @ViewBuilder private func open(_ t: String, _ s: CellLabel.Style = .outline) -> some View {
        if picture { CellLabel(text: t, style: s).frame(height: tall) }
        else { Link(destination: info.link) { CellLabel(text: t, style: s) }.frame(height: tall) }
    }

    @ViewBuilder private func asking(_ p: Prompt) -> some View {
        switch p.kind {
        case "question":
            if info.questions.indices.contains(info.at) { choices(p, info.questions[info.at]) }
        case "permission", "plan":
            let long = p.long ?? false
            Text(p.detail ?? "").font(.system(size: 13, weight: .medium, design: .monospaced)).lineLimit(3).minimumScaleFactor(0.65)
                .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 10).padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.09)))
            HStack(spacing: 6) {
                button("Deny", .outline, DecideIntent(p.id, "deny"))
                if long { open(p.kind == "plan" ? "Read the plan ↗" : "Read it all ↗", .main) } // nothing is approved unread
                else {
                    if p.canAlways ?? false { button("Always", .plain, DecideIntent(p.id, "always")) }
                    button("Allow once", .main, DecideIntent(p.id, "allow"))
                }
            }
        case "form":
            line(p.title, lines: 2)
            HStack(spacing: 6) { button("Decline", .outline, DecideIntent(p.id, "deny")); open("Fill it in ↗", .main) }
        default:
            Text(p.title).font(.system(size: 15, weight: .semibold)).lineLimit(lines).minimumScaleFactor(0.8).frame(maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 6) { button("Dismiss", .plain, DecideIntent(p.id, "skip")); open("Next task ↗", .main) }
        }
    }

    @ViewBuilder private func choices(_ p: Prompt, _ q: Question) -> some View {
        let options = Array(q.options.prefix(4))
        let total = options.count + 1 + (q.multiSelect ? 1 : 0)
        let columns = total <= 3 ? total : total == 4 ? 2 : 3
        line(q.question).frame(height: 20)
        ForEach(Array(stride(from: 0, to: total, by: columns)), id: \.self) { start in
            HStack(spacing: 6) {
                ForEach(start..<min(start + columns, total), id: \.self) { i in
                    if i < options.count {
                        let label = options[i].label
                        let on = info.draft.picked.contains(label) || info.draft.answers[q.question] == label
                        button((q.multiSelect && on ? "✓ " : "") + label, on ? .picked : .plain, ChooseIntent(p.id, "pick", label))
                    } else if i == options.count { open("Other ↗") }
                    else { button("Send \(info.draft.picked.count)", .main, ChooseIntent(p.id, "next")) }
                }
            }
        }
    }

    private func job(_ j: Job) -> some View {
        HStack(spacing: 8) {
            Text(j.project).font(.system(size: 14, weight: .semibold)).lineLimit(1)
            Spacer(minLength: 6)
            CardClock(job: j)
        }
        .padding(.horizontal, 10).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(Color.white.opacity(0.09)))
    }
}

struct CardClock: View {
    var job: Job
    var body: some View {
        if job.working {
            Text(job.start, style: .timer).font(.system(size: 14, weight: .semibold)).monospacedDigit()
                .multilineTextAlignment(.trailing).foregroundStyle(Color.accent).frame(width: 60, alignment: .trailing)
        } else { Text("✓").font(.system(size: 15, weight: .bold)).foregroundStyle(Color.good) }
    }
}

/// The Lock Screen card: 14 point margins, and between 84 and 160 points tall.
struct LockCard: View {
    var e: Entry
    var picture = false
    var body: some View {
        let info = CardInfo(e: e)
        let quiet = info.prompt == nil && info.jobs.count < 2
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                CatView(pose: info.pose, frame: e.taps).frame(width: quiet ? 52 : 31, height: quiet ? 44 : 26)
                if quiet {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(info.status.0).font(.system(size: 13, weight: .bold)).foregroundStyle(info.status.1)
                        Text(info.chat).font(.system(size: 16, weight: .semibold)).lineLimit(1)
                    }
                } else {
                    Text(info.status.0).font(.system(size: 14, weight: .bold)).foregroundStyle(info.status.1).layoutPriority(1)
                    Text(info.chat).font(.system(size: 13, weight: .medium)).foregroundStyle(Color.dim)
                }
                Spacer(minLength: 0)
                if e.online, e.flash == nil {
                    if info.waiting > 1 {
                        Button(intent: NextPromptIntent()) {
                            Text("\(info.waiting) waiting ›").font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(height: 24)
                                .background(Capsule().fill(Color.white.opacity(0.13)))
                        }
                        .buttonStyle(.plain).layoutPriority(2)
                    } else if info.prompt == nil, info.jobs.count == 1, let j = info.jobs.first { CardClock(job: j) }
                }
                if let to = info.chatLink {
                    let pill = Text("Chat ↗").font(.system(size: 12, weight: .bold)).padding(.horizontal, 9).frame(height: 24)
                        .background(Capsule().fill(Color.white.opacity(0.13)))
                    if picture { pill.layoutPriority(2) } else { Link(destination: to) { pill }.layoutPriority(2) }
                }
            }
            .lineLimit(1)
            CardBody(e: e, picture: picture, lines: 3)
        }
        .padding(14)
        .frame(maxWidth: .infinity)
        .foregroundStyle(Color.ink)
    }
}
