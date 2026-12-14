// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.Row (interface), com.ramussoft.pb.data.{AbstractRow,
// RowFactory,RowNameComparator}, com.ramussoft.pb.data.negine.NRow.

import Foundation
import RamusAttributes
import RamusCore

/// Java `AbstractRow` (implements `com.ramussoft.pb.Row`): a row of the pb data layer — a
/// classificator (qualifier) row, an element row, a function or a stream.
open class AbstractRow: HierarchicalRow, Hashable {
    /// Java `globalId`.
    public var globalId: GlobalId
    /// Java `dataPlugin` (the shared engine-backed NDataPlugin).
    public unowned let dataPlugin: NDataPlugin
    /// Java `rowType` (`RowType`).
    public var rowType: Int = RowType.row
    /// Java `element` flag (false for classificator rows and model roots).
    public var isElementRow: Bool = true
    public var parentGlobalId: GlobalId?
    /// Java `getAttachedStatus()` (transient status of an added row inside a stream).
    public var attachedStatus: String?

    public init(dataPlugin: NDataPlugin, element: Element?, rowSet: HierarchicalRowSet,
                attributes: [Attribute], objects: [Any?]) {
        self.dataPlugin = dataPlugin
        self.globalId = GlobalId.create(element?.id ?? -1)
        super.init(element: element, rowSet: rowSet, attributes: attributes, objects: objects)
    }

    public required init(element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute], objects: [Any?]) {
        preconditionFailure("AbstractRow requires a data plugin")
    }

    /// Java `isElement()`.
    open var isElement: Bool { isElementRow }

    /// Java `getParentRow()`.
    open var parentRow: AbstractRow? { parent as? AbstractRow }

    /// Java `setParentRow(Row)`: moves this row under `row` (persisted).
    open func setParentRow(_ row: AbstractRow) { setParent(row) }

    /// Java `getKod()`.
    open var kod: String { code }

    /// Java `getFullKod()`.
    public var fullKod: String {
        guard let parent = parentRow else { return String(id) }
        return parent.kod + "." + String(id)
    }

    /// Java `isMoveable()`.
    open var isMoveable: Bool { !dataPlugin.isStatic(globalId) }

    /// Java `isRemoveable()`.
    open var isRemoveable: Bool { dataPlugin.accessRules.canDeleteElements([elementId]) }

    /// Java `isCanHaveChilds()`.
    open var isCanHaveChilds: Bool { true }

    /// Java `isCanSetName()` (NRow: false).
    open var isCanSetName: Bool { false }

    /// Java `isEditable()`.
    open var isEditable: Bool { !dataPlugin.isStatic(globalId) }

    /// Java `getQualifier()` (NRow: from the engine).
    open var qualifier: Qualifier? { engine.qualifier(withId: engine.qualifierId(forElement: elementId)) }

    /// Java `NRow.getQualifierId()`.
    open var qualifierId: Int { element?.qualifierId ?? -1 }

    /// Java `getToolTipText(boolean)` (HTML).
    open func toolTipText(big: Bool) -> String? {
        if name.isEmpty || !big { return nil }
        return "<html>\n<body width=100%>\n" + name + "\n</body></html>"
    }

    /// Java `compareTo(Object)`: compares hierarchical positions level by level.
    public func compare(_ row: AbstractRow) -> Int {
        var level1 = dataPlugin.level(of: self)
        var level2 = dataPlugin.level(of: row)
        let maxLevel = max(level1, level2)
        for i in 0...maxLevel {
            level1 = id(atLevel: i)
            level2 = row.id(atLevel: i)
            if level1 > level2 { return 1 }
            if level1 < level2 { return -1 }
        }
        return level1 - level2
    }

    /// Java `getId(int level)`.
    public func id(atLevel level: Int) -> Int {
        let myLevel = dataPlugin.level(of: self)
        if level > myLevel { return 0 }
        if level == myLevel { return id }
        return parentRow?.id(atLevel: level) ?? 0
    }

    /// Java `getRecParent()`.
    public var recParent: AbstractRow? {
        guard let p = parentRow else { return nil }
        if p.isElement != isElement { return p }
        return p.parentRow
    }

    /// Java `getChildCount(boolean element)`.
    public func childCount(element: Bool) -> Int {
        children.filter { ($0 as? AbstractRow)?.isElement == element }.count
    }

    /// Java `isHaveChilds()`.
    public var isHaveChilds: Bool { !children.isEmpty }

    /// Java `remove()`: deletes the element; returns true if it still exists (Java quirk).
    @discardableResult
    open func remove() -> Bool {
        rowSet.deleteRow(self)
        return engine.element(withId: elementId) != nil
    }

    /// Java `setIdProperties()`.
    open func setIdProperties() {
        if let p = parentGlobalId, let row = dataPlugin.findRow(globalId: p) { setParentRow(row) }
    }

    /// Java `setNameExtractor` (ignored in Java too).
    public func setNameExtractor(version: Int, algorithm: String) {}

    /// Java `isSameNameOnLevel`.
    func isSameNameOnLevel(_ name: String) -> Bool {
        guard let parent = parentRow else { preconditionFailure() }
        for r in parent.children where r !== self {
            if let row = r as? AbstractRow, isSameName(row, name) { return true }
        }
        return false
    }

    open func isSameName(_ row: AbstractRow, _ name: String) -> Bool { row.name == name }

    /// Java `toString()`.
    open override var description: String { name }

    // Java equals/hashCode: by globalId.
    public static func == (a: AbstractRow, b: AbstractRow) -> Bool { a.globalId == b.globalId }
    public func hash(into hasher: inout Hasher) { hasher.combine(globalId) }
}

