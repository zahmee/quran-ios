import Foundation
import SQLite3

/// Minimal SQLite access. Bundled content DBs are opened read-only and immutable; the notes DB is writable.
final class SQLiteDB: @unchecked Sendable {
    enum Value: Sendable {
        case int(Int64)
        case text(String)
        case null

        var int: Int { if case .int(let v) = self { return Int(v) }; return 0 }
        var string: String { if case .text(let v) = self { return v }; return "" }
    }

    typealias Row = [Value]

    private var handle: OpaquePointer?
    private let lock = NSLock()

    init(readOnly url: URL) throws {
        let uri = "file:\(url.path(percentEncoded: true))?immutable=1"
        guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { throw CocoaError(.fileReadCorruptFile) }
    }

    init(writable url: URL) throws {
        guard sqlite3_open_v2(url.path(percentEncoded: false), &handle,
                              SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_NOMUTEX, nil) == SQLITE_OK
        else { throw CocoaError(.fileWriteUnknown) }
    }

    deinit { sqlite3_close(handle) }

    /// Runs `body` in one transaction; rolls back if it throws.
    func transaction(_ body: (SQLiteDB) throws -> Void) throws {
        try query("BEGIN IMMEDIATE")
        do {
            try body(self)
            try query("COMMIT")
        } catch {
            _ = try? query("ROLLBACK")
            throw error
        }
    }

    private static let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    @discardableResult
    func query(_ sql: String, _ params: [Value] = []) throws -> [Row] {
        lock.lock()
        defer { lock.unlock() }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
            throw NSError(domain: "SQLite", code: 1, userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(handle))])
        }
        defer { sqlite3_finalize(stmt) }
        for (i, p) in params.enumerated() {
            let idx = Int32(i + 1)
            switch p {
            case .int(let v): sqlite3_bind_int64(stmt, idx, v)
            case .text(let v): sqlite3_bind_text(stmt, idx, v, -1, Self.transient)
            case .null: sqlite3_bind_null(stmt, idx)
            }
        }
        var rows: [Row] = []
        while true {
            let rc = sqlite3_step(stmt)
            if rc == SQLITE_DONE { break }
            guard rc == SQLITE_ROW else {
                throw NSError(domain: "SQLite", code: Int(rc), userInfo: [NSLocalizedDescriptionKey: String(cString: sqlite3_errmsg(handle))])
            }
            let n = sqlite3_column_count(stmt)
            rows.append((0..<n).map { c in
                switch sqlite3_column_type(stmt, c) {
                case SQLITE_INTEGER: return .int(sqlite3_column_int64(stmt, c))
                case SQLITE_NULL: return .null
                default:
                    guard let ptr = sqlite3_column_text(stmt, c) else { return .null }
                    return .text(String(cString: ptr))
                }
            })
        }
        return rows
    }
}

extension SQLiteDB.Value {
    static func i(_ v: Int) -> Self { .int(Int64(v)) }
    static func s(_ v: String) -> Self { .text(v) }
}
