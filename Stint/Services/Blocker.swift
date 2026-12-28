import AppKit
import Synchronization

/// Keeps the listed apps and sites closed while the focus timer is counting. Apps are caught by the
/// system's own "app came to the front" message. Sites are checked only while a browser is in front.
final class Blocker {
    private let focus: FocusController
    private let settings: SettingsStore
    let notice = BlockNotice()

    private var isOn = false
    private var observers: [any NSObjectProtocol] = []
    private var poll: (any DispatchSourceTimer)?
    private let queue = DispatchQueue(label: "app.stint.browser", qos: .utility)
    /// The end shown on the "blocked" page. Read on the browser queue, and moves when time is added.
    private let end = EndTime()

    private final class EndTime: Sendable { let date = Mutex<Date?>(nil) }

    /// What was put away and has to come back. Kept on disk, so not even a crash leaves an app hidden or a tab blocked.
    private struct PutAway: Codable, Equatable {
        /// Bundle identifiers.
        var hidden: Set<String> = []
        /// Where each app that was quit can be opened again.
        var quit: [String: URL] = [:]
        /// Browsers with tabs that were sent to the "blocked" page.
        var browsers: Set<String> = []
        var date = Date.now
    }

    private var away: PutAway { didSet { if away != oldValue { settings.defaults.set(try? JSONEncoder().encode(away), forKey: Self.key) } } }
    private static let key = "putAway"

    /// Blocking these would lock the user out of their own Mac.
    static let neverBlocked: Set<String> = ["com.apple.finder", "com.apple.dock", "com.apple.systempreferences", "com.apple.loginwindow", "app.stint.mac"]

