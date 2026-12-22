import AppIntents
import WidgetKit

/// Set by the app. Taps on the Lock Screen card run inside the app, which then redraws the card.
enum AfterTap {
    static var run: (@Sendable () async -> Void)?
}

struct DecideIntent: AppIntent {
    static var title: LocalizedStringResource = "Answer Claude"
    static var isDiscoverable = false
    // Approving from a locked phone is not allowed.
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Prompt") var id: String
    @Parameter(title: "Action") var action: String
    init() {}
    init(_ id: String, _ action: String) { self.id = id; self.action = action }
    func perform() async throws -> some IntentResult {
        let words = ["allow": "Allowed once", "always": "Always allowed", "deny": "Denied", "skip": "Nothing else to do"]
        await API.answer(Answer(id: id, action: action), summary: words[action] ?? "Sent")
        await AfterTap.run?()
        return .result()
    }
}

struct ReplyIntent: AppIntent {
    static var title: LocalizedStringResource = "Send next task"
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Prompt") var id: String
    @Parameter(title: "Text") var text: String
    init() {}
    init(_ id: String, _ text: String) { self.id = id; self.text = text }
    func perform() async throws -> some IntentResult {
        await API.answer(Answer(id: id, action: "reply", text: text), summary: text)
        await AfterTap.run?()
        return .result()
    }
}

/// Picking, moving between and sending multiple-choice questions.
struct ChooseIntent: AppIntent {
    static var title: LocalizedStringResource = "Choose"
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "Prompt") var id: String
    @Parameter(title: "Step") var step: String
    @Parameter(title: "Label") var label: String
    init() {}
    init(_ id: String, _ step: String, _ label: String = "") { self.id = id; self.step = step; self.label = label }

    func perform() async throws -> some IntentResult {
        guard let prompt = Store.cached?.prompts.first(where: { $0.id == id }), let qs = prompt.questions, !qs.isEmpty else {
            await AfterTap.run?()
        return .result()
        }
        var d = Store.draft.id == id ? Store.draft : Draft(id: id)
        let q = qs[min(d.index, qs.count - 1)]
        var advance = false
        switch step {
        case "pick" where q.multiSelect:
            if let i = d.picked.firstIndex(of: label) { d.picked.remove(at: i) } else { d.picked.append(label) }
        case "pick":
            d.answers[q.question] = label
            advance = true
        case "next":
            if q.multiSelect && !d.picked.isEmpty { d.answers[q.question] = d.picked.joined(separator: ", ") }
            advance = d.answers[q.question] != nil
        case "back":
            d.index = max(0, d.index - 1)
            d.picked = []
        default: break
        }
        if advance && d.index < qs.count - 1 {
            d.index += 1
            d.picked = []
        }
        Store.draft = d
        if advance && qs.allSatisfy({ d.answers[$0.question] != nil }) && q == qs.last {
            await API.answer(Answer(id: id, action: "answer", answers: d.answers), summary: d.answers.values.joined(separator: " · "))
        }
        await AfterTap.run?()
        return .result()
    }
}

struct AwayIntent: AppIntent {
    static var title: LocalizedStringResource = "Away mode"
    static var isDiscoverable = false
    static var authenticationPolicy: IntentAuthenticationPolicy = .requiresAuthentication
    @Parameter(title: "On") var on: Bool
    init() {}
    init(_ on: Bool) { self.on = on }
    func perform() async throws -> some IntentResult {
        do { try await API.setAway(on) }
        catch { Store.flash = Flash(kind: "failed", text: "Couldn't reach your computer", at: Date()) }
        await AfterTap.run?()
        return .result()
    }
}

struct PetIntent: AppIntent {
    static var title: LocalizedStringResource = "Pet the cat"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        Store.taps += 1
        await AfterTap.run?()
        return .result()
    }
}

struct DismissIntent: AppIntent {
    static var title: LocalizedStringResource = "Dismiss"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        Store.flash = nil
        Store.lastSeen = nil // forces a fresh look at the computer
        await AfterTap.run?()
        return .result()
    }
}

/// Shows the next waiting question, when several chats need you.
struct NextPromptIntent: AppIntent {
    static var title: LocalizedStringResource = "Next question"
    static var isDiscoverable = false
    init() {}
    func perform() async throws -> some IntentResult {
        let all = Store.cached?.prompts ?? []
        if let now = Store.cached?.current(Store.focus), let i = all.firstIndex(where: { $0.id == now.id }) {
            Store.focus = all[(i + 1) % all.count].id
        }
        await AfterTap.run?()
        return .result()
    }
}

#if os(iOS)
extension DecideIntent: LiveActivityIntent {}
extension ReplyIntent: LiveActivityIntent {}
extension ChooseIntent: LiveActivityIntent {}
extension AwayIntent: LiveActivityIntent {}
extension PetIntent: LiveActivityIntent {}
extension DismissIntent: LiveActivityIntent {}
extension NextPromptIntent: LiveActivityIntent {}
#endif
