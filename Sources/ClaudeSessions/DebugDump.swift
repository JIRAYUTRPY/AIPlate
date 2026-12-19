import Foundation

/// `ClaudeSessions --dump [session-id]` — prints what the parsers see and exits.
/// Used by the CI smoke test (with CLAUDE_CONFIG_DIR / CODEX_HOME / GEMINI_DIR pointing at fixtures).
enum DebugDump {
    static func run(_ args: [String]) {
        let t0 = Date()
        var all: [SessionSummary] = []
        for p in Providers.available {
            all += p.sessionFiles().map { p.summarize($0) }
        }
        print("parsed \(all.count) files in \(String(format: "%.2f", Date().timeIntervalSince(t0)))s")
        if let id = args.first {
            guard let s = all.first(where: { $0.id == id }) else { print("not found: \(id)"); exit(1) }
            let items = s.providerImpl.transcript(s)
            print("\(s.provider.rawValue) | \(s.displayTitle): \(items.count) items")
            for i in items.prefix(40) {
                print(" -", String(String(describing: i.kind).prefix(140)).replacingOccurrences(of: "\n", with: " "),
                      i.result.map { "→ \($0.count) chars" } ?? "")
            }
            return
        }
        for s in all.sorted(by: { $0.modified > $1.modified }).prefix(30) {
            print("\(s.provider.rawValue) | \(s.id.prefix(8)) | \(s.displayTitle.prefix(40)) | u:\(s.userMessages) a:\(s.assistantMessages) | \(s.model ?? "-") | \(s.gitBranch ?? "-") | \(s.cwd ?? "?")")
        }
    }
}
