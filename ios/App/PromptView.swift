import SwiftUI

/// One card: what is being asked, scrolling if it is long, with the buttons always in reach at the bottom.
struct PromptCard: View {
    let prompt: Prompt
    var busy: Bool
    var error: String?
    var submit: (Answer, Stamp.Kind) -> Void
    @State private var text = ""
    @State private var picked: [String: [String]] = [:]
    @State private var own: [String: String] = [:]
    @State private var fields: [String: String] = [:]

    private var status: (String, Color, String) {
        switch prompt.kind {
        case "question": return ("Question", .accent, "peek")
        case "permission": return ("Needs approval", .accent, "peek")
        case "plan": return ("Plan ready", .accent, "peek")
        case "form": return ("Needs details", .accent, "peek")
        default: return ("Finished", .good, "happy")
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                CatView(pose: status.2).frame(width: 48, height: 41)
                VStack(alignment: .leading, spacing: 1) {
                    Text(status.0).font(.subheadline.bold()).foregroundStyle(status.1)
                    Text(prompt.project).font(.subheadline).foregroundStyle(Color.dim).lineLimit(3)
                }
                Spacer(minLength: 0)
                if busy { ProgressView() }
                else if let url = ChatLink.claude(prompt.opens) {
                    Button {
                        UIApplication.shared.open(url)
                        // The chat can't show the question until this card lets go of it.
                        submit(Answer(id: prompt.id, action: "skip"), .dismiss)
                    } label: {
                        Text("Open chat ↗").font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(height: 34)
                            .background(Capsule().fill(Color.white.opacity(0.1))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, 10)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    switch prompt.kind {
                    case "question": questions
                    case "form": Text(prompt.title).font(.headline); form
                    case "done": RichText(text: prompt.detail ?? prompt.title)
                    case "plan": Text(prompt.title).font(.headline); RichText(text: prompt.detail ?? "")
                    default: permission
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 18).padding(.bottom, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 10) {
                if let error { Text(error).font(.footnote.bold()).foregroundStyle(Color.bad) }
                footer
            }
            .padding(.horizontal, 18).padding(.top, 12).padding(.bottom, 18)
            .background(Color.white.opacity(0.04))
        }
        .foregroundStyle(Color.ink)
        .background(Color(hex: 0x22242D))
    }

    // MARK: Pieces

    private func button(_ label: String, main: Bool = false, on: Bool = false, enabled: Bool = true, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).fontWeight(.semibold).multilineTextAlignment(.center).padding(.horizontal, 10).frame(maxWidth: .infinity, minHeight: 48)
                .foregroundStyle(main ? Color.bg : Color.ink)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(main ? Color.ink : on ? Color.accent.opacity(0.22) : .white.opacity(0.09)))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(on ? Color.accent : .clear, lineWidth: 2))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain).disabled(!enabled || busy).opacity(enabled ? 1 : 0.4)
    }
    private func box(_ hint: String, _ value: Binding<String>) -> some View {
        TextField(hint, text: value, axis: .vertical).lineLimit(1...5)
            .padding(13).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
    }

    @ViewBuilder private var footer: some View {
        let id = prompt.id
        let typed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch prompt.kind {
        case "question":
            button("Send", main: true, enabled: answers != nil) { if let answers { submit(Answer(id: id, action: "answer", answers: answers), .sent) } }
        case "form":
            HStack(spacing: 10) {
                button("Decline") { submit(Answer(id: id, action: "deny"), .denied) }
                button("Submit", main: true, enabled: content != nil) { if let content { submit(Answer(id: id, action: "submit", content: content), .sent) } }
            }
        case "done":
            box("Type the next task", $text)
            HStack(spacing: 10) {
                button("Dismiss") { submit(Answer(id: id, action: "skip"), .dismiss) }
                button("Send", main: true, enabled: !typed.isEmpty) { submit(Answer(id: id, action: "reply", text: typed), .sent) }
            }
        default:
            box("Or say what to change", $text)
            HStack(spacing: 10) {
                button(typed.isEmpty ? "Deny" : "Deny with note") { submit(Answer(id: id, action: "deny", text: typed), .denied) }
                button("Allow once", main: true, enabled: typed.isEmpty) { submit(Answer(id: id, action: "allow"), .sent) }
            }
            if prompt.canAlways ?? false {
                Button("Always allow this") { submit(Answer(id: id, action: "always"), .sent) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Color.dim).frame(minHeight: 32).disabled(busy || !typed.isEmpty)
            }
        }
    }

    @ViewBuilder private var permission: some View {
        Text(prompt.title).font(.headline)
        if let note = prompt.note, !note.isEmpty { Text(note).foregroundStyle(Color.dim) }
        Text(prompt.detail ?? "").font(.system(.subheadline, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(14)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.25)))
    }

    // MARK: Questions

    private func answerFor(_ q: Question) -> String {
        let typed = (own[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = picked[q.question] ?? []
        if q.multiSelect { return (chosen + (typed.isEmpty ? [] : [typed])).joined(separator: ", ") }
        return typed.isEmpty ? chosen.first ?? "" : typed
    }
    private var answers: [String: String]? {
        let all = (prompt.questions ?? []).map { ($0.question, answerFor($0)) }
        return all.contains { $0.1.isEmpty } ? nil : Dictionary(all, uniquingKeysWith: { a, _ in a })
    }
    @ViewBuilder private var questions: some View {
        ForEach(prompt.questions ?? [], id: \.question) { q in
            Text(q.question).font(.headline)
            if q.multiSelect { Text("Pick any").font(.caption).foregroundStyle(Color.dim) }
            ForEach(q.options, id: \.label) { o in
                let on = (picked[q.question] ?? []).contains(o.label)
                button(o.label, on: on) {
                    var list = picked[q.question] ?? []
                    if !q.multiSelect { list = [o.label]; own[q.question] = "" }
                    else if on { list.removeAll { $0 == o.label } }
                    else { list.append(o.label) }
                    withAnimation(.easeOut(duration: 0.12)) { picked[q.question] = list }
                }
                if !o.description.isEmpty { Text(o.description).font(.caption).foregroundStyle(Color.dim) }
            }
            box("Type my own answer", Binding(get: { own[q.question] ?? "" }, set: { own[q.question] = $0 })).padding(.bottom, 8)
        }
    }

    // MARK: Forms

    private var content: [String: JSONValue]? {
        var out: [String: JSONValue] = [:]
        for f in prompt.fields ?? [] {
            let v = fields[f.name] ?? ""
            if v.isEmpty {
                if f.required { return nil }
                continue
            }
            if f.type == "boolean" { out[f.name] = .bool(v == "true") }
            else if f.type == "number" || f.type == "integer" {
                guard let n = Double(v) else { return nil }
                out[f.name] = .number(n)
            } else { out[f.name] = .string(v) }
        }
        return out
    }
    @ViewBuilder private var form: some View {
        ForEach(prompt.fields ?? [], id: \.name) { f in
            let value = Binding(get: { fields[f.name] ?? "" }, set: { fields[f.name] = $0 })
            Text(f.title + (f.required ? " *" : "")).font(.subheadline)
            let choices = f.type == "boolean" ? ["true", "false"] : f.options.map(\.text)
            if choices.isEmpty { box(f.type, value) }
            else { ForEach(choices, id: \.self) { c in button(c, on: value.wrappedValue == c) { value.wrappedValue = c } } }
        }
    }
}

/// Claude's message with its headings, lists, bold and code shown properly.
struct RichText: View {
    var text: String

    private enum Block { case heading(String), bullet(String, String), para(String), code(String) }
    private var blocks: [Block] {
        var out: [Block] = [], para: [String] = [], code: [String]?
        func flush() { if !para.isEmpty { out.append(.para(para.joined(separator: "\n"))); para = [] } }
        for line in text.components(separatedBy: "\n") {
            let t = line.trimmingCharacters(in: .whitespaces)
            if t.hasPrefix("```") {
                if let c = code { out.append(.code(c.joined(separator: "\n"))); code = nil } else { flush(); code = [] }
            } else if code != nil { code!.append(line) }
            else if t.isEmpty { flush() }
            else if let m = t.firstMatch(of: /^#{1,6}\s+(.+)$/) { flush(); out.append(.heading(String(m.1))) }
            else if let m = t.firstMatch(of: /^([-*+]|\d+[.)])\s+(.+)$/) { flush(); out.append(.bullet(m.1.first!.isNumber ? String(m.1) : "•", String(m.2))) }
            else if t.hasPrefix("|") { flush(); if t.contains(where: { $0.isLetter || $0.isNumber }) { out.append(.code(t)) } }
            else { para.append(t) }
        }
        flush()
        if let c = code { out.append(.code(c.joined(separator: "\n"))) }
        return out
    }
    private func inline(_ s: String) -> Text {
        Text((try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(s))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                switch b {
                case .heading(let s): inline(s).font(.headline).padding(.top, 4)
                case .para(let s): inline(s)
                case .bullet(let dot, let s):
                    HStack(alignment: .firstTextBaseline, spacing: 8) { Text(dot).foregroundStyle(Color.dim); inline(s) }
                case .code(let s):
                    Text(s).font(.system(.footnote, design: .monospaced)).frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.black.opacity(0.25)))
                }
            }
        }
        .textSelection(.enabled)
    }
}
