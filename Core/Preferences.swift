import Foundation
import Observation

nonisolated struct BlockedApp: Codable, Hashable, Sendable, Identifiable {
    var id: String          // bundle identifier
    var name: String
}

nonisolated struct HotKey: Codable, Hashable, Sendable {
    var keyCode: UInt32
    var modifiers: UInt32   // Carbon modifier mask
    var label: String       // the key as printed on the keyboard
}

/// Moments other tools can hook into, by Shortcut or by script.
nonisolated enum Hook: String, Codable, Sendable, CaseIterable, Hashable {
    case focusStart = "focus-start"
    case focusEnd = "focus-end"
    case breakStart = "break-start"
    case breakEnd = "break-end"
    case pause, resume, stop

    var name: String {
        switch self {
        case .focusStart: "Focus starts"
        case .focusEnd: "Focus ends"
        case .breakStart: "Break starts"
        case .breakEnd: "Break ends"
        case .pause: "Timer pauses"
        case .resume: "Timer resumes"
        case .stop: "Timer stops"
        }
    }
}

nonisolated enum HotKeyAction: String, Codable, Sendable, CaseIterable, Hashable {
    case toggle, skip, stop, extend, openBreak = "open-break", panel

    var name: String {
        switch self {
        case .toggle: "Start or pause"
        case .skip: "Skip to next"
        case .stop: "Stop"
        case .extend: "Add 5 minutes"
        case .openBreak: "Start a break with the stopwatch"
        case .panel: "Show the timer"
        }
    }
}

nonisolated struct Preferences: Codable, Equatable, Sendable {
    enum MenuBarStyle: String, Codable, Sendable, CaseIterable { case icon, minutes, seconds }
    enum ListMode: String, Codable, Sendable, CaseIterable { case block, allow }
    enum Ambience: String, Codable, Sendable, CaseIterable { case none, ticking, brown, rain, waves }

    // Timer
    var presets = Preset.builtIn
    var presetID = Preset.classic.id
    /// Off, so that only the user ends a phase.
    var startsBreaks = false
    var startsFocus = false
    /// Off, a phase is saved at its planned length however long it ran over.
    var countsOvertime = true
    /// Breaks are timed with the stopwatch: no set length, and no ring at the end.
    var countsBreaksUp = false
    /// Minutes between "you're over time" reminders. 0 turns them off.
    var overtimeReminder = 5
    var warnsBeforeEnd = false
    var pausesOnSleep = true
    /// Pause after this many minutes without keyboard or mouse. 0 turns it off.
    var awayMinutes = 0
    var commitment = false
    var dailyGoalMinutes = 120

    // Menu bar and windows
    var menuBarStyle = MenuBarStyle.minutes
    var keepsDockIcon = false

    // Alerts
    var focusRing = "Radial"
    var breakRing = "Radial"
    var ringsUntilAnswered = true
    var soundVolume = 0.8
    var fullScreenBreak = false
    var asksForReflection = true
    var ambience = Ambience.none
    var ambienceVolume = 0.4

    // Blocking
    var blocksApps = false
    var blockedApps: [BlockedApp] = []
    var quitsBlockedApps = false
    var blocksSites = false
    var siteMode = ListMode.block
    var blockedSites: [String] = []
    var allowedSites: [String] = []

    // Calendar
    var calendarID: String?
    var showsEvents = false

    // Automation. Keys are `Hook` and `HotKeyAction` raw values.
    var shortcuts: [String: String] = [:]
    var runsScripts = false
    var hotKeys: [String: HotKey] = [:]

    // Slack
    var slackEnabled = false
    var slackText = "Focusing"
    var slackEmoji = ":tomato:"
    var slackSnoozes = true

    var preset: Preset { presets.first { $0.id == presetID } ?? presets.first ?? .classic }

    /// Reads saved settings over the defaults, so a setting added in a later version
    /// starts at its default instead of making the whole file unreadable.
    static func decode(_ saved: Data?) -> Preferences {
        let fallback = Preferences()
        guard let saved,
              let defaults = try? JSONEncoder().encode(fallback),
              let base = try? JSONSerialization.jsonObject(with: defaults) as? [String: Any],
              let stored = try? JSONSerialization.jsonObject(with: saved) as? [String: Any]
        else { return fallback }
        func read(_ values: [String: Any]) -> Preferences? {
            (try? JSONSerialization.data(withJSONObject: values)).flatMap { try? JSONDecoder().decode(Preferences.self, from: $0) }
        }
        if let all = read(base.merging(stored) { _, new in new }) { return all }
        // Something in there can't be read. Only that goes back to its default, not every setting.
        var kept = base
        for (key, value) in stored {
            var trial = kept
            trial[key] = value
            if read(trial) != nil { kept = trial }
        }
        return read(kept) ?? fallback
    }
}

@Observable final class SettingsStore {
    var prefs: Preferences {
        didSet {
            guard prefs != oldValue else { return }
            defaults.set(try? JSONEncoder().encode(prefs), forKey: Self.key)
            for observer in observers { observer(oldValue, prefs) }
        }
    }

    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored private var observers: [(Preferences, Preferences) -> Void] = []
    private static let key = "preferences"

    init(defaults: UserDefaults) {
        self.defaults = defaults
        prefs = .decode(defaults.data(forKey: Self.key))
    }

    /// Called after every change with the old and new values.
    func onChange(_ observer: @escaping (Preferences, Preferences) -> Void) { observers.append(observer) }
}
