// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.excel.{Exporter,Importer,ComplexImport,ImportRule}.
//
// The seam between the Excel import/export logic and the Ramus engine. The
// logic in this module talks only to these protocols; the adapter that
// implements them over RamusCore (Engine / RowSet / StandardAttributesPlugin)
// is written in phase 2.

import Foundation

/// Engine ids (Java `long`, `Unique.id` → Swift `Int`).
public typealias ExcelAttributeID = Int
public typealias ExcelElementID = Int

// MARK: - Export

/// One column of the exported table: a qualifier attribute (Java `qualifier.getAttributes()`).
public struct ExcelExportColumn: Hashable, Sendable {
    public var name: String
    /// Java `attribute.getAttributeType().isLight()`. Non-light columns (e.g. tables,
    /// images) get a header but no cells, exactly like the Java exporter.
    public var isLight: Bool
    public init(name: String, isLight: Bool = true) { self.name = name; self.isLight = isLight }
}

/// The value of one exported cell.
public enum ExcelExportValue: Equatable, Sendable {
    /// Display text, i.e. what the table view shows (Java `model.getValueAt(node, index).toString()`).
    case text(String)
    /// Raw dates are exported as real Excel dates (Java: `object instanceof Date`).
    case date(Date)
    /// Optional: a numeric cell. The Java exporter wrote numbers as display text; adapters may opt in.
    case number(Double)
}

/// What the exporter needs from a qualifier's element table (Java `TableView` + `RowSet`).
public protocol ExcelExportSource {
    /// Qualifier name → sheet name (Java `qualifier.getName()`; empty → default "Sheet0").
    var tableName: String { get }
    /// All attributes of the qualifier in column order.
    var exportColumns: [ExcelExportColumn] { get }
    /// Every row of the table in tree pre-order (Java `RowSet.getAllRows()`), each with one
    /// value per column (nil = no value). Values of non-light columns are ignored.
    func exportRows() -> [[ExcelExportValue?]]
}

// MARK: - Import

/// Classification of attribute types as `ComplexImport.fill` treats them.
public enum ExcelAttributeKind: Hashable, Sendable {
    /// "Core.Double", "Core.Currency" → Double
    case double
    /// "Core.Text", "Core.Variant" → String
    case text
    /// "Core.Date" → Date
    case date
    /// "Core.Long" → Int64
    case long
    /// "Core.OtherElement" → id of an element of another qualifier, found or created by name
    case otherElement
    /// Anything else: the raw cell value (String or Double) is passed through.
    case other

    public init(typeName: String) {
        switch typeName {
        case "Core.Double", "Core.Currency": self = .double
        case "Core.Text", "Core.Variant": self = .text
        case "Core.Date": self = .date
        case "Core.Long": self = .long
        case "Core.OtherElement": self = .otherElement
        default: self = .other
        }
    }
}

/// One importable target column — one combo box in the Java dialog.
/// For a "Core.Table" attribute every attribute of its table qualifier becomes a field
/// labelled "Attribute.TableAttribute" (Java `Importer.createSheetSelect`).
public struct ExcelImportField: Hashable, Sendable {
    /// The qualifier attribute (for table fields: the Core.Table attribute).
    public var attribute: ExcelAttributeID
    /// For table fields: the attribute of the table qualifier that receives the value.
    public var tableAttribute: ExcelAttributeID?
    public var label: String
    /// Kind of the attribute that actually receives values (`tableAttribute`'s if set).
    public var kind: ExcelAttributeKind

    public init(attribute: ExcelAttributeID, tableAttribute: ExcelAttributeID? = nil, label: String, kind: ExcelAttributeKind) {
        self.attribute = attribute; self.tableAttribute = tableAttribute; self.label = label; self.kind = kind
    }
}

/// A value handed to the engine (Java: the Object passed to `engine.setAttribute`).
public enum ExcelImportValue: Equatable, Sendable {
    case double(Double)
    case text(String)
    case date(Date)
    case long(Int64)
    /// Core.OtherElement: id of the referenced element.
    case element(ExcelElementID)
}

/// What the importer needs from the engine (Java `RowSet` + `Engine` + `StandardAttributesPlugin`).
/// Methods may throw; the importer swallows per-cell failures like the Java code did and
/// records them in `ExcelImportSummary.problems`.
public protocol ExcelImportTarget: AnyObject {
    /// Importable fields in qualifier attribute order (Core.Table attributes expanded).
    var importFields: [ExcelImportField] { get }
    /// `qualifier.getAttributeForName()` — the attribute whose rule starts a new element.
    var nameAttribute: ExcelAttributeID? { get }

    /// `engine.getElement(name, qualifier.getId())` — exact name match in the target qualifier.
    func findElement(named name: String) -> ExcelElementID?
    /// `rowSet.createRow(null).getElement()` — a new top-level element of the target qualifier.
    func createElement() throws -> ExcelElementID
    /// `StandardAttributesPlugin.createTableElement(engine, tableAttribute, owner)`.
    func createTableElement(tableAttribute: ExcelAttributeID, owner: ExcelElementID) throws -> ExcelElementID
    /// `engine.getAttribute(element, attribute) != null`.
    func hasValue(element: ExcelElementID, attribute: ExcelAttributeID) -> Bool
    /// `engine.setAttribute(element, attribute, value)`; nil clears.
    func setValue(_ value: ExcelImportValue?, element: ExcelElementID, attribute: ExcelAttributeID) throws

    /// Core.OtherElement: `engine.getElement(name, qualifierOf(attribute))`.
    func findReferencedElement(named name: String, attribute: ExcelAttributeID) -> ExcelElementID?
    /// Core.OtherElement: create an element in the referenced qualifier and set its name
    /// attribute. Return nil when that qualifier has no name attribute (Java returns silently).
    func createReferencedElement(named name: String, attribute: ExcelAttributeID) throws -> ExcelElementID?

    /// `rowSet.startUserTransaction()` / `commitUserTransaction()` (one undo step).
    func beginImport()
    func endImport()
}

public extension ExcelImportTarget {
    func beginImport() {}
    func endImport() {}
}
