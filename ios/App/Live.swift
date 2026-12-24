import UIKit
import SwiftUI
import WidgetKit
import ActivityKit
import AVFoundation
import CoreLocation
import UserNotifications

/// Follows the computer, and passes what it hears to the widget, the Lock Screen card and notifications.
@MainActor
final class Model: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Model()
    static let build = ["CFBundleShortVersionString", "CFBundleVersion"].compactMap { Bundle.main.object(forInfoDictionaryKey: $0) as? String }.joined(separator: ".")

    @Published var state: ServerState?
    @Published var online = false
    @Published var tried = false
    @Published var flash: Flash?
    @Published var focus: String?

    private var loop: Task<Void, Never>?
    private var nudge: Task<Void, Never>?
    private var known: Set<String> = []
    private var look = ""
    private var active = false
    private var cardAt = Date.distantPast
    private let awake = KeepAwake()

    var prompt: Prompt? { online ? state?.current(focus) : nil }

    private override init() {
        super.init()
        UNUserNotificationCenter.current().delegate = self
        AfterTap.run = { await Model.shared.tapped() }
    }

    func start() {
        active = true
        restart()
        applyLive()
    }
    func leave() {
        active = false
        WidgetCenter.shared.reloadAllTimelines()
    }
    func restart() {
        loop?.cancel()
        loop = Task { [weak self] in
            var version = 0.0
            var failures = 0
            while !Task.isCancelled {
                do {
                    let s = try await API.wait(version)
                    if Task.isCancelled { return }
                    version = s.version ?? 0
                    failures = 0
                    self?.apply(s)
                    // An older server has no long wait, so do not hammer it.
                    if s.version == nil { try? await Task.sleep(for: .seconds(2)) }
                } catch {
                    if Task.isCancelled { return }
                    failures += 1
                    if failures == 2 { self?.lost() }
                    try? await Task.sleep(for: .seconds(min(20, failures * 2)))
                }
            }
        }
    }

    private func apply(_ s: ServerState) {
        let back = !online
        let before = state
        state = s
        online = true
        tried = true
        if back || s.look != look {
            look = s.look
            redraw(asking: s.prompts.contains { !known.contains($0.id) })
        }
        if before != nil || active { updateCard(changed: back || before?.version != s.version) }
        let ids = Set(s.prompts.map(\.id))
        if !active { for p in s.prompts where !known.contains(p.id) { notify(p) } }
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: Array(known.subtracting(ids)))
        known = ids
    }
    private func lost() {
        online = false
        tried = true
        redraw(asking: false)
    }

    /// Asks iOS to redraw the widget, checks whether it did, and asks again if not.
    private func redraw(asking: Bool) {
        let asked = Date()
        WidgetCenter.shared.reloadAllTimelines()
        nudge?.cancel()
        guard !active, WidgetWatch.installed != false else { return }
        nudge = Task {
            for wait in [2.0, 4, 9, 20] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled { return }
                if let d = Store.drawn, d >= asked {
                    if asking { await API.note(String(format: "widget redrew %.1fs after a question", d.timeIntervalSince(asked))) }
                    return
                }
                WidgetCenter.shared.reloadAllTimelines()
            }
            if asking { await API.note("iOS ignored the widget refresh for 35s (\(awake.mode))") }
        }
    }

    // MARK: Lock Screen card

    private func updateCard(changed: Bool) {
        guard let s = state else { return }
        let cards = Activity<CatCard>.activities.filter { $0.activityState == .active || $0.activityState == .stale }
        guard Store.island, !Store.address.isEmpty else {
            for c in cards { Task { await c.end(nil, dismissalPolicy: .immediate) } }
            return
        }
        guard changed || Date().timeIntervalSince(cardAt) > 300 || cards.isEmpty else { return }
        cardAt = Date()
        // If the app is closed, nothing can update the card, so it says so after a while.
        let content = ActivityContent(state: CatCard.pack(s), staleDate: Date().addingTimeInterval(900), relevanceScore: s.prompts.isEmpty ? 50 : 100)
        if let card = cards.first {
            for extra in cards.dropFirst() { Task { await extra.end(nil, dismissalPolicy: .immediate) } }
            // Cards stop after eight hours, and an update can leave an old one behind, so swap in a new one while the app is open.
            if active, Store.cardBuild != Self.build || Date().timeIntervalSince(Store.cardStarted ?? .distantPast) > 4 * 3600 {
                Task { await card.end(nil, dismissalPolicy: .immediate) }
            } else {
                Task { await card.update(content) }
                return
            }
        }
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        if (try? Activity.request(attributes: CatCard(), content: content)) != nil {
            Store.cardStarted = Date()
            Store.cardBuild = Self.build
        }
    }

    /// After a tap on the widget or card, which may have started the app from cold.
    func tapped() async {
        if loop == nil { restart() }
        if let s = Store.cached { state = s; online = true }
        updateCard(changed: true)
        WidgetCenter.shared.reloadAllTimelines()
        if Store.flash != nil {
            Task {
                try? await Task.sleep(for: .seconds(4))
                if Store.flash?.kind == "sent" { Store.flash = nil }
                self.updateCard(changed: true)
            }
        }
    }

    // MARK: Actions

    enum Outcome { case sent, closed, failed(String) }

    func answer(_ a: Answer) async -> Outcome {
        await API.answer(a, summary: "Sent")
        let f = Store.flash
        Store.flash = nil
        restart()
        WidgetCenter.shared.reloadAllTimelines()
        return f?.kind == "sent" ? .sent : f?.kind == "closed" ? .closed : .failed(f?.text ?? "That wasn't sent")
    }
    func setAway(_ on: Bool) async {
        state?.away = on
        do { try await API.setAway(on) } catch { flash = Flash(kind: "failed", text: "Couldn't reach your PC", at: Date()) }
        restart()
    }
    func setDoneSeconds(_ seconds: Int) async {
        let old = state?.doneSeconds
        state?.doneSeconds = seconds
        do { try await API.setDoneSeconds(seconds) } catch {
            state?.doneSeconds = old
            flash = Flash(kind: "failed", text: "Couldn't reach your PC", at: Date())
        }
        restart()
    }
    /// Opens a chat in the Claude app. A waiting question goes back to the chat, which can't show it until then.
    func openChat(_ chat: String?, handBack id: String? = nil) {
        guard let url = ChatLink.claude(chat) else { return }
        UIApplication.shared.open(url)
        if let id { Task { _ = await answer(Answer(id: id, action: "skip")) } }
    }
    func show(_ id: String) { focus = id; Store.focus = id }

    func applyLive() {
        if Store.live && !Store.address.isEmpty {
            awake.start()
            if !UserDefaults.standard.bool(forKey: "quiet") {
                UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
            }
        } else { awake.stop() }
        updateCard(changed: true)
        WidgetWatch.check()
    }

    /// Alerts carry the answers themselves: press and hold one to reply without opening anything.
    private func notify(_ p: Prompt) {
        let c = UNMutableNotificationContent()
        c.title = p.project
        c.body = p.kind == "done" ? "Finished. \(p.title.prefix(140))" : [p.title, p.kind == "permission" ? String((p.detail ?? "").prefix(140)) : ""].filter { !$0.isEmpty }.joined(separator: "\n")
        c.sound = .default
        c.categoryIdentifier = p.id
        let category = UNNotificationCategory(identifier: p.id, actions: actions(for: p), intentIdentifiers: [], options: p.kind == "done" ? .customDismissAction : [])
        let center = UNUserNotificationCenter.current()
        Task {
            // Each question has its own buttons, so keep the ones still waiting and drop the rest.
            let waiting = Set((state?.prompts ?? []).map(\.id))
            let kept = await center.notificationCategories().filter { waiting.contains($0.identifier) && $0.identifier != p.id }
            center.setNotificationCategories(kept.union([category]))
            _ = await center.notificationCategories() // make sure they are in place first
            try? await center.add(UNNotificationRequest(identifier: p.id, content: c, trigger: nil))
        }
    }

    private func actions(for p: Prompt) -> [UNNotificationAction] {
        func button(_ id: String, _ title: String, _ options: UNNotificationActionOptions = .authenticationRequired) -> UNNotificationAction {
            UNNotificationAction(identifier: id, title: title, options: options)
        }
        func typed(_ title: String) -> UNNotificationAction {
            UNTextInputNotificationAction(identifier: "text", title: title, options: .authenticationRequired, textInputButtonTitle: "Send", textInputPlaceholder: "")
        }
        switch p.kind {
        case "question":
            guard let qs = p.questions, qs.count == 1, let q = qs.first else { return [] } // several questions need the app
            let picks = q.multiSelect ? [] : q.options.prefix(4).enumerated().map { button("o\($0.offset)", $0.element.label) }
            return picks + [typed("Type an answer")]
        case "permission":
            // The alert shows 140 characters, so only offer to allow what can be read in full there.
            guard !(p.long ?? false), (p.detail ?? "").count <= 140 else { return [button("deny", "Deny")] }
            return [button("allow", "Allow once")] + (p.canAlways ?? false ? [button("always", "Always allow")] : []) + [button("deny", "Deny")]
        case "plan": return [button("deny", "Deny")]
        case "done": return [button("skip", "Dismiss", []), typed("Type the next task")]
        default: return []
        }
    }

    private func replied(_ id: String, _ action: String, _ text: String?) async {
        if action == UNNotificationDefaultActionIdentifier { return show(id) }
        guard let p = (state ?? Store.cached)?.prompts.first(where: { $0.id == id }) else {
            if action != UNNotificationDismissActionIdentifier { failedReply("That question was already closed.") }
            return
        }
        let typed = (text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var a: Answer?
        switch action {
        case "allow", "always", "deny", "skip": a = Answer(id: id, action: action)
        // Swiping away a finished alert dismisses its card too. A question stays until it is answered.
        case UNNotificationDismissActionIdentifier: if p.kind == "done" { a = Answer(id: id, action: "skip") }
        case "text" where !typed.isEmpty:
            if p.kind == "done" { a = Answer(id: id, action: "reply", text: typed) }
            else if let q = p.questions?.first { a = Answer(id: id, action: "answer", answers: [q.question: typed]) }
        default:
            if action.hasPrefix("o"), let i = Int(action.dropFirst()), let q = p.questions?.first, q.options.indices.contains(i) {
                a = Answer(id: id, action: "answer", answers: [q.question: q.options[i].label])
            }
        }
        guard let a else { return }
        await API.answer(a, summary: "Answer sent")
        // Never let a lost answer look like a sent one.
        if Store.flash?.kind != "sent" { failedReply(Store.flash?.text ?? "Your answer wasn't sent.") }
        await tapped()
    }
    private func failedReply(_ text: String) {
        let c = UNMutableNotificationContent()
        c.title = "Not sent"
        c.body = text
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "failed", content: c, trigger: nil))
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let id = response.notification.request.identifier
        let action = response.actionIdentifier
        let text = (response as? UNTextInputNotificationResponse)?.userText
        await self.replied(id, action, text)
    }
}

