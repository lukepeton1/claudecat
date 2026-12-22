import SwiftUI
import WidgetKit

@main
struct ClaudeCatApp: App {
    init() { _ = Model.shared } // also when a tap on the widget starts the app in the background
    var body: some Scene {
        WindowGroup { RootView().preferredColorScheme(.dark).tint(.accent) }
    }
}

struct RootView: View {
    @ObservedObject private var model = Model.shared
    @Environment(\.scenePhase) private var phase
    @State private var settings = Store.address.isEmpty
    @State private var playing = UserDefaults.standard.bool(forKey: "game")

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let f = model.flash {
                    Text(f.text).font(.footnote.bold()).foregroundStyle(f.kind == "sent" ? Color.good : .bad).padding(8)
                }
                if let p = model.prompt {
                    chooser(p)
                    PromptView(prompt: p, model: model).id(p.id)
                } else { home }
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
                KnockItOff(waiting: model.prompt?.project) { playing = false }
            }
        }
        .onChange(of: phase, initial: true) { _, now in
            if now == .active { model.start() } else if now == .background { model.leave() }
        }
        .onOpenURL { url in
            if url.pathComponents.count > 1 { model.show(url.lastPathComponent) }
            playing = false
        }
    }

    /// One tab per waiting chat.
    @ViewBuilder private func chooser(_ now: Prompt) -> some View {
        if let all = model.state?.prompts, all.count > 1 {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(all) { p in
                        Button { model.show(p.id) } label: {
                            Text(p.project).font(.footnote.weight(.semibold)).lineLimit(1).frame(maxWidth: 170)
                                .padding(.horizontal, 12).frame(height: 32)
                                .background(Capsule().fill(p.id == now.id ? Color.accent.opacity(0.25) : Color.panel))
                                .overlay(Capsule().strokeBorder(p.id == now.id ? Color.accent : .clear, lineWidth: 1.5))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal).padding(.vertical, 8)
            }
        }
    }

    private var home: some View {
        let jobs = model.online ? model.state?.jobs ?? [] : []
        let busy = jobs.filter(\.working).count
        return VStack(spacing: 14) {
            Playground(pose: !model.online && model.tried ? "wait" : busy > 0 ? "type" : "sit")
            VStack(spacing: 4) {
                Text(!model.tried ? "Looking for your PC…" : !model.online ? "Can't reach your PC" : busy > 0 ? (busy == 1 ? "1 chat working" : "\(busy) chats working") : "Nothing needs you")
                    .font(.title3.weight(.semibold))
                if let n = model.state?.notices?.first, model.online {
                    Text("\(n.project) needs you at the PC").font(.subheadline).foregroundStyle(Color.accent).lineLimit(1)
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
                        }
                        .padding(.horizontal, 14).padding(.vertical, 9)
                    }
                }
                .padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.panel))
            }
            AwayRow(on: model.state?.away ?? false, idle: model.state?.idle ?? false, enabled: model.online) { on in
                Task { await model.setAway(on) }
            }
            Button { playing = true } label: {
                HStack(spacing: 12) {
                    CatView(pose: "swat").frame(width: 44, height: 38)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Knock It Off").font(.headline)
                        Text(Store.best > 0 ? "Best: \(Store.best)" : "Tap to shove things off a shelf").font(.caption).foregroundStyle(Color.dim)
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
                    LabeledContent("Widget last redrew") {
                        if let d = Store.drawn { Text("\(d, style: .relative) ago") } else { Text("Never") }
                    }
                } footer: {
                    Text("If the widget still lags, turn on WidgetKit Developer Mode in iPhone Settings > Developer. It lifts Apple's refresh limit.")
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
