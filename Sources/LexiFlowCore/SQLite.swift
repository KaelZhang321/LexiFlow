import Foundation
import SQLite3

public enum SQLiteError: Error, LocalizedError {
    case openFailed(String)
    case prepareFailed(String)
    case stepFailed(String)
    case executeFailed(String)

    public var errorDescription: String? {
        switch self {
        case .openFailed(let m), .prepareFailed(let m), .stepFailed(let m), .executeFailed(let m):
            return m
        }
    }
}

public enum SQLValue: Sendable, Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)

    public var intValue: Int? {
        switch self {
        case .integer(let v): return Int(v)
        case .real(let v): return Int(v)
        case .text(let s): return Int(s)
        case .null: return nil
        }
    }
    public var int64Value: Int64? {
        switch self {
        case .integer(let v): return v
        case .real(let v): return Int64(v)
        case .text(let s): return Int64(s)
        case .null: return nil
        }
    }
    public var doubleValue: Double? {
        switch self {
        case .real(let v): return v
        case .integer(let v): return Double(v)
        case .text(let s): return Double(s)
        case .null: return nil
        }
    }
    public var stringValue: String? {
        switch self {
        case .text(let s): return s
        case .integer(let v): return String(v)
        case .real(let v): return String(v)
        case .null: return nil
        }
    }
}

public struct SQLiteRow: Sendable {
    private let storage: [String: SQLValue]
    public init(_ storage: [String: SQLValue]) { self.storage = storage }
    public subscript(_ key: String) -> SQLValue { storage[key] ?? .null }
    public func string(_ key: String) -> String? { self[key].stringValue }
    public func int(_ key: String) -> Int? { self[key].intValue }
    public func double(_ key: String) -> Double? { self[key].doubleValue }
    public var allKeys: [String] { Array(storage.keys) }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// 线程受限的 SQLite 连接封装。使用方必须保证同一连接不被并发访问（actor 或串行队列）。
public final class SQLiteConnection {
    private var db: OpaquePointer?
    public let path: String

    public init(path: String, readonly: Bool = false) throws {
        self.path = path
        let flags = readonly ? SQLITE_OPEN_READONLY : (SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE)
        let code = sqlite3_open_v2(path, &db, flags | SQLITE_OPEN_FULLMUTEX, nil)
        if code != SQLITE_OK {
            let message = db.flatMap { String(cString: sqlite3_errmsg($0)) } ?? "unknown error"
            if let db { sqlite3_close(db) }
            throw SQLiteError.openFailed("无法打开数据库（\(path)）：\(message)")
        }
    }

    deinit {
        if let db { sqlite3_close(db) }
    }

    public func execute(_ sql: String, bind: [SQLValue] = []) throws {
        _ = try run(sql, bind: bind)
    }

    @discardableResult
    public func run(_ sql: String, bind: [SQLValue] = []) throws -> Int {
        let stmt = try prepare(sql, bind: bind)
        defer { sqlite3_finalize(stmt) }
        let code = sqlite3_step(stmt)
        if code != SQLITE_DONE && code != SQLITE_ROW {
            throw SQLiteError.stepFailed(errorMessage())
        }
        return Int(sqlite3_changes(db))
    }

    public func query(_ sql: String, bind: [SQLValue] = []) throws -> [SQLiteRow] {
        let stmt = try prepare(sql, bind: bind)
        defer { sqlite3_finalize(stmt) }
        var rows: [SQLiteRow] = []
        let columnCount = sqlite3_column_count(stmt)
        var names: [String] = []
        names.reserveCapacity(Int(columnCount))
        for i in 0..<columnCount {
            if let cName = sqlite3_column_name(stmt, i) {
                names.append(String(cString: cName))
            } else {
                names.append("col\(i)")
            }
        }
        while true {
            let code = sqlite3_step(stmt)
            if code == SQLITE_ROW {
                var dict: [String: SQLValue] = [:]
                for i in 0..<columnCount {
                    let value = columnValue(stmt, Int32(i))
                    dict[names[Int(i)]] = value
                }
                rows.append(SQLiteRow(dict))
            } else if code == SQLITE_DONE {
                break
            } else {
                throw SQLiteError.stepFailed(errorMessage())
            }
        }
        return rows
    }

    public func scalarInt(_ sql: String, bind: [SQLValue] = []) throws -> Int {
        guard let row = try query(sql, bind: bind).first else { return 0 }
        if let v = row.int("v") { return v }
        return row.allKeys.first.flatMap { row.int($0) } ?? 0
    }

    public func transaction(_ body: () throws -> Void) throws {
        try execute("BEGIN IMMEDIATE")
        do {
            try body()
            try execute("COMMIT")
        } catch {
            try? execute("ROLLBACK")
            throw error
        }
    }


    public func errorMessage() -> String {
        guard let db else { return "database not open" }
        return String(cString: sqlite3_errmsg(db))
    }

    private func prepare(_ sql: String, bind: [SQLValue]) throws -> OpaquePointer {
        var stmt: OpaquePointer?
        let code = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        guard code == SQLITE_OK, let stmt else {
            throw SQLiteError.prepareFailed("SQL 准备失败：\(errorMessage()) [\(sql.prefix(120))]")
        }
        for (idx, value) in bind.enumerated() {
            let index = Int32(idx + 1)
            let result: Int32
            switch value {
            case .null:
                result = sqlite3_bind_null(stmt, index)
            case .integer(let v):
                result = sqlite3_bind_int64(stmt, index, v)
            case .real(let v):
                result = sqlite3_bind_double(stmt, index, v)
            case .text(let s):
                result = sqlite3_bind_text(stmt, index, s, -1, SQLITE_TRANSIENT)
            }
            if result != SQLITE_OK {
                sqlite3_finalize(stmt)
                throw SQLiteError.prepareFailed("参数绑定失败：\(errorMessage())")
            }
        }
        return stmt
    }

    private func columnValue(_ stmt: OpaquePointer, _ index: Int32) -> SQLValue {
        switch sqlite3_column_type(stmt, index) {
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(stmt, index))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(stmt, index))
        case SQLITE_TEXT:
            if let cString = sqlite3_column_text(stmt, index) {
                return .text(String(cString: cString))
            }
            return .null
        case SQLITE_NULL:
            return .null
        default:
            if let blob = sqlite3_column_blob(stmt, index) {
                let count = Int(sqlite3_column_bytes(stmt, index))
                let data = Data(bytes: blob, count: count)
                return .text(data.base64EncodedString())
            }
            return .null
        }
    }
}
