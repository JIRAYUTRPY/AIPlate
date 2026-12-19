import AppKit
import SwiftUI

// MARK: - Root

struct ContentView: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        @Bindable var store = store
        HStack(spacing: 0) {
            ProjectSidebar()
                .frame(width: 228)
            Rectangle().fill(Theme.border).frame(width: 1)
            SessionListView()
                .frame(width: 360)
            Rectangle().fill(Theme.border).frame(width: 1)
            Group {
                if let s = store.selectedSession {
                    SessionDetailView(session: s).id(s.id)
                } else {
                    EmptyDetail(sessions: store.allSessions.count, projects: store.projects.count)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.bg)
        }
        .background(Theme.bg)
        .ignoresSafeArea()
        .background(WindowConfigurator())
        .foregroundStyle(Theme.text)
        .tint(Theme.accent)
        .sheet(item: $store.renameRequest) { s in RenameSheet(session: s) }
        .confirmationDialog("Move this session to the Trash?",
                            isPresented: Binding(get: { store.deleteRequest != nil }, set: { if !$0 { store.deleteRequest = nil } }),
                            presenting: store.deleteRequest) { s in
            Button("Move to Trash", role: .destructive) { store.delete(s) }
        } message: { s in
            Text("“\(s.displayTitle)” — you can restore it from the Trash.")
        }
        .alert("Error", isPresented: Binding(get: { store.lastError != nil }, set: { if !$0 { store.lastError = nil } })) {
            Button("OK") {}
        } message: { Text(store.lastError ?? "") }
    }
}

struct EmptyDetail: View {
    let sessions: Int
    let projects: Int
    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                RoundedRectangle(cornerRadius: 16).fill(Theme.card)
                    .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.border))
                Image(systemName: "sparkles").font(.system(size: 24)).foregroundStyle(Theme.accentSoft)
            }
            .frame(width: 60, height: 60)
            Text("Select a session").font(.system(size: 15, weight: .semibold))
            Text("\(sessions) sessions across \(projects) projects").font(.system(size: 12)).foregroundStyle(Theme.textDim)
            HStack(spacing: 6) { Kbd(text: "⌘K"); Text("search").foregroundStyle(Theme.textFaint)
                Kbd(text: "↑↓"); Text("navigate").foregroundStyle(Theme.textFaint)
                Kbd(text: "⌘↩"); Text("resume").foregroundStyle(Theme.textFaint) }
                .font(.system(size: 11))
                .padding(.top, 6)
        }
    }
}

// MARK: - Sidebar

struct ProjectSidebar: View {
    @Environment(SessionStore.self) private var store

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            // Brand (clears the traffic lights)
            HStack(spacing: 9) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7).fill(Theme.accentGradient)
                    Image(systemName: "sparkle").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                }
                .frame(width: 24, height: 24)
                .shadow(color: Theme.accent.opacity(0.5), radius: 6)
                Text("Sessions").font(.system(size: 14, weight: .semibold))
                Spacer()
                if store.isLoading { ProgressView().controlSize(.mini) }
            }
            .padding(.horizontal, 14)
            .padding(.top, 44)
            .padding(.bottom, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    SidebarItem(title: "All sessions", icon: "square.stack.3d.up", color: Theme.accentSoft,
                                count: store.allSessions.count, active: store.allSessions.contains(where: \.isActive),
                                selected: store.selectedProjectID == SessionStore.allID) {
                        store.selectedProjectID = SessionStore.allID
                        store.selectedProvider = nil
                    }

                    if store.availableProviders.count > 1 {
                        Text("SOURCES")
                            .font(.system(size: 10, weight: .semibold)).tracking(0.8)
                            .foregroundStyle(Theme.textFaint)
                            .padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 6)
                        ForEach(store.availableProviders) { pid in
                            SidebarItem(title: pid.displayName, icon: pid.icon, color: Theme.hex(pid.colorHex),
                                        count: store.count(for: pid), active: false,
                                        selected: store.selectedProvider == pid) {
                                store.selectedProvider = store.selectedProvider == pid ? nil : pid
                            }
                        }
                    }

                    Text("PROJECTS")
                        .font(.system(size: 10, weight: .semibold)).tracking(0.8)
                        .foregroundStyle(Theme.textFaint)
                        .padding(.horizontal, 10).padding(.top, 18).padding(.bottom, 6)

                    ForEach(store.projects) { p in
                        SidebarItem(title: p.name, icon: nil, color: Theme.tag(p.name), count: p.sessions.count,
                                    active: p.sessions.contains(where: \.isActive),
                                    selected: store.selectedProjectID == p.id) {
                            store.selectedProjectID = p.id
                        }
                        .help(p.path)
                        .contextMenu { ProjectMenu(project: p) }
                    }
                }
                .padding(.horizontal, 8)
            }

            Spacer(minLength: 0)
            footer
        }
        .background(Theme.panel)
    }

    private var footer: some View {
        let cost = store.allSessions.compactMap(\.cost).reduce(0, +)
        return HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Tracked spend").font(.system(size: 10)).foregroundStyle(Theme.textFaint)
                Text(String(format: "$%.2f", cost)).font(.system(size: 13, weight: .semibold, design: .rounded))
            }
            Spacer()
            SettingsLink { Image(systemName: "gearshape") }
                .buttonStyle(IconButtonStyle())
                .help("Settings")
        }
        .padding(12)
        .overlay(alignment: .top) { Rectangle().fill(Theme.border).frame(height: 1) }
    }
}

