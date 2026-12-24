import SwiftUI
import WidgetKit

@main
struct ClaudeCatApp: App {
    init() { _ = Model.shared } // also when a tap on the widget starts the app in the background
    var body: some Scene {
        WindowGroup {
            Group {
                #if DEBUG
                if UserDefaults.standard.bool(forKey: "cards") { CardSamples() } else { RootView() }
                #else
                RootView()
                #endif
            }
            .preferredColorScheme(.dark).tint(.accent) }
    }
}

struct RootView: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.scenePhase) private var phase
    @State private var settings = Store.address.isEmpty
    @State private var playing = false

    @State private var hidden = false
    @State private var cheer = false

    private var waiting: [Prompt] { model.online ? model.state?.prompts ?? [] : [] }

    var body: some View {
        NavigationStack {
            ZStack {
                // Behind the game the home screen would only use up power.
                if playing { Color.bg } else { home }
                Deck(model: model, hidden: $hidden) {
                    withAnimation { cheer = true }
                    Task { try? await Task.sleep(for: .seconds(2.5)); withAnimation { cheer = false } }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.bg)
            .navigationTitle("ClaudeCat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button { settings = true } label: { Image(systemName: "gearshape") } }
            }
            .sheet(isPresented: $settings) { SettingsView { model.restart(); model.applyLive() } }
            .fullScreenCover(isPresented: $playing) {
                ClimbView(waiting: waiting.first { $0.kind != "done" }?.project) { playing = false }
            }
        }
        #if DEBUG
        .task {
            guard UserDefaults.standard.bool(forKey: "game") else { return }
            try? await Task.sleep(for: .seconds(3))
            playing = true
        }
        #endif
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { model.start() } else if now == .background { model.leave() }
        }
        .onOpenURL { url in
            if url.host() == "chat" {
                model.openChat(url.lastPathComponent, handBack: URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "p" }?.value)
                return
            }
            if url.pathComponents.count > 1 { model.show(url.lastPathComponent) }
            playing = false
            hidden = false
        }
    }

    private var home: some View {
        let jobs = model.online ? model.state?.jobs ?? [] : []
        let busy = jobs.filter(\.working).count
        return VStack(spacing: 14) {
            Playground(pose: cheer ? "happy" : !model.online && model.tried ? "wait" : busy > 0 ? "type" : "sit")
            VStack(spacing: 4) {
                Text(cheer ? "All caught up" : !model.tried ? "Looking for your PC…" : !model.online ? "Can't reach your PC" : busy > 0 ? (busy == 1 ? "1 chat working" : "\(busy) chats working") : "Nothing needs you")
                    .font(.title3.weight(.semibold))
                if let n = model.state?.notices?.first, model.online {
                    Text("\(n.project) needs you at the PC").font(.subheadline).foregroundStyle(Color.accent).lineLimit(1)
                    if n.opens != nil { Button("Open chat ↗") { model.openChat(n.opens) }.font(.subheadline.weight(.semibold)) }
                }
            }
            if !jobs.isEmpty {
                VStack(spacing: 0) {
                    ForEach(jobs.prefix(4)) { j in
                        HStack(spacing: 10) {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(j.project).font(.subheadline.weight(.semibold)).lineLimit(1)
                                Text(j.working ? (j.step.isEmpty ? "Thinking" : j.step) : "Finished").font(.caption).foregroundStyle(Color.dim).lineLimit(1)
                            }
                            Spacer()
                            if j.working { Text(j.start, style: .timer).font(.subheadline.monospacedDigit()).foregroundStyle(Color.accent) }
                            else { Image(systemName: "checkmark").foregroundStyle(Color.good) }
                            if j.opens != nil { Image(systemName: "arrow.up.right").font(.caption.bold()).foregroundStyle(Color.dim) }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9).contentShape(Rectangle())
                        .onTapGesture { model.openChat(j.opens) }
                        .accessibilityAddTraits(j.opens != nil ? .isButton : [])
                    }
                }
                .padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.panel))
            }
            if hidden && !waiting.isEmpty {
                Button { withAnimation(.spring(response: 0.45, dampingFraction: 0.78)) { hidden = false } } label: {
                    HStack {
                        CatView(pose: "peek").frame(width: 40, height: 34)
                        Text(waiting.count == 1 ? "1 waiting for you" : "\(waiting.count) waiting for you").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.up").foregroundStyle(Color.accent)
                    }
                    .padding(14).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.accent.opacity(0.2)))
                }
                .buttonStyle(.plain)
            }
            AwayRow(on: model.state?.away ?? false, idle: model.state?.idle ?? false, enabled: model.online) { on in
                Task { await model.setAway(on) }
            }
            Button { playing = true } label: {
                HStack(spacing: 12) {
                    CatView(pose: "walk").frame(width: 44, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Cat Tree").font(.headline)
                        Text(Store.climbBest > 0 ? "Best \(Store.climbBest)" : "How high can the cat get?").font(.caption).foregroundStyle(Color.dim)
                    }
                    Spacer()
                    Image(systemName: "play.fill").foregroundStyle(Color.accent)
                }
                .padding(14).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.panel))
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal).padding(.bottom, 10)
    }
}

