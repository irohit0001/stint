import AppKit

/// Makes the two shortcuts that switch Do Not Disturb. macOS has no way for an app to do that
/// directly, but a shortcut can, so Stint writes the shortcuts and the user adds them with a click each.
enum FocusModeSetup {
    static let on = "Stint Do Not Disturb On"
    static let off = "Stint Do Not Disturb Off"

    /// Returns what to tell the user.
    static func run(_ settings: SettingsStore) async -> String {
        let existing = await HookRunner.shortcutNames()
        let missing = [on, off].filter { !existing.contains($0) }
        for name in missing {
            guard let file = await make(name, turningOn: name == on) else { return "Couldn't make the shortcuts. You can add a “Set Focus” shortcut yourself and pick it below." }
            NSWorkspace.shared.open(file)
        }
        settings.prefs.shortcuts[Hook.focusStart.rawValue] = on
        settings.prefs.shortcuts[Hook.resume.rawValue] = on
        for hook in [Hook.focusEnd, .pause, .stop] { settings.prefs.shortcuts[hook.rawValue] = off }
        return missing.isEmpty ? "Ready. Do Not Disturb follows your focus sessions." : "Choose “Add Shortcut” for each one in the Shortcuts app and you're done."
    }

    /// Writes and signs a one-step shortcut. Signing happens on this Mac and nothing is uploaded.
    @concurrent nonisolated static func make(_ name: String, turningOn: Bool) async -> URL? {
        let folder = FileManager.default.temporaryDirectory.appending(path: "Stint Shortcuts", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let draft = folder.appending(path: "\(name) draft.shortcut"), signed = folder.appending(path: "\(name).shortcut")
        guard let data = try? PropertyListSerialization.data(fromPropertyList: workflow(turningOn: turningOn), format: .binary, options: 0), (try? data.write(to: draft)) != nil else { return nil }
        defer { try? FileManager.default.removeItem(at: draft) }
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/shortcuts")
        process.arguments = ["sign", "--mode", "people-who-know-me", "--input", draft.path(percentEncoded: false), "--output", signed.path(percentEncoded: false)]
        process.standardError = FileHandle.nullDevice
        guard (try? process.run()) != nil else { return nil }
        process.waitUntilExit()
        return process.terminationStatus == 0 ? signed : nil
    }

    nonisolated static func workflow(turningOn: Bool) -> [String: Any] {
        [
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900", "WFWorkflowClientVersion": "1200",
            "WFWorkflowHasShortcutInputVariables": false, "WFWorkflowImportQuestions": [Any](), "WFWorkflowTypes": [Any](),
            "WFWorkflowInputContentItemClasses": [Any](), "WFWorkflowOutputContentItemClasses": [Any](), "WFQuickActionSurfaces": [Any](),
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": 4_251_333_119, "WFWorkflowIconGlyphNumber": 59_449],
            "WFWorkflowActions": [[
                "WFWorkflowActionIdentifier": "is.workflow.actions.dnd.set",
                "WFWorkflowActionParameters": [
                    "Enabled": turningOn ? 1 : 0, "AssertionType": "Turned Off", "Operation": "Turn",
                    "FocusModes": ["Identifier": "com.apple.donotdisturb.mode.default", "DisplayString": "Do Not Disturb"],
                ] as [String: Any],
            ] as [String: Any]],
        ]
    }
}
