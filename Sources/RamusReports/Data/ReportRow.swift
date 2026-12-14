// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of com.ramussoft.database.common.Row (the parts reports use) and
// com.ramussoft.report.data.Row.

import Foundation
import RamusCore

/// Shared `HashMap<String,Object>` of virtual attribute values (Java shared it between a row
/// and its clones).
final class NameAttributes {
    var values: [String: Any] = [:]
}

/// Parent / previous-sibling ids read from the row's `HierarchicalPersistent`.
public struct RowHierarchy: Equatable, Sendable {
    public var parentElementId: Int
    public var previousElementId: Int
    public init(parentElementId: Int = -1, previousElementId: Int = -1) {
        self.parentElementId = parentElementId
        self.previousElementId = previousElementId
    }
}

/// A report row: one element of a qualifier, in the qualifier's hierarchy (Java
/// `com.ramussoft.report.data.Row`, which extends `com.ramussoft.database.common.Row`).
///
/// Equality is Java's: same element (and same element status); the root row of a row set
/// (element == nil, named "No element in this row" as in Java) is only equal to itself. Rows are reference objects; `copy()`
/// is Java's shallow `clone()` (the copy shares children and parent with the original).
open class ReportRow: Hashable, CustomStringConvertible {
    /// Java `element` (nil for the root row).
    public internal(set) var element: Element?
    public let engine: Engine
    /// Java `attributes`: the hierarchical attribute first (if any), then the loaded ones.
    let rowAttributes: [Attribute]
    var objects: [Any?]
    /// Java `rowSet`.
    public internal(set) var rowSet: ReportRowSet
    /// Java `children` (Java shared the list object between a row and its clones; children
    /// are only modified while the row set is built).
    public internal(set) var children: [ReportRow] = []
    /// Java `parent`; the root row of the row set for top-level rows, nil for the root.
    public internal(set) weak var parentRow: ReportRow?
    /// Strong reference keeping parents of detached copies alive.
    private var parentKeeper: ReportRow?
    var hierarchy = RowHierarchy()
    /// Java `data`.
    public let data: ReportData
    var nameAttributes: NameAttributes?
    /// Java `elementStatus` (IDEF0 "un-certain" status text such as "1|status").
    public var elementStatus: String?

    public required init(element: Element?, rowSet: ReportRowSet, attributes: [Attribute], objects: [Any?],
                         data: ReportData) {
        self.element = element
        self.engine = rowSet.engine
        self.rowAttributes = attributes
        self.rowSet = rowSet
        self.objects = objects
        self.data = data
    }

    // MARK: Hierarchy

    /// Java `getParent()`.
    public var parent: ReportRow? { parentRow ?? parentKeeper }

    func setNativeParent(_ parent: ReportRow?) {
        parentRow = parent
        parentKeeper = nil
    }

    /// Java `getChildCount()`.
    public var childCount: Int { children.count }
    /// Java `getChildAt(int)`.
    public func child(at index: Int) -> ReportRow? { index >= 0 && index < children.count ? children[index] : nil }
    /// Java `isLeaf()`.
    public var isLeaf: Bool { children.isEmpty }
    /// Java `getIndex(TreeNode)`.
    public func index(of row: ReportRow) -> Int { children.firstIndex(where: { $0 == row }) ?? -1 }

    /// Java `getId()`: 1-based position among the parent's children (0 for the root).
    public var id: Int {
        guard let parent else { return 0 }
        return parent.index(of: self) + 1
    }

    /// Java `getCode()` / `getNativeCode()`: "1.2.3".
    open var code: String { nativeCode }

    public var nativeCode: String {
        guard let parent else { return "" }
        let prefix = parent.code
        return prefix.isEmpty ? String(id) : prefix + "." + String(id)
    }

    /// Java report `Row.getLevel()`: 1 for top-level rows.
    public var level: Int {
        var res = 0
        var r: ReportRow? = self
        while let p = r?.parent { res += 1; r = p }
        return res
    }

    /// Java `getElementId()`.
    public var elementId: Int { element?.id ?? -1 }

    // MARK: Names

    /// Java `Row.getName()` of the database row (without the element status suffix).
    open var baseName: String {
        guard let element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id {
            if let name = value(of: attr) { return JavaSupport.toString(name) }
        }
        return element.name
    }