struct AwayRow: View {
    var on: Bool
    var idle: Bool
    var enabled: Bool
    var set: (Bool) -> Void
    var body: some View {
        Toggle(isOn: Binding(get: { on }, set: set)) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Away").font(.headline)
                Text(on ? "Every question comes here" : idle ? "PC is idle, so questions come here" : "Questions stay on your PC while you use it")
                    .font(.caption).foregroundStyle(Color.dim)
            }
        }
        .tint(.accent)
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.panel))
        .disabled(!enabled).opacity(enabled ? 1 : 0.5)
    }
}

struct SettingsView: View {
    var saved: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = Store.address
    @State private var code = Store.code
    @State private var live = Store.live
    @State private var island = Store.island
    @ObservedObject private var model = Model.shared
    private static let waits = [30, 60, 120, 300, 600, 1800, 3500]
    private static func span(_ s: Int) -> String {
        s == 3500 ? "1 hour" : s < 60 ? "\(s) seconds" : s == 60 ? "1 minute" : "\(s / 60) minutes"
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("From the installer on your computer") {
                    TextField("Address, like 100.x.x.x:8737", text: $address)
                    SecureField("Code", text: $code)
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                Section {
                    if let now = model.state?.doneSeconds {
                        Picker("Auto-dismiss finished chats", selection: Binding(get: { now }, set: { n in Task { await model.setDoneSeconds(n) } })) {
                            ForEach(Set(Self.waits + [now]).sorted(), id: \.self) { Text(Self.span($0)).tag($0) }
                        }
                    } else {
                        LabeledContent("Auto-dismiss finished chats", value: "Not available")
                    }
                } footer: {
                    Text(model.state?.doneSeconds != nil
                         ? "If you don't reply in this time, the card clears and the chat stops waiting. You can still reply in Claude. Questions and approvals are never dismissed this way."
                         : "Needs a connection to your PC, running the latest ClaudeCat.")
                }
                Section {
                    Toggle("Live updates", isOn: $live)
                } footer: {
                    Text("Keeps the widget current and sends alerts while the app is in the background. iOS only allows this for apps using location, so ClaudeCat asks for it. It never reads, saves or sends where you are. Uses some battery, and stops if you swipe the app away.")
                }
                Section {
                    Toggle("Dynamic Island and Lock Screen", isOn: $island)
                } footer: {
                    Text("Shows waiting questions and working chats there too, with the same buttons. It ends after eight hours. Opening the app, or the Follow Claude shortcut, starts it again.")
                }
                Section {
                    Text("Cloud chats open straight from their card. For chats on your PC, turn on Remote Control in Claude first.")
                    LabeledContent("Version", value: Model.build)
                    LabeledContent("Widget last redrew") {
                        if let d = Store.drawn { Text("\(d, style: .relative) ago") } else { Text("Never") }
                    }
                } footer: {
                    Text("iOS decides when widgets redraw. The Live Activity is the one that stays current.")
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                Button("Save") {
                    Store.address = address
                    Store.code = code
                    Store.live = live
                    Store.island = island
                    WidgetCenter.shared.reloadAllTimelines()
                    saved()
                    dismiss()
                }
            }
        }
    }
}