struct SidebarItem: View {
    let title: String
    let icon: String?
    let color: Color
    let count: Int
    let active: Bool
    let selected: Bool
    let action: () -> Void
    @LocalState private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                if let icon {
                    Image(systemName: icon).font(.system(size: 12)).foregroundStyle(selected ? color : Theme.textDim)
                        .frame(width: 14)
                } else {
                    RoundedRectangle(cornerRadius: 3).fill(color.opacity(selected ? 1 : 0.75)).frame(width: 8, height: 8)
                        .frame(width: 14)
                }
                Text(title).font(.system(size: 13, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? Theme.text : Theme.textDim)
                    .lineLimit(1)
                Spacer(minLength: 4)
                if active { StatusDot(size: 6) }
                Text("\(count)").font(.system(size: 11, weight: .medium, design: .rounded)).monospacedDigit()
                    .foregroundStyle(selected ? Theme.text : Theme.textFaint)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 7).fill(selected ? Theme.elevated : (hover ? Theme.card : .clear)))
            .overlay(alignment: .leading) {
                if selected {
                    Capsule().fill(Theme.accent).frame(width: 3, height: 14).offset(x: -1)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct ProjectMenu: View {
    let project: ProjectGroup
    var body: some View {
        ForEach(Providers.available.map(\.id)) { pid in
            Button("New \(pid.shortName) Session Here") { SessionActions.newSession(pid, in: project.path) }
        }
        Divider()
        Button("Open Folder in Finder") { SessionActions.open(URL(fileURLWithPath: project.path)) }
        Button("Copy Path") { SessionActions.copy(project.path) }
        if FileManager.default.fileExists(atPath: project.memoryURL.path) {
            Button("Open Memory Folder") { SessionActions.open(project.memoryURL) }
        }
        if FileManager.default.fileExists(atPath: project.claudeDir.path) {
            Button("Reveal Claude Session Files") { SessionActions.open(project.claudeDir) }
        }
    }
}

// MARK: - Session list

struct SessionListView: View {
    @Environment(SessionStore.self) private var store
    @FocusState private var searchFocused: Bool
    @FocusState private var listFocused: Bool

    var body: some View {
        @Bindable var store = store
        let sessions = store.visibleSessions
        VStack(spacing: 0) {
            // Header
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(store.selectedProject?.name ?? "All sessions")
                        .font(.system(size: 18, weight: .semibold)).lineLimit(1)
                    Spacer()
                    Text(summary(sessions)).font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                }
                HStack(spacing: 6) {
                    searchField($store.searchText)
                    Button { store.searchContent.toggle() } label: {
                        Image(systemName: store.isSearchingContent ? "hourglass" : "text.magnifyingglass")
                    }
                    .buttonStyle(IconButtonStyle(active: store.searchContent))
                    .help("Also search inside conversation text")
                    Menu {
                        Picker("Sort by", selection: $store.sortOrder) {
                            ForEach(SortOrder.allCases) { Text($0.rawValue).tag($0) }
                        }
                        .pickerStyle(.inline)
                    } label: { Image(systemName: "arrow.up.arrow.down") }
                        .menuStyle(.button).menuIndicator(.hidden)
                        .buttonStyle(IconButtonStyle())
                        .fixedSize()
                        .help("Sort")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 40)
            .padding(.bottom, 12)

            Rectangle().fill(Theme.border).frame(height: 1)

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(sessions) { s in
                            SessionCard(session: s, selected: store.selectedSessionID == s.id,
                                        showProject: store.selectedProjectID == SessionStore.allID) {
                                store.selectedSessionID = s.id
                                listFocused = true
                            }
                            .id(s.id)
                            .contextMenu { SessionMenu(session: s) }
                        }
                    }
                    .padding(10)
                }
                .focusable()
                .focused($listFocused)
                .focusEffectDisabled()
                .onKeyPress(.downArrow) { move(1, in: sessions, proxy); return .handled }
                .onKeyPress(.upArrow) { move(-1, in: sessions, proxy); return .handled }
                .overlay {
                    if sessions.isEmpty && !store.isLoading {
                        VStack(spacing: 8) {
                            Image(systemName: "magnifyingglass").font(.system(size: 20)).foregroundStyle(Theme.textFaint)
                            Text(store.searchText.isEmpty ? "No sessions" : "No results for “\(store.searchText)”")
                                .font(.system(size: 12)).foregroundStyle(Theme.textDim)
                        }
                    }
                }
            }
        }
        .background(Theme.panel.opacity(0.6))
        .onChange(of: store.focusSearchTick) { _, _ in searchFocused = true }
    }

    private func searchField(_ text: Binding<String>) -> some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").font(.system(size: 11, weight: .semibold)).foregroundStyle(Theme.textFaint)
            TextField("", text: text, prompt: Text("Search sessions…").foregroundStyle(Theme.textFaint))
                .textFieldStyle(.plain)
                .font(.system(size: 12.5))
                .focused($searchFocused)
                .onKeyPress(.escape) { text.wrappedValue = ""; searchFocused = false; return .handled }
                .onKeyPress(.downArrow) { searchFocused = false; listFocused = true; return .handled }
            if text.wrappedValue.isEmpty {
                Kbd(text: "⌘K")
            } else {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.textFaint)
                }.buttonStyle(.plain)
            }
        }
        .padding(.horizontal, 9).frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 7).fill(Theme.card))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(searchFocused ? Theme.accent.opacity(0.7) : Theme.border))
    }

    private func move(_ delta: Int, in list: [SessionSummary], _ proxy: ScrollViewProxy) {
        guard !list.isEmpty else { return }
        let idx = list.firstIndex { $0.id == store.selectedSessionID } ?? (delta > 0 ? -1 : list.count)
        let next = min(max(idx + delta, 0), list.count - 1)
        store.selectedSessionID = list[next].id
        withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(list[next].id) }
    }

    private func summary(_ list: [SessionSummary]) -> String {
        let cost = list.compactMap(\.cost).reduce(0, +)
        return "\(list.count)" + (cost > 0 ? String(format: " · $%.2f", cost) : "")
    }
}

