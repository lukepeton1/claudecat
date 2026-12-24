import Foundation
import WidgetKit

enum Store {
    // AltStore renames app groups when it re-signs, and records the new name in Info.plist.
    static let group: String = {
        let alt = Bundle.main.object(forInfoDictionaryKey: "ALTAppGroups") as? [String]
        return alt?.first { $0.hasPrefix("group.com.lukepeton.claudecat") } ?? "group.com.lukepeton.claudecat"
    }()
    static let defaults = UserDefaults(suiteName: group) ?? .standard

    static var address: String {
        get { defaults.string(forKey: "address") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "address") }
    }
    static var code: String {
        get { defaults.string(forKey: "code") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "code") }
    }
    /// Which waiting question is on show, when there are several.
    static var focus: String? {
        get { defaults.string(forKey: "focus") }
        set { defaults.set(newValue, forKey: "focus") }
    }
    static var live: Bool {
        get { defaults.object(forKey: "live") == nil || defaults.bool(forKey: "live") }
        set { defaults.set(newValue, forKey: "live") }
    }
    static var island: Bool {
        get { defaults.object(forKey: "island") == nil || defaults.bool(forKey: "island") }
        set { defaults.set(newValue, forKey: "island") }
    }
    static var cardStarted: Date? {
        get { defaults.object(forKey: "cardStarted") as? Date }
        set { defaults.set(newValue, forKey: "cardStarted") }
    }
    /// The app version that started the Live Activity.
    static var cardBuild: String? {
        get { defaults.string(forKey: "cardBuild") }
        set { defaults.set(newValue, forKey: "cardBuild") }
    }
    static var climbBest: Int {
        get { defaults.integer(forKey: "climbBest") }
        set { defaults.set(newValue, forKey: "climbBest") }
    }
    /// When iOS last let the widget redraw itself.
    static var drawn: Date? {
        get { defaults.object(forKey: "drawn") as? Date }
        set { defaults.set(newValue, forKey: "drawn") }
    }
    static var taps: Int {
        get { defaults.integer(forKey: "taps") }
        set { defaults.set(newValue, forKey: "taps") }
    }
    static var draft: Draft {
        get { read("draft") ?? Draft() }
        set { write("draft", newValue) }
    }
    static var flash: Flash? {
        get { read("flash") }
        set { write("flash", newValue) }
    }
    static var cached: ServerState? {
        get { read("state") }
        set { write("state", newValue) }
    }
    static var lastSeen: Date? {
        get { defaults.object(forKey: "lastSeen") as? Date }
        set { defaults.set(newValue, forKey: "lastSeen") }
    }
    private static func read<T: Decodable>(_ key: String) -> T? {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    private static func write<T: Encodable>(_ key: String, _ value: T?) {
        defaults.set(value.flatMap { try? JSONEncoder().encode($0) }, forKey: key)
    }
}

enum API {
    struct Gone: Error {}

    private static func send(_ path: String, _ body: Data? = nil, timeout: TimeInterval = 8) async throws -> Data {
        guard !Store.address.isEmpty, let url = URL(string: "http://\(Store.address)\(path)") else { throw URLError(.badURL) }
        var r = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        r.setValue("Bearer \(Store.code)", forHTTPHeaderField: "Authorization")
        if let body { r.httpMethod = "POST"; r.httpBody = body }
        let (data, response) = try await URLSession.shared.data(for: r)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 410 { throw Gone() }
        if status != 200 { throw URLError(.badServerResponse) }
        return data
    }

    static func state() async throws -> ServerState { try keep(await send("/state")) }

    /// Returns when something changes on the computer, or after about 25 seconds.
    static func wait(_ version: Double) async throws -> ServerState {
        try keep(await send("/wait?v=\(Int(version))", timeout: 40))
    }

    private static func keep(_ data: Data) throws -> ServerState {
        let s = try JSONDecoder().decode(ServerState.self, from: data)
        Store.cached = s
        Store.lastSeen = Date()
        return s
    }

    static func note(_ text: String) async { _ = try? await send("/note", try JSONEncoder().encode(["text": text])) }

    static func setAway(_ on: Bool) async throws {
        _ = try await send("/away", try JSONEncoder().encode(["on": on]))
        _ = try? await state()
    }

    static func setDoneSeconds(_ seconds: Int) async throws {
        _ = try await send("/settings", try JSONEncoder().encode(["doneSeconds": seconds]))
        _ = try? await state()
    }

    /// Sends an answer and records what happened, so every screen can show it.
    static func answer(_ a: Answer, summary: String) async {
        do {
            _ = try await send("/answer", try JSONEncoder().encode(a))
            Store.flash = Flash(kind: "sent", text: summary, at: Date())
            Store.draft = Draft()
            _ = try? await state()
        } catch is Gone {
            Store.flash = Flash(kind: "closed", text: "Already answered or expired", at: Date())
            _ = try? await state()
        } catch {
            Store.flash = Flash(kind: "failed", text: "Couldn't reach your computer", at: Date())
        }
    }
}
