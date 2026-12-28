import Foundation
import Observation

/// One line in a sync file: the latest version of a session or a category.
nonisolated struct SyncRecord: Codable, Sendable {
    var session: Session?
    var category: Category?
}

/// Every finished session, in one SQLite file. Views read `revision` to know when to ask again,
/// so no list of sessions stays in memory while nothing shows it.
@Observable final class HistoryStore {
    private(set) var revision = 0
    private(set) var categories: [Category] = []

    @ObservationIgnored let device: String
    @ObservationIgnored private let database: Database
    /// Told about local changes only, never about ones that came from another Mac.
    @ObservationIgnored var onLocalChange: ((SyncRecord) -> Void)?
    @ObservationIgnored var onError: ((any Error) -> Void)?

    init(path: String, device: String) throws {
        self.device = device
        database = try Database(path: path)
        if try database.query("PRAGMA user_version", row: { $0.integer(0) }).first == 0 {
            try database.transaction {
                try database.run("""
                    CREATE TABLE session (
                        id TEXT PRIMARY KEY, phase TEXT NOT NULL, title TEXT NOT NULL, category TEXT,
                        start REAL NOT NULL, end REAL NOT NULL, active REAL NOT NULL, planned REAL NOT NULL,
                        completed INTEGER NOT NULL, pauses TEXT, note TEXT NOT NULL, rating INTEGER,
                        updated REAL NOT NULL, device TEXT NOT NULL, deleted INTEGER NOT NULL) WITHOUT ROWID
                    """)
                try database.run("CREATE INDEX session_start ON session (start)")
                try database.run("""
                    CREATE TABLE category (
                        id TEXT PRIMARY KEY, name TEXT NOT NULL, color TEXT NOT NULL, preset TEXT,
                        position INTEGER NOT NULL, updated REAL NOT NULL, deleted INTEGER NOT NULL) WITHOUT ROWID
                    """)
                for category in Category.starters { try write(category) }
                try database.run("PRAGMA user_version = 1")
            }
        }
        categories = try readCategories()
    }

    // MARK: Sessions

    func save(_ session: Session, now: Date = .now) {
        var session = session
        session.updated = now
        session.device = device
        attempt {
            try write(session)
            revision += 1
            onLocalChange?(SyncRecord(session: session))
        }
    }

    func delete(_ session: Session, now: Date = .now) {
        // Kept as a marker, so the deletion reaches other Macs. Its text goes right away.
        var gone = session
        gone.deleted = true
        gone.title = ""
        gone.note = ""
        save(gone, now: now)
    }

    func session(_ id: UUID) -> Session? {
        read("WHERE id = ? AND deleted = 0", [.text(id.uuidString)]).first
    }

    /// Newest first.
    func sessions(from start: Date = .distantPast, to end: Date = .distantFuture, focusOnly: Bool = true,
                  category: UUID? = nil, matching search: String = "", limit: Int = -1) -> [Session] {
        var clause = "WHERE deleted = 0 AND start >= ? AND start < ?"
        var values: [Database.Value] = [.real(start.timeIntervalSince1970), .real(end.timeIntervalSince1970)]
        if focusOnly { clause += " AND phase = 'focus'" }
        if let category {
            clause += " AND category = ?"
            values.append(.text(category.uuidString))
        }
        let words = search.trimmingCharacters(in: .whitespaces)
        if !words.isEmpty {
            clause += " AND (title LIKE ? ESCAPE '\\' OR note LIKE ? ESCAPE '\\')"
            let escaped = words.replacing("\\", with: "\\\\").replacing("%", with: "\\%").replacing("_", with: "\\_")
            values += [.text("%\(escaped)%"), .text("%\(escaped)%")]
        }
        values.append(.integer(limit))
        return read(clause + " ORDER BY start DESC LIMIT ?", values)
    }

    /// Seconds focused on each day that has any, keyed by the start of that day.
    func dailyTotals(calendar: Calendar = .current) -> [Date: TimeInterval] {
        attempt {
            try database.query("SELECT start, active FROM session WHERE deleted = 0 AND phase = 'focus'") { (Date(timeIntervalSince1970: $0.real(0)), $0.real(1)) }
        }?.reduce(into: [:]) { $0[calendar.startOfDay(for: $1.0), default: 0] += $1.1 } ?? [:]
    }

    /// Titles used lately, most recent first, for quick picking.
    func recentTitles(limit: Int = 8) -> [String] {
        attempt {
            try database.query("SELECT title FROM session WHERE deleted = 0 AND title <> '' GROUP BY title ORDER BY MAX(start) DESC LIMIT ?", [.integer(limit)]) { $0.text(0) }
        } ?? []
    }

    func deleteEverything(now: Date = .now) {
        let gone = sessions(focusOnly: false).map { session in
            var marker = session
            (marker.deleted, marker.title, marker.note) = (true, "", "")
            (marker.updated, marker.device) = (now, device)
            return marker
        }
        attempt {
            try database.transaction { for session in gone { try write(session) } }
            revision += 1
            for session in gone { onLocalChange?(SyncRecord(session: session)) }
        }
    }

    // MARK: Categories

    func category(_ id: UUID?) -> Category? {
        guard let id else { return nil }
        return categories.first { $0.id == id }
    }

    func save(_ category: Category, now: Date = .now) {
        var category = category
        category.updated = now
        attempt {
            try write(category)
            categories = try readCategories()
            revision += 1
            onLocalChange?(SyncRecord(category: category))
        }
    }

    // MARK: Sync

    /// Everything here, deletions included, as another Mac would need it.
    func allRecords() -> [SyncRecord] {
        let sessions = read("", []).map { SyncRecord(session: $0) }
        let categories = (attempt { try readCategories(includingDeleted: true) } ?? []).map { SyncRecord(category: $0) }
        return categories + sessions
    }

