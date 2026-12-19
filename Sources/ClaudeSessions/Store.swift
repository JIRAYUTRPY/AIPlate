import Foundation
import SwiftUI

@MainActor
@Observable
final class SessionStore {
    static let allID = "__all__"
    /// Honors CLAUDE_CONFIG_DIR like Claude Code does (also lets tests point at fixtures).
    nonisolated static let claudeRoot: URL = {
        if let d = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !d.isEmpty {
            return URL(fileURLWithPath: (d as NSString).expandingTildeInPath)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    }()
    nonisolated static let projectsRoot = claudeRoot.appendingPathComponent("projects")

    var projects: [ProjectGroup] = []
    var selectedProjectID: String? = SessionStore.allID
    var selectedProvider: ProviderID?
    var selectedSessionID: String?
    var searchText = "" { didSet { scheduleContentSearch() } }
    var searchContent = false { didSet { scheduleContentSearch() } }
    var contentHits: Set<String>?
    var isSearchingContent = false
    var sortOrder: SortOrder = .modified
    var isLoading = false
    var lastError: String?
    var focusSearchTick = 0
    var renameRequest: SessionSummary?
    var deleteRequest: SessionSummary?
    private(set) var availableProviders: [ProviderID] = []

    private struct CacheEntry { let mtime: Date; let size: Int64; let summary: SessionSummary }
    private var cache: [String: CacheEntry] = [:]
    private var timer: Timer?
    private var searchTask: Task<Void, Never>?

    private static let aliasKey = "sessionAliases"
    private var aliases: [String: String] = UserDefaults.standard.dictionary(forKey: SessionStore.aliasKey) as? [String: String] ?? [:]

    init() {
        Task { await refresh() }
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    // MARK: Derived

    var allSessions: [SessionSummary] { projects.flatMap(\.sessions) }

    var selectedProject: ProjectGroup? { projects.first { $0.id == selectedProjectID } }

    func count(for provider: ProviderID) -> Int { allSessions.filter { $0.provider == provider }.count }

    var visibleSessions: [SessionSummary] {
        var list = selectedProjectID == SessionStore.allID || selectedProjectID == nil
            ? allSessions : (selectedProject?.sessions ?? [])
        if let p = selectedProvider { list = list.filter { $0.provider == p } }
        let q = searchText.trimmingCharacters(in: .whitespaces)
        if !q.isEmpty {
            list = list.filter { s in
                if let hits = contentHits, hits.contains(s.id) { return true }
                return [s.displayTitle, s.aiTitle ?? "", s.firstPrompt ?? "", s.lastPrompt ?? "", s.id, s.gitBranch ?? "", s.projectPath]
                    .contains { $0.localizedCaseInsensitiveContains(q) }
            }
        }
        switch sortOrder {
        case .modified: list.sort { $0.modified > $1.modified }
        case .created: list.sort { ($0.created ?? .distantPast) > ($1.created ?? .distantPast) }
        case .title: list.sort { $0.displayTitle.localizedStandardCompare($1.displayTitle) == .orderedAscending }
        case .cost: list.sort { ($0.cost ?? 0) > ($1.cost ?? 0) }
        case .size: list.sort { $0.size > $1.size }
        }
        return list
    }

    var selectedSession: SessionSummary? {
        guard let id = selectedSessionID else { return nil }
        return allSessions.first { $0.id == id }
    }

    // MARK: Loading

    func refresh() async {
        guard !isLoading else { return }
        isLoading = true
        defer { isLoading = false }

        let snapshot = cache
        let aliasSnapshot = aliases
        let result: (groups: [ProjectGroup], cache: [String: CacheEntry], providers: [ProviderID]) =
            await Task.detached(priority: .userInitiated) {
                let providers = Providers.available
                var jobs: [(ProviderID, SessionFile)] = []
                for p in providers { jobs += p.sessionFiles().map { (p.id, $0) } }

                var newCache: [String: CacheEntry] = [:]
                var toParse: [(ProviderID, SessionFile)] = []
                for (pid, f) in jobs {
                    if let c = snapshot[f.url.path], c.mtime == f.mtime, c.size == f.size {
                        newCache[f.url.path] = c
                    } else {
                        toParse.append((pid, f))
                    }
                }
                let parsed = await withTaskGroup(of: CacheEntry.self) { group in
                    for (pid, f) in toParse {
                        group.addTask {
                            CacheEntry(mtime: f.mtime, size: f.size, summary: Providers.get(pid).summarize(f))
                        }
                    }
                    var out: [CacheEntry] = []
                    for await e in group { out.append(e) }
                    return out
                }
                for e in parsed { newCache[e.summary.fileURL.path] = e }

                var sessions = newCache.values.map(\.summary).filter {
                    // Hide stub files that never got a real message.
                    !($0.userMessages == 0 && $0.customTitle == nil && $0.aiTitle == nil)
                }
                // Gemini only records a hash of the project path; match it against paths we know.
                let known = Set(sessions.compactMap(\.cwd))
                let byHash = Dictionary(known.map { (GeminiProvider.projectHash($0), $0) }, uniquingKeysWith: { a, _ in a })
                for i in sessions.indices {
                    if sessions[i].provider == .gemini, sessions[i].cwd == nil { sessions[i].cwd = byHash[sessions[i].projectDir] }
                    sessions[i].alias = aliasSnapshot[sessions[i].id]
                }

                let groups = Dictionary(grouping: sessions, by: \.projectPath).map { path, list in
                    ProjectGroup(id: path, path: path, sessions: list.sorted { $0.modified > $1.modified })
                }.sorted { $0.lastModified > $1.lastModified }
                return (groups, newCache, providers.map(\.id))
            }.value

        cache = result.cache
        if result.providers != availableProviders { availableProviders = result.providers }
        if result.groups != projects { projects = result.groups }
    }

    func forceRefresh() async {
        cache.removeAll()
        await refresh()
    }

    // MARK: Content search

    private func scheduleContentSearch() {
        searchTask?.cancel()
        let q = searchText.trimmingCharacters(in: .whitespaces)
        guard searchContent, q.count >= 2 else { contentHits = nil; isSearchingContent = false; return }
        let files = allSessions.map { ($0.id, $0.fileURL) }
        isSearchingContent = true
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            if Task.isCancelled { return }
            let needle = Array(q.utf8)
            let hits = await Task.detached(priority: .userInitiated) { () -> Set<String> in
                var out = Set<String>()
                for (id, url) in files where SessionParser.fileContains(url, needle: needle) { out.insert(id) }
                return out
            }.value
            if Task.isCancelled { return }
            contentHits = hits
            isSearchingContent = false
        }
    }

    // MARK: Mutations

    func rename(_ s: SessionSummary, to title: String) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            if s.providerImpl.supportsNativeRename {
                try s.providerImpl.rename(s, to: t)
            } else {
                if t.isEmpty { aliases.removeValue(forKey: s.id) } else { aliases[s.id] = t }
                UserDefaults.standard.set(aliases, forKey: Self.aliasKey)
                cache.removeValue(forKey: s.fileURL.path)
            }
            Task { await refresh() }
        } catch {
            lastError = "Rename failed: \(error.localizedDescription)"
        }
    }

    func delete(_ s: SessionSummary) {
        do {
            try SessionActions.trash(s)
            if selectedSessionID == s.id { selectedSessionID = nil }
            Task { await refresh() }
        } catch {
            lastError = "Delete failed: \(error.localizedDescription)"
        }
    }
}
