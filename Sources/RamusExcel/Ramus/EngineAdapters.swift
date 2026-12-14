// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.excel.{Exporter,Importer,ComplexImport}
// (the engine-facing parts) and the value getters of com.ramussoft.gui.attribute.*Plugin.
//
// Adapters that put the Ramus engine behind the ExcelExportSource / ExcelImportTarget seam.
// Engines are not thread-safe: use these on the thread that owns the engine.

import Foundation
import RamusCore
import RamusAttributes

// MARK: - Display formatting

/// Turns a raw attribute value into an exported cell value. Return nil for an empty cell.
/// `row` is the table row the value belongs to.
public typealias ExcelDisplayTextProvider = (_ attribute: Attribute, _ row: Row, _ value: Any?) -> ExcelExportValue?

/// Plain per-type formatting of attribute values, as the element table shows them
/// (Java: `RowTreeTableModel.getValueAt(...).toString()` with the plugins' value getters).
/// The workspace layer can replace it through `QualifierExportSource.displayTextProvider`.
public struct ExcelValueFormatter {
    public let engine: Engine
    public var locale: Locale

    public init(engine: Engine, locale: Locale = .current) {
        self.engine = engine
        self.locale = locale
    }

    /// Attribute types whose table cells carry no exportable value (Java `isLight() == false`).
    public static let heavyTypes: Set<String> = ["Core.Table", "Core.File", "Core.HTMLText", "Core.ElementList"]

    public static func isLight(_ attribute: Attribute) -> Bool {
        attribute.attributeType.isLight && !heavyTypes.contains(attribute.attributeType.description)
    }

    /// Java `DecimalFormatWithFix` default pattern "#,##0.###".
    public func formatNumber(_ d: Double) -> String {
        guard d.isFinite else { return "" }
        let f = NumberFormatter()
        f.locale = locale
        f.numberStyle = .decimal
        f.maximumFractionDigits = 3
        f.roundingMode = .halfEven
        return f.string(from: NSNumber(value: d)) ?? CellValue.format(d)
    }

    public func exportValue(attribute: Attribute, value: Any?, depth: Int = 0) -> ExcelExportValue? {
        guard let value else { return nil }
        let type = attribute.attributeType.description
        switch type {
        case "Core.Date":
            if let d = value as? Date { return .date(d) }
        case "Core.Double", "Core.Currency", "Core.Long":
            if let d = JavaValue.double(value) { return text(formatNumber(d)) }
        case "Core.Boolean":
            if let b = value as? Bool { return .text(b ? "true" : "false") }
        case "Core.OtherElement":
            // Java OtherElementValueGetter: the referenced element's display attribute.
            guard depth < 4, let id = JavaValue.long(value), let element = engine.element(withId: id) else { return nil }
            let property = engine.attributeValue(element: nil, attribute: attribute) as? OtherElementPropertyPersistent
            if let p = property, let shown = engine.attribute(withId: p.qualifierAttribute) {
                return exportValue(attribute: shown, value: engine.attributeValue(element: element, attribute: shown), depth: depth + 1)
            }
            return text(element.name)
        case "Core.Price":
            return nil            // Java Price.toString() == ""
        default:
            break
        }
        if let d = value as? Date { return .date(d) }
        if let s = value as? String { return text(s) }
        if let n = value as? NSNumber, !(value is Bool) { return text(formatNumber(n.doubleValue)) }
        return text(String(describing: value))
    }

    private func text(_ s: String) -> ExcelExportValue? { s.isEmpty ? nil : .text(s) }
}

// MARK: - Export source

/// `ExcelExportSource` over a qualifier's element table.
public final class QualifierExportSource: ExcelExportSource {
    public let engine: Engine
    public let qualifier: Qualifier
    /// Override to reproduce the workspace table's cell text. Default: `ExcelValueFormatter`.
    public var displayTextProvider: ExcelDisplayTextProvider
    private let providedRowSet: RowSet?

