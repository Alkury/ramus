// Ported from Ramus (https://github.com/Vitaliy-Yakovchuk/ramus) by Vitaliy Yakovchuk.
// Licensed under GPL-3.0. Java origin: com.ramussoft.chart.core.{ChartPlugin,ChartBounds}.
//
// Model layout (all created on first open of a model, found by name afterwards):
//  * system qualifier QUALIFIER_CHARTS      — one element per chart; attributes: [name],
//    system attributes: [hierarchical]; the chart definition lives in the stream
//    `/elements/<chartId>/<nameAttributeId>/chart.xml` (see ChartSource).
//  * system qualifier QUALIFIER_CHART_SETS  — one element per chart set (dashboard), same shape.
//  * system qualifier QUALIFIER_CHART_LINKS — one element per chart placed on a set; system
//    attributes X, Y, WIDTH, HEIGHT (Core.Double), SET, CHART (Core.Long element ids).

import Foundation
import RamusCore

/// Java `ChartBounds`: where a chart sits on a chart set.
public struct ChartBounds: Hashable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    /// The chart element (QUALIFIER_CHARTS); nil if it no longer exists.
    public var chart: Element?
    /// The link element (QUALIFIER_CHART_LINKS).
    public var link: Element

    public init(x: Double, y: Double, width: Double, height: Double, chart: Element?, link: Element) {
        self.x = x; self.y = y; self.width = width; self.height = height
        self.chart = chart
        self.link = link
    }

    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

/// Java `com.ramussoft.chart.core.ChartPlugin`: creates/finds the chart qualifiers and
/// attributes, and offers the static chart/chart-set/link operations.
public final class ChartPlugin: AbstractPlugin {
    public static let pluginName = "Chart"
    public static let qualifierCharts = "QUALIFIER_CHARTS"
    public static let qualifierChartSets = "QUALIFIER_CHART_SETS"
    public static let qualifierChartLinks = "QUALIFIER_CHART_LINKS"
    public static let attributeChartInSetX = "ATTRIBUTE_CHART_SET_X"
    /// sic: Java `ATTIRBUTE_CHART_IN_SET_Y`.
    public static let attributeChartInSetY = "ATTRIBUTE_CHART_SET_Y"
    public static let attributeChartInSetWidth = "ATTRIBUTE_CHART_SET_WIDTH"
    public static let attributeChartInSetHeight = "ATTRIBUTE_CHART_SET_HEIGHT"
    public static let attributeChart = "ATTRIBUTE_CHART"
    public static let attributeChartSet = "ATTRIBUTE_CHART_SET"

    public private(set) var charts: Qualifier!
    public private(set) var chartSets: Qualifier!
    public private(set) var chartLinks: Qualifier!
    public private(set) var chartInSetX: Attribute!
    public private(set) var chartInSetY: Attribute!
    public private(set) var chartInSetWidth: Attribute!
    public private(set) var chartInSetHeight: Attribute!
    public private(set) var chart: Attribute!
    public private(set) var chartSet: Attribute!

    public override init() { super.init() }

    public override var name: String { ChartPlugin.pluginName }

    public override func initialize(engine: Engine, accessRules: AccessRules) {
        super.initialize(engine: engine, accessRules: accessRules)
        engine.setPluginProperty(pluginName: ChartPlugin.pluginName, key: "This", value: self)
        charts = engine.systemQualifier(named: ChartPlugin.qualifierCharts)
        if charts == nil {
            chartInSetX = createDouble(ChartPlugin.attributeChartInSetX)
            chartInSetY = createDouble(ChartPlugin.attributeChartInSetY)
            chartInSetWidth = createDouble(ChartPlugin.attributeChartInSetWidth)
            chartInSetHeight = createDouble(ChartPlugin.attributeChartInSetHeight)
            chart = createLong(ChartPlugin.attributeChart)
            chartSet = createLong(ChartPlugin.attributeChartSet)
            charts = createNamedQualifier(ChartPlugin.qualifierCharts)
            chartSets = createNamedQualifier(ChartPlugin.qualifierChartSets)
            chartLinks = createChartLinks()
        } else {
            chartSets = engine.systemQualifier(named: ChartPlugin.qualifierChartSets)
            chartInSetX = engine.systemAttribute(named: ChartPlugin.attributeChartInSetX)
            chartInSetY = engine.systemAttribute(named: ChartPlugin.attributeChartInSetY)
            chartInSetWidth = engine.systemAttribute(named: ChartPlugin.attributeChartInSetWidth)
            chartInSetHeight = engine.systemAttribute(named: ChartPlugin.attributeChartInSetHeight)
            chart = engine.systemAttribute(named: ChartPlugin.attributeChart)
            chartSet = engine.systemAttribute(named: ChartPlugin.attributeChartSet)
            chartLinks = engine.systemQualifier(named: ChartPlugin.qualifierChartLinks)
        }
    }

