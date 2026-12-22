#if os(iOS)
import ActivityKit
import Foundation

/// The Lock Screen card and Dynamic Island. iOS allows it 4 KB, so it carries only what is on show.
struct CatCard: ActivityAttributes {
    struct ContentState: Codable, Hashable { var json: String }

    struct Payload: Codable {
        var state: ServerState
        var draft: Draft
        var flash: Flash?
        var taps: Int
    }

    static func pack(_ full: ServerState) -> ContentState {
        var s = full
        let now = full.current(Store.focus)
        let draft = now.map { Store.draft.id == $0.id ? Store.draft : Draft(id: $0.id) } ?? Draft()
        // Other waiting questions are only counted, so their contents can go.
        s.prompts = full.prompts.map { p in
            var p = p
            if p.id != now?.id { return Prompt(id: p.id, kind: p.kind, project: "", session: p.session, title: "") }
            p.title = String(p.title.prefix(160))
            p.note = nil
            if p.kind == "done" { p.detail = nil }
            if let d = p.detail, d.count > 260 { p.detail = String(d.prefix(260)); p.long = true }
            p.questions = p.questions?.enumerated().map { i, q in
                var q = q
                q.question = String(q.question)
                q.options = i == min(draft.index, (p.questions?.count ?? 1) - 1) ? q.options.map { Option(label: $0.label, description: "") } : []
                return q
            }
            p.fields = nil
            return p
        }
        s.tasks = Array((full.tasks ?? []).prefix(4)).map { t in var t = t; t.project = String(t.project.prefix(40)); t.step = String(t.step.prefix(40)); return t }
        s.notices = full.notices.map { Array($0.prefix(1)) }
        s.activity.text = ""
        let flash = Store.flash.flatMap { Date().timeIntervalSince($0.at) < 8 ? $0 : nil }
        let data = (try? JSONEncoder().encode(Payload(state: s, draft: draft, flash: flash, taps: Store.taps))) ?? Data()
        if data.count > 3300 {
            // Too big to show whole: offer to open the app instead.
            s.prompts = s.prompts.map { p in
                p.id == now?.id ? Prompt(id: p.id, kind: "form", project: String(p.project.prefix(40)), session: p.session, title: String(p.title.prefix(100))) : p
            }
            let small = (try? JSONEncoder().encode(Payload(state: s, draft: Draft(), flash: nil, taps: Store.taps))) ?? Data()
            return ContentState(json: String(decoding: small, as: UTF8.self))
        }
        return ContentState(json: String(decoding: data, as: UTF8.self))
    }
}

extension CatCard.ContentState {
    var entry: Entry {
        guard let p = try? JSONDecoder().decode(CatCard.Payload.self, from: Data(json.utf8)) else { return Entry() }
        return Entry(state: p.state, flash: p.flash, draft: p.draft, taps: p.taps, focus: p.state.prompts.first { !$0.title.isEmpty || $0.questions != nil }?.id)
    }
}
#endif
