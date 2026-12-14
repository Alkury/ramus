// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.excel.{Importer,ComplexImport,ImportRule}.
//
// Import of a sheet into a qualifier. Model of the Java algorithm:
//  * Row 0 holds column headers (contiguous cells from column A). If any header
//    cell is empty, row 1 is a second header line whose texts are appended,
//    and data starts at row 2 instead of row 1.
//  * Each target field (attribute, or Table-attribute column) is mapped to
//    "do not import", "sheet name" or one sheet column.
//  * Data rows are read until the first missing row. A non-empty value in the
//    name attribute's column starts a new element; following rows with an empty
//    name continue the same element (e.g. add more rows to its Table attributes).
//  * "Unique names": if an element with that name already exists, the whole
//    block (that row and its continuation rows) is skipped — existing elements
//    are never updated.
//  * Empty cells inside a block repeat the previous non-empty value of the same
//    column within that block ("fill down").

import Foundation

/// Where a field takes its value from (Java ImportRule.column: -2 / -1 / n).
public enum ExcelColumnSource: Hashable, Sendable {
    case doNotImport
    case sheetName
    case column(Int)

    /// Index in the dialog's combo list [Do not import, Sheet name, header0, header1, ...].
    public init(choiceIndex: Int) {
        switch choiceIndex {
        case ..<1: self = .doNotImport
        case 1: self = .sheetName
        default: self = .column(choiceIndex - 2)
        }
    }

    public var choiceIndex: Int {
        switch self {
        case .doNotImport: return 0
        case .sheetName: return 1
        case .column(let c): return c + 2
        }
    }
}

public struct ExcelImportRule: Hashable, Sendable {
    public var field: ExcelImportField
    public var source: ExcelColumnSource
    public init(field: ExcelImportField, source: ExcelColumnSource) { self.field = field; self.source = source }
}

/// Header analysis of one sheet (Java `Importer.createSheetSelect` header part).
public struct ExcelSheetLayout: Equatable, Sendable {
    public var sheetName: String
    /// Column captions; index = sheet column.
    public var headers: [String]
    /// Zero-based index of the first data row (1, or 2 with a two-line header).
    public var firstDataRow: Int

    public init(sheet: Sheet) {
        sheetName = sheet.name
        var headers: [String] = []
        var start = 1
        var c = 0
        while let cell = sheet[0, c] {
            let v = cell.value.stringValue
            if v.isEmpty { start = 2 }
            headers.append(v)
            c += 1
        }
        if start > 1 {
            for i in headers.indices {
                let t = sheet.value(row: 1, column: i).stringValue
                if !t.isEmpty { headers[i] += " " + t }
            }
        }
        self.headers = headers
        firstDataRow = start
    }

    /// Combo items: localized "Do not import", "Sheet name", then the headers.
    public func columnChoices(strings: ExcelStrings = .current) -> [String] {
        [strings.doNotImport, strings.sheetName] + headers
    }
}

public struct ExcelImportOptions: Sendable {
    /// Java "Apply to all sheets (not recommended)": the mapping of the selected sheet is
    /// applied to every sheet of the workbook. Default false.
    public var applyToAllSheets = false
    /// Java "Unique Item" ("do not create duplicates with the same names"). Default true.
    public var uniqueNames = true
    /// Locale for number/date text parsing and number-to-text formatting.
    public var locale: Locale = .current
    public var timeZone: TimeZone = .current
    public init() {}
}

public struct ExcelImportSummary: Equatable, Sendable {
    public var createdElements: [ExcelElementID] = []
    /// Names that already existed and were skipped because of `uniqueNames`.
    public var skippedExistingNames: [String] = []
    public var processedRows = 0
    /// Swallowed per-cell failures (Java printed stack traces).
    public var problems: [String] = []
}

public final class ExcelImporter {
    public let target: ExcelImportTarget
    public var options: ExcelImportOptions

    public init(target: ExcelImportTarget, options: ExcelImportOptions = ExcelImportOptions()) {
        self.target = target
        self.options = options
    }

    /// Default mapping: every field "do not import" (Java), except fields whose label equals
    /// a header (case-insensitive) — a convenience the UI may use as initial selection.
    public static func suggestedRules(fields: [ExcelImportField], layout: ExcelSheetLayout) -> [ExcelImportRule] {
        fields.map { f in
            let key = f.label.trimmingCharacters(in: .whitespaces).lowercased()
            if let i = layout.headers.firstIndex(where: { $0.trimmingCharacters(in: .whitespaces).lowercased() == key }) {
                return ExcelImportRule(field: f, source: .column(i))
            }
            return ExcelImportRule(field: f, source: .doNotImport)
        }
    }