    /// - Parameter rowSet: the table's row set (its tree order is exported); nil builds a
    ///   temporary one over `qualifier.attributes`.
    public init(engine: Engine, qualifier: Qualifier, rowSet: RowSet? = nil, locale: Locale = .current) {
        self.engine = engine
        self.qualifier = qualifier
        self.providedRowSet = rowSet
        let formatter = ExcelValueFormatter(engine: engine, locale: locale)
        self.displayTextProvider = { attribute, _, value in formatter.exportValue(attribute: attribute, value: value) }
    }

    public var attributes: [Attribute] { qualifier.attributes }

    public var tableName: String { qualifier.name }

    public var exportColumns: [ExcelExportColumn] {
        attributes.map { ExcelExportColumn(name: $0.name, isLight: ExcelValueFormatter.isLight($0)) }
    }

    public func exportRows() -> [[ExcelExportValue?]] {
        let rowSet = providedRowSet ?? RowSet(engine: engine, qualifier: qualifier, attributes: attributes, readOnly: true)
        defer { if providedRowSet == nil { rowSet.close() } }
        let attrs = attributes
        return rowSet.allRows().map { row in
            attrs.map { a in
                ExcelValueFormatter.isLight(a) ? displayTextProvider(a, row, row.attribute(a)) : nil
            }
        }
    }
}

// MARK: - Import target

/// `ExcelImportTarget` over a qualifier of the engine. One `ExcelImporter.run` = one user
/// transaction (a single undo step).
public final class QualifierImportTarget: ExcelImportTarget {
    public let engine: Engine
    public let qualifier: Qualifier
    private var rowSet: RowSet?
    private let ownsRowSet: Bool
    private var startedTransaction = false
    private var elementCache: [Int: Element] = [:]
    private var attributeCache: [Int: Attribute] = [:]

    public init(engine: Engine, qualifier: Qualifier, rowSet: RowSet? = nil) {
        self.engine = engine
        self.qualifier = qualifier
        self.rowSet = rowSet
        self.ownsRowSet = rowSet == nil
    }

    // Fields

    public var importFields: [ExcelImportField] {
        var res: [ExcelImportField] = []
        for a in qualifier.attributes {
            attributeCache[a.id] = a
            if a.attributeType.description == "Core.Table" {
                guard let table = StandardAttributesPlugin.tableQualifier(engine, forAttribute: a) else { continue }
                for ta in table.attributes where Self.isImportable(ta) {
                    attributeCache[ta.id] = ta
                    res.append(ExcelImportField(attribute: a.id, tableAttribute: ta.id, label: a.name + "." + ta.name,
                                                kind: ExcelAttributeKind(typeName: ta.attributeType.description)))
                }
            } else if Self.isImportable(a) {
                res.append(ExcelImportField(attribute: a.id, label: a.name, kind: ExcelAttributeKind(typeName: a.attributeType.description)))
            }
        }
        return res
    }

    /// Java offered every attribute; values of these types cannot be built from a cell.
    static let nonImportableTypes: Set<String> = ["Core.File", "Core.HTMLText", "Core.ElementList", "Core.Price", "Core.Icon"]
    static func isImportable(_ a: Attribute) -> Bool { !nonImportableTypes.contains(a.attributeType.description) }

    public var nameAttribute: ExcelAttributeID? {
        qualifier.attributeForName >= 0 ? qualifier.attributeForName : nil
    }

    // Lookup helpers

    private func attribute(_ id: Int) throws -> Attribute {
        if let a = attributeCache[id] { return a }
        guard let a = engine.attribute(withId: id) else { throw ExcelEngineError.unknownAttribute(id) }
        attributeCache[id] = a
        return a
    }

    private func element(_ id: Int) throws -> Element {
        if let e = elementCache[id] { return e }
        guard let e = engine.element(withId: id) else { throw ExcelEngineError.unknownElement(id) }
        elementCache[id] = e
        return e
    }

    private func remember(_ e: Element) -> Int { elementCache[e.id] = e; return e.id }

    // Elements

