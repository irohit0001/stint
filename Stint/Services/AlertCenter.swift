import AppKit
import Observation

/// Makes sure the end of a phase is noticed, the way a kitchen timer does: it rings, and a popup waits for an answer.
/// Both are Stint's own. A Focus mode would silence a notification, and a real Live Activity needs an app in the Dock.
@Observable final class AlertCenter {
    enum Card: Equatable {
        /// Time is up. What now?
        case timeUp
        /// The same, made small once the user keeps going.
        case over
        /// Focus is paused because nobody was here.
        case away
        case nearlyDone
        /// What was just logged, and what comes now.
        case logged(String, next: String)
    }

    fileprivate(set) var card: Card?
    let ringer = Ringer()
    @ObservationIgnored let popup = Popup()
    @ObservationIgnored private let focus: FocusController
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var isPanelOpen = false
    /// What the user has not answered yet: `.timeUp` from the end of a phase until the next begins, or `.away`.
    @ObservationIgnored private var question: Card?
    /// The phase that just ran out, for the note about what was logged.
    @ObservationIgnored private var ended: (phase: Phase, session: Session?)?
    /// Keeps the Mac from falling asleep before a break has rung, reminders included. The display still turns off.
    @ObservationIgnored private(set) var awake: (any NSObjectProtocol)?

    init(focus: FocusController, settings: SettingsStore, history: HistoryStore) {
        self.focus = focus
        self.settings = settings
        self.history = history
        focus.observe { [weak self] in self?.handle($0) }
        settings.onChange { [weak self] old, new in if old.pausesOnSleep != new.pausesOnSleep { self?.stayAwake() } }
    }

    private func handle(_ event: FocusController.Event) {
        stayAwake()
        switch event {
        case .reachedEnd(let phase):
            question = .timeUp
            // Long over means the Mac was asleep, and whoever woke it is looking at the popup already.
            if focus.engine.overtime(at: .now) < 90 { ring(phase, untilAnswered: settings.prefs.ringsUntilAnswered) }
            show(.timeUp)
            announce(phase == .focus ? "Focus time is up" : "Break is over")
        case .keptGoing:
            ringer.stop()
            show(.over)
        case .overtime(let phase, let minutes):
            // Someone who said "not yet" gets a nudge, not another alarm.
            ring(phase, untilAnswered: settings.prefs.ringsUntilAnswered && !focus.keepsGoing)
            show(.timeUp, for: focus.keepsGoing ? 20 : nil)
            announce("\(minutes) minutes over")
        case .nearlyDone:
            show(.nearlyDone, for: 10)
            announce("2 minutes left")
        case .paused(let automatic):
            question = automatic ? .away : nil
            show(question)
        case .finished(let phase, let natural, let session):
            ended = natural || session?.isStopwatch == true ? (phase, session) : nil
        case .started, .stopped:
            let answered = question == .timeUp || ended?.session?.isStopwatch == true      // only the user stops a stopwatch
            question = nil
            ringer.stop()
            guard let ended else { return show(nil) }
            self.ended = nil
            // The next phase began by itself, so this is the first the user hears of it.
            if !answered { ring(ended.phase, untilAnswered: false) }
            show(note(about: ended.phase, ended.session), for: answered ? 4 : 10)
        case .resumed:
            question = nil
            show(nil)
        case .wentAway, .cameBack:
            break
        case .adjusted:
            // Time was added, so it isn't up any more, or not as soon.
            guard question == .timeUp || card == .nearlyDone, focus.engine.status != .overtime else { return }
            question = nil
            ringer.stop()
            show(nil)
        }
    }

    private func note(about phase: Phase, _ session: Session?) -> Card {
        let length = DurationFormat.short(session?.active ?? 0), engine = focus.engine
        let until = engine.endsAt?.formatted(date: .omitted, time: .shortened) ?? ""
        let next = switch (engine.status, engine.phase) {
        case (.running, _) where engine.isStopwatch: "\(engine.phaseName), counting up"
        case (.running, .focus): "Focus until \(until)"
        case (.running, _): "Break until \(until)"
        default: "\(DurationFormat.short(history.sessions(from: Calendar.current.startOfDay(for: .now)).reduce(0) { $0 + $1.active })) of focus today"
        }
        return .logged(phase == .focus ? "\(length) of focus logged" : "\(length) break logged", next: next)
    }

    // MARK: Answers

    /// The small popup was clicked.
    func open() { show(.timeUp) }

    /// The panel under the menu bar shows the same and more, so the popup makes way for it.
    /// Closing it without an answer means "not yet".
    func panel(isOpen: Bool) {
        isPanelOpen = isOpen
        ringer.stop()
        if !isOpen, question == .timeUp { focus.keepGoing() } else { show(isOpen ? nil : question) }
    }

    /// Someone who locks the Mac has heard it. A Mac that locks because nobody touched it says nothing about that.
    func macIsLocking() { if Machine.idleSeconds() < 5 { ringer.stop() } }

    // MARK: Showing and ringing

    private func show(_ new: Card?, for seconds: Double? = nil) {
        expiry?.cancel()
        expiry = nil
        popup.change(to: isPanelOpen ? nil : new) { card = isPanelOpen ? nil : new }
        guard let seconds, new != nil else { return }
        expiry = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self else { return }
            show(focus.engine.status == .overtime ? .over : nil)
        }
    }

    private func ring(_ phase: Phase, untilAnswered: Bool) { play(phase == .focus ? settings.prefs.focusRing : settings.prefs.breakRing, untilAnswered: untilAnswered) }

    /// Also used by Settings, to hear a sound.
    func play(_ name: String, untilAnswered: Bool = false) { ringer.play(name, volume: Paths.isTestRun ? 0 : settings.prefs.soundVolume, ringing: untilAnswered) }

    private func stayAwake() {
        // A locked or sleeping Mac pauses focus, so only a break has to outlast one, unless the user turned that off.
        let engine = focus.engine
        let wanted = !engine.isStopwatch && (engine.phase.isBreak || !settings.prefs.pausesOnSleep) && (engine.status == .running || engine.status == .overtime && focus.willRemind)
        if wanted, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .idleSystemSleepDisabled, reason: "To ring when time is up")
        } else if !wanted, let awake {
            ProcessInfo.processInfo.endActivity(awake)
            self.awake = nil
        }
    }

    /// For VoiceOver.
    private func announce(_ text: String) {
        NSAccessibility.post(element: NSApp!, notification: .announcementRequested, userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
    }
}