    private func createLong(_ name: String) -> Attribute {
        let a = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Long"))
        a.name = name
        engine.updateAttribute(a)
        return a
    }

    private func createDouble(_ name: String) -> Attribute {
        let a = engine.createSystemAttribute(AttributeType(pluginName: "Core", typeName: "Double"))
        a.name = name
        engine.updateAttribute(a)
        return a
    }

    private func createChartLinks() -> Qualifier {
        let q = engine.createSystemQualifier()
        q.name = ChartPlugin.qualifierChartLinks
        q.systemAttributes.append(contentsOf: [chartInSetX, chartInSetY, chartInSetWidth, chartInSetHeight, chartSet, chart])
        engine.updateQualifier(q)
        return q
    }

    /// Java `createCharts()` / `createChartSets()` (identical bodies).
    private func createNamedQualifier(_ name: String) -> Qualifier {
        let q = engine.createSystemQualifier()
        q.name = name
        let std = ChartStandardAttributesRegistry.current
        if let nameAttribute = std.nameAttribute(engine: engine) {
            q.attributes.append(nameAttribute)
            q.attributeForName = nameAttribute.id
        }
        if let h = std.hierarchicalAttribute(engine: engine) {
            q.systemAttributes.append(h)
        }
        engine.updateQualifier(q)
        return q
    }

    // MARK: - Static API (Java static methods)

    /// Java `getChartPlugin(engine)`.
    public static func chartPlugin(engine: Engine) -> ChartPlugin? {
        engine.pluginProperty(pluginName: pluginName, key: "This") as? ChartPlugin
    }

    private static func plugin(_ engine: Engine) -> ChartPlugin {
        guard let p = chartPlugin(engine: engine) else {
            preconditionFailure("ChartPlugin is not initialized on this engine (call RamusCharts.registerPlugins())")
        }
        return p
    }

    /// Java `getCharts(engine)`.
    public static func chartsQualifier(engine: Engine) -> Qualifier { plugin(engine).charts }
    /// Java `getChartSets(engine)`.
    public static func chartSetsQualifier(engine: Engine) -> Qualifier { plugin(engine).chartSets }
    /// Java `getChartLinks(engine)`.
    public static func chartLinksQualifier(engine: Engine) -> Qualifier { plugin(engine).chartLinks }
    /// Java `getChartInSetX(engine)` etc.
    public static func chartInSetX(engine: Engine) -> Attribute { plugin(engine).chartInSetX }
    public static func chartInSetY(engine: Engine) -> Attribute { plugin(engine).chartInSetY }
    public static func chartInSetWidth(engine: Engine) -> Attribute { plugin(engine).chartInSetWidth }
    public static func chartInSetHeight(engine: Engine) -> Attribute { plugin(engine).chartInSetHeight }
    /// Java `getChart(engine)`: link attribute holding the chart element id.
    public static func chartAttribute(engine: Engine) -> Attribute { plugin(engine).chart }
    /// Java `getChartSet(engine)`: link attribute holding the chart-set element id.
    public static func chartSetAttribute(engine: Engine) -> Attribute { plugin(engine).chartSet }

    /// Java `createChartElement(engine)` (bare element, no name).
    public static func createChartElement(engine: Engine) -> Element {
        engine.createElement(qualifierId: plugin(engine).charts.id)
    }

    /// Java `getChartLinks(engine, chartSet)`.
    public static func chartLinks(engine: Engine, chartSet: Element) -> [Element] {
        let p = plugin(engine)
        return engine.findElements(qualifierId: p.chartLinks.id, attribute: p.chartSet, value: chartSet.id)
    }

    /// Java `createChartLink(engine)`.
    public static func createChartLink(engine: Engine) -> Element {
        engine.createElement(qualifierId: plugin(engine).chartLinks.id)
    }

