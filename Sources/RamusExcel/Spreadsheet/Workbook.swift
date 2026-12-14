// Part of Ramus for macOS, GPL-3.0.
//
// A small, dependency-free in-memory spreadsheet model used by the .xlsx
// writer/reader and the legacy .xls (BIFF8) reader.

import Foundation

// MARK: - Values

/// The value stored in a cell.
public enum CellValue: Hashable, Sendable {
    /// A cell that exists (e.g. carries a style) but holds no value.
    case empty
    case string(String)
    case number(Double)
    case bool(Bool)
    /// A date/time. Stored in files as a serial number with a date number format.
    case date(Date)
    /// An error literal such as `#N/A` or `#DIV/0!`.
    case error(String)

    public var isEmpty: Bool {
        switch self {
        case .empty: return true
        case .string(let s): return s.isEmpty
        default: return false
        }
    }

    /// Plain-text rendering used by the importer (header labels, names, text attributes).
    /// Integral numbers render without a fraction ("5", not "5.0").
    public var stringValue: String {
        switch self {
        case .empty: return ""
        case .string(let s): return s
        case .number(let d): return CellValue.format(d)
        case .bool(let b): return b ? "TRUE" : "FALSE"
        case .date(let d):
            let f = DateFormatter()
            f.dateStyle = .short
            f.timeStyle = .none
            return f.string(from: d)
        case .error(let e): return e
        }
    }

    static func format(_ d: Double) -> String {
        if d.isFinite, d == d.rounded(), abs(d) < 1e15 {
            return String(Int64(d))
        }
        return String(d)
    }
}

// MARK: - Styles

public enum BorderLineStyle: String, Sendable, Hashable, CaseIterable {
    case none, thin, medium, thick, dashed, dotted, double, hair
}

public enum HorizontalAlignment: String, Sendable, Hashable {
    case general, left, center, right, fill, justify
}

public enum VerticalAlignment: String, Sendable, Hashable {
    case bottom, center, top, justify
}

public struct CellBorders: Hashable, Sendable {
    public var left: BorderLineStyle
    public var right: BorderLineStyle
    public var top: BorderLineStyle
    public var bottom: BorderLineStyle
    /// Colour of all four edges as "RRGGBB"; nil = automatic (black).
    public var color: String?

    public init(left: BorderLineStyle = .none, right: BorderLineStyle = .none,
                top: BorderLineStyle = .none, bottom: BorderLineStyle = .none, color: String? = nil) {
        self.left = left; self.right = right; self.top = top; self.bottom = bottom; self.color = color
    }

    public static let none = CellBorders()
    public static func all(_ style: BorderLineStyle, color: String? = nil) -> CellBorders {
        CellBorders(left: style, right: style, top: style, bottom: style, color: color)
    }
    public var isNone: Bool { left == .none && right == .none && top == .none && bottom == .none }
}

/// Cell formatting. `CellStyle()` is the workbook default style.
public struct CellStyle: Hashable, Sendable {
    public var bold: Bool
    public var italic: Bool
    /// Font size in points; nil = default (11).
    public var fontSize: Double?
    /// Solid background fill as "RRGGBB"; nil = no fill.
    public var fillColor: String?
    public var borders: CellBorders
    public var horizontalAlignment: HorizontalAlignment
    public var verticalAlignment: VerticalAlignment
    public var wrapText: Bool
    /// Excel number format code, e.g. "m/d/yy", "0.00", "@". nil = General.
    public var numberFormat: String?

    public init(bold: Bool = false, italic: Bool = false, fontSize: Double? = nil, fillColor: String? = nil,
                borders: CellBorders = .none, horizontalAlignment: HorizontalAlignment = .general,
                verticalAlignment: VerticalAlignment = .bottom, wrapText: Bool = false, numberFormat: String? = nil) {
        self.bold = bold; self.italic = italic; self.fontSize = fontSize; self.fillColor = fillColor
        self.borders = borders; self.horizontalAlignment = horizontalAlignment
        self.verticalAlignment = verticalAlignment; self.wrapText = wrapText; self.numberFormat = numberFormat
    }

