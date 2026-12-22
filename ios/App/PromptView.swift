import SwiftUI

struct PromptView: View {
    let prompt: Prompt
    @ObservedObject var model: Model
    @State private var text = ""
    @State private var picked: [String: [String]] = [:]
    @State private var own: [String: String] = [:]
    @State private var fields: [String: String] = [:]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                CatView(pose: "peek").frame(height: 90).frame(maxWidth: .infinity)
                Text(prompt.project).font(.footnote).foregroundStyle(Color.accent)
                Text(prompt.title).font(.headline)
                switch prompt.kind {
                case "question": questions
                case "form": form
                case "done": next
                default: permission
                }
            }
            .padding()
        }
    }

    private func button(_ label: String, main: Bool = false, on: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(label).fontWeight(.semibold).frame(maxWidth: .infinity, minHeight: 46)
                .foregroundStyle(main ? Color.bg : Color.ink)
                .background(RoundedRectangle(cornerRadius: 12).fill(main ? Color.ink : .panel))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(on ? Color.accent : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    private func box(_ hint: String, _ value: Binding<String>) -> some View {
        TextField(hint, text: value, axis: .vertical)
            .padding(12).background(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line))
    }

    private func send(_ a: Answer, _ summary: String) { Task { await model.answer(a, summary) } }

    @ViewBuilder private var permission: some View {
        Text(prompt.detail ?? "").font(.system(.footnote, design: .monospaced)).textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading).padding(12)
            .background(RoundedRectangle(cornerRadius: 12).fill(Color.panel))
        button("Allow once", main: true) { send(Answer(id: prompt.id, action: "allow"), "Allowed once") }
        if prompt.canAlways ?? false {
            button("Always allow") { send(Answer(id: prompt.id, action: "always"), "Always allowed") }
        }
        box("Or say what to change", $text)
        button(text.isEmpty ? "Deny" : "Deny and send note") { send(Answer(id: prompt.id, action: "deny", text: text), "Denied") }
    }

    private func answerFor(_ q: Question) -> String {
        let typed = (own[q.question] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let chosen = picked[q.question] ?? []
        if q.multiSelect { return (chosen + (typed.isEmpty ? [] : [typed])).joined(separator: ", ") }
        return typed.isEmpty ? chosen.first ?? "" : typed
    }

    @ViewBuilder private var questions: some View {
        let qs = prompt.questions ?? []
        ForEach(qs, id: \.question) { q in
            if qs.count > 1 { Text(q.question).font(.subheadline.bold()) }
            ForEach(q.options, id: \.label) { o in
                let on = (picked[q.question] ?? []).contains(o.label)
                button(o.label, on: on) {
                    var list = picked[q.question] ?? []
                    if !q.multiSelect { list = [o.label]; own[q.question] = "" }
                    else if on { list.removeAll { $0 == o.label } }
                    else { list.append(o.label) }
                    picked[q.question] = list
                }
                if !o.description.isEmpty { Text(o.description).font(.caption).foregroundStyle(Color.dim) }
            }
            box("Type my own answer", Binding(get: { own[q.question] ?? "" }, set: { own[q.question] = $0 }))
        }
        button("Send", main: true) {
            let answers = Dictionary(qs.map { ($0.question, answerFor($0)) }, uniquingKeysWith: { a, _ in a })
            send(Answer(id: prompt.id, action: "answer", answers: answers), "Answer sent")
        }
        .disabled(qs.contains { answerFor($0).isEmpty })
        .opacity(qs.contains { answerFor($0).isEmpty } ? 0.4 : 1)
    }

    private func content() -> [String: JSONValue]? {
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
            else {
                ForEach(choices, id: \.self) { c in button(c, on: value.wrappedValue == c) { value.wrappedValue = c } }
            }
        }
        button("Submit", main: true) {
            if let c = content() { send(Answer(id: prompt.id, action: "submit", content: c), "Form sent") }
        }
        .disabled(content() == nil).opacity(content() == nil ? 0.4 : 1)
        button("Decline") { send(Answer(id: prompt.id, action: "deny"), "Declined") }
    }

    @ViewBuilder private var next: some View {
        box("Type the next task", $text)
        button("Send", main: true) { if !text.isEmpty { send(Answer(id: prompt.id, action: "reply", text: text), "Sent") } }
        button("Continue") { send(Answer(id: prompt.id, action: "reply", text: "Continue."), "Continue") }
        button("Nothing else") { send(Answer(id: prompt.id, action: "skip"), "Done") }
    }
}
