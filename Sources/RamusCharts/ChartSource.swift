// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.{ChartSource,AbstractSource,
// QualifierSource,ElementSource,AttributeSource,FilterSource,ChartDataFramework.getPreferencesPath}
// and com.ramussoft.chart.event.{ChartSourceListener,ChartSourceAdapter,ChartSourceEvent}.
//
// Storage format (one stream per chart, path `/elements/<chartElementId>/<nameAttributeId>/chart.xml`):
//
//   <?xml version="1.0" encoding="UTF-8" standalone="no"?>
//   <chart-source chart-type="Bar">
//     <qualifier qualifier-id="12" elements-load-type="selected">
//       <elements><source element-id="101"/>...</elements>
//       <attributes><source attribute-id="7"/>...</attributes>
//       <filters><source attribute-id="3" filter-value="101"/>...</filters>
//     </qualifier>
//     <preferences><property key="bar-attribute-key" value="7"/>...</preferences>
//   </chart-source>
//
// Deviation: Java kept resolved `Attribute`/`Element` objects (null when deleted, which made
// save throw). The Swift sources keep the stored ids and resolve them on demand, so charts
// referring to deleted objects still load, compute (skipping them) and save unchanged.

import Foundation
import RamusCore
import RamusAttributes

/// Java `ChartSourceEvent` (chart-common).
public struct ChartSourceEvent {
    public init() {}
}

/// Java `com.ramussoft.chart.event.ChartSourceListener`.
public protocol ChartSourceListener: AnyObject {
    func attributeListChanged(_ event: ChartSourceEvent)
}

/// Java `ChartSourceAdapter`.
open class ChartSourceAdapter: ChartSourceListener {
    public var onAttributeListChanged: ((ChartSourceEvent) -> Void)?
    public init(attributeListChanged: ((ChartSourceEvent) -> Void)? = nil) { onAttributeListChanged = attributeListChanged }
    open func attributeListChanged(_ event: ChartSourceEvent) { onAttributeListChanged?(event) }
}

/// Java `AbstractSource`: base of the XML source nodes; knows its `ChartSource`.
open class AbstractChartSourceNode {
    public unowned let chartSource: ChartSource
    init(chartSource: ChartSource) { self.chartSource = chartSource }
}

/// Java `ElementSource`: `<source element-id=".."/>` — one explicitly selected element.
public final class ElementSource: AbstractChartSourceNode {
    public var elementId: Int = -1

    /// Java `getElement()` (nil if the element no longer exists).
    public var element: Element? {
        get { chartSource.engine.element(withId: elementId) }
        set { elementId = newValue?.id ?? -1 }
    }

    func save() -> ChartXMLNode {
        ChartXMLNode(name: ChartXMLNames.source, attributes: [(ChartXMLNames.elementId, String(elementId))])
    }

    func load(_ node: ChartXMLNode) {
        elementId = node.attribute(ChartXMLNames.elementId).flatMap { Int($0) } ?? -1
    }
}

/// Java `AttributeSource`: `<source attribute-id=".."/>`.
public final class AttributeSource: AbstractChartSourceNode {
    public var attributeId: Int = -1

    /// Java `getAttribute()`.
    public var attribute: Attribute? {
        get { chartSource.engine.attribute(withId: attributeId) }
        set { attributeId = newValue?.id ?? -1 }
    }

    func save() -> ChartXMLNode {
        ChartXMLNode(name: ChartXMLNames.source, attributes: [(ChartXMLNames.attributeId, String(attributeId))])
    }

    func load(_ node: ChartXMLNode) {
        attributeId = node.attribute(ChartXMLNames.attributeId).flatMap { Int($0) } ?? -1
    }
}

/// Java `FilterSource`: `<source attribute-id=".." filter-value=".."/>` — elements of the
/// qualifier whose `attribute` equals `value` (parsed as a long).
public final class FilterSource: AbstractChartSourceNode {
    public var attributeId: Int = -1
    public var value: String?

    public var attribute: Attribute? {
        get { chartSource.engine.attribute(withId: attributeId) }
        set { attributeId = newValue?.id ?? -1 }
    }

