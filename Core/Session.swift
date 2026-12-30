import Foundation

nonisolated enum Rating: Int, Codable, Sendable, CaseIterable, Hashable {
    case distracted = 1, okay, focused

    var name: String {
        switch self {
        case .distracted: "Distracted"
        case .okay: "Okay"
        case .focused: "Focused"
        }
    }

    var symbol: String {
        switch self {
        case .distracted: "cloud.rain"
        case .okay: "cloud.sun"
        case .focused: "sun.max"
        }
    }
}

/// A finished focus session or break, as kept in the history.
nonisolated struct Session: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var phase: Phase
    var title = ""
    var categoryID: UUID?
    var start: Date
    var end: Date
    /// Seconds on the clock, pauses left out.
    var active: TimeInterval
    var planned: TimeInterval
    /// Reached its planned length, rather than being ended early.
    var completed: Bool
    var pauses: [Pause] = []
    var note = ""
    var rating: Rating?
    var updated: Date
    var device: String
    var deleted = false

    /// Started without a time limit, so it had no planned length.
    var isOpenEnded: Bool { planned == TimerEngine.noEnd }
    var phaseName: String { phase.name(isOpenEnded: isOpenEnded) }

    /// When it was actually worked on: from start to end, without the pauses of at least this length.
    func stretches(withoutPausesOf shortest: TimeInterval = 0) -> [DateInterval] {
        var result: [DateInterval] = [], cursor = start
        for pause in pauses.sorted(by: { $0.start < $1.start }) where pause.duration >= shortest {
            guard let back = pause.end, back > cursor, pause.start < end else { continue }
            if pause.start > cursor { result.append(DateInterval(start: cursor, end: pause.start)) }
            cursor = back
        }
        if cursor < end { result.append(DateInterval(start: cursor, end: end)) }
        return result.isEmpty ? [DateInterval(start: start, end: max(start, end))] : result
    }
}

nonisolated struct Category: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var color: Palette
    /// Durations to switch to when this category is picked.
    var presetID: UUID?
    var order: Int
    var updated: Date
    var deleted = false

    /// Fixed ids, so two Macs that both start fresh do not end up with doubles after a sync.
    static var starters: [Category] {
        [("5714A000-0000-4000-8000-000000000001", "Work", Palette.blue), ("5714A000-0000-4000-8000-000000000002", "Study", .teal), ("5714A000-0000-4000-8000-000000000003", "Personal", .pink)]
            .enumerated().map { index, item in
                Category(id: UUID(uuidString: item.0)!, name: item.1, color: item.2, order: index, updated: .distantPast)
            }
    }
}

/// Names of the system colours, so categories follow light and dark mode by themselves.
nonisolated enum Palette: String, Codable, Sendable, CaseIterable, Hashable {
    case red, orange, yellow, green, mint, teal, cyan, blue, indigo, purple, pink, brown, gray
}
