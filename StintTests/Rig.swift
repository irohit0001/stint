import Foundation

/// A focus controller on a clock the test moves by hand, with its own settings and an in-memory history.
@MainActor final class Rig {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
    /// The last key press, once the user has left. Nil while they are at the Mac.
    private var lastInput: Date?
    var boot = Date.distantPast
    var events: [FocusController.Event] = []
    let defaults: UserDefaults = MemoryDefaults()
    let settings: SettingsStore
    let history: HistoryStore
    private(set) var focus: FocusController!
    private var pending: (date: Date, fire: () -> Void)?

    init(_ adjust: (inout Preferences) -> Void = { _ in }) {
        settings = SettingsStore(defaults: defaults)
        adjust(&settings.prefs)
        history = try! HistoryStore(path: ":memory:", device: "test")
        launch()
    }

    /// Starts a controller from whatever was saved, as opening the app does.
    func launch() {
        pending = nil
        focus = FocusController(settings: settings, history: history, environment: .init(
            now: { [unowned self] in date },
            wake: { [unowned self] date, fire in pending = date.map { ($0, fire) } },
            idleSeconds: { [unowned self] in lastInput.map { date.timeIntervalSince($0) } ?? 0 },
            bootTime: { [unowned self] in boot }))
        focus.observe { [unowned self] in events.append($0) }
        focus.restore()
    }

    func leave() { lastInput = date }
    func comeBack() { lastInput = nil }

    /// Lets time pass, firing wake-ups when they are due.
    func pass(minutes: Double) {
        let target = date + minutes * 60
        while let next = pending, next.date <= target {
            date = max(date, next.date)
            pending = nil
            next.fire()
        }
        date = target
    }

    /// Time passes with the screen locked and the Mac awake.
    func lock(minutes: Double) {
        focus.systemWillSleep()
        leave()
        pass(minutes: minutes)
        comeBack()
        focus.systemDidWake()
    }

    /// Time passes with the Mac asleep: nothing fires until it wakes. Then either the timer or the
    /// message that the Mac is awake can come first.
    func sleep(minutes: Double, timerFirst: Bool = false) {
        focus.systemWillSleep()
        date += minutes * 60
        if timerFirst { pass(minutes: 0) }
        focus.systemDidWake()
    }

    var hasPendingWake: Bool { pending != nil }
    var focusSessions: [Session] { history.sessions() }
    var allSessions: [Session] { history.sessions(focusOnly: false) }
    var minutesLeft: Double { focus.engine.remaining(at: date) / 60 }
}

/// Settings that go when the test does. Real ones would leave a file on the Mac for every test.
nonisolated final class MemoryDefaults: UserDefaults, @unchecked Sendable {
    private var values: [String: Any] = [:]

    init() { super.init(suiteName: nil)! }

    override func object(forKey key: String) -> Any? { values[key] }
    override func data(forKey key: String) -> Data? { values[key] as? Data }
    override func set(_ value: Any?, forKey key: String) { values[key] = value }
}
