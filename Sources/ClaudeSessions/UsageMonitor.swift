import AppKit
import Foundation

/// Plan-limit usage, fed by the Claude Code status line.
///
/// Claude Code hands every status-line command a JSON blob that includes
/// `rate_limits.five_hour` / `rate_limits.seven_day` ({used_percentage, resets_at}).
/// Our status-line script (`statusline.sh`) copies that into `usage.json`, which this
/// class polls. No credentials are read — values refresh whenever a CLI session renders.
struct UsageWindow {
    var percent: Double
    var resetsAt: Date?

    /// Once the window has reset, the old number no longer applies.
    var effectivePercent: Double {
        if let r = resetsAt, r < Date() { return 0 }
        return percent
    }
}

struct UsageSnapshot {
    var fiveHour: UsageWindow?
    var sevenDay: UsageWindow?
    var updatedAt: Date
    var model: String?
    var source = "CLI status line"
}

enum UsageFeed {
    static let dir = SessionStore.claudeRoot.appendingPathComponent("claude-sessions")
    static let usageFile = dir.appendingPathComponent("usage.json")
    static let script = dir.appendingPathComponent("statusline.sh")
    static let settingsFile = SessionStore.claudeRoot.appendingPathComponent("settings.json")

    static func read() -> UsageSnapshot? {
        guard let d = try? Data(contentsOf: usageFile),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return nil }
        let rl = o["rate_limits"] as? [String: Any] ?? [:]
        func window(_ key: String) -> UsageWindow? {
            guard let w = rl[key] as? [String: Any], let p = (w["used_percentage"] as? NSNumber)?.doubleValue else { return nil }
            return UsageWindow(percent: p, resetsAt: date(w["resets_at"]))
        }
        let updated = (o["updated_at"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
            ?? ((try? usageFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        return UsageSnapshot(fiveHour: window("five_hour"), sevenDay: window("seven_day"), updatedAt: updated,
                             model: o["model"] as? String)
    }

    static func parseDate(_ any: Any?) -> Date? { date(any) }

    private static func date(_ any: Any?) -> Date? {
        if let n = any as? NSNumber {
            let v = n.doubleValue
            return Date(timeIntervalSince1970: v > 1e12 ? v / 1000 : v)
        }
        if let s = any as? String { return SessionParser.iso.date(from: s) ?? ISO8601DateFormatter().date(from: s) }
        return nil
    }

    static let scriptSource = #"""
#!/usr/bin/env python3
# Claude Sessions status line (installed by the Claude Sessions app).
# Shows model + plan limits in the CLI and shares rate_limits with the app.
import json, os, sys, time, tempfile
try:
    d = json.load(sys.stdin)
except Exception:
    d = {}
rl = d.get("rate_limits") or {}
model = (d.get("model") or {}).get("display_name")
out_dir = os.path.expanduser("~/.claude/claude-sessions")
if rl:
    try:
        os.makedirs(out_dir, exist_ok=True)
        fd, tmp = tempfile.mkstemp(dir=out_dir)
        with os.fdopen(fd, "w") as f:
            json.dump({"rate_limits": rl, "updated_at": time.time(), "model": model}, f)
        os.replace(tmp, os.path.join(out_dir, "usage.json"))
    except Exception:
        pass
parts = [model] if model else []
for label, key in (("5h", "five_hour"), ("wk", "seven_day")):
    p = (rl.get(key) or {}).get("used_percentage")
    if p is None:
        continue
    p = round(p)
    color = "\033[31m" if p >= 90 else ("\033[33m" if p >= 75 else "\033[2m")
    parts.append(f"{color}{label} {p}%\033[0m")
print(" · ".join(parts))
"""#

    /// Keeps the status-line script in sync with this build.
    static func installScript() {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if (try? String(contentsOf: script, encoding: .utf8)) != scriptSource {
            try? scriptSource.write(to: script, atomically: true, encoding: .utf8)
        }
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    /// Whether ~/.claude/settings.json already points its status line at our script.
    static var isInstalled: Bool {
        guard let d = try? Data(contentsOf: settingsFile),
              let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let sl = o["statusLine"] as? [String: Any], let cmd = sl["command"] as? String else { return false }
        return cmd.contains("claude-sessions/statusline.sh")
    }
}

@MainActor
final class StatusBarController: NSObject, NSMenuDelegate {
    static let shared = StatusBarController()

    private var item: NSStatusItem?
    private var snapshot: UsageSnapshot? {
        switch (fileSnapshot, liveSnapshot) {
        case let (f?, l?): return f.updatedAt > l.updatedAt ? f : l
        case let (f, l): return f ?? l
        }
    }
    private var fileSnapshot: UsageSnapshot?
    private var liveSnapshot: UsageSnapshot?
    private var liveError: String?
    private var liveFetching = false
    private var liveTimer: Timer?
    private var lastMTime: Date?
    private var pollTimer: Timer?
    private var blinkTimer: Timer?
    private var blinkOn = true

    static let warnLevel = 90.0

    func start() {
        guard item == nil else { return }
        UsageFeed.installScript()
        let it = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = NSMenu()
        menu.delegate = self
        it.menu = menu
        item = it
        reload(force: true)
        pollTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            Task { @MainActor in StatusBarController.shared.reload(force: false) }
        }
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.6, repeats: true) { _ in
            Task { @MainActor in StatusBarController.shared.tickBlink() }
        }
        liveTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in StatusBarController.shared.refreshLive() }
        }
        refreshLive()
    }

    func refreshLive(minAge: TimeInterval = 0) {
        guard LiveUsage.enabled, !liveFetching else { return }
        if let l = liveSnapshot, Date().timeIntervalSince(l.updatedAt) < minAge { return }
        liveFetching = true
        Task {
            let r = await Task.detached(priority: .utility) { await LiveUsage.fetch() }.value
            liveFetching = false
            switch r {
            case .success(var snap):
                snap.source = "Anthropic (live)"
                liveSnapshot = snap
                liveError = nil
            case .failure(let e):
                liveError = e.localizedDescription
            }
            render()
        }
    }

    @objc private func toggleLive() {
        if LiveUsage.enabled {
            LiveUsage.enabled = false
            liveSnapshot = nil
            liveError = nil
            render()
            return
        }
        let a = NSAlert()
        a.messageText = "Use live usage from Anthropic?"
        a.informativeText = """
        Claude Sessions will read the login Claude Code keeps in your Keychain ("Claude Code-credentials") and ask api.anthropic.com for your plan usage once a minute — the same request /usage makes.

        macOS will ask you to allow Keychain access; choose "Always Allow" to avoid repeat prompts. The token stays on this Mac and is never written or refreshed by this app.
        """
        a.addButton(withTitle: "Enable")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        LiveUsage.enabled = true
        refreshLive()
    }

    private func reload(force: Bool) {
        let mtime = (try? UsageFeed.usageFile.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if force || mtime != lastMTime {
            lastMTime = mtime
            fileSnapshot = UsageFeed.read()
        }
        render()
    }

    private var isCritical: Bool {
        guard let s = snapshot else { return false }
        return max(s.fiveHour?.effectivePercent ?? 0, s.sevenDay?.effectivePercent ?? 0) >= Self.warnLevel
    }

    private func tickBlink() {
        guard isCritical else { if !blinkOn { blinkOn = true; render() }; return }
        blinkOn.toggle()
        render()
    }

    private func render() {
        guard let button = item?.button else { return }
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        let title = NSMutableAttributedString()

        func seg(_ label: String, _ w: UsageWindow?) {
            let labelAttrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 10, weight: .medium),
                                                              .foregroundColor: NSColor.secondaryLabelColor,
                                                              .baselineOffset: 0.5]
            title.append(NSAttributedString(string: label + " ", attributes: labelAttrs))
            guard let w else {
                title.append(NSAttributedString(string: "–", attributes: [.font: font, .foregroundColor: NSColor.tertiaryLabelColor]))
                return
            }
            let p = w.effectivePercent
            var color: NSColor = .labelColor
            if p >= Self.warnLevel {
                color = blinkOn ? .systemRed : NSColor.systemRed.withAlphaComponent(0.25)
            } else if p >= 75 {
                color = .systemOrange
            }
            title.append(NSAttributedString(string: "\(Int(p.rounded()))%", attributes: [.font: font, .foregroundColor: color]))
        }

        if snapshot == nil {
            button.image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent", accessibilityDescription: "Claude usage")
            button.imagePosition = .imageOnly
            button.attributedTitle = NSAttributedString(string: "")
            return
        }
        button.image = nil
        seg("5h", snapshot?.fiveHour)
        title.append(NSAttributedString(string: "  ", attributes: [.font: font]))
        seg("wk", snapshot?.sevenDay)
        button.attributedTitle = title
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        reload(force: true)
        refreshLive(minAge: 15)
        menu.removeAllItems()

        if let s = snapshot {
            menu.addItem(header("Claude plan usage"))
            menu.addItem(row("Current session (5h)", s.fiveHour))
            menu.addItem(row("Weekly (7d)", s.sevenDay))
            menu.addItem(.separator())
            let ago = RelativeDateTimeFormatter().localizedString(for: s.updatedAt, relativeTo: Date())
            menu.addItem(disabled("\(s.source) · updated \(ago)"))
        } else if LiveUsage.enabled {
            menu.addItem(header(liveFetching ? "Loading usage…" : "No usage data yet"))
        } else if !UsageFeed.isInstalled {
            menu.addItem(header("Usage feed not set up"))
            menu.addItem(disabled("Turn on live usage, or let Claude Code report limits via its status line."))
        } else {
            menu.addItem(header("Waiting for data"))
            menu.addItem(disabled("Run or resume any Claude Code session to report limits."))
        }
        if let e = liveError, LiveUsage.enabled { menu.addItem(disabled("⚠︎ " + e)) }
        menu.addItem(.separator())
        let live = action("Live Usage from Anthropic", #selector(toggleLive))
        live.state = LiveUsage.enabled ? .on : .off
        menu.addItem(live)
        if !UsageFeed.isInstalled { menu.addItem(action("Set Up CLI Status-Line Feed…", #selector(setUpFeed))) }
        menu.addItem(.separator())
        let upd = NSMenuItem(title: "Check for Updates…", action: #selector(Updater.checkFromMenu), keyEquivalent: "")
        upd.target = Updater.shared
        menu.addItem(upd)
        menu.addItem(action("Open Claude Sessions", #selector(openMain), key: "o"))
        menu.addItem(action("Quit", #selector(quit), key: "q"))
    }

    private func header(_ t: String) -> NSMenuItem {
        let i = NSMenuItem()
        i.attributedTitle = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .bold)])
        i.isEnabled = false
        return i
    }

    private func disabled(_ t: String) -> NSMenuItem {
        let i = NSMenuItem(title: t, action: nil, keyEquivalent: "")
        i.isEnabled = false
        return i
    }

    private func action(_ t: String, _ sel: Selector, key: String = "") -> NSMenuItem {
        let i = NSMenuItem(title: t, action: sel, keyEquivalent: key)
        i.target = self
        return i
    }

    private func row(_ label: String, _ w: UsageWindow?) -> NSMenuItem {
        let i = NSMenuItem()
        i.isEnabled = false
        guard let w else { i.title = "\(label): n/a"; return i }
        let p = w.effectivePercent
        let filled = Int((p / 10).rounded())
        let bar = String(repeating: "█", count: min(filled, 10)) + String(repeating: "░", count: max(0, 10 - filled))
        var reset = ""
        if let r = w.resetsAt, r > Date() {
            let f = DateComponentsFormatter()
            f.allowedUnits = r.timeIntervalSinceNow > 86400 ? [.day, .hour] : [.hour, .minute]
            f.unitsStyle = .abbreviated
            reset = "  · resets in \(f.string(from: r.timeIntervalSinceNow) ?? "")"
        }
        let color: NSColor = p >= Self.warnLevel ? .systemRed : (p >= 75 ? .systemOrange : .labelColor)
        let s = NSMutableAttributedString(string: "\(label)\n", attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .medium),
                                                                             .foregroundColor: NSColor.labelColor])
        s.append(NSAttributedString(string: "\(bar) \(Int(p.rounded()))%", attributes: [.font: NSFont.monospacedSystemFont(ofSize: 12, weight: .regular), .foregroundColor: color]))
        s.append(NSAttributedString(string: reset, attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
        i.attributedTitle = s
        return i
    }

    @objc private func openMain() {
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { $0.canBecomeMain }) { w.makeKeyAndOrderFront(nil) }
    }

    @objc private func quit() { NSApp.terminate(nil) }

    @objc private func setUpFeed() {
        let a = NSAlert()
        a.messageText = "Set up the usage feed?"
        a.informativeText = "This sets \"statusLine\" in ~/.claude/settings.json to \(UsageFeed.script.path), which shows model and limits in the CLI and shares them with this app."
        a.addButton(withTitle: "Set Up")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return }
        do {
            var o: [String: Any] = [:]
            if let d = try? Data(contentsOf: UsageFeed.settingsFile) {
                o = (try JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:]
            }
            o["statusLine"] = ["type": "command", "command": UsageFeed.script.path]
            let out = try JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])
            try out.write(to: UsageFeed.settingsFile, options: .atomic)
        } catch {
            let e = NSAlert(error: error)
            e.runModal()
        }
    }
}