    func save() -> ChartXMLNode {
        var attrs: [(name: String, value: String)] = [(ChartXMLNames.attributeId, String(attributeId))]
        // Java AttributesImpl drops nothing; a null value would have been written as "" by the serializer.
        attrs.append((ChartXMLNames.filterValue, value ?? ""))
        return ChartXMLNode(name: ChartXMLNames.source, attributes: attrs)
    }

    func load(_ node: ChartXMLNode) {
        attributeId = node.attribute(ChartXMLNames.attributeId).flatMap { Int($0) } ?? -1
        value = node.attribute(ChartXMLNames.filterValue)
    }
}

/// Java `QualifierSource`: the elements of one qualifier that feed the chart.
public final class QualifierSource: AbstractChartSourceNode {
    /// Java `ELEMENTS_LOAD_TYPE_ALL`: all elements matching the first filter.
    public static let elementsLoadTypeAll = "all"
    /// Java `ELEMENTS_LOAD_TYPE_SELECTED` (default): the listed element sources.
    public static let elementsLoadTypeSelected = "selected"

    public var qualifierId: Int = -1
    public var elementSources: [ElementSource] = []
    public var attributeSources: [AttributeSource] = []
    public var filterSources: [FilterSource] = []
    public var elementsLoadType: String = QualifierSource.elementsLoadTypeSelected

    /// Java `getQualifier()/setQualifier()`.
    public var qualifier: Qualifier? {
        get { chartSource.engine.qualifier(withId: qualifierId) }
        set { qualifierId = newValue?.id ?? -1 }
    }

    func save() -> ChartXMLNode {
        let node = ChartXMLNode(name: ChartXMLNames.qualifier, attributes: [
            (ChartXMLNames.qualifierId, String(qualifierId)),
            (ChartXMLNames.elementsLoadType, elementsLoadType),
        ])
        node.children = [
            ChartXMLNode(name: ChartXMLNames.elements, children: elementSources.map { $0.save() }),
            ChartXMLNode(name: ChartXMLNames.attributes, children: attributeSources.map { $0.save() }),
            ChartXMLNode(name: ChartXMLNames.filters, children: filterSources.map { $0.save() }),
        ]
        return node
    }

    func load(_ node: ChartXMLNode) {
        elementSources.removeAll()
        attributeSources.removeAll()
        filterSources.removeAll()
        qualifierId = node.attribute(ChartXMLNames.qualifierId).flatMap { Int($0) } ?? -1
        if let lt = node.attribute(ChartXMLNames.elementsLoadType) { elementsLoadType = lt }
        for child in node.children {
            switch child.name {
            case ChartXMLNames.elements:
                for c in child.children {
                    let s = ElementSource(chartSource: chartSource); s.load(c); elementSources.append(s)
                }
            case ChartXMLNames.attributes:
                for c in child.children {
                    let s = AttributeSource(chartSource: chartSource); s.load(c); attributeSources.append(s)
                }
            case ChartXMLNames.filters:
                for c in child.children {
                    let s = FilterSource(chartSource: chartSource); s.load(c); filterSources.append(s)
                }
            default: break
            }
        }
    }
}

/// Java `ChartSource`: the stored definition of one chart (type, data sources, preferences).
public final class ChartSource {
    public let engine: Engine
    /// Java protected `qualifierSources` (mutable list, as in Java).
    public var qualifierSources: [QualifierSource] = []
    /// Java `getChartType()/setChartType()` (`"Pie"`, `"Bar"`).
    public var chartType: String?
    /// The `<preferences>` map. A model of Java's `Hashtable<String,String>` so iteration order
    /// (order of `<property>` elements written, and of the bar value attributes = series
    /// order) is exactly Java's.
    private var table = JavaHashtable<String, String>(hash: JavaString.hashCode)

    /// The `<preferences>` map (unordered view).
    public var preferences: [String: String] { table.dictionary }

    /// The `<preferences>` entries in Java `Hashtable` iteration order.
    public var orderedPreferences: [(key: String, value: String)] { table.entries }
    private var listeners: [ChartSourceListener] = []

    public init(engine: Engine) {
        self.engine = engine
    }

    /// Java `ChartDataFramework.getPreferencesPath(element, attribute)`.
    public static func preferencesPath(element: Element, attribute: Attribute) -> String {
        preferencesPath(elementId: element.id, attributeId: attribute.id)
    }