    public func findElement(named name: String) -> ExcelElementID? {
        engine.element(named: name, qualifierId: qualifier.id).map(remember)
    }

    public func createElement() throws -> ExcelElementID {
        if rowSet == nil {
            rowSet = RowSet(engine: engine, qualifier: qualifier, attributes: qualifier.attributes)
        }
        guard let e = rowSet!.createRow(nil).element else { throw ExcelEngineError.creationFailed }
        return remember(e)
    }

    public func createTableElement(tableAttribute: ExcelAttributeID, owner: ExcelElementID) throws -> ExcelElementID {
        let a = try attribute(tableAttribute)
        guard StandardAttributesPlugin.tableQualifier(engine, forAttribute: a) != nil else {
            throw ExcelEngineError.missingTableQualifier(tableAttribute)
        }
        return remember(StandardAttributesPlugin.createTableElement(engine, attribute: a, element: try element(owner)))
    }

    // Values

    public func hasValue(element id: ExcelElementID, attribute aid: ExcelAttributeID) -> Bool {
        guard let e = try? element(id), let a = try? attribute(aid) else { return false }
        return engine.attributeValue(element: e, attribute: a) != nil
    }

    public func setValue(_ value: ExcelImportValue?, element id: ExcelElementID, attribute aid: ExcelAttributeID) throws {
        let e = try element(id), a = try attribute(aid)
        engine.setAttributeValue(element: e, attribute: a, value: try Self.engineValue(value, for: a))
    }

    /// Maps seam values to the value types of the simple attribute plugins.
    static func engineValue(_ value: ExcelImportValue?, for attribute: Attribute) throws -> Any? {
        guard let value else { return nil }
        let type = attribute.attributeType.description
        switch (type, value) {
        case ("Core.Boolean", .text(let s)):
            let l = s.trimmingCharacters(in: .whitespaces).lowercased()
            if ["true", "yes", "1", "да", "так", "x", "✓"].contains(l) { return true }
            if ["false", "no", "0", "нет", "ні", ""].contains(l) { return false }
            throw ExcelEngineError.typeMismatch(type, s)
        case ("Core.Boolean", .double(let d)): return d != 0
        case ("Core.Boolean", .long(let l)): return l != 0
        case ("Core.Double", .text(let s)), ("Core.Currency", .text(let s)), ("Core.Long", .text(let s)),
             ("Core.Date", .text(let s)), ("Core.OtherElement", .text(let s)):
            // Java threw inside the converter and the import skipped the cell.
            throw ExcelEngineError.typeMismatch(type, s)
        case ("Core.Long", .double(let d)): return Int(d)
        case ("Core.Text", .double(let d)), ("Core.Variant", .double(let d)): return CellValue.format(d)
        default: break
        }
        switch value {
        case .double(let d): return d
        case .text(let s): return s
        case .date(let d): return d
        case .long(let l): return Int(l)
        case .element(let id): return id
        }
    }

    // OtherElement

    private func referencedQualifier(_ aid: ExcelAttributeID) -> Qualifier? {
        guard let a = try? attribute(aid),
              let p = engine.attributeValue(element: nil, attribute: a) as? OtherElementPropertyPersistent,
              p.qualifier >= 0 else { return nil }
        return engine.qualifier(withId: p.qualifier)
    }

    public func findReferencedElement(named name: String, attribute aid: ExcelAttributeID) -> ExcelElementID? {
        guard let q = referencedQualifier(aid) else { return nil }
        return engine.element(named: name, qualifierId: q.id).map(remember)
    }

    public func createReferencedElement(named name: String, attribute aid: ExcelAttributeID) throws -> ExcelElementID? {
        guard let q = referencedQualifier(aid) else { throw ExcelEngineError.noReferencedQualifier(aid) }
        guard q.attributeForName >= 0, let nameAttr = engine.attribute(withId: q.attributeForName) else { return nil }
        let e = engine.createElement(qualifierId: q.id)
        engine.setAttributeValue(element: e, attribute: nameAttr, value: name)
        return remember(e)
    }