    /// Java `getChartLink(engine, chartSet, chart)`.
    public static func chartLink(engine: Engine, chartSet: Element, chart: Element) -> Element? {
        let p = plugin(engine)
        for e in engine.findElements(qualifierId: p.chartLinks.id, attribute: p.chartSet, value: chartSet.id) {
            if chartValueAsInt(engine.attributeValue(element: e, attribute: p.chart)) == chart.id { return e }
        }
        return nil
    }

    /// Java `addChartLink(engine, chartSet, chart, x, y, width, height)`.
    @discardableResult
    public static func addChartLink(engine: Engine, chartSet: Element, chart: Element,
                                    x: Double, y: Double, width: Double, height: Double) -> Element {
        let element = createChartLink(engine: engine)
        engine.setAttributeValue(element: element, attribute: chartInSetX(engine: engine), value: x)
        engine.setAttributeValue(element: element, attribute: chartInSetY(engine: engine), value: y)
        engine.setAttributeValue(element: element, attribute: chartInSetWidth(engine: engine), value: width)
        engine.setAttributeValue(element: element, attribute: chartInSetHeight(engine: engine), value: height)
        engine.setAttributeValue(element: element, attribute: chartAttribute(engine: engine), value: chart.id)
        engine.setAttributeValue(element: element, attribute: chartSetAttribute(engine: engine), value: chartSet.id)
        return element
    }

    /// Java `setChartLinkLocation`.
    public static func setChartLinkLocation(engine: Engine, link: Element, x: Double, y: Double) {
        engine.setAttributeValue(element: link, attribute: chartInSetX(engine: engine), value: x)
        engine.setAttributeValue(element: link, attribute: chartInSetY(engine: engine), value: y)
    }

    /// Java `setChartLinkSize`.
    public static func setChartLinkSize(engine: Engine, link: Element, width: Double, height: Double) {
        engine.setAttributeValue(element: link, attribute: chartInSetWidth(engine: engine), value: width)
        engine.setAttributeValue(element: link, attribute: chartInSetHeight(engine: engine), value: height)
    }

    /// Java `getChartBounds(engine, chartSet)` (missing coordinates read as 0; Java threw).
    public static func chartBounds(engine: Engine, chartSet: Element) -> [ChartBounds] {
        let p = plugin(engine)
        return chartLinks(engine: engine, chartSet: chartSet).map { link in
            let chartId = chartValueAsInt(engine.attributeValue(element: link, attribute: p.chart))
            return ChartBounds(x: chartValueAsDouble(engine.attributeValue(element: link, attribute: p.chartInSetX)) ?? 0,
                               y: chartValueAsDouble(engine.attributeValue(element: link, attribute: p.chartInSetY)) ?? 0,
                               width: chartValueAsDouble(engine.attributeValue(element: link, attribute: p.chartInSetWidth)) ?? 0,
                               height: chartValueAsDouble(engine.attributeValue(element: link, attribute: p.chartInSetHeight)) ?? 0,
                               chart: chartId.flatMap { engine.element(withId: $0) }, link: link)
        }
    }

    /// Java `deleteChartSet(engine, chartSet)`: deletes its links, then the set.
    public static func deleteChartSet(engine: Engine, chartSet: Element) {
        for link in chartLinks(engine: engine, chartSet: chartSet) { engine.deleteElement(id: link.id) }
        engine.deleteElement(id: chartSet.id)
    }

    /// Java `deleteChart(engine, chart)`: deletes every link to it, then the chart (its
    /// `chart.xml` stream is left in place, as in Java).
    public static func deleteChart(engine: Engine, chart: Element) {
        let p = plugin(engine)
        for link in engine.findElements(qualifierId: p.chartLinks.id, attribute: p.chart, value: chart.id) {
            engine.deleteElement(id: link.id)
        }
        engine.deleteElement(id: chart.id)
    }
}

/// Java `(Long) value` for values of Core.Long attributes.
func chartValueAsInt(_ v: Any?) -> Int? {
    switch v {
    case let i as Int: return i
    case let i as Int64: return Int(i)
    case let i as Int32: return Int(i)
    case let d as Double: return Int(d)
    case let n as NSNumber: return n.intValue
    case let s as String: return Int(s)
    default: return nil
    }
}

/// Java `(Double) value` for values of Core.Double attributes.
func chartValueAsDouble(_ v: Any?) -> Double? {
    switch v {
    case let d as Double: return d
    case let f as Float: return Double(f)
    case let i as Int: return Double(i)
    case let i as Int64: return Double(i)
    case let n as NSNumber: return n.doubleValue
    case let s as String: return Double(s)
    default: return nil
    }
}