struct SessionCard: View {
    let session: SessionSummary
    let selected: Bool
    let showProject: Bool
    let action: () -> Void
    @LocalState private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    if session.isActive { StatusDot(size: 6).help("Updated in the last 2 minutes") }
                    Text(session.displayTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(selected ? Theme.text : Theme.text.opacity(0.92))
                        .lineLimit(1)
                    if session.isRenamed {
                        Image(systemName: "pin.fill").font(.system(size: 8)).foregroundStyle(Theme.textFaint)
                    }
                    Spacer(minLength: 6)
                    Text(relative(session.modified)).font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                }
                if let sub = session.subtitle, sub != session.displayTitle {
                    Text(sub).font(.system(size: 12)).foregroundStyle(Theme.textDim).lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack(spacing: 5) {
                    if session.provider != .claude {
                        Tag(text: session.provider.shortName, icon: session.provider.icon, color: Theme.hex(session.provider.colorHex))
                    }
                    if showProject {
                        let name = URL(fileURLWithPath: session.projectPath).lastPathComponent
                        Tag(text: name, color: Theme.tag(name))
                    }
                    if let b = session.gitBranch, !b.isEmpty, b != "HEAD" {
                        Tag(text: b, icon: "arrow.triangle.branch")
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 3) {
                        Image(systemName: "bubble.left").font(.system(size: 9))
                        Text("\(session.userMessages)")
                    }
                    .font(.system(size: 11)).foregroundStyle(Theme.textFaint)
                    if let c = session.cost {
                        Text(String(format: "$%.2f", c)).font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(Theme.green.opacity(0.85))
                    }
                }
            }
            .padding(11)
            .background(RoundedRectangle(cornerRadius: 10).fill(selected ? Theme.elevated : (hover ? Theme.card : Theme.card.opacity(0.55))))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(selected ? Theme.accent.opacity(0.65) : Theme.border, lineWidth: 1))
            .shadow(color: selected ? Theme.accent.opacity(0.18) : .clear, radius: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }

    private func relative(_ d: Date) -> String {
        let s = Date().timeIntervalSince(d)
        if s < 60 { return "now" }
        if s < 3600 { return "\(Int(s / 60))m" }
        if s < 86400 { return "\(Int(s / 3600))h" }
        if s < 86400 * 7 { return "\(Int(s / 86400))d" }
        return d.formatted(.dateTime.month(.abbreviated).day())
    }
}

