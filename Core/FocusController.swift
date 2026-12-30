import Foundation
import Observation

/// Runs the work and rest cycle: owns the timer, writes what was done to the history, and tells
/// the rest of the app what happened. When time is up it keeps counting: only the user ends a phase,
/// unless they asked for the next one to start by itself.
@Observable final class FocusController {
    enum Event: Equatable {
        case started(Phase)
        case paused(automatic: Bool)
        case resumed
        /// Time is up. It keeps counting until the user decides.
        case reachedEnd(Phase)
        /// The user knows time is up and isn't done yet.
        case keptGoing(Phase)
        /// Past the end, focus stands still while nobody is here. Before it, that is a pause.
        case wentAway, cameBack
        /// A phase closed. `natural` is false when the user ended it. The session is nil if it was too short to keep.
        case finished(Phase, natural: Bool, Session?)
        case nearlyDone(Phase)
        case overtime(Phase, minutes: Int)
        /// Back to idle. Always the last event of a run.
        case stopped
        /// Title, category, note or time left changed.
        case adjusted
    }

    /// What the controller needs from the Mac. Tests pass their own.
    struct Environment {
        var now: () -> Date = { Date() }
        /// Replaces the one pending wake-up. Nil cancels it.
        var wake: (Date?, @escaping () -> Void) -> Void
        /// Seconds since the last key press or mouse move.
        var idleSeconds: () -> TimeInterval = { 0 }
        /// When this Mac last started up.
        var bootTime: () -> Date = { .distantPast }
    }

    private(set) var engine: TimerEngine
    /// Past the end, whether the user has said "not yet".
    private(set) var keepsGoing = false
    /// The focus session that just ended, so a note can still be added to it. Read from the history
    /// each time, because it may have been edited or deleted there.
    var lastFocus: Session? {
        _ = history.revision
        return lastFocusID.flatMap(history.session)
    }
    private var lastFocusID: UUID?
    /// The note being typed about it, until it is saved.
    var noteDraft: String?
    /// Told when a finished session gets a note or a rating.
    @ObservationIgnored var onReflection: ((Session) -> Void)?
    var title = "" { didSet { if title != oldValue { changed() } } }
    private(set) var categoryID: UUID?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let environment: Environment
    @ObservationIgnored private var observers: [(Event) -> Void] = []

    // Moments that need attention. Only the earliest one is ever scheduled.
    @ObservationIgnored private var warnAt: Date?
    @ObservationIgnored private var remindAt: Date?
    @ObservationIgnored private var checkAwayAt: Date?
    @ObservationIgnored private var saveAt: Date?
    /// When a break that is lined up but never started counts as had.
    @ObservationIgnored private var lapsesAt: Date?

    /// Reminders since someone last touched the Mac.
    @ObservationIgnored private var unheard = 0
    /// Asleep or locked, so there is certainly nobody here.
    @ObservationIgnored private var isShut = false
    @ObservationIgnored private var lastActive: Date?

    /// Shorter than this is a false start, not a session.
    static let shortestKept: TimeInterval = 60
    private static let warning: TimeInterval = 120
    private static let goneAfter: TimeInterval = 120
    private static let mostUnheard = 3
    /// Past the end, or without one, only the clock knows how long it has been, so this is the most a crash can lose.
    private static let saveGap: TimeInterval = 300
    /// Longer than this past its end, it wasn't a break: the user went home without stopping it.
    private static let longestOverrun: TimeInterval = 3 * 3600

    init(settings: SettingsStore, history: HistoryStore, environment: Environment) {
        self.settings = settings
        self.history = history
        self.environment = environment
        engine = TimerEngine(planned: settings.prefs.preset.duration(of: .focus))
        settings.onChange { [weak self] old, new in
            guard let self, old.preset != new.preset || old.countsBreaksUp != new.countsBreaksUp || old.warnsBeforeEnd != new.warnsBeforeEnd || old.awayMinutes != new.awayMinutes || old.overtimeReminder != new.overtimeReminder else { return }
            if engine.status == .idle, old.preset != new.preset, !engine.isStopwatch { engine.prepare(engine.phase, duration: new.preset.duration(of: engine.phase)) }
            if engine.status == .idle, old.countsBreaksUp != new.countsBreaksUp, engine.phase.isBreak { lineUp(engine.phase) }
            plan()
            emit(.adjusted)
        }
    }

