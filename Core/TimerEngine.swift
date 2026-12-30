import Foundation

nonisolated struct Pause: Codable, Hashable, Sendable {
    var start: Date
    var end: Date?
    var duration: TimeInterval { end.map { $0.timeIntervalSince(start) } ?? 0 }
}

/// What a phase amounted to once it is over.
nonisolated struct FinishedPhase: Equatable, Sendable {
    var phase: Phase
    var start: Date
    var end: Date
    /// Time on the clock, pauses left out.
    var active: TimeInterval
    var planned: TimeInterval
    var completed: Bool
    var pauses: [Pause]
}

/// The timer as plain data. Nothing here ticks: a running phase is only the moment it will end,
/// so the time left is a subtraction and a waiting timer costs no CPU. Every method takes the
/// current time, which also makes the whole thing testable without waiting.
nonisolated struct TimerEngine: Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case idle, running, paused
        /// The phase reached its end and is waiting for the user, counting up.
        case overtime
    }

    private(set) var phase: Phase = .focus
    private(set) var status: Status = .idle
    /// Planned length, including any time added or taken away since the start. 0 without a time limit.
    private(set) var planned: TimeInterval
    private(set) var startedAt: Date?
    private(set) var endsAt: Date?
    private(set) var pauses: [Pause] = []
    /// When the user left, if they are gone right now. Only used past the planned end; before it, that is a pause.
    private(set) var awaySince: Date?
    /// Focus sessions finished since the last long break.
    private(set) var finishedInCycle = 0
    private var frozenRemaining: TimeInterval?

    /// The planned length of a phase without a time limit.
    static let noEnd: TimeInterval = 0
    static let shortest: TimeInterval = 60
    static let longest: TimeInterval = 180 * 60
    /// Whoever ends a session within two minutes of a pause this long only came back to say it was over.
    static let longPause: TimeInterval = 10 * 60
    private static let goodbye: TimeInterval = 120

    init(planned: TimeInterval) { self.planned = planned }

    // MARK: Reading

    var isActive: Bool { status != .idle }

    /// Counts up until the user stops it. Without a planned end it never runs out, so it never rings either.
    var isOpenEnded: Bool { planned == Self.noEnd }
    var phaseName: String { phase.name(isOpenEnded: isOpenEnded) }
    /// On its way, with nothing to ask yet.
    var isCounting: Bool { status == .running || status == .paused }

    func remaining(at now: Date) -> TimeInterval {
        switch status {
        case .idle: planned
        case .running: max(0, endsAt?.timeIntervalSince(now) ?? 0)
        case .paused: frozenRemaining ?? 0
        case .overtime: 0
        }
    }

    /// Time past the planned end, not counting time away.
    func overtime(at now: Date) -> TimeInterval {
        status == .overtime ? max(0, (awaySince ?? now).timeIntervalSince(endsAt!)) : 0
    }

    func elapsed(at now: Date) -> TimeInterval {
        guard let startedAt else { return 0 }
        guard isOpenEnded else { return max(0, planned - remaining(at: now)) + overtime(at: now) }
        let end = status == .paused ? pauses.last?.start ?? now : now
        return max(0, end.timeIntervalSince(startedAt) - pauses.reduce(0) { $0 + $1.duration })
    }

    /// While it counts, a moment at which the clock shows whole seconds: its end, or without one its start, moved along by its pauses.
    var beat: Date? {
        guard status == .running || status == .overtime else { return nil }
        return endsAt ?? startedAt.map { pauses.reduce($0) { $0 + $1.duration } }
    }

    /// 0 at the start, 1 at the planned end.
    func progress(at now: Date) -> Double {
        planned > 0 ? min(1, max(0, 1 - remaining(at: now) / planned)) : 0
    }

    /// What the clock shows: the time left, the time past the end, or without a limit the time so far.
    func clock(at now: Date) -> String {
        if isOpenEnded { return DurationFormat.clock(elapsed(at: now).rounded(.down)) }
        return status == .overtime ? DurationFormat.over(overtime(at: now)) : DurationFormat.clock(remaining(at: now))
    }

    // MARK: Changing

    /// Shows a phase as the next one up, without starting it.
    mutating func prepare(_ phase: Phase, duration: TimeInterval) {
        let cycle = finishedInCycle
        self = TimerEngine(planned: duration)
        self.phase = phase
        finishedInCycle = cycle
    }

    mutating func start(at now: Date) {
        guard status == .idle else { return }
        status = .running
        startedAt = now
        endsAt = isOpenEnded ? nil : now + planned
    }

    mutating func pause(at now: Date) {
        guard status == .running else { return }
        frozenRemaining = remaining(at: now)
        endsAt = nil
        pauses.append(Pause(start: now))
        status = .paused
    }

    mutating func resume(at now: Date) {
        guard status == .paused else { return }
        pauses[pauses.count - 1].end = now
        endsAt = isOpenEnded ? nil : now + (frozenRemaining ?? 0)
        frozenRemaining = nil
        status = .running
    }

    /// As if it had never been paused.
    mutating func undoPause() {
        guard status == .paused, let since = pauses.popLast()?.start else { return }
        endsAt = isOpenEnded ? nil : since + (frozenRemaining ?? 0)
        frozenRemaining = nil
        status = .running
    }

    /// Takes the time limit away and goes on counting from the time so far.
    mutating func removeEnd(at now: Date, countingOvertime: Bool = true) {
        guard !isOpenEnded else { return }
        comeBack(at: now)
        if status == .overtime, !countingOvertime, now > endsAt! { pauses.append(Pause(start: endsAt!, end: now)) }
        planned = Self.noEnd
        endsAt = nil
        frozenRemaining = nil
        if status == .overtime { status = .running }
    }

    /// Moves the end so that `seconds` are left. Time already worked is kept. Without a time limit there is no end to move.
    mutating func setRemaining(_ seconds: TimeInterval, at now: Date, countingOvertime: Bool = true) {
        guard !isOpenEnded else { return }
        let left = min(Self.longest, max(0, seconds))
        switch status {
        case .idle:
            planned = max(Self.shortest, left)
        case .running:
            planned = elapsed(at: now) + left
            endsAt = now + left
        case .paused:
            planned = elapsed(at: now) + left
            frozenRemaining = left
        case .overtime:
            guard left > 0 else { return }
            // Carries on after the end. If the time since then doesn't count, it becomes a pause.
            comeBack(at: now)
            if countingOvertime { planned += overtime(at: now) } else if now > endsAt! { pauses.append(Pause(start: endsAt!, end: now)) }
            planned += left
            endsAt = now + left
            status = .running
        }
    }

    mutating func extend(by seconds: TimeInterval, at now: Date, countingOvertime: Bool = true) {
        setRemaining(remaining(at: now) + seconds, at: now, countingOvertime: countingOvertime)
    }

    /// The user left. Does nothing before the planned end, or if they are gone already.
    mutating func leave(at date: Date) {
        guard status == .overtime, awaySince == nil else { return }
        awaySince = max(date, endsAt!, pauses.last?.end ?? .distantPast)
    }

    /// Time away becomes a pause, and the end moves along with it, so everything since the end counts again.
    mutating func comeBack(at date: Date) {
        guard let since = awaySince else { return }
        awaySince = nil
        guard date > since else { return }
        pauses.append(Pause(start: since, end: date))
        endsAt! += date.timeIntervalSince(since)
    }

    /// Call when the clock passes `endsAt`. Returns false if the phase is not over yet.
    mutating func reachEnd(at now: Date) -> Bool {
        guard status == .running, let endsAt, now >= endsAt else { return false }
        status = .overtime
        return true
    }

    /// Closes the current phase and lines up the next one, idle. A full focus session is followed by its break.
    /// - Parameters:
    ///   - countingOvertime: whether time past the planned end counts. Time away never does.
    ///   - keepsCycle: true when the user moves on to the break, which makes a session cut short count as well.
    mutating func finish(at now: Date, countingOvertime: Bool = true, keepsCycle: Bool = true, preset: Preset) -> FinishedPhase? {
        guard status != .idle, let startedAt else { return nil }
        _ = reachEnd(at: now)

        let extra = countingOvertime ? overtime(at: now) : 0
        var active = isOpenEnded ? elapsed(at: now) : max(0, planned - remaining(at: now)) + extra
        let completed = remaining(at: now) <= 0.5
        var closedPauses = pauses
        var end = switch status {
        case .overtime: countingOvertime ? awaySince ?? now : endsAt!
        // Ended while paused: the work stopped when the pause began.
        case .paused: closedPauses.removeLast().start
        case .running, .idle: now
        }
        // The same when the pause is only just over, say the next morning. Not if the planned end came in between.
        if let last = closedPauses.last, last.duration >= Self.longPause {
            let since = end.timeIntervalSince(last.end!)
            if since < Self.goodbye, status != .overtime || since <= extra {
                active = max(0, active - since)
                end = last.start
                closedPauses.removeLast()
            }
        }
        let result = FinishedPhase(
            phase: phase, start: startedAt, end: end, active: active, planned: planned,
            completed: completed, pauses: closedPauses)

        // Without a planned end, a session is a full one from the usual length on.
        let isFull = isOpenEnded ? active >= preset.duration(of: .focus) : completed
        var next = Phase.focus
        switch phase {
        case .focus where keepsCycle || isFull:
            finishedInCycle += 1
            next = finishedInCycle >= preset.sessionsPerCycle ? .longBreak : .shortBreak
        case .focus:
            break
        case .shortBreak:
            // The same goes for a long break.
            if isOpenEnded, active >= preset.duration(of: .longBreak) { finishedInCycle = 0 }
        case .longBreak:
            finishedInCycle = 0
        }
        // Whatever break the user took after the last session of a cycle, it ended that cycle.
        if next == .focus, finishedInCycle >= preset.sessionsPerCycle { finishedInCycle = 0 }
        prepare(next, duration: preset.duration(of: next))
        return result
    }

    mutating func resetCycle() { finishedInCycle = 0 }
}