struct SessionMenu: View {
    @Environment(SessionStore.self) private var store
    let session: SessionSummary

    var body: some View {
        Button("Resume in \(SessionActions.terminalApp.rawValue)") { SessionActions.resume(session) }
        if session.providerImpl.supportsFork {
            Button("Fork into New Session") { SessionActions.resume(session, fork: true) }
        }
        Divider()
        Button("Rename…") { store.renameRequest = session }
        if session.isRenamed {
            Button("Clear Custom Name") { store.rename(session, to: "") }
        }
        Divider()
        Button("Copy Session ID") { SessionActions.copy(session.id) }
        Button("Copy Resume Command") { SessionActions.copy(SessionActions.resumeCommand(session)) }
        Button("Reveal JSONL in Finder") { SessionActions.reveal(session.fileURL) }
        Button("Open Project Folder") { SessionActions.open(URL(fileURLWithPath: session.projectPath)) }
        if let pr = session.prURL, let u = URL(string: pr) {
            Button("Open Pull Request") { NSWorkspace.shared.open(u) }
        }
        Divider()
        Button("Move to Trash…", role: .destructive) { store.deleteRequest = session }
    }
}

// MARK: - Rename

struct RenameSheet: View {
    @Environment(SessionStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let session: SessionSummary
    @LocalState private var title = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 8).fill(Theme.accent.opacity(0.18))
                    Image(systemName: "pencil").foregroundStyle(Theme.accentSoft)
                }.frame(width: 30, height: 30)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Rename session").font(.system(size: 14, weight: .semibold))
                    Text(session.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.textFaint)
                }
            }
            TextField("", text: $title, prompt: Text("Session name").foregroundStyle(Theme.textFaint))
                .textFieldStyle(.plain)
                .font(.system(size: 13))
                .focused($focused)
                .padding(.horizontal, 10).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.accent.opacity(0.6)))
                .onSubmit(save)
            if let ai = session.aiTitle {
                Button { title = ai } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "sparkles").font(.system(size: 10))
                        Text("Use auto title: \(ai)").lineLimit(1)
                    }
                    .font(.system(size: 11)).foregroundStyle(Theme.textDim)
                }.buttonStyle(.plain)
            }
            if session.isActive {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                    Text("This session looks open in a CLI. It may keep its old name until you resume it again.")
                }
                .font(.system(size: 11)).foregroundStyle(Theme.amber)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(PillButtonStyle()).keyboardShortcut(.cancelAction)
                Button("Rename", action: save).buttonStyle(PillButtonStyle(prominent: true)).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 440)
        .background(Theme.panel)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .onAppear { title = session.customTitle ?? session.displayTitle; focused = true }
    }

    private func save() {
        store.rename(session, to: title)
        dismiss()
    }
}

// MARK: - Detail