    func observe(_ observer: @escaping (Event) -> Void) { observers.append(observer) }

    private var prefs: Preferences { settings.prefs }
    private var now: Date { environment.now() }
    private var countsOvertime: Bool {
        prefs.countsOvertime && !(engine.phase.isBreak && engine.overtime(at: now) > Self.longestOverrun)
    }

    /// Past the end of a focus session with nobody here. Before the end, that is a pause.
    var isAway: Bool { engine.awaySince != nil || isShut && prefs.pausesOnSleep && engine.phase == .focus && engine.status == .overtime }

    /// Past the end, whether there are reminders to come. They stop after three that nobody hears.
    var willRemind: Bool { remindAt != nil && unheard < Self.mostUnheard && !isAway }

    /// False while commitment mode holds a focus session in place. It lets go when time is up, which a stopwatch never is.
    var canInterrupt: Bool {
        !(prefs.commitment && engine.phase == .focus && !engine.isStopwatch && (engine.status == .running || engine.status == .paused))
    }

    /// What the main button does to it. Nobody pauses a break they are only timing: they are back.
    var endsOnToggle: Bool { engine.isStopwatch && engine.phase.isBreak && engine.status == .running }

    /// Only an end can be put off.
    var canExtend: Bool { engine.isActive && !engine.isStopwatch }

    /// Whether there is something to move on from. A break can be passed over before it starts.
    var canSkip: Bool { engine.isActive ? canInterrupt : engine.phase.isBreak }

    // MARK: Actions

    /// The main button: start, pause, resume, or move on when time is up.
    func toggle() {
        switch engine.status {
        case .idle: start()
        case .running: endsOnToggle ? stop() : pause()
        case .paused: resume()
        case .overtime: skip()
        }
    }

    func start() {
        guard engine.status == .idle else { return }
        begin()
    }

    /// Starts a given phase right away, closing whatever is running. With the stopwatch it has no end.
    func start(_ phase: Phase, minutes: Int? = nil, stopwatch: Bool = false, title: String? = nil, categoryID: UUID?? = nil) {
        guard canInterrupt else { return }
        if engine.isActive { close(at: now, natural: false, movingOn: phase.isBreak) }
        if let title { self.title = title }
        if let categoryID { pick(categoryID) }
        lineUp(phase, duration: minutes.map { TimeInterval($0) * 60 }, stopwatch: stopwatch)
        start()
    }

    func pause() {
        guard canInterrupt else { return }
        pause(at: now, automatic: false)
    }

    func resume() {
        guard engine.status == .paused else { return }
        engine.resume(at: now)
        settle(.resumed)
    }

    /// The user was working all along, only not at the Mac: the time away counts after all.
    func countTimeAway() {
        guard engine.status == .paused else { return }
        engine.undoPause()
        settle(.resumed)
    }

    /// The answer "not yet" when time is up, and at every reminder.
    func keepGoing() {
        guard engine.status == .overtime else { return }
        engine.comeBack(at: now)      // whoever says so is here
        (keepsGoing, unheard) = (true, 0)
        remindAt = nil      // the next reminder is a full gap away
        settle(.keptGoing(engine.phase))
    }

    /// Ends this phase and moves on: focus to its break, a break to the next focus session.
    func skip() {
        guard canSkip else { return }
        guard engine.isActive else { return passOver() }
        close(at: now, natural: engine.status == .overtime, movingOn: true)
        begin()
    }

    /// Ends this phase, keeps what was done, and goes back to idle. After a full focus session the break is next.
    func stop() {
        guard engine.isActive, canInterrupt else { return }
        close(at: now, natural: engine.status == .overtime, movingOn: false)
        settle(.stopped)
    }