    /// Java `Importer.onOk`: imports the selected sheet (or all sheets) inside one transaction.
    @discardableResult
    public func run(workbook: Workbook, selectedSheet: Int, rules: [ExcelImportRule]) -> ExcelImportSummary {
        var summary = ExcelImportSummary()
        let active = rules.filter { $0.source != .doNotImport }
        target.beginImport()
        defer { target.endImport() }
        if options.applyToAllSheets {
            for sheet in workbook.sheets {
                importSheet(sheet, layout: ExcelSheetLayout(sheet: sheet), rules: active, summary: &summary)
            }
        } else if workbook.sheets.indices.contains(selectedSheet) {
            let sheet = workbook.sheets[selectedSheet]
            importSheet(sheet, layout: ExcelSheetLayout(sheet: sheet), rules: active, summary: &summary)
        }
        return summary
    }

    // MARK: - ComplexImport

    private struct ActiveRule {
        var rule: ExcelImportRule
        /// Java ImportRule.object: last non-empty value within the current element.
        var memory: ExcelImportValue?
    }

    func importSheet(_ sheet: Sheet, layout: ExcelSheetLayout, rules: [ExcelImportRule], summary: inout ExcelImportSummary) {
        var active = rules.map { ActiveRule(rule: $0, memory: nil) }
        let nameAttribute = target.nameAttribute
        var current: ExcelElementID?
        var row = layout.firstDataRow

        while sheet.hasRow(row) {
            summary.processedRows += 1
            for rule in active.map(\.rule)
            where rule.field.attribute == nameAttribute && rule.field.tableAttribute == nil {
                let s: String
                switch rule.source {
                case .column(let c): s = sheet.value(row: row, column: c).stringValue
                case .sheetName: s = sheet.name
                case .doNotImport: continue
                }
                guard !s.isEmpty else { continue }
                if options.uniqueNames, target.findElement(named: s) != nil {
                    current = nil
                    summary.skippedExistingNames.append(s)
                } else {
                    do {
                        let id = try target.createElement()
                        current = id
                        summary.createdElements.append(id)
                    } catch {
                        current = nil
                        summary.problems.append("row \(row + 1): cannot create element: \(error)")
                    }
                }
                for i in active.indices { active[i].memory = nil }
            }

            if let element = current {
                var tableElements: [ExcelAttributeID: ExcelElementID] = [:]
                func tableElement(for attribute: ExcelAttributeID) throws -> ExcelElementID {
                    if let t = tableElements[attribute] { return t }
                    let t = try target.createTableElement(tableAttribute: attribute, owner: element)
                    tableElements[attribute] = t
                    return t
                }
                for i in active.indices {
                    let field = active[i].rule.field
                    do {
                        switch active[i].rule.source {
                        case .doNotImport:
                            continue
                        case .sheetName:
                            if let ta = field.tableAttribute {
                                let te = try tableElement(for: field.attribute)
                                setSheetName(sheet.name, element: te, attribute: ta, summary: &summary)
                            } else {
                                setSheetName(sheet.name, element: element, attribute: field.attribute, summary: &summary)
                            }
                        case .column(let c):
                            guard let cell = sheet[row, c] else { continue }
                            if let ta = field.tableAttribute {
                                if cell.value.isEmpty { continue }   // ComplexImport.isNull
                                let te = try tableElement(for: field.attribute)
                                try fill(element: te, attribute: ta, kind: field.kind, value: cell.value, rule: &active[i])
                            } else {
                                try fill(element: element, attribute: field.attribute, kind: field.kind, value: cell.value, rule: &active[i])
                            }
                        }
                    } catch {
                        summary.problems.append("row \(row + 1), \(field.label): \(error)")
                    }
                }
            }
            row += 1
        }
    }

    /// Java `fill(element, null, ...)`: the raw sheet name, errors ignored.
    private func setSheetName(_ name: String, element: ExcelElementID, attribute: ExcelAttributeID, summary: inout ExcelImportSummary) {
        do { try target.setValue(.text(name), element: element, attribute: attribute) } catch {
            summary.problems.append("sheet name → attribute \(attribute): \(error)")
        }
    }

