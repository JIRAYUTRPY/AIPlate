import AppKit
import Foundation
import UniformTypeIdentifiers

enum SessionActions {
    // MARK: Files

    /// Same records the CLI's /rename writes; the last one in the file wins.
    static func rename(_ s: SessionSummary, to title: String) throws {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [[String: Any]] = [
            ["type": "custom-title", "customTitle": t, "sessionId": s.id],
        ]
        if !t.isEmpty { lines.append(["type": "agent-name", "agentName": t, "sessionId": s.id]) }

        let h = try FileHandle(forUpdating: s.fileURL)
        defer { try? h.close() }
        let end = try h.seekToEnd()
        var out = Data()
        if end > 0 {
            try h.seek(toOffset: end - 1)
            if h.readData(ofLength: 1) != Data([0x0A]) { out.append(0x0A) }
            try h.seekToEnd()
        }
        for l in lines {
            out.append(try JSONSerialization.data(withJSONObject: l, options: [.withoutEscapingSlashes]))
            out.append(0x0A)
        }
        try h.write(contentsOf: out)
    }

    static func trash(_ s: SessionSummary) throws {
        let fm = FileManager.default
        try fm.trashItem(at: s.fileURL, resultingItemURL: nil)
        let sidecar = s.fileURL.deletingPathExtension()
        if fm.fileExists(atPath: sidecar.path) { try? fm.trashItem(at: sidecar, resultingItemURL: nil) }
    }

    static func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func open(_ url: URL) { NSWorkspace.shared.open(url) }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    // MARK: Terminal

    static func shellQuote(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// Full shell line (cd + command), for copying to the clipboard.
    static func resumeCommand(_ s: SessionSummary, fork: Bool = false) -> String {
        guard let c = s.providerImpl.resumeCommand(s, fork: fork) else { return "" }
        return "cd \(shellQuote(s.projectPath)) && \(c)"
    }

    static func resume(_ s: SessionSummary, fork: Bool = false) {
        guard let c = s.providerImpl.resumeCommand(s, fork: fork) else { return }
        run(c, in: s.projectPath)
    }

    static func newSession(_ provider: ProviderID, in path: String) {
        run(Providers.get(provider).newSessionCommand, in: path)
    }

    static func newSessionCommand(path: String) -> String { "cd \(shellQuote(path)) && claude" }

    static var terminalApp: TerminalApp {
        TerminalApp(rawValue: UserDefaults.standard.string(forKey: "terminalApp") ?? "") ?? .terminal
    }

    static func run(_ command: String, in cwd: String) {
        let line = "cd \(shellQuote(cwd)) && \(command)"
        switch terminalApp {
        case .terminal, .iterm: runAppleScript(line)
        case .warp: runInWarp(command, cwd: cwd, fallbackLine: line)
        }
    }

    /// Kept for callers that already have a full shell line.
    static func runInTerminal(_ line: String) {
        if terminalApp == .warp { runInWarp(line, cwd: NSHomeDirectory(), fallbackLine: line) } else { runAppleScript(line) }
    }

    private static func runAppleScript(_ line: String) {
        let esc = line.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        let script: String
        switch terminalApp {
        case .iterm:
            script = """
            tell application "iTerm"
                activate
                set w to (create window with default profile)
                tell current session of w to write text "\(esc)"
            end tell
            """
        default:
            script = """
            tell application "Terminal"
                activate
                do script "\(esc)"
            end tell
            """
        }
        var err: NSDictionary?
        NSAppleScript(source: script)?.executeAndReturnError(&err)
        if let err { fail(line, detail: "\(err[NSAppleScript.errorMessage] ?? err)") }
    }

    /// Warp has no AppleScript; it runs commands through Launch Configurations
    /// (YAML in ~/.warp/launch_configurations opened via warp://launch/<path>).
    private static func runInWarp(_ command: String, cwd: String, fallbackLine: String) {
        let dir = URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".warp/launch_configurations")
        let file = dir.appendingPathComponent("claude-sessions.yaml")
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\"" }
        let yaml = """
        ---
        # Written by Claude Sessions each time it opens a session in Warp.
        name: Claude Sessions
        windows:
          - tabs:
              - title: \(q(URL(fileURLWithPath: cwd).lastPathComponent))
                layout:
                  cwd: \(q(cwd))
                  commands:
                    - exec: \(q(command))
        """
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            try yaml.write(to: file, atomically: true, encoding: .utf8)
            let enc = file.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? file.path
            guard let url = URL(string: "warp://launch\(enc)"), NSWorkspace.shared.open(url) else {
                throw CocoaError(.fileNoSuchFile)
            }
        } catch {
            fail(fallbackLine, detail: "Is Warp installed? \(error.localizedDescription)")
        }
    }

    private static func fail(_ line: String, detail: String) {
        copy(line)
        let a = NSAlert()
        a.messageText = "Couldn't open \(terminalApp.rawValue)"
        a.informativeText = "The command was copied to the clipboard instead.\n\n\(detail)"
        a.runModal()
    }

    // MARK: Export

    static func markdown(_ s: SessionSummary, items: [TranscriptItem]) -> String {
        var md = "# \(s.displayTitle)\n\n"
        md += "- Session: `\(s.id)`\n- Project: `\(s.projectPath)`\n"
        if let b = s.gitBranch { md += "- Branch: `\(b)`\n" }
        if let c = s.created { md += "- Started: \(c.formatted())\n" }
        md += "\n---\n\n"
        for it in items {
            switch it.kind {
            case .user(let t): md += "## 🧑 User\n\n\(t)\n\n"
            case .assistant(let t): md += "## 🤖 Claude\n\n\(t)\n\n"
            case .thinking: break
            case .tool(let name, let summary, _):
                md += "> 🔧 **\(name)** \(summary.isEmpty ? "" : "`\(summary.replacingOccurrences(of: "`", with: "'"))`")\n\n"
            case .command(let c): md += "> ⌘ `\(c)`\n\n"
            case .commandOutput(let o): md += "```\n\(o)\n```\n\n"
            case .system(let t): md += "> ℹ️ \(t.replacingOccurrences(of: "\n", with: "\n> "))\n\n"
            }
        }
        return md
    }

    @MainActor
    static func export(_ s: SessionSummary, items: [TranscriptItem]) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        let safe = s.displayTitle.replacingOccurrences(of: "/", with: "-").prefix(60)
        panel.nameFieldStringValue = "\(safe).md"
        if panel.runModal() == .OK, let url = panel.url {
            try? markdown(s, items: items).write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
