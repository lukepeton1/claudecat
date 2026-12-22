import AppIntents

/// Starts the Live Activity without opening the app: from the Action button, Siri or the Shortcuts app.
struct StartCardIntent: LiveActivityIntent {
    static var title: LocalizedStringResource = "Follow Claude"
    static var description = IntentDescription("Shows what Claude is doing on your Lock Screen and in the Dynamic Island.")
    func perform() async throws -> some IntentResult {
        Store.island = true
        _ = try? await API.state()
        await AfterTap.run?()
        return .result()
    }
}

struct CatShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartCardIntent(), phrases: ["Follow Claude with \(.applicationName)"], shortTitle: "Follow Claude", systemImageName: "cat.fill")
    }
}
