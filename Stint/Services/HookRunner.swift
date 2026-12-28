import AppKit

/// Runs the user's own Shortcuts and scripts when the timer changes.
final class HookRunner {
    private let settings: SettingsStore
    private let history: HistoryStore
    private let focus: FocusController
    var onFailure: ((String) -> Void)?

    static let scriptsFolder = Paths.support.appending(path: "Scripts", directoryHint: .isDirectory)

    init(focus: FocusController, settings: SettingsStore, history: HistoryStore) {
        self.focus = focus
        self.settings = settings
        self.history = history
        focus.observe { [weak self] event in
            switch event {
            case .started(let phase): self?.run(phase == .focus ? .focusStart : .breakStart)
            case .finished(let phase, _, _): self?.run(phase == .focus ? .focusEnd : .breakEnd)
            case .paused, .wentAway: self?.run(.pause)
            case .resumed, .cameBack: self?.run(.resume)
            case .stopped: self?.run(.stop)
            default: break
            }
        }
    }

    func run(_ hook: Hook) {
        if let name = settings.prefs.shortcuts[hook.rawValue], !name.isEmpty { launch("/usr/bin/shortcuts", ["run", name], label: "The shortcut “\(name)”") }
        guard settings.prefs.runsScripts else { return }
        let details = [focus.title, history.category(focus.categoryID)?.name ?? "", String(Int(focus.engine.planned / 60))]
        for (suffix, tool) in [("scpt", "/usr/bin/osascript"), ("applescript", "/usr/bin/osascript"), ("sh", "/bin/zsh")] {
            let file = Self.scriptsFolder.appending(path: "\(hook.rawValue).\(suffix)")
            if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) { launch(tool, [file.path(percentEncoded: false)] + details, label: "The script \(file.lastPathComponent)") }
        }
    }

    private func launch(_ tool: String, _ arguments: [String], label: String) {
        let process = Process()
        process.executableURL = URL(filePath: tool)
        process.arguments = arguments
        process.environment = ProcessInfo.processInfo.environment.filter { $0.key != "MallocSpaceEfficient" }     // meant for Stint, not for the user's scripts
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            guard finished.terminationStatus != 0 else { return }
            Task { @MainActor in self?.onFailure?("\(label) did not finish. Run it by hand to see why.") }
        }
        do { try process.run() } catch { onFailure?("\(label) could not start: \(error.localizedDescription)") }
    }

    /// The names of the user's shortcuts, for the menus in Settings.
    @concurrent nonisolated static func shortcutNames() async -> [String] {
        let process = Process(), pipe = Pipe()
        process.executableURL = URL(filePath: "/usr/bin/shortcuts")
        process.arguments = ["list"]
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return [] }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}
