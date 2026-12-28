import AppKit
import Observation

/// Shares the history between Macs through a folder in iCloud Drive, or any other synced folder.
/// Each Mac only ever writes its own file and reads the others, so two Macs can never overwrite
/// each other. The folder also serves as a backup.
@Observable final class SyncFolder {
    private(set) var folder: URL?
    private(set) var problem: String?
    private(set) var lastSync: Date?

    @ObservationIgnored private let history: HistoryStore
    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let queue = DispatchQueue(label: "app.stint.sync", qos: .utility)
    @ObservationIgnored private var seen: [String: Date] = [:]
    private static let key = "syncFolder"

    init(history: HistoryStore, settings: SettingsStore) {
        self.history = history
        self.settings = settings
        folder = settings.defaults.string(forKey: Self.key).map { URL(filePath: $0, directoryHint: .isDirectory) }
        history.onLocalChange = { [weak self] in self?.append($0) }
        pull()
    }

    func choose(_ url: URL?) {
        folder = url
        settings.defaults.set(url?.path(percentEncoded: false), forKey: Self.key)
        problem = nil
        lastSync = nil
        seen = [:]
        guard url != nil else { return }
        pushEverything()
        pull()
    }

    private var ownFile: URL? { folder?.appending(path: "\(history.device).stint") }

    /// Set while this Mac's file may lack something, because a write failed. The next write then brings everything.
    private var isBehind: Bool {
        get { settings.defaults.bool(forKey: "syncIsBehind") }
        set { settings.defaults.set(newValue, forKey: "syncIsBehind") }
    }

    private func pushEverything() {
        guard let file = ownFile else { return }
        let records = history.allRecords()
        write(to: file, isEverything: true) { try Data(records.compactMap(Self.line).joined()).write(to: file, options: .atomic) }
    }

    private func append(_ record: SyncRecord) {
        guard let file = ownFile, let line = Self.line(record) else { return }
        guard !isBehind else { return pushEverything() }
        write(to: file, isEverything: false) {
            let handle = try FileHandle(forWritingTo: file)      // fails if the file is gone, and then all of it is written again
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: line)
        }
    }

    /// Reads what other Macs have written since last time. Runs at launch, on wake and when a window opens.
    func pull() {
        guard let folder else { return }
        if isBehind { pushEverything() }
        let own = ownFile?.lastPathComponent, seen = seen
        queue.async { [weak self] in
            var records: [SyncRecord] = [], dates = seen
            var failure: String?, isMissing = false
            do {
                let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])
                isMissing = !files.contains { $0.lastPathComponent == own }
                for file in files where file.pathExtension == "stint" && file.lastPathComponent != own {
                    let changed = try file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .now
                    guard dates[file.lastPathComponent] != changed else { continue }
                    records += Self.parse(try Data(contentsOf: file))
                    dates[file.lastPathComponent] = changed
                }
            } catch { failure = "Could not read the sync folder: \(error.localizedDescription)" }
            Task { @MainActor [records, dates, failure, isMissing] in
                guard let self, self.folder == folder else { return }
                if isMissing { self.pushEverything() }
                self.seen = dates
                self.problem = failure
                if failure == nil { self.lastSync = .now }
                if !records.isEmpty { self.history.merge(records) }
            }
        }
    }

    private func write(to file: URL, isEverything: Bool, _ work: @escaping @Sendable () throws -> Void) {
        queue.async { [weak self] in
            var failure: String?
            do { try work() } catch { failure = "Could not write to the sync folder: \(error.localizedDescription)" }
            Task { @MainActor [failure] in
                guard let self, self.ownFile == file else { return }
                if let failure {
                    self.isBehind = true
                    if isEverything { self.problem = failure } else { self.pushEverything() }
                } else {
                    if isEverything { self.isBehind = false }
                    self.problem = nil
                    self.lastSync = .now
                }
            }
        }
    }

    nonisolated static func line(_ record: SyncRecord) -> Data? { (try? JSONEncoder().encode(record)).map { $0 + Data("\n".utf8) } }

    /// One record per line. A line cut short by a crash or a half-finished download is skipped.
    nonisolated static func parse(_ data: Data) -> [SyncRecord] {
        data.split(separator: UInt8(ascii: "\n")).compactMap { try? JSONDecoder().decode(SyncRecord.self, from: Data($0)) }
    }
}