    public static func preferencesPath(elementId: Int, attributeId: Int) -> String {
        "/elements/\(elementId)/\(attributeId)/chart.xml"
    }

    /// Path of the `chart.xml` stream of `chart` (uses the standard name attribute's id).
    public static func preferencesPath(engine: Engine, chart: Element) -> String? {
        guard let name = ChartStandardAttributesRegistry.current.nameAttribute(engine: engine) else { return nil }
        return preferencesPath(element: chart, attribute: name)
    }

    // MARK: XML

    /// Java `save(ChartSaveXMLReader)`: the `<chart-source>` element.
    public func xmlNode() -> ChartXMLNode {
        let root = ChartXMLNode(name: ChartXMLNames.chartSource,
                                attributes: chartType.map { [(ChartXMLNames.chartType, $0)] } ?? [])
        root.children = qualifierSources.map { $0.save() }
        let props = table.entries.map {
            ChartXMLNode(name: ChartXMLNames.property, attributes: [(ChartXMLNames.key, $0.key), (ChartXMLNames.value, $0.value)])
        }
        root.children.append(ChartXMLNode(name: ChartXMLNames.preferences, children: props))
        return root
    }

    /// Java `save(OutputStream)`: the bytes of a `chart.xml` stream.
    public func save() -> Data { xmlNode().documentData() }

    /// Java `load(InputStream)`. Returns false (and leaves the source unchanged) if the data
    /// isn't a parsable XML document (Java printed the exception).
    @discardableResult
    public func load(data: Data) -> Bool {
        guard let root = ChartXMLNode.parseDocument(data) else { return false }
        load(root)
        return true
    }

    /// Java `load(Node, Engine)` with the document's root element.
    public func load(_ root: ChartXMLNode) {
        table.removeAll()
        qualifierSources.removeAll()
        chartType = root.attribute(ChartXMLNames.chartType)
        for child in root.children {
            if child.name == ChartXMLNames.qualifier {
                let s = QualifierSource(chartSource: self)
                qualifierSources.append(s)
                s.load(child)
            } else if child.name == ChartXMLNames.preferences {
                for p in child.children {
                    if let k = p.attribute(ChartXMLNames.key), let v = p.attribute(ChartXMLNames.value) {
                        table.put(k, v)
                    }
                }
            }
        }
    }

    /// Java `load(Element)`: reads the chart's stream. Returns false if the chart has no
    /// (valid) stream (Java threw from `DocumentBuilder.parse(null)`).
    @discardableResult
    public func load(chart: Element) -> Bool {
        guard let path = ChartSource.preferencesPath(engine: engine, chart: chart),
              let data = engine.stream(path: path) else { return false }
        return load(data: data)
    }

    /// Java `AbstractChartSetupEditor.save`: writes the stream undoably
    /// (`engine.setUndoableStream`).
    public func store(chart: Element) {
        guard let path = ChartSource.preferencesPath(engine: engine, chart: chart) else { return }
        engine.setUndoableStream(path: path, data: save())
    }

    // MARK: Preferences

    /// Java `getProperty`.
    public func property(_ key: String) -> String? { table[key] }

    /// Java `setProperty(String, String)`: `nil` removes. Returns the previous value.
    @discardableResult
    public func setProperty(_ key: String, _ value: String?) -> String? {
        guard let value = value else { return table.remove(key) }
        return table.put(key, value)
    }

    /// Java `setProperty(String, long)`.
    public func setProperty(_ key: String, long value: Int) { setProperty(key, String(value)) }

    /// Java `removeProperty`.
    @discardableResult
    public func removeProperty(_ key: String) -> String? { table.remove(key) }

    /// Java `setAttributeProperty`: stores the attribute id (`nil` removes the key).
    public func setAttributeProperty(_ key: String, _ attribute: Attribute?) {
        setAttributeProperty(key, attributeId: attribute?.id)
    }

    public func setAttributeProperty(_ key: String, attributeId: Int?) {
        if let id = attributeId { setProperty(key, long: id) } else { setProperty(key, nil) }
    }

