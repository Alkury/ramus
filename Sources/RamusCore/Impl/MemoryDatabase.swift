// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Replaces the embedded H2 database (JDBCTemplate, database-storage
// module) used by com.ramussoft.core.impl.IEngineImpl with an in-memory table store that has
// exactly the semantics IEngineImpl relies on: typed columns with defaults, primary keys,
// sequences, H2-like scan order, and H2 1.3 column type names (used in .rsf table dumps).

import Foundation

/// A cell value (H2 column value).
public enum SQLValue: Hashable {
    case null
    case int(Int)
    case double(Double)
    case text(String)
    case bool(Bool)
    case date(Date)
    case bytes(Data)

    public var isNull: Bool { if case .null = self { return true } else { return false } }

    public var int: Int? {
        switch self {
        case .int(let v): return v
        case .double(let d): return Int(d)
        case .bool(let b): return b ? 1 : 0
        case .text(let s): return Int(s.trimmingCharacters(in: .whitespaces))
        default: return nil
        }
    }

    public var string: String? {
        switch self {
        case .text(let s): return s
        case .int(let v): return String(v)
        case .double(let d): return JavaFormat.doubleToString(d)
        case .bool(let b): return b ? "true" : "false"
        default: return nil
        }
    }

    public var bool: Bool? {
        switch self {
        case .bool(let b): return b
        case .int(let v): return v != 0
        case .text(let s): return s.lowercased() == "true"
        default: return nil
        }
    }

    public var double: Double? {
        switch self {
        case .double(let d): return d
        case .int(let v): return Double(v)
        case .text(let s): return Double(s)
        default: return nil
        }
    }

    public var date: Date? { if case .date(let d) = self { return d } else { return nil } }
    public var bytes: Data? { if case .bytes(let d) = self { return d } else { return nil } }

    /// H2 1.3 ordering: NULL first, then by value (strings by UTF-16 code units).
    public static func compare(_ a: SQLValue, _ b: SQLValue) -> Int {
        switch (a, b) {
        case (.null, .null): return 0
        case (.null, _): return -1
        case (_, .null): return 1
        case let (.int(x), .int(y)): return x < y ? -1 : (x > y ? 1 : 0)
        case let (.bool(x), .bool(y)): return x == y ? 0 : (x ? 1 : -1)
        case let (.date(x), .date(y)): return x < y ? -1 : (x > y ? 1 : 0)
        case let (.text(x), .text(y)): return JavaFormat.compareUTF16(x, y)
        case let (.bytes(x), .bytes(y)):
            for (p, q) in zip(x, y) where p != q { return Int8(bitPattern: p) < Int8(bitPattern: q) ? -1 : 1 }
            return x.count == y.count ? 0 : (x.count < y.count ? -1 : 1)
        default:
            if let x = a.double, let y = b.double { return x < y ? -1 : (x > y ? 1 : 0) }
            return JavaFormat.compareUTF16(a.string ?? "", b.string ?? "")
        }
    }
}

/// Column kinds (H2 1.3 `getColumnTypeName()` values written into .rsf headers).
public enum SQLType: String, Hashable {
    case bigint = "BIGINT"
    case integer = "INTEGER"
    case boolean = "BOOLEAN"
    case char = "CHAR"
    case clob = "CLOB"
    case double = "DOUBLE"
    case timestamp = "TIMESTAMP"
    case varbinary = "VARBINARY"

    /// Type names accepted by Java `XMLToTable` (H2, PostgreSQL spellings).
    public init?(fileTypeName: String) {
        switch fileTypeName.uppercased() {
        case "CLOB", "TEXT": self = .clob
        case "CHAR", "BPCHAR", "VARCHAR": self = .char
        case "INTEGER", "INT4", "INT": self = .integer
        case "BLOB", "VARBINARY", "BYTEA", "BINARY": self = .varbinary
        case "TIMESTAMP": self = .timestamp
        case "LONG", "BIGINT", "INT8": self = .bigint
        case "BOOL", "BOOLEAN": self = .boolean
        case "DOUBLE", "FLOAT8": self = .double
        default: return nil
        }
    }

    /// For `PersistentFieldType` columns (Java `PersistentField.DATABASE_TYPES` as H2 reports them).
    public init(_ t: PersistentFieldType) {
        switch t {
        case .element, .attribute, .long, .id, .qualifier, .valueBranchId: self = .bigint
        case .text: self = .clob
        case .date: self = .timestamp
        case .double: self = .double
        case .binary: self = .varbinary
        case .integer: self = .integer
        }
    }

    /// Converts a value into this column's representation (JDBC setObject coercion).
    func coerce(_ v: SQLValue) -> SQLValue {
        if v.isNull { return .null }
        switch self {
        case .bigint, .integer: return v.int.map { .int($0) } ?? .null
        case .boolean: return v.bool.map { .bool($0) } ?? .null
        case .char, .clob: return v.string.map { .text($0) } ?? .null
        case .double: return v.double.map { .double($0) } ?? .null
        case .timestamp: return v.date.map { .date($0) } ?? .null
        case .varbinary: return v.bytes.map { .bytes($0) } ?? .null
        }
    }
}

