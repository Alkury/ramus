// Ported from Ramus by Vitaliy Yakovchuk (https://github.com/Vitaliy-Yakovchuk/ramus), GPL-3.0.
// Port of the read-only use of com.ramussoft.database.common.RowSet (tree building from the
// "Core" hierarchical attribute, ElementLoadFilter) and com.ramussoft.report.data.RowSet.

import Foundation
import RamusCore

/// Java `ElementLoadFilter`: decides whether an element is shown in a row set
/// (`IDEF0FunctionFilter` hides IDEF0 links and other non-function boxes).
/// Register implementations with `ServiceRegistry.register(f, as: ReportElementLoadFilter.self)`.
public protocol ReportElementLoadFilter: AnyObject {
    func load(element: Element, rowSet: ReportRowSet) -> Bool
}

/// Creates the row objects of a row set (Java `RowSet.RowCreater`).
public typealias ReportRowFactory = (_ element: Element?, _ rowSet: ReportRowSet, _ attributes: [Attribute],
                                     _ objects: [Any?], _ data: ReportData) -> ReportRow

/// A qualifier's elements as a tree of `ReportRow`s, ordered by the hierarchical attribute
/// (Java report `RowSet`). Report row sets are read only: unlike the Java GUI row set they
/// register no listeners and never write missing hierarchy values back to the model.
open class ReportRowSet {
    /// Java `HierarchicalPlugin.HIERARHICAL_ATTRIBUTE` plugin property of plugin "Core".
    public static let hierarchicalAttributeKey = "HierarchicalAttribute"

    public let engine: Engine
    public let qualifier: Qualifier
    public let data: ReportData
    /// Java `getHAttribute()`.
    public let hAttribute: Attribute?
    /// Java `getAttributesWithH()`.
    public let attributesWithH: [Attribute]
    private var attributeIndexes: [Int: Int] = [:]
    private var attrsByName: [String: Attribute] = [:]
    /// Java `getRoot()`.
    public private(set) var root: ReportRow!
    /// Java `getRowHash()`.
    public private(set) var rowHash: [Int: ReportRow] = [:]
    private var properties: [AnyHashable: Any] = [:]
    private let applyLoadFilters: Bool

    /// Java `new RowSet(engine, qualifier, data[, rowCreater])` (report row set: the name
    /// attribute is loaded). `filter == false` is Java's anonymous subclass of
    /// `Data.getRowSet(qualifier, false)` that disables the element load filters.
    public init(engine: Engine, qualifier: Qualifier, data: ReportData, filter: Bool = true,
                rowFactory: ReportRowFactory? = nil) {
        self.engine = engine
        self.qualifier = qualifier
        self.data = data
        self.applyLoadFilters = filter
        let h = engine.pluginProperty(pluginName: "Core", key: Self.hierarchicalAttributeKey) as? Attribute
            ?? engine.systemAttribute(named: Self.hierarchicalAttributeKey)
        self.hAttribute = h
        var attrs: [Attribute] = []
        if let h { attrs.append(h) }
        if let nameAttr = qualifier.attributes.first(where: { $0.id == qualifier.attributeForName }) {
            attrs.append(nameAttr)
        }
        self.attributesWithH = attrs
        for (i, a) in attrs.enumerated() { attributeIndexes[a.id] = i }
        for a in qualifier.attributes { attrsByName[a.name] = a }
        build(rowFactory ?? { e, rs, a, o, d in ReportRow(element: e, rowSet: rs, attributes: a, objects: o, data: d) })
    }

    private func build(_ factory: ReportRowFactory) {
        // Java's report row creator also made the root (element == null) a plain report Row,
        // whose name is "No element in this row".
        let rootObject = factory(nil, self, attributesWithH, Array(repeating: nil, count: attributesWithH.count), data)
        self.root = rootObject

        let light = attributesWithH.filter { $0.attributeType.isLight }
        let values = engine.elements(qualifier: qualifier, attributes: light)
        // Java iterated Hashtables (unspecified order); process elements by id for determinism.
        let entries = values.sorted { $0.key.id < $1.key.id }
        var firstRow: ReportRow?
        var ordered: [ReportRow] = []
        for (element, vals) in entries {
            var objects = Array<Any?>(repeating: nil, count: attributesWithH.count)
            for (i, a) in light.enumerated() where i < vals.count {
                if let idx = attributeIndexes[a.id] { objects[idx] = vals[i] }
            }
            let row = factory(element, self, attributesWithH, objects, data)
            rowHash[element.id] = row
            ordered.append(row)
            if let h = Self.hierarchy(of: objects.first ?? nil, hasH: hAttribute != nil),
               h.parentElementId == -1, h.previousElementId == -1 {
                firstRow = row
            }
        }
        for row in ordered {
            if let h = Self.hierarchy(of: row.objects.first ?? nil, hasH: hAttribute != nil) {
                row.hierarchy = h
            } else {
                // Java stored a new HierarchicalPersistent here; reports only keep it in memory.
                row.hierarchy = RowHierarchy(parentElementId: -1, previousElementId: firstRow?.elementId ?? -1)
                if firstRow == nil { firstRow = row }
            }
            var parent = rowHash[row.hierarchy.parentElementId] ?? rootObject
            if parent.elementId == row.elementId { parent = rootObject }
            parent.children.append(row)
            row.setNativeParent(parent)
        }
        resort(&rootObject.children)
        for row in ordered { resort(&row.children) }
        filter(&rootObject.children)
    }