    /// Takes in records from elsewhere. For each one the newest version wins, so the order
    /// they arrive in makes no difference and taking in the same file twice changes nothing.
    @discardableResult
    func merge(_ records: [SyncRecord]) -> Int {
        var changed = 0
        attempt {
            try database.transaction {
                for record in records {
                    if let session = record.session, try isNewer(session.updated, than: session.id, in: "session") {
                        try write(session)
                        changed += 1
                    }
                    if let category = record.category, try isNewer(category.updated, than: category.id, in: "category") {
                        try write(category)
                        changed += 1
                    }
                }
            }
            if changed > 0 {
                categories = try readCategories()
                revision += 1
            }
        }
        return changed
    }

    /// Brings back what is in a backup. Unlike with sync, something deleted since then returns, because
    /// that is what a backup is for. Anything still here keeps its newest version.
    @discardableResult
    func restore(_ records: [SyncRecord], now: Date = .now) -> Int {
        var restored: [SyncRecord] = []
        attempt {
            try database.transaction {
                for record in records {
                    if var session = record.session, try isMissing(session.id, in: "session") || isNewer(session.updated, than: session.id, in: "session") {
                        (session.updated, session.device, session.deleted) = (now, device, false)
                        try write(session)
                        restored.append(SyncRecord(session: session))
                    }
                    if var category = record.category, try isMissing(category.id, in: "category") || isNewer(category.updated, than: category.id, in: "category") {
                        (category.updated, category.deleted) = (now, false)
                        try write(category)
                        restored.append(SyncRecord(category: category))
                    }
                }
            }
            guard !restored.isEmpty else { return }
            categories = try readCategories()
            revision += 1
            for record in restored { onLocalChange?(record) }
        }
        return restored.count
    }

    private func isMissing(_ id: UUID, in table: String) throws -> Bool {
        try database.query("SELECT 1 FROM \(table) WHERE id = ? AND deleted = 0", [.text(id.uuidString)]) { $0.integer(0) }.isEmpty
    }

    private func isNewer(_ date: Date, than id: UUID, in table: String) throws -> Bool {
        let current = try database.query("SELECT updated FROM \(table) WHERE id = ?", [.text(id.uuidString)]) { $0.real(0) }.first
        return current.map { date.timeIntervalSince1970 > $0 } ?? true
    }

    // MARK: Rows

    private static let columns = "id, phase, title, category, start, end, active, planned, completed, pauses, note, rating, updated, device, deleted"

    private func read(_ clause: String, _ values: [Database.Value]) -> [Session] {
        attempt {
            try database.query("SELECT \(Self.columns) FROM session \(clause)", values) { row -> Session? in
                guard let id = UUID(uuidString: row.text(0)), let phase = Phase(rawValue: row.text(1)) else { return nil }
                return Session(
                    id: id, phase: phase, title: row.text(2), categoryID: row.optionalText(3).flatMap(UUID.init),
                    start: Date(timeIntervalSince1970: row.real(4)), end: Date(timeIntervalSince1970: row.real(5)),
                    active: row.real(6), planned: row.real(7), completed: row.integer(8) != 0,
                    pauses: row.optionalText(9).flatMap { try? JSONDecoder().decode([Pause].self, from: Data($0.utf8)) } ?? [],
                    note: row.text(10), rating: row.isNull(11) ? nil : Rating(rawValue: row.integer(11)),
                    updated: Date(timeIntervalSince1970: row.real(12)), device: row.text(13), deleted: row.integer(14) != 0)
            }.compactMap { $0 }
        } ?? []
    }

    private func write(_ session: Session) throws {
        let pauses = session.pauses.isEmpty ? nil : String(decoding: try JSONEncoder().encode(session.pauses), as: UTF8.self)
        try database.run(
            "INSERT OR REPLACE INTO session (\(Self.columns)) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
            [.text(session.id.uuidString), .text(session.phase.rawValue), .text(session.title), .optional(session.categoryID?.uuidString),
             .real(session.start.timeIntervalSince1970), .real(session.end.timeIntervalSince1970), .real(session.active), .real(session.planned),
             .integer(session.completed ? 1 : 0), .optional(pauses), .text(session.note), session.rating.map { .integer($0.rawValue) } ?? .null,
             .real(session.updated.timeIntervalSince1970), .text(session.device), .integer(session.deleted ? 1 : 0)])
    }

    private func readCategories(includingDeleted: Bool = false) throws -> [Category] {
        try database.query("SELECT id, name, color, preset, position, updated, deleted FROM category \(includingDeleted ? "" : "WHERE deleted = 0") ORDER BY position, name") { row -> Category? in
            guard let id = UUID(uuidString: row.text(0)) else { return nil }
            return Category(id: id, name: row.text(1), color: Palette(rawValue: row.text(2)) ?? .gray, presetID: row.optionalText(3).flatMap(UUID.init),
                            order: row.integer(4), updated: Date(timeIntervalSince1970: row.real(5)), deleted: row.integer(6) != 0)
        }.compactMap { $0 }
    }

    private func write(_ category: Category) throws {
        try database.run(
            "INSERT OR REPLACE INTO category (id, name, color, preset, position, updated, deleted) VALUES (?, ?, ?, ?, ?, ?, ?)",
            [.text(category.id.uuidString), .text(category.name), .text(category.color.rawValue), .optional(category.presetID?.uuidString),
             .integer(category.order), .real(category.updated.timeIntervalSince1970), .integer(category.deleted ? 1 : 0)])
    }

    @discardableResult
    private func attempt<T>(_ work: () throws -> T) -> T? {
        do { return try work() } catch { onError?(error); return nil }
    }
}