struct SessionDetailView: View {
    @Environment(SessionStore.self) private var store
    let session: SessionSummary
    @LocalState private var items: [TranscriptItem] = []
    @LocalState private var loading = true
    @LocalState private var loadedMTime: Date?
    @AppStorage("showThinking") private var showThinking = false
    @AppStorage("expandTools") private var expandTools = false

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.border).frame(height: 1)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        ForEach(items) { item in
                            TranscriptRow(item: item, showThinking: showThinking, expandTools: expandTools).id(item.id)
                        }
                    }
                    .frame(maxWidth: 820)
                    .padding(.horizontal, 28).padding(.vertical, 22)
                    .frame(maxWidth: .infinity)
                    .textSelection(.enabled)
                }
                .overlay { if loading { ProgressView().controlSize(.small) } }
                .overlay(alignment: .bottomTrailing) {
                    VStack(spacing: 6) {
                        Button { if let f = items.first { withAnimation { proxy.scrollTo(f.id, anchor: .top) } } } label: {
                            Image(systemName: "arrow.up")
                        }.buttonStyle(IconButtonStyle()).help("Jump to start")
                        Button { if let l = items.last { withAnimation { proxy.scrollTo(l.id, anchor: .bottom) } } } label: {
                            Image(systemName: "arrow.down")
                        }.buttonStyle(IconButtonStyle()).help("Jump to latest")
                    }
                    .padding(14)
                }
                .onChange(of: loading) { _, isLoading in
                    if !isLoading, let last = items.last { proxy.scrollTo(last.id, anchor: .bottom) }
                }
            }
        }
        .task(id: session.modified) { await load() }
    }

    private func load() async {
        guard loadedMTime != session.modified else { return }
        let url = session.fileURL
        if loadedMTime == nil { loading = true }
        items = await Task.detached(priority: .userInitiated) { SessionParser.transcript(url: url) }.value
        loadedMTime = session.modified
        loading = false
    }

    private var header: some View {
        let projectName = URL(fileURLWithPath: session.projectPath).lastPathComponent
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Tag(text: session.provider.shortName, icon: session.provider.icon, color: Theme.hex(session.provider.colorHex))
                Tag(text: projectName, color: Theme.tag(projectName))
                if session.isActive { Tag(text: "live", icon: "dot.radiowaves.left.and.right", color: Theme.green) }
                Text(session.id).font(.system(size: 10, design: .monospaced)).foregroundStyle(Theme.textFaint)
                    .textSelection(.enabled)
                Spacer()
            }
            HStack(alignment: .center, spacing: 10) {
                Text(session.displayTitle)
                    .font(.system(size: 20, weight: .semibold))
                    .lineLimit(2)
                    .textSelection(.enabled)
                Button { store.renameRequest = session } label: { Image(systemName: "pencil") }
                    .buttonStyle(IconButtonStyle()).help("Rename (⌘E)")
                Spacer(minLength: 16)
                if session.providerImpl.supportsFork {
                    Button { SessionActions.resume(session, fork: true) } label: {
                        Label("Fork", systemImage: "arrow.triangle.branch")
                    }
                    .buttonStyle(PillButtonStyle())
                    .help("Resume as a new session (⇧⌘K)")
                }
                Button { SessionActions.resume(session) } label: {
                    HStack(spacing: 6) { Image(systemName: "play.fill"); Text("Resume"); Text("⌘↩").opacity(0.6) }
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .help("\(session.providerImpl.resumeCommand(session, fork: false) ?? "") in \(SessionActions.terminalApp.rawValue)")
                Menu {
                    Button("Export as Markdown…") { SessionActions.export(session, items: items) }
                    Button("Copy Transcript as Markdown") { SessionActions.copy(SessionActions.markdown(session, items: items)) }
                    Divider()
                    Button("Copy Session ID") { SessionActions.copy(session.id) }
                    Button("Copy Resume Command") { SessionActions.copy(SessionActions.resumeCommand(session)) }
                    Button("Reveal JSONL in Finder") { SessionActions.reveal(session.fileURL) }
                    Button("Open Project Folder") { SessionActions.open(URL(fileURLWithPath: session.projectPath)) }
                    Divider()
                    Toggle("Show Thinking", isOn: $showThinking)
                    Toggle("Expand Tool Calls", isOn: $expandTools)
                    Divider()
                    Button("Move to Trash…", role: .destructive) { store.deleteRequest = session }
                } label: { Image(systemName: "ellipsis") }
                    .menuStyle(.button).menuIndicator(.hidden)
                    .buttonStyle(IconButtonStyle())
                    .fixedSize()
            }
            MetaStrip(session: session)
        }
        .padding(.horizontal, 22)
        .padding(.top, 38)
        .padding(.bottom, 14)
        .background(Theme.panel.opacity(0.4))
    }
}

struct MetaStrip: View {
    let session: SessionSummary

