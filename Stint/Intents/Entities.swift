import AppIntents

/// Categories and durations, as Shortcuts and the Focus filter pick them.
nonisolated struct CategoryEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Category"
    static let defaultQuery = CategoryQuery()

    let id: UUID
    let name: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

nonisolated struct CategoryQuery: EntityQuery {
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @MainActor func entities(for ids: [UUID]) async throws -> [CategoryEntity] { try await suggestedEntities().filter { ids.contains($0.id) } }
    @MainActor func suggestedEntities() async throws -> [CategoryEntity] { AppModel.ready.history.categories.map { CategoryEntity(id: $0.id, name: $0.name) } }
}

nonisolated struct DurationsEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Durations"
    static let defaultQuery = DurationsQuery()

    let id: UUID
    let name: String
    let summary: String
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)", subtitle: "\(summary)") }
}

nonisolated struct DurationsQuery: EntityQuery {
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @MainActor func entities(for ids: [UUID]) async throws -> [DurationsEntity] { try await suggestedEntities().filter { ids.contains($0.id) } }
    @MainActor func suggestedEntities() async throws -> [DurationsEntity] { AppModel.ready.settings.prefs.presets.map { DurationsEntity(id: $0.id, name: $0.name, summary: $0.summary) } }
}

/// The timer right now, for shortcuts that need to know what is running.
struct TimerState: TransientAppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Timer"

    @Property(title: "Phase") var phase: String
    @Property(title: "State") var state: String
    @Property(title: "Title") var title: String
    @Property(title: "Category") var category: String
    @Property(title: "Minutes Left") var minutesLeft: Int
    @Property(title: "Minutes So Far") var minutesSoFar: Int
    @Property(title: "Ends At") var endsAt: Date?

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(phase), \(state)", subtitle: "\(minutesSoFar) minutes so far") }

    init() {
        phase = ""
        state = ""
        title = ""
        category = ""
        minutesLeft = 0
        minutesSoFar = 0
        endsAt = nil
    }
}

nonisolated enum Period: String, AppEnum {
    case today, yesterday, thisWeek, lastWeek, thisMonth, thisYear, allTime

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Period"
    static let caseDisplayRepresentations: [Period: DisplayRepresentation] = [
        .today: "Today", .yesterday: "Yesterday", .thisWeek: "This Week", .lastWeek: "Last Week", .thisMonth: "This Month", .thisYear: "This Year", .allTime: "All Time",
    ]

    func interval(now: Date = .now, calendar: Calendar = .current) -> DateInterval {
        func around(_ unit: Calendar.Component, back: Int = 0) -> DateInterval {
            let day = calendar.date(byAdding: unit, value: -back, to: now) ?? now
            return calendar.dateInterval(of: unit, for: day) ?? DateInterval(start: now, duration: 0)
        }
        return switch self {
        case .today: around(.day)
        case .yesterday: around(.day, back: 1)
        case .thisWeek: around(.weekOfYear)
        case .lastWeek: around(.weekOfYear, back: 1)
        case .thisMonth: around(.month)
        case .thisYear: around(.year)
        case .allTime: DateInterval(start: .distantPast, end: .distantFuture)
        }
    }
}

nonisolated enum IntentProblem: Error, CustomLocalizedStringResourceConvertible {
    case committed, notRunning, noEnd

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .committed: "Commitment mode is on, so this focus session has to finish first."
        case .notRunning: "The timer isn't running."
        case .noEnd: "The stopwatch has no end to move."
        }
    }
}
