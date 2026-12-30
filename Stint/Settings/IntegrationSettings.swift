import SwiftUI

struct CalendarSettings: View {
    @Environment(\.appModel) private var model
    @State private var choices: [CalendarBridge.Choice] = []
    @State private var isAsking = false

    var body: some View {
        @Bindable var settings = model.settings
        let calendar = model.calendar
        Form {
            if calendar.isAllowed {
                Section {
                    Picker("Add focus sessions to", selection: $settings.prefs.calendarID) {
                        Text("No calendar").tag(String?.none)
                        Divider()
                        ForEach(choices) { Text("\($0.name) (\($0.account))").tag(String?.some($0.id)) }
                    }
                } footer: { Text("Each finished session becomes an event with its title and note. Editing or deleting it here changes the event too.") }
                Section {
                    Toggle(isOn: $settings.prefs.showsEvents) {
                        Text("Show my events in the Day view")
                        Text("Next to your focus sessions, so you can see where time went.")
                    }
                }
            } else {
                Section {
                    LabeledContent {
                        Button("Connect…") {
                            isAsking = true
                            Task {
                                _ = await calendar.requestAccess()
                                choices = calendar.choices()
                                isAsking = false
                            }
                        }
                        .disabled(isAsking)
                    } label: {
                        Text("Apple Calendar")
                        Text("Save sessions as events, and see your day beside them.")
                    }
                    if CalendarBridge.wasDenied { Button("Allow in System Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!) } }
                }
            }
            if let problem = calendar.problem { Section { Label(problem, systemImage: "exclamationmark.triangle") } }
        }
        .onAppear { choices = calendar.choices() }
    }
}

struct AutomationSettings: View {
    @Environment(\.appModel) private var model
    @State private var names: [String] = []
    @State private var isLoading = true
    @State private var setup: String?

    var body: some View {
        @Bindable var settings = model.settings
        Form {
            Section {
                LabeledContent {
                    Button("Set Up…") { Task { setup = await FocusModeSetup.run(settings) ; names = await HookRunner.shortcutNames() } }
                } label: {
                    Text("Do Not Disturb during focus")
                    Text("Adds two shortcuts to your Shortcuts app, one to turn it on and one to turn it off, and runs them for you.")
                }
                if let setup { Text(setup).foregroundStyle(.secondary) }
            }
            Section {
                ForEach(Hook.allCases, id: \.self) { hook in
                    Picker(hook.name, selection: Binding { settings.prefs.shortcuts[hook.rawValue] ?? "" } set: { settings.prefs.shortcuts[hook.rawValue] = $0.isEmpty ? nil : $0 }) {
                        Text("Nothing").tag("")
                        Divider()
                        ForEach(options(for: hook), id: \.self) { Text($0).tag($0) }
                    }
                    .disabled(isLoading)
                }
                Button("Open Shortcuts") { NSWorkspace.shared.open(URL(filePath: "/System/Applications/Shortcuts.app")) }
            } header: { Text("Run a shortcut when") } footer: { Text("Stint's own actions, such as Start Focus and Get Focus Time, are in the Shortcuts app and Spotlight.") }
            Section {
                Toggle("Run scripts from the scripts folder", isOn: $settings.prefs.runsScripts)
                Button("Show Scripts Folder") {
                    try? FileManager.default.createDirectory(at: HookRunner.scriptsFolder, withIntermediateDirectories: true)
                    NSWorkspace.shared.open(HookRunner.scriptsFolder)
                }
            } header: { Text("Scripts") } footer: { Text("Name a script after its moment, such as focus-start.scpt or break-start.sh. The moments are \(Hook.allCases.map(\.rawValue).joined(separator: ", ")). Each script is given the title, category and length in minutes, which is 0 with no time limit.") }
            Section { Text("stint://start?minutes=50&title=Write").textSelection(.enabled).monospaced() } header: { Text("Links") } footer: { Text("Also stint://break, pause, resume, toggle, skip, stop, extend?minutes=5 and show/statistics. They work from Raycast, Alfred, the Terminal or a web page.") }
            if let problem = model.hookProblem { Section { Label(problem, systemImage: "exclamationmark.triangle") } }
        }
        .task {
            names = await HookRunner.shortcutNames()
            isLoading = false
        }
    }

    /// Keeps a chosen shortcut in the menu even if it was since renamed or deleted.
    private func options(for hook: Hook) -> [String] {
        let chosen = model.settings.prefs.shortcuts[hook.rawValue] ?? ""
        return chosen.isEmpty || names.contains(chosen) ? names : [chosen] + names
    }
}

struct SlackSettings: View {
    @Environment(\.appModel) private var model
    @State private var token = ""
    @State private var isBusy = false

    /// Opens Slack's own page with the name and the two permissions filled in.
    private static let newApp: URL = {
        let manifest = #"{"display_information":{"name":"Stint"},"oauth_config":{"scopes":{"user":["users.profile:write","dnd:write"]}}}"#
        var parts = URLComponents(string: "https://api.slack.com/apps")!
        parts.queryItems = [URLQueryItem(name: "new_app", value: "1"), URLQueryItem(name: "manifest_json", value: manifest)]
        return parts.url!
    }()

    var body: some View {
        @Bindable var settings = model.settings
        let slack = model.slack
        Form {
            Section {
                Toggle("Update Slack during focus", isOn: $settings.prefs.slackEnabled).disabled(!slack.hasToken)
                TextField("Status", text: $settings.prefs.slackText)
                TextField("Emoji", text: $settings.prefs.slackEmoji)
                Toggle("Pause Slack notifications", isOn: $settings.prefs.slackSnoozes)
            } footer: { Text("The status goes when you stop. If your Mac is off by then, Slack clears it by itself, an hour after time is up at the latest.") }
            Section {
                if slack.hasToken {
                    LabeledContent("Slack account") {
                        HStack {
                            Button("Test") { run { await slack.test() } }
                            Button("Disconnect", role: .destructive) { settings.prefs.slackEnabled = false; slack.removeToken() }
                        }
                        .disabled(isBusy)
                    }
                } else {
                    Button("1. Create a Slack App…") { NSWorkspace.shared.open(Self.newApp) }
                    LabeledContent("2. Paste its user token") {
                        HStack {
                            SecureField("Token", text: $token, prompt: Text("xoxp-…")).labelsHidden().frame(width: 200)
                            Button("Connect") { run { await slack.save(token: token); if slack.hasToken { token = ""; settings.prefs.slackEnabled = true } } }.disabled(token.isEmpty || isBusy)
                        }
                    }
                }
                if let status = slack.status { Text(status).foregroundStyle(.secondary) }
            } footer: { if !slack.hasToken { Text("On Slack's page choose Create, then Install to Workspace, and copy the “User OAuth Token”. It's kept in your Mac's keychain and only ever sent to Slack.") } }
        }
    }

    private func run(_ work: @escaping () async -> Void) {
        isBusy = true
        Task { await work(); isBusy = false }
    }
}

struct KeyboardSettings: View {
    @Environment(\.appModel) private var model

    var body: some View {
        Form {
            Section { ForEach(HotKeyAction.allCases, id: \.self) { action in LabeledContent(action.name) { ShortcutRecorder(action: action) } } } footer: { Text("These work in any app. Stint doesn't need permission to watch your typing for this.") }
        }
    }
}

/// Click, press the keys, done.
private struct ShortcutRecorder: View {
    @Environment(\.appModel) private var model
    let action: HotKeyAction
    @State private var monitor: Any?
    @State private var problem: String?

    var body: some View {
        let key = model.settings.prefs.hotKeys[action.rawValue]
        HStack(spacing: 6) {
            if let problem = problem ?? (model.hotKeys.refused.contains(action) ? "Taken by another app" : nil) { Text(problem).font(.caption).foregroundStyle(.secondary) }
            Button { monitor == nil ? start() : stop() } label: { Text(monitor != nil ? "Press keys…" : key?.display ?? "Record").frame(minWidth: 96) }
            if key != nil, monitor == nil {
                Button("Clear", systemImage: "xmark.circle.fill") { model.settings.prefs.hotKeys[action.rawValue] = nil; problem = nil }
                    .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
            }
        }
        .onDisappear(perform: stop)
    }

    private func start() {
        problem = nil
        model.hotKeys.isSuspended = true
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { stop(); return nil }     // Escape
            guard let key = HotKey(event) else { problem = "Add ⌘, ⌥ or ⌃"; return nil }
            if let other = HotKeyAction.allCases.first(where: { $0 != action && model.settings.prefs.hotKeys[$0.rawValue].map { ($0.keyCode, $0.modifiers) == (key.keyCode, key.modifiers) } == true }) {
                problem = "Already used for “\(other.name)”"
                return nil
            }
            model.settings.prefs.hotKeys[action.rawValue] = key
            stop()
            if model.hotKeys.refused.contains(action) {
                model.settings.prefs.hotKeys[action.rawValue] = nil
                problem = "\(key.display) is taken by another app"
            }
            return nil
        }
    }

    private func stop() {
        guard let monitor else { return }
        NSEvent.removeMonitor(monitor)
        self.monitor = nil
        model.hotKeys.isSuspended = false
    }
}

struct DataSettings: View {
    @Environment(\.appModel) private var model
    @State private var isImporting = false
    @State private var isErasing = false
    @State private var message: String?