    public static let `default` = CellStyle()
}

// MARK: - Cell / Row / Sheet

public struct Cell: Equatable, Sendable {
    public var value: CellValue
    public var style: CellStyle?
    /// Formula text without the leading "=" (read from files; written back with `value` as cached result).
    public var formula: String?

    public init(_ value: CellValue, style: CellStyle? = nil, formula: String? = nil) {
        self.value = value; self.style = style; self.formula = formula
    }
}

public struct SheetRow: Equatable, Sendable {
    public var cells: [Int: Cell] = [:]
    /// Height in points; nil = default.
    public var height: Double?
    public init() {}
}

public struct Sheet: Equatable, Sendable {
    public var name: String
    /// Sparse rows keyed by zero-based row index.
    public private(set) var rows: [Int: SheetRow] = [:]
    /// Column widths in Excel character units, keyed by zero-based column index.
    public var columnWidths: [Int: Double] = [:]
    public var showGridLines = true
    /// Print setting: scale to fit page width.
    public var fitToPage = false
    /// Print setting: centre horizontally on page.
    public var horizontallyCentered = false
    /// Number of top rows frozen while scrolling (0 = none).
    public var frozenRows = 0

    public init(name: String) { self.name = name }

    public subscript(row: Int, column: Int) -> Cell? {
        get { rows[row]?.cells[column] }
        set {
            precondition(row >= 0 && column >= 0, "negative cell index")
            if let newValue {
                rows[row, default: SheetRow()].cells[column] = newValue
            } else {
                rows[row]?.cells[column] = nil
            }
        }
    }

    /// Convenience accessor for the value (`.empty` when the cell does not exist).
    public func value(row: Int, column: Int) -> CellValue {
        rows[row]?.cells[column]?.value ?? .empty
    }

    public mutating func set(_ value: CellValue, row: Int, column: Int, style: CellStyle? = nil) {
        self[row, column] = Cell(value, style: style)
    }

    /// Marks a row as present (even with no cells) and optionally sets its height.
    public mutating func touchRow(_ row: Int, height: Double? = nil) {
        rows[row, default: SheetRow()].height = height ?? rows[row]?.height
    }

    public mutating func setRowHeight(_ height: Double?, row: Int) {
        rows[row, default: SheetRow()].height = height
    }

    /// True when the row exists in the file (POI's `sheet.getRow(i) != null`).
    public func hasRow(_ row: Int) -> Bool { rows[row] != nil }

    public var sortedRowIndices: [Int] { rows.keys.sorted() }

    /// Index of the last row, or -1 when the sheet is empty.
    public var lastRowIndex: Int { rows.keys.max() ?? -1 }

    /// Index of the last column used in any row, or -1.
    public var lastColumnIndex: Int {
        rows.values.reduce(-1) { max($0, $1.cells.keys.max() ?? -1) }
    }

    /// Row values as a dense array up to the last used column of that row.
    public func rowValues(_ row: Int) -> [CellValue] {
        guard let r = rows[row], let last = r.cells.keys.max() else { return [] }
        return (0...last).map { r.cells[$0]?.value ?? .empty }
    }

    mutating func setRowStorage(_ storage: [Int: SheetRow]) { rows = storage }
}

// MARK: - Workbook

public struct Workbook: Equatable, Sendable {
    public var sheets: [Sheet]
    /// Use the 1904 date system (old Mac Excel). Only affects serial conversion.
    public var date1904 = false

    public init(sheets: [Sheet] = []) { self.sheets = sheets }

