// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.pb.Stream (interface), com.ramussoft.pb.data.negine.NStream.

import Foundation
import RamusCore

/// Java `NStream`: the "name" of an arrow (element of F_STREAMS). Several sectors share one
/// stream. A stream either has its own name, or an *empty name* and is then titled by its
/// *added rows* (classificator elements carried by the arrow), joined with ";\n".
open class NStream: NRow {
    private var rows: [AbstractRow]? = []
    private var rowStatuses: [String?] = []
    /// Replaces Java's anonymous `getParent()` override (rows of the streams row set hang under
    /// the base stream).
    weak var baseStreamProvider: NDataPlugin?

    public override init(dataPlugin: NDataPlugin, element: Element?, rowSet: HierarchicalRowSet,
                         attributes: [Attribute], objects: [Any?]) {
        super.init(dataPlugin: dataPlugin, element: element, rowSet: rowSet, attributes: attributes, objects: objects)
        rowType = RowType.stream
        if element != nil { setIdProperties() }
    }

    public required init(element: Element?, rowSet: HierarchicalRowSet, attributes: [Attribute], objects: [Any?]) {
        preconditionFailure("NStream requires a data plugin")
    }

    open override var parent: HierarchicalRow? {
        if let p = super.parent { return p }
        guard let base = baseStreamProvider?.baseStreamIfLoaded, base !== self else { return nil }
        return base
    }

    /// Java `isEmptyName()`: own name is blank.
    public var isEmptyName: Bool { super.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Java `setEmptyName(boolean)`.
    public func setEmptyName(_ emptyName: Bool) {
        if emptyName { super.setName("") }
    }

    /// Java `getName()`: own name, or the title built from the added rows.
    open override var name: String { isEmptyName ? title : super.name }

    /// The stored name (Java `super.getName()`).
    public var ownName: String { super.name }

    /// Java `getTitle(Row[])`.
    public static func title(_ rows: [AbstractRow]) -> String {
        var parts: [String] = []
        for row in rows {
            var s = row.name
            var status = row.attachedStatus
            if let st = status, let i = st.firstIndex(of: "|") {
                let rest = String(st[st.index(after: i)...])
                status = rest.trimmingCharacters(in: .whitespaces).isEmpty ? nil : rest
            }
            if let st = status { s += " (" + st + ")" }
            parts.append(s)
        }
        return parts.joined(separator: ";\n")
    }

    /// Java `getTitle()`.
    public var title: String {
        let res = super.name
        if !res.isEmpty { return res }
        return NStream.title(aRows)
    }

    /// Java `setIdProperties()`: loads the added rows from F_STREAM_ADDED.
    open override func setIdProperties() {
        guard let a = dataPlugin.addedRows, let list = attributeValue(a) as? [AnyToAnyPersistent] else { return }
        var r: [AbstractRow] = []
        var st: [String?] = []
        for p in list {
            if let row = dataPlugin.findRow(globalId: p.otherElement) {
                r.append(row)
                st.append(p.elementStatus)
            }
        }
        rows = r
        rowStatuses = st
    }

    open override func updateObject(_ i: Int, _ newValue: Any?) {
        super.updateObject(i, newValue)
        if let a = dataPlugin.addedRows, rowSet.attributesWithH[i] == a { setIdProperties() }
    }

    /// Invalidate cached added rows (Java set `rows = null` on journaled changes).
    func invalidateRows() { rows = nil }

    private var aRows: [AbstractRow] {
        if rows == nil { setIdProperties() }
        return rows ?? []
    }

    private func setARows(_ r: [AbstractRow]) {
        rows = r
        rowStatuses = r.map { $0.attachedStatus }
    }

    /// Java `addRows(Row[])`.
    public func addRows(_ rows: [AbstractRow]) {
        let rows2 = aRows
        let st = rows2.map { $0.attachedStatus }
        setARows(RowFactory.addRows(aRows, rows))
        let a = aRows
        let st2 = a.map { $0.attachedStatus }
        if rows2.elementsEqual(a, by: { $0 == $1 }) && st == st2 { return }
        saveAdded()
    }

    /// Java `removeRows(Row[])`.
    public func removeRows(_ rows: [AbstractRow]) {
        setARows(RowFactory.removeRows(aRows, rows))
        saveAdded()
    }

    /// Java `saveAdded()`: writes F_STREAM_ADDED.
    public func saveAdded() {
        let a = aRows
        var list: [AnyToAnyPersistent] = []
        for (i, row) in a.enumerated() {
            let e = AnyToAnyPersistent(otherElement: row.elementId)
            if let s = row.attachedStatus, !s.trimmingCharacters(in: .whitespaces).isEmpty { e.elementStatus = s }
            list.append(e)
            if i < rowStatuses.count { rowStatuses[i] = row.attachedStatus }
        }
        if let added = dataPlugin.addedRows { setAttributeValue(added, list) }
    }

    /// Java `getAdded()`: the added rows, statuses applied, sorted hierarchically.
    public var added: [AbstractRow] {
        let r = aRows
        for (i, row) in r.enumerated() where i < rowStatuses.count { row.attachedStatus = rowStatuses[i] }
        let sorted = r.sorted { $0.compare($1) < 0 }
        rows = sorted
        rowStatuses = sorted.map { $0.attachedStatus }
        return sorted
    }

    /// Java `equilsName(String)` (sic).
    public func equalsName(_ name: String) -> Bool { name == title }

    /// Java `setRows(Row[])`.
    public func setRows(_ newRows: [AbstractRow]) {
        let rowsSorted = newRows.sorted { $0.compare($1) < 0 }
        let rows2 = aRows
        let oldStatuses = rowStatuses
        setARows(rowsSorted)
        if rows2.elementsEqual(rowsSorted, by: { $0 == $1 }) {
            var ret = true
            for i in stride(from: rows2.count - 1, through: 0, by: -1) {
                if let a = (i < oldStatuses.count ? oldStatuses[i] : nil), let b = rowsSorted[i].attachedStatus, a != b {
                    ret = false
                    break
                }
            }
            if ret { return }
        }
        saveAdded()
    }

    /// Java `toString()`.
    open override var description: String {
        let res = title
        return res.isEmpty ? IDEF0Defaults.arrowTitle : res
    }

    open override var isEditable: Bool { false }
    open override var isMoveable: Bool { false }

    open override func isSameName(_ row: AbstractRow, _ name: String) -> Bool {
        if let s = row as? NStream, s.isEmptyName { return false }
        return super.isSameName(row, name)
    }
}
