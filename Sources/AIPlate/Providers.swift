import CryptoKit
import Foundation

// MARK: - Provider model
//
// Each AI tool that keeps session history on disk is a `SessionProvider`.
// To add one (e.g. a local model runner), implement the protocol and append it
// to `Providers.all`. See docs/PROVIDERS.md.

enum ProviderID: String, CaseIterable, Identifiable, Hashable {
    case claude, codex, gemini
    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .claude: return "Claude Code"
        case .codex: return "Codex (GPT)"
        case .gemini: return "Gemini CLI"
        }
    }

    var shortName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        case .gemini: return "Gemini"
        }
    }

    var icon: String {
        switch self {
        case .claude: return "sparkle"
        case .codex: return "chevron.left.forwardslash.chevron.right"
        case .gemini: return "diamond"
        }
    }

    var colorHex: UInt32 {
        switch self {
        case .claude: return 0xE38B5B
        case .codex: return 0x34D399
        case .gemini: return 0x60A5FA
        }
    }
}

struct SessionFile {
    let url: URL
    let mtime: Date
    let size: Int64
    /// Provider-specific grouping hint (Claude: project folder name, Gemini: project hash).
    let groupKey: String
}

protocol SessionProvider: Sendable {
    var id: ProviderID { get }
    var root: URL { get }
    func sessionFiles() -> [SessionFile]
    func summarize(_ file: SessionFile) -> SessionSummary
    func transcript(_ session: SessionSummary) -> [TranscriptItem]
    /// Shell command that reopens the session, run from the project folder.
    func resumeCommand(_ session: SessionSummary, fork: Bool) -> String?
    var newSessionCommand: String { get }
    var supportsFork: Bool { get }
    /// True when the tool itself stores a title (otherwise the app keeps an alias).
    var supportsNativeRename: Bool { get }
    func rename(_ session: SessionSummary, to title: String) throws
}

extension SessionProvider {
    var isAvailable: Bool { FileManager.default.fileExists(atPath: root.path) }
    var supportsFork: Bool { false }
    var supportsNativeRename: Bool { false }
    func rename(_ session: SessionSummary, to title: String) throws {}

    func filesRecursively(under dir: URL, where match: (URL) -> Bool) -> [SessionFile] {
        guard let en = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]) else { return [] }
        var out: [SessionFile] = []
        for case let url as URL in en where match(url) {
            let rv = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey])
            guard rv?.isRegularFile == true else { continue }
            out.append(SessionFile(url: url, mtime: rv?.contentModificationDate ?? .distantPast, size: Int64(rv?.fileSize ?? 0), groupKey: ""))
        }
        return out
    }
}

enum Providers {
    static let all: [any SessionProvider] = [ClaudeProvider(), CodexProvider(), GeminiProvider()]
    static func get(_ id: ProviderID) -> any SessionProvider { all.first { $0.id == id }! }
    static var available: [any SessionProvider] { all.filter(\.isAvailable) }

    static var home: URL { FileManager.default.homeDirectoryForCurrentUser }
    static func env(_ k: String) -> String? { ProcessInfo.processInfo.environment[k].flatMap { $0.isEmpty ? nil : $0 } }

    static func readJSON(_ data: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func lines(_ url: URL) -> [Data] {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        return d.split(separator: 0x0A, omittingEmptySubsequences: true).map { Data($0) }
    }
}

// MARK: - Claude Code

struct ClaudeProvider: SessionProvider {
    let id = ProviderID.claude
    var root: URL { SessionStore.projectsRoot }
    let newSessionCommand = "claude"
    let supportsFork = true
    let supportsNativeRename = true

