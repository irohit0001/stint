#if DEBUG
import AppIntents
import AppKit
import AVFAudio
import Carbon.HIToolbox

/// Debug builds only. Launched with `-dataDirectory <temp> -checks <file>`, Stint tries the parts that need a
/// running app, writes what it found and quits. The timer's own rules are covered by the unit tests.
enum Checks {
    private static var lines: [String] = []
    private static var model: AppModel { .shared }

    private static func check(_ name: String, _ passed: Bool, _ detail: @autoclosure () -> Any = "") {
        lines.append(passed ? "ok    \(name)" : "FAIL  \(name)   \(detail())")
    }

    private static func refuses(_ name: String, _ work: () async throws -> Void) async {
        do { try await work(); check(name, false, "it was allowed") } catch { check(name, error is IntentProblem, error) }
    }

    /// Opens the panel or a page and leaves it open, to measure what that costs.
    static func hold(_ what: String) {
        if what == "closed" {
            model.windows.showMain(.statistics)
            model.windows.showSettings()
            Task {
                try? await Task.sleep(for: .seconds(3))
                model.windows.windowsForSnapshots.main?.close()
                model.windows.windowsForSnapshots.settings?.close()
            }
            return
        }
        if what == "used" {
            // An hour of looking around: every page and setting, a few times over, then everything closed.
            Task {
                func pause() async { try? await Task.sleep(for: .milliseconds(350)) }
                for _ in 0..<(UserDefaults.standard.integer(forKey: "rounds") == 0 ? 3 : UserDefaults.standard.integer(forKey: "rounds")) {
                    for page in Page.allCases { model.windows.showMain(page); await pause() }
                    for span in Statistics.Span.allCases { model.windows.navigation.span = span; await pause() }
                    for tab in SettingsTab.allCases { model.windows.showSettings(tab); await pause() }
                    model.statusItem.togglePanel(); await pause()
                    model.statusItem.togglePanel(); await pause()
                    model.windows.windowsForSnapshots.main?.close()
                    model.windows.windowsForSnapshots.settings?.close()
                    await pause()
                }
                NSLog("all closed")
            }
            return
        }
        if what == "bar" {
            // Only the menu bar item, a different category with every number.
            model.focus.pick(model.history.categories.dropFirst(UserDefaults.standard.integer(forKey: "category")).first?.id)
            model.focus.start(.focus)
            if UserDefaults.standard.bool(forKey: "open") { model.statusItem.pretend(isOpen: true) }
            // Says where it is, for a photo.
            Task {
                guard let button = model.statusItem.button else { return }
                while !Task.isCancelled {
                    if let window = button.window, let screen = NSScreen.screens.first?.frame { NSLog("item at %.0f %.0f %.0f %.0f image %.0f", window.frame.minX, screen.maxY - window.frame.maxY, window.frame.width, window.frame.height, button.image?.size.width ?? 0) }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            return
        }
        if ["popup", "pill", "ringing"].contains(what) {
            Paths.clockOffset = -(model.settings.prefs.preset.duration(of: .focus) + (what == "ringing" ? 1 : 100))
            model.focus.start(.focus)
            Paths.clockOffset = 0
            model.focus.systemDidWake()
            if what == "pill" { model.focus.keepGoing() }
            return
        }
        if what == "panel" { model.statusItem.togglePanel() } else { model.windows.showMain(Page(rawValue: what)) }
        guard UserDefaults.standard.bool(forKey: "visible"), let screen = NSScreen.main?.visibleFrame, let window = model.windows.windowsForSnapshots.main else { return }
        window.setFrameOrigin(NSPoint(x: screen.maxX - window.frame.width, y: screen.minY))
        guard UserDefaults.standard.bool(forKey: "cover") else { return }
        let lid = NSWindow(contentRect: window.frame.insetBy(dx: -4, dy: -4), styleMask: .borderless, backing: .buffered, defer: false)
        lid.backgroundColor = .windowBackgroundColor
        lid.level = .floating
        lid.ignoresMouseEvents = true
        lid.orderFrontRegardless()
        cover = lid
        Task { for _ in 0..<4 { try? await Task.sleep(for: .seconds(1)); NSLog("in sight: %@", "\(model.windows.navigation.isInSight)") } }
    }

    private static var cover: NSWindow?

    /// Lets the timer run by itself for a few minutes at real speed and notes when things happen.
    static func soak(writingTo file: URL) {
        let began = Date.now
        func note(_ text: String) {
            lines.append("\(Date.now.timeIntervalSince(began).formatted(.number.precision(.fractionLength(3))))  \(text)")
            try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
        }
        model.settings.prefs.presets = [Preset(name: "Soak", focusMinutes: 1, shortBreakMinutes: 1, longBreakMinutes: 1, sessionsPerCycle: 2)]
        model.settings.prefs.presetID = model.settings.prefs.presets[0].id
        let waits = UserDefaults.standard.bool(forKey: "waits")
        model.settings.prefs.startsBreaks = !waits
        model.settings.prefs.startsFocus = !waits
        model.settings.prefs.overtimeReminder = 2
        model.focus.observe { event in
            let late = model.focus.engine.endsAt.map { "  ends \($0.timeIntervalSince(began).formatted(.number.precision(.fractionLength(3))))" } ?? ""
            note("\(event)".prefix(60) + late)
        }
        model.focus.start()
        if waits {
            // The way it runs out of the box: nobody answers, then "Keep Going", then the break.
            Task {
                var last = ""
                for second in 0..<1500 {
                    let state = "    ringing \(model.alerts.ringer.isRinging), sound \(model.alerts.ringer.player?.isPlaying == true), card \(model.alerts.card.map { "\($0)" } ?? "none"), Mac kept awake \(model.alerts.awake != nil)"
                    if state != last { note(state) }
                    last = state
                    if second == 950 { model.focus.keepGoing() }
                    if second == 1000 { model.focus.skip() }
                    try? await Task.sleep(for: .milliseconds(200))
                }
                model.focus.stop()
                for session in model.history.sessions(focusOnly: false).reversed() { note("saved \(session.phase) active \(session.active.formatted(.number.precision(.fractionLength(2)))) planned \(session.planned) completed \(session.completed)") }
                note("done")
                exit(0)
            }
            return
        }
        Task {
            try? await Task.sleep(for: .seconds(245))
            model.focus.discard()
            for session in model.history.sessions(focusOnly: false).reversed() { note("saved \(session.phase) active \(session.active.formatted(.number.precision(.fractionLength(2)))) completed \(session.completed)") }
            note("done")
            exit(0)
        }
    }

    static func run(writingTo file: URL) {
        Task {
            // In parts that don't need each other, so that they can run side by side.
            let part = UserDefaults.standard.string(forKey: "part")
            do {
                if part == nil || part == "system" {
                    try await intents()
                    links()
                    try await scripts()
                    try await sync()
                    hotKeys()
                    midnight()
                    await sound()
                    tones()
                    places()
                    try await slack()
                    check("The screen isn't locked", !Machine.isLocked)
                    await doNotDisturb()
                }
                if part == nil || part == "blocking" {
                    try await appBlocking()
                    await browserEvents()
                    try await siteBlocking()
                }
                if part == "log" { try await dayLog() }
                if part == "keyboard" { try await keyboard() }
                if part == nil || part == "windows" {
                    try await panel()
                    try await popup()
                    try await openEnded()
                    try await mouse()
                    try await dayLog()
                    try await card()
                    try await keyboard()
                    try await note()
                }
            } catch { check("ran to the end", false, error) }
            try? lines.joined(separator: "\n").write(to: file, atomically: true, encoding: .utf8)
            exit(0)
        }
    }

    // MARK: Shortcuts, widgets and links

    private static func intents() async throws {
        let focus = model.focus, work = model.history.categories[0]
        let start = StartFocus()
        (start.minutes, start.name, start.category) = (30, "Report", CategoryEntity(id: work.id, name: work.name))
        _ = try await start.perform()
        check("Start Focus uses its minutes, title and category", focus.engine.planned == 1800 && focus.title == "Report" && focus.categoryID == work.id, focus.engine)
        _ = try await PauseTimer().perform()
        check("Pause Timer", focus.engine.status == .paused, focus.engine)
        _ = try await ResumeTimer().perform()
        check("Resume Timer", focus.engine.status == .running, focus.engine)
        await refuses("Resume Timer says no while running") { _ = try await ResumeTimer().perform() }
        let add = AddTime(); add.minutes = 10
        _ = try await add.perform()
        check("Add Time", abs(focus.engine.remaining(at: .now) - 2400) < 2, focus.engine.remaining(at: .now))
        let state = try await GetTimer().perform().value
        check("Get Timer", state?.phase == "Focus" && state?.minutesLeft == 40 && state?.category == "Work" && state?.title == "Report", state as Any)
        let rest = StartBreak(); rest.minutes = 7
        _ = try await rest.perform()
        check("Start Break", focus.engine.phase == .shortBreak && focus.engine.planned == 420, focus.engine)
        _ = try await StopTimer().perform()
        check("Stop Timer", focus.engine.status == .idle, focus.engine)
        await refuses("Stop Timer says no while idle") { _ = try await StopTimer().perform() }

        let log = LogSession()
        (log.name, log.minutes, log.category) = ("Reading", 45, CategoryEntity(id: work.id, name: work.name))
        _ = try await log.perform()
        check("Log Focus Session", model.history.sessions().first?.title == "Reading", model.history.sessions())
        let time = GetFocusTime(); time.period = .allTime
        let minutes = try await time.perform().value
        check("Get Focus Time", minutes == 45, minutes as Any)

        model.settings.prefs.commitment = true
        focus.start(.focus)
        await refuses("Commitment mode holds against Pause") { _ = try await PauseTimer().perform() }
        await refuses("Commitment mode holds against Start Break") { _ = try await StartBreak().perform() }
        AppLink.perform(.toggle)
        check("Commitment mode holds against the widget", focus.engine.status == .running, focus.engine)
        model.settings.prefs.commitment = false
        AppLink.perform(.setRunning(false))
        check("Control Center turns it off", focus.engine.status == .paused, focus.engine)
        AppLink.perform(.setRunning(true))
        check("Control Center turns it on", focus.engine.status == .running, focus.engine)
        AppLink.perform(.skip)
        check("The widget skips to a break", focus.engine.phase == .shortBreak && focus.engine.status == .running, focus.engine)
        focus.discard()

        focus.pick(nil)
        let usual = model.settings.prefs.presetID
        let filter = FocusFilter()
        filter.durations = DurationsEntity(id: model.settings.prefs.presets[1].id, name: "", summary: "")
        filter.category = CategoryEntity(id: work.id, name: "")
        _ = try await filter.perform()
        check("Focus filter applies", model.settings.prefs.presetID == model.settings.prefs.presets[1].id && focus.categoryID == work.id && focus.engine.planned == 3000, focus.engine)
        _ = try await FocusFilter().perform()
        check("Focus filter goes back", model.settings.prefs.presetID == usual && focus.categoryID == nil && focus.engine.planned == 1500, focus.engine)
    }

    private static func links() {
        let focus = model.focus
        model.open(URL(string: "stint://start?minutes=50&title=Write%20it&category=study")!)
        check("stint://start", focus.engine.planned == 3000 && focus.title == "Write it" && model.history.category(focus.categoryID)?.name == "Study", focus.engine)
        model.open(URL(string: "stint://extend?minutes=99999")!)
        check("stint://extend keeps to its limit", focus.engine.remaining(at: .now) <= 180 * 60 + 1, focus.engine.remaining(at: .now))
        model.open(URL(string: "stint://break?minutes=20")!)
        check("stint://break", focus.engine.phase == .longBreak && focus.engine.planned == 1200, focus.engine)
        model.open(URL(string: "stint://start?minutes=-5")!)
        check("stint://start with nonsense minutes", focus.engine.planned == 60, focus.engine)
        model.open(URL(string: "stint://start?minutes=999999999999999999")!)
        check("stint://start with far too many minutes", focus.engine.planned == 180 * 60, focus.engine)
        model.open(URL(string: "stint://stop")!)
        check("stint://stop", focus.engine.status == .idle, focus.engine)
        focus.pick(nil)
        focus.title = ""
    }

    // MARK: Scripts and sync

    private static func scripts() async throws {
        let folder = HookRunner.scriptsFolder, output = Paths.support.appending(path: "script-output.txt")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try "#!/bin/zsh\necho \"$1|$2|$3\" > '\(output.path(percentEncoded: false))'\n".write(to: folder.appending(path: "focus-start.sh"), atomically: true, encoding: .utf8)
        var noticed = false
        withObservationTracking { _ = model.hookProblem } onChange: { MainActor.assumeIsolated { noticed = true } }
        try "exit 3\n".write(to: folder.appending(path: "stop.sh"), atomically: true, encoding: .utf8)
        model.settings.prefs.runsScripts = true
        model.focus.start(.focus, minutes: 12, title: "It's \"quoted\" $HOME")
        try await Task.sleep(for: .milliseconds(700))
        let text = try? String(contentsOf: output, encoding: .utf8)
        check("Scripts run and get the title as plain text", text == "It's \"quoted\" $HOME||12\n", text as Any)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(700))
        check("A failing script is reported", model.hookProblem?.contains("stop.sh") == true && noticed, model.hookProblem as Any)

        // Leaving past the end is a pause to a script too.
        for name in ["pause", "resume"] { try "echo \(name) >> '\(output.path(percentEncoded: false))'\n".write(to: folder.appending(path: "\(name).sh"), atomically: true, encoding: .utf8) }
        Paths.clockOffset = -(model.settings.prefs.preset.duration(of: .focus) + 5)
        model.focus.start(.focus)
        Paths.clockOffset = 0
        model.focus.systemDidWake()
        try await Task.sleep(for: .milliseconds(500))
        try "".write(to: output, atomically: true, encoding: .utf8)
        model.focus.systemWillSleep()
        try await Task.sleep(for: .milliseconds(500))
        model.focus.systemDidWake()
        try await Task.sleep(for: .milliseconds(500))
        let told = try? String(contentsOf: output, encoding: .utf8)
        check("Scripts hear about leaving and coming back past the end", told == "pause\nresume\n", told as Any)
        model.focus.discard()
        model.settings.prefs.runsScripts = false
        model.focus.title = ""
    }

    /// What Slack would be told, and when.
    private static func slack() async throws {
        let focus = model.focus
        var told: [String] = []
        model.slack.pretend { request in
            let fields = URLComponents(string: "?" + String(decoding: request.httpBody ?? Data(), as: UTF8.self))?.queryItems ?? []
            switch request.url?.lastPathComponent {
            case "users.profile.set":
                let profile = (try? JSONSerialization.jsonObject(with: Data((fields.first?.value ?? "").utf8))) as? [String: Any]
                let end = profile?["status_expiration"] as? Double ?? -1
                told.append(end == 0 ? "clear" : "until \(Int((Date(timeIntervalSince1970: end).timeIntervalSinceNow / 60).rounded()))")
            case "dnd.setSnooze": told.append("quiet \(fields.first?.value ?? "")")
            case "dnd.endSnooze": told.append("loud")
            default: told.append(request.url?.lastPathComponent ?? "?")
            }
        }
        /// What was sent since the last time.
        func since(_ seconds: Double) async throws -> [String] {
            try await Task.sleep(for: .seconds(seconds))
            defer { told = [] }
            return told
        }
        model.settings.prefs.slackEnabled = true
        focus.start(.focus)
        var said = try await since(0.2)
        check("Slack gets a status and quiet for the session", said == ["until 25", "quiet 25"], said)
        focus.title = "Something else"
        said = try await since(2.3)
        check("A new title is no news to Slack", said.isEmpty, said)
        for minutes in 26...45 { focus.setRemaining(Double(minutes) * 60) }
        said = try await since(2.3)
        check("Added time reaches Slack once", said == ["until 45", "quiet 45"], said)
        focus.pause()
        said = try await since(0.2)
        check("A pause clears it", said == ["clear", "loud"], said)
        focus.discard()
        Paths.clockOffset = -(model.settings.prefs.preset.duration(of: .focus) + 5)
        focus.start(.focus)
        Paths.clockOffset = 0
        focus.systemDidWake()
        said = try await since(0.2)
        check("Past the end it stays for up to an hour", said.suffix(2) == ["until 60", "quiet 60"], said)
        focus.systemWillSleep()
        said = try await since(0.2)
        check("Leaving clears it", said == ["clear", "loud"], said)
        focus.systemDidWake()
        said = try await since(0.2)
        check("and coming back sets it again", said == ["until 60", "quiet 60"], said)
        focus.stop()
        said = try await since(0.2)
        check("Stopping clears it", said == ["clear", "loud"], said)
        focus.start()
        focus.stop()
        said = try await since(0.2)
        check("Breaks are none of Slack's business", said.isEmpty, said)
        model.settings.prefs.slackEnabled = false
        model.slack.pretend(nil)
        focus.title = ""
    }

    private static func sync() async throws {
        let folder = Paths.support.appending(path: "Shared Folder")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // What another Mac would have left there, with its last line cut short.
        let now = Date.now
        let other = Session(phase: .focus, title: "From the other Mac", start: now - 7200, end: now - 5700, active: 1500, planned: 1500, completed: true, updated: now, device: "other")
        try (SyncFolder.line(SyncRecord(session: other))! + Data("{\"session\":{\"_0\":{\"id\"".utf8)).write(to: folder.appending(path: "other.stint"))
        model.sync.choose(folder)
        try await Task.sleep(for: .milliseconds(700))
        check("Sync reads the other Mac's sessions", model.history.session(other.id)?.title == other.title, model.sync.problem as Any)
        let own = folder.appending(path: "\(model.history.device).stint")
        let before = SyncFolder.parse(try Data(contentsOf: own)).count
        model.history.save(Session(phase: .focus, title: "Here", start: now - 600, end: now, active: 600, planned: 600, completed: true, updated: now, device: model.history.device))
        try await Task.sleep(for: .milliseconds(500))
        let after = SyncFolder.parse(try Data(contentsOf: own))
        check("Sync adds one line per new session", after.count == before + 1, (before, after.count))
        check("Sync leaves the other Mac's file alone", SyncFolder.parse(try Data(contentsOf: folder.appending(path: "other.stint"))).count == 1)

        func save(_ title: String) { model.history.save(Session(phase: .focus, title: title, start: now - 300, end: now, active: 300, planned: 300, completed: true, updated: now, device: model.history.device)) }
        func isComplete() -> Bool { (try? Data(contentsOf: own)).map { Set(SyncFolder.parse($0).compactMap(\.session?.id)) } == Set(model.history.allRecords().compactMap(\.session?.id)) }
        try FileManager.default.moveItem(at: own, to: Paths.support.appending(path: "gone.stint"))
        save("After the file was deleted")
        try await Task.sleep(for: .milliseconds(500))
        check("Sync writes everything again if its file is gone", isComplete() && model.sync.problem == nil, model.sync.problem as Any)
        let away = Paths.support.appending(path: "Folder Out Of Reach")
        try FileManager.default.moveItem(at: folder, to: away)
        save("While the folder was out of reach")
        try await Task.sleep(for: .milliseconds(500))
        check("Sync says so when the folder is out of reach", model.sync.problem != nil)
        try FileManager.default.moveItem(at: away, to: folder)
        model.sync.pull()
        try await Task.sleep(for: .milliseconds(500))
        check("and catches up afterwards", isComplete() && model.sync.problem == nil, model.sync.problem as Any)
        model.sync.choose(nil)

        let id = AppModel.deviceID(in: Paths.defaults)
        check("This Mac keeps its id", id == model.history.device && AppModel.deviceID(in: Paths.defaults) == id, id)
        Paths.defaults.set("another Mac", forKey: "hardware")
        check("Settings copied to another Mac get a new one", AppModel.deviceID(in: Paths.defaults) != id)
        Paths.defaults.set(id, forKey: "device")
    }

    // MARK: Blocking

    /// Uses a dummy app made for this check, never one of the user's.
    private static func appBlocking() async throws {
        guard let path = UserDefaults.standard.string(forKey: "victim") else { return check("App blocking", false, "no dummy app given") }
        let id = "app.stint.dummy"
        func victim() -> NSRunningApplication? { NSRunningApplication.runningApplications(withBundleIdentifier: id).first { !$0.isTerminated } }
        let quietly = NSWorkspace.OpenConfiguration()
        quietly.activates = false
        _ = try await NSWorkspace.shared.openApplication(at: URL(filePath: path), configuration: quietly)
        try await Task.sleep(for: .milliseconds(900))
        check("The dummy app is showing", victim()?.isHidden == false, victim() as Any)
        model.settings.prefs.blockedApps = [BlockedApp(id: id, name: "Dummy")]
        model.settings.prefs.blocksApps = true
        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(700))
        check("Focus hides a blocked app", victim()?.isHidden == true)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(700))
        check("It comes back afterwards", victim()?.isHidden == false)
        model.settings.prefs.quitsBlockedApps = true
        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(1200))
        check("Or is quit, if set that way", victim() == nil)
        model.settings.prefs.blockedApps.append(BlockedApp(id: "app.stint.nothing", name: "Nothing"))
        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(600))
        check("It stays closed when a setting changes or a new session begins", victim() == nil)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(1500))
        check("And opened again afterwards", victim() != nil)

        model.settings.prefs.quitsBlockedApps = false
        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(500))
        model.settings.prefs.blockedApps.removeLast()
        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(500))
        check("Hidden apps stay hidden when a new session begins", victim()?.isHidden == true)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(700))
        check("and still come back", victim()?.isHidden == false)

        model.focus.start(.focus)
        try await Task.sleep(for: .milliseconds(500))
        model.settings.prefs.blockedApps = []
        try await Task.sleep(for: .milliseconds(700))
        check("Taking an app off the list brings it back at once", victim()?.isHidden == false)
        model.settings.prefs.blockedApps = [BlockedApp(id: id, name: "Dummy")]
        try await Task.sleep(for: .milliseconds(500))
        model.settings.prefs.commitment = true
        model.focus.systemWillSleep()
        try await Task.sleep(for: .milliseconds(500))
        check("Locking the screen is no way out of commitment mode", model.focus.engine.status == .paused && victim()?.isHidden == true, model.focus.engine.status)
        model.focus.systemDidWake()

        // What a relaunch does after a crash: another blocker, with only what was saved to go by.
        let quiet = FocusController(settings: model.settings, history: model.history, environment: .init(wake: { _, _ in }))
        Blocker(focus: quiet, settings: model.settings).putBack()
        try await Task.sleep(for: .milliseconds(700))
        check("After a crash, hidden apps come back at the next launch", victim()?.isHidden == false)
        model.settings.prefs.commitment = false
        model.focus.discard()
        victim()?.terminate()
        model.settings.prefs.blocksApps = false
    }

    /// Sends the browser messages to Stint itself, which needs no permission, and looks at what arrives.
    private static func browserEvents() async {
        final class Pretender: NSObject {
            var asked: [String] = []
            var opened: [String] = []
            @objc func get(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
                asked.append(event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.description ?? "")
                let answer: NSAppleEventDescriptor
                if asked.last!.contains("'abso'") || asked.last!.contains("all ") {
                    answer = .list()
                    for (index, tabs) in [["https://a.example", "https://b.example"], ["https://c.example"]].enumerated() {
                        let window = NSAppleEventDescriptor.list()
                        for (place, tab) in tabs.enumerated() { window.insert(.init(string: tab), at: place + 1) }
                        answer.insert(window, at: index + 1)
                    }
                } else { answer = .init(string: "https://videos.example/watch") }
                reply.setParam(answer, forKeyword: AEKeyword(keyDirectObject))
            }
            @objc func set(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
                opened.append((event.paramDescriptor(forKeyword: AEKeyword(keyAEData))?.stringValue ?? "") + " " + (event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.description ?? ""))
            }
        }
        let pretender = Pretender(), manager = NSAppleEventManager.shared()
        manager.setEventHandler(pretender, andSelector: #selector(Pretender.get), forEventClass: AEEventClass(kAECoreSuite), andEventID: AEEventID(kAEGetData))
        manager.setEventHandler(pretender, andSelector: #selector(Pretender.set), forEventClass: AEEventClass(kAECoreSuite), andEventID: AEEventID(kAESetData))
        for family in [Browser.Family.safari, .chromium] {
            let browser = Browser(id: Bundle.main.bundleIdentifier!, name: "Stint", family: family)
            let results = await Task.detached { () -> (String?, Int, String) in
                do {
                    let front = try browser.frontAddress()
                    let tabs = try browser.allTabs()
                    try browser.openInFrontTab("https://blocked.example")
                    try browser.open("https://back.example", window: 2, tab: 1)
                    return (front ?? "nil", tabs.count, "")
                } catch { return (nil, 0, "\(error)") }
            }.value
            check("Browser messages, \(family)", results.0 == "https://videos.example/watch" && results.1 == 3 && pretender.opened.count == 2, results)
            lines += (pretender.asked + pretender.opened).map { "      \($0)" }
            pretender.asked = []
            pretender.opened = []
        }
        let page = BlockedPage(title: "C++ & <b>", until: .now).address(for: "https://videos.example/watch?v=1&t=2+3#x")
        check("The blocked page remembers where it came from", BlockedPage.original(of: page) == "https://videos.example/watch?v=1&t=2+3#x" && page.contains("title=C%2B%2B"), page)
        check("The blocked page only sends people back to the web", BlockedPage.original(of: page.replacing("https", with: "javascript")) == nil)
    }

    /// The whole path, with Stint playing a browser that has one tab open.
    private static func siteBlocking() async throws {
        final class OneTab: NSObject {
            var address = "https://videos.example/watch?v=1&t=2"
            var isBusy = false
            @objc func get(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
                if isBusy { return reply.setParam(.init(int32: -1712), forKeyword: AEKeyword(keyErrorNumber)) }      // "timed out"
                var answer = NSAppleEventDescriptor(string: address)
                if event.paramDescriptor(forKeyword: AEKeyword(keyDirectObject))?.description.contains("'abso'") == true {
                    for _ in 0..<2 { let list = NSAppleEventDescriptor.list(); list.insert(answer, at: 1); answer = list }
                }
                reply.setParam(answer, forKeyword: AEKeyword(keyDirectObject))
            }
            @objc func set(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) { address = event.paramDescriptor(forKeyword: AEKeyword(keyAEData))?.stringValue ?? "" }
        }
        func page(_ name: String) -> String? { URLComponents(string: tab.address)?.queryItems?.first { $0.name == name }?.value }
        let tab = OneTab(), original = tab.address, manager = NSAppleEventManager.shared()
        manager.setEventHandler(tab, andSelector: #selector(OneTab.get), forEventClass: AEEventClass(kAECoreSuite), andEventID: AEEventID(kAEGetData))
        manager.setEventHandler(tab, andSelector: #selector(OneTab.set), forEventClass: AEEventClass(kAECoreSuite), andEventID: AEEventID(kAESetData))
        let browser = Browser(id: Bundle.main.bundleIdentifier!, name: "Stint", family: .safari)
        Browser.pretend = browser
        model.settings.prefs.blockedSites = ["videos.example"]
        model.settings.prefs.blocksSites = true
        model.focus.start(.focus, title: "Report")
        model.blocker.startPolling(browser)
        try await Task.sleep(for: .milliseconds(900))
        check("A blocked site is swapped for the blocked page", tab.address.hasPrefix("file:") && tab.address.contains("Blocked.html") && BlockedPage.original(of: tab.address) == original, tab.address)
        check("and the page knows until when", page("ends") == model.focus.engine.endsAt.map { String(Int($0.timeIntervalSince1970)) } && page("until") != nil, tab.address)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(900))
        check("and comes back when focus is over", tab.address == original, tab.address)

        Paths.clockOffset = -(model.settings.prefs.preset.duration(of: .focus) + 5)
        model.focus.start(.focus)
        Paths.clockOffset = 0
        model.focus.systemDidWake()
        model.blocker.startPolling(browser)
        try await Task.sleep(for: .milliseconds(900))
        check("Past the end it stays blocked, and the page names no time", tab.address.hasPrefix("file:") && page("ends") == nil && page("until") == nil && BlockedPage.original(of: tab.address) == original, tab.address)
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(900))

        tab.address = "https://work.example"
        model.focus.start(.focus)
        model.blocker.startPolling(browser)
        try await Task.sleep(for: .milliseconds(900))
        check("Other sites are left alone", tab.address == "https://work.example", tab.address)

        tab.address = original
        model.blocker.startPolling(browser)
        try await Task.sleep(for: .milliseconds(900))
        let wasBlocked = tab.address.hasPrefix("file:")
        model.settings.prefs.blockedSites = ["other.example"]
        try await Task.sleep(for: .milliseconds(900))
        check("Taking a site off the list brings its tab back at once", wasBlocked && tab.address == original, tab.address)

        model.settings.prefs.blockedSites = ["videos.example"]
        model.blocker.startPolling(browser)
        try await Task.sleep(for: .milliseconds(900))
        tab.isBusy = true
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(600))
        let stayed = tab.address.hasPrefix("file:")
        tab.isBusy = false
        model.blocker.putBack()
        try await Task.sleep(for: .milliseconds(600))
        check("A browser that didn't answer gets another try", stayed && tab.address == original, (stayed, tab.address))
        model.settings.prefs.blocksSites = false
        model.focus.title = ""
        Browser.pretend = nil
    }

    /// The panel hangs from the menu bar, so its top has to stay where it is when its content grows or shrinks.
    private static func panel() async throws {
        // The first session of a day adds a line under its bar for good, so there has to be one already.
        model.history.save(Session(phase: .focus, start: .now - 300, end: .now, active: 300, planned: 300, completed: true, updated: .now, device: model.history.device))
        model.statusItem.togglePanel()
        try await Task.sleep(for: .milliseconds(400))
        guard let window = model.statusItem.panelForSnapshot else { return check("The panel opens", false) }
        let before = window.frame
        Paths.clockOffset = -25 * 60
        model.focus.start(.focus)
        Paths.clockOffset = 0
        model.focus.skip()
        try await Task.sleep(for: .milliseconds(500))
        let after = window.frame
        check("The panel keeps its top edge when the card for the last session appears", after.maxY == before.maxY && after.midX == before.midX && after.height != before.height, "\(before) then \(after)")
        model.focus.dismissReflection()
        model.focus.discard()
        try await Task.sleep(for: .milliseconds(500))
        check("and when it goes away", window.frame == before, "\(before) then \(window.frame)")
        model.statusItem.togglePanel()
        check("The panel closes", !(model.statusItem.panelForSnapshot?.isVisible ?? false))
    }

    /// Real mouse events, sent to the panel of this copy only. The user's own pointer never moves.
    private static func mouse() async throws {
        let focus = model.focus
        focus.discard()
        focus.dismissReflection()
        focus.prepare(.focus)
        model.statusItem.togglePanel()
        try await Task.sleep(for: .milliseconds(400))
        guard let window = model.statusItem.panelForSnapshot else { return check("The panel opens", false) }
        func send(_ kind: NSEvent.EventType, _ x: Double, _ y: Double) async throws { try await Self.send(kind, x, y, to: window) }
        func click(_ x: Double, _ y: Double, times: Int = 1) async throws { try await Self.click(x, y, times: times, in: window) }
        /// Where a minute mark sits on the ring.
        func mark(_ minutes: Double) -> (Double, Double) {
            let dial = onGlass("dial"), radius = dial.width / 2 - dial.width * 0.045 * 0.9
            return (dial.midX + radius * sin(minutes / 30 * .pi), dial.midY - radius * cos(minutes / 30 * .pi))
        }

        try await send(.leftMouseDown, mark(25).0, mark(25).1)
        for minutes in stride(from: 26.0, through: 40, by: 2) { try await send(.leftMouseDragged, mark(minutes).0, mark(minutes).1) }
        try await send(.leftMouseUp, mark(40).0, mark(40).1)
        check("Dragging the dial from 25 to 40 minutes", focus.engine.planned == 40 * 60, focus.engine.planned / 60)

        try await send(.leftMouseDown, mark(40).0, mark(40).1)
        for minutes in stride(from: 42.0, through: 75, by: 3) { try await send(.leftMouseDragged, mark(minutes).0, mark(minutes).1) }
        try await send(.leftMouseUp, mark(75).0, mark(75).1)
        check("and on past the hour", focus.engine.planned == 75 * 60, focus.engine.planned / 60)

        try await send(.leftMouseDown, mark(15).0, mark(15).1)
        for minutes in stride(from: 12.0, through: -15, by: -3) { try await send(.leftMouseDragged, mark(minutes).0, mark(minutes).1) }
        try await send(.leftMouseUp, mark(-15).0, mark(-15).1)
        check("and back again", focus.engine.planned == 45 * 60, focus.engine.planned / 60)

        try await press("dial", in: window)
        check("A click in the middle of the dial changes nothing", focus.engine.planned == 45 * 60 && focus.engine.status == .idle, focus.engine)
        try await press("main", in: window)
        check("Clicking the main button starts", focus.engine.status == .running, focus.engine.status)
        try await press("main", in: window)
        check("and pauses", focus.engine.status == .paused, focus.engine.status)
        try await press("skip", in: window)
        check("The button on the right moves on to the break", focus.engine.phase.isBreak && focus.engine.status == .running, focus.engine)
        focus.discard()
        try await Task.sleep(for: .milliseconds(250))
        try await press("main", times: 2, in: window)
        check("A double-click on the main button counts once", focus.engine.status == .running, focus.engine.status)
        try await click(152, -3)
        check("A click beside the glass closes the panel", model.statusItem.panelForSnapshot == nil)
        focus.discard()
    }

    /// The small card: pause, stop, and a click on the time for everything.
    private static func card() async throws {
        let focus = model.focus
        focus.discard()
        focus.start(.focus)
        model.statusItem.togglePanel()
        try await Task.sleep(for: .milliseconds(500))
        guard let window = model.statusItem.panelForSnapshot else { return check("The card opens", false) }
        let small = window.frame, edges = GlassPanel.margins
        check("While the timer runs, a small card opens", small.height - edges.top - edges.bottom < 70, small)
        try await press("pause", in: window)
        check("Its first button pauses", focus.engine.status == .paused, focus.engine.status)
        try await press("pause", in: window)
        check("and goes on", focus.engine.status == .running, focus.engine.status)
        try await press("time", in: window)
        try await Task.sleep(for: .milliseconds(300))
        check("A click on the time shows everything, in the same place", window.frame.height > 300 && window.frame.maxY == small.maxY && window.frame.midX == small.midX && model.statusItem.panelForSnapshot === window, (small, window.frame))
        try await press("main", in: window)
        check("which works like before", focus.engine.status == .paused, focus.engine.status)
        focus.resume()
        model.statusItem.togglePanel()

        // macOS highlights an open item. The black capsule on top of that would be a capsule in a capsule.
        func hasCapsule() -> Bool? {
            guard let image = model.statusItem.button?.image, let bits = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:)) else { return nil }
            return (bits.colorAt(x: bits.pixelsWide / 2, y: 2 * bits.pixelsHigh / Int(image.size.height))?.alphaComponent ?? 0) > 0.5
        }
        let width = model.statusItem.button?.image?.size.width
        check("The timer stands on a black capsule", hasCapsule() == true)
        model.statusItem.pretend(isOpen: true)
        try await Task.sleep(for: .milliseconds(300))
        check("A click opens the card, and the capsule makes way for the highlight", model.statusItem.panelForSnapshot != nil && hasCapsule() == false)
        check("without moving anything", model.statusItem.button?.image?.size.width == width, (width, model.statusItem.button?.image?.size.width))
        model.statusItem.pretend(isOpen: false)
        try await Task.sleep(for: .milliseconds(300))
        check("Afterwards the capsule is back", model.statusItem.panelForSnapshot == nil && hasCapsule() == true)

        let before = model.history.sessions(focusOnly: false).count
        Paths.clockOffset = -300
        focus.start(.focus)
        Paths.clockOffset = 0
        model.statusItem.togglePanel()
        try await Task.sleep(for: .milliseconds(400))
        if let window = model.statusItem.panelForSnapshot { try await press("stop", in: window) }
        check("Its second button stops, saves and closes it", focus.engine.status == .idle && model.statusItem.panelForSnapshot == nil && model.history.sessions(focusOnly: false).count == before + 1, focus.engine.status)

        model.settings.prefs.commitment = true
        focus.start(.focus)
        model.statusItem.togglePanel()
        try await Task.sleep(for: .milliseconds(400))
        if let window = model.statusItem.panelForSnapshot { try await press("pause", in: window); try await press("stop", in: window) }
        check("Commitment mode holds against the card", focus.engine.status == .running && model.statusItem.panelForSnapshot != nil, focus.engine.status)
        model.settings.prefs.commitment = false
        focus.discard()
        try await Task.sleep(for: .milliseconds(200))
        check("With the timer stopped elsewhere, it turns into the whole panel", (model.statusItem.panelForSnapshot?.frame.height ?? 0) > 300, model.statusItem.panelForSnapshot?.frame as Any)
        model.statusItem.togglePanel()
        let highlight = 0.0319 + 0.05       // the grey that macOS shows over a black menu bar
        check("and on the highlight", Palette.allCases.allSatisfy { TimerCapsule.contrastOnBlack(TimerCapsule.readable($0.color, on: .dark)) * 0.05 / highlight >= 4.5 && 21 / TimerCapsule.contrastOnBlack(TimerCapsule.readable($0.color, on: .light)) >= 7 })
        check("Every colour can be read on the capsule", Palette.allCases.allSatisfy { TimerCapsule.contrastOnBlack(TimerCapsule.readable($0.color)) >= 4.5 }, Palette.allCases.map { "\($0) \(TimerCapsule.contrastOnBlack(TimerCapsule.readable($0.color)))" })
    }

    /// Where things are that the checks click on, from the top left of their windows.
    static var spots: [String: CGRect] = [:]
    static var titleHasKeyboard = false

    /// The same, from the top left of the glass.
    private static func onGlass(_ name: String) -> CGRect { (spots[name] ?? .zero).offsetBy(dx: -GlassPanel.margins.leading, dy: -GlassPanel.margins.top) }

    private static func press(_ name: String, at x: Double = 0.5, times: Int = 1, in window: NSWindow) async throws {
        let place = onGlass(name)
        if spots[name] == nil { check("\(name) is there to click on", false) }
        try await click(place.minX + place.width * x, place.midY, times: times, in: window)
    }

    /// The bar in the menu bar leads to the app, where the log of the day opens.
    private static func dayLog() async throws {
        func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }
        func popover() -> NSWindow? { NSApp.windows.first { $0.isVisible && $0.className.contains("Popover") } }
        // Like any popover, it closes when something else is clicked, and someone may be using the Mac. So this waits for a quiet moment.
        func sinceClick() -> Double { min(CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .leftMouseDown), CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .rightMouseDown)) }
        let windows = model.windows

        // The bar has to cope with any number of categories, so both places are drawn with one more each time.
        var made: [Session] = []
        windows.showMain(.timer)
        for category in model.history.categories.map({ UUID?.some($0.id) }) + [nil] {
            let now = Date.now
            made.append(Session(phase: .focus, categoryID: category, start: now - 120, end: now, active: 120, planned: 1500, completed: false, updated: now, device: model.history.device))
            model.history.save(made.last!)
            model.statusItem.togglePanel()
            try await Task.sleep(for: .milliseconds(150))
            model.statusItem.togglePanel()
        }
        check("The bar takes any number of categories", made.count > 3 && model.log(of: windows.navigation.today).focus.count == made.count, made.count)
        windows.windowsForSnapshots.main?.close()

        var led = false, opened = false, arranged = false
        for _ in 1...8 {
            (led, opened, arranged) = (false, false, false)
            Paths.defaults.set(false, forKey: "logInOrder")
            model.statusItem.togglePanel()
            try await settle()
            guard let panel = model.statusItem.panelForSnapshot else { return check("The panel opens", false) }
            try await press("line", in: panel)
            try await settle()
            led = model.statusItem.panelForSnapshot == nil && windows.windowsForSnapshots.main != nil && windows.navigation.page == .timer
            opened = popover() != nil
            if let log = popover() {
                try await press("arrange", at: 0.8, in: log)
                try await settle()
                arranged = Paths.defaults.bool(forKey: "logInOrder") && popover() === log
            }
            if arranged || sinceClick() > 3 { break }
            windows.windowsForSnapshots.main?.close()
            try await Task.sleep(for: .seconds(1))
        }
        check("A click on the bar in the panel leads to the app", led)
        check("where the log opens", opened, sinceClick())
        check("and can be put in order", arranged, (spots["arrange"] as Any, sinceClick()))
        windows.windowsForSnapshots.main?.close()
        try await settle()
        check("It closes with the window", popover() == nil)
        windows.showMain(.timer)
        try await settle()
        check("and doesn't come back by itself", popover() == nil && !windows.navigation.showsLog)
        windows.windowsForSnapshots.main?.close()
        made.forEach { model.history.delete($0) }
        Paths.defaults.set(false, forKey: "logInOrder")
    }

    /// App windows that behave as if they were in front.
    static var wantsFrontWindow = false

    /// With keyboard navigation turned on, macOS gives the keyboard to the first control of a window, and outlines it. That was the title above
    /// the ring: when the window opened, and when a break took away the field someone was typing in.
    private static func keyboard() async throws {
        let focus = model.focus
        func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }
        func field(in view: NSView?) -> NSTextField? {
            guard let view else { return nil }
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        focus.discard()
        focus.dismissReflection()
        focus.prepare(.focus)
        wantsFrontWindow = true
        defer { wantsFrontWindow = false }
        for place in ["window", "panel"] {
            if place == "window" { model.windows.showMain(.timer) } else { model.statusItem.togglePanel(whole: true) }
            try await settle()
            guard let window = place == "window" ? model.windows.windowsForSnapshots.main : model.statusItem.panelForSnapshot, let title = field(in: window.contentView) else { check("The \(place) has a title field", false); continue }
            check("The keyboard is with nothing when the \(place) opens", !titleHasKeyboard, window.firstResponder as Any)
            window.makeFirstResponder(title)
            try await settle()
            check("A click into the field works", window.firstResponder is NSTextView, window.firstResponder as Any)
            focus.start(.shortBreak)
            try await settle()
            check("nor with the title when a break takes the field away", !titleHasKeyboard, window.firstResponder as Any)
            focus.discard()
            focus.prepare(.focus)
            if place == "window" { window.close() } else { model.statusItem.togglePanel() }
            try await settle()
        }
    }

    /// Points from the top left of the glass.
    private static func send(_ kind: NSEvent.EventType, _ x: Double, _ y: Double, count: Int = 1, to window: NSWindow) async throws {
        let place = NSPoint(x: x + GlassPanel.margins.leading, y: window.frame.height - y - GlassPanel.margins.top)
        NSApp.postEvent(NSEvent.mouseEvent(with: kind, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                                           eventNumber: 0, clickCount: count, pressure: kind == .leftMouseUp ? 0 : 1)!, atStart: false)
        try await Task.sleep(for: .milliseconds(40))
    }

    private static func click(_ x: Double, _ y: Double, times: Int = 1, in window: NSWindow) async throws {
        for count in 1...times {
            try await send(.leftMouseDown, x, y, count: count, to: window)
            try await send(.leftMouseUp, x, y, count: count, to: window)
        }
        try await Task.sleep(for: .milliseconds(250))
    }

    /// Everything that happens when time is up. The ringing is silent in a test, but it does play.
    private static func popup() async throws {
        let focus = model.focus, alerts = model.alerts
        /// Starts a phase so long ago that it ended this many seconds back.
        func runOut(_ phase: Phase, _ seconds: Double) {
            Paths.clockOffset = -(model.settings.prefs.preset.duration(of: phase) + seconds)
            focus.start(phase)
            Paths.clockOffset = 0
            focus.systemDidWake()
        }
        func settle() async throws { try await Task.sleep(for: .milliseconds(700)) }
        var window: NSWindow? { alerts.popup.windowForSnapshot }
        let rings = { alerts.ringer.isRinging && alerts.ringer.player?.isPlaying == true }

        focus.discard()
        runOut(.focus, 1)
        try await settle()
        check("When focus runs out, the popup shows and it rings", alerts.card == .timeUp && window?.isVisible == true && window?.alphaValue == 1 && rings(), (alerts.card, window?.isVisible, window?.alphaValue, alerts.ringer.isRinging, alerts.ringer.player?.isPlaying))
        check("with the Clock app's sound", alerts.ringer.player?.url?.lastPathComponent == "Radial-EncoreInfinitum.m4r", alerts.ringer.player?.url as Any)
        check("and the session goes on", focus.engine.phase == .focus && focus.engine.status == .overtime && focus.engine.overtime(at: .now) > 1, focus.engine)
        guard let card = window else { return }
        let wide = card.frame
        try await click(170, -3, in: card)
        check("A click beside the popup does nothing", alerts.card == .timeUp && rings())
        try await click(170, 85, in: card)
        try await settle()
        check("Keep Going makes it small and quiet", alerts.card == .over && alerts.ringer.player == nil && focus.keepsGoing && card.frame.width < 200, card.frame)
        // The test's menu bar item is hidden, so both hang in the corner, each as far to the right as it fits.
        check("in the same place", card.frame.maxX == wide.maxX && card.frame.maxY == wide.maxY, (wide, card.frame))
        try await click(card.frame.width / 2 - GlassPanel.margins.leading, 17, in: card)
        try await settle()
        check("A click on the small one opens it again, without ringing", alerts.card == .timeUp && card.frame == wide && alerts.ringer.player == nil, (alerts.card as Any, card.frame))
        let before = model.history.sessions(focusOnly: false).count
        try await click(64, 85, in: card)
        check("Start Break logs the session and starts the break", focus.engine.phase == .shortBreak && focus.engine.status == .running && model.history.sessions(focusOnly: false).count == before + 1, focus.engine)
        if case .logged(let what, let next) = alerts.card { check("and says so", what == "25m of focus logged" && next.hasPrefix("Break until"), (what, next)) } else { check("and says so", false, alerts.card as Any) }
        check("The Mac stays awake for the end of a break", alerts.awake != nil)
        try await Task.sleep(for: .seconds(4.2))
        check("The note goes by itself", alerts.card == nil && window == nil, alerts.card as Any)
        focus.pause()
        check("A paused break lets the Mac sleep", alerts.awake == nil)
        focus.discard()

        runOut(.shortBreak, 1)
        try await settle()
        check("When a break runs out, it rings again", alerts.card == .timeUp && rings(), alerts.card as Any)
        model.statusItem.togglePanel()
        try await settle()
        check("Opening the panel silences it and takes the popup's place", !rings() && window == nil && focus.engine.status == .overtime, alerts.card as Any)
        model.statusItem.togglePanel()
        try await settle()
        check("Closing the panel without an answer keeps the time running", alerts.card == .over && window != nil && focus.keepsGoing, alerts.card as Any)
        check("The Mac stays awake for the reminders too", alerts.awake != nil)
        alerts.open()
        try await settle()
        if let window { try await click(276, 85, in: window) }
        check("Stop logs the break and starts nothing", focus.engine.status == .idle && model.history.sessions(focusOnly: false).first?.phase == .shortBreak, focus.engine)

        runOut(.focus, 1)
        focus.extend(minutes: 5)
        check("Adding time ends the ringing", alerts.card == nil && !rings() && focus.engine.status == .running, alerts.card as Any)
        focus.systemWillSleep()
        check("Locking the Mac pauses focus and leaves a question", alerts.card == .away && focus.engine.status == .paused, alerts.card as Any)
        focus.systemDidWake()
        try await settle()
        model.statusItem.togglePanel()
        try await settle()
        let hidden = window == nil
        model.statusItem.togglePanel()
        try await settle()
        check("The question is still there after a look at the panel", hidden && alerts.card == .away && window != nil, alerts.card as Any)
        if let window { try await click(50, 85, in: window) }
        check("Resume carries on", focus.engine.status == .running && alerts.card == nil && focus.engine.remaining(at: .now) > 290, focus.engine)
        focus.discard()

        Paths.clockOffset = -900
        focus.start(.focus)
        Paths.clockOffset = -600
        focus.systemWillSleep()
        Paths.clockOffset = 0
        focus.systemDidWake()
        try await settle()
        let paused = focus.engine.remaining(at: .now)
        if let window { try await click(165, 85, in: window) }
        check("I Was Working counts the time away", abs(paused - 1200) < 2 && focus.engine.status == .running && abs(focus.engine.remaining(at: .now) - 600) < 3, (paused, focus.engine))
        focus.discard()

        model.settings.prefs.commitment = true
        focus.start(.focus)
        focus.systemWillSleep()
        focus.systemDidWake()
        try await settle()
        if let window { try await click(270, 85, in: window) }
        check("Commitment mode offers no Stop there", focus.engine.isActive, focus.engine)
        model.settings.prefs.commitment = false
        focus.discard()

        model.settings.prefs.warnsBeforeEnd = true
        Paths.clockOffset = -(1500 - 110)
        focus.start(.focus)
        Paths.clockOffset = 0
        focus.systemDidWake()
        try await settle()
        check("It says when 2 minutes are left, without ringing", alerts.card == .nearlyDone && window != nil && alerts.ringer.player == nil, alerts.card as Any)
        if let window { try await click(170, 85, in: window) }
        check("Add 5 Minutes adds them and closes it", alerts.card == nil && abs(focus.engine.remaining(at: .now) - 410) < 3, (alerts.card as Any, focus.engine))
        model.settings.prefs.warnsBeforeEnd = false
        focus.discard()

        runOut(.focus, 600)
        check("After waking late it asks without ringing", alerts.card == .timeUp && alerts.ringer.player == nil, alerts.card as Any)
        focus.discard()
        check("Discarding takes it away", alerts.card == nil)

        runOut(.focus, 1)
        try await settle()
        if let window { try await click(60, 85, times: 2, in: window) }
        check("A double-click on Start Break doesn't skip the break", focus.engine.phase.isBreak && focus.engine.status == .running, focus.engine)
        focus.discard()

        runOut(.focus, 1)
        focus.keepGoing()
        try await settle()
        check("Clicking the popup isn't dragging it", !alerts.popup.isMoved)
        if let area = NSScreen.screens.first?.visibleFrame {
            func glass() -> NSRect {
                guard let frame = alerts.popup.windowForSnapshot?.frame else { return .zero }
                let edges = GlassPanel.margins
                return NSRect(x: frame.minX + edges.leading, y: frame.minY + edges.bottom, width: frame.width - edges.leading - edges.trailing, height: frame.height - edges.top - edges.bottom)
            }
            alerts.popup.drag(to: NSPoint(x: area.maxX - 60, y: area.minY + 60))
            let put = glass()
            alerts.open()
            try await Task.sleep(for: .seconds(1))
            check("Opened in a corner, the card is all on the screen", glass().width == 356 && area.contains(glass()), (put, glass()))
            focus.keepGoing()
            try await Task.sleep(for: .seconds(1.2))
            check("and the pill goes back to that corner", abs(glass().midX - put.midX) <= 1 && glass().maxY == put.maxY && glass().width < 160, (put, glass()))
        }
        focus.discard()

        model.settings.prefs.ringsUntilAnswered = false
        model.settings.prefs.focusRing = "Glass"
        runOut(.focus, 1)
        check("Or it plays a short sound once", !alerts.ringer.isRinging && alerts.ringer.player?.isPlaying == true && alerts.ringer.player?.numberOfLoops == 0)
        focus.discard()
        model.settings.prefs.ringsUntilAnswered = true
        model.settings.prefs.focusRing = "Radial"

        model.settings.prefs.startsBreaks = true
        runOut(.focus, 1)
        if case .logged = alerts.card { check("With breaks set to start without asking, it says what happened", focus.engine.phase.isBreak && focus.engine.status == .running && !alerts.ringer.isRinging && alerts.ringer.player != nil) } else { check("With breaks set to start without asking, it says what happened", false, alerts.card as Any) }
        model.settings.prefs.startsBreaks = false
        focus.discard()

        model.settings.prefs.ambience = .brown
        model.settings.prefs.ambienceVolume = 0
        focus.start(.focus)
        let during = model.ambience.isPlaying
        focus.discard()
        runOut(.focus, 1)
        let atEnd = model.ambience.isPlaying
        focus.keepGoing()
        check("Background sound stops for the ring and comes back", during && !atEnd && model.ambience.isPlaying, (during, atEnd))
        focus.systemWillSleep()
        let whileAway = model.ambience.isPlaying
        focus.systemDidWake()
        check("It stops when the user leaves past the end", !whileAway && model.ambience.isPlaying, whileAway)
        focus.discard()
        runOut(.focus, 1)
        focus.extend(minutes: 5)
        check("and plays on when time is added", model.ambience.isPlaying)
        focus.discard()
        model.settings.prefs.ambience = .none
    }

    /// Without a time limit it logs, and keeps out of the way while it does.
    private static func openEnded() async throws {
        let focus = model.focus, alerts = model.alerts
        func settle() async throws { try await Task.sleep(for: .milliseconds(500)) }
        focus.discard()
        focus.dismissReflection()
        try await settle()
        model.settings.prefs.fullScreenBreak = true
        let before = model.history.sessions(focusOnly: false).count(where: \.isOpenEnded)
        Paths.clockOffset = -42 * 60
        model.perform(.openBreak)
        Paths.clockOffset = 0
        focus.systemDidWake()
        try await settle()
        check("A break with no time limit goes on for 42 minutes without a word", focus.engine.status == .running && focus.engine.isOpenEnded && alerts.card == nil && alerts.popup.windowForSnapshot == nil
              && !alerts.ringer.isRinging && model.breakScreen.windowForSnapshot == nil, (focus.engine, alerts.card as Any))
        check("and lets the Mac sleep", alerts.awake == nil)
        await refuses("It has no end to put off") { _ = try await AddTime().perform() }
        let state = try await GetTimer().perform().value
        check("Shortcuts can read it", state?.phase == "Break" && state?.minutesSoFar == 42 && state?.minutesLeft == 0 && state?.endsAt == nil, state as Any)
        AppLink.perform(.setRunning(false))
        try await settle()
        let log = model.history.sessions(focusOnly: false).filter(\.isOpenEnded)
        check("Stopping it writes it down", focus.engine.status == .idle && log.count == before + 1 && log[0].phaseName == "Break" && abs(log[0].active - 42 * 60) < 2, log)
        check("and says so without ringing", alerts.card == .logged("42m break logged", next: "\(DurationFormat.short(model.history.sessions(from: Calendar.current.startOfDay(for: .now)).reduce(0) { $0 + $1.active })) of focus today") && !alerts.ringer.isRinging, alerts.card as Any)

        focus.start(.shortBreak)
        try await settle()
        check("A timed break fills the screen, if set that way", model.breakScreen.windowForSnapshot != nil && alerts.awake != nil)
        focus.removeLimit()
        try await settle()
        check("which ends when it loses its time limit", focus.engine.isOpenEnded && model.breakScreen.windowForSnapshot == nil && alerts.awake == nil)
        focus.discard()
        model.settings.prefs.fullScreenBreak = false

        let rest = StartBreak(); rest.isOpen = true
        _ = try await rest.perform()
        check("Start Break with no time limit", focus.engine.isOpenEnded && focus.engine.phase == .shortBreak && focus.engine.status == .running, focus.engine)
        model.open(URL(string: "stint://start?minutes=0&title=Read")!)
        check("stint://start?minutes=0", focus.engine.isOpenEnded && focus.engine.phase == .focus && focus.title == "Read", focus.engine)
        AppLink.perform(.toggle)
        check("Focus with no time limit can pause", focus.engine.status == .paused, focus.engine)
        focus.discard()
        focus.title = ""
    }

    /// Where the popup goes, for menu bar items in odd places and after someone dragged it into a corner.
    private static func places() {
        let screen = (frame: NSRect(x: 0, y: 0, width: 1440, height: 900), visible: NSRect(x: 0, y: 0, width: 1440, height: 870))
        let right = (frame: NSRect(x: 1440, y: 100, width: 1920, height: 1080), visible: NSRect(x: 1440, y: 100, width: 1920, height: 1050))
        let card = NSSize(width: 400, height: 166), pill = NSSize(width: 160, height: 80)
        /// The glass without the empty edge around it.
        func glass(_ hook: NSPoint, _ size: NSSize, _ screens: [GlassPanel.Screen]) -> NSRect {
            let frame = GlassPanel.frame(from: hook, size: size, screens: screens), edges = GlassPanel.margins
            return NSRect(x: frame.minX + edges.leading, y: frame.minY + edges.bottom, width: size.width - edges.leading - edges.trailing, height: size.height - edges.top - edges.bottom)
        }
        func hook(_ item: NSRect?, _ screens: [GlassPanel.Screen] = [screen]) -> NSPoint { GlassPanel.hook(under: item, screens: screens) }

        let usual = hook(NSRect(x: 900, y: 870, width: 60, height: 30))
        check("The popup hangs from the menu bar item", usual == NSPoint(x: 930, y: 870) && glass(usual, card, [screen]) == NSRect(x: 760, y: 744, width: 340, height: 120), glass(usual, card, [screen]))
        let edge = hook(NSRect(x: 1400, y: 870, width: 40, height: 30))
        check("Close to the edge it moves over", glass(edge, card, [screen]).maxX == 1432 && glass(edge, pill, [screen]).maxX == 1432, (glass(edge, card, [screen]), glass(edge, pill, [screen])))
        check("It waits in the corner for an item without a place", [nil, NSRect(x: 0, y: 0, width: 60, height: 30)].allSatisfy { glass(hook($0), card, [screen]).maxX == 1432 && hook($0).y == 870 })
        check("It hangs from the top edge when the menu bar is hidden", hook(NSRect(x: 900, y: 900, width: 60, height: 30)) == NSPoint(x: 930, y: 870))
        let other = hook(NSRect(x: 2000, y: 1150, width: 60, height: 30), [screen, right])
        check("It follows the item to another screen", other == NSPoint(x: 2030, y: 1150) && glass(other, card, [screen, right]).midX == 2030, other)
        let corners = [NSPoint(x: 60, y: 60), NSPoint(x: 1385, y: 60), NSPoint(x: 60, y: 870), NSPoint(x: 1385, y: 870), NSPoint(x: 5000, y: 5000)]
        check("Dragged into a corner, the full card still fits", corners.allSatisfy { screen.visible.insetBy(dx: 8, dy: 6).contains(glass($0, card, [screen])) }, corners.map { glass($0, card, [screen]) })
        check("and the pill stays where it was put", glass(NSPoint(x: 1370, y: 200), pill, [screen]).midX == 1370 && glass(NSPoint(x: 1370, y: 200), pill, [screen]).maxY == 194)
        check("It stays on the other screen", right.visible.contains(glass(NSPoint(x: 1460, y: 140), card, [screen, right])), glass(NSPoint(x: 1460, y: 140), card, [screen, right]))
    }

    /// Whether macOS still has every sound on the list.
    private static func tones() {
        let missing = (Ringer.ringtones + Ringer.shortSounds).filter { name in Ringer.file(name).map { $0.lastPathComponent.hasPrefix(name) && (try? AVAudioPlayer(contentsOf: $0)) != nil } != true }
        check("All \(Ringer.ringtones.count + Ringer.shortSounds.count) sounds can be played", missing.isEmpty, missing)
        check("A sound that is gone becomes Glass", Ringer.file("Gone")?.lastPathComponent == "Glass.aiff")
    }

    /// Types a note into the real text field and lets the next session begin without pressing Return.
    private static func note() async throws {
        let focus = model.focus
        focus.start(.focus, title: "Noted")
        Paths.clockOffset = 25 * 60 + 1
        focus.systemDidWake()
        focus.skip()
        guard focus.engine.phase.isBreak, let session = focus.lastFocus else { return check("The break follows", false, focus.engine) }
        model.statusItem.togglePanel(whole: true)
        try await Task.sleep(for: .milliseconds(500))
        func field(in view: NSView?) -> NSTextField? {
            guard let view else { return nil }
            if let field = view as? NSTextField, field.placeholderString == "Add a note" || field.placeholderAttributedString?.string == "Add a note" { return field }
            return view.subviews.lazy.compactMap { field(in: $0) }.first
        }
        if let window = model.statusItem.panelForSnapshot, let field = field(in: window.contentView), window.makeFirstResponder(field), let editor = window.firstResponder as? NSTextView {
            editor.insertText("Half a thought", replacementRange: editor.selectedRange())
            try await Task.sleep(for: .milliseconds(200))
            check("Typing a note keeps it as a draft", focus.noteDraft == "Half a thought", focus.noteDraft as Any)
        } else { check("The note field is there", false) }
        focus.skip()
        check("A note survives without pressing Return", model.history.session(session.id)?.note == "Half a thought", model.history.session(session.id)?.note as Any)
        focus.discard()
        Paths.clockOffset = 0
        model.statusItem.togglePanel()
        focus.title = ""
    }

    private static func midnight() {
        let navigation = model.windows.navigation, calendar = Calendar.current
        let today = calendar.startOfDay(for: .now), tomorrow = calendar.date(byAdding: .day, value: 1, to: today)!, earlier = calendar.date(byAdding: .day, value: -3, to: today)!
        navigation.dayChanged(to: tomorrow + 5)
        check("At midnight the Day page moves to the new day", navigation.day == tomorrow, navigation.day)
        navigation.day = earlier
        navigation.dayChanged()
        check("but stays on an older day someone is looking at", navigation.day == earlier && navigation.today == today, navigation.day)
        model.windows.showMain(.day)
        check("A new window opens on today", navigation.day == today, navigation.day)
        model.windows.windowsForSnapshots.main?.close()
    }

    // MARK: Keys and sound

    private static func hotKeys() {
        model.settings.prefs.hotKeys[HotKeyAction.toggle.rawValue] = HotKey(keyCode: UInt32(kVK_F19), modifiers: UInt32(cmdKey | optionKey | controlKey | shiftKey), label: "F19")
        check("A keyboard shortcut registers", model.hotKeys.refused.isEmpty, model.hotKeys.refused)
        // The message the system sends when the keys are pressed.
        var event: EventRef?, id = EventHotKeyID(signature: 0x5354_4E54, id: 0)
        CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, EventAttributes(kEventAttributeUserEvent), &event)
        SetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &id)
        SendEventToEventTarget(event, GetApplicationEventTarget())
        check("Pressing it starts the timer", model.focus.engine.status == .running, model.focus.engine)
        model.settings.prefs.hotKeys = [:]
        model.focus.discard()
    }

    /// Makes the two shortcuts but does not open them, so nothing is added to the Shortcuts app.
    private static func doNotDisturb() async {
        for turningOn in [true, false] {
            let file = await FocusModeSetup.make("Check \(turningOn)", turningOn: turningOn)
            check("Do Not Disturb shortcut, \(turningOn ? "on" : "off"), is made and signed", file.flatMap { try? Data(contentsOf: $0) }?.prefix(4) == Data("AEA1".utf8), file as Any)
            if let file { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Silent: the volume is zero.
    private static func sound() async {
        model.settings.prefs.ambienceVolume = 0
        for kind in Preferences.Ambience.allCases where kind != .none {
            model.settings.prefs.ambience = kind
            let began = Date.now
            model.focus.start(.focus)
            check("Background sound \(kind.rawValue) plays (ready in \(Int(Date.now.timeIntervalSince(began) * 1000)) ms)", model.ambience.isPlaying)
            model.focus.discard()
            check("and stops", !model.ambience.isPlaying)
        }
        model.settings.prefs.ambience = .none
    }
}
#endif
