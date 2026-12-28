import AppIntents

/// Ready to use in Siri and Spotlight, without making a shortcut first.
struct StintShortcuts: AppShortcutsProvider {
    static let shortcutTileColor: ShortcutTileColor = .orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartFocus(), phrases: ["Start focus in \(.applicationName)", "Start a \(.applicationName) session", "Focus with \(.applicationName)"], shortTitle: "Start Focus", systemImageName: "timer")
        AppShortcut(intent: StartBreak(), phrases: ["Take a break with \(.applicationName)", "Start a break in \(.applicationName)"], shortTitle: "Start Break", systemImageName: "cup.and.saucer")
        AppShortcut(intent: PauseTimer(), phrases: ["Pause \(.applicationName)"], shortTitle: "Pause", systemImageName: "pause")
        AppShortcut(intent: ResumeTimer(), phrases: ["Resume \(.applicationName)", "Carry on with \(.applicationName)"], shortTitle: "Resume", systemImageName: "play")
        AppShortcut(intent: StopTimer(), phrases: ["Stop \(.applicationName)"], shortTitle: "Stop", systemImageName: "stop")
        AppShortcut(intent: AddTime(), phrases: ["Add time in \(.applicationName)", "Give me more time in \(.applicationName)"], shortTitle: "Add 5 Minutes", systemImageName: "goforward.5")
        AppShortcut(intent: GetFocusTime(), phrases: ["How long did I focus in \(.applicationName)", "Get my \(.applicationName) focus time"], shortTitle: "Focus Time Today", systemImageName: "chart.bar")
    }
}

/// A filter for the Mac's own Focus modes, in System Settings under Focus.
struct FocusFilter: SetFocusFilterIntent {
    static let title: LocalizedStringResource = "Set Up Timer"
    static let description: IntentDescription? = "Choose what Stint uses while this Focus is on. It goes back afterwards."

    @Parameter(title: "Durations") var durations: DurationsEntity?
    @Parameter(title: "Category") var category: CategoryEntity?
    @Parameter(title: "Start a focus session", default: false) var starts: Bool

    var displayRepresentation: DisplayRepresentation {
        let parts = [durations?.name, category?.name, starts ? "starts a session" : nil].compactMap { $0 }
        return DisplayRepresentation(title: "Set Up Timer", subtitle: "\(parts.isEmpty ? "No changes" : parts.joined(separator: ", "))")
    }

    @MainActor func perform() async throws -> some IntentResult {
        AppModel.ready.applyFilter(preset: durations?.id, category: category?.id, starts: starts)
        return .result()
    }
}