/// Java `NRow`: a row stored in the engine (classificator row or element row).
open class NRow: AbstractRow {
    /// Java `remove()`.
    @discardableResult
    open override func remove() -> Bool {
        if !isRemoveable || dataPlugin.isStatic(globalId) { return false }
        _ = super.remove()
        return true
    }
}

/// Java `RowFactory` (array helpers keyed by row identity).
public enum RowFactory {
    /// Java `addRows(a, b)`: `a` + rows of `b` not in `a` (identity); copies attached statuses.
    public static func addRows(_ a: [AbstractRow], _ b: [AbstractRow]) -> [AbstractRow] {
        for r1 in a {
            for r2 in b where r1 == r2 { r1.attachedStatus = r2.attachedStatus }
        }
        var res = a
        for r in b where !isPresent(a, r) { res.append(r) }
        return res
    }

    /// Java `isPresent` (identity).
    public static func isPresent(_ a: [AbstractRow], _ row: AbstractRow) -> Bool { a.contains { $0 === row } }

    /// Java `removeRows(a, b)`: rows of `a` not in `b` (identity).
    public static func removeRows(_ a: [AbstractRow], _ b: [AbstractRow]) -> [AbstractRow] {
        a.filter { !isPresent(b, $0) }
    }

    /// Java `sortByName(Object[])` (collator on `toString()`).
    public static func sortByName<T: CustomStringConvertible>(_ rows: [T]) -> [T] {
        rows.sorted { StringCollator.compare($0.description, $1.description) < 0 }
    }

    /// Java `sortByTitle(Stream[])`.
    public static func sortByTitle(_ streams: [NStream]) -> [NStream] {
        streams.sorted { StringCollator.compare($0.name, $1.name) < 0 }
    }
}

/// Java `RowNameComparator.nameLevelComparator`.
public enum RowNameComparator {
    public static func nameLevelCompare(_ a: AbstractRow, _ b: AbstractRow) -> Int {
        var o1 = a, o2 = b
        let p = a.dataPlugin
        var level1 = p.level(of: o1), level2 = p.level(of: o2)
        while level1 < level2, let x = o2.parentRow { level2 -= 1; o2 = x }
        while level2 < level1, let x = o1.parentRow { level1 -= 1; o1 = x }
        while let p1 = o1.parentRow {
            if let p2 = o2.parentRow, p1 == p2 { return StringCollator.compare(o1.description, o2.description) }
            guard let p2 = o2.parentRow else { break }
            o1 = p1
            o2 = p2
        }
        return StringCollator.compare(o1.description, o2.description)
    }
}
