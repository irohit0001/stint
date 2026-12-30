import AppKit
import Observation

/// Everything the app is made of, wired together once.
@Observable final class AppModel {
    static let shared = AppModel()

    let settings: SettingsStore
    let history: HistoryStore
    let focus: FocusController
    let windows = WindowCoordinator()
    let calendar: CalendarBridge
    let slack: SlackBridge
    let sync: SyncFolder
    let hooks: HookRunner
    let alerts: AlertCenter
    let ambience: AmbiencePlayer
    let blocker: Blocker
    let breakScreen: BreakScreen
    private let wake = WakeTimer()
    @ObservationIgnored private var publisher: SnapshotPublisher?
    @ObservationIgnored private(set) var hotKeys: HotKeyCenter!
    @ObservationIgnored private(set) var statusItem: StatusItemController!

    private init() {
        let settings = SettingsStore(defaults: Paths.defaults)
        let device = Self.deviceID(in: settings.defaults)
        self.settings = settings
        history = Self.openHistory(device: device)
        let wake = wake
        var environment = FocusController.Environment(wake: { wake.set($0, $1) }, idleSeconds: Machine.idleSeconds, bootTime: Machine.bootTime)
        #if DEBUG
        environment.now = { Date() + Paths.clockOffset }
        #endif
        focus = FocusController(settings: settings, history: history, environment: environment)
        calendar = CalendarBridge(focus: focus, settings: settings, history: history)
        slack = SlackBridge(focus: focus, settings: settings)
        sync = SyncFolder(history: history, settings: settings)
        hooks = HookRunner(focus: focus, settings: settings, history: history)
        alerts = AlertCenter(focus: focus, settings: settings, history: history)
        ambience = AmbiencePlayer(focus: focus, settings: settings)
        blocker = Blocker(focus: focus, settings: settings)
        breakScreen = BreakScreen(focus: focus, settings: settings, history: history)
    }

    /// For Shortcuts and widget buttons, which may be what launched Stint.
    static var ready: AppModel {
        shared.start()
        return shared
    }

    /// Parts that need the running app.
    func start() {
        guard statusItem == nil else { return }
        history.onError = { Self.report("Stint could not save to its history.", "\($0)") }
        hooks.onFailure = { [weak self] in self?.hookProblem = $0 }
        statusItem = StatusItemController(focus: focus, settings: settings, color: { [focus, history] in focus.engine.phase.tint(history.category(focus.categoryID)) }, onPanel: { [alerts] in alerts.panel(isOpen: $0) })
        focus.restore()
        blocker.putBack()
        hotKeys = HotKeyCenter(settings: settings) { [weak self] in self?.perform($0) }
        if !Paths.isTestRun { publisher = SnapshotPublisher(focus: focus, history: history, settings: settings) }
    }

    /// The last shortcut or script that failed, shown in Settings next to where it is set up.
    private(set) var hookProblem: String?

    func perform(_ action: HotKeyAction) {
        switch action {
        case .toggle: focus.toggle()
        case .skip: focus.skip()
        case .stop: focus.stop()
        case .extend: focus.extend(minutes: 5)
        case .openBreak: focus.start(.shortBreak, openEnded: true)
        case .panel: statusItem.togglePanel()
        }
    }

    func perform(_ command: AppLink.Command) {
        switch command {
        case .toggle: focus.toggle()
        case .skip: focus.canSkip ? focus.skip() : focus.start()
        case .setRunning(let wanted): if wanted != (focus.engine.status == .running) { focus.toggle() }
        }
    }

    /// What the timer was set to before a system Focus changed it, so it can go back afterwards.
    @ObservationIgnored private var beforeFilter: (preset: UUID, category: UUID?)?

    /// Called when a system Focus with a Stint filter turns on, and with nothing set when it turns off.
    func applyFilter(preset: UUID?, category: UUID?, starts: Bool) {
        guard preset != nil || category != nil || starts else {
            guard let before = beforeFilter else { return }
            beforeFilter = nil
            focus.pick(before.category)
            settings.prefs.presetID = before.preset
            return
        }
        beforeFilter = beforeFilter ?? (settings.prefs.preset.id, focus.categoryID)
        if let category, history.category(category) != nil { focus.pick(category) }
        if let preset, settings.prefs.presets.contains(where: { $0.id == preset }) { settings.prefs.presetID = preset }
        if starts, focus.engine.status == .idle { focus.start(.focus) }
    }

    /// stint://start?minutes=50&title=Write&category=Work, with minutes=0 for no time limit, and pause, resume, break, skip, stop, extend, show/statistics.
    func open(_ url: URL) {
        guard url.scheme == "stint" else { return }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        let isOpen = value("minutes") == "0"
        let minutes = isOpen ? nil : value("minutes").flatMap(Int.init).map { min(180, max(1, $0)) }
        switch url.host() {
        case "start":
            let category = value("category").flatMap { name in history.categories.first { $0.name.localizedCaseInsensitiveCompare(name) == .orderedSame }?.id }
            focus.start(.focus, minutes: minutes, openEnded: isOpen, title: value("title").map { String($0.prefix(200)) }, categoryID: category.map { .some($0) })
        case "break": focus.start(minutes.map { $0 > 10 } == true ? .longBreak : .shortBreak, minutes: minutes, openEnded: isOpen)
        case "toggle": focus.toggle()
        case "pause": focus.pause()
        case "resume": focus.resume()
        case "skip": focus.skip()
        case "stop": focus.stop()
        case "extend": focus.extend(minutes: minutes ?? 5)
        case "session": windows.showMain(.history)
        case "show":
            if url.lastPathComponent == "settings" { windows.showSettings() } else { windows.showMain(Page(rawValue: url.lastPathComponent) ?? .timer) }
        default: windows.showMain(.timer)
        }
    }

    // MARK: Opening the history

    /// Names this Mac's file in the sync folder. Moving to a new Mac copies the settings, and two Macs
    /// must never write to the same file, so other hardware gets an id of its own.
    static func deviceID(in defaults: UserDefaults) -> String {
        let hardware = Machine.hardwareID()
        if let id = defaults.string(forKey: "device"), defaults.string(forKey: "hardware") == hardware { return id }
        let id = UUID().uuidString
        defaults.set(id, forKey: "device")
        defaults.set(hardware, forKey: "hardware")
        return id
    }

    private static func openHistory(device: String) -> HistoryStore {
        let file = Paths.support.appending(path: "History.sqlite")
        do { return try HistoryStore(path: file.path(percentEncoded: false), device: device) } catch {
            // Never start over silently: a damaged file is moved aside, not deleted.
            let aside = Paths.support.appending(path: "History (damaged \(Int(Date.now.timeIntervalSince1970))).sqlite")
            try? FileManager.default.moveItem(at: file, to: aside)
            report("Stint could not open its history.", "\(error)\n\nThe file was kept as “\(aside.lastPathComponent)” in \(Paths.support.path(percentEncoded: false)), and a new one was started.")
            if let fresh = try? HistoryStore(path: file.path(percentEncoded: false), device: device) { return fresh }
            return try! HistoryStore(path: ":memory:", device: device)
        }
    }

    private static func report(_ title: String, _ detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = detail
        NSApp.activate()
        alert.runModal()
    }
}
