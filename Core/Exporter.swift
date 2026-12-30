import Foundation

nonisolated enum Exporter {
    static func csv(_ sessions: [Session], categories: [Category], timeZone: TimeZone = .current) -> String {
        let names = Dictionary(categories.map { ($0.id, $0.name) }) { first, _ in first }
        let stamp = Date.VerbatimFormatStyle(
            format: "\(year: .padded(4))-\(month: .twoDigits)-\(day: .twoDigits) \(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased)):\(minute: .twoDigits):\(second: .twoDigits)",
            timeZone: timeZone, calendar: Calendar(identifier: .gregorian))
        let header = ["Title", "Category", "Type", "Completed", "Start", "End", "Minutes", "Paused minutes", "Planned minutes", "Focus rating", "Notes"]
        let rows = sessions.sorted { $0.start < $1.start }.map { session in
            let paused = session.pauses.reduce(0) { $0 + ($1.end ?? $1.start).timeIntervalSince($1.start) }
            return [
                session.title, session.categoryID.flatMap { names[$0] } ?? "", session.phaseName, session.completed ? "Yes" : "No",
                session.start.formatted(stamp), session.end.formatted(stamp),
                minutes(session.active), minutes(paused), session.isStopwatch ? "" : minutes(session.planned), session.rating?.name ?? "", session.note,
            ]
        }
        return ([header] + rows).map { $0.map(field).joined(separator: ",") }.joined(separator: "\r\n") + "\r\n"
    }

    /// Everything about each session, in a form Stint can read back in.
    static func json(_ sessions: [Session], categories: [Category]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try encoder.encode(Archive(categories: categories, sessions: sessions))
    }

    static func records(fromJSON data: Data) throws -> [SyncRecord] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let archive = try decoder.decode(Archive.self, from: data)
        return archive.categories.map { SyncRecord(category: $0) } + archive.sessions.map { SyncRecord(session: $0) }
    }

    private struct Archive: Codable {
        var categories: [Category]
        var sessions: [Session]
    }

    private static func minutes(_ seconds: TimeInterval) -> String {
        (seconds / 60).formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(Locale(identifier: "en_US_POSIX")))
    }

    private static func field(_ text: String) -> String {
        guard text.contains(where: { ",\"\r\n".contains($0) || $0.isNewline }) else { return text }
        return "\"" + text.replacing("\"", with: "\"\"") + "\""
    }
}