    /// Goes back to idle and keeps nothing.
    func discard() {
        guard engine.isActive, canInterrupt else { return }
        lineUp(.focus)
        settle(.stopped)
    }

    func extend(minutes: Int) {
        guard !engine.isStopwatch else { return }
        engine.extend(by: TimeInterval(minutes) * 60, at: now, countingOvertime: countsOvertime)
        settle(.adjusted)
    }

    func setRemaining(_ seconds: TimeInterval) {
        guard !engine.isStopwatch, engine.status == .idle || canInterrupt || seconds >= engine.remaining(at: now) else { return }
        engine.setRemaining(seconds, at: now, countingOvertime: countsOvertime)
        settle(.adjusted)
    }

    /// Switches category, along with its durations if it has its own.
    func pick(_ id: UUID?) {
        categoryID = id
        if let preset = history.category(id)?.presetID, prefs.presets.contains(where: { $0.id == preset }) { settings.prefs.presetID = preset }
        changed()
    }

    /// Chooses what comes next while nothing is running. The stopwatch stays, unless it was only there because breaks use it.
    func prepare(_ phase: Phase) {
        guard engine.status == .idle else { return }
        lineUp(phase, stopwatch: engine.isStopwatch && !(engine.phase.isBreak && prefs.countsBreaksUp))
        settle(.adjusted)
    }

    /// Switches between the timer and the stopwatch. What is running already can only lose its end.
    func useStopwatch(_ wanted: Bool) {
        guard wanted != engine.isStopwatch else { return }
        if engine.status == .idle {
            let phase = engine.phase
            engine.prepare(phase, duration: wanted ? TimerEngine.noEnd : prefs.preset.duration(of: phase))
        } else {
            guard wanted, canInterrupt else { return }
            engine.removeEnd(at: now, countingOvertime: countsOvertime)
        }
        settle(.adjusted)
    }

    /// Leaves out a break that never started.
    private func passOver() {
        lineUp(.focus)
        settle(.adjusted)
    }

    private func lineUp(_ phase: Phase, duration: TimeInterval? = nil, stopwatch: Bool = false) {
        // Going on without the long break still ends its cycle.
        if phase == .focus, engine.finishedInCycle >= prefs.preset.sessionsPerCycle { engine.resetCycle() }
        let isOpen = stopwatch || duration == nil && phase.isBreak && prefs.countsBreaksUp
        engine.prepare(phase, duration: isOpen ? TimerEngine.noEnd : min(TimerEngine.longest, max(TimerEngine.shortest, duration ?? prefs.preset.duration(of: phase))))
    }

    // MARK: Looking back

    func rate(_ rating: Rating?) { amendLast { $0.rating = rating } }

    func saveNote() {
        guard let noteDraft else { return }
        self.noteDraft = nil
        amendLast { $0.note = noteDraft }
    }

    /// Done with the last session. Keeps what was typed about it.
    func dismissReflection() {
        saveNote()
        lastFocusID = nil
    }

    private func amendLast(_ change: (inout Session) -> Void) {
        guard let old = lastFocus else { return }
        var new = old
        change(&new)
        guard new != old else { return }
        history.save(new, now: now)
        onReflection?(new)
    }

    // MARK: The Mac's own events

    /// The Mac sleeps, locks or switches user. Focus stops counting until the user is back.
    func systemWillSleep() {
        let wasAway = isAway
        isShut = true
        guard engine.phase == .focus, prefs.pausesOnSleep else { return }
        pause(at: now, automatic: true)
        if isAway, !wasAway {
            if countsOvertime { engine.leave(at: now) }
            settle(.wentAway)
        }
    }

    /// Someone is back at the Mac: it is awake and unlocked.
    func systemDidWake() {
        let wasAway = isAway
        isShut = false
        if wasAway {
            engine.comeBack(at: now)
            settle(.cameBack)
        }
        wakeUp()      // for whatever was due in the meantime
    }

