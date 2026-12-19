import Foundation
import Security

/// Optional live source: asks Anthropic for plan usage with the login Claude Code
/// already stored in the Keychain (the same endpoint `/usage` reads).
/// Off by default; macOS asks the user before the app may read the Keychain item.
/// The app never refreshes or writes the token — when it expires, Claude Code renews it.
enum LiveUsage {
    static let defaultsKey = "liveUsageEnabled"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: defaultsKey) }
        set { UserDefaults.standard.set(newValue, forKey: defaultsKey) }
    }

    enum Failure: LocalizedError {
        case noLogin, expired, unauthorized, http(Int), badResponse, network(String)
        var errorDescription: String? {
            switch self {
            case .noLogin: return "No Claude Code login found in the Keychain (or access was denied)."
            case .expired: return "Login token expired — open Claude Code once to renew it."
            case .unauthorized: return "Anthropic rejected the login (401). Open Claude Code to renew it."
            case .http(let c): return "Usage request failed (HTTP \(c))."
            case .badResponse: return "Unexpected usage response."
            case .network(let m): return m
            }
        }
    }

    private struct Token { let value: String; let expiresAt: Date? }
    nonisolated(unsafe) private static var cached: Token?
    private static let lock = NSLock()

    private static func readKeychain() -> Token? {
        let q: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var out: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let data = out as? Data,
              let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let oauth = o["claudeAiOauth"] as? [String: Any],
              let tok = oauth["accessToken"] as? String else { return nil }
        let exp = (oauth["expiresAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue / 1000) }
        return Token(value: tok, expiresAt: exp)
    }

    private static func token() -> Token? {
        lock.lock(); defer { lock.unlock() }
        if let t = cached, (t.expiresAt ?? .distantFuture) > Date().addingTimeInterval(30) { return t }
        cached = readKeychain()   // re-read: Claude Code may have renewed it
        return cached
    }

    private static func dropToken() { lock.lock(); cached = nil; lock.unlock() }

    /// Blocking-free fetch; call off the main thread (the Keychain prompt can wait on the user).
    static func fetch() async -> Result<UsageSnapshot, Failure> {
        guard let t = token() else { return .failure(.noLogin) }
        if let e = t.expiresAt, e < Date() { dropToken(); return .failure(.expired) }

        var req = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        req.timeoutInterval = 15
        req.setValue("Bearer \(t.value)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("claude-sessions-gui/1.0", forHTTPHeaderField: "User-Agent")
        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 401 { dropToken(); return .failure(.unauthorized) }
            guard code == 200 else { return .failure(.http(code)) }
            guard let o = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return .failure(.badResponse) }
            func window(_ key: String) -> UsageWindow? {
                guard let w = o[key] as? [String: Any], let u = (w["utilization"] as? NSNumber)?.doubleValue else { return nil }
                return UsageWindow(percent: u, resetsAt: UsageFeed.parseDate(w["resets_at"]))
            }
            let snap = UsageSnapshot(fiveHour: window("five_hour"), sevenDay: window("seven_day"), updatedAt: Date(), model: nil)
            if snap.fiveHour == nil && snap.sevenDay == nil { return .failure(.badResponse) }
            return .success(snap)
        } catch {
            return .failure(.network(error.localizedDescription))
        }
    }
}
