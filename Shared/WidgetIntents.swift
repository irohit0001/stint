import AppIntents
import SwiftUI

/// What the buttons in widgets and Control Center do. The widgets carry these intents, but the system
/// always runs them in the app, which fills in `perform` before anything else.
enum AppLink {
    enum Command { case toggle, skip, setRunning(Bool) }
    static var perform: (Command) -> Void = { _ in }
}

struct ToggleTimer: AppIntent {
    static let title: LocalizedStringResource = "Start or Pause Timer"
    static let description = IntentDescription("Starts the timer, pauses it or carries on, whichever comes next.")
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @MainActor func perform() async throws -> some IntentResult {
        AppLink.perform(.toggle)
        return .result()
    }
}

struct SkipPhase: AppIntent {
    static let title: LocalizedStringResource = "Skip to Next"
    static let description = IntentDescription("Ends a focus session and starts its break, or ends a break and starts the next session.")
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @MainActor func perform() async throws -> some IntentResult {
        AppLink.perform(.skip)
        return .result()
    }
}

/// The Control Center switch.
struct SetTimerRunning: SetValueIntent {
    static let title: LocalizedStringResource = "Turn Timer On or Off"
    static let isDiscoverable = false
    static let allowedExecutionTargets: IntentExecutionTargets = .main

    @Parameter(title: "Running") var value: Bool

    @MainActor func perform() async throws -> some IntentResult {
        AppLink.perform(.setRunning(value))
        return .result()
    }
}

extension Palette {
    var color: Color {
        switch self {
        case .red: .red
        case .orange: .orange
        case .yellow: .yellow
        case .green: .green
        case .mint: .mint
        case .teal: .teal
        case .cyan: .cyan
        case .blue: .blue
        case .indigo: .indigo
        case .purple: .purple
        case .pink: .pink
        case .brown: .brown
        case .gray: .gray
        }
    }
}

extension Phase {
    /// Focus takes the colour of its category. Breaks are always green, so a glance tells them apart.
    func tint(_ palette: Palette?) -> Color { self == .focus ? palette?.color ?? .orange : .green }
}
