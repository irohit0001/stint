import Foundation
import SQLite3

/// A thin layer over the SQLite that ships with macOS, so the history needs no extra library.
final class Database {
    enum Value {
        case text(String), real(Double), integer(Int), null
        static func optional(_ text: String?) -> Value { text.map(Value.text) ?? .null }
    }

    struct Failure: Error, CustomStringConvertible { var description: String }

    struct Row {
        fileprivate let statement: OpaquePointer
        func text(_ column: Int32) -> String { sqlite3_column_text(statement, column).map { String(cString: $0) } ?? "" }
        func optionalText(_ column: Int32) -> String? { sqlite3_column_type(statement, column) == SQLITE_NULL ? nil : text(column) }
        func real(_ column: Int32) -> Double { sqlite3_column_double(statement, column) }
        func integer(_ column: Int32) -> Int { Int(sqlite3_column_int64(statement, column)) }
        func isNull(_ column: Int32) -> Bool { sqlite3_column_type(statement, column) == SQLITE_NULL }
    }

    private let handle: OpaquePointer

    init(path: String) throws {
        var opened: OpaquePointer?
        guard sqlite3_open_v2(path, &opened, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK, let opened else {
            let reason = opened.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            sqlite3_close(opened)
            throw Failure(description: "Could not open the history: \(reason)")
        }
        handle = opened
        sqlite3_busy_timeout(handle, 2000)
        try run("PRAGMA cache_size = -256")   // KB; the default is 2 MB
    }

    isolated deinit { sqlite3_close(handle) }

    func run(_ sql: String, _ values: [Value] = []) throws {
        _ = try query(sql, values) { _ in }
    }

    func query<T>(_ sql: String, _ values: [Value] = [], row: (Row) -> T) throws -> [T] {
        var prepared: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &prepared, nil) == SQLITE_OK, let statement = prepared else { throw failure(sql) }
        defer { sqlite3_finalize(statement) }

        let copy = unsafeBitCast(-1, to: sqlite3_destructor_type.self)   // SQLITE_TRANSIENT
        for (index, value) in values.enumerated() {
            let slot = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, slot, text, -1, copy)
            case .real(let number): sqlite3_bind_double(statement, slot, number)
            case .integer(let number): sqlite3_bind_int64(statement, slot, Int64(number))
            case .null: sqlite3_bind_null(statement, slot)
            }
        }

        var rows: [T] = []
        while true {
            switch sqlite3_step(statement) {
            case SQLITE_ROW: rows.append(row(Row(statement: statement)))
            case SQLITE_DONE: return rows
            default: throw failure(sql)
            }
        }
    }

    func transaction(_ work: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do { try work(); try run("COMMIT") } catch { try? run("ROLLBACK"); throw error }
    }

    private func failure(_ sql: String) -> Failure {
        Failure(description: "\(String(cString: sqlite3_errmsg(handle))) in: \(sql.prefix(80))")
    }
}