    var body: some View {
        HStack(spacing: 16) {
            item("folder", session.projectPath.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
            if let b = session.gitBranch, !b.isEmpty { item("arrow.triangle.branch", b) }
            if let m = session.model { item("cpu", m) }
            item("bubble.left.and.bubble.right", "\(session.userMessages) prompts")
            if let c = session.cost { item("dollarsign", String(format: "%.2f", c), color: Theme.green) }
            item("internaldrive", ByteCountFormatter.string(fromByteCount: session.size, countStyle: .file))
            if let c = session.created { item("clock", c.formatted(date: .abbreviated, time: .shortened)) }
            if let pr = session.prURL, let u = URL(string: pr) {
                Link(destination: u) {
                    HStack(spacing: 4) {
                        Image(systemName: "arrow.triangle.pull")
                        Text("PR #" + u.lastPathComponent)
                    }
                    .foregroundStyle(Theme.accentSoft)
                }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 11))
        .lineLimit(1)
    }

    private func item(_ icon: String, _ text: String, color: Color = Theme.textDim) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10)).foregroundStyle(Theme.textFaint)
            Text(text).foregroundStyle(color)
        }
    }
}

// MARK: - Transcript rows

struct TranscriptRow: View {
    let item: TranscriptItem
    let showThinking: Bool
    let expandTools: Bool

    var body: some View {
        switch item.kind {
        case .user(let t):
            HStack {
                Spacer(minLength: 90)
                VStack(alignment: .trailing, spacing: 5) {
                    Text("You").font(.system(size: 10, weight: .semibold)).foregroundStyle(Theme.textFaint)
                    Text(t)
                        .font(.system(size: 13))
                        .lineSpacing(3)
                        .padding(.horizontal, 13).padding(.vertical, 10)
                        .background(RoundedRectangle(cornerRadius: 12).fill(Theme.accent.opacity(0.16)))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Theme.accent.opacity(0.32)))
                }
            }
            .padding(.top, 6)
        case .assistant(let t):
            HStack(alignment: .top, spacing: 11) {
                ZStack {
                    Circle().fill(Theme.accentGradient)
                    Image(systemName: "sparkle").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                }
                .frame(width: 22, height: 22)
                MarkdownText(text: t)
                Spacer(minLength: 30)
            }
        case .thinking(let t):
            if showThinking {
                Collapsible(expandedByDefault: false) {
                    HStack(spacing: 6) {
                        Image(systemName: "brain").font(.system(size: 10))
                        Text("Thinking").font(.system(size: 11, weight: .medium))
                    }.foregroundStyle(Theme.textFaint)
                } content: {
                    Text(t).font(.system(size: 12)).italic().foregroundStyle(Theme.textDim)
                }
                .padding(.leading, 33)
            }
        case .tool(let name, let summary, let input):
            ToolRow(name: name, summary: summary, input: input, result: item.result, isError: item.resultIsError, expanded: expandTools)
                .padding(.leading, 33)
        case .command(let c):
            HStack {
                Spacer()
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 9, weight: .bold)).foregroundStyle(Theme.accentSoft)
                    Text(c).font(Theme.mono)
                }
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 7).fill(Theme.card))
                .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.borderStrong))
            }
        case .commandOutput(let o):
            Text(o)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(Theme.textDim)
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(Theme.card.opacity(0.7)))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
        case .system(let t):
            Collapsible(expandedByDefault: false) {
                HStack(spacing: 6) {
                    Image(systemName: "info.circle").font(.system(size: 10))
                    Text(String(t.prefix(100)).replacingOccurrences(of: "\n", with: " ")).lineLimit(1)
                }
                .font(.system(size: 11)).foregroundStyle(Theme.textFaint)
            } content: {
                Text(t).font(.system(size: 11)).foregroundStyle(Theme.textDim)
            }
        }
    }
}

struct Collapsible<Label: View, Content: View>: View {
    @LocalState private var expanded: Bool
    let label: Label
    let content: Content

    init(expandedByDefault: Bool, @ViewBuilder label: () -> Label, @ViewBuilder content: () -> Content) {
        _expanded = LocalState(wrappedValue: expandedByDefault)
        self.label = label()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                        .foregroundStyle(Theme.textFaint)
                        .rotationEffect(.degrees(expanded ? 90 : 0))
                    label
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if expanded { content.padding(.leading, 14) }
        }
    }
}

