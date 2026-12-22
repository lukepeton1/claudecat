import SwiftUI
import WidgetKit
import ActivityKit

struct Provider: TimelineProvider {
    private func entry(_ state: ServerState?, _ online: Bool) -> Entry {
        let flash = Store.flash.flatMap { Date().timeIntervalSince($0.at) < Self.hold($0) ? $0 : nil }
        return Entry(state: state, online: online, flash: flash, draft: Store.draft, taps: Store.taps, focus: Store.focus,
                     paired: !Store.address.isEmpty)
    }
    private static func hold(_ f: Flash) -> TimeInterval { f.kind == "sent" ? 8 : 60 }

    func placeholder(in context: Context) -> Entry { Entry() }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(entry(Store.cached, true)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            Store.drawn = Date()
            var fresh: ServerState?
            // The app, or the button just tapped, may have fetched this a moment ago.
            if let seen = Store.lastSeen, Date().timeIntervalSince(seen) < 4 { fresh = Store.cached }
            if fresh == nil { fresh = try? await API.state() }
            if fresh == nil { fresh = try? await API.state() }
            let now = entry(fresh ?? Store.cached, fresh != nil)
            var entries = [now]
            if let f = now.flash {
                var later = now
                later.date = f.at.addingTimeInterval(Self.hold(f))
                later.flash = nil
                entries.append(later)
            }
            // A fallback only. iOS allows a few dozen of these a day, so asking more often would run out by noon.
            completion(Timeline(entries: entries, policy: .after(Date().addingTimeInterval(20 * 60))))
        }
    }
}

struct WidgetRoot: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.widgetRenderingMode) private var mode
    var e: Entry
    var body: some View {
        WidgetBody(e: e, family: family, tinted: mode != .fullColor).containerBackground(Color.bg, for: .widget)
    }
}

struct ClaudeCatWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ClaudeCat", provider: Provider()) { WidgetRoot(e: $0) }
            .configurationDisplayName("ClaudeCat")
            .description("Answer Claude Code from your Home Screen.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
            .contentMarginsDisabled()
    }
}

struct CatCardWidget: Widget {
    private func info(_ c: ActivityViewContext<CatCard>) -> CardInfo {
        var e = c.state.entry
        e.online = !c.isStale
        return CardInfo(e: e)
    }
    /// Short enough to sit snug against the camera.
    @ViewBuilder private func brief(_ i: CardInfo) -> some View {
        Group {
            if !i.e.online { Text("–").foregroundStyle(Color.dim) }
            else if i.waiting > 0 { Text(i.waiting == 1 ? "Reply" : "\(i.waiting) asks").foregroundStyle(Color.accent) }
            else if let j = i.working.first {
                Text(j.start, style: .timer).monospacedDigit().multilineTextAlignment(.trailing).foregroundStyle(Color.accent).frame(width: 46, alignment: .trailing)
            } else { Text(i.jobs.isEmpty ? "zz" : "Done").foregroundStyle(i.jobs.isEmpty ? Color.dim : .good) }
        }
        .font(.system(size: 14, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.7)
    }

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CatCard.self) { c in
            LockCard(e: info(c).e)
                .widgetURL(info(c).link)
                .activityBackgroundTint(Color.bg)
                .activitySystemActionForegroundColor(Color.ink)
        } dynamicIsland: { c in
            let i = info(c)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    HStack(spacing: 6) {
                        CatView(pose: i.pose, frame: i.e.taps).frame(width: 33, height: 28)
                        Text(i.status.0).font(.system(size: 13, weight: .bold)).foregroundStyle(i.status.1).lineLimit(2).minimumScaleFactor(0.8)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if i.prompt == nil, i.jobs.count == 1, let j = i.jobs.first { CardClock(job: j).frame(height: 28) }
                    else { Text(i.chat).font(.system(size: 12, weight: .medium)).foregroundStyle(Color.dim).lineLimit(2).multilineTextAlignment(.trailing).frame(minHeight: 28) }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 6) {
                        if i.prompt == nil, i.jobs.count == 1, let j = i.jobs.first {
                            Text(j.project).font(.system(size: 16, weight: .semibold)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        CardBody(e: i.e)
                    }
                    .foregroundStyle(Color.ink)
                }
            } compactLeading: {
                CatView(pose: i.pose).frame(width: 28, height: 24)
            } compactTrailing: {
                brief(i)
            } minimal: {
                if i.e.online && i.waiting > 0 { Text("\(i.waiting)").font(.system(size: 16, weight: .heavy)).foregroundStyle(Color.accent) }
                else { CatView(pose: i.pose).frame(width: 26, height: 22) }
            }
            .widgetURL(i.link)
            .keylineTint(Color.accent)
        }
    }
}

@main
struct Widgets: WidgetBundle {
    var body: some Widget {
        ClaudeCatWidget()
        CatCardWidget()
    }
}
