#if DEBUG
import SwiftUI

/// Lock Screen cards on one page, for the automated screenshots. Not part of the real app.
struct CardSamples: View {
    private let chat = "Build parts L1 and L2 of the site"
    private func state(_ p: [Prompt], _ jobs: [Job] = [], _ n: [Notice] = []) -> Entry {
        Entry(state: ServerState(away: true, activity: Doing(status: "idle", project: "", text: ""), prompts: p, notices: n, tasks: jobs))
    }
    var body: some View {
        let id = "session_a1"
        let done = Prompt(id: "1", kind: "done", project: chat, chat: id, title: "The site is built and all 14 tests pass. You can open it whenever you like. I also tidied up the menu, fixed two broken links and made the pictures load faster on phones.")
        let ask = Prompt(id: "2", kind: "question", project: chat, chat: id, title: "", questions: [
            Question(question: "What background color?", header: "", multiSelect: false, options: ["White", "Gray", "Dark"].map { Option(label: $0, description: "") })])
        let run = Prompt(id: "3", kind: "permission", project: "☁ api", title: "Run this command?", detail: "npm test", canAlways: true)
        let job = Job(id: "j", project: chat, status: "working", step: "Edited index.html", since: Date().timeIntervalSince1970 * 1000 - 9e4, chat: id)
        VStack(spacing: 12) {
            ForEach(Array([state([done]), state([ask, done]), state([run]), state([], [job]), state([], [], [Notice(id: "n", project: chat, text: "Sign in to continue", chat: id)])].enumerated()), id: \.offset) { _, e in
                LockCard(e: e).background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(Color.bg))
            }
        }
        .padding(12).frame(maxWidth: .infinity, maxHeight: .infinity).background(Color(hex: 0x45506A))
    }
}
#endif