    public func sheet(named name: String) -> Sheet? {
        sheets.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// Appends a sheet whose name is made valid and unique (see `validSheetName`). Returns its index.
    @discardableResult
    public mutating func addSheet(named proposed: String?) -> Int {
        let name = Workbook.validSheetName(proposed, existing: sheets.map(\.name))
        sheets.append(Sheet(name: name))
        return sheets.count - 1
    }

    /// Excel sheet names: 1...31 chars, none of `[]:*?/\`, not starting/ending with `'`,
    /// unique case-insensitively. Empty → "SheetN" (POI's default naming).
    public static func validSheetName(_ proposed: String?, existing: [String]) -> String {
        let forbidden = CharacterSet(charactersIn: "[]:*?/\\")
        var name = String((proposed ?? "").unicodeScalars.map { forbidden.contains($0) ? "_" : Character($0) })
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
        if name.count > 31 { name = String(name.prefix(31)) }
        let taken = Set(existing.map { $0.lowercased() })
        if name.isEmpty {
            var i = existing.count
            repeat { name = "Sheet\(i)"; i += 1 } while taken.contains(name.lowercased())
            return name
        }
        if !taken.contains(name.lowercased()) { return name }
        var n = 2
        while true {
            let suffix = " (\(n))"
            let candidate = String(name.prefix(31 - suffix.count)) + suffix
            if !taken.contains(candidate.lowercased()) { return candidate }
            n += 1
        }
    }
}

// MARK: - Errors

public enum SpreadsheetError: Error, Equatable, LocalizedError {
    case unrecognizedFormat
    case corrupt(String)
    case encrypted
    case unsupportedVersion(String)

    public var errorDescription: String? {
        switch self {
        case .unrecognizedFormat: return "The file is not an Excel workbook (.xlsx or .xls)."
        case .corrupt(let s): return "The workbook is damaged: \(s)"
        case .encrypted: return "The workbook is password-protected."
        case .unsupportedVersion(let s): return "Unsupported Excel version: \(s)"
        }
    }
}

// MARK: - Cell references

public enum CellReference {
    /// 0 → "A", 25 → "Z", 26 → "AA".
    public static func columnName(_ index: Int) -> String {
        var n = index + 1
        var chars: [Character] = []
        while n > 0 {
            let r = (n - 1) % 26
            chars.append(Character(UnicodeScalar(UInt8(65 + r))))
            n = (n - 1) / 26
        }
        return String(chars.reversed())
    }

    /// (row: 0, column: 0) → "A1".
    public static func string(row: Int, column: Int) -> String {
        columnName(column) + String(row + 1)
    }

    /// "B3" → (row: 2, column: 1); also accepts "$B$3". Returns nil if malformed.
    public static func parse(_ ref: String) -> (row: Int, column: Int)? {
        var col = 0, row = 0, sawLetter = false, sawDigit = false
        for u in ref.utf8 {
            switch u {
            case UInt8(ascii: "$"): continue
            case UInt8(ascii: "A")...UInt8(ascii: "Z"):
                if sawDigit { return nil }
                col = col * 26 + Int(u - 64); sawLetter = true
            case UInt8(ascii: "a")...UInt8(ascii: "z"):
                if sawDigit { return nil }
                col = col * 26 + Int(u - 96); sawLetter = true
            case UInt8(ascii: "0")...UInt8(ascii: "9"):
                row = row * 10 + Int(u - 48); sawDigit = true
            default: return nil
            }
        }
        guard sawLetter, sawDigit, row > 0 else { return nil }
        return (row - 1, col - 1)
    }

    /// Column part only ("C" or "C7") → 2.
    static func parseColumn(_ ref: String) -> Int? {
        var col = 0, saw = false
        for u in ref.utf8 {
            switch u {
            case UInt8(ascii: "A")...UInt8(ascii: "Z"): col = col * 26 + Int(u - 64); saw = true
            case UInt8(ascii: "a")...UInt8(ascii: "z"): col = col * 26 + Int(u - 96); saw = true
            case UInt8(ascii: "$"): continue
            default: return saw ? col - 1 : nil
            }
        }
        return saw ? col - 1 : nil
    }
}