public struct SQLColumn: Hashable {
    /// Upper-case column name, as H2 reports it.
    public var name: String
    public var type: SQLType
    public var defaultValue: SQLValue

    public init(_ name: String, _ type: SQLType, default d: SQLValue = .null) {
        self.name = name.uppercased()
        self.type = type
        self.defaultValue = d
    }
}

/// One table. Rows keep a stable insertion id; iteration follows H2 1.3: primary-key order for
/// tables with a primary key, insertion order otherwise. Equality indexes are maintained
/// incrementally on demand.
public final class SQLTable {
    public let name: String
    public private(set) var columns: [SQLColumn]
    private var columnIndex: [String: Int] = [:]
    /// Column positions of the primary key (empty = none).
    public var primaryKey: [Int] = [] { didSet { orderCache = nil } }
    private var rows: [Int: [SQLValue]] = [:]
    private var nextRowId = 0
    private var orderCache: [Int]?
    private var indexes: [[Int]: [[SQLValue]: Set<Int>]] = [:]

    public init(name: String, columns: [SQLColumn], primaryKey: [String] = []) {
        self.name = name.lowercased()
        self.columns = columns
        rebuildColumnIndex()
        self.primaryKey = primaryKey.compactMap { columnIndex[$0.uppercased()] }
    }

    private func rebuildColumnIndex() {
        columnIndex = [:]
        for (i, c) in columns.enumerated() { columnIndex[c.name] = i }
    }

    public func column(_ name: String) -> Int? { columnIndex[name.uppercased()] }

    public var count: Int { rows.count }

    /// `ALTER TABLE ... ADD COLUMN`.
    public func addColumn(_ c: SQLColumn) {
        guard column(c.name) == nil else { return }
        columns.append(c)
        rebuildColumnIndex()
        for k in rows.keys { rows[k]!.append(c.defaultValue) }
        indexes = [:]
    }

    // MARK: rows

    /// Row ids in scan order.
    public func rowIds() -> [Int] {
        if let o = orderCache { return o }
        var ids = Array(rows.keys)
        if primaryKey.isEmpty {
            ids.sort()
        } else {
            let pk = primaryKey
            ids.sort { a, b in
                let ra = rows[a]!, rb = rows[b]!
                for i in pk {
                    let c = SQLValue.compare(ra[i], rb[i])
                    if c != 0 { return c < 0 }
                }
                return a < b
            }
        }
        orderCache = ids
        return ids
    }

    public func row(_ id: Int) -> [SQLValue]? { rows[id] }

    public func value(_ id: Int, _ column: String) -> SQLValue {
        guard let r = rows[id], let c = self.column(column) else { return .null }
        return r[c]
    }

    /// Inserts a row given by column name; missing columns get defaults. Returns nil when the
    /// primary key already exists (H2 would throw; callers treat that as "skipped").
    @discardableResult
    public func insert(_ values: [String: SQLValue]) -> Int? {
        var row = columns.map { $0.defaultValue }
        for (k, v) in values {
            if let i = column(k) { row[i] = columns[i].type.coerce(v) }
        }
        return insertRow(row)
    }

    @discardableResult
    public func insertRow(_ row: [SQLValue]) -> Int? {
        if !primaryKey.isEmpty {
            let key = primaryKey.map { row[$0] }
            if !lookup(primaryKey, key).isEmpty { return nil }
        }
        let id = nextRowId
        nextRowId += 1
        rows[id] = row
        for (cols, _) in indexes {
            indexes[cols]![cols.map { row[$0] }, default: []].insert(id)
        }
        orderCache = nil
        return id
    }

    public func delete(_ ids: [Int]) {
        for id in ids {
            guard let row = rows.removeValue(forKey: id) else { continue }
            for (cols, _) in indexes {
                let k = cols.map { row[$0] }
                indexes[cols]![k]?.remove(id)
            }
        }
        if !ids.isEmpty { orderCache = nil }
    }

    public func update(_ ids: [Int], _ values: [String: SQLValue]) {
        let pairs = values.compactMap { k, v in column(k).map { ($0, v) } }
        for id in ids {
            guard var row = rows[id] else { continue }
            let old = row
            for (i, v) in pairs { row[i] = columns[i].type.coerce(v) }
            rows[id] = row
            for (cols, _) in indexes {
                let ok = cols.map { old[$0] }, nk = cols.map { row[$0] }
                if ok != nk {
                    indexes[cols]![ok]?.remove(id)
                    indexes[cols]![nk, default: []].insert(id)
                }
            }
        }
        if !ids.isEmpty { orderCache = nil }
    }

    public func removeAll() {
        rows = [:]
        indexes = [:]
        orderCache = nil
    }

    // MARK: queries

    private func lookup(_ cols: [Int], _ key: [SQLValue]) -> Set<Int> {
        if indexes[cols] == nil {
            var idx: [[SQLValue]: Set<Int>] = [:]
            for (id, r) in rows { idx[cols.map { r[$0] }, default: []].insert(id) }
            indexes[cols] = idx
        }
        return indexes[cols]![key] ?? []
    }

