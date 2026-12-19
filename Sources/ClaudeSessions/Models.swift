import Foundation

struct SessionSummary: Identifiable, Hashable {
    let id: String
    let fileURL: URL
    let projectDir: String
    var cwd: String?
    var customTitle: String?
    var aiTitle: String?
    var firstPrompt: String?
    var lastPrompt: String?
    var created: Date?
    var modified: Date
    var size: Int64
    var userMessages: Int = 0
    var assistantMessages: Int = 0
    var cost: Double?
    var gitBranch: String?
    var prURL: String?
    var model: String?
    var version: String?
    var provider: ProviderID = .claude
    /// App-side name for sessions whose tool has no rename of its own.
    var alias: String?

    var displayTitle: String {
        if let t = alias?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let t = customTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty { return t }
        if let t = aiTitle, !t.isEmpty { return t }
        if let p = firstPrompt, !p.isEmpty { return String(p.prefix(80)) }
        return "(empty session)"
    }

    var subtitle: String? {
        if customTitle != nil || alias != nil, let a = aiTitle { return a }
        return lastPrompt ?? firstPrompt
    }

    /// Recently written → probably still open in a CLI somewhere.
    var isActive: Bool { Date().timeIntervalSince(modified) < 120 }

    var isRenamed: Bool { customTitle != nil || alias != nil }

    var projectPath: String {
        if let cwd { return cwd }
        return provider == .claude ? SessionSummary.decode(projectDir: projectDir) : "(unknown project)"
    }

    static func decode(projectDir: String) -> String {
        // Lossy fallback: "-Users-me-repo" -> "/Users/me/repo"
        projectDir.replacingOccurrences(of: "-", with: "/")
    }
}

struct ProjectGroup: Identifiable, Hashable {
    let id: String
    var path: String
    var sessions: [SessionSummary]

    var name: String { (path as NSString).lastPathComponent }
    var lastModified: Date { sessions.map(\.modified).max() ?? .distantPast }
    var totalCost: Double { sessions.compactMap(\.cost).reduce(0, +) }
    /// Claude Code's per-project folder (~/.claude/projects/<path with non-alphanumerics → ->).
    var claudeDir: URL {
        let name = sessions.first { $0.provider == .claude }?.projectDir
            ?? path.replacingOccurrences(of: "[^A-Za-z0-9]", with: "-", options: .regularExpression)
        return SessionStore.projectsRoot.appendingPathComponent(name)
    }
    var memoryURL: URL { claudeDir.appendingPathComponent("memory") }
    var providers: [ProviderID] { Array(Set(sessions.map(\.provider))).sorted { $0.rawValue < $1.rawValue } }
}

struct TranscriptItem: Identifiable {
    enum Kind {
        case user(String)
        case assistant(String)
        case thinking(String)
        case tool(name: String, summary: String, input: String)
        case command(String)
        case commandOutput(String)
        case system(String)
    }

    let id: Int
    let kind: Kind
    let timestamp: Date?
    var result: String?
    var resultIsError = false
}

enum TerminalApp: String, CaseIterable, Identifiable {
    case terminal = "Terminal"
    case iterm = "iTerm"
    case warp = "Warp"
    var id: String { rawValue }
}

enum SortOrder: String, CaseIterable, Identifiable {
    case modified = "Last Modified"
    case created = "Created"
    case title = "Title"
    case cost = "Cost"
    case size = "Size"
    var id: String { rawValue }
}