enum WidgetWatch {
    /// Unknown until iOS has answered.
    static var installed: Bool?
    static func check() {
        WidgetCenter.shared.getCurrentConfigurations { r in installed = (try? r.get()).map { !$0.isEmpty } }
    }
}

/// Keeps the app running in the background.
///
/// iOS redraws widgets freely for apps using location, as it does for maps and run trackers, but not reliably
/// for apps playing silence. So this uses location if allowed, ignoring where you are, and silence if not.
final class KeepAwake: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var session: CLBackgroundActivitySession?
    private var engine: AVAudioEngine?
    private var wanted = false
    private var watching = false
    private(set) var mode = "off"

    override init() {
        super.init()
        manager.delegate = self
        // Coarser settings let iOS pause the app.
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
        manager.distanceFilter = kCLDistanceFilterNone
        manager.pausesLocationUpdatesAutomatically = false
    }

    func start() {
        wanted = true
        switch manager.authorizationStatus {
        case .authorizedAlways, .authorizedWhenInUse:
            mode = "location"
            manager.allowsBackgroundLocationUpdates = true
            manager.showsBackgroundLocationIndicator = true
            if session == nil { session = CLBackgroundActivitySession() }
            manager.startUpdatingLocation()
            silenceOff()
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
            silenceOn()
        default:
            silenceOn()
        }
    }
    func stop() {
        wanted = false
        mode = "off"
        manager.stopUpdatingLocation()
        session?.invalidate()
        session = nil
        silenceOff()
    }
    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if wanted && manager.authorizationStatus != .notDetermined { start() }
    }
    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {} // deliberately unused
    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    private func silenceOff() {
        engine?.stop()
        engine = nil
        try? AVAudioSession.sharedInstance().setActive(false)
    }
    private func silenceOn() {
        mode = "sound"
        if !watching {
            watching = true
            for name in [AVAudioSession.interruptionNotification, AVAudioSession.mediaServicesWereResetNotification, .AVAudioEngineConfigurationChange] {
                NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                    let raw = n.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                    if raw == AVAudioSession.InterruptionType.began.rawValue { return }
                    guard let self, self.wanted, self.mode == "sound" else { return }
                    self.engine?.stop()
                    self.engine = nil
                    self.play()
                }
            }
        }
        if engine?.isRunning != true { play() }
    }
    private func play() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, options: .mixWithOthers)
        try? session.setActive(true)
        let engine = AVAudioEngine(), player = AVAudioPlayerNode()
        guard let format = AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1),
              let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 8000) else { return }
        silence.frameLength = 8000
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        guard (try? engine.start()) != nil else { return }
        player.scheduleBuffer(silence, at: nil, options: .loops)
        player.play()
        self.engine = engine
    }
}