    /// Row ids (scan order) where every named column equals the value (SQL `=`; NULL never matches).
    public func select(where conditions: [(String, SQLValue)] = [], filter: (([SQLValue]) -> Bool)? = nil) -> [Int] {
        var candidates: [Int]
        if conditions.isEmpty {
            candidates = rowIds()
        } else {
            var cols: [Int] = []
            var key: [SQLValue] = []
            for (n, v) in conditions {
                guard let c = column(n) else { return [] }
                if v.isNull { return [] }
                cols.append(c)
                key.append(columns[c].type.coerce(v))
            }
            let hit = lookup(cols, key)
            if hit.isEmpty { return [] }
            if hit.count == 1 {
                candidates = Array(hit)
            } else {
                let order = rowIds()
                candidates = order.filter { hit.contains($0) }
            }
        }
        guard let f = filter else { return candidates }
        return candidates.filter { f(rows[$0]!) }
    }

    /// Rows as dictionaries keyed by upper-case column name.
    public func rowDict(_ id: Int) -> [String: SQLValue] {
        var d: [String: SQLValue] = [:]
        if let r = rows[id] { for (i, c) in columns.enumerated() { d[c.name] = r[i] } }
        return d
    }
}

/// The set of tables and sequences behind one `IEngineImpl` (Java: one H2 connection).
public final class SQLDatabase {
    public private(set) var tables: [String: SQLTable] = [:]
    /// Sequence name (lower-case, prefixed) -> next value to hand out.
    public var sequences: [String: Int] = [:]

    public init() {}

    public func table(_ name: String) -> SQLTable? { tables[name.lowercased()] }

    @discardableResult
    public func createTable(_ name: String, _ columns: [SQLColumn], primaryKey: [String] = []) -> SQLTable {
        if let t = table(name) { return t }
        let t = SQLTable(name: name, columns: columns, primaryKey: primaryKey)
        tables[t.name] = t
        return t
    }

    public func dropTable(_ name: String) { tables[name.lowercased()] = nil }

    /// `CREATE SEQUENCE name START start` (replaces an existing one like Java's DROP+CREATE).
    public func createSequence(_ name: String, start: Int = 1) { sequences[name.lowercased()] = start }

    public func hasSequence(_ name: String) -> Bool { sequences[name.lowercased()] != nil }

    /// `nextval(name)`; creates the sequence (start 1) when missing.
    public func nextValue(_ name: String) -> Int {
        let k = name.lowercased()
        let v = sequences[k] ?? 1
        sequences[k] = v + 1
        return v
    }
}

/// Java formatting helpers that must match the JVM output byte for byte.
public enum JavaFormat {
    /// `String.compareTo` (UTF-16 code unit order).
    public static func compareUTF16(_ a: String, _ b: String) -> Int {
        var ia = a.utf16.makeIterator(), ib = b.utf16.makeIterator()
        while true {
            switch (ia.next(), ib.next()) {
            case (nil, nil): return 0
            case (nil, _): return -1
            case (_, nil): return 1
            case let (x?, y?): if x != y { return x < y ? -1 : 1 }
            }
        }
    }

    /// `Double.toString(double)`.
    public static func doubleToString(_ d: Double) -> String {
        if d.isNaN { return "NaN" }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        if d == 0 { return d.sign == .minus ? "-0.0" : "0.0" }
        let neg = d < 0
        let a = abs(d)
        // Shortest round-trip digits from Swift, then re-laid-out the Java way.
        var s = "\(a)"   // e.g. "1234.5", "1e-05", "1.2345e+20"
        var exp = 0
        if let e = s.firstIndex(where: { $0 == "e" || $0 == "E" }) {
            exp = Int(s[s.index(after: e)...])!
            s = String(s[..<e])
        }
        var intPart = s, frac = ""
        if let dot = s.firstIndex(of: ".") {
            intPart = String(s[..<dot])
            frac = String(s[s.index(after: dot)...])
        }
        var digits = intPart + frac
        var pointPos = intPart.count + exp   // decimal point after `pointPos` digits
        while digits.count > 1 && digits.first == "0" { digits.removeFirst(); pointPos -= 1 }
        while digits.count > 1 && digits.last == "0" { digits.removeLast() }
        var out: String
        if a >= 1e-3 && a < 1e7 {
            if pointPos <= 0 {
                out = "0." + String(repeating: "0", count: -pointPos) + digits
            } else if pointPos >= digits.count {
                out = digits + String(repeating: "0", count: pointPos - digits.count) + ".0"
            } else {
                let i = digits.index(digits.startIndex, offsetBy: pointPos)
                out = String(digits[..<i]) + "." + String(digits[i...])
            }
        } else {
            let first = digits.first!
            let rest = digits.dropFirst()
            out = String(first) + "." + (rest.isEmpty ? "0" : String(rest)) + "E" + String(pointPos - 1)
        }
        return neg ? "-" + out : out
    }
}
