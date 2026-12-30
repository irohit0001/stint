import AppIntents

/// The actions Stint adds to Shortcuts, Siri and Spotlight.
struct StartFocus: AppIntent {
    static let title: LocalizedStringResource = "Start Focus"
    static let description = IntentDescription("Starts a focus session. Leave the minutes empty to use your usual length.")
    static var parameterSummary: some ParameterSummary {
        Summary("Start focus for \(\.$minutes) minutes") {
            \.$name
            \.$category
            \.$isOpen
        }
    }

    @Parameter(title: "Minutes", inclusiveRange: (1, 180)) var minutes: Int?
    @Parameter(title: "Title") var name: String?
    @Parameter(title: "Category") var category: CategoryEntity?
    @Parameter(title: "Use the stopwatch", description: "Counts up until you stop it, and never rings.", default: false) var isOpen: Bool

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.canInterrupt else { throw IntentProblem.committed }
        focus.start(.focus, minutes: minutes, stopwatch: isOpen, title: name, categoryID: category.map { .some($0.id) })
        return .result(dialog: "Focus \(focus.endTime).")
    }
}

struct StartBreak: AppIntent {
    static let title: LocalizedStringResource = "Start Break"
    static let description = IntentDescription("Starts a break, and saves the focus session if one is running. Leave the minutes empty to use your usual length.")
    static var parameterSummary: some ParameterSummary { Summary("Take a break for \(\.$minutes) minutes") { \.$isOpen } }

    @Parameter(title: "Minutes", inclusiveRange: (1, 180)) var minutes: Int?
    @Parameter(title: "Use the stopwatch", description: "Counts up until you stop it, and never rings.", default: false) var isOpen: Bool

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.canInterrupt else { throw IntentProblem.committed }
        focus.start(.shortBreak, minutes: minutes, stopwatch: isOpen)
        return .result(dialog: "Break \(focus.endTime).")
    }
}

struct PauseTimer: AppIntent {
    static let title: LocalizedStringResource = "Pause Timer"
    static let description = IntentDescription("Pauses the timer.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.engine.status == .running else { throw IntentProblem.notRunning }
        guard focus.canInterrupt else { throw IntentProblem.committed }
        focus.pause()
        return .result(dialog: focus.engine.isStopwatch ? "Paused after \(DurationFormat.short(focus.engine.elapsed(at: .now)))." : "Paused with \(DurationFormat.short(focus.engine.remaining(at: .now))) left.")
    }
}

struct ResumeTimer: AppIntent {
    static let title: LocalizedStringResource = "Resume Timer"
    static let description = IntentDescription("Carries on after a pause.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.engine.status == .paused else { throw IntentProblem.notRunning }
        focus.resume()
        return .result(dialog: "Back on \(focus.endTime).")
    }
}

struct StopTimer: AppIntent {
    static let title: LocalizedStringResource = "Stop Timer"
    static let description = IntentDescription("Ends the session or break and saves what was done.")

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.engine.isActive else { throw IntentProblem.notRunning }
        guard focus.canInterrupt else { throw IntentProblem.committed }
        focus.stop()
        return .result(dialog: "Stopped.")
    }
}

struct AddTime: AppIntent {
    static let title: LocalizedStringResource = "Add Time"
    static let description = IntentDescription("Makes the running session or break longer.")
    static var parameterSummary: some ParameterSummary { Summary("Add \(\.$minutes) minutes to the timer") }

    @Parameter(title: "Minutes", default: 5, inclusiveRange: (1, 120)) var minutes: Int

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let focus = AppModel.ready.focus
        guard focus.engine.isActive else { throw IntentProblem.notRunning }
        guard focus.canExtend else { throw IntentProblem.noEnd }
        focus.extend(minutes: minutes)
        return .result(dialog: "Now \(focus.endTime).")
    }
}

struct GetTimer: AppIntent {
    static let title: LocalizedStringResource = "Get Timer"
    static let description = IntentDescription("Tells what the timer is doing: its phase, title, category and time left.")

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<TimerState> {
        let model = AppModel.ready, engine = model.focus.engine
        let state = TimerState()
        state.phase = engine.phaseName
        state.state = switch engine.status {
        case .idle: "Ready"
        case .running: "Running"
        case .paused: "Paused"
        case .overtime: "Over time"
        }
        state.title = model.focus.title
        state.category = model.history.category(model.focus.categoryID)?.name ?? ""
        state.minutesLeft = Int((engine.remaining(at: .now) / 60).rounded(.up))
        state.minutesSoFar = Int(engine.elapsed(at: .now) / 60)
        state.endsAt = engine.endsAt
        return .result(value: state)
    }
}

struct GetFocusTime: AppIntent {
    static let title: LocalizedStringResource = "Get Focus Time"
    static let description = IntentDescription("Adds up your focus time, in minutes.")
    static var parameterSummary: some ParameterSummary { Summary("Get focus time for \(\.$period)") { \.$category } }

    @Parameter(title: "Period", default: .today) var period: Period
    @Parameter(title: "Category") var category: CategoryEntity?

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let interval = period.interval()
        let seconds = AppModel.ready.history.sessions(from: interval.start, to: interval.end, category: category?.id).reduce(0) { $0 + $1.active }
        return .result(value: Int(seconds / 60), dialog: "\(DurationFormat.short(seconds)) of focus.")
    }
}

struct LogSession: AppIntent {
    static let title: LocalizedStringResource = "Log Focus Session"
    static let description = IntentDescription("Adds a session you did away from the timer. Leave the start empty if you have just finished.")
    static var parameterSummary: some ParameterSummary {
        Summary("Log \(\.$minutes) minutes of \(\.$name)") {
            \.$start
            \.$category
        }
    }

    @Parameter(title: "Title") var name: String
    @Parameter(title: "Minutes", default: 25, inclusiveRange: (1, 720)) var minutes: Int
    @Parameter(title: "Started") var start: Date?
    @Parameter(title: "Category") var category: CategoryEntity?

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        let model = AppModel.ready, length = TimeInterval(minutes * 60)
        let began = start ?? .now - length
        let session = Session(phase: .focus, title: String(name.prefix(200)), categoryID: category?.id, start: began, end: began + length, active: length, planned: length,
                              completed: true, updated: .now, device: model.history.device)
        model.history.save(session)
        model.calendar.write(session)
        return .result(dialog: "Saved \(DurationFormat.short(length)).")
    }
}

private extension FocusController {
    var endTime: String { engine.isStopwatch ? "until you stop it" : "until \((engine.endsAt ?? .now).formatted(date: .omitted, time: .shortened))" }
}
