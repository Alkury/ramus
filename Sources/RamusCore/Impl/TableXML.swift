// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.core.impl.{XmlDates,TableToXML,XMLToTable,
// FileMetadata}.

import Foundation

/// Java `XmlDates`: ISO-8601 UTC with milliseconds for writing; ISO plus the legacy
/// `SimpleDateFormat` patterns older Ramus versions wrote (default time zone) for reading.
public enum XmlDates {
    private static let iso: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'"
        f.isLenient = false
        return f
    }()

    private static let legacy: [DateFormatter] = ["M/d/yy h:mm a", "M/d/yy, h:mm a", "dd.MM.yy HH:mm", "dd.MM.yy, HH:mm"].map {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone.current
        f.dateFormat = $0
        f.isLenient = true
        f.twoDigitStartDate = Calendar(identifier: .gregorian).date(byAdding: .year, value: -80, to: Date())
        return f
    }

    private static let lock = NSLock()

    /// Java `format(Object)`.
    public static func format(_ date: Date) -> String {
        lock.lock(); defer { lock.unlock() }
        // Java truncates to milliseconds.
        let ms = (date.timeIntervalSince1970 * 1000).rounded(.down) / 1000
        return iso.string(from: Date(timeIntervalSince1970: ms))
    }

    /// Java `parse(String)`; nil == Java `ParseException`.
    public static func parse(_ value: String) -> Date? {
        lock.lock(); defer { lock.unlock() }
        if let d = iso.date(from: value) { return d }
        for f in legacy { if let d = f.date(from: value) { return d } }
        return nil
    }
}

/// Java `FileMetadata`: the parsed `data/application_metadata.xml`.
public struct FileMetadata: Hashable {
    public var plugins: [String]
    public var applicationVersion: String?
    public var fileOpenMinimumVersion: String?

    public init(properties: [String: String]) {
        let count = Int(properties["PluginCount"] ?? "0") ?? 0
        plugins = (0..<count).map { properties["Plugin_\($0)"] ?? "" }
        applicationVersion = properties["ApplicationVersion"]
        fileOpenMinimumVersion = properties["FileOpenMinimumVersion"]
    }
}

/// One table as stored in an `.rsf` (`<table><fields/><data/></table>`).
public struct TableDump {
    public struct Field: Hashable {
        public var id: String
        public var name: String
        public var typeName: String
    }
    public var tableName: String
    public var fields: [Field]
    /// Row cells keyed by field id; absent key == NULL.
    public var rows: [[String: String]]
}

/// Java `TableToXML` / `XMLToTable`.
public enum TableXML {
    private static let digits: [String] = (0..<256).map { String(format: "%02X", $0) }

    /// Java `TableToXML.ByteAConverter.toHexString`: each signed byte + 128 as two hex digits.
    public static func hex(_ data: Data) -> String {
        var s = ""
        s.reserveCapacity(data.count * 2)
        for b in data { s += digits[Int(Int8(bitPattern: b)) + 128] }
        return s
    }

    /// Inverse of `hex` (Java `XMLToTable.ByteAConverter`).
    public static func unhex(_ s: String) -> Data {
        var out = Data(capacity: s.utf8.count / 2)
        var it = s.utf8.makeIterator()
        func v(_ c: UInt8) -> Int { c >= UInt8(ascii: "A") ? Int(c) - 65 + 10 : Int(c) - 48 }
        while let a = it.next(), let b = it.next() {
            out.append(UInt8(bitPattern: Int8(truncatingIfNeeded: v(a) * 16 + v(b) - 128)))
        }
        return out
    }

    // MARK: writing

    /// Text escaping of the JDK XML serializer (`ToStream.characters`).
    static func escapeText(_ s: String, into out: inout String) {
        for u in s.unicodeScalars {
            switch u {
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            case "\r": out += "&#13;"
            case "\n", "\t": out.unicodeScalars.append(u)
            default:
                let v = u.value
                if v < 0x20 || (v >= 0x7F && v <= 0x9F) || v == 0x2028 { out += "&#\(v);" } else { out.unicodeScalars.append(u) }
            }
        }
    }

    /// Attribute escaping of the JDK XML serializer.
    static func escapeAttribute(_ s: String, into out: inout String) {
        for u in s.unicodeScalars {
            switch u {
            case "<": out += "&lt;"
            case ">": out += "&gt;"
            case "&": out += "&amp;"
            case "\"": out += "&quot;"
            case "\n": out += "&#10;"
            case "\r": out += "&#13;"
            case "\t": out += "&#9;"
            default:
                let v = u.value
                if v < 0x20 || (v >= 0x7F && v <= 0x9F) || v == 0x2028 { out += "&#\(v);" } else { out.unicodeScalars.append(u) }
            }
        }
    }

    /// Cell text for a value (Java `TableToXML` converters).
    public static func cellText(_ v: SQLValue, type: SQLType) -> String? {
        switch v {
        case .null: return nil
        case .bytes(let d): return hex(d)
        case .date(let d): return XmlDates.format(d)
        // Java: H2 reports BOOLEAN (not "bool"), so TableToXML used rs.getString -> "TRUE"/"FALSE".
        case .bool(let b): return b ? "TRUE" : "FALSE"
        default: return v.string
        }
    }