    static func hierarchy(of value: Any?, hasH: Bool) -> RowHierarchy? {
        guard hasH, let value else { return nil }
        if let h = value as? RowHierarchy { return h }
        guard let parent = JavaSupport.intField(value, "parentElementId"),
              let previous = JavaSupport.intField(value, "previousElementId") else { return nil }
        return RowHierarchy(parentElementId: parent, previousElementId: previous)
    }

    /// Java `resort(List<Row>)`: orders siblings by the previous-element chain.
    private func resort(_ list: inout [ReportRow]) {
        if list.isEmpty { return }
        replace(&list, 0, -1)
        var i = 1
        while i < list.count {
            replace(&list, i, list[i - 1].elementId)
            i += 1
        }
    }

    private func replace(_ list: inout [ReportRow], _ pos: Int, _ prev: Int) {
        var i = pos
        while i < list.count {
            if list[i].hierarchy.previousElementId == prev {
                let row = list.remove(at: i)
                list.insert(row, at: pos)
            }
            i += 1
        }
    }

    private func filter(_ list: inout [ReportRow]) {
        guard applyLoadFilters else { return }
        let filters = ServiceRegistry.services(of: ReportElementLoadFilter.self)
        guard !filters.isEmpty else { return }
        filterRec(&list, filters)
    }

    private func filterRec(_ list: inout [ReportRow], _ filters: [ReportElementLoadFilter]) {
        var i = 0
        while i < list.count {
            let row = list[i]
            if let e = row.element, filters.contains(where: { !$0.load(element: e, rowSet: self) }) {
                list.remove(at: i)
            } else {
                i += 1
            }
            filterRec(&row.children, filters)
        }
    }

    // MARK: Queries

    /// Java `getAttributeIndex`.
    public func attributeIndex(_ attribute: Attribute) -> Int? { attributeIndexes[attribute.id] }

    /// Java report `RowSet.getAttribute(String)`: a user attribute of the qualifier.
    public func attribute(named name: String) throws -> Attribute {
        guard let a = attrsByName[name] else {
            throw DataException("Error.attributeNotFound", "Attribute \(name) not found", name)
        }
        return a
    }

    /// Java `getAttributeNames()`.
    public var attributeNames: [String] { qualifier.attributes.map(\.name) }

    /// Java `getAllRows()`: depth-first, in hierarchy order.
    public func allRows() -> [ReportRow] {
        var res: [ReportRow] = []
        func add(_ children: [ReportRow]) {
            for r in children { res.append(r); add(r.children) }
        }
        if let root { add(root.children) }
        return res
    }

    /// Java report `RowSet.findRow(long)`: a copy of the row (nil if absent).
    public func findRow(_ elementId: Int) -> ReportRow? { rowHash[elementId]?.copy() }

    /// The row object stored in the set (no copy).
    public func canonicalRow(_ elementId: Int) -> ReportRow? { rowHash[elementId] }

    /// Java report `RowSet.findRow(String)`: copy of the first row with that name.
    public func findRow(named name: String) -> ReportRow? {
        allRows().first { $0.name == name }?.copy()
    }

    /// Java `setProperty/getProperty/removeProperty`.
    public func setProperty(_ key: AnyHashable, _ value: Any?) { properties[key] = value }
    public func property(_ key: AnyHashable) -> Any? { properties[key] }
    public func removeProperty(_ key: AnyHashable) { properties[key] = nil }

    /// Breaks the row <-> row set reference cycles.
    func close() {
        for r in rowHash.values { r.children = [] }
        root?.children = []
        rowHash = [:]
    }
}
