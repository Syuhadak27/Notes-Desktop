import Foundation
import SQLite3

/* ============================================================
   Thin native SQLite wrapper (no third-party dependency).
   ============================================================ */

enum DatabaseError: Error, LocalizedError {
    case open(String)
    case statement(String)
    case exec(String)

    var errorDescription: String? {
        switch self {
        case .open(let m): return "Database tidak dapat dibuka: \(m)"
        case .statement(let m): return "Database: \(m)"
        case .exec(let m): return "Database: \(m)"
        }
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

final class SQLiteDatabase {
    private var handle: OpaquePointer?

    init(url: URL) throws {
        var db: OpaquePointer?
        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(url.path, &db, flags, nil) != SQLITE_OK {
            let message = db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
            if db != nil { sqlite3_close(db) }
            throw DatabaseError.open(message)
        }
        handle = db
        try execute("PRAGMA journal_mode=WAL;")
        try execute("PRAGMA synchronous=NORMAL;")
        try execute("PRAGMA foreign_keys=ON;")
    }

    deinit {
        if let handle = handle { sqlite3_close(handle) }
    }

    func execute(_ sql: String) throws {
        guard let handle = handle else { throw DatabaseError.exec("closed") }
        var error: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(handle, sql, nil, nil, &error) != SQLITE_OK {
            let message = error.map { String(cString: $0) } ?? "unknown"
            if let error = error { sqlite3_free(error) }
            throw DatabaseError.exec(message)
        }
    }

    func prepare(_ sql: String) throws -> SQLiteStatement {
        guard let handle = handle else { throw DatabaseError.statement("closed") }
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) != SQLITE_OK {
            throw DatabaseError.statement(String(cString: sqlite3_errmsg(handle)))
        }
        guard let prepared = stmt else { throw DatabaseError.statement("empty statement") }
        return SQLiteStatement(stmt: prepared)
    }

    func run(_ sql: String, _ bindings: [Any?] = []) throws {
        let stmt = try prepare(sql)
        defer { stmt.finalize() }
        try stmt.bind(bindings)
        _ = try stmt.step()
    }

    func transaction<T>(_ body: () throws -> T) throws -> T {
        try execute("BEGIN IMMEDIATE;")
        do {
            let value = try body()
            try execute("COMMIT;")
            return value
        } catch {
            try? execute("ROLLBACK;")
            throw error
        }
    }
}

final class SQLiteStatement {
    private var stmt: OpaquePointer?

    init(stmt: OpaquePointer) { self.stmt = stmt }

    deinit { finalize() }

    func bind(_ values: [Any?]) throws {
        guard let stmt = stmt else { return }
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case let v as String: sqlite3_bind_text(stmt, index, v, -1, SQLITE_TRANSIENT)
            case let v as Int64: sqlite3_bind_int64(stmt, index, v)
            case let v as Int: sqlite3_bind_int64(stmt, index, Int64(v))
            case let v as Double: sqlite3_bind_double(stmt, index, v)
            case let v as Bool: sqlite3_bind_int64(stmt, index, v ? 1 : 0)
            case let v as Data: sqlite3_bind_blob(stmt, index, (v as NSData).bytes, Int32(v.count), SQLITE_TRANSIENT)
            case is NSNull, nil: sqlite3_bind_null(stmt, index)
            default: sqlite3_bind_null(stmt, index)
            }
        }
    }

    /// Returns true when a row is available.
    @discardableResult
    func step() throws -> Bool {
        guard let stmt = stmt else { return false }
        let rc = sqlite3_step(stmt)
        if rc == SQLITE_ROW { return true }
        if rc == SQLITE_DONE { return false }
        throw DatabaseError.statement(String(cString: sqlite3_errmsg(sqlite3_db_handle(stmt))))
    }

    func text(_ column: Int32) -> String? {
        guard let stmt = stmt, let c = sqlite3_column_text(stmt, column) else { return nil }
        return String(cString: c)
    }

    func int64(_ column: Int32) -> Int64 {
        guard let stmt = stmt else { return 0 }
        return sqlite3_column_int64(stmt, column)
    }

    func int(_ column: Int32) -> Int {
        Int(int64(column))
    }

    func double(_ column: Int32) -> Double {
        guard let stmt = stmt else { return 0 }
        return sqlite3_column_double(stmt, column)
    }

    func data(_ column: Int32) -> Data? {
        guard let stmt = stmt, let bytes = sqlite3_column_blob(stmt, column) else { return nil }
        let count = Int(sqlite3_column_bytes(stmt, column))
        return Data(bytes: bytes, count: count)
    }

    func finalize() {
        if let stmt = stmt {
            sqlite3_finalize(stmt)
            self.stmt = nil
        }
    }
}
