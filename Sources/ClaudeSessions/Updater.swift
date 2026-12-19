import AppKit
import CryptoKit
import Foundation

/// Self-updater backed by GitHub Releases.
///
/// A release (made by .github/workflows/release.yml) carries:
///   ClaudeSessions-macOS.zip         the app bundle (ditto-zipped)
///   ClaudeSessions-macOS.zip.sha256  its SHA-256
/// The app downloads the zip, checks the hash and bundle id, swaps itself in place
/// with a small helper script, and relaunches. See docs/UPDATES.md.
@MainActor
final class Updater: NSObject {
    static let shared = Updater()

    static let assetName = "ClaudeSessions-macOS.zip"
    static let autoCheckKey = "autoCheckUpdates"
    static let skippedKey = "skippedVersion"
    private static let checkInterval: TimeInterval = 6 * 3600

    private var timer: Timer?
    private(set) var isBusy = false

    var repository: String {
        (Bundle.main.object(forInfoDictionaryKey: "UpdateRepository") as? String)?.trimmingCharacters(in: .whitespaces) ?? ""
    }

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0.0"
    }

    var autoCheck: Bool {
        get { UserDefaults.standard.object(forKey: Self.autoCheckKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.autoCheckKey) }
    }

    func start() {
        guard !repository.isEmpty else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard let self, self.autoCheck else { return }
            Task { await self.check(userInitiated: false) }
        }
        timer = Timer.scheduledTimer(withTimeInterval: Self.checkInterval, repeats: true) { _ in
            Task { @MainActor in
                if Updater.shared.autoCheck { await Updater.shared.check(userInitiated: false) }
            }
        }
    }

    @objc func checkFromMenu() { Task { await check(userInitiated: true) } }

    // MARK: Check

    struct Release {
        let version: String
        let notes: String
        let page: URL?
        let zip: URL
        let sha: URL?
    }

    func check(userInitiated: Bool) async {
        guard !isBusy else { return }
        guard !repository.isEmpty else {
            if userInitiated { info("Updates aren't configured", "This build has no UpdateRepository in its Info.plist.") }
            return
        }
        isBusy = true
        defer { isBusy = false }

        let release: Release?
        do {
            release = try await fetchLatest()
        } catch {
            if userInitiated { info("Couldn't check for updates", error.localizedDescription) }
            return
        }
        guard let r = release, Self.isNewer(r.version, than: currentVersion) else {
            if userInitiated { info("You're up to date", "Claude Sessions \(currentVersion) is the latest version.") }
            return
        }
        if !userInitiated, UserDefaults.standard.string(forKey: Self.skippedKey) == r.version { return }

        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Claude Sessions \(r.version) is available"
        let notes = r.notes.count > 1200 ? String(r.notes.prefix(1200)) + "…" : r.notes
        a.informativeText = "You have \(currentVersion).\n\n\(notes)"
        a.addButton(withTitle: "Install & Relaunch")
        a.addButton(withTitle: "Later")
        a.addButton(withTitle: "Skip This Version")
        switch a.runModal() {
        case .alertFirstButtonReturn:
            await install(r)
        case .alertThirdButtonReturn:
            UserDefaults.standard.set(r.version, forKey: Self.skippedKey)
        default: break
        }
    }

    private func fetchLatest() async throws -> Release? {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repository)/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("ClaudeSessions/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 20
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { return nil }  // no releases yet (or private repo)
        guard code == 200, let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            throw UpdateError.message("GitHub answered HTTP \(code).")
        }
        let tag = (o["tag_name"] as? String) ?? ""
        let assets = (o["assets"] as? [[String: Any]]) ?? []
        func asset(_ name: String) -> URL? {
            (assets.first { ($0["name"] as? String) == name }?["browser_download_url"] as? String).flatMap(URL.init(string:))
        }
        guard let zip = asset(Self.assetName) else { return nil }
        return Release(version: tag.hasPrefix("v") ? String(tag.dropFirst()) : tag,
                       notes: (o["body"] as? String) ?? "",
                       page: (o["html_url"] as? String).flatMap(URL.init(string:)),
                       zip: zip, sha: asset(Self.assetName + ".sha256"))
    }

    static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] {
            s.split(separator: "-").first.map { $0.split(separator: ".").map { Int($0) ?? 0 } } ?? []
        }
        let x = parts(a), y = parts(b)
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    // MARK: Install

    enum UpdateError: LocalizedError {
        case message(String)
        var errorDescription: String? { if case .message(let m) = self { return m }; return nil }
    }

    private func install(_ r: Release) async {
        do {
            let target = Bundle.main.bundleURL
            let parent = target.deletingLastPathComponent()
            guard FileManager.default.isWritableFile(atPath: parent.path) else {
                throw UpdateError.message("No write access to \(parent.path). Move the app to ~/Applications or install the update manually.")
            }
            guard let shaURL = r.sha else { throw UpdateError.message("The release has no checksum file; refusing to install.") }

            let work = FileManager.default.temporaryDirectory.appendingPathComponent("ClaudeSessionsUpdate-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)

            let (tmpZip, zipResp) = try await URLSession.shared.download(from: r.zip)
            guard (zipResp as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.message("Download failed.") }
            let zip = work.appendingPathComponent(Self.assetName)
            try FileManager.default.moveItem(at: tmpZip, to: zip)

            let (shaData, _) = try await URLSession.shared.data(from: shaURL)
            let expected = String(decoding: shaData, as: UTF8.self).split(whereSeparator: { $0 == " " || $0 == "\n" }).first.map(String.init)?.lowercased() ?? ""
            let actual = SHA256.hash(data: try Data(contentsOf: zip)).map { String(format: "%02x", $0) }.joined()
            guard !expected.isEmpty, expected == actual else { throw UpdateError.message("Checksum mismatch — the download was not installed.") }

            let unpacked = work.appendingPathComponent("unpacked")
            try run("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path])
            guard let newApp = try FileManager.default.contentsOfDirectory(at: unpacked, includingPropertiesForKeys: nil)
                .first(where: { $0.pathExtension == "app" }) else { throw UpdateError.message("No app found in the update.") }
            let info = NSDictionary(contentsOf: newApp.appendingPathComponent("Contents/Info.plist"))
            guard info?["CFBundleIdentifier"] as? String == Bundle.main.bundleIdentifier else {
                throw UpdateError.message("The update's bundle identifier doesn't match this app.")
            }

            let script = work.appendingPathComponent("swap.sh")
            try """
            #!/bin/sh
            # Wait for the running app to quit, swap bundles, relaunch.
            while kill -0 "$PID" 2>/dev/null; do sleep 0.2; done
            rm -rf "$TARGET.old"
            if mv "$TARGET" "$TARGET.old" && mv "$NEW" "$TARGET"; then
              rm -rf "$TARGET.old"
            else
              [ -d "$TARGET.old" ] && [ ! -d "$TARGET" ] && mv "$TARGET.old" "$TARGET"
            fi
            xattr -dr com.apple.quarantine "$TARGET" 2>/dev/null
            open "$TARGET"
            rm -rf "$WORK"
            """.write(to: script, atomically: true, encoding: .utf8)

            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/bin/sh")
            p.arguments = ["-c", "nohup /bin/sh \"$SCRIPT\" >/dev/null 2>&1 &"]
            p.environment = ["PID": "\(ProcessInfo.processInfo.processIdentifier)", "TARGET": target.path,
                             "NEW": newApp.path, "WORK": work.path, "SCRIPT": script.path,
                             "PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
            try p.run()
            p.waitUntilExit()
            NSApp.terminate(nil)
        } catch {
            let a = NSAlert()
            a.messageText = "Update failed"
            a.informativeText = error.localizedDescription
            if r.page != nil { a.addButton(withTitle: "Open Release Page"); a.addButton(withTitle: "OK") }
            if a.runModal() == .alertFirstButtonReturn, let page = r.page { NSWorkspace.shared.open(page) }
        }
    }

    private func run(_ tool: String, _ args: [String]) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw UpdateError.message("\(tool) failed (\(p.terminationStatus)).") }
    }

    private func info(_ title: String, _ text: String) {
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = title
        a.informativeText = text
        a.runModal()
    }
}