    func sessionFiles() -> [SessionFile] {
        let fm = FileManager.default
        var out: [SessionFile] = []
        for dir in (try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        where (try? dir.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let files = (try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
            for f in files where f.pathExtension == "jsonl" {
                let rv = try? f.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
                out.append(SessionFile(url: f, mtime: rv?.contentModificationDate ?? .distantPast,
                                       size: Int64(rv?.fileSize ?? 0), groupKey: dir.lastPathComponent))
            }
        }
        return out
    }

    func summarize(_ f: SessionFile) -> SessionSummary {
        SessionParser.summarize(url: f.url, projectDir: f.groupKey, modified: f.mtime, size: f.size)
    }

    func transcript(_ s: SessionSummary) -> [TranscriptItem] { SessionParser.transcript(url: s.fileURL) }

    func resumeCommand(_ s: SessionSummary, fork: Bool) -> String? {
        "claude --resume \(s.id)" + (fork ? " --fork-session" : "")
    }

    func rename(_ s: SessionSummary, to title: String) throws { try SessionActions.rename(s, to: title) }
}

// MARK: - OpenAI Codex CLI  (~/.codex/sessions/YYYY/MM/DD/rollout-*.jsonl)

struct CodexProvider: SessionProvider {
    let id = ProviderID.codex
    var root: URL {
        (Providers.env("CODEX_HOME").map { URL(fileURLWithPath: $0) } ?? Providers.home.appendingPathComponent(".codex"))
            .appendingPathComponent("sessions")
    }
    let newSessionCommand = "codex"

    func sessionFiles() -> [SessionFile] {
        filesRecursively(under: root) { $0.pathExtension == "jsonl" && $0.lastPathComponent.hasPrefix("rollout-") }
    }

    private static func isBoilerplate(_ t: String) -> Bool {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        return s.hasPrefix("<environment_context>") || s.hasPrefix("<user_instructions>") || s.hasPrefix("# AGENTS.md")
            || s.hasPrefix("<permissions") || s.isEmpty
    }

    private static func text(_ content: Any?) -> String? {
        guard let arr = content as? [[String: Any]] else { return content as? String }
        let parts = arr.compactMap { $0["text"] as? String }
        return parts.isEmpty ? nil : parts.joined(separator: "\n")
    }

    func summarize(_ f: SessionFile) -> SessionSummary {
        // rollout-2025-01-01T10-00-00-<uuid>.jsonl → uuid fallback
        let stem = f.url.deletingPathExtension().lastPathComponent
        let fallbackID = stem.count >= 36 ? String(stem.suffix(36)) : stem
        var s = SessionSummary(id: fallbackID, fileURL: f.url, projectDir: "", modified: f.mtime, size: f.size)
        s.provider = .codex
        for line in Providers.lines(f.url) {
            guard let o = Providers.readJSON(line), let p = o["payload"] as? [String: Any] else { continue }
            switch o["type"] as? String {
            case "session_meta":
                if let i = p["id"] as? String { s = s.withID(i) }
                s.cwd = p["cwd"] as? String
                s.created = SessionParser.date(p["timestamp"]) ?? SessionParser.date(o["timestamp"])
                s.version = p["cli_version"] as? String
                s.gitBranch = (p["git"] as? [String: Any])?["branch"] as? String
            case "turn_context":
                if let m = p["model"] as? String { s.model = m }
                if s.cwd == nil { s.cwd = p["cwd"] as? String }
            case "response_item":
                guard (p["type"] as? String) == "message" else { continue }
                let t = Self.text(p["content"]) ?? ""
                if (p["role"] as? String) == "user" {
                    if Self.isBoilerplate(t) { continue }
                    s.userMessages += 1
                    if s.firstPrompt == nil { s.firstPrompt = t }
                    s.lastPrompt = t
                } else if (p["role"] as? String) == "assistant" {
                    s.assistantMessages += 1
                }
            default: break
            }
        }
        return s
    }

    func transcript(_ s: SessionSummary) -> [TranscriptItem] {
        var items: [TranscriptItem] = []
        var calls: [String: Int] = [:]
        func add(_ k: TranscriptItem.Kind, _ ts: Date?) { items.append(TranscriptItem(id: items.count, kind: k, timestamp: ts)) }

        for line in Providers.lines(s.fileURL) {
            guard let o = Providers.readJSON(line), (o["type"] as? String) == "response_item",
                  let p = o["payload"] as? [String: Any] else { continue }
            let ts = SessionParser.date(o["timestamp"])
            switch p["type"] as? String {
            case "message":
                let t = Self.text(p["content"]) ?? ""
                if (p["role"] as? String) == "user" {
                    if !Self.isBoilerplate(t) { add(.user(t), ts) }
                } else if (p["role"] as? String) == "assistant", !t.isEmpty {
                    add(.assistant(t), ts)
                }
            case "reasoning":
                let t = ((p["summary"] as? [[String: Any]]) ?? []).compactMap { $0["text"] as? String }.joined(separator: "\n")
                if !t.isEmpty { add(.thinking(t), ts) }
            case "function_call", "custom_tool_call", "local_shell_call":
                let name = p["name"] as? String ?? "shell"
                var input: [String: Any] = [:]
                if let a = p["arguments"] as? String, let d = a.data(using: .utf8), let j = Providers.readJSON(d) { input = j }
                else if let a = p["input"] as? String { input = ["input": a] }
                else if let a = p["action"] as? [String: Any] { input = a }
                if let cmd = input["command"] as? [String] { input["command"] = cmd.joined(separator: " ") }
                add(.tool(name: name, summary: SessionParser.toolSummary(name, input), input: SessionParser.pretty(input)), ts)
                if let c = p["call_id"] as? String { calls[c] = items.count - 1 }
            case "function_call_output", "custom_tool_call_output":
                guard let c = p["call_id"] as? String, let idx = calls[c] else { continue }
                var out = p["output"] as? String ?? ""
                if let d = out.data(using: .utf8), let j = Providers.readJSON(d), let inner = j["output"] as? String { out = inner }
                items[idx].result = SessionParser.toolResultText(out)
            default: break
            }
        }
        return items
    }

    func resumeCommand(_ s: SessionSummary, fork: Bool) -> String? { "codex resume \(s.id)" }
}

// MARK: - Gemini CLI  (~/.gemini/tmp/<project-hash>/chats/session-*.json)

struct GeminiProvider: SessionProvider {
    let id = ProviderID.gemini
    var root: URL {
        (Providers.env("GEMINI_DIR").map { URL(fileURLWithPath: $0) } ?? Providers.home.appendingPathComponent(".gemini"))
            .appendingPathComponent("tmp")
    }
    let newSessionCommand = "gemini"

    /// Gemini names project folders by SHA-256 of the project path.
    static func projectHash(_ path: String) -> String {
        SHA256.hash(data: Data(path.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func sessionFiles() -> [SessionFile] {
        filesRecursively(under: root) { $0.pathExtension == "json" && $0.deletingLastPathComponent().lastPathComponent == "chats" }
            .map { f in
                SessionFile(url: f.url, mtime: f.mtime, size: f.size,
                            groupKey: f.url.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent)
            }
    }

    private static func text(_ any: Any?) -> String {
        if let s = any as? String { return s }
        if let arr = any as? [[String: Any]] { return arr.compactMap { $0["text"] as? String }.joined(separator: "\n") }
        return ""
    }

    private func load(_ url: URL) -> [String: Any]? {
        guard let d = try? Data(contentsOf: url) else { return nil }
        return Providers.readJSON(d)
    }

    func summarize(_ f: SessionFile) -> SessionSummary {
        var s = SessionSummary(id: f.url.deletingPathExtension().lastPathComponent, fileURL: f.url,
                               projectDir: f.groupKey, modified: f.mtime, size: f.size)
        s.provider = .gemini
        guard let o = load(f.url) else { return s }
        if let i = o["sessionId"] as? String { s = s.withID(i) }
        s.created = SessionParser.date(o["startTime"])
        for m in (o["messages"] as? [[String: Any]]) ?? [] {
            switch m["type"] as? String {
            case "user":
                let t = Self.text(m["content"]).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !t.isEmpty else { continue }
                s.userMessages += 1
                if s.firstPrompt == nil { s.firstPrompt = t }
                s.lastPrompt = t
            case "gemini":
                s.assistantMessages += 1
                if let model = m["model"] as? String { s.model = model }
            default: break
            }
        }
        return s
    }

    func transcript(_ s: SessionSummary) -> [TranscriptItem] {
        var items: [TranscriptItem] = []
        func add(_ k: TranscriptItem.Kind, _ ts: Date?) { items.append(TranscriptItem(id: items.count, kind: k, timestamp: ts)) }
        guard let o = load(s.fileURL) else { return [] }
        for m in (o["messages"] as? [[String: Any]]) ?? [] {
            let ts = SessionParser.date(m["timestamp"])
            let t = Self.text(m["content"])
            switch m["type"] as? String {
            case "user": if !t.isEmpty { add(.user(t), ts) }
            case "gemini":
                for th in (m["thoughts"] as? [[String: Any]]) ?? [] {
                    let d = [th["subject"] as? String, th["description"] as? String].compactMap { $0 }.joined(separator: ": ")
                    if !d.isEmpty { add(.thinking(d), ts) }
                }
                if !t.isEmpty { add(.assistant(t), ts) }
                for call in (m["toolCalls"] as? [[String: Any]]) ?? [] {
                    let name = call["displayName"] as? String ?? call["name"] as? String ?? "tool"
                    let args = call["args"] as? [String: Any] ?? [:]
                    add(.tool(name: name, summary: SessionParser.toolSummary(name, args), input: SessionParser.pretty(args)), ts)
                    if let r = call["resultDisplay"] as? String { items[items.count - 1].result = SessionParser.toolResultText(r) }
                    else if let r = call["result"] { items[items.count - 1].result = SessionParser.pretty(r) }
                    items[items.count - 1].resultIsError = (call["status"] as? String) == "error"
                }
            case "info", "warning", "error": if !t.isEmpty { add(.system(t), ts) }
            default: break
            }
        }
        return items
    }

    func resumeCommand(_ s: SessionSummary, fork: Bool) -> String? { "gemini --resume \(s.id)" }
}

extension SessionSummary {
    func withID(_ newID: String) -> SessionSummary {
        var c = SessionSummary(id: newID, fileURL: fileURL, projectDir: projectDir, modified: modified, size: size)
        c.cwd = cwd; c.customTitle = customTitle; c.aiTitle = aiTitle; c.firstPrompt = firstPrompt
        c.lastPrompt = lastPrompt; c.created = created; c.userMessages = userMessages
        c.assistantMessages = assistantMessages; c.cost = cost; c.gitBranch = gitBranch; c.prURL = prURL
        c.model = model; c.version = version; c.provider = provider; c.alias = alias
        return c
    }

    var providerImpl: any SessionProvider { Providers.get(provider) }
}
