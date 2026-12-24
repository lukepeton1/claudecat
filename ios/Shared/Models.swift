import Foundation

struct Option: Codable, Hashable { var label: String; var description: String }
struct Question: Codable, Hashable { var question: String; var header: String; var multiSelect: Bool; var options: [Option] }
struct Field: Codable, Hashable { var name: String; var title: String; var type: String; var options: [JSONValue]; var required: Bool }

enum JSONValue: Codable, Hashable {
    case string(String), number(Double), bool(Bool)
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else { self = .string((try? c.decode(String.self)) ?? "") }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        switch self {
        case .string(let s): try c.encode(s)
        case .number(let n): try c.encode(n)
        case .bool(let b): try c.encode(b)
        }
    }
    var text: String {
        switch self {
        case .string(let s): return s
        case .number(let n): return n == n.rounded() && abs(n) < 1e15 ? String(Int(n)) : String(n)
        case .bool(let b): return String(b)
        }
    }
}

struct Prompt: Codable, Identifiable, Hashable {
    var id: String
    var kind: String
    var project: String
    var session: String? = nil
    /// The chat's id at claude.ai/code, when the Claude app can open it.
    var chat: String? = nil
    var title: String
    var detail: String?
    var long: Bool?
    var note: String?
    var canAlways: Bool?
    var questions: [Question]?
    var fields: [Field]?
}
struct Doing: Codable, Hashable { var status: String; var project: String; var text: String }
/// One chat and what it is up to.
struct Job: Codable, Hashable, Identifiable {
    var id: String
    var project: String
    var status: String
    var step: String
    var since: Double
    var chat: String? = nil
    var working: Bool { status == "working" }
    var start: Date { Date(timeIntervalSince1970: since / 1000) }
}
struct Notice: Codable, Hashable { var id: String; var project: String; var text: String; var chat: String? = nil }
struct ServerState: Codable {
    var away: Bool
    var activity: Doing
    var prompts: [Prompt]
    var version: Double? = nil
    var idle: Bool? = nil
    /// How long the computer keeps a finished chat waiting. Missing on an older server.
    var doneSeconds: Int? = nil
    var notices: [Notice]? = nil
    var tasks: [Job]? = nil

    /// Chats that are not already on show as a question.
    var jobs: [Job] { (tasks ?? []).filter { t in !prompts.contains { $0.session == t.id } } }
    var busy: Int { jobs.filter(\.working).count }
    /// Changes only when the widget would look different, so refreshes are not wasted on small steps.
    var look: String {
        (prompts.map(\.id) + (notices ?? []).map(\.id) + jobs.map { $0.id + $0.status + $0.project } + ["\(away)\(toPhone)"]).joined(separator: "|")
    }

    /// Questions come to the phone when you say so, or when the PC has been left alone.
    var toPhone: Bool { away || (idle ?? false) }
    func current(_ focus: String?) -> Prompt? { prompts.first { $0.id == focus } ?? prompts.first }
}

struct Answer: Encodable {
    var id: String
    var action: String
    var answers: [String: String]? = nil
    var text: String? = nil
    var content: [String: JSONValue]? = nil
}

/// Choices made on the widget but not sent yet.
struct Draft: Codable {
    var id = ""
    var index = 0
    var answers: [String: String] = [:]
    var picked: [String] = []
}
/// Short-lived result of the last tap.
struct Flash: Codable { var kind: String; var text: String; var at: Date }

/// Links that open a chat in the Claude app.
enum ChatLink {
    /// Stands in for a cloud chat whose own address isn't known: the list of chats in Claude.
    static let list = "list"
    /// What to open for a chat, or nil when nothing can be. Chats on the PC need Remote Control.
    static func target(_ chat: String?, _ project: String) -> String? { claude(chat) != nil ? chat : project.hasPrefix("☁") ? list : nil }
    /// For cards: they can only open this app, which then opens the chat.
    static func own(_ target: String, prompt: String?) -> URL { URL(string: "claudecat://chat/\(target)" + (prompt.map { "?p=\($0)" } ?? ""))! }
    static func claude(_ target: String?) -> URL? {
        if target == list { return URL(string: "https://claude.ai/code") }
        guard let target, target.range(of: "^session_[A-Za-z0-9]+$", options: .regularExpression) != nil else { return nil }
        return URL(string: "https://claude.ai/code/\(target)")
    }
}
extension Prompt { var opens: String? { ChatLink.target(chat, project) } }
extension Job { var opens: String? { ChatLink.target(chat, project) } }
extension Notice { var opens: String? { ChatLink.target(chat, project) } }