    /// Quitting ends the session and keeps what was done.
    func applicationWillQuit() {
        saveNote()
        guard engine.isActive else { return }
        close(at: now, natural: false, movingOn: false)
        settle(.stopped)
    }

    // MARK: Time passing

    /// Called at the planned wake-up. Looks at everything that may be due, in order.
    private func wakeUp() {
        let date = now
        if engine.reachEnd(at: date) {
            let phase = engine.phase, end = engine.endsAt!
            let startsNext = phase == .focus ? prefs.startsBreaks : prefs.startsFocus && !isShut && environment.idleSeconds() < Self.goneAfter
            // Back-to-back phases only make sense if the end was just now.
            if startsNext, date.timeIntervalSince(end) < 90 {
                close(at: end, natural: true, movingOn: true)
                begin()
            } else {
                if isAway, countsOvertime { engine.leave(at: end) }      // a Shortcut started it behind the lock screen
                settle(.reachedEnd(phase))
            }
            return
        }
        if let warnAt, date >= warnAt {
            self.warnAt = nil
            emit(.nearlyDone(engine.phase))
        }
        if let remindAt, date >= remindAt, engine.status == .overtime {
            let late = date.timeIntervalSince(remindAt)
            self.remindAt = remindAt + ((late / reminderGap).rounded(.down) + 1) * reminderGap
            unheard = environment.idleSeconds() < reminderGap ? 1 : unheard + 1
            // Not for the ones missed while asleep, nor for focus time that stands still because nobody is here.
            if late < 90, unheard <= Self.mostUnheard, !isAway {
                emit(.overtime(engine.phase, minutes: Int((engine.overtime(at: date) / 60).rounded())))
            } else if unheard == Self.mostUnheard {
                emit(.adjusted)      // that was the last one, so nothing has to stay awake for the next
            }
        }
        if let saveAt, date >= saveAt {
            persist()
            self.saveAt = date + Self.saveGap
        }
        if let checkAwayAt, date >= checkAwayAt { checkAway(at: date) }
        if let lapsesAt, date >= lapsesAt { return passOver() }
        schedule()
    }

    /// Focus without a key press or mouse move for as long as the user set isn't counted. Back-dated to the last one.
    private func checkAway(at date: Date) {
        // Behind a locked screen nobody is here, whenever the last key press was. Unlocking brings them back.
        if isShut, prefs.pausesOnSleep { return checkAwayAt = nil }
        let idle = environment.idleSeconds(), limit = TimeInterval(prefs.awayMinutes * 60)
        let left = idle >= limit
        if engine.status == .running {
            guard left else { return checkAwayAt = date + (limit - idle) }
            pause(at: max(date - idle, engine.pauses.last?.end ?? engine.startedAt ?? date), automatic: true)
        } else {
            let wasAway = engine.awaySince != nil
            if left { engine.leave(at: date - idle) } else { engine.comeBack(at: date - idle) }
            if left != wasAway { settle(left ? .wentAway : .cameBack) }
            checkAwayAt = date + (left ? 60 : limit - idle)
        }
    }

    private var reminderGap: TimeInterval { TimeInterval(max(1, prefs.overtimeReminder) * 60) }

    private func begin() {
        if engine.phase == .focus { dismissReflection() }
        // A cycle left half done this morning should not decide this afternoon's breaks.
        if let lastActive, now.timeIntervalSince(lastActive) > 3 * 3600 { engine.resetCycle() }
        engine.start(at: now)
        settle(.started(engine.phase))
    }

    private func pause(at date: Date, automatic: Bool) {
        guard engine.status == .running else { return }
        engine.pause(at: date)
        settle(.paused(automatic: automatic))
    }

