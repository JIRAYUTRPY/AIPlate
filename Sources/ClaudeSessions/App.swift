import AppKit
import SwiftUI

@main
struct ClaudeSessionsApp: App {
    @LocalState private var store = SessionStore()

    init() {
        // `ClaudeSessions --dump [session-id]` prints parsed data and exits (handy for debugging).
        let args = CommandLine.arguments
        if args.count > 1, args[1] == "--dump" { DebugDump.run(Array(args.dropFirst(2))); exit(0) }
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            StatusBarController.shared.start()
            Updater.shared.start()
        }
    }

    var body: some Scene {
        WindowGroup("Claude Sessions") {
            ContentView()
                .environment(store)
                .frame(minWidth: 1080, minHeight: 640)
                .preferredColorScheme(.dark)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { Updater.shared.checkFromMenu() }
            }
            CommandGroup(after: .newItem) {
                Button("New Claude Session in Project") {
                    if let p = store.selectedProject { SessionActions.newSession(.claude, in: p.path) }
                }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(store.selectedProject == nil)
            }
            CommandGroup(after: .textEditing) {
                Button("Search Sessions") { store.focusSearchTick += 1 }
                    .keyboardShortcut("k", modifiers: .command)
            }
            CommandMenu("Session") {
                Button("Resume in Terminal") {
                    if let s = store.selectedSession { SessionActions.resume(s) }
                }
                .keyboardShortcut(.return, modifiers: .command)
                .disabled(store.selectedSession == nil)
                Button("Fork Session") {
                    if let s = store.selectedSession { SessionActions.resume(s, fork: true) }
                }
                .keyboardShortcut("k", modifiers: [.command, .shift])
                .disabled(store.selectedSession?.providerImpl.supportsFork != true)
                Button("Copy Resume Command") {
                    if let s = store.selectedSession { SessionActions.copy(SessionActions.resumeCommand(s)) }
                }
                .keyboardShortcut("c", modifiers: [.command, .shift])
                .disabled(store.selectedSession == nil)
                Divider()
                Button("Rename…") { store.renameRequest = store.selectedSession }
                    .keyboardShortcut("e", modifiers: .command)
                    .disabled(store.selectedSession == nil)
                Button("Move to Trash…") { store.deleteRequest = store.selectedSession }
                    .keyboardShortcut(.delete, modifiers: .command)
                    .disabled(store.selectedSession == nil)
                Divider()
                Button("Refresh") { Task { await store.forceRefresh() } }
                    .keyboardShortcut("r", modifiers: .command)
            }
        }

        Settings {
            SettingsView()
        }
    }
}

struct SettingsView: View {
    @AppStorage("terminalApp") private var terminal = TerminalApp.terminal.rawValue
    @AppStorage("showThinking") private var showThinking = false
    @AppStorage("expandTools") private var expandTools = false
    @AppStorage(Updater.autoCheckKey) private var autoCheck = true

    var body: some View {
        Form {
            Section("Updates") {
                Toggle("Check for updates automatically", isOn: $autoCheck)
                LabeledContent("Version") {
                    HStack {
                        Text(Updater.shared.currentVersion)
                        Button("Check Now") { Updater.shared.checkFromMenu() }
                    }
                }
                if !Updater.shared.repository.isEmpty {
                    LabeledContent("Release channel") { Text(Updater.shared.repository).foregroundStyle(.secondary) }
                }
            }
            Section("Sources") {
                ForEach(ProviderID.allCases) { pid in
                    LabeledContent(pid.displayName) {
                        Text(Providers.get(pid).isAvailable ? "Found" : "Not installed")
                            .foregroundStyle(Providers.get(pid).isAvailable ? Theme.green : Theme.textFaint)
                    }
                }
            }
            Section("General") {
            Picker("Open sessions in", selection: $terminal) {
                ForEach(TerminalApp.allCases) { Text($0.rawValue).tag($0.rawValue) }
            }
            Toggle("Show thinking blocks", isOn: $showThinking)
            Toggle("Expand tool calls by default", isOn: $expandTools)
            LabeledContent("Data folder") {
                Button(SessionStore.projectsRoot.path) { SessionActions.open(SessionStore.projectsRoot) }
                    .buttonStyle(.link)
            }
            }
        }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .background(Theme.panel)
        .tint(Theme.accent)
        .frame(width: 460)
        .preferredColorScheme(.dark)
    }
}