    /// Java `ComplexImport.fill(element, cell, attribute, rule)`.
    private func fill(element: ExcelElementID, attribute: ExcelAttributeID, kind: ExcelAttributeKind,
                      value cellValue: CellValue, rule: inout ActiveRule) throws {
        // EObject construction: strings, numbers and dates; blank → ""; booleans/errors are ignored.
        let object: CellValue
        switch cellValue {
        case .string, .number, .date: object = cellValue
        case .empty: object = .string("")
        case .bool, .error: return
        }

        if case .string("") = object, target.hasValue(element: element, attribute: attribute) {
            try store(nil, element: element, attribute: attribute, rule: &rule)
            return
        }

        let conv = ValueConversion(locale: options.locale, timeZone: options.timeZone)
        let value: ExcelImportValue?
        switch kind {
        case .double:
            value = .double(conv.double(object))
        case .text:
            value = .text(conv.string(object))
        case .date:
            guard let d = conv.date(object) else {
                if case .string("") = object { return }   // Java: parse("") threw → nothing set
                throw ExcelImportError.notADate(conv.string(object))
            }
            value = .date(d)
        case .long:
            value = .long(conv.long(object))
        case .otherElement:
            let s = conv.string(object)
            guard !s.isEmpty else { return }
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            var ref = target.findReferencedElement(named: trimmed, attribute: attribute)
            if ref == nil {
                // Java created it with the untrimmed text, so " X " was never found again and
                // duplicated on every row; the port creates it with the trimmed name.
                guard let created = try target.createReferencedElement(named: trimmed, attribute: attribute) else { return }
                ref = created
            }
            value = .element(ref!)
        case .other:
            switch object {
            case .string(let s): value = .text(s)
            case .number(let d): value = .double(d)
            case .date(let d): value = .date(d)
            default: value = nil
            }
        }
        try store(value, element: element, attribute: attribute, rule: &rule)
    }

    /// Java `ComplexImport.setAttribute`: empty values reuse the rule's remembered value.
    private func store(_ value: ExcelImportValue?, element: ExcelElementID, attribute: ExcelAttributeID, rule: inout ActiveRule) throws {
        var v = value
        if v == nil || v == .text("") {
            v = rule.memory
        } else {
            rule.memory = v
        }
        try target.setValue(v, element: element, attribute: attribute)
    }
}

public enum ExcelImportError: Error, Equatable {
    case notADate(String)
}

/// EObject-style conversions (com.ramussoft.eval.EObject) for cell values.
struct ValueConversion {
    let locale: Locale
    let timeZone: TimeZone

    private var numberFormatter: NumberFormatter {
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 3        // java.text.DecimalFormat() default "#,##0.###"
        f.roundingMode = .halfEven
        return f
    }

    /// EObject.stringValue
    func string(_ v: CellValue) -> String {
        switch v {
        case .string(let s): return s
        case .number(let d): return numberFormatter.string(from: NSNumber(value: d)) ?? CellValue.format(d)
        case .date(let d):
            let f = DateFormatter()
            f.locale = locale; f.timeZone = timeZone
            f.dateStyle = .short; f.timeStyle = .none
            return f.string(from: d)
        default: return v.stringValue
        }
    }

    /// EObject.doubleValue (parse failure → 0, as in Java).
    func double(_ v: CellValue) -> Double {
        switch v {
        case .number(let d): return d
        case .date(let d): return ExcelDate.serial(from: d, timeZone: timeZone)
        case .string(let s):
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return 0 }
            let f = numberFormatter
            f.isLenient = true
            if let n = f.number(from: t) { return n.doubleValue }
            if let d = Double(t) { return d }
            // Java's DecimalFormat.parse accepts the longest numeric prefix ("12 kg" → 12).
            var prefix = ""
            for ch in t {
                if ch.isNumber || ch == "-" || ch == "." || ch == "," { prefix.append(ch) } else { break }
            }
            return f.number(from: prefix)?.doubleValue ?? Double(prefix) ?? 0
        default: return 0
        }
    }

    /// EObject.longValue (truncating).
    func long(_ v: CellValue) -> Int64 {
        let d = double(v)
        guard d.isFinite else { return 0 }
        return Int64(max(min(d, 9.2e18), -9.2e18))
    }

    /// EObject.dateValue. Numbers are treated as Excel serial dates (Java misread them as
    /// milliseconds since 1970); strings use the locale's short date format, then ISO.
    func date(_ v: CellValue) -> Date? {
        switch v {
        case .date(let d): return d
        case .number(let n): return ExcelDate.date(fromSerial: n, timeZone: timeZone)
        case .string(let s):
            let t = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return nil }
            let f = DateFormatter()
            f.locale = locale; f.timeZone = timeZone
            f.dateStyle = .short; f.timeStyle = .none
            f.isLenient = true
            if let d = f.date(from: t) { return d }
            f.dateStyle = .medium
            if let d = f.date(from: t) { return d }
            return ISODate.parse(t, timeZone: timeZone)
        default: return nil
        }
    }
}