    /// Java `TableToXML.store()`: header, fields, rows ordered by all non-binary, non-CLOB
    /// columns (CLOB columns only if there are no others). `skipRow` mirrors `saveBranches`.
    public static func write(table: SQLTable, fileTableName: String, prefix: String,
                             skipRow: (([String: SQLValue]) -> Bool)? = nil) -> Data {
        var out = "<?xml version=\"1.0\" encoding=\"UTF-8\"?><table generate-from-table=\""
        escapeAttribute(fileTableName, into: &out)
        out += "\" prefix=\""
        escapeAttribute(prefix, into: &out)
        out += "\"><fields>"
        for (i, c) in table.columns.enumerated() {
            out += "<field id=\"\(i)\" name=\""
            escapeAttribute(c.name, into: &out)
            out += "\" type=\"\(c.type.rawValue)\"/>"
        }
        out += "</fields>"
        var plain: [Int] = [], text: [Int] = []
        for (i, c) in table.columns.enumerated() {
            switch c.type {
            case .varbinary: continue
            case .clob: text.append(i)
            default: plain.append(i)
            }
        }
        let orderCols = plain.isEmpty ? text : plain
        var ids = table.rowIds().sorted { a, b in
            let ra = table.row(a)!, rb = table.row(b)!
            for i in orderCols {
                let c = SQLValue.compare(ra[i], rb[i])
                if c != 0 { return c < 0 }
            }
            return a < b
        }
        if let skip = skipRow { ids = ids.filter { !skip(table.rowDict($0)) } }
        if ids.isEmpty {
            out += "<data/>"
        } else {
            out += "<data>"
            for id in ids {
                let r = table.row(id)!
                out += "<row>"
                for (i, c) in table.columns.enumerated() {
                    guard let t = cellText(r[i], type: c.type) else { continue }
                    if t.isEmpty {
                        out += "<f id=\"\(i)\"/>"
                    } else {
                        out += "<f id=\"\(i)\">"
                        escapeText(t, into: &out)
                        out += "</f>"
                    }
                }
                out += "</row>"
            }
            out += "</data>"
        }
        out += "</table>"
        return Data(out.utf8)
    }

    // MARK: reading

    /// Parses a table dump.
    public static func parse(_ data: Data) -> TableDump? {
        let d = DumpParser()
        let p = XMLParser(data: data)
        p.delegate = d
        p.shouldResolveExternalEntities = false
        guard p.parse() || d.sawTable else { return nil }
        return TableDump(tableName: d.tableName, fields: d.fields, rows: d.rows)
    }

    /// Java `XMLToTable.load()`: inserts dump rows into `table`, matching columns by name
    /// (case-insensitive). Columns missing from the file get `0` for `*_branch_id`,
    /// `Integer.MAX_VALUE` for `removed_branch_id` and NULL otherwise (not the SQL default,
    /// exactly like Java). Rows violating the primary key are skipped.
    @discardableResult
    public static func load(_ dump: TableDump, into table: SQLTable) -> Int {
        var byId: [String: (Int, SQLType?)] = [:]
        for f in dump.fields {
            if let c = table.column(f.name) { byId[f.id] = (c, SQLType(fileTypeName: f.typeName)) }
        }
        let template: [SQLValue] = table.columns.map { c in
            let n = c.name.lowercased()
            if n == "removed_branch_id" { return .int(Int(Int32.max)) }
            if n.hasSuffix("_branch_id") { return .int(0) }
            return .null
        }
        var inserted = 0
        for r in dump.rows {
            var row = template
            for (fid, text) in r {
                guard let (c, ftype) = byId[fid] else { continue }
                let colType = table.columns[c].type
                row[c] = colType.coerce(convert(text, fileType: ftype ?? colType, table: dump.tableName))
            }
            if table.insertRow(row) != nil { inserted += 1 }
        }
        return inserted
    }

    static func convert(_ text: String, fileType: SQLType, table: String) -> SQLValue {
        switch fileType {
        case .char, .clob: return .text(text)
        case .integer, .bigint: return Int(text.trimmingCharacters(in: .whitespaces)).map { .int($0) } ?? .null
        case .boolean: return .bool(text.lowercased() == "true")
        case .double: return Double(text).map { .double($0) } ?? .null
        case .varbinary: return .bytes(unhex(text))
        case .timestamp:
            if let d = XmlDates.parse(text) { return .date(d) }
            FileHandle.standardError.write(Data("Table \(table): unparsable date \"\(text)\", stored as an empty value\n".utf8))
            return .null
        }
    }

    private final class DumpParser: NSObject, XMLParserDelegate {
        var tableName = ""
        var fields: [TableDump.Field] = []
        var rows: [[String: String]] = []
        var sawTable = false
        private var row: [String: String]?
        private var fid: String?
        private var text = ""

        func parser(_ parser: XMLParser, didStartElement name: String, namespaceURI: String?,
                    qualifiedName: String?, attributes a: [String: String] = [:]) {
            switch name {
            case "table":
                sawTable = true
                tableName = a["generate-from-table"] ?? ""
            case "field":
                if row == nil, let id = a["id"], let n = a["name"] {
                    fields.append(.init(id: id, name: n, typeName: a["type"] ?? ""))
                }
            case "row": row = [:]
            case "f":
                fid = a["id"]
                text = ""
            default: break
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if fid != nil { text += string }
        }

        func parser(_ parser: XMLParser, didEndElement name: String, namespaceURI: String?, qualifiedName: String?) {
            if name == "f", let id = fid {
                row?[id] = text
                fid = nil
            } else if name == "row", let r = row {
                rows.append(r)
                row = nil
            }
        }
    }
}
