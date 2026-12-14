// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: the parts of
// com.ramussoft.core.attribute.standard.StandardAttributesPlugin (core-simple-attributes) and
// com.ramussoft.database.common.RowSet (data-framework-common) that the chart modules use.

import Foundation
import RamusCore
import RamusAttributes

/// Seam to `StandardAttributesPlugin` / `RowSet` (data-framework-common, not ported yet).
/// The default implementation, `DefaultChartStandardAttributes`, reads the same engine
/// objects the Java statics read (system attribute/qualifier names, plugin properties, the
/// `table-order.txt` stream), so it works with or without RamusAttributes'
/// `StandardAttributesPlugin` being initialized (tests use a fake); the app may install
/// another implementation through `ChartStandardAttributesRegistry.current`.
public protocol ChartStandardAttributes: AnyObject {
    /// Java `StandardAttributesPlugin.getAttributeNameAttribute(engine)`.
    func nameAttribute(engine: Engine) -> Attribute?
    /// Java `StandardAttributesPlugin.getHierarchicalAttribute(engine)`.
    func hierarchicalAttribute(engine: Engine) -> Attribute?
    /// Java `StandardAttributesPlugin.getTableElementIdAttribute(engine)`.
    func tableElementIdAttribute(engine: Engine) -> Attribute?
    /// Java `StandardAttributesPlugin.isTableQualifier(qualifier)`.
    func isTableQualifier(_ qualifier: Qualifier) -> Bool
    /// Java `StandardAttributesPlugin.getAttributeForTable(engine, tableQualifier)`.
    func attributeForTable(engine: Engine, tableQualifier: Qualifier) -> Attribute?
    /// Java `StandardAttributesPlugin.getTableQualifierForAttribute(engine, attribute)`.
    func tableQualifier(engine: Engine, attribute: Attribute) -> Qualifier?
    /// Java `StandardAttributesPlugin.getOrderedTableElements(engine, attribute, element)`.
    func orderedTableElements(engine: Engine, attribute: Attribute, element: Element) -> [Element]
    /// Java `RowSet.createRow(null)` + `row.setName(name)`: appends a new root row to a
    /// hierarchical qualifier and names it.
    func createRow(engine: Engine, qualifier: Qualifier, name: String?) -> Element
    /// Java `Row.setName(name)`.
    func setName(engine: Engine, element: Element, name: String)
}

/// Where the charts module gets its `ChartStandardAttributes` from.
public enum ChartStandardAttributesRegistry {
    nonisolated(unsafe) public static var current: ChartStandardAttributes = DefaultChartStandardAttributes()
}

/// Engine-convention implementation of `ChartStandardAttributes`.
open class DefaultChartStandardAttributes: ChartStandardAttributes {
    /// `StandardAttributesPlugin.ATTRIBUTE_NAME`.
    public static let attributeNameName = "AttributeName"
    /// `StandardAttributesPlugin.TABLE_ELEMENT_ID_ATTRIBUTE`.
    public static let tableElementIdAttributeName = "TableElementIdAttribute"
    /// `StandardAttributesPlugin.TABLE_QUALIFIER`.
    public static let tableQualifierPrefix = "TableQualifier_"
    /// `HierarchicalPlugin.HIERARHICAL_ATTRIBUTE` (plugin property of plugin "Core").
    public static let hierarchicalAttributeKey = "HierarchicalAttribute"

    public init() {}

    open func nameAttribute(engine: Engine) -> Attribute? {
        engine.systemAttribute(named: Self.attributeNameName)
    }

    open func hierarchicalAttribute(engine: Engine) -> Attribute? {
        engine.pluginProperty(pluginName: "Core", key: Self.hierarchicalAttributeKey) as? Attribute
    }

    open func tableElementIdAttribute(engine: Engine) -> Attribute? {
        engine.systemAttribute(named: Self.tableElementIdAttributeName)
    }

    open func isTableQualifier(_ qualifier: Qualifier) -> Bool {
        qualifier.isSystem && qualifier.name.hasPrefix(Self.tableQualifierPrefix)
    }

    open func attributeForTable(engine: Engine, tableQualifier: Qualifier) -> Attribute? {
        guard tableQualifier.name.hasPrefix(Self.tableQualifierPrefix),
              let id = Int(tableQualifier.name.dropFirst(Self.tableQualifierPrefix.count)) else { return nil }
        return engine.attribute(withId: id)
    }

    open func tableQualifier(engine: Engine, attribute: Attribute) -> Qualifier? {
        engine.systemQualifier(named: Self.tableQualifierPrefix + String(attribute.id))
    }

    /// Java `getTablePath(elementId, attributeId)`.
    public static func tablePath(elementId: Int, attributeId: Int) -> String {
        "/elements/\(elementId)/\(attributeId)/Core/table-order.txt"
    }

    open func orderedTableElements(engine: Engine, attribute: Attribute, element: Element) -> [Element] {
        // getTableElements
        guard let q = tableQualifier(engine: engine, attribute: attribute),
              let idAttribute = tableElementIdAttribute(engine: engine) else { return [] }
        var elements = engine.findElements(qualifierId: q.id, attribute: idAttribute, value: element.id)
        guard let bytes = engine.stream(path: Self.tablePath(elementId: element.id, attributeId: attribute.id)) else {
            return elements
        }
        var res: [Element] = []
        let text = String(decoding: bytes, as: UTF8.self)
        // StringTokenizer default delimiters: space, \t, \n, \r, \f.
        for token in text.split(whereSeparator: { " \t\n\r\u{0C}".contains($0) }) {
            guard let id = Int(token) else { continue } // Java: NumberFormatException (uncaught)
            if let i = elements.firstIndex(where: { $0.id == id }) {
                res.append(elements.remove(at: i))
            }
        }
        res.append(contentsOf: elements)
        return res
    }

    /// Java `RowSet.createRow(null)` -> `Row.setParent(root)`: the new element becomes the last
    /// top-level row (`HierarchicalPersistent(parent = -1, previous = last top-level row)`).
    /// The hierarchy value is skipped when no `Core.Hierarchical` plugin is initialized.
    open func createRow(engine: Engine, qualifier: Qualifier, name: String?) -> Element {
        let element = engine.createElement(qualifierId: qualifier.id)
        if let h = hierarchicalAttribute(engine: engine), qualifier.systemAttributes.contains(h),
           h.attributeType.attributePlugin(engine: engine) != nil {
            var roots: [Int] = []
            var previous = Set<Int>()
            for (e, values) in engine.elements(qualifier: qualifier, attributes: [h]) where e.id != element.id {
                guard let hp = values.first as? HierarchicalPersistent, hp.parentElementId == -1 else { continue }
                roots.append(e.id)
                previous.insert(hp.previousElementId)
            }
            let hp = HierarchicalPersistent()
            hp.parentElementId = -1
            hp.previousElementId = roots.sorted().first { !previous.contains($0) } ?? -1
            engine.setAttributeValue(element: element, attribute: h, value: hp)
        }
        if let name = name { setName(engine: engine, element: element, name: name) }
        return element
    }

    open func setName(engine: Engine, element: Element, name: String) {
        guard let q = engine.qualifier(withId: element.qualifierId) else { return }
        let attribute = q.attributes.first { $0.id == q.attributeForName }
            ?? nameAttribute(engine: engine)
        if let attribute = attribute {
            engine.setAttributeValue(element: element, attribute: attribute, value: name)
        }
        element.name = name
    }
}