    /// Writes the phase to the history and lines up the next one. Leaves the timer idle.
    private func close(at date: Date, natural: Bool, movingOn: Bool) {
        guard let done = engine.finish(at: date, countingOvertime: countsOvertime, keepsCycle: movingOn, preset: prefs.preset) else { return }
        if engine.phase.isBreak { lineUp(engine.phase) }      // it may be one for the stopwatch
        var session: Session?
        if done.active >= Self.shortestKept {
            let kept = Session(
                phase: done.phase, title: done.phase == .focus ? title : "", categoryID: done.phase == .focus ? categoryID : nil,
                start: done.start, end: done.end, active: done.active, planned: done.planned, completed: done.completed,
                pauses: done.pauses, updated: now, device: history.device)
            history.save(kept, now: now)
            session = kept
            if kept.phase == .focus { lastFocusID = kept.id }
        }
        lastActive = done.end
        emit(.finished(done.phase, natural: natural, session))
    }

    // MARK: Bookkeeping

    private func settle(_ event: Event) {
        plan()
        persist()
        emit(event)
    }

    private func changed() {
        persist()
        emit(.adjusted)
    }

    private func emit(_ event: Event) { for observer in observers { observer(event) } }

    /// Works out the moments that matter for the current state.
    private func plan() {
        let date = now, isOver = engine.status == .overtime
        warnAt = nil
        if prefs.warnsBeforeEnd, engine.phase == .focus, engine.status == .running, let end = engine.endsAt, end - Self.warning > date { warnAt = end - Self.warning }
        let watches = prefs.awayMinutes > 0 && engine.phase == .focus && (engine.status == .running || isOver && countsOvertime)
        checkAwayAt = watches ? date + TimeInterval(prefs.awayMinutes * 60) : nil
        if !watches, !isShut { engine.comeBack(at: date) }      // or nobody would notice the return
        saveAt = isOver && !isAway || engine.isStopwatch && engine.status == .running ? date + Self.saveGap : nil
        remindAt = isOver && prefs.overtimeReminder > 0 ? remindAt ?? date + reminderGap : nil
        lapsesAt = engine.status == .idle && engine.phase.isBreak ? date + (engine.isStopwatch ? prefs.preset.duration(of: engine.phase) : engine.planned) : nil
        if !isOver { (keepsGoing, unheard) = (false, 0) }
        schedule()
    }

    private func schedule() {
        let next = [engine.status == .running ? engine.endsAt : nil, warnAt, remindAt, checkAwayAt, saveAt, lapsesAt].compactMap { $0 }.min()
        environment.wake(next) { [weak self] in self?.wakeUp() }
    }

    // MARK: Surviving a crash

    private struct Saved: Codable {
        var engine: TimerEngine
        var title: String
        var categoryID: UUID?
        var lastActive: Date?
        var date: Date?
    }

    private static let key = "timer"

    private func persist() {
        let saved = Saved(engine: engine, title: title, categoryID: categoryID, lastActive: lastActive, date: now)
        settings.defaults.set(try? JSONEncoder().encode(saved), forKey: Self.key)
    }

    /// Picks up where the last run left off. Called once at launch, when everyone who cares is listening:
    /// a session that outlived a crash brings its blocking and sound back with it, and one that ran out
    /// in the meantime still waits for the user.
    func restore() {
        guard let data = settings.defaults.data(forKey: Self.key), let saved = try? JSONDecoder().decode(Saved.self, from: data) else { return }
        engine = saved.engine
        categoryID = saved.categoryID
        lastActive = saved.lastActive
        title = saved.title
        let date = now
        if engine.status == .idle {
            lineUp(.focus)
            settle(.adjusted)
        } else if let started = engine.startedAt, environment.bootTime() > started {
            // The Mac went down mid-session: count up to the restart at most.
            let last = engine.status == .overtime || engine.isStopwatch ? saved.date : engine.endsAt
            close(at: min(last ?? date, environment.bootTime()), natural: false, movingOn: false)
            lineUp(.focus)
            settle(.stopped)
        } else if engine.reachEnd(at: date) || engine.status == .overtime {
            // Nobody knows what happened while Stint was gone, so that isn't focus.
            if engine.phase == .focus, countsOvertime {
                engine.leave(at: saved.date ?? date)
                engine.comeBack(at: date)
            }
            settle(.reachedEnd(engine.phase))
        } else {
            settle(engine.status == .running ? .resumed : .adjusted)
        }
    }
}