    /// Java report `Row.getName()`: the name plus " (status)" when the row carries an IDEF0
    /// element status (the part after '|').
    open var name: String {
        let name = baseName
        if var st = elementStatus {
            if let index = st.firstIndex(of: "|") { st = String(st[st.index(after: index)...]) }
            if !st.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return name + " (" + st + ")" }
        }
        return name
    }

    /// Java `getNameObject()`: the raw value of the name attribute.
    public var nameObject: Any? {
        guard let element else { return "No element in this row" }
        let id = rowSet.qualifier.attributeForName
        for attr in rowAttributes where attr.id == id { return value(of: attr) }
        if let attribute = engine.attribute(withId: id) {
            return engine.attributeValue(element: element, attribute: attribute)
        }
        return element.name
    }

    public var description: String { name }

    // MARK: Values

    /// Java `getAttribute(Attribute)`: a cached value of a loaded light attribute, otherwise
    /// the engine value.
    public func value(of attribute: Attribute) -> Any? {
        if attribute.attributeType.isLight, let i = rowSet.attributeIndex(attribute), i < objects.count {
            return objects[i]
        }
        guard let element else { return nil }
        return engine.attributeValue(element: element, attribute: attribute)
    }

    /// Java report `Row.getAttribute(String)`.
    public func attribute(_ name: String) throws -> Any? { try attribute(name, rows: nil) }

    /// Java report `Row.getAttribute(String, Rows)`: virtual values set with
    /// `setValueForAttribute`, then the keywords (Name, Code, SerialNumber, CodeIDEF0,
    /// QualifierName), then connection plugins, then the qualifier attribute by name.
    open func attribute(_ name: String, rows: Rows?) throws -> Any? {
        if let v = nameAttributes?.values[name] { return v }
        if let v = try XMLReportEngine.staticAttribute(row: self, rows: rows, connectionName: name) { return v }
        if let v = try data.attribute(row: self, name: name) { return v }
        return value(of: try rowSet.attribute(named: name))
    }

    /// Java `setValueForAttribute`.
    public func setValue(_ value: Any?, forAttribute attributeName: String) {
        if nameAttributes == nil { nameAttributes = NameAttributes() }
        nameAttributes!.values[attributeName] = value
    }

    /// Java `getAttributeNames()`.
    public var attributeNames: [String] { rowSet.attributeNames }

    /// Java `getQualifier()`.
    public var qualifier: Qualifier? {
        guard let element else { return rowSet.qualifier }
        return data.qualifier(withId: element.qualifierId)
    }

    // MARK: Queries

    /// Java `getConnection(String)`.
    public func connection(_ name: String) throws -> Rows {
        try data.connection(row: self, qualifier: rowSet.qualifier, name: name)
    }

    /// Java `getRowsByQuery(String)`.
    public func rows(byQuery query: String) throws -> Rows {
        try data.rows(byQuery: query, current: self)
    }

    // MARK: Copy / compare

    /// Java `createCopy()` (shallow `clone()`).
    open func copy() -> ReportRow {
        let c = type(of: self).init(element: element, rowSet: rowSet, attributes: rowAttributes, objects: objects, data: data)
        c.children = children
        c.parentRow = parentRow
        c.parentKeeper = parent
        c.hierarchy = hierarchy
        c.nameAttributes = nameAttributes
        c.elementStatus = elementStatus
        copyState(to: c)
        return c
    }

    /// Subclass hook for `copy()`.
    open func copyState(to copy: ReportRow) {}

    /// Java `compareTo`: StringCollator on names.
    public func compare(to other: ReportRow) -> Int {
        JavaSupport.stringCollatorCompare(name, other.name)
    }

    /// Java `equals`.
    open func isEqual(to other: ReportRow) -> Bool {
        if other === self { return true }
        guard let e = element else { return false }
        guard let oe = other.element, e == oe else { return false }
        guard type(of: self) == type(of: other) else { return false }
        return elementStatus == other.elementStatus
    }

    open func hash(into hasher: inout Hasher) {
        if let element { hasher.combine(element) } else { hasher.combine(ObjectIdentifier(self)) }
        hasher.combine(elementStatus)
    }

    public static func == (l: ReportRow, r: ReportRow) -> Bool { l.isEqual(to: r) }

    // MARK: IDEF0 codes

    /// Java `XMLReportEngine.getIDEF0Kod`: "A-0", "A0", "A1", "A12", "A1.12."...
    public static func idef0Code(_ function: ReportRow) -> String {
        guard let f = function.parent else { return "A-0" }
        if f.parent == nil { return "A0" }
        return "A" + recIDEF0Code(function)
    }

    static func recIDEF0Code(_ function: ReportRow) -> String {
        guard let f = function.parent, f.parent != nil else { return "" }
        var id = String(function.id)
        if id.count > 1 { id = "." + id + "." }
        return recIDEF0Code(f) + id
    }
}