    init(focus: FocusController, settings: SettingsStore) {
        self.focus = focus
        self.settings = settings
        away = settings.defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode(PutAway.self, from: $0) } ?? PutAway()
        if away.date < max(Machine.bootTime(), .now - 86_400) {      // too long ago to matter, and a restart shows every app anyway
            away.hidden = []
            away.quit = [:]
        }
        focus.observe { [weak self] event in
            self?.end.date.withLock { $0 = focus.engine.status == .running ? focus.engine.endsAt : nil }      // past the end, only the user knows
            if event != .adjusted { self?.update() }
        }
        settings.onChange { [weak self] old, new in
            let same = old.blocksApps == new.blocksApps && old.blockedApps == new.blockedApps && old.quitsBlockedApps == new.quitsBlockedApps
                && old.blocksSites == new.blocksSites && old.siteMode == new.siteMode && old.blockedSites == new.blockedSites && old.allowedSites == new.allowedSites
            if !same { self?.update(restart: true) }
        }
    }

    private func update(restart: Bool = false) {
        let prefs = settings.prefs, engine = focus.engine
        // In commitment mode a pause opens nothing up, or locking the screen would be the way out.
        let counting = engine.phase == .focus && (engine.status == .running || engine.status == .overtime || engine.status == .paused && !focus.canInterrupt)
        let wanted = counting && (prefs.blocksApps || prefs.blocksSites)
        guard wanted != isOn || wanted && restart else { return }
        isOn = wanted
        stopPolling()
        watch()
        if wanted {
            away.date = .now
            for app in NSWorkspace.shared.runningApplications { close(app, atStart: true) }
            look(at: NSWorkspace.shared.frontmostApplication, atStart: true)
        } else {
            notice.hide()
        }
        // A moment later, because the next session may begin right away, and then things stay put away.
        Task { [weak self] in self?.putBack() }
    }

    /// Listens for apps coming to the front, while there is a reason to.
    private func watch() {
        let center = NSWorkspace.shared.notificationCenter
        if isOn || !away.browsers.isEmpty {
            guard observers.isEmpty else { return }
            observers = [NSWorkspace.didActivateApplicationNotification, NSWorkspace.didLaunchApplicationNotification].map { name in
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    MainActor.assumeIsolated { self?.look(at: app, atStart: false) }
                }
            }
        } else {
            for observer in observers { center.removeObserver(observer) }
            observers = []
        }
    }

    private func look(at app: NSRunningApplication?, atStart: Bool) {
        guard let app else { return }
        let browser = Browser.with(app.bundleIdentifier)
        guard isOn else {
            if let browser, away.browsers.contains(browser.id) { putBackTabs(of: browser) }
            return
        }
        if close(app, atStart: atStart) {
            if !atStart { notice.show(app.localizedName ?? "This app", until: end.date.withLock { $0 }) }
        } else if app.isActive, settings.prefs.blocksSites, let browser {
            startPolling(browser)
        } else if app.isActive {
            stopPolling()
        }
    }

    // MARK: Apps

    private func isBlocked(_ id: String) -> Bool {
        isOn && settings.prefs.blocksApps && !Self.neverBlocked.contains(id) && settings.prefs.blockedApps.contains { $0.id == id }
    }

    @discardableResult
    private func close(_ app: NSRunningApplication, atStart: Bool) -> Bool {
        guard let id = app.bundleIdentifier, isBlocked(id) else { return false }
        if settings.prefs.quitsBlockedApps {
            if atStart, let url = app.bundleURL { away.quit[id] = url }
            app.terminate()       // asks politely, so unsaved work still gets its save dialog
        } else {
            if atStart, !app.isHidden, app.activationPolicy == .regular { away.hidden.insert(id) }
            app.hide()
        }
        return true
    }

    /// Puts things back the way they were, except what is still blocked. Also called at launch, for whatever a crash left behind.
    func putBack() {
        for id in away.hidden where !isBlocked(id) {
            away.hidden.remove(id)
            for app in NSRunningApplication.runningApplications(withBundleIdentifier: id) { app.unhide() }
        }
        for (id, url) in away.quit where !isBlocked(id) {
            away.quit[id] = nil
            let quietly = NSWorkspace.OpenConfiguration()
            quietly.activates = false
            NSWorkspace.shared.openApplication(at: url, configuration: quietly)
        }
        for browser in away.browsers.compactMap(Browser.with) { putBackTabs(of: browser) }
        watch()
    }

    // MARK: Sites

    private var rules: SiteRules {
        let prefs = settings.prefs
        return SiteRules(mode: prefs.siteMode, rules: prefs.siteMode == .block ? prefs.blockedSites : prefs.allowedSites)
    }

    func startPolling(_ browser: Browser) {
        stopPolling()
        let title = focus.title, end = end, rules = rules
        let timer = DispatchSource.makeTimerSource(queue: queue)
        // Every 2 seconds, loosely, so the system can group it with other work.
        timer.schedule(deadline: .now(), repeating: 2, leeway: .milliseconds(700))
        // Must say @Sendable: without it Swift takes this for main-thread code and stops the app when it runs here.
        timer.setEventHandler { @Sendable [weak self] in
            guard let address = try? browser.frontAddress(), rules.blocks(address) else { return }
            let page = BlockedPage(title: title, until: end.date.withLock { $0 })
            try? browser.openInFrontTab(page.address(for: address))
            Task { @MainActor in self?.didRedirect(browser) }
        }
        timer.resume()
        poll = timer
    }

    private func stopPolling() {
        poll?.cancel()
        poll = nil
    }

    private func didRedirect(_ browser: Browser) {
        away.browsers.insert(browser.id)
        if !isOn { putBackTabs(of: browser) }      // focus ended while the tab was changing
    }

    /// Sends tabs back to where they were. If the browser is busy or closed, they get another try the
    /// next time it comes to the front.
    private func putBackTabs(of browser: Browser) {
        let stillBlocked = isOn && settings.prefs.blocksSites ? rules : nil
        queue.async { [weak self] in
            var isDone = true
            do {
                let tabs = try browser.allTabs()
                if tabs.isEmpty { isDone = false }      // just opened, or no window yet
                for tab in tabs {
                    guard let original = BlockedPage.original(of: tab.address) else { continue }
                    // Tabs are found by their place, and places change. Look again right before touching one.
                    guard stillBlocked?.blocks(original) != true, try browser.address(window: tab.window, tab: tab.tab) == tab.address else {
                        isDone = false
                        continue
                    }
                    try browser.open(original, window: tab.window, tab: tab.tab)
                }
            } catch { isDone = (error as NSError).code == errAEEventNotPermitted }      // without permission, trying again is no use
            Task { @MainActor [isDone] in
                guard let self, isDone else { return }
                self.away.browsers.remove(browser.id)
                self.watch()
            }
        }
    }
}

/// The page shown in place of a blocked site. It carries the original address, so the tab can go back.
nonisolated struct BlockedPage: Sendable {
    var title: String
    var until: Date?

    private static let file = Bundle.main.url(forResource: "Blocked", withExtension: "html")

    func address(for original: String) -> String {
        guard let file = Self.file, var parts = URLComponents(url: file, resolvingAgainstBaseURL: false) else { return "about:blank" }
        parts.queryItems = [
            URLQueryItem(name: "site", value: URL(string: original)?.host() ?? "This site"),
            URLQueryItem(name: "until", value: until?.formatted(date: .omitted, time: .shortened)),
            URLQueryItem(name: "title", value: title),
            URLQueryItem(name: "from", value: original),
            URLQueryItem(name: "ends", value: until.map { String(Int($0.timeIntervalSince1970)) }),
        ]
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")      // a web page reads a plain + as a space
        return parts.string ?? "about:blank"
    }

    static func original(of address: String) -> String? {
        guard let file, let parts = URLComponents(string: address), parts.scheme == "file", parts.path == file.path(percentEncoded: false),
              let from = parts.queryItems?.first(where: { $0.name == "from" })?.value,
              let scheme = URL(string: from)?.scheme, scheme == "http" || scheme == "https" else { return nil }
        return from
    }
}
