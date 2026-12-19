import Foundation

/// Reads Claude Code session JSONL files. The summary pass scans raw bytes and
/// only JSON-decodes the handful of lines it needs, so hundreds of MB stay fast.
enum SessionParser {
    private static func b(_ s: String) -> [UInt8] { Array(s.utf8) }
    private static let pCustom = b(#"{"type":"custom-title""#)
    private static let pAI = b(#"{"type":"ai-title""#)
    private static let pLast = b(#"{"type":"last-prompt""#)
    private static let pCost = b(#"{"type":"cost-state""#)
    private static let pPR = b(#"{"type":"pr-link""#)
    private static let cUser = b(#""type":"user""#)
    private static let cAsst = b(#""type":"assistant""#)
    private static let cMeta = b(#""isMeta":true"#)
    private static let cSide = b(#""isSidechain":true"#)
    private static let cToolResult = b(#""type":"tool_result""#)
    private static let cText = b(#"{"type":"text""#)
    private static let cModel = b(#""model":""#)
    private static let cSynthetic = b(#""model":"<synthetic>""#)

    static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func date(_ any: Any?) -> Date? {
        guard let s = any as? String else { return nil }
        return iso.date(from: s)
    }

    // MARK: Summary

    static func summarize(url: URL, projectDir: String, modified: Date, size: Int64) -> SessionSummary {
        var s = SessionSummary(id: url.deletingPathExtension().lastPathComponent,
                               fileURL: url, projectDir: projectDir, modified: modified, size: size)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return s }

        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            let n = raw.count

            func has(_ r: Range<Int>, _ needle: [UInt8]) -> Bool {
                needle.withUnsafeBytes { nb in
                    memmem(base + r.lowerBound, r.count, nb.baseAddress!, nb.count) != nil
                }
            }
            func starts(_ r: Range<Int>, _ needle: [UInt8]) -> Bool {
                guard r.count >= needle.count else { return false }
                return needle.withUnsafeBytes { nb in memcmp(base + r.lowerBound, nb.baseAddress!, nb.count) == 0 }
            }
            func obj(_ r: Range<Int>) -> [String: Any]? {
                let d = Data(bytes: base + r.lowerBound, count: r.count)
                return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
            }

            var start = 0
            var lastAssistant: Range<Int>?
            var userDecodes = 0
            while start < n {
                let end: Int
                if let p = memchr(base + start, 0x0A, n - start) {
                    end = base.distance(to: UnsafeRawPointer(p))
                } else {
                    end = n
                }
                defer { start = end + 1 }
                guard end > start else { continue }
                let r = start..<end

                if starts(r, pCustom) {
                    s.customTitle = obj(r)?["customTitle"] as? String
                } else if starts(r, pAI) {
                    s.aiTitle = obj(r)?["aiTitle"] as? String
                } else if starts(r, pLast) {
                    if let p = obj(r)?["lastPrompt"] as? String { s.lastPrompt = cleanPrompt(p) }
                } else if starts(r, pCost) {
                    if let c = obj(r)?["totalCostUSD"] as? Double, c > 0 { s.cost = c }
                } else if starts(r, pPR) {
                    s.prURL = obj(r)?["prUrl"] as? String
                } else if has(r, cUser) {
                    if has(r, cSide) || has(r, cMeta) || has(r, cToolResult) { continue }
                    s.userMessages += 1
                    if (s.firstPrompt == nil || s.cwd == nil), userDecodes < 30, let o = obj(r) {
                        userDecodes += 1
                        if s.cwd == nil { s.cwd = o["cwd"] as? String }
                        if s.gitBranch == nil { s.gitBranch = o["gitBranch"] as? String }
                        if s.version == nil { s.version = o["version"] as? String }
                        if s.created == nil { s.created = date(o["timestamp"]) }
                        if s.firstPrompt == nil, let m = o["message"] as? [String: Any],
                           let t = messageText(m), let c = cleanPrompt(t), !c.isEmpty {
                            s.firstPrompt = c
                        }
                    }
                } else if has(r, cAsst) {
                    if has(r, cSide) { continue }
                    if has(r, cText) { s.assistantMessages += 1 }
                    if !has(r, cSynthetic) { lastAssistant = r }
                }
            }

            if let r = lastAssistant {
                cModel.withUnsafeBytes { nb in
                    if let p = memmem(base + r.lowerBound, r.count, nb.baseAddress!, nb.count) {
                        let from = base.distance(to: UnsafeRawPointer(p)) + nb.count
                        var i = from
                        let bytes = base.assumingMemoryBound(to: UInt8.self)
                        while i < r.upperBound, bytes[i] != 0x22 { i += 1 }
                        s.model = String(decoding: UnsafeRawBufferPointer(start: base + from, count: i - from), as: UTF8.self)
                    }
                }
            }
        }
        return s
    }

    static func messageText(_ message: [String: Any]) -> String? {
        if let s = message["content"] as? String { return s }
        if let arr = message["content"] as? [[String: Any]] {
            let parts = arr.compactMap { ($0["type"] as? String) == "text" ? $0["text"] as? String : nil }
            return parts.isEmpty ? nil : parts.joined(separator: "\n")
        }
        return nil
    }

    static func tag(_ name: String, in s: String) -> String? {
        guard let a = s.range(of: "<\(name)>"), let b = s.range(of: "</\(name)>", range: a.upperBound..<s.endIndex) else { return nil }
        return String(s[a.upperBound..<b.lowerBound])
    }

    /// Turns "<command-name>/foo</command-name><command-args>x</command-args>" into "/foo x";
    /// drops pure system wrappers.
    static func cleanPrompt(_ raw: String) -> String? {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let name = tag("command-name", in: t) {
            let args = tag("command-args", in: t) ?? ""
            return (name + " " + args).trimmingCharacters(in: .whitespaces)
        }
        if t.hasPrefix("<local-command") || t.hasPrefix("<system-reminder") || t.hasPrefix("<cross-session")
            || t.hasPrefix("<task-notification") || t.hasPrefix("Caveat:") {
            return nil
        }
        return t
    }

    // MARK: Full transcript

    static func transcript(url: URL) -> [TranscriptItem] {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return [] }
        var items: [TranscriptItem] = []
        var toolIndex: [String: Int] = [:]

        func add(_ k: TranscriptItem.Kind, _ ts: Date?) {
            items.append(TranscriptItem(id: items.count, kind: k, timestamp: ts))
        }

        for lineSlice in data.split(separator: 0x0A, omittingEmptySubsequences: true) {
            let line = Data(lineSlice)
            guard line.range(of: Data(cUser)) != nil || line.range(of: Data(cAsst)) != nil else { continue }
            guard let o = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] else { continue }
            if (o["isSidechain"] as? Bool) == true { continue }
            let type = o["type"] as? String
            let ts = date(o["timestamp"])
            guard let msg = o["message"] as? [String: Any] else { continue }

            if type == "user" {
                if (o["isMeta"] as? Bool) == true { continue }
                if (o["isCompactSummary"] as? Bool) == true {
                    add(.system("Conversation compacted — summary:\n\n" + (messageText(msg) ?? "")), ts)
                    continue
                }
                if let s = msg["content"] as? String {
                    addUserText(s, ts, add)
                } else if let arr = msg["content"] as? [[String: Any]] {
                    for blk in arr {
                        switch blk["type"] as? String {
                        case "text":
                            if let t = blk["text"] as? String { addUserText(t, ts, add) }
                        case "image":
                            add(.user("🖼 [image]"), ts)
                        case "tool_result":
                            if let id = blk["tool_use_id"] as? String, let idx = toolIndex[id] {
                                items[idx].result = toolResultText(blk["content"])
                                items[idx].resultIsError = (blk["is_error"] as? Bool) ?? false
                            }
                        default: break
                        }
                    }
                }
            } else if type == "assistant", let arr = msg["content"] as? [[String: Any]] {
                for blk in arr {
                    switch blk["type"] as? String {
                    case "text":
                        if let t = blk["text"] as? String, !t.isEmpty { add(.assistant(t), ts) }
                    case "thinking":
                        if let t = blk["thinking"] as? String, !t.isEmpty { add(.thinking(t), ts) }
                    case "tool_use":
                        let name = blk["name"] as? String ?? "tool"
                        let input = blk["input"] as? [String: Any] ?? [:]
                        add(.tool(name: name, summary: toolSummary(name, input), input: pretty(input)), ts)
                        if let id = blk["id"] as? String { toolIndex[id] = items.count - 1 }
                    default: break
                    }
                }
            }
        }
        return items
    }

    private static func addUserText(_ s: String, _ ts: Date?, _ add: (TranscriptItem.Kind, Date?) -> Void) {
        let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { return }
        if let name = tag("command-name", in: t) {
            add(.command((name + " " + (tag("command-args", in: t) ?? "")).trimmingCharacters(in: .whitespaces)), ts)
        } else if let out = tag("local-command-stdout", in: t) {
            if !out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { add(.commandOutput(out), ts) }
        } else if t.hasPrefix("<local-command-caveat>") || t.hasPrefix("<system-reminder>") {
            return
        } else if t.hasPrefix("<task-notification") || t.hasPrefix("<cross-session") {
            add(.system(String(t.prefix(2000))), ts)
        } else {
            add(.user(t), ts)
        }
    }

    static func toolResultText(_ any: Any?) -> String {
        var out = ""
        if let s = any as? String { out = s }
        else if let arr = any as? [[String: Any]] {
            out = arr.map { blk -> String in
                if let t = blk["text"] as? String { return t }
                if (blk["type"] as? String) == "image" { return "[image]" }
                return ""
            }.joined(separator: "\n")
        }
        return out.count > 6000 ? String(out.prefix(6000)) + "\n… (truncated)" : out
    }

    static func toolSummary(_ name: String, _ input: [String: Any]) -> String {
        for key in ["command", "file_path", "absolute_path", "path", "pattern", "url", "query", "description", "prompt", "skill", "to", "content", "message"] {
            if let v = input[key] as? String, !v.isEmpty {
                let line = v.split(separator: "\n").first.map(String.init) ?? v
                return String(line.prefix(160))
            }
        }
        return ""
    }

    static func pretty(_ o: Any) -> String {
        guard JSONSerialization.isValidJSONObject(o),
              let d = try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]),
              let s = String(data: d, encoding: .utf8) else { return "" }
        return s.count > 6000 ? String(s.prefix(6000)) + "\n…" : s
    }

    /// Raw byte search across a file (used for "search inside conversations").
    static func fileContains(_ url: URL, needle: [UInt8]) -> Bool {
        guard !needle.isEmpty, let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return false }
        return data.withUnsafeBytes { raw in
            needle.withUnsafeBytes { nb in
                memmem(raw.baseAddress!, raw.count, nb.baseAddress!, nb.count) != nil
            }
        }
    }
}
