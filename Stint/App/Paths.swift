import Foundation

enum Paths {
    /// Launching with `-dataDirectory <path>` keeps a test run away from the real history and settings.
    private static let override = UserDefaults.standard.string(forKey: "dataDirectory")

    static let isTestRun = override != nil

    #if DEBUG
    /// Lets the snapshot tool finish a 25 minute session at once.
    static var clockOffset: TimeInterval = 0
    #endif

    static let support: URL = {
        let folder = override.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? URL.applicationSupportDirectory.appending(path: "Stint", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()

    static let defaults = isTestRun ? UserDefaults(suiteName: support.appending(path: "Settings").path(percentEncoded: false))! : .standard
}
