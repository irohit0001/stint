import Foundation

/// What the widgets need to know, written by the app each time something changes. A running timer is
/// stored as its end date, so a widget can count down on its own without the app waking it.
nonisolated struct Snapshot: Codable, Equatable, Sendable {
    struct Day: Codable, Equatable, Sendable { var date: Date; var seconds: TimeInterval }

    var phase = Phase.focus
    var status = TimerEngine.Status.idle
    var title = ""
    var color: Palette?
    var planned: TimeInterval = 25 * 60
    var remaining: TimeInterval = 25 * 60
    var endsAt: Date?
    var day = Date.distantPast
    var todaySeconds: TimeInterval = 0
    var todaySessions = 0
    var goalSeconds: TimeInterval = 0
    var streak = 0
    var week: [Day] = []

    /// Yesterday's numbers must not show up as today's.
    func current(at now: Date, calendar: Calendar = .current) -> Snapshot {
        guard !calendar.isDate(day, inSameDayAs: now) else { return self }
        var fresh = self
        fresh.day = calendar.startOfDay(for: now)
        fresh.todaySeconds = 0
        fresh.todaySessions = 0
        fresh.week = (0..<7).reversed().compactMap { back in
            guard let date = calendar.date(byAdding: .day, value: -back, to: fresh.day) else { return nil }
            return Day(date: date, seconds: week.first { calendar.isDate($0.date, inSameDayAs: date) }?.seconds ?? 0)
        }
        return fresh
    }

    static let fileURL: URL? = {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "StintAppGroup") as? String else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)?.appending(path: "snapshot.json")
    }()

    static func read(from url: URL? = fileURL) -> Snapshot? {
        guard let url, let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Snapshot.self, from: data)
    }

    func write(to url: URL? = fileURL) throws {
        guard let url else { return }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