    var body: some View {
        let sync = model.sync
        Form {
            Section {
                LabeledContent {
                    HStack {
                        if sync.folder != nil { Button("Turn Off") { sync.choose(nil) } }
                        Button(sync.folder == nil ? "Choose Folder…" : "Change…", action: chooseFolder)
                    }
                } label: {
                    Text("Sync and back up")
                    Text(sync.folder.map { $0.path(percentEncoded: false).replacing(NSHomeDirectory(), with: "~").replacing("Library/Mobile Documents/com~apple~CloudDocs", with: "iCloud Drive") } ?? "Off")
                }
                if let problem = sync.problem { Label(problem, systemImage: "exclamationmark.triangle") }
            } footer: { Text("Pick a folder in iCloud Drive and Stint keeps a copy of your history there. Choose the same folder on another Mac to share it. The running timer isn't shared, only finished sessions.") }
            Section {
                LabeledContent("Export") { ExportMenu(sessions: { model.history.sessions(focusOnly: false) }).fixedSize() }
                LabeledContent("Restore from a backup") { Button("Choose File…") { isImporting = true } }
                if let message { Text(message).foregroundStyle(.secondary) }
            }
            Section { LabeledContent("Delete all sessions") { Button("Delete All…", role: .destructive) { isErasing = true } } }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: [.json]) { result in
            do {
                let count = model.history.restore(try Exporter.records(fromJSON: try Data(contentsOf: try result.get())))
                message = count == 0 ? "Everything in that backup is already here." : "Restored \(count) \(count == 1 ? "item" : "items")."
            } catch { message = "That file isn't a Stint backup, or it's damaged." }
        }
        .confirmationDialog("Delete every session?", isPresented: $isErasing) {
            Button("Delete All Sessions", role: .destructive) { model.history.deleteEverything() }
        } message: { Text("This removes your whole history here and on Macs that share your sync folder. Events already in your calendar stay. You can't undo this, so export a backup first if you might want it.") }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = URL.homeDirectory.appending(path: "Library/Mobile Documents/com~apple~CloudDocs")
        panel.prompt = "Use This Folder"
        panel.message = "Pick or make a folder for Stint, such as “Stint” in iCloud Drive."
        if panel.runModal() == .OK { model.sync.choose(panel.url) }
    }
}