    // Transaction

    public func beginImport() {
        if let j = engine.journaled, !j.isUserTransactionStarted() {
            j.startUserTransaction()
            startedTransaction = true
        }
    }

    public func endImport() {
        if startedTransaction {
            engine.journaled?.commitUserTransaction()
            startedTransaction = false
        }
        if ownsRowSet {
            rowSet?.close()
            rowSet = nil
        }
        elementCache.removeAll()
    }
}

public enum ExcelEngineError: Error, Equatable {
    case unknownAttribute(Int)
    case unknownElement(Int)
    case creationFailed
    case missingTableQualifier(Int)
    case noReferencedQualifier(Int)
    case typeMismatch(String, String)
}

// MARK: - UI entry points

/// Result of inspecting a workbook for import: everything the import dialog shows.
public struct ExcelImportPlan {
    public let workbook: Workbook
    /// One layout per sheet (tab title = `sheetName`, combo items = `columnChoices()`).
    public let sheets: [ExcelSheetLayout]
    /// Target fields (one combo each), in qualifier order with Table attributes expanded.
    public let fields: [ExcelImportField]
    public let target: QualifierImportTarget

    /// Initial combo selection for a sheet (header text equal to field label, else "Do not import").
    public func suggestedRules(forSheet index: Int) -> [ExcelImportRule] {
        guard sheets.indices.contains(index) else { return fields.map { ExcelImportRule(field: $0, source: .doNotImport) } }
        return ExcelImporter.suggestedRules(fields: fields, layout: sheets[index])
    }
}

public enum ExcelQualifierIO {
    /// "Export to Excel": writes the qualifier's table to an .xlsx file (extension added if missing).
    /// Returns the URL actually written.
    @discardableResult
    public static func export(qualifier: Qualifier, engine: Engine, rowSet: RowSet? = nil, to url: URL,
                              options: ExcelExportOptions = ExcelExportOptions(),
                              displayTextProvider: ExcelDisplayTextProvider? = nil) throws -> URL {
        let source = QualifierExportSource(engine: engine, qualifier: qualifier, rowSet: rowSet)
        if let displayTextProvider { source.displayTextProvider = displayTextProvider }
        let target = ExcelExporter.normalizedExportURL(url)
        try ExcelExporter.export(source, to: target, options: options)
        return target
    }

    /// "Import from Excel", step 1: read the workbook (.xlsx or .xls) and describe sheets and fields.
    /// Throws `ExcelImportPlanError.noSheets` when the workbook has no worksheet.
    public static func inspectImport(url: URL, qualifier: Qualifier, engine: Engine, rowSet: RowSet? = nil) throws -> ExcelImportPlan {
        try inspectImport(workbook: Workbook.read(contentsOf: url), qualifier: qualifier, engine: engine, rowSet: rowSet)
    }

    public static func inspectImport(workbook: Workbook, qualifier: Qualifier, engine: Engine, rowSet: RowSet? = nil) throws -> ExcelImportPlan {
        guard !workbook.sheets.isEmpty else { throw ExcelImportPlanError.noSheets }
        let target = QualifierImportTarget(engine: engine, qualifier: qualifier, rowSet: rowSet)
        return ExcelImportPlan(workbook: workbook, sheets: workbook.sheets.map(ExcelSheetLayout.init(sheet:)),
                               fields: target.importFields, target: target)
    }

    /// Step 2: import with the rules chosen for `selectedSheet` (one undo step).
    @discardableResult
    public static func runImport(_ plan: ExcelImportPlan, selectedSheet: Int, rules: [ExcelImportRule],
                                 options: ExcelImportOptions = ExcelImportOptions()) -> ExcelImportSummary {
        ExcelImporter(target: plan.target, options: options).run(workbook: plan.workbook, selectedSheet: selectedSheet, rules: rules)
    }
}

public enum ExcelImportPlanError: Error, Equatable, LocalizedError {
    case noSheets
    public var errorDescription: String? { ExcelStrings.current.noSheetsAreFound }
}