struct ToolRow: View {
    let name: String
    let summary: String
    let input: String
    let result: String?
    let isError: Bool
    @LocalState var expanded: Bool
    @LocalState private var hover = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() } } label: {
                HStack(spacing: 8) {
                    Image(systemName: icon).font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(isError ? Theme.red : Theme.accentSoft)
                        .frame(width: 18, height: 18)
                        .background(RoundedRectangle(cornerRadius: 5).fill((isError ? Theme.red : Theme.accent).opacity(0.14)))
                    Text(displayName).font(.system(size: 11.5, weight: .semibold))
                    Text(summary).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Theme.textDim).lineLimit(1)
                    Spacer(minLength: 4)
                    if result == nil {
                        Text("no result").font(.system(size: 10)).foregroundStyle(Theme.textFaint)
                    } else if isError {
                        Text("error").font(.system(size: 10, weight: .medium)).foregroundStyle(Theme.red)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Theme.textFaint)
                        .rotationEffect(.degrees(expanded ? 180 : 0))
                }
                .padding(.horizontal, 9).frame(height: 32)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if expanded {
                VStack(alignment: .leading, spacing: 8) {
                    if !input.isEmpty && input != "{\n\n}" {
                        codeBlock("INPUT", input, color: Theme.textDim)
                    }
                    if let r = result, !r.isEmpty {
                        codeBlock(isError ? "ERROR" : "OUTPUT", r, color: isError ? Theme.red : Theme.textDim)
                    }
                }
                .padding(.horizontal, 9).padding(.bottom, 9)
            }
        }
        .background(RoundedRectangle(cornerRadius: 9).fill(hover || expanded ? Theme.card : Theme.card.opacity(0.6)))
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(isError ? Theme.red.opacity(0.3) : Theme.border))
        .onHover { hover = $0 }
    }

    private func codeBlock(_ label: String, _ text: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 9, weight: .bold)).tracking(0.8).foregroundStyle(Theme.textFaint)
            Text(text).font(.system(size: 11, design: .monospaced)).foregroundStyle(color)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(8)
                .background(RoundedRectangle(cornerRadius: 6).fill(Theme.bg))
        }
    }

    private var displayName: String {
        if name.hasPrefix("mcp__") { return name.split(separator: "__").dropFirst().joined(separator: " · ") }
        return name
    }

    private var icon: String {
        switch name {
        case "Bash": return "terminal"
        case "Read": return "doc.text"
        case "Edit", "Write", "NotebookEdit": return "pencil"
        case "Grep", "Glob", "ToolSearch": return "magnifyingglass"
        case "WebFetch", "WebSearch": return "globe"
        case "Agent", "Task", "SendMessage": return "person.2"
        case "Skill": return "bolt"
        default: return name.hasPrefix("mcp__") ? "puzzlepiece.extension" : "wrench"
        }
    }
}

/// Lightweight markdown: code fences become monospaced blocks, the rest uses inline markdown.
struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(blocks.enumerated()), id: \.offset) { _, block in
                if block.code {
                    Text(block.text)
                        .font(.system(size: 12, design: .monospaced))
                        .foregroundStyle(Theme.text.opacity(0.9))
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 8).fill(Theme.panel))
                        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Theme.border))
                } else {
                    Text(attributed(block.text))
                        .font(.system(size: 13))
                        .lineSpacing(4)
                        .foregroundStyle(Theme.text.opacity(0.92))
                }
            }
        }
    }

    private var blocks: [(code: Bool, text: String)] {
        var out: [(Bool, String)] = []
        var buf: [Substring] = []
        var inCode = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                if !buf.isEmpty || inCode { out.append((inCode, buf.joined(separator: "\n"))) }
                buf = []
                inCode.toggle()
            } else {
                buf.append(line)
            }
        }
        if !buf.isEmpty { out.append((inCode, buf.joined(separator: "\n"))) }
        return out.filter { $0.0 || !$0.1.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private func attributed(_ s: String) -> AttributedString {
        let cleaned = s.split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            var l = String(line)
            if let r = l.range(of: #"^#{1,6} "#, options: .regularExpression) {
                l = "**" + l[r.upperBound...] + "**"
            }
            return l
        }.joined(separator: "\n")
        var a = (try? AttributedString(markdown: cleaned, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
            ?? AttributedString(s)
        for run in a.runs where run.inlinePresentationIntent?.contains(.code) == true {
            a[run.range].foregroundColor = Theme.accentSoft
            a[run.range].font = .system(size: 12, design: .monospaced)
        }
        return a
    }
}
