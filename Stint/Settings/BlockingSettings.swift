import SwiftUI
import UniformTypeIdentifiers

struct BlockingSettings: View {
    @Environment(\.appModel) private var model
    @State private var newSite = ""
    @State private var permissions: [Browser: Browser.Permission] = [:]

    static let common = ["youtube.com", "reddit.com", "x.com", "instagram.com", "facebook.com", "tiktok.com", "netflix.com", "twitch.tv"]

    var body: some View {
        @Bindable var settings = model.settings
        let locked = !model.focus.canInterrupt
        Form {
            if locked { Section { Label("You can change this when your focus session ends.", systemImage: "lock.fill") } }
            Section {
                Toggle("Block apps during focus", isOn: $settings.prefs.blocksApps)
                if settings.prefs.blocksApps {
                    ForEach(settings.prefs.blockedApps) { app in
                        HStack {
                            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: app.id) { Image(nsImage: NSWorkspace.shared.icon(forFile: url.path(percentEncoded: false))).resizable().frame(width: 20, height: 20) }
                            Text(app.name)
                            Spacer()
                            remove("Remove \(app.name)") { settings.prefs.blockedApps.removeAll { $0.id == app.id } }
                        }
                    }
                    Button("Add Apps…", action: addApps)
                    Picker("When a blocked app opens", selection: $settings.prefs.quitsBlockedApps) {
                        Text("Hide it").tag(false)
                        Text("Quit it").tag(true)
                    }
                }
            } footer: { if settings.prefs.blocksApps { Text("Apps that were open when focus began come back when it ends.") } }

            Section {
                Toggle("Block websites during focus", isOn: $settings.prefs.blocksSites)
                if settings.prefs.blocksSites {
                    Picker("Block", selection: $settings.prefs.siteMode) {
                        Text("Only these sites").tag(Preferences.ListMode.block)
                        Text("Everything except these sites").tag(Preferences.ListMode.allow)
                    }
                    let list = settings.prefs.siteMode == .block ? $settings.prefs.blockedSites : $settings.prefs.allowedSites
                    ForEach(list.wrappedValue, id: \.self) { site in
                        HStack {
                            Text(site)
                            Spacer()
                            remove("Remove \(site)") { list.wrappedValue.removeAll { $0 == site } }
                        }
                    }
                    HStack {
                        TextField("Add a site", text: $newSite, prompt: Text("example.com")).labelsHidden().onSubmit { add(to: list) }
                        Button("Add") { add(to: list) }.disabled(SiteRules.normalise(newSite) == nil)
                    }
                    if settings.prefs.siteMode == .block, !Self.common.allSatisfy(settings.prefs.blockedSites.contains) {
                        Button("Add Common Distractions") { settings.prefs.blockedSites += Self.common.filter { !settings.prefs.blockedSites.contains($0) } }
                    }
                }
            } footer: { if settings.prefs.blocksSites { Text("“reddit.com” covers the whole site. “reddit.com/r/all” covers only that part.") } }

            if settings.prefs.blocksSites {
                Section {
                    ForEach(installed, id: \.self) { browser in
                        LabeledContent(browser.name) {
                            switch permissions[browser] {
                            case .allowed: Label("Ready", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                            case .denied: Button("Allow in System Settings…") { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation")!) }
                            case .notAsked: Button("Allow…") { ask(browser) }
                            case .notRunning: Text("Open \(browser.name) to set it up").foregroundStyle(.secondary)
                            case nil: ProgressView().controlSize(.small)
                            }
                        }
                    }
                } header: { Text("Browsers") } footer: { Text("macOS asks once for each browser. Stint only reads the address of the tab in front, only during focus, and keeps none of them. Firefox can't be controlled this way.") }
            }
        }
        .disabled(locked)
        .task(id: settings.prefs.blocksSites) { await check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
    }

    private var installed: [Browser] { Browser.known.filter { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0.id) != nil } }

    private func remove(_ name: String, action: @escaping () -> Void) -> some View {
        Button(name, systemImage: "minus.circle", action: action).labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(.secondary)
    }

    private func add(to list: Binding<[String]>) {
        guard let site = SiteRules.normalise(newSite) else { return }
        if !list.wrappedValue.contains(site) { list.wrappedValue.append(site) }
        newSite = ""
    }

    private func addApps() {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(filePath: "/Applications")
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = true
        panel.prompt = "Block"
        guard panel.runModal() == .OK else { return }
        for url in panel.urls {
            guard let id = Bundle(url: url)?.bundleIdentifier, !Blocker.neverBlocked.contains(id), !model.settings.prefs.blockedApps.contains(where: { $0.id == id }) else { continue }
            model.settings.prefs.blockedApps.append(BlockedApp(id: id, name: FileManager.default.displayName(atPath: url.path(percentEncoded: false)).replacing(".app", with: "")))
        }
    }

    private func check() async {
        guard model.settings.prefs.blocksSites else { return }
        for browser in installed { permissions[browser] = await Self.permission(browser, asking: false) }
    }

    private func ask(_ browser: Browser) {
        permissions[browser] = nil
        Task { permissions[browser] = await Self.permission(browser, asking: true) }
    }

    /// Waits for the answer to macOS's own question, so it must stay off the main thread.
    @concurrent private static func permission(_ browser: Browser, asking: Bool) async -> Browser.Permission { browser.permission(asking: asking) }
}