    /// Java `getLongProperty` (nil if absent; Java threw NumberFormatException for garbage).
    public func longProperty(_ key: String) -> Int? {
        property(key).flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }
    }

    /// Java `getAttributeProperty`.
    public func attributeProperty(_ key: String) -> Attribute? {
        longProperty(key).flatMap { engine.attribute(withId: $0) }
    }

    /// Ids stored under keys starting with `prefix`, in Java `Hashtable` key order (which is
    /// what Java's `getPropertyAttributes` returned — not necessarily numeric order).
    public func propertyAttributeIds(_ prefix: String) -> [Int] {
        table.keys.filter { $0.hasPrefix(prefix) }.compactMap { longProperty($0) }
    }

    /// Java `getPropertyAttributes(prefix)` (deleted attributes are skipped; Java put nulls).
    public func propertyAttributes(_ prefix: String) -> [Attribute] {
        propertyAttributeIds(prefix).compactMap { engine.attribute(withId: $0) }
    }

    /// Java `setPropertyAttributes(prefix, attributes)`: replaces `prefix0..prefixN`.
    public func setPropertyAttributes(_ prefix: String, _ attributes: [Attribute]) {
        setPropertyAttributeIds(prefix, attributes.map { $0.id })
    }

    public func setPropertyAttributeIds(_ prefix: String, _ ids: [Int]) {
        for key in table.keys where key.hasPrefix(prefix) { table.remove(key) }
        for (i, id) in ids.enumerated() { setProperty(prefix + String(i), long: id) }
    }

    // MARK: Factories (Java create*Source)

    public func createQualifierSource() -> QualifierSource { QualifierSource(chartSource: self) }
    public func createAttributeSource() -> AttributeSource { AttributeSource(chartSource: self) }
    public func createElementSource() -> ElementSource { ElementSource(chartSource: self) }
    public func createFilterSource() -> FilterSource { FilterSource(chartSource: self) }

    // MARK: Queries

    /// Java `getAttributes()`: distinct attributes of all attribute sources.
    public func attributes() -> [Attribute] {
        var res: [Attribute] = []
        for s in qualifierSources {
            for a in s.attributeSources {
                if let attr = a.attribute, !res.contains(attr) { res.append(attr) }
            }
        }
        return res
    }

    /// Java `getElements()`: the elements the chart is computed over.
    ///
    /// - "selected" qualifier sources contribute their element sources in order;
    /// - "all" sources contribute the elements whose first filter's attribute equals the
    ///   filter value; for a table qualifier filtered by `TableElementIdAttribute` this is the
    ///   ordered table rows of the filter's element.
    ///
    /// - Parameter tableOwner: replaces the filter's element for table qualifiers (Java
    ///   `TableChartAttributePlugin` overrode `getElements` to chart the edited element's rows).
    public func elements(tableOwner: Element? = nil) -> [Element] {
        let std = ChartStandardAttributesRegistry.current
        var res: [Element] = []
        for source in qualifierSources {
            if source.elementsLoadType == QualifierSource.elementsLoadTypeAll {
                guard let filter = source.filterSources.first, let qualifier = source.qualifier,
                      let filterAttribute = filter.attribute else { continue }
                if std.isTableQualifier(qualifier),
                   let idAttribute = std.tableElementIdAttribute(engine: engine), filterAttribute == idAttribute {
                    let owner = tableOwner ?? filter.value.flatMap { Int($0) }.flatMap { engine.element(withId: $0) }
                    if let owner = owner, let tableAttribute = std.attributeForTable(engine: engine, tableQualifier: qualifier) {
                        res.append(contentsOf: std.orderedTableElements(engine: engine, attribute: tableAttribute, element: owner))
                    }
                } else if let v = filter.value.flatMap({ Int($0) }) {
                    res.append(contentsOf: engine.findElements(qualifierId: qualifier.id, attribute: filterAttribute, value: v))
                }
            } else {
                for es in source.elementSources {
                    if let e = es.element { res.append(e) }
                }
            }
        }
        return res
    }

    // MARK: Listeners

    public func addChartSourceListener(_ l: ChartSourceListener) { listeners.append(l) }
    public func removeChartSourceListener(_ l: ChartSourceListener) { listeners.removeAll { $0 === l } }
    public func chartSourceListeners() -> [ChartSourceListener] { listeners }

    /// Java `fireAttributeListChanged()`.
    public func fireAttributeListChanged() {
        let e = ChartSourceEvent()
        for l in listeners { l.attributeListChanged(e) }
    }
}
