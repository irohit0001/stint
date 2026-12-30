import Foundation

/// One leg of the work and rest cycle.
nonisolated enum Phase: String, Codable, Sendable, CaseIterable, Hashable {
    case focus, shortBreak, longBreak

    var isBreak: Bool { self != .focus }

    /// Without a planned length, a break is neither short nor long.
    func name(isOpenEnded: Bool) -> String { isOpenEnded && isBreak ? "Break" : name }

    var name: String {
        switch self {
        case .focus: "Focus"
        case .shortBreak: "Short Break"
        case .longBreak: "Long Break"
        }
    }

    var symbol: String {
        switch self {
        case .focus: "timer"
        case .shortBreak: "cup.and.saucer.fill"
        case .longBreak: "figure.walk"
        }
    }
}

/// How long each phase lasts, and how many focus sessions come before the long break.
nonisolated struct Preset: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var focusMinutes: Int
    var shortBreakMinutes: Int
    var longBreakMinutes: Int
    var sessionsPerCycle: Int

    func duration(of phase: Phase) -> TimeInterval {
        switch phase {
        case .focus: TimeInterval(focusMinutes * 60)
        case .shortBreak: TimeInterval(shortBreakMinutes * 60)
        case .longBreak: TimeInterval(longBreakMinutes * 60)
        }
    }

    var summary: String { "\(focusMinutes) / \(shortBreakMinutes) min, \(longBreakMinutes) min after \(sessionsPerCycle)" }

    // Fixed ids, so a second Mac sharing the same history folder agrees on which preset is which.
    static let classic = Preset(id: UUID(uuidString: "5714C000-0000-4000-8000-000000000001")!, name: "Classic", focusMinutes: 25, shortBreakMinutes: 5, longBreakMinutes: 15, sessionsPerCycle: 4)
    static let deep = Preset(id: UUID(uuidString: "5714C000-0000-4000-8000-000000000002")!, name: "Deep Work", focusMinutes: 50, shortBreakMinutes: 10, longBreakMinutes: 30, sessionsPerCycle: 3)
    static let quick = Preset(id: UUID(uuidString: "5714C000-0000-4000-8000-000000000003")!, name: "Quick", focusMinutes: 15, shortBreakMinutes: 3, longBreakMinutes: 10, sessionsPerCycle: 4)
    static let builtIn = [classic, deep, quick]
}
